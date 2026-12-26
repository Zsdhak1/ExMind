import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:math' as math;

import 'package:web/web.dart' as web;

import 'github_oauth_helper.dart';

GitHubOAuthHelper createPlatformGitHubOAuthHelper() => _WebGitHubOAuthHelper();

class _WebGitHubOAuthHelper extends GitHubOAuthHelper {
  static const String _channelName = 'exmind_github_oauth';
  static const String _storageKeyPrefix = 'exmind_github_oauth_result_';

  _WebGitHubOAuthHelper() {
    _purgeStaleOAuthStorageKeys();
  }

  void Function()? _cancelActive;

  void _purgeStaleOAuthStorageKeys() {
    try {
      final storage = web.window.localStorage;
      final staleKeys = <String>[];
      for (var i = 0; i < storage.length; i++) {
        final key = storage.key(i);
        if (key != null && key.startsWith(_storageKeyPrefix)) {
          staleKeys.add(key);
        }
      }
      for (final key in staleKeys) {
        storage.removeItem(key);
      }
    } catch (_) {}
  }

  @override
  bool get supportsDeviceFlow => false;

  @override
  bool get supportsWebOAuthPopup => true;

  @override
  bool get supportsNativeBrowserOAuth => false;

  @override
  bool get isMobilePlatform => false;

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
    _purgeStaleOAuthStorageKeys();

    const popupW = 620;
    const popupH = 740;
    final screenLeft = web.window.screenX;
    final screenTop = web.window.screenY;
    final outerW = web.window.outerWidth > 0 ? web.window.outerWidth : 1280;
    final outerH = web.window.outerHeight > 0 ? web.window.outerHeight : 860;
    final left = math.max(0, screenLeft + ((outerW - popupW) ~/ 2));
    final top = math.max(0, screenTop + ((outerH - popupH) ~/ 2));

    final storageKey = '$_storageKeyPrefix${nonce.isEmpty ? 'latest' : nonce}';

    final completer = Completer<String?>();
    Timer? storagePollTimer;
    Timer? timeoutTimer;
    web.BroadcastChannel? broadcastChannel;
    var finished = false;
    late final JSFunction jsMessageListener;
    late final JSFunction jsBroadcastListener;
    late final JSFunction jsStorageListener;
    late final void Function() cancelFn;
    web.Window? popup;

    void cleanup({bool closePopup = false}) {
      if (finished) return;
      finished = true;
      storagePollTimer?.cancel();
      timeoutTimer?.cancel();
      web.window.removeEventListener('message', jsMessageListener);
      web.window.removeEventListener('storage', jsStorageListener);
      final channel = broadcastChannel;
      if (channel != null) {
        try {
          channel.removeEventListener('message', jsBroadcastListener);
          channel.close();
        } catch (_) {}
      }
      try {
        web.window.localStorage.removeItem(storageKey);
      } catch (_) {}
      if (identical(_cancelActive, cancelFn)) {
        _cancelActive = null;
      }
      final popupRef = popup;
      if (closePopup && popupRef != null) {
        try {
          if (!popupRef.closed) popupRef.close();
        } catch (_) {}
      }
    }

    void handlePayloadMap(Map<Object?, Object?> payload) {
      if (finished) return;
      if (payload['type'] != 'exmind_github_oauth') return;
      final msgNonce = payload['nonce']?.toString() ?? '';
      if (nonce.isNotEmpty && msgNonce != nonce) return;

      final ok = payload['ok'] == true;
      cleanup(closePopup: false);
      if (ok) {
        final token = payload['accessToken']?.toString().trim() ?? '';
        if (token.isEmpty) {
          completer.completeError(Exception('服务端未返回有效的 GitHub 访问令牌'));
        } else {
          completer.complete(token);
        }
      } else {
        final err = payload['error']?.toString().trim();
        completer.completeError(
          Exception((err == null || err.isEmpty) ? 'GitHub 授权未完成' : err),
        );
      }
    }

    void tryConsumeStorageValue(String? rawJson) {
      if (finished || rawJson == null || rawJson.isEmpty) return;
      try {
        final decoded = jsonDecode(rawJson);
        if (decoded is Map) {
          handlePayloadMap(decoded);
        }
      } catch (_) {}
    }

    cancelFn = () {
      if (finished) return;
      cleanup(closePopup: true);
      if (!completer.isCompleted) completer.complete(null);
    };

    // 通道 1：window.postMessage（适用于 window.opener 未被 IdP COOP 切断的场景）
    jsMessageListener = ((web.Event rawEvent) {
      if (finished) return;
      final event = rawEvent as web.MessageEvent;
      if (event.origin != expectedOrigin) return;
      final dartData = event.data.dartify();
      if (dartData is Map) {
        handlePayloadMap(dartData);
      }
    }).toJS;

    // 通道 2：同源 BroadcastChannel（即使 github.com 的 COOP: same-origin 切断了 window.opener 仍可靠送达）
    jsBroadcastListener = ((web.Event rawEvent) {
      if (finished) return;
      final event = rawEvent as web.MessageEvent;
      final dartData = event.data.dartify();
      if (dartData is Map) {
        handlePayloadMap(dartData);
      }
    }).toJS;

    // 通道 3：同源 localStorage 事件与短周期兜底读取（读完立即清除，不残留 Token）
    jsStorageListener = ((web.Event rawEvent) {
      if (finished) return;
      final event = rawEvent as web.StorageEvent;
      if (event.key != storageKey) return;
      tryConsumeStorageValue(event.newValue);
    }).toJS;

    _cancelActive = cancelFn;
    web.window.addEventListener('message', jsMessageListener);
    web.window.addEventListener('storage', jsStorageListener);
    try {
      broadcastChannel = web.BroadcastChannel(_channelName);
      broadcastChannel.addEventListener('message', jsBroadcastListener);
    } catch (_) {
      broadcastChannel = null;
    }

    // 在注册好全部监听通道后再打开弹窗，避免竞态丢消息
    final features =
        'popup=yes,width=$popupW,height=$popupH,left=$left,top=$top,resizable=yes,scrollbars=yes';
    popup = web.window.open(
      loginUri.toString(),
      'exmind_github_oauth',
      features,
    );
    if (popup == null) {
      cleanup(closePopup: false);
      return Future<String?>.error(
        Exception('浏览器拦截了 GitHub 登录弹窗，请允许弹出窗口后重试'),
      );
    }

    // 注意：不轮询 popup.closed，因为 github.com 的 COOP: same-origin 会让 Chrome 在弹窗跳转到 GitHub 时
    // 将主窗口侧的 popup.closed 误报为 true；改为轮询一次性 localStorage 键并在对话框提供显式「取消授权」。
    storagePollTimer = Timer.periodic(const Duration(milliseconds: 400), (_) {
      if (finished) return;
      try {
        final raw = web.window.localStorage.getItem(storageKey);
        if (raw != null && raw.isNotEmpty) {
          tryConsumeStorageValue(raw);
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
