import 'dart:convert';
import 'dart:typed_data';

import 'package:exmind/services/app_release_update_service.dart';
import 'package:exmind/services/app_version_info.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _FakePlatformDelegate implements AppReleasePlatformDelegate {
  _FakePlatformDelegate({
    this.isWindows = true,
    this.fakePayload,
  });

  @override
  bool get isSupported => true;
  @override
  final bool isWindows;
  @override
  bool get isAndroid => !isWindows;
  final Uint8List? fakePayload;

  String? lastInstalledPath;
  bool installCalled = false;
  Uri? openedPageUri;

  @override
  String get platformLabel => isWindows ? 'Windows 桌面版' : 'Android 版';

  @override
  Future<List<String>> detectArchitectures() async =>
      isWindows ? const <String>['x64'] : const <String>['arm64-v8a'];

  @override
  Future<String> downloadToTempFile({
    required http.Client client,
    required Uri url,
    required String versionTag,
    required String fileName,
    required void Function(int received, int total) onProgress,
    required bool Function() isCancelled,
  }) async {
    final bytes = fakePayload ?? Uint8List.fromList(utf8.encode('fake-zip-payload'));
    onProgress(bytes.length ~/ 2, bytes.length);
    if (isCancelled()) throw StateError('cancelled');
    onProgress(bytes.length, bytes.length);
    return '/tmp/$versionTag/$fileName';
  }

  @override
  Future<String> computeFileSha256(String filePath) async {
    final bytes = fakePayload ?? Uint8List.fromList(utf8.encode('fake-zip-payload'));
    return AppReleaseUpdateService.sha256HexOfBytes(bytes);
  }

  @override
  Future<({bool started, String message})> installDownloadedPackage({
    required String packagePath,
    required String versionTag,
  }) async {
    installCalled = true;
    lastInstalledPath = packagePath;
    return (started: true, message: '已启动更新安装');
  }

  @override
  Future<bool> openReleasePage(Uri uri) async {
    openedPageUri = uri;
    return true;
  }
}

