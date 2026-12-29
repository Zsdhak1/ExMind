import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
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
  IoHarnessBridgeService({
    Future<bool> Function(Uri)? openThread,
    Set<String> allowedOrigins = const <String>{},
  })  : _openThread = openThread ?? _launchThread,
        _allowedOrigins = allowedOrigins
            .map(_normalizeOrigin)
            .whereType<String>()
            .toSet();

  final Future<bool> Function(Uri) _openThread;
  final Set<String> _allowedOrigins;

  static Future<bool> _launchThread(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);

  static const int _maxRequestBodyBytes = 2 * 1024 * 1024;
  static const int _maxSseClients = 32;
  static const int _authTokenByteLength = 32;
  static const Duration _bodyReadTimeout = Duration(seconds: 15);
  static final RegExp _controlCharRegex = RegExp(r'[\x00-\x1F\x7F]');

  HttpServer? _server;
  HarnessBridgeCallbacks? _callbacks;
  HarnessServerState _state = HarnessServerState.stopped;
  int _activePort = HarnessBridgeService.defaultPort;
  String? _lastError;
  String? _authToken;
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
  String? get authToken => _authToken;

  static String _generateBearerToken() {
    final random = Random.secure();
    final bytes = Uint8List(_authTokenByteLength);
    for (var i = 0; i < bytes.length; i++) {
      bytes[i] = random.nextInt(256);
    }
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  static bool _constantTimeEquals(String a, String b) {
    final aBytes = utf8.encode(a);
    final bBytes = utf8.encode(b);
    final maxLen =
        aBytes.length > bBytes.length ? aBytes.length : bBytes.length;
    var diff = aBytes.length ^ bBytes.length;
    for (var i = 0; i < maxLen; i++) {
      final x = i < aBytes.length ? aBytes[i] : 0;
      final y = i < bBytes.length ? bBytes[i] : 0;
      diff |= x ^ y;
    }
    return diff == 0;
  }

  static String? _normalizeOrigin(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return null;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return null;
    if (uri.userInfo.isNotEmpty ||
        uri.path.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      return null;
    }
    final host = uri.host.toLowerCase();
    final formattedHost = host.contains(':') ? '[$host]' : host;
    return '$scheme://$formattedHost:${uri.port}';
  }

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
      _authToken = _generateBearerToken();
      _state = HarnessServerState.running;
      unawaited(_serve(server));
    } catch (error) {
      _authToken = null;
      _state = HarnessServerState.error;
      _lastError = '无法监听 127.0.0.1:$safePort（可能已被其他程序占用）：$error';
    }
  }

  final Map<HttpResponse, Future<void>> _sseFlushQueues =
      <HttpResponse, Future<void>>{};

  void _safeCloseSseClient(HttpResponse client) {
    _sseClients.remove(client);
    _sseFlushQueues.remove(client);
    try {
      unawaited(client.close().catchError((_) {}));
    } catch (_) {
      // 忽略已关闭或处于绑定态的 StreamSink 同步异常
    }
  }

  void _sendSseFrame(HttpResponse client, String frame) {
    final previous = _sseFlushQueues[client] ?? Future<void>.value();
    late final Future<void> next;
    next = previous.then((_) async {
      if (!_sseClients.contains(client)) return;
      try {
        client.write(frame);
        await client.flush();
      } catch (_) {
        _safeCloseSseClient(client);
      } finally {
        if (identical(_sseFlushQueues[client], next)) {
          _sseFlushQueues.remove(client);
        }
      }
    });
    _sseFlushQueues[client] = next;
  }

  @override
  void publishEvent(Map<String, dynamic> event) {
    if (_sseClients.isEmpty) return;
    final frame = 'event: change\ndata: ${jsonEncode(event)}\n\n';
    for (final client in List<HttpResponse>.from(_sseClients)) {
      _sendSseFrame(client, frame);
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
        _sendSseFrame(client, ': heartbeat\n\n');
      }
    });
  }

  @override
  Future<void> stop() async {
    _sseHeartbeatTimer?.cancel();
    _sseHeartbeatTimer = null;
    final clients = List<HttpResponse>.from(_sseClients);
    _sseClients.clear();
    _sseFlushQueues.clear();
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
    _authToken = null;
    _state = HarnessServerState.stopped;
  }

  Future<void> _serve(HttpServer server) async {
    await for (final request in server) {
      unawaited(_dispatchRequest(request));
    }
  }

  Future<void> _dispatchRequest(HttpRequest request) async {
    try {
      await _handleRequest(request);
    } on _PayloadTooLargeException {
      await _tryWriteErrorResponse(
        request.response,
        HttpStatus.requestEntityTooLarge,
        const <String, dynamic>{
          'ok': false,
          'error': 'Request body exceeds 2 MB limit',
        },
        closeConnection: true,
      );
    } on TimeoutException {
      await _tryWriteErrorResponse(
        request.response,
        HttpStatus.requestTimeout,
        const <String, dynamic>{
          'ok': false,
          'error': 'Request body read timeout',
        },
        closeConnection: true,
      );
    } catch (error) {
      await _tryWriteErrorResponse(
        request.response,
        HttpStatus.internalServerError,
        <String, dynamic>{'ok': false, 'error': error.toString()},
      );
    }
  }

  Future<void> _tryWriteErrorResponse(
    HttpResponse response,
    int statusCode,
    Object payload, {
    bool closeConnection = false,
  }) async {
    try {
      if (closeConnection) {
        response.persistentConnection = false;
      }
      await _writeJson(response, statusCode, payload);
    } catch (_) {
      try {
        await response.close();
      } catch (_) {}
    }
  }

  bool _isAllowedLocalHost(HttpRequest request) {
    final raw = request.headers.value('host')?.trim();
    if (raw == null || raw.isEmpty) return false;
    String host;
    if (raw.startsWith('[')) {
      final closeBracket = raw.indexOf(']');
      if (closeBracket <= 1) return false;
      host = raw.substring(1, closeBracket);
      final rest = raw.substring(closeBracket + 1);
      if (rest.isNotEmpty && !RegExp(r'^:\d+$').hasMatch(rest)) return false;
    } else {
      final firstColon = raw.indexOf(':');
      final lastColon = raw.lastIndexOf(':');
      if (firstColon != lastColon) {
        host = raw;
      } else if (firstColon >= 0) {
        host = raw.substring(0, firstColon);
        final portPart = raw.substring(firstColon + 1);
        if (portPart.isNotEmpty && !RegExp(r'^\d+$').hasMatch(portPart)) {
          return false;
        }
      } else {
        host = raw;
      }
    }
    final normalized = host.toLowerCase();
    return normalized == 'localhost' ||
        normalized == '127.0.0.1' ||
        normalized == '::1';
  }

  bool _isAllowedLocalOrigin(HttpRequest request) {
    final origin = request.headers.value('origin')?.trim();
    if (origin == null || origin.isEmpty) return true;
    if (_allowedOrigins.isEmpty) return false;
    final normalized = _normalizeOrigin(origin);
    if (normalized == null) return false;
    return _allowedOrigins.contains(normalized);
  }

  bool _hasValidBearerToken(HttpRequest request) {
    final expected = _authToken;
    if (expected == null || expected.isEmpty) return false;
    final raw = request.headers.value(HttpHeaders.authorizationHeader);
    if (raw == null) return false;
    final trimmed = raw.trim();
    const prefix = 'bearer ';
    if (trimmed.length <= prefix.length) return false;
    if (trimmed.substring(0, prefix.length).toLowerCase() != prefix) {
      return false;
    }
    final provided = trimmed.substring(prefix.length).trim();
    if (provided.isEmpty) return false;
    return _constantTimeEquals(provided, expected);
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final response = request.response;
    if (!_isAllowedLocalHost(request)) {
      await _writeJson(
        response,
        HttpStatus.forbidden,
        const <String, dynamic>{'ok': false, 'error': 'Forbidden non-local host'},
      );
      return;
    }
    if (!_isAllowedLocalOrigin(request)) {
      await _writeJson(
        response,
        HttpStatus.forbidden,
        const <String, dynamic>{'ok': false, 'error': 'Forbidden origin'},
      );
      return;
    }

    final origin = request.headers.value('origin')?.trim();
    if (origin != null && origin.isNotEmpty) {
      response.headers.set('Access-Control-Allow-Origin', origin);
      response.headers.set('Vary', 'Origin');
      response.headers.set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
      response.headers.set(
        'Access-Control-Allow-Headers',
        'Authorization, Content-Type, Accept, Mcp-Session-Id',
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
      final revInfo = callbacks.getRevisionInfo?.call() ?? const <String, dynamic>{};
      await _writeJson(response, HttpStatus.ok, <String, dynamic>{
        'ok': true,
        'service': ExMindMcpProtocol.serverName,
        'version': ExMindMcpProtocol.serverVersion,
        'port': _activePort,
        'capabilities': ExMindMcpProtocol.serverCapabilities,
        'revision': revInfo['revision'] ?? 0,
        'bootId': ?revInfo['bootId'],
      });
      return;
    }

    if (!_hasValidBearerToken(request)) {
      response.headers.set(
        HttpHeaders.wwwAuthenticateHeader,
        'Bearer realm="${ExMindMcpProtocol.serverName}"',
      );
      await _writeJson(
        response,
        HttpStatus.unauthorized,
        const <String, dynamic>{'ok': false, 'error': 'Unauthorized'},
      );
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
      if (_sseClients.length >= _maxSseClients) {
        await _writeJson(
          response,
          HttpStatus.serviceUnavailable,
          const <String, dynamic>{'ok': false, 'error': 'Too many SSE clients'},
        );
        return;
      }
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
    await for (final chunk in request.timeout(_bodyReadTimeout)) {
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
    } on TimeoutException {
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
          if (_controlCharRegex.hasMatch(command) ||
              ((scheme == 'http' || scheme == 'https') && uri.host.isEmpty)) {
            return const HarnessJumpResult(
              success: false,
              message: '会话链接包含非法字符或缺少主机名，已拒绝唤起',
            );
          }
          await _launchUri(uri.toString());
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
    final ok = await launchUrl(
      Uri.parse(uri),
      mode: LaunchMode.externalApplication,
    );
    if (!ok) {
      throw StateError('无法打开目标链接：$uri');
    }
  }
}
