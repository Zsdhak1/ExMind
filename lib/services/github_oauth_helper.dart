import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'github_oauth_helper_web.dart'
    if (dart.library.io) 'github_oauth_helper_io.dart' as impl;

/// 原生端（Android / Desktop）一键浏览器 OAuth 授权的可取消会话句柄。
class NativeBrowserOAuthSession {
  NativeBrowserOAuthSession({
    required this.sessionId,
    required this.userCode,
    required this.verificationUri,
    required this.tokenFuture,
    required this.triggerImmediatePoll,
    required this.cancel,
  });

  final String sessionId;
  final String userCode;
  final Uri verificationUri;
  Uri get loginUri => verificationUri;
  final Future<String?> tokenFuture;
  final void Function() triggerImmediatePoll;
  final void Function() cancel;
}

/// 桌面端通过本机 GitHub CLI (`gh auth login --web`) 进行浏览器 OAuth 登录的可取消句柄。
abstract class GhCliWebLoginSession {
  Future<String?> get tokenFuture;
  void cancel();
}

/// 网页端 / 原生端 OAuth 服务端健康探测结果。
class WebOAuthServerStatus {
  const WebOAuthServerStatus({
    required this.reachable,
    required this.configured,
    this.nativeSupported = false,
    this.loginUrl,
    this.callbackUrl,
  });

  final bool reachable;
  final bool configured;
  final bool nativeSupported;
  final String? loginUrl;
  final String? callbackUrl;

  static const WebOAuthServerStatus unreachable = WebOAuthServerStatus(
    reachable: false,
    configured: false,
    nativeSupported: false,
  );
}

/// 跨平台 GitHub OAuth 辅助能力：
/// - 桌面端支持本机 GitHub CLI 一键授权与 Device Flow；
/// - 网页端支持标准 OAuth 2.0 授权码弹窗登录（同源服务端交换令牌，密钥不接触浏览器）。
abstract class GitHubOAuthHelper {
  static GitHubOAuthHelper? _shared;
  static GitHubOAuthHelper get instance =>
      _shared ??= impl.createPlatformGitHubOAuthHelper();

  /// 编译时可选注入的 Web OAuth 服务端地址（留空时默认与当前网页同源）。
  static const String defaultWebOAuthServerUrl =
      String.fromEnvironment('EXMIND_GITHUB_OAUTH_SERVER', defaultValue: '');

  /// 原生端（Android / Desktop）默认复用的线上 OAuth 服务端地址。
  static const String defaultNativeOAuthServerUrl = String.fromEnvironment(
    'EXMIND_GITHUB_OAUTH_SERVER',
    defaultValue: 'https://exmind.hljup.cn',
  );

  /// 解析规范化的 Web OAuth 服务端基地址。
  static Uri? resolveWebOAuthBaseUri({
    required String currentOrigin,
    String? overrideBaseUrl,
  }) {
    final raw = (overrideBaseUrl?.trim().isNotEmpty == true)
        ? overrideBaseUrl!.trim()
        : (defaultWebOAuthServerUrl.trim().isNotEmpty
            ? defaultWebOAuthServerUrl.trim()
            : currentOrigin.trim());
    if (raw.isEmpty) return null;
    final parsed = Uri.tryParse(raw);
    if (parsed == null ||
        (parsed.scheme != 'http' && parsed.scheme != 'https') ||
        parsed.host.isEmpty) {
      return null;
    }
    final portSuffix = parsed.hasPort ? ':${parsed.port}' : '';
    return Uri.parse('${parsed.scheme}://${parsed.host}$portSuffix');
  }

  /// 探测 Web OAuth 服务端是否在线且已完成凭据配置。
  Future<WebOAuthServerStatus> checkWebOAuthServer(
    Uri baseUri, {
    http.Client? client,
  }) async {
    final ownsClient = client == null;
    final httpClient = client ?? http.Client();
    try {
      final healthUri = baseUri.resolve('/auth/github/health');
      final resp = await httpClient
          .get(healthUri, headers: const <String, String>{'Accept': 'application/json'})
          .timeout(const Duration(seconds: 4));
      if (resp.statusCode != 200) return WebOAuthServerStatus.unreachable;
      final decoded = jsonDecode(resp.body);
      if (decoded is! Map<String, dynamic> || decoded['ok'] != true) {
        return WebOAuthServerStatus.unreachable;
      }
      return WebOAuthServerStatus(
        reachable: true,
        configured: decoded['configured'] == true,
        nativeSupported: decoded['nativeSupported'] == true,
        loginUrl: decoded['loginUrl'] as String?,
        callbackUrl: decoded['callbackUrl'] as String?,
      );
    } catch (_) {
      return WebOAuthServerStatus.unreachable;
    } finally {
      if (ownsClient) httpClient.close();
    }
  }

  /// 是否支持直接调用 GitHub Device Flow（浏览器端受 github.com CORS 限制）。
  bool get supportsDeviceFlow;