void main() {
  group('AppReleaseUpdateService SemVer & Asset Selection', () {
    test('SemVer 比对正确处理主次修订号、前导 v、构建后缀与预发布版', () {
      expect(AppReleaseUpdateService.compareSemVer('v1.1.0', '1.0.0'), greaterThan(0));
      expect(AppReleaseUpdateService.compareSemVer('1.2.0', '1.1.9'), greaterThan(0));
      expect(AppReleaseUpdateService.compareSemVer('2.0.0', '1.99.99'), greaterThan(0));
      expect(AppReleaseUpdateService.compareSemVer('1.0.0+12', 'v1.0.0'), equals(0));
      expect(AppReleaseUpdateService.compareSemVer('1.1.0', '1.1.0-rc.1'), greaterThan(0));
      expect(AppReleaseUpdateService.compareSemVer('1.0.0-beta.1', '1.0.0'), lessThan(0));
      expect(AppReleaseUpdateService.compareSemVer('0.9.8', '1.0.0'), lessThan(0));
    });

    test('多架构资产选择：Windows 优先匹配便携更新 zip，Android 按设备 ABI 顺序匹配 split APK', () {
      const assets = <ReleaseAssetInfo>[
        ReleaseAssetInfo(
          name: 'ExMind-v1.2.0-windows-x64-setup.exe',
          downloadUrl: 'https://example.com/win-setup.exe',
          sizeBytes: 18000000,
        ),
        ReleaseAssetInfo(
          name: 'ExMind-v1.2.0-windows-x64.zip',
          downloadUrl: 'https://example.com/win-x64.zip',
          sizeBytes: 16000000,
        ),
        ReleaseAssetInfo(
          name: 'ExMind-v1.2.0-android-armeabi-v7a.apk',
          downloadUrl: 'https://example.com/android-v7a.apk',
          sizeBytes: 22000000,
        ),
        ReleaseAssetInfo(
          name: 'ExMind-v1.2.0-android-arm64-v8a.apk',
          downloadUrl: 'https://example.com/android-arm64.apk',
          sizeBytes: 24000000,
        ),
        ReleaseAssetInfo(
          name: 'ExMind-v1.2.0-android-universal.apk',
          downloadUrl: 'https://example.com/android-universal.apk',
          sizeBytes: 42000000,
        ),
      ];

      final winMatch = AppReleaseUpdateService.selectBestAsset(
        assets: assets,
        isWindows: true,
        isAndroid: false,
        architectures: const <String>['x64'],
      );
      expect(winMatch?.name, 'ExMind-v1.2.0-windows-x64.zip');

      final arm64Match = AppReleaseUpdateService.selectBestAsset(
        assets: assets,
        isWindows: false,
        isAndroid: true,
        architectures: const <String>['arm64-v8a', 'armeabi-v7a'],
      );
      expect(arm64Match?.name, 'ExMind-v1.2.0-android-arm64-v8a.apk');

      final fallbackUniversal = AppReleaseUpdateService.selectBestAsset(
        assets: assets,
        isWindows: false,
        isAndroid: true,
        architectures: const <String>['riscv64'],
      );
      expect(fallbackUniversal?.name, 'ExMind-v1.2.0-android-universal.apk');
    });

    test('完整检测 -> SHA256 校验 -> beforeInstall 保存回调 -> 启动安装闭环', () async {
      final payload = Uint8List.fromList(utf8.encode('valid-windows-release-zip'));
      final expectedSha = AppReleaseUpdateService.sha256HexOfBytes(payload);

      final client = MockClient((req) async {
        if (req.url.path.endsWith('/releases/latest')) {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode(<String, Object?>{
                'tag_name': 'v1.2.0',
                'name': 'ExMind v1.2.0',
                'body': '- 支持桌面端自动更新\n- 支持 Android 多架构打包',
                'published_at': '2026-12-25T03:00:00Z',
                'html_url':
                    'https://github.com/Zsdhak1/ExMind/releases/tag/v1.2.0',
                'assets': <Map<String, Object?>>[
                  <String, Object?>{
                    'name': 'ExMind-v1.2.0-windows-x64.zip',
                    'browser_download_url':
                        'https://github.com/Zsdhak1/ExMind/releases/download/v1.2.0/ExMind-v1.2.0-windows-x64.zip',
                    'size': payload.length,
                  },
                  <String, Object?>{
                    'name': 'SHA256SUMS.txt',
                    'browser_download_url':
                        'https://github.com/Zsdhak1/ExMind/releases/download/v1.2.0/SHA256SUMS.txt',
                    'size': 128,
                  },
                ],
              }),
            ),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }
        if (req.url.path.endsWith('SHA256SUMS.txt')) {
          return http.Response(
            '$expectedSha  ExMind-v1.2.0-windows-x64.zip\n',
            200,
          );
        }
        return http.Response('not found', 404);
      });

      final delegate = _FakePlatformDelegate(
        isWindows: true,
        fakePayload: payload,
      );
      final service = AppReleaseUpdateService(
        currentVersion: const AppVersionInfo(version: '1.0.0', buildId: 'b1'),
        httpClient: client,
        platformDelegate: delegate,
      );

      final hasUpdate = await service.checkForUpdate();
      expect(hasUpdate, isTrue);
      expect(service.availableRelease?.version, '1.2.0');
      expect(service.availableRelease?.matchedAsset?.sha256, expectedSha);

      var savedBeforeInstall = false;
      final res = await service.downloadAndInstall(
        beforeInstall: () async {
          savedBeforeInstall = true;
        },
      );
      expect(res.started, isTrue);
      expect(savedBeforeInstall, isTrue);
      expect(delegate.installCalled, isTrue);
      expect(
        delegate.lastInstalledPath,
        '/tmp/v1.2.0/ExMind-v1.2.0-windows-x64.zip',
      );
      service.dispose();
    });

    test('SHA256 不匹配时严格中止安装并上报错误', () async {
      final payload = Uint8List.fromList(utf8.encode('tampered-bytes'));
      const wrongSha =
          '0000000000000000000000000000000000000000000000000000000000000000';

      final client = MockClient((req) async {
        return http.Response(
          jsonEncode(<String, Object?>{
            'version': '1.3.0',
            'tag': 'v1.3.0',
            'assets': <Map<String, Object?>>[
              <String, Object?>{
                'name': 'ExMind-v1.3.0-windows-x64.zip',
                'url': 'https://example.com/ExMind-v1.3.0-windows-x64.zip',
                'size': payload.length,
                'sha256': wrongSha,
              },
            ],
          }),
          200,
        );
      });

      final delegate = _FakePlatformDelegate(
        isWindows: true,
        fakePayload: payload,
      );
      final service = AppReleaseUpdateService(
        currentVersion: const AppVersionInfo(version: '1.0.0', buildId: 'b1'),
        httpClient: client,
        platformDelegate: delegate,
        releaseApiUri: Uri.parse('https://example.com/latest.json'),
      );

      expect(await service.checkForUpdate(), isTrue);
      final res = await service.downloadAndInstall();
      expect(res.started, isFalse);
      expect(service.phase, AppUpdatePhase.error);
      expect(service.lastError, contains('SHA-256'));
      expect(delegate.installCalled, isFalse);
      service.dispose();
    });
  });
}
