import 'github_oauth_helper.dart';

GitHubOAuthHelper createPlatformGitHubOAuthHelper() => _WebGitHubOAuthHelper();

class _WebGitHubOAuthHelper implements GitHubOAuthHelper {
  @override
  bool get supportsDeviceFlow => false;

  @override
  bool get supportsSystemBrowser => false;

  @override
  Future<bool> openUrlInBrowser(Uri uri) async => false;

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
