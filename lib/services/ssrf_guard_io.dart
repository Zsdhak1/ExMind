import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'ssrf_guard.dart';

/// 判断 [InternetAddress] 是否属于本机回环、私网、链路本地、元数据、组播或保留地址段（防 SSRF）。
bool isBlockedInternetAddress(InternetAddress addr) =>
    SsrfGuard.isBlockedIpBytes(addr.rawAddress);

String _stripHostBrackets(String host) {
  var cleanHost = host.trim();
  if (cleanHost.startsWith('[') && cleanHost.endsWith(']')) {
    cleanHost = cleanHost.substring(1, cleanHost.length - 1);
  }
  return cleanHost;
}

Future<({InternetAddress? pinnedAddress, String? blockedReason})>
    _resolveAndValidatePinnedAddress(Uri uri) async {
  final syncBlocked = SsrfGuard.validateHttpUriSync(uri);
  if (syncBlocked != null) {
    return (pinnedAddress: null, blockedReason: syncBlocked);
  }

  final cleanHost = _stripHostBrackets(uri.host);
  final literal = InternetAddress.tryParse(cleanHost);
  if (literal != null) {
    if (isBlockedInternetAddress(literal)) {
      return (
        pinnedAddress: null,
        blockedReason: '已拦截访问内网或保留 IP 地址（SSRF 防护）',
      );
    }
    return (pinnedAddress: literal, blockedReason: null);
  }

  final List<InternetAddress> addrs;
  try {
    addrs = await InternetAddress.lookup(cleanHost)
        .timeout(const Duration(seconds: 5));
  } on TimeoutException {
    return (pinnedAddress: null, blockedReason: '域名解析超时');
  } catch (e) {
    return (pinnedAddress: null, blockedReason: '域名解析失败：$e');
  }
  if (addrs.isEmpty) {
    return (pinnedAddress: null, blockedReason: '未能解析目标域名地址');
  }
  for (final addr in addrs) {
    if (isBlockedInternetAddress(addr)) {
      return (
        pinnedAddress: null,
        blockedReason: '已拦截访问内网或保留 IP 地址（SSRF 防护）',
      );
    }
  }
  return (pinnedAddress: addrs.first, blockedReason: null);
}

/// IO 端出站 URI 校验：同步主机/IP 字面量检查 + DNS 解析结果全量检查。
Future<String?> validateOutboundUriPlatform(Uri uri) async {
  final resolved = await _resolveAndValidatePinnedAddress(uri);
  return resolved.blockedReason;
}

HttpClient _createPinnedHttpClient({
  required InternetAddress pinnedAddress,
  required Duration timeout,
}) {
  final httpClient = HttpClient()..connectionTimeout = timeout;
  httpClient.findProxy = (_) => 'DIRECT';
  httpClient.connectionFactory =
      (Uri connUri, String? proxyHost, int? proxyPort) async {
    final port = connUri.hasPort
        ? connUri.port
        : (connUri.scheme.toLowerCase() == 'https' ? 443 : 80);
    if (connUri.scheme.toLowerCase() != 'https') {
      return Socket.startConnect(pinnedAddress, port);
    }
    final cleanHost = _stripHostBrackets(connUri.host);
    final rawTask = await Socket.startConnect(pinnedAddress, port);
    var cancelled = false;
    Socket? rawSocket;
    final securedFuture = rawTask.socket.then((socket) async {
      rawSocket = socket;
      if (cancelled) {
        socket.destroy();
        throw const SocketException('Connection cancelled');
      }
      try {
        final secured = await SecureSocket.secure(socket, host: cleanHost);
        if (cancelled) {
          secured.destroy();
          throw const SocketException('Connection cancelled');
        }
        return secured;
      } catch (_) {
        socket.destroy();
        rethrow;
      }
    });
    return ConnectionTask.fromSocket(
      securedFuture,
      () {
        cancelled = true;
        rawTask.cancel();
        rawSocket?.destroy();
      },
    );
  };
  return httpClient;
}

