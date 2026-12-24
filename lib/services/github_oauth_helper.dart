import 'github_oauth_helper_web.dart'
    if (dart.library.io) 'github_oauth_helper_io.dart' as impl;

/// 桌面端通过本机 GitHub CLI (`gh auth login --web`) 进行浏览器 OAuth 登录的可取消句柄。
abstract class GhCliWebLoginSession {
  Future<String?> get tokenFuture;
  void cancel();
}

/// 跨平台 GitHub OAuth 辅助能力（桌面端支持浏览器拉起与 GitHub CLI 一键免配置登录，Web 端安全降级）。
abstract class GitHubOAuthHelper {
  static GitHubOAuthHelper? _shared;
  static GitHubOAuthHelper get instance =>
      _shared ??= impl.createPlatformGitHubOAuthHelper();

  /// 是否支持直接调用 GitHub Device Flow（浏览器端受 github.com CORS 限制）。
  bool get supportsDeviceFlow;

  /// 是否支持在当前环境唤起系统浏览器。
  bool get supportsSystemBrowser;

  /// 在系统默认浏览器中打开 URL。
  Future<bool> openUrlInBrowser(Uri uri);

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
