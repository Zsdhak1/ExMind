import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:url_launcher/url_launcher.dart';

import '../models/mind_node.dart';
import 'harness_bridge_service.dart';

HarnessBridgeService createPlatformHarnessBridgeService() =>
    IoHarnessBridgeService();

class _PayloadTooLargeException implements Exception {
  const _PayloadTooLargeException();
}

/// 桌面端（Windows / macOS / Linux）本地回环 MCP (Streamable HTTP) + 轻量 Hook 服务。
class IoHarnessBridgeService implements HarnessBridgeService {
  IoHarnessBridgeService({Future<bool> Function(Uri)? openThread})
      : _openThread = openThread ?? _launchThread;

  final Future<bool> Function(Uri) _openThread;

  static Future<bool> _launchThread(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);

  static const int _maxRequestBodyBytes = 2 * 1024 * 1024;

  HttpServer? _server;
  HarnessBridgeCallbacks? _callbacks;
  HarnessServerState _state = HarnessServerState.stopped;
  int _activePort = HarnessBridgeService.defaultPort;
  String? _lastError;
  final Set<HttpResponse> _sseClients = <HttpResponse>{};
  Timer? _sseHeartbeatTimer;

  @override
  bool get supportsLocalServer => !Platform.isAndroid && !Platform.isIOS;

  @override
  bool get supportsJumpBack => !Platform.isAndroid && !Platform.isIOS;

  @override
  HarnessServerState get state => _state;

  @override
  int get activePort => _activePort;

  @override
  String? get lastError => _lastError;

  @override
  String get baseUrl => 'http://127.0.0.1:$_activePort';

  @override
  String get mcpEndpointUrl => '$baseUrl/mcp';

  @override
  String get hookBaseUrl => '$baseUrl/api/hook';