http.StreamedResponse _wrapResponseWithCleanup(
  http.StreamedResponse inner,
  void Function() cleanup,
) {
  var cleaned = false;
  void runCleanup() {
    if (cleaned) return;
    cleaned = true;
    cleanup();
  }

  late final StreamController<List<int>> controller;
  StreamSubscription<List<int>>? sub;
  controller = StreamController<List<int>>(
    onListen: () {
      sub = inner.stream.listen(
        controller.add,
        onError: (Object error, StackTrace stackTrace) {
          controller.addError(error, stackTrace);
        },
        onDone: () {
          runCleanup();
          if (!controller.isClosed) {
            controller.close();
          }
        },
        cancelOnError: false,
      );
    },
    onPause: () => sub?.pause(),
    onResume: () => sub?.resume(),
    onCancel: () async {
      try {
        await sub?.cancel();
      } finally {
        runCleanup();
      }
    },
  );

  return http.StreamedResponse(
    controller.stream,
    inner.statusCode,
    contentLength: inner.contentLength,
    request: inner.request,
    headers: inner.headers,
    isRedirect: inner.isRedirect,
    persistentConnection: inner.persistentConnection,
    reasonPhrase: inner.reasonPhrase,
  );
}

/// IO 端受 SSRF 防护与重定向校验的 GET 请求实现。
///
/// 生产调用（未注入 [client] 与 [uriValidator]）会逐跳执行 DNS 单次解析并固定
/// 实际 TCP/TLS 连接至已校验的 [InternetAddress]，防止 DNS rebinding 绕过。
Future<SsrfRedirectResponse> sendGetWithRedirectGuardPlatform({
  required Uri initialUri,
  http.Client? client,
  Future<String?> Function(Uri uri)? uriValidator,
  Map<String, String> headers = const <String, String>{},
  Duration timeout = const Duration(seconds: 15),
  int maxRedirects = 3,
}) async {
  if (client != null || uriValidator != null) {
    final ownsClient = client == null;
    final effectiveClient = client ?? http.Client();
    try {
      final result = await SsrfGuard.sendGetWithClient(
        initialUri: initialUri,
        client: effectiveClient,
        uriValidator: uriValidator ?? validateOutboundUriPlatform,
        headers: headers,
        timeout: timeout,
        maxRedirects: maxRedirects,
      );
      if (ownsClient) {
        if (result.response == null) {
          effectiveClient.close();
        } else {
          return (
            response: _wrapResponseWithCleanup(
              result.response!,
              effectiveClient.close,
            ),
            finalUri: result.finalUri,
            blockedReason: result.blockedReason,
            tooManyRedirects: result.tooManyRedirects,
            errorMessage: result.errorMessage,
          );
        }
      }
      return result;
    } catch (_) {
      if (ownsClient) effectiveClient.close();
      rethrow;
    }
  }

  var currentUri = initialUri;
  for (var hop = 0; hop <= maxRedirects; hop++) {
    final resolved = await _resolveAndValidatePinnedAddress(currentUri);
    if (resolved.blockedReason != null || resolved.pinnedAddress == null) {
      return (
        response: null,
        finalUri: currentUri,
        blockedReason: resolved.blockedReason ?? '未能解析目标域名地址',
        tooManyRedirects: false,
        errorMessage: null,
      );
    }

    final hopHttpClient = _createPinnedHttpClient(
      pinnedAddress: resolved.pinnedAddress!,
      timeout: timeout,
    );
    final hopClient = IOClient(hopHttpClient);
    var handoffToCaller = false;
    try {
      final request = http.Request('GET', currentUri)..followRedirects = false;
      if (headers.isNotEmpty) {
        request.headers.addAll(headers);
      }
      final resp = await hopClient.send(request).timeout(timeout);
      if (SsrfGuard.isRedirectStatusCode(resp.statusCode)) {
        SsrfGuard.discardStream(resp.stream);
        final next = SsrfGuard.resolveRedirectTarget(
          currentUri: currentUri,
          locationHeader: resp.headers['location'],
          hop: hop,
          maxRedirects: maxRedirects,
        );
        if (next.nextUri == null) {
          return (
            response: null,
            finalUri: currentUri,
            blockedReason: null,
            tooManyRedirects: next.tooManyRedirects,
            errorMessage: next.errorMessage,
          );
        }
        currentUri = next.nextUri!;
        continue;
      }

      handoffToCaller = true;
      return (
        response: _wrapResponseWithCleanup(
          resp,
          () => hopHttpClient.close(force: true),
        ),
        finalUri: currentUri,
        blockedReason: null,
        tooManyRedirects: false,
        errorMessage: null,
      );
    } finally {
      if (!handoffToCaller) {
        hopHttpClient.close(force: true);
      }
    }
  }

  return (
    response: null,
    finalUri: currentUri,
    blockedReason: null,
    tooManyRedirects: true,
    errorMessage: null,
  );
}
