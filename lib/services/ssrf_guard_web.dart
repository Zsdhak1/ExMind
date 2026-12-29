import 'dart:async';

import 'package:http/http.dart' as http;

import 'ssrf_guard.dart';

/// Web 端出站 URI 校验：拦截 localhost、.localhost 及私网/回环/保留 IP 字面量。
Future<String?> validateOutboundUriPlatform(Uri uri) async =>
    SsrfGuard.validateHttpUriSync(uri);

/// Web 端受 SSRF 防护与重定向校验的 GET 请求实现。
Future<SsrfRedirectResponse> sendGetWithRedirectGuardPlatform({
  required Uri initialUri,
  http.Client? client,
  Future<String?> Function(Uri uri)? uriValidator,
  Map<String, String> headers = const <String, String>{},
  Duration timeout = const Duration(seconds: 15),
  int maxRedirects = 3,
}) async {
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
    if (ownsClient && result.response == null) {
      effectiveClient.close();
    } else if (ownsClient && result.response != null) {
      final inner = result.response!;
      var closed = false;
      void closeClient() {
        if (closed) return;
        closed = true;
        effectiveClient.close();
      }

      late final StreamController<List<int>> controller;
      StreamSubscription<List<int>>? sub;
      controller = StreamController<List<int>>(
        onListen: () {
          sub = inner.stream.listen(
            controller.add,
            onError: controller.addError,
            onDone: () {
              closeClient();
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
            closeClient();
          }
        },
      );
      return (
        response: http.StreamedResponse(
          controller.stream,
          inner.statusCode,
          contentLength: inner.contentLength,
          request: inner.request,
          headers: inner.headers,
          isRedirect: inner.isRedirect,
          persistentConnection: inner.persistentConnection,
          reasonPhrase: inner.reasonPhrase,
        ),
        finalUri: result.finalUri,
        blockedReason: result.blockedReason,
        tooManyRedirects: result.tooManyRedirects,
        errorMessage: result.errorMessage,
      );
    }
    return result;
  } catch (_) {
    if (ownsClient) effectiveClient.close();
    rethrow;
  }
}
