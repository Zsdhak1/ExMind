import 'package:http/http.dart' as http;

import 'app_release_update_service.dart';

AppReleasePlatformDelegate createAppReleasePlatformDelegate() =>
    const _WebAppReleasePlatformDelegate();

/// Web 端占位实现（Web 自动更新由 `WebUpdateService` 接管 `/version.json`）。
class _WebAppReleasePlatformDelegate implements AppReleasePlatformDelegate {
  const _WebAppReleasePlatformDelegate();

  @override
  bool get isSupported => false;

  @override
  bool get isWindows => false;

  @override
  bool get isAndroid => false;

  @override
  String get platformLabel => '网页版 (Web)';

  @override
  Future<List<String>> detectArchitectures() async => const <String>[];

  @override
  Future<String> downloadToTempFile({
    required http.Client client,
    required Uri url,
    required String versionTag,
    required String fileName,
    required void Function(int received, int total) onProgress,
    required bool Function() isCancelled,
    bool Function(Uri uri)? validateUri,
  }) async {
    throw UnsupportedError('Web 端不使用原生二进制包更新');
  }

  @override
  Future<String> computeFileSha256(String filePath) async => '';

  @override
  Future<({bool started, String message})> installDownloadedPackage({
    required String packagePath,
    required String versionTag,
  }) async =>
      (started: false, message: 'Web 端由浏览器无感刷新更新');

  @override
  Future<void> deleteTempFile(String path) async {}

  @override
  Future<bool> openReleasePage(Uri uri) async => false;
}