  /// 是否支持 Web OAuth 2.0 弹窗授权码登录。
  bool get supportsWebOAuthPopup;

  /// 是否支持原生端（Android / Desktop）一键系统浏览器 OAuth 登录（服务端交换令牌 + 回调/轮询领取）。
  bool get supportsNativeBrowserOAuth;

  /// 当前是否运行在移动端（Android / iOS）。
  bool get isMobilePlatform;

  /// 原生端默认 OAuth 服务端基地址。
  Uri? get defaultNativeOAuthBaseUri => resolveWebOAuthBaseUri(
        currentOrigin: defaultNativeOAuthServerUrl,
      );

  /// 原生端（如 Android `exmind://auth/...`）回调事件流。
  Stream<Uri> get nativeOAuthCallbackUris => const Stream<Uri>.empty();

  /// 消费原生端在恢复前台瞬间收到的最近一次回调 URI。
  Future<Uri?> consumePendingNativeOAuthCallbackUri() async => null;

  /// 启动原生端浏览器 OAuth 授权：
  /// 1. 向服务端申请短期会话（返回公开 `sessionId`、一次性 `pollSecret`、8 位 `userCode` 与静态 `verificationUrl`）；
  /// 2. 将 `userCode` 展示给用户并由用户主动打开 `verificationUrl` 输入授权码后再跳转 GitHub 官方授权（Client Secret 全程留在服务端）；
  /// 3. 同时监听 `exmind://auth/github/callback` 回调与应用恢复/短周期轮询，第一时间安全领取 Token。
  Future<NativeBrowserOAuthSession> startNativeBrowserOAuth({
    required Uri baseUri,
    http.Client? client,
    Duration timeout = const Duration(minutes: 5),
    Duration? pollIntervalOverride,
    bool autoOpenBrowser = false,
  }) async {
    final ownsClient = client == null;
    final httpClient = client ?? http.Client();
    try {
      final startUri = baseUri.resolve('/auth/github/native/v2/start');
      final startResp = await httpClient
          .post(
            startUri,
            headers: const <String, String>{
              'Accept': 'application/json',
              'Content-Type': 'application/json; charset=utf-8',
            },
            body: jsonEncode(<String, Object?>{
              'platform': isMobilePlatform ? 'android' : 'desktop',
            }),
          )
          .timeout(const Duration(seconds: 12));

      Map<String, dynamic> startData = const <String, dynamic>{};
      try {
        final decoded = jsonDecode(utf8.decode(startResp.bodyBytes));
        if (decoded is Map<String, dynamic>) startData = decoded;
      } catch (_) {}

      if (startResp.statusCode < 200 ||
          startResp.statusCode >= 300 ||
          startData['ok'] != true) {
        final msg = (startData['message'] as String?)?.trim();
        throw Exception(
          (msg != null && msg.isNotEmpty)
              ? msg
              : '无法启动 GitHub OAuth 服务（HTTP ${startResp.statusCode}）',
        );
      }

      final sessionId = (startData['sessionId'] as String? ?? '').trim();
      final pollSecret = (startData['pollSecret'] as String? ?? '').trim();
      final userCode = (startData['userCode'] as String? ?? '').trim();
      final verificationUrlRaw =
          (startData['verificationUrl'] as String? ?? '').trim();
      final verificationUri = Uri.tryParse(verificationUrlRaw);
      if (sessionId.isEmpty ||
          pollSecret.isEmpty ||
          userCode.isEmpty ||
          verificationUri == null ||
          (verificationUri.scheme != 'http' &&
              verificationUri.scheme != 'https') ||
          verificationUri.host.isEmpty) {
        throw Exception('OAuth 服务端返回的会话参数不完整');
      }

      final serverIntervalMs =
          (startData['pollIntervalMs'] as num?)?.toInt() ?? 1200;
      final pollInterval = pollIntervalOverride ??
          Duration(milliseconds: serverIntervalMs.clamp(600, 5000));

      // 清空历史残留回调，避免误触发
      await consumePendingNativeOAuthCallbackUri();

      if (autoOpenBrowser) {
        final opened = await openUrlInBrowser(verificationUri);
        if (!opened) {
          throw Exception('无法打开系统浏览器，请确认设备已安装可用浏览器或改用 Token 登录');
        }
      }

      final completer = Completer<String?>();
      final pollUri = baseUri.resolve('/auth/github/native/poll');
      final pollBody = jsonEncode(<String, Object?>{
        'sessionId': sessionId,
        'pollSecret': pollSecret,
      });

      Timer? pollTimer;
      Timer? timeoutTimer;
      StreamSubscription<Uri>? callbackSub;
      var finished = false;
      var pollInFlight = false;
      var consecutiveNetworkErrors = 0;

      void cleanup() {
        if (finished) return;
        finished = true;
        pollTimer?.cancel();
        timeoutTimer?.cancel();
        unawaited(callbackSub?.cancel());
        if (ownsClient) {
          httpClient.close();
        }
      }

      Future<void> pollOnce() async {
        if (finished || pollInFlight) return;
        pollInFlight = true;
        try {
          final resp = await httpClient
              .post(
                pollUri,
                headers: const <String, String>{
                  'Accept': 'application/json',
                  'Content-Type': 'application/json; charset=utf-8',
                },
                body: pollBody,
              )
              .timeout(const Duration(seconds: 10));
          if (finished) return;
          consecutiveNetworkErrors = 0;

          Map<String, dynamic> data = const <String, dynamic>{};
          try {
            final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
            if (decoded is Map<String, dynamic>) data = decoded;
          } catch (_) {}

          if (resp.statusCode == 404 || resp.statusCode == 410) {
            cleanup();
            if (!completer.isCompleted) {
              completer.completeError(
                Exception(
                  (data['message'] as String?)?.trim().isNotEmpty == true
                      ? data['message'] as String
                      : '登录会话已过期，请重新点击登录',
                ),
              );
            }
            return;
          }

          if (resp.statusCode == 403) {
            cleanup();
            if (!completer.isCompleted) {
              completer.completeError(Exception('登录会话校验失败，请重新点击登录'));
            }
            return;
          }

          if (resp.statusCode != 200) {
            return;
          }

          final status = (data['status'] as String? ?? '').trim();
          if (status == 'authorized') {
            final token = (data['accessToken'] as String? ?? '').trim();
            cleanup();
            if (!completer.isCompleted) {
              if (token.isEmpty) {
                completer.completeError(Exception('服务端未返回有效的 GitHub 访问令牌'));
              } else {
                completer.complete(token);
              }
            }
            return;
          }

          if (status == 'error') {
            final err = (data['error'] as String? ?? '').trim();
            cleanup();
            if (!completer.isCompleted) {
              completer.completeError(
                Exception(err.isEmpty ? 'GitHub 授权未完成' : err),
              );
            }
          }
        } catch (_) {
          // 切到外部浏览器时 Android 可能暂时挂起后台网络，容忍短暂抖动并在切回前台时立即重试
          consecutiveNetworkErrors++;
          if (consecutiveNetworkErrors >= 12 && !finished) {
            cleanup();
            if (!completer.isCompleted) {
              completer.completeError(Exception('与 OAuth 服务端通信中断，请检查网络后重试'));
            }
          }
        } finally {
          pollInFlight = false;
        }
      }

      callbackSub = nativeOAuthCallbackUris.listen((uri) {
        if (finished) return;
        final cbSession = (uri.queryParameters['session'] ?? '').trim();
        if (cbSession.isEmpty || cbSession == sessionId) {
          unawaited(pollOnce());
        }
      });

      pollTimer = Timer.periodic(pollInterval, (_) {
        unawaited(pollOnce());
      });

      timeoutTimer = Timer(timeout, () {
        if (finished) return;
        cleanup();
        if (!completer.isCompleted) {
          completer.completeError(Exception('GitHub 登录超时，请重新点击登录'));
        }
      });

      return NativeBrowserOAuthSession(
        sessionId: sessionId,
        userCode: userCode,
        verificationUri: verificationUri,
        tokenFuture: completer.future,
        triggerImmediatePoll: () {
          if (!finished) {
            unawaited(pollOnce());
          }
        },
        cancel: () {
          if (finished) return;
          cleanup();
          if (!completer.isCompleted) completer.complete(null);
        },
      );
    } catch (_) {
      if (ownsClient) {
        httpClient.close();
      }
      rethrow;
    }
  }

