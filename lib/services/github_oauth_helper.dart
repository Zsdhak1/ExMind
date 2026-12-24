import 'dart:convert';

import 'package:http/http.dart' as http;

import 'github_oauth_helper_web.dart'
    if (dart.library.io) 'github_oauth_helper_io.dart' as impl;

/// 桌面端通过本机 GitHub CLI (`gh auth login --web`) 进行浏览器 OAuth 登录的可取消句柄。
abstract class GhCliWebLoginSession {
  Future<String?> get tokenFuture;
  void cancel();
}

/// 网页端 OAuth 服务端健康探测结果。
class WebOAuthServerStatus {
  const WebOAuthServerStatus({
    required this.reachable,
    required this.configured,
    this.loginUrl,
    this.callbackUrl,
  });

  final bool reachable;
  final bool configured;
  final String? loginUrl;
  final String? callbackUrl;

  static const WebOAuthServerStatus unreachable = WebOAuthServerStatus(
    reachable: false,
    configured: false,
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