  @override
  Future<void> start({
    required int port,
    required HarnessBridgeCallbacks callbacks,
  }) async {
    await stop();
    _callbacks = callbacks;
    _lastError = null;

    final safePort = port == 0 ? 0 : port.clamp(1024, 65535);
    try {
      // 仅绑定 127.0.0.1 本机回环，绝不暴露到局域网
      final server = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        safePort,
        shared: false,
      );
      _server = server;
      _activePort = server.port;
      _state = HarnessServerState.running;
      unawaited(_serve(server));
    } catch (error) {
      _state = HarnessServerState.error;
      _lastError = '无法监听 127.0.0.1:$safePort（可能已被其他程序占用）：$error';
    }
  }

  @override
  void publishEvent(Map<String, dynamic> event) {
    if (_sseClients.isEmpty) return;
    final frame = 'event: change\ndata: ${jsonEncode(event)}\n\n';
    for (final client in List<HttpResponse>.from(_sseClients)) {
      try {
        client.write(frame);
        unawaited(
          client.flush().catchError((_) {
            _sseClients.remove(client);
          }),
        );
      } catch (_) {
        _sseClients.remove(client);
        try {
          unawaited(client.close());
        } catch (_) {}
      }
    }
  }

  void _ensureSseHeartbeat() {
    _sseHeartbeatTimer ??= Timer.periodic(const Duration(seconds: 15), (_) {
      if (_sseClients.isEmpty) {
        _sseHeartbeatTimer?.cancel();
        _sseHeartbeatTimer = null;
        return;
      }
      for (final client in List<HttpResponse>.from(_sseClients)) {
        try {
          client.write(': heartbeat\n\n');
          unawaited(
            client.flush().catchError((_) {
              _sseClients.remove(client);
            }),
          );
        } catch (_) {
          _sseClients.remove(client);
        }
      }
    });
  }

  @override
  Future<void> stop() async {
    _sseHeartbeatTimer?.cancel();
    _sseHeartbeatTimer = null;
    final clients = List<HttpResponse>.from(_sseClients);
    _sseClients.clear();
    for (final client in clients) {
      try {
        await client.close();
      } catch (_) {
        // 忽略关闭异常
      }
    }
    final server = _server;
    _server = null;
    if (server != null) {
      try {
        await server.close(force: true);
      } catch (_) {
        // 忽略关闭异常
      }
    }
    _state = HarnessServerState.stopped;
  }

  Future<void> _serve(HttpServer server) async {
    await for (final request in server) {
      try {
        await _handleRequest(request);
      } on _PayloadTooLargeException {
        request.response.persistentConnection = false;
        await _writeJson(
          request.response,
          HttpStatus.requestEntityTooLarge,
          const <String, dynamic>{
            'ok': false,
            'error': 'Request body exceeds 2 MB limit',
          },
        );
      } catch (error) {
        await _writeJson(
          request.response,
          HttpStatus.internalServerError,
          <String, dynamic>{'ok': false, 'error': error.toString()},
        );
      }
    }
  }

  bool _isAllowedLocalOrigin(HttpRequest request) {
    final origin = request.headers.value('origin');
    if (origin == null || origin.trim().isEmpty) return true;
    final uri = Uri.tryParse(origin.trim());
    if (uri == null) return false;
    final host = uri.host.toLowerCase();
    return host == 'localhost' || host == '127.0.0.1' || host == '::1';
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final response = request.response;
    if (!_isAllowedLocalOrigin(request)) {
      await _writeJson(
        response,
        HttpStatus.forbidden,
        <String, dynamic>{'ok': false, 'error': 'Forbidden non-local origin'},
      );
      return;
    }

    final origin = request.headers.value('origin');
    if (origin != null && origin.isNotEmpty) {
      response.headers.set('Access-Control-Allow-Origin', origin);
      response.headers.set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
      response.headers.set(
        'Access-Control-Allow-Headers',
        'Content-Type, Accept, Mcp-Session-Id',
      );
    }

    if (request.method == 'OPTIONS') {
      response.statusCode = HttpStatus.noContent;
      await response.close();
      return;
    }

    final callbacks = _callbacks;
    if (callbacks == null) {
      await _writeJson(
        response,
        HttpStatus.serviceUnavailable,
        <String, dynamic>{'ok': false, 'error': 'ExMind service not ready'},
      );
      return;
    }

    final path = request.uri.path;
    final method = request.method.toUpperCase();

    if (method == 'GET' && path == '/health') {
      final projects = await callbacks.listProjects();
      final revInfo = callbacks.getRevisionInfo?.call() ?? const <String, dynamic>{};
      await _writeJson(response, HttpStatus.ok, <String, dynamic>{
        'ok': true,
        'service': ExMindMcpProtocol.serverName,
        'version': ExMindMcpProtocol.serverVersion,
        'port': _activePort,
        'capabilities': ExMindMcpProtocol.serverCapabilities,
        'revision': revInfo['revision'] ?? projects['revision'] ?? 0,
        'bootId': ?revInfo['bootId'],
        'activeProjectId': projects['activeProjectId'],
        'activeSheetId': projects['activeSheetId'],
        'selectedNodeId': projects['selectedNodeId'],
      });
      return;
    }

    if (method == 'GET' && path == '/api/projects') {
      await _writeJson(response, HttpStatus.ok, await callbacks.listProjects());
      return;
    }

    if (method == 'GET' && path == '/api/node/context') {
      final qp = request.uri.queryParameters;
      final payload = callbacks.getNodeContextWithArgs != null
          ? await callbacks.getNodeContextWithArgs!(<String, dynamic>{
              if (qp['projectId'] != null) 'projectId': qp['projectId'],
              if (qp['sheetId'] != null) 'sheetId': qp['sheetId'],
              if (qp['nodeId'] != null) 'nodeId': qp['nodeId'],
            })
          : await callbacks.getNodeContext(qp['nodeId']);
      await _writeJson(response, HttpStatus.ok, payload);
      return;
    }

    if (method == 'GET' && path == '/api/map/snapshot') {
      final getSnapshot = callbacks.getMapSnapshot;
      if (getSnapshot == null) {
        await _writeJson(response, HttpStatus.notImplemented, <String, dynamic>{
          'ok': false,
          'code': 'UNSUPPORTED',
          'error': 'Snapshot API not configured',
        });
        return;
      }
      final qp = request.uri.queryParameters;
      final sinceRevRaw = qp['sinceRevision'];
      final sinceRev =
          sinceRevRaw == null ? null : int.tryParse(sinceRevRaw.trim());
      final result = await getSnapshot(qp['projectId'], qp['sheetId']);
      if (result['ok'] == true && sinceRev != null) {
        final snapshotRev = (result['snapshotRevision'] as num?)?.toInt();
        if (snapshotRev != null && sinceRev == snapshotRev) {
          response.statusCode = HttpStatus.notModified;
          await response.close();
          return;
        }
      }
      final code = result['code']?.toString();
      final status = result['ok'] == true
          ? HttpStatus.ok
          : (code == 'PROJECT_NOT_FOUND' || code == 'SHEET_NOT_FOUND'
              ? HttpStatus.notFound
              : HttpStatus.badRequest);
      await _writeJson(response, status, result);
      return;
    }

    if (method == 'GET' && path == '/api/bindings') {
      final findBindings = callbacks.findBindings;
      if (findBindings == null) {
        await _writeJson(response, HttpStatus.notImplemented, <String, dynamic>{
          'ok': false,
          'code': 'UNSUPPORTED',
          'error': 'Bindings API not configured',
        });
        return;
      }
      final qp = request.uri.queryParameters;
      final result = await findBindings(<String, dynamic>{
        if (qp['sessionId'] != null) 'sessionId': qp['sessionId'],
        if (qp['workspacePath'] != null) 'workspacePath': qp['workspacePath'],
        if (qp['activeOnly'] == 'true' || qp['activeOnly'] == '1')
          'activeOnly': true,
      });
      await _writeJson(response, HttpStatus.ok, result);
      return;
    }

    if (method == 'GET' && path == '/api/events') {
      response.statusCode = HttpStatus.ok;
      response.headers.set('Content-Type', 'text/event-stream; charset=utf-8');
      response.headers.set('Cache-Control', 'no-cache');
      response.headers.set('Connection', 'keep-alive');
      response.headers.set('X-Accel-Buffering', 'no');
      response.bufferOutput = false;
      final readyData = callbacks.getRevisionInfo?.call() ??
          const <String, dynamic>{'revision': 0};
      response.write('event: ready\ndata: ${jsonEncode(readyData)}\n\n');
      await response.flush();
      _sseClients.add(response);
      _ensureSseHeartbeat();
      unawaited(
        response.done.then(
          (_) => _sseClients.remove(response),
          onError: (_) => _sseClients.remove(response),
        ),
      );
      return;
    }

    if (method == 'POST' && path == '/mcp') {
      await _handleMcpPost(request, callbacks);
      return;
    }

    if (method == 'GET' && path == '/mcp') {
      await _writeJson(response, HttpStatus.ok, <String, dynamic>{
        'ok': true,
        'transport': 'streamable-http',
        'endpoint': mcpEndpointUrl,
        'tools': ExMindMcpProtocol.toolDefinitions()
            .map((t) => t['name'])
            .toList(),
      });
      return;
    }

    if (method == 'POST') {
      switch (path) {
        case '/api/hook/bind':
          await _handleHookPost(request, callbacks.bindSession);
          return;
        case '/api/hook/todos':
          await _handleHookPost(request, callbacks.updateTodos);
          return;
        case '/api/hook/report':
          await _handleHookPost(request, callbacks.reportResult);
          return;
        case '/api/hook/nodes':
          await _handleHookPost(request, callbacks.addChildNodes);
          return;
        case '/api/hook/unbind':
          await _handleHookPost(
            request,
            callbacks.unbindSession,
            allowEmptyBody: true,
          );
          return;
        case '/api/ui/focus':
          final focusNode = callbacks.focusNode;
          if (focusNode == null) {
            await _writeJson(
              response,
              HttpStatus.notImplemented,
              <String, dynamic>{'ok': false, 'code': 'UNSUPPORTED'},
            );
            return;
          }
          await _handleHookPost(request, focusNode);
          return;
        case '/api/node/toggle_done':
          final toggleNodeDone = callbacks.toggleNodeDone;
          if (toggleNodeDone == null) {
            await _writeJson(
              response,
              HttpStatus.notImplemented,
              <String, dynamic>{'ok': false, 'code': 'UNSUPPORTED'},
            );
            return;
          }
          await _handleHookPost(request, toggleNodeDone);
          return;
      }
    }

    await _writeJson(
      response,
      HttpStatus.notFound,
      <String, dynamic>{'ok': false, 'error': 'Not found: $method $path'},
    );
  }

  Future<void> _handleHookPost(
    HttpRequest request,
    FutureOr<Map<String, dynamic>> Function(Map<String, dynamic>) handler, {
    bool allowEmptyBody = false,
  }) async {
    final body = await _readJsonBody(request, allowEmpty: allowEmptyBody);
    if (body == null) {
      await _writeJson(
        request.response,
        HttpStatus.badRequest,
        const <String, dynamic>{'ok': false, 'error': 'Invalid JSON body'},
      );
      return;
    }
    final result = await handler(body);
    final code = result['code']?.toString();
    final status = result['ok'] == true
        ? HttpStatus.ok
        : (code == 'SESSION_CONFLICT' || code == 'VERSION_CONFLICT'
            ? HttpStatus.conflict
            : (code == 'PROJECT_NOT_FOUND' ||
                    code == 'SHEET_NOT_FOUND' ||
                    code == 'NODE_NOT_FOUND'
                ? HttpStatus.notFound
                : HttpStatus.badRequest));
    await _writeJson(request.response, status, result);
  }

  Future<void> _handleMcpPost(
    HttpRequest request,
    HarnessBridgeCallbacks callbacks,
  ) async {
    final raw = await _readBodyUtf8(request);
    if (raw.trim().isEmpty) {
      await _writeJson(
        request.response,
        HttpStatus.badRequest,
        <String, dynamic>{
          'jsonrpc': '2.0',
          'id': null,
          'error': <String, dynamic>{'code': -32700, 'message': 'Empty body'},
        },
      );
      return;
    }

    dynamic decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      await _writeJson(
        request.response,
        HttpStatus.badRequest,
        <String, dynamic>{
          'jsonrpc': '2.0',
          'id': null,
          'error': <String, dynamic>{'code': -32700, 'message': 'Parse error'},
        },
      );
      return;
    }

    if (decoded is List) {
      final responses = <Map<String, dynamic>>[];
      for (final item in decoded) {
        if (item is Map<String, dynamic>) {
          final res = await ExMindMcpProtocol.handleJsonRpc(item, callbacks);
          if (res != null) responses.add(res);
        }
      }
      if (responses.isEmpty) {
        request.response.statusCode = HttpStatus.accepted;
        await request.response.close();
      } else {
        await _writeJson(request.response, HttpStatus.ok, responses);
      }
      return;
    }

    if (decoded is! Map<String, dynamic>) {
      await _writeJson(
        request.response,
        HttpStatus.badRequest,
        <String, dynamic>{
          'jsonrpc': '2.0',
          'id': null,
          'error': <String, dynamic>{
            'code': -32600,
            'message': 'Invalid JSON-RPC payload',
          },
        },
      );
      return;
    }

    final reply = await ExMindMcpProtocol.handleJsonRpc(decoded, callbacks);
    if (reply == null) {
      request.response.statusCode = HttpStatus.accepted;
      await request.response.close();
      return;
    }
    await _writeJson(request.response, HttpStatus.ok, reply);
  }

  Future<String> _readBodyUtf8(HttpRequest request) async {
    if (request.contentLength > _maxRequestBodyBytes) {
      throw const _PayloadTooLargeException();
    }
    final builder = BytesBuilder(copy: false);
    var totalBytes = 0;
    await for (final chunk in request) {
      totalBytes += chunk.length;
      if (totalBytes > _maxRequestBodyBytes) {
        throw const _PayloadTooLargeException();
      }
      builder.add(chunk);
    }
    return utf8.decode(builder.takeBytes());
  }

  Future<Map<String, dynamic>?> _readJsonBody(
    HttpRequest request, {
    bool allowEmpty = false,
  }) async {
    try {
      final raw = await _readBodyUtf8(request);
      if (raw.trim().isEmpty) {
        return allowEmpty ? const <String, dynamic>{} : null;
      }
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on _PayloadTooLargeException {
      rethrow;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeJson(
    HttpResponse response,
    int statusCode,
    Object payload,
  ) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(payload));
    await response.close();
  }

  @override
  Future<HarnessJumpResult> jumpBackToSession(HarnessBinding binding) async {
    final thread = HarnessBridgeService.codexThreadUri(binding);
    if (thread != null) {
      try {
        if (await _openThread(thread)) {
          return const HarnessJumpResult(
            success: true,
            message: '已请求 Codex 打开对应对话',
          );
        }
      } catch (_) {
        // A missing protocol handler must not run a stored shell command.
      }
      return const HarnessJumpResult(
        success: false,
        message: '无法打开对话，请检查 Codex 桌面端是否已安装并注册了 codex 链接。',
      );
    }
    final workspace = binding.workspacePath?.trim();
    final hasValidWorkspace = workspace != null &&
        workspace.isNotEmpty &&
        Directory(workspace).existsSync();

    String? command = binding.resumeCommand?.trim();
    if ((command == null || command.isEmpty) &&
        binding.harnessName.toLowerCase().contains('codex') &&
        binding.sessionId.trim().isNotEmpty) {
      if (!HarnessBridgeService.isValidCodexSessionId(binding.sessionId)) {
        return const HarnessJumpResult(
          success: false,
          message: 'Codex 会话 ID 包含非法字符，已拒绝在终端中执行',
        );
      }
      command = 'codex resume ${binding.sessionId.trim()}';
    }

    try {
      // 1. 若恢复命令本身是 URI（例如 antigravity:// / vscode:// / https://），直接交由系统唤起
      if (command != null && command.isNotEmpty) {
        final uri = Uri.tryParse(command);
        final scheme = uri?.scheme.toLowerCase() ?? '';
        if (uri != null &&
            HarnessBridgeService.directJumpSchemes.contains(scheme)) {
          await _launchUri(command);
          return HarnessJumpResult(
            success: true,
            message: '已唤起 ${binding.harnessName} 会话链接',
          );
        }

        // 2. 在新终端窗口中运行恢复命令（UTF-16LE Base64 编码传参，避免中文路径与引号转义问题）
        if (Platform.isWindows) {
          final encoded = _encodePowerShellCommand(command);
          await Process.start(
            'cmd.exe',
            <String>[
              '/c',
              'start',
              '""',
              'powershell.exe',
              '-NoExit',
              '-EncodedCommand',
              encoded,
            ],
            workingDirectory: hasValidWorkspace ? workspace : null,
            mode: ProcessStartMode.detached,
          );
          return HarnessJumpResult(
            success: true,
            message: '已打开终端执行恢复命令：$command',
          );
        }
      }

      // 3. Antigravity 桌面端：官方暂未开放按对话 ID 直跳深链，优先将 Antigravity 窗口切到前台并复制对话标题
      if (binding.harnessName.toLowerCase().contains('antigravity')) {
        final activated = await _focusAntigravityWindow();
        final title = binding.sessionTitle?.trim();
        final hintText = (title != null && title.isNotEmpty)
            ? title
            : binding.sessionId.trim();
        if (activated) {
          return HarnessJumpResult(
            success: true,
            copiedText: hintText.isEmpty ? null : hintText,
            message: hintText.isEmpty
                ? '已切回 Antigravity 窗口'
                : '已切回 Antigravity，并复制对话标题「$hintText」便于快速定位',
          );
        }
      }

      // 4. 兜底：直接打开绑定的工作区目录
      if (hasValidWorkspace) {
        return await openWorkspaceFolder(workspace);
      }

      return const HarnessJumpResult(
        success: false,
        message: '该会话未填写工作目录或恢复命令，可在详情页“编辑”中补充',
      );
    } catch (error) {
      return HarnessJumpResult(
        success: false,
        message: '跳转现场失败：$error',
      );
    }
  }

  @override
  Future<HarnessJumpResult> openWorkspaceFolder(String workspacePath) async {
    final trimmed = workspacePath.trim();
    if (trimmed.isEmpty || !Directory(trimmed).existsSync()) {
      return const HarnessJumpResult(
        success: false,
        message: '工作区目录不存在或未填写',
      );
    }
    try {
      if (Platform.isWindows) {
        await Process.start(
          'explorer.exe',
          <String>[trimmed],
          mode: ProcessStartMode.detached,
        );
      } else if (Platform.isMacOS) {
        await Process.start(
          'open',
          <String>[trimmed],
          mode: ProcessStartMode.detached,
        );
      } else {
        await Process.start(
          'xdg-open',
          <String>[trimmed],
          mode: ProcessStartMode.detached,
        );
      }
      return HarnessJumpResult(
        success: true,
        message: '已打开工作目录：$trimmed',
      );
    } catch (error) {
      return HarnessJumpResult(
        success: false,
        message: '打开目录失败：$error',
      );
    }
  }

  Future<bool> _focusAntigravityWindow() async {
    if (!Platform.isWindows) return false;
    // 查找已运行的 Antigravity 主窗口句柄并置前；若未运行则通过官方 antigravity:// 协议拉起
    const psScript = r'''
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class WinFocus {
  [DllImport("user32.dll")] public static extern bool ShowWindowAsync(IntPtr hWnd, int nCmdShow);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr hWnd);
}
"@
$proc = Get-Process -Name "Antigravity" -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
if ($proc) {
  $h = $proc.MainWindowHandle
  if ([WinFocus]::IsIconic($h)) { [void][WinFocus]::ShowWindowAsync($h, 9) }
  [void][WinFocus]::SetForegroundWindow($h)
  Write-Output "FOCUSED"
} else {
  Start-Process "antigravity://"
  Write-Output "LAUNCHED"
}
''';
    try {
      final result = await Process.run(
        'powershell.exe',
        <String>[
          '-NoProfile',
          '-EncodedCommand',
          _encodePowerShellCommand(psScript),
        ],
      );
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  String _encodePowerShellCommand(String script) {
    final units = script.codeUnits;
    final bytes = List<int>.filled(units.length * 2, 0);
    for (var i = 0; i < units.length; i++) {
      bytes[i * 2] = units[i] & 0xFF;
      bytes[i * 2 + 1] = (units[i] >> 8) & 0xFF;
    }
    return base64Encode(bytes);
  }

  Future<void> _launchUri(String uri) async {
    if (Platform.isWindows) {
      final escaped = uri.replaceAll("'", "''");
      final encoded = _encodePowerShellCommand(
        "Start-Process -FilePath '$escaped'",
      );
      await Process.start(
        'powershell',
        <String>[
          '-NoProfile',
          '-EncodedCommand',
          encoded,
        ],
        mode: ProcessStartMode.detached,
      );
    } else if (Platform.isMacOS) {
      await Process.start('open', <String>[uri], mode: ProcessStartMode.detached);
    } else {
      await Process.start(
        'xdg-open',
        <String>[uri],
        mode: ProcessStartMode.detached,
      );
    }
  }
}
