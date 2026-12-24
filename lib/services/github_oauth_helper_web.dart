import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;

import 'package:web/web.dart' as web;

import 'github_oauth_helper.dart';

GitHubOAuthHelper createPlatformGitHubOAuthHelper() => _WebGitHubOAuthHelper();

class _WebGitHubOAuthHelper extends GitHubOAuthHelper {
  void Function()? _cancelActive;

  @override
  bool get supportsDeviceFlow => false;

  @override
  bool get supportsWebOAuthPopup => true;

  @override
  String get webOrigin => web.window.location.origin;

  @override
  bool get supportsSystemBrowser => true;

  @override
  Future<bool> openUrlInBrowser(Uri uri) async {
    if (uri.scheme != 'http' && uri.scheme != 'https') return false;
    final opened = web.window.open(
      uri.toString(),
      '_blank',
      'noopener,noreferrer',
    );
    return opened != null;
  }

  @override
  Future<String?> startWebOAuthPopup({
    required Uri loginUri,
    required String expectedOrigin,
    required String nonce,
    Duration timeout = const Duration(minutes: 5),
  }) {
    cancelWebOAuthPopup();

    const popupW = 620;
    const popupH = 740;
    final screenLeft = web.window.screenX;
    final screenTop = web.window.screenY;
    final outerW = web.window.outerWidth > 0 ? web.window.outerWidth : 1280;
    final outerH = web.window.outerHeight > 0 ? web.window.outerHeight : 860;
    final left = math.max(0, screenLeft + ((outerW - popupW) ~/ 2));
    final top = math.max(0, screenTop + ((outerH - popupH) ~/ 2));

    final features =
        'popup=yes,width=$popupW,height=$popupH,left=$left,top=$top,resizable=yes,scrollbars=yes';
    final popup = web.window.open(
      loginUri.toString(),
      'exmind_github_oauth',
      features,
    );
    if (popup == null) {
      return Future<String?>.error(
        Exception('浏览器拦截了 GitHub 登录弹窗，请允许弹出窗口后重试'),
      );
    }

    final completer = Completer<String?>();
    Timer? closedPollTimer;
    Timer? timeoutTimer;
    var finished = false;
    late final JSFunction jsMessageListener;
    late final void Function() cancelFn;

    void cleanup({bool closePopup = false}) {
      if (finished) return;
      finished = true;
      closedPollTimer?.cancel();
      timeoutTimer?.cancel();
      web.window.removeEventListener('message', jsMessageListener);
      if (identical(_cancelActive, cancelFn)) {
        _cancelActive = null;
      }
      if (closePopup) {
        try {
          if (!popup.closed) popup.close();
        } catch (_) {}
      }
    }

    cancelFn = () {
      if (finished) return;
      cleanup(closePopup: true);
      if (!completer.isCompleted) completer.complete(null);
    };

    jsMessageListener = ((web.Event rawEvent) {
      if (finished) return;
      final event = rawEvent as web.MessageEvent;
      if (event.origin != expectedOrigin) return;

      final dartData = event.data.dartify();
      if (dartData is! Map) return;
      if (dartData['type'] != 'exmind_github_oauth') return;

      final msgNonce = dartData['nonce']?.toString() ?? '';
      if (nonce.isNotEmpty && msgNonce != nonce) return;

      final ok = dartData['ok'] == true;
      cleanup(closePopup: false);
      if (ok) {
        final token = dartData['accessToken']?.toString().trim() ?? '';
        if (token.isEmpty) {
          completer.completeError(Exception('服务端未返回有效的 GitHub 访问令牌'));
        } else {
          completer.complete(token);
        }
      } else {
        final err = dartData['error']?.toString().trim();
        completer.completeError(
          Exception((err == null || err.isEmpty) ? 'GitHub 授权未完成' : err),
        );
      }
    }).toJS;

    _cancelActive = cancelFn;
    web.window.addEventListener('message', jsMessageListener);

    closedPollTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (finished) return;
      try {
        if (popup.closed) {
          cleanup(closePopup: false);
          if (!completer.isCompleted) completer.complete(null);
        }
      } catch (_) {}
    });

    timeoutTimer = Timer(timeout, () {
      if (finished) return;
      cleanup(closePopup: true);
      if (!completer.isCompleted) {
        completer.completeError(Exception('GitHub 登录超时，请重新点击登录'));
      }
    });

    return completer.future;
  }

  @override
  void cancelWebOAuthPopup() {
    final fn = _cancelActive;
    _cancelActive = null;
    fn?.call();
  }

  @override
  Future<bool> isGhCliAvailable() async => false;

  @override
  Future<String?> readGhCliToken() async => null;

  @override
  Future<GhCliWebLoginSession?> startGhCliWebLogin({
    required void Function(String userCode, String verificationUri) onCodeReady,
    void Function(String statusLine)? onStatus,
  }) async =>
      null;
}