  /// 当前网页源（如 `https://exmind.hljup.cn`）；桌面端为空字符串。
  String get webOrigin;

  /// 是否支持在当前环境打开外部浏览器链接。
  bool get supportsSystemBrowser;

  /// 在系统浏览器或新标签页中打开 URL。
  Future<bool> openUrlInBrowser(Uri uri);

  /// 网页端弹出 GitHub OAuth 授权小窗并等待 `postMessage` 回传 Token。
  /// 用户手动关闭弹窗返回 `null`；弹窗被拦截或授权失败则抛出异常。
  Future<String?> startWebOAuthPopup({
    required Uri loginUri,
    required String expectedOrigin,
    required String nonce,
    Duration timeout = const Duration(minutes: 5),
  });

  /// 取消当前网页端 OAuth 弹窗监听。
  void cancelWebOAuthPopup();

  /// 检测本机是否安装 GitHub CLI (`gh`)。
  Future<bool> isGhCliAvailable();

  /// 读取本机 GitHub CLI 已登录的 OAuth Token（未登录或无 CLI 时返回 null）。
  Future<String?> readGhCliToken();

  /// 启动 `gh auth login --web` 浏览器 OAuth 登录流程（自动捕获一次性授权码并唤起浏览器）。
  Future<GhCliWebLoginSession?> startGhCliWebLogin({
    required void Function(String userCode, String verificationUri) onCodeReady,
    void Function(String statusLine)? onStatus,
  });
}
