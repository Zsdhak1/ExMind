import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/mind_node.dart';
import 'harness_bridge_service.dart';

HarnessBridgeService createPlatformHarnessBridgeService() =>
    IoHarnessBridgeService();

/// 桌面端（Windows / macOS / Linux）本地回环 MCP (Streamable HTTP) + 轻量 Hook 服务。
class IoHarnessBridgeService implements HarnessBridgeService {
  HttpServer? _server;
  HarnessBridgeCallbacks? _callbacks;
  HarnessServerState _state = HarnessServerState.stopped;
  int _activePort = HarnessBridgeService.defaultPort;
  String? _lastError;

  @override
  bool get supportsLocalServer => true;

  @override
  bool get supportsJumpBack => true;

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
  Future<void> stop() async {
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
      final projects = callbacks.listProjects();
      await _writeJson(response, HttpStatus.ok, <String, dynamic>{
        'ok': true,
        'service': ExMindMcpProtocol.serverName,
        'version': ExMindMcpProtocol.serverVersion,
        'port': _activePort,
        'activeProjectId': projects['activeProjectId'],
        'selectedNodeId': projects['selectedNodeId'],
      });
      return;
    }

    if (method == 'GET' && path == '/api/projects') {
      await _writeJson(response, HttpStatus.ok, callbacks.listProjects());
      return;
    }

    if (method == 'GET' && path == '/api/node/context') {
      final nodeId = request.uri.queryParameters['nodeId'];
      await _writeJson(
        response,
        HttpStatus.ok,
        callbacks.getNodeContext(nodeId),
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

    if (method == 'POST' && path == '/api/hook/bind') {
      final body = await _readJsonBody(request);
      if (body == null) {
        await _writeJson(
          response,
          HttpStatus.badRequest,
          <String, dynamic>{'ok': false, 'error': 'Invalid JSON body'},
        );
        return;
      }
      final result = callbacks.bindSession(body);
      await _writeJson(
        response,
        result['ok'] == true ? HttpStatus.ok : HttpStatus.badRequest,
        result,
      );
      return;
    }

    if (method == 'POST' && path == '/api/hook/todos') {
      final body = await _readJsonBody(request);
      if (body == null) {
        await _writeJson(
          response,
          HttpStatus.badRequest,
          <String, dynamic>{'ok': false, 'error': 'Invalid JSON body'},
        );
        return;
      }
      final result = callbacks.updateTodos(body);
      await _writeJson(
        response,
        result['ok'] == true ? HttpStatus.ok : HttpStatus.badRequest,
        result,
      );
      return;
    }

    if (method == 'POST' && path == '/api/hook/report') {
      final body = await _readJsonBody(request);
      if (body == null) {
        await _writeJson(
          response,
          HttpStatus.badRequest,
          <String, dynamic>{'ok': false, 'error': 'Invalid JSON body'},
        );
        return;
      }
      final result = callbacks.reportResult(body);
      await _writeJson(
        response,
        result['ok'] == true ? HttpStatus.ok : HttpStatus.badRequest,
        result,
      );
      return;
    }

    if (method == 'POST' && path == '/api/hook/nodes') {
      final body = await _readJsonBody(request);
      if (body == null) {
        await _writeJson(
          response,
          HttpStatus.badRequest,
          <String, dynamic>{'ok': false, 'error': 'Invalid JSON body'},
        );
        return;
      }
      final result = callbacks.addChildNodes(body);
      await _writeJson(
        response,
        result['ok'] == true ? HttpStatus.ok : HttpStatus.badRequest,
        result,
      );
      return;
    }

    if (method == 'POST' && path == '/api/hook/unbind') {
      final body = await _readJsonBody(request) ?? const <String, dynamic>{};
      final result = callbacks.unbindSession(body);
      await _writeJson(
        response,
        result['ok'] == true ? HttpStatus.ok : HttpStatus.badRequest,
        result,
      );
      return;
    }

    await _writeJson(
      response,
      HttpStatus.notFound,
      <String, dynamic>{'ok': false, 'error': 'Not found: $method $path'},
    );
  }

  Future<void> _handleMcpPost(
    HttpRequest request,
    HarnessBridgeCallbacks callbacks,
  ) async {
    final raw = await utf8.decoder.bind(request).join();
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
          final res = ExMindMcpProtocol.handleJsonRpc(item, callbacks);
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

    final reply = ExMindMcpProtocol.handleJsonRpc(decoded, callbacks);
    if (reply == null) {
      request.response.statusCode = HttpStatus.accepted;
      await request.response.close();
      return;
    }
    await _writeJson(request.response, HttpStatus.ok, reply);
  }

  Future<Map<String, dynamic>?> _readJsonBody(HttpRequest request) async {
    try {
      final raw = await utf8.decoder.bind(request).join();
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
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
    final workspace = binding.workspacePath?.trim();
    final hasValidWorkspace = workspace != null &&
        workspace.isNotEmpty &&
        Directory(workspace).existsSync();

    String? command = binding.resumeCommand?.trim();
    if ((command == null || command.isEmpty) &&
        binding.harnessName.toLowerCase().contains('codex') &&
        binding.sessionId.trim().isNotEmpty) {
      command = 'codex resume ${binding.sessionId.trim()}';
    }

    try {
      // 1. 若恢复命令本身是 URI（例如 antigravity:// / vscode:// / https://），直接交由系统唤起
      if (command != null && command.isNotEmpty) {
        final uri = Uri.tryParse(command);
        final scheme = uri?.scheme.toLowerCase() ?? '';
        const directSchemes = <String>{
          'http',
          'https',
          'antigravity',
          'vscode',
          'cursor',
        };
        if (uri != null && directSchemes.contains(scheme)) {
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

      // 3. 没有恢复命令时，直接打开绑定的工作区目录
      if (hasValidWorkspace) {
        if (Platform.isWindows) {
          await Process.start(
            'explorer.exe',
            <String>[workspace],
            mode: ProcessStartMode.detached,
          );
        } else if (Platform.isMacOS) {
          await Process.start(
            'open',
            <String>[workspace],
            mode: ProcessStartMode.detached,
          );
        } else {
          await Process.start(
            'xdg-open',
            <String>[workspace],
            mode: ProcessStartMode.detached,
          );
        }
        return HarnessJumpResult(
          success: true,
          message: '已打开工作目录：$workspace',
        );
      }

      return const HarnessJumpResult(
        success: false,
        message: '该会话未填写工作目录或恢复命令，可在详情页“编辑绑定”补充',
      );
    } catch (error) {
      return HarnessJumpResult(
        success: false,
        message: '跳转现场失败：$error',
      );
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
      await Process.start(
        'powershell',
        <String>[
          '-NoProfile',
          '-Command',
          "Start-Process '$escaped'",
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
