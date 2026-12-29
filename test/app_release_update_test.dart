import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aether_ui/aether_ui.dart';
import 'package:archive/archive.dart';
import 'package:cryptography/cryptography.dart' as crypt;
import 'package:exmind/canvas/markdown_node_content.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/services/app_release_update_io.dart';
import 'package:exmind/services/app_release_update_service.dart';
import 'package:exmind/services/app_version_info.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/app_update_dialog.dart';
import 'package:exmind/ui/settings_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> _projects = <String, MindMapProject>{};

  @override
  Future<void> deleteNodeChat(String chatKey) async {}

  @override
  Future<void> deleteProject(String projectId) async =>
      _projects.remove(projectId);

  @override
  Future<void> deleteProjectChats(
    String projectId,
    Iterable<String> nodeIds,
  ) async {}

  @override
  Future<String> getStorageDescription() async => '内存测试';

  @override
  Future<ProjectIndex> loadIndex() async => _index;

  @override
  Future<NodeChatHistory?> loadNodeChat(String nodeId) async => null;

  @override
  Future<MindMapProject?> loadProject(String projectId) async =>
      _projects[projectId];

  @override
  Future<void> saveIndex(ProjectIndex index) async => _index = index;

  @override
  Future<void> saveNodeChat(NodeChatHistory history) async {}

  @override
  Future<void> saveProject(MindMapProject project) async =>
      _projects[project.id] = project;
}

class _TestReleaseSigner {
  _TestReleaseSigner._(this._keyPair, this.publicKeyBytes);

  final crypt.SimpleKeyPair _keyPair;
  final Uint8List publicKeyBytes;

  static Future<_TestReleaseSigner> generate() async {
    final algorithm = crypt.Ed25519();
    final keyPair = await algorithm.newKeyPair();
    final publicKey = await keyPair.extractPublicKey();
    return _TestReleaseSigner._(
      keyPair,
      Uint8List.fromList(publicKey.bytes),
    );
  }

  Future<String> signBase64(String content) async {
    final raw = await signRaw(Uint8List.fromList(utf8.encode(content)));
    return '${base64Encode(raw)}\n';
  }

  Future<Uint8List> signRaw(Uint8List bytes) async {
    final sig = await crypt.Ed25519().sign(bytes, keyPair: _keyPair);
    return Uint8List.fromList(sig.bytes);
  }
}

class _FakePlatformDelegate implements AppReleasePlatformDelegate {
  _FakePlatformDelegate({
    this.isWindows = true,
    this.fakePayload,
    this.onDownload,
    this.onComputeSha256,
  });

  @override
  bool get isSupported => true;
  @override
  final bool isWindows;
  @override
  bool get isAndroid => !isWindows;
  final Uint8List? fakePayload;
  final Future<String> Function({
    required http.Client client,
    required Uri url,
    required String versionTag,
    required String fileName,
    required void Function(int received, int total) onProgress,
    required bool Function() isCancelled,
  })? onDownload;
  final Future<String> Function(String filePath)? onComputeSha256;

  String? lastInstalledPath;
  bool installCalled = false;
  Uri? openedPageUri;
  final List<String> deletedTempPaths = <String>[];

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
    bool Function(Uri uri)? validateUri,
  }) async {
    if (onDownload != null) {
      return onDownload!(
        client: client,
        url: url,
        versionTag: versionTag,
        fileName: fileName,
        onProgress: onProgress,
        isCancelled: isCancelled,
      );
    }
    final bytes = fakePayload ?? Uint8List.fromList(utf8.encode('fake-zip-payload'));
    onProgress(bytes.length ~/ 2, bytes.length);
    if (isCancelled()) throw StateError('cancelled');
    onProgress(bytes.length, bytes.length);
    return '/tmp/$versionTag/$fileName';
  }

  @override
  Future<String> computeFileSha256(String filePath) async {
    if (onComputeSha256 != null) {
      return onComputeSha256!(filePath);
    }
    final bytes = fakePayload ?? Uint8List.fromList(utf8.encode('fake-zip-payload'));
    return AppReleaseUpdateService.sha256HexOfBytes(bytes);
  }

  @override
  Future<void> deleteTempFile(String path) async {
    deletedTempPaths.add(path);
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
      expect(AppReleaseUpdateService.compareSemVer('1.0.1-beta.10', '1.0.1-beta.2'), greaterThan(0));
      expect(AppReleaseUpdateService.compareSemVer('1.0.1-rc.1', '1.0.1-beta.9'), greaterThan(0));
      expect(AppReleaseUpdateService.compareSemVer('1.0.1-beta.1', '1.0.0'), greaterThan(0));
      expect(AppReleaseUpdateService.compareSemVer('1.0.1-beta.1', '1.0.1-beta'), greaterThan(0));
      expect(AppReleaseUpdateService.compareSemVer('1.0.1-alpha', '1.0.1-1'), greaterThan(0));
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
      final signer = await _TestReleaseSigner.generate();
      final payload = Uint8List.fromList(utf8.encode('valid-windows-release-zip'));
      final expectedSha = AppReleaseUpdateService.sha256HexOfBytes(payload);
      final sumsContent = '$expectedSha  ExMind-v1.2.0-windows-x64.zip\n';
      final sumsSig = await signer.signBase64(sumsContent);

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
                    'size': sumsContent.length,
                  },
                  <String, Object?>{
                    'name': 'SHA256SUMS.txt.sig',
                    'browser_download_url':
                        'https://github.com/Zsdhak1/ExMind/releases/download/v1.2.0/SHA256SUMS.txt.sig',
                    'size': sumsSig.length,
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
          return http.Response(sumsContent, 200);
        }
        if (req.url.path.endsWith('SHA256SUMS.txt.sig')) {
          return http.Response(sumsSig, 200);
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
        releaseSigningPublicKey: signer.publicKeyBytes,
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
      final signer = await _TestReleaseSigner.generate();
      final payload = Uint8List.fromList(utf8.encode('tampered-bytes'));
      const wrongSha =
          '0000000000000000000000000000000000000000000000000000000000000000';
      const sumsContent = '$wrongSha  ExMind-v1.3.0-windows-x64.zip\n';
      final sumsSig = await signer.signBase64(sumsContent);

      final client = MockClient((req) async {
        if (req.url.path.endsWith('SHA256SUMS.txt')) {
          return http.Response(sumsContent, 200);
        }
        if (req.url.path.endsWith('SHA256SUMS.txt.sig')) {
          return http.Response(sumsSig, 200);
        }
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
              <String, Object?>{
                'name': 'SHA256SUMS.txt',
                'url': 'https://example.com/SHA256SUMS.txt',
                'size': sumsContent.length,
              },
              <String, Object?>{
                'name': 'SHA256SUMS.txt.sig',
                'url': 'https://example.com/SHA256SUMS.txt.sig',
                'size': sumsSig.length,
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
        releaseSigningPublicKey: signer.publicKeyBytes,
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

  group('测试版（Beta）更新通道隔离、持久化与防串扰测试', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    Map<String, Object?> makeGhRelease({
      required String tag,
      required bool prerelease,
      bool draft = false,
      String assetName = '',
      int size = 1024,
      bool includeChecksumAssets = false,
    }) {
      final resolvedAsset = assetName.isEmpty
          ? 'ExMind-$tag-windows-x64.zip'
          : assetName;
      return <String, Object?>{
        'tag_name': tag,
        'name': 'ExMind $tag',
        'prerelease': prerelease,
        'draft': draft,
        'body': 'Release notes for $tag',
        'published_at': '2026-12-25T08:00:00Z',
        'html_url': 'https://github.com/Zsdhak1/ExMind/releases/tag/$tag',
        'assets': <Map<String, Object?>>[
          <String, Object?>{
            'name': resolvedAsset,
            'browser_download_url':
                'https://github.com/Zsdhak1/ExMind/releases/download/$tag/$resolvedAsset',
            'size': size,
          },
          if (includeChecksumAssets) ...<Map<String, Object?>>[
            <String, Object?>{
              'name': 'SHA256SUMS.txt',
              'browser_download_url':
                  'https://github.com/Zsdhak1/ExMind/releases/download/$tag/SHA256SUMS.txt',
              'size': 128,
            },
            <String, Object?>{
              'name': 'SHA256SUMS.txt.sig',
              'browser_download_url':
                  'https://github.com/Zsdhak1/ExMind/releases/download/$tag/SHA256SUMS.txt.sig',
              'size': 96,
            },
          ],
        ],
      };
    }

    test('默认正式版通道绝不推送测试版；开启后正确比较 beta.10 > beta.2 并可下载安装；关闭立即清零防串扰',
        () async {
      final signer = await _TestReleaseSigner.generate();
      final payload = Uint8List.fromList(utf8.encode('beta-10-zip-bytes'));
      final expectedSha = AppReleaseUpdateService.sha256HexOfBytes(payload);
      final beta10Sums = '$expectedSha  ExMind-v1.1.0-beta.10-windows-x64.zip\n';
      final beta10Sig = await signer.signBase64(beta10Sums);
      final requestedPaths = <String>[];

      final client = MockClient((req) async {
        requestedPaths.add(req.url.path);
        if (req.url.path.endsWith('/releases/latest')) {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode(
                makeGhRelease(tag: 'v1.0.0', prerelease: false),
              ),
            ),
            200,
          );
        }
        if (req.url.path.endsWith('/releases')) {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode(<Map<String, Object?>>[
                makeGhRelease(
                  tag: 'v1.2.0-beta.99',
                  prerelease: true,
                  draft: true,
                ),
                makeGhRelease(
                  tag: 'v1.1.0-beta.2',
                  prerelease: true,
                  size: payload.length,
                  includeChecksumAssets: true,
                ),
                makeGhRelease(
                  tag: 'v1.1.0-beta.10',
                  prerelease: true,
                  size: payload.length,
                  includeChecksumAssets: true,
                ),
                makeGhRelease(tag: 'v1.0.0', prerelease: false),
              ]),
            ),
            200,
          );
        }
        if (req.url.path.endsWith('SHA256SUMS.txt')) {
          return http.Response(beta10Sums, 200);
        }
        if (req.url.path.endsWith('SHA256SUMS.txt.sig')) {
          return http.Response(beta10Sig, 200);
        }
        return http.Response('not found', 404);
      });

      final delegate = _FakePlatformDelegate(
        isWindows: true,
        fakePayload: payload,
      );
      final service = AppReleaseUpdateService(
        currentVersion: const AppVersionInfo(version: '1.0.0', buildId: 's1'),
        httpClient: client,
        platformDelegate: delegate,
        persistPreferences: true,
        releaseSigningPublicKey: signer.publicKeyBytes,
      );
      addTearDown(service.dispose);

      // 1. 默认关闭测试版通道：仅请求 /releases/latest，不推送任何 beta
      expect(service.includeBetaUpdates, isFalse);
      expect(service.updateChannel, AppUpdateChannel.stable);
      expect(await service.checkForUpdate(), isFalse);
      expect(service.availableRelease, isNull);
      expect(requestedPaths.last, endsWith('/releases/latest'));

      // 2. 开启测试版通道：忽略 draft，正确选中 beta.10（> beta.2），并支持下载安装
      await service.setIncludeBetaUpdates(true);
      expect(service.includeBetaUpdates, isTrue);
      expect(service.updateChannel, AppUpdateChannel.beta);
      expect(service.availableRelease?.version, '1.1.0-beta.10');
      expect(service.availableRelease?.isPrerelease, isTrue);

      final res = await service.downloadAndInstall();
      expect(res.started, isTrue);
      expect(delegate.installCalled, isTrue);
      expect(
        delegate.lastInstalledPath,
        '/tmp/v1.1.0-beta.10/ExMind-v1.1.0-beta.10-windows-x64.zip',
      );

      // 3. 验证持久化已写入，重启后保持开启
      final restored = AppReleaseUpdateService(
        currentVersion: const AppVersionInfo(version: '1.0.0', buildId: 's1'),
        httpClient: client,
        platformDelegate: delegate,
        persistPreferences: true,
      );
      addTearDown(restored.dispose);
      await restored.loadPreferences();
      expect(restored.includeBetaUpdates, isTrue);

      // 4. 切回正式版通道：立刻清除缓存中的测试版更新，不发生通道串扰
      await service.setIncludeBetaUpdates(false);
      expect(service.includeBetaUpdates, isFalse);
      expect(service.availableRelease, isNull);
      expect(service.phase, AppUpdatePhase.upToDate);
    });

    test('正式版通道遭遇未打 prerelease 标记的 -beta 版本时仍自动兜底拦截', () async {
      final client = MockClient((req) async {
        if (req.url.path.endsWith('/releases/latest')) {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode(
                // 模拟远端误发布：tag 带 -beta.1 但 GitHub prerelease=false
                makeGhRelease(tag: 'v1.1.0-beta.1', prerelease: false),
              ),
            ),
            200,
          );
        }
        if (req.url.path.endsWith('/releases')) {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode(<Map<String, Object?>>[
                makeGhRelease(tag: 'v1.1.0-beta.1', prerelease: false),
                makeGhRelease(tag: 'v1.0.0', prerelease: false),
              ]),
            ),
            200,
          );
        }
        return http.Response('not found', 404);
      });

      final service = AppReleaseUpdateService(
        currentVersion: const AppVersionInfo(version: '1.0.0', buildId: 's1'),
        httpClient: client,
        platformDelegate: _FakePlatformDelegate(),
        persistPreferences: false,
      );
      addTearDown(service.dispose);

      expect(await service.checkForUpdate(), isFalse);
      expect(service.availableRelease, isNull);
    });

    test('运行测试版切回正式版通道：旧正式版不降级并明确提示；当正式版 >= 当前测试版时正常升级', () async {
      var latestStableTag = 'v1.0.0';
      final client = MockClient((req) async {
        if (req.url.path.endsWith('/releases/latest')) {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode(
                makeGhRelease(tag: latestStableTag, prerelease: false),
              ),
            ),
            200,
          );
        }
        return http.Response('not found', 404);
      });

      final service = AppReleaseUpdateService(
        currentVersion: const AppVersionInfo(
          version: '1.1.0-beta.2',
          buildId: 'b2',
        ),
        httpClient: client,
        platformDelegate: _FakePlatformDelegate(),
        initialIncludeBeta: false,
        persistPreferences: false,
      );
      addTearDown(service.dispose);

      expect(service.isCurrentVersionPrerelease, isTrue);
      // 远端正式版 v1.0.0 < 1.1.0-beta.2 -> 不降级，明确给出说明且不卡死
      expect(await service.checkForUpdate(), isFalse);
      expect(service.availableRelease, isNull);
      expect(service.isAwaitingStableRelease, isTrue);
      expect(service.statusMessage, contains('不支持自动降级'));

      // 远端发布正式版 v1.1.0（SemVer 上 1.1.0 > 1.1.0-beta.2）-> 自动过渡到正式版
      latestStableTag = 'v1.1.0';
      expect(await service.checkForUpdate(), isTrue);
      expect(service.availableRelease?.version, '1.1.0');
      expect(service.availableRelease?.isPrerelease, isFalse);
    });

    test('异步请求在途时切换通道，旧通道响应到达后被丢弃不串扰', () async {
      final completer = Completer<http.Response>();
      final client = MockClient((req) async {
        if (req.url.path.endsWith('/releases')) {
          return completer.future;
        }
        return http.Response.bytes(
          utf8.encode(jsonEncode(makeGhRelease(tag: 'v1.0.0', prerelease: false))),
          200,
        );
      });

      final service = AppReleaseUpdateService(
        currentVersion: const AppVersionInfo(version: '1.0.0', buildId: 's1'),
        httpClient: client,
        platformDelegate: _FakePlatformDelegate(),
        initialIncludeBeta: true,
        persistPreferences: false,
      );
      addTearDown(service.dispose);

      final inflightBetaCheck = service.checkForUpdate();
      // 请求尚未返回时用户切回正式版通道
      await service.setIncludeBetaUpdates(false, recheck: false);

      // 旧的 Beta 通道响应此时返回，必须被丢弃
      completer.complete(
        http.Response.bytes(
          utf8.encode(
            jsonEncode(<Map<String, Object?>>[
              makeGhRelease(tag: 'v1.2.0-beta.1', prerelease: true),
            ]),
          ),
          200,
        ),
      );
      expect(await inflightBetaCheck, isFalse);
      expect(service.availableRelease, isNull);
      expect(service.includeBetaUpdates, isFalse);
    });

    testWidgets('设置页默认关闭测试版开关；开启后展示风险提示并拉取测试版；测试版切回正式版展示不降级说明',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1100, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final client = MockClient((req) async {
        if (req.url.path.endsWith('/releases/latest')) {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode(makeGhRelease(tag: 'v1.0.0', prerelease: false)),
            ),
            200,
          );
        }
        if (req.url.path.endsWith('/releases')) {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode(<Map<String, Object?>>[
                makeGhRelease(tag: 'v1.1.0-beta.2', prerelease: true),
                makeGhRelease(tag: 'v1.0.0', prerelease: false),
              ]),
            ),
            200,
          );
        }
        return http.Response('not found', 404);
      });

      final updateService = AppReleaseUpdateService(
        currentVersion: const AppVersionInfo(version: '1.0.0', buildId: 's1'),
        httpClient: client,
        platformDelegate: _FakePlatformDelegate(),
        persistPreferences: false,
      );
      final ctrl = MindMapController(
        storage: _MemStorage(),
        persistAppearance: false,
      );
      await ctrl.initialize();
      addTearDown(() {
        updateService.dispose();
        ctrl.dispose();
      });

      final aether = AppTheme.aetherData(brightness: Brightness.light);
      final material = AppTheme.enhanceMaterialTheme(aether.toThemeData());

      await tester.pumpWidget(
        MaterialApp(
          theme: material,
          home: AetherTheme(
            data: aether,
            child: AetherOverlayHost(
              child: Scaffold(
                body: SettingsPage(
                  controller: ctrl,
                  appUpdateService: updateService,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 滚动到版本与更新区域（SettingsPage 包含左侧导航和右侧内容两个滚动容器）
      final betaSwitchFinder = find.byKey(
        const ValueKey('settings_beta_channel_switch'),
      );
      await tester.scrollUntilVisible(
        betaSwitchFinder,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();

      // 默认关闭，无测试版告警、无测试版更新徽标
      expect(updateService.includeBetaUpdates, isFalse);
      expect(
        find.byKey(const ValueKey('settings_beta_warning_alert')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('settings_beta_available_tag')),
        findsNothing,
      );

      // 开启测试版开关 -> 展示不稳定风险提示，并检测到 v1.1.0-beta.2
      await tester.tap(betaSwitchFinder);
      await tester.pumpAndSettle();

      expect(updateService.includeBetaUpdates, isTrue);
      expect(
        find.byKey(const ValueKey('settings_beta_warning_alert')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('settings_beta_available_tag')),
        findsOneWidget,
      );
      expect(find.textContaining('v1.1.0-beta.2'), findsWidgets);

      // 关闭开关切回正式版 -> 测试版徽标与测试版更新立刻消失
      await tester.tap(betaSwitchFinder);
      await tester.pumpAndSettle();
      expect(updateService.includeBetaUpdates, isFalse);
      expect(
        find.byKey(const ValueKey('settings_beta_available_tag')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('settings_beta_warning_alert')),
        findsNothing,
      );

      // 切到“当前运行测试版、但已切回正式版通道”的场景 -> 显示明确不降级说明
      final betaRunningService = AppReleaseUpdateService(
        currentVersion: const AppVersionInfo(
          version: '1.1.0-beta.2',
          buildId: 'b2',
        ),
        httpClient: client,
        platformDelegate: _FakePlatformDelegate(),
        initialIncludeBeta: false,
        persistPreferences: false,
      );
      addTearDown(betaRunningService.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: material,
          home: AetherTheme(
            data: aether,
            child: AetherOverlayHost(
              child: Scaffold(
                body: SettingsPage(
                  controller: ctrl,
                  appUpdateService: betaRunningService,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final downgradeNotice = find.byKey(
        const ValueKey('settings_beta_downgrade_notice'),
      );
      await tester.scrollUntilVisible(
        downgradeNotice,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(downgradeNotice, findsOneWidget);
      expect(find.textContaining('不支持从测试版自动回退'), findsOneWidget);

      await tester.pump(const Duration(seconds: 5));
      expect(tester.takeException(), isNull);
    });
  });

  group('Windows 独立原生更新程序（WindowsUpdaterLauncher）测试', () {
    test('优先定位已校验更新包内的新版 exmind_updater.exe，缺失时回退当前安装目录副本，均缺失返回 null', () async {
      final root = await Directory.systemTemp.createTemp('exmind_upd_test_');
      addTearDown(() async {
        if (await root.exists()) await root.delete(recursive: true);
      });

      final payloadDir = Directory('${root.path}${Platform.pathSeparator}payload');
      final installDir = Directory('${root.path}${Platform.pathSeparator}install');
      await payloadDir.create(recursive: true);
      await installDir.create(recursive: true);

      // 1. 两侧均不存在 -> null
      expect(
        WindowsUpdaterLauncher.resolveUpdaterExecutable(
          payloadDir: payloadDir,
          installDir: installDir,
        ),
        isNull,
      );

      // 2. 仅旧安装目录存在 -> 回退安装目录副本
      final installUpdater = File(
        '${installDir.path}${Platform.pathSeparator}${WindowsUpdaterLauncher.updaterExeName}',
      );
      await installUpdater.writeAsString('installed-updater');
      final resolvedFallback = WindowsUpdaterLauncher.resolveUpdaterExecutable(
        payloadDir: payloadDir,
        installDir: installDir,
      );
      expect(resolvedFallback?.path, installUpdater.path);

      // 3. 已校验更新包内存在新版更新器 -> 优先使用新版更新器，保障跨版本参数演进兼容
      final payloadUpdater = File(
        '${payloadDir.path}${Platform.pathSeparator}${WindowsUpdaterLauncher.updaterExeName}',
      );
      await payloadUpdater.writeAsString('new-updater');
      final resolvedPreferred = WindowsUpdaterLauncher.resolveUpdaterExecutable(
        payloadDir: payloadDir,
        installDir: installDir,
      );
      expect(resolvedPreferred?.path, payloadUpdater.path);
    });

    test('命令行参数构建完整透传中文与空格路径，不含任何 shell/PowerShell 包装', () {
      final args = WindowsUpdaterLauncher.buildUpdaterArguments(
        parentPid: 12345,
        sourceDir: r'C:\Users\测试 用户\AppData\Local\Temp\exmind_updates\v1.0.2\staged',
        targetDir: r'C:\Program Files\ExMind 桌面版',
        targetExe: r'C:\Program Files\ExMind 桌面版\exmind.exe',
        cleanupDir: r'C:\Users\测试 用户\AppData\Local\Temp\exmind_updates\v1.0.2',
        logPath: r'C:\Users\测试 用户\AppData\Local\Temp\exmind_updates\last_update.log',
      );

      expect(args, <String>[
        '--pid',
        '12345',
        '--source',
        r'C:\Users\测试 用户\AppData\Local\Temp\exmind_updates\v1.0.2\staged',
        '--target',
        r'C:\Program Files\ExMind 桌面版',
        '--exe',
        r'C:\Program Files\ExMind 桌面版\exmind.exe',
        '--cleanup',
        r'C:\Users\测试 用户\AppData\Local\Temp\exmind_updates\v1.0.2',
        '--log',
        r'C:\Users\测试 用户\AppData\Local\Temp\exmind_updates\last_update.log',
      ]);
      expect(
        args.any((a) => a.toLowerCase().contains('powershell')),
        isFalse,
      );
    });

    test('残留清理保留 last_update.log 与当前活跃目录，清除历史版本目录和 .old_pending 文件', () async {
      final root = await Directory.systemTemp.createTemp('exmind_clean_test_');
      addTearDown(() async {
        if (await root.exists()) await root.delete(recursive: true);
      });

      final sep = Platform.pathSeparator;
      final updatesRoot = Directory('${root.path}${sep}exmind_updates');
      final oldVerDir = Directory('${updatesRoot.path}${sep}v1.0.1-beta.1');
      final activeVerDir = Directory('${updatesRoot.path}${sep}v1.0.1-beta.3');
      final installDir = Directory('${root.path}${sep}install');
      await oldVerDir.create(recursive: true);
      await activeVerDir.create(recursive: true);
      await installDir.create(recursive: true);

      final logFile = File('${updatesRoot.path}$sep${WindowsUpdaterLauncher.logFileName}');
      await logFile.writeAsString('previous update log');
      await File('${oldVerDir.path}${sep}exmind_updater.exe').writeAsString('old');
      await File('${activeVerDir.path}${sep}exmind_updater.exe').writeAsString('active');
      final pendingFile = File('${installDir.path}${sep}flutter_windows.dll.old_pending');
      final pendingPidFile =
          File('${installDir.path}${sep}exmind.exe.old_pending.4321');
      final normalFile = File('${installDir.path}${sep}exmind.exe');
      await pendingFile.writeAsString('stale');
      await pendingPidFile.writeAsString('stale-pid');
      await normalFile.writeAsString('keep');

      await WindowsUpdaterLauncher.cleanupStaleUpdateArtifacts(
        tempUpdatesRoot: updatesRoot,
        installDir: installDir,
        activeDirPath: activeVerDir.path,
      );

      expect(await oldVerDir.exists(), isFalse);
      expect(await activeVerDir.exists(), isTrue);
      expect(await logFile.exists(), isTrue);
      expect(await pendingFile.exists(), isFalse);
      expect(await pendingPidFile.exists(), isFalse);
      expect(await normalFile.exists(), isTrue);
    });
  });

  group('更新弹窗排版换行与 Markdown 更新日志渲染测试', () {
    testWidgets('长构建号版本条在 1280x800 与 360x740 均不溢出卡片边界，且 Markdown 正确渲染',
        (tester) async {
      const notes = '''
## 本次核心更新

### 1. 手机端（`< 600dp`）专属交互与界面重构
- **极简画布顶栏与单手拇指底栏**：改为 48dp 单行顶栏，显著释放可视面积。
- **非模态三段式底部面板**：切换详情或软键盘弹起时自动扩展全屏。

| 平台 | 文件 | 说明 |
|:---|:---|:---|
| Android | `arm64_v8a.apk` | 主流手机首选 |
| Windows | `setup.exe` | 安装包 |

---
详情见 [GitHub 发布页](https://github.com/Zsdhak1/ExMind/releases/tag/v1.0.1-beta.5)
''';

      final client = MockClient((req) async {
        return http.Response.bytes(
          utf8.encode(
            jsonEncode(<String, Object?>{
              'tag_name': 'v1.0.1-beta.5',
              'name': 'ExMind v1.0.1-beta.5',
              'prerelease': true,
              'body': notes,
              'html_url':
                  'https://github.com/Zsdhak1/ExMind/releases/tag/v1.0.1-beta.5',
              'assets': <Map<String, Object?>>[
                <String, Object?>{
                  'name': 'ExMind-v1.0.1-beta.5-windows-x64.zip',
                  'browser_download_url':
                      'https://github.com/Zsdhak1/ExMind/releases/download/v1.0.1-beta.5/ExMind-v1.0.1-beta.5-windows-x64.zip',
                  'size': 21676469,
                },
              ],
            }),
          ),
          200,
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        );
      });

      final updater = AppReleaseUpdateService(
        currentVersion: const AppVersionInfo(
          version: '1.0.1-beta.3',
          buildId: '20261225-141546-85f283d',
        ),
        httpClient: client,
        platformDelegate: _FakePlatformDelegate(isWindows: true),
        initialIncludeBeta: true,
        persistPreferences: false,
      );
      addTearDown(updater.dispose);
      expect(await updater.checkForUpdate(), isTrue);

      for (final viewport in const <Size>[Size(1280, 800), Size(360, 740)]) {
        await tester.binding.setSurfaceSize(viewport);
        final aether = AppTheme.aetherData(brightness: Brightness.dark);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.enhanceMaterialTheme(aether.toThemeData()),
            builder: (context, inner) => AetherTheme(
              data: aether,
              child: AetherOverlayHost(child: inner!),
            ),
            home: Scaffold(
              body: Builder(
                builder: (ctx) => Center(
                  child: AetherButton(
                    key: const ValueKey('open_update_dialog_test_btn'),
                    label: '打开更新弹窗',
                    onPressed: () => unawaited(
                      showAppReleaseUpdateDialog(ctx, updater: updater),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('open_update_dialog_test_btn')));
        await tester.pumpAndSettle();

        final wrapFinder = find.byKey(const ValueKey('update_dialog_version_wrap'));
        final notesBoxFinder =
            find.byKey(const ValueKey('update_dialog_release_notes'));
        expect(wrapFinder, findsOneWidget);
        expect(notesBoxFinder, findsOneWidget);

        final wrapRect = tester.getRect(wrapFinder);
        final sizeFinder = find.descendant(
          of: wrapFinder,
          matching: find.text('20.7 MB'),
        );
        expect(sizeFinder, findsOneWidget);
        final sizeRect = tester.getRect(sizeFinder);
        expect(sizeRect.right, lessThanOrEqualTo(wrapRect.right + 1.0));
        expect(sizeRect.left, greaterThanOrEqualTo(wrapRect.left - 1.0));

        // 确认使用 MarkdownNodeContent 渲染而非裸露 Markdown 符号
        expect(
          find.descendant(
            of: notesBoxFinder,
            matching: find.byType(MarkdownNodeContent),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: notesBoxFinder,
            matching: find.textContaining('本次核心更新', findRichText: true),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: notesBoxFinder,
            matching: find.textContaining('## 本次核心更新', findRichText: true),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: notesBoxFinder,
            matching: find.textContaining('**极简画布顶栏', findRichText: true),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: notesBoxFinder,
            matching: find.byType(Table),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('稍后再说'));
        await tester.pumpAndSettle();
      }
      await tester.binding.setSurfaceSize(null);
    });
  });

  group('竞态修复、校验补拉与外部链接安全回归测试', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    Map<String, Object?> makeGhRelease({
      required String tag,
      required bool prerelease,
      List<Map<String, Object?>>? extraAssets,
      String? htmlUrl,
      int size = 1024,
    }) {
      final assetName = 'ExMind-$tag-windows-x64.zip';
      return <String, Object?>{
        'tag_name': tag,
        'name': 'ExMind $tag',
        'prerelease': prerelease,
        'draft': false,
        'body': 'Release notes for $tag',
        'published_at': '2026-12-25T08:00:00Z',
        'html_url':
            htmlUrl ?? 'https://github.com/Zsdhak1/ExMind/releases/tag/$tag',
        'assets': <Map<String, Object?>>[
          <String, Object?>{
            'name': assetName,
            'browser_download_url':
                'https://github.com/Zsdhak1/ExMind/releases/download/$tag/$assetName',
            'size': size,
          },
          ...?extraAssets,
        ],
      };
    }

    test('正式版检查在途时开启测试版不会卡死在 checking，且能完成测试版检查', () async {
      final stableCompleter = Completer<http.Response>();
      final client = MockClient((req) async {
        if (req.url.path.endsWith('/releases/latest')) {
          return stableCompleter.future;
        }
        if (req.url.path.endsWith('/releases')) {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode(<Map<String, Object?>>[
                makeGhRelease(tag: 'v1.2.0-beta.1', prerelease: true),
              ]),
            ),
            200,
          );
        }
        return http.Response('not found', 404);
      });

      final service = AppReleaseUpdateService(
        currentVersion: const AppVersionInfo(version: '1.0.0', buildId: 's1'),
        httpClient: client,
        platformDelegate: _FakePlatformDelegate(),
        persistPreferences: false,
      );
      addTearDown(service.dispose);

      final inflightStable = service.checkForUpdate();
      await Future<void>.delayed(Duration.zero);
      expect(service.phase, AppUpdatePhase.checking);

      // 开启测试版通道必须打断旧 checking 状态并完成 Beta 检查
      await service.setIncludeBetaUpdates(true);
      expect(service.availableRelease?.version, '1.2.0-beta.1');
      expect(service.phase, AppUpdatePhase.available);

      // 迟到的 Stable 响应必须被丢弃
      stableCompleter.complete(
        http.Response.bytes(
          utf8.encode(jsonEncode(makeGhRelease(tag: 'v1.1.0', prerelease: false))),
          200,
        ),
      );
      expect(await inflightStable, isFalse);
      expect(service.availableRelease?.version, '1.2.0-beta.1');
    });

    test('下载或校验在途时切换通道不会写入 downloadedFilePath 或误标为 readyToInstall',
        () async {
      final payload = Uint8List.fromList(utf8.encode('beta-payload'));
      final expectedSha = AppReleaseUpdateService.sha256HexOfBytes(payload);
      final beta1Sums = '$expectedSha  ExMind-v1.2.0-beta.1-windows-x64.zip\n';
      final downloadCompleter = Completer<String>();
      final verifyCompleter = Completer<String>();

      final client = MockClient((req) async {
        if (req.url.path.endsWith('/releases')) {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode(<Map<String, Object?>>[
                makeGhRelease(
                  tag: 'v1.2.0-beta.1',
                  prerelease: true,
                  size: payload.length,
                  extraAssets: <Map<String, Object?>>[
                    <String, Object?>{
                      'name': 'SHA256SUMS.txt',
                      'browser_download_url':
                          'https://github.com/Zsdhak1/ExMind/releases/download/v1.2.0-beta.1/SHA256SUMS.txt',
                      'size': beta1Sums.length,
                    },
                  ],
                ),
              ]),
            ),
            200,
          );
        }
        if (req.url.path.endsWith('SHA256SUMS.txt')) {
          return http.Response(beta1Sums, 200);
        }
        return http.Response('not found', 404);
      });

      var useVerifyGate = false;
      final delegate = _FakePlatformDelegate(
        fakePayload: payload,
        onDownload: ({
          required http.Client client,
          required Uri url,
          required String versionTag,
          required String fileName,
          required void Function(int received, int total) onProgress,
          required bool Function() isCancelled,
        }) async {
          if (!useVerifyGate) {
            return downloadCompleter.future;
          }
          return '/tmp/$versionTag/$fileName';
        },
        onComputeSha256: (path) async {
          if (useVerifyGate) {
            return verifyCompleter.future;
          }
          return expectedSha;
        },
      );

      final service = AppReleaseUpdateService(
        currentVersion: const AppVersionInfo(version: '1.0.0', buildId: 's1'),
        httpClient: client,
        platformDelegate: delegate,
        initialIncludeBeta: true,
        persistPreferences: false,
      );
      addTearDown(service.dispose);

      expect(await service.checkForUpdate(), isTrue);

      // 1. 下载阶段切换通道
      final dlFuture = service.downloadUpdate();
      await Future<void>.delayed(Duration.zero);
      await service.setIncludeBetaUpdates(false, recheck: false);
      downloadCompleter.complete('/tmp/v1.2.0-beta.1/ExMind-v1.2.0-beta.1-windows-x64.zip');
      expect(await dlFuture, isFalse);
      expect(service.downloadedFilePath, isNull);
      expect(service.phase, isNot(AppUpdatePhase.readyToInstall));
      expect(
        delegate.deletedTempPaths,
        contains('/tmp/v1.2.0-beta.1/ExMind-v1.2.0-beta.1-windows-x64.zip'),
      );

      // 2. 校验阶段切换通道
      final signer = await _TestReleaseSigner.generate();
      final sumsContent = '$expectedSha  ExMind-v1.2.0-beta.2-windows-x64.zip\n';
      final sumsSig = await signer.signBase64(sumsContent);
      delegate.deletedTempPaths.clear();
      useVerifyGate = true;
      await service.setIncludeBetaUpdates(true, recheck: false);
      final clientWithSha = MockClient((req) async {
        if (req.url.path.endsWith('/releases')) {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode(<Map<String, Object?>>[
                makeGhRelease(
                  tag: 'v1.2.0-beta.2',
                  prerelease: true,
                  size: payload.length,
                  extraAssets: <Map<String, Object?>>[
                    <String, Object?>{
                      'name': 'SHA256SUMS.txt',
                      'browser_download_url':
                          'https://github.com/Zsdhak1/ExMind/releases/download/v1.2.0-beta.2/SHA256SUMS.txt',
                      'size': sumsContent.length,
                    },
                    <String, Object?>{
                      'name': 'SHA256SUMS.txt.sig',
                      'browser_download_url':
                          'https://github.com/Zsdhak1/ExMind/releases/download/v1.2.0-beta.2/SHA256SUMS.txt.sig',
                      'size': sumsSig.length,
                    },
                  ],
                ),
              ]),
            ),
            200,
          );
        }
        if (req.url.path.endsWith('SHA256SUMS.txt')) {
          return http.Response(sumsContent, 200);
        }
        if (req.url.path.endsWith('SHA256SUMS.txt.sig')) {
          return http.Response(sumsSig, 200);
        }
        return http.Response('not found', 404);
      });
      final service2 = AppReleaseUpdateService(
        currentVersion: const AppVersionInfo(version: '1.0.0', buildId: 's1'),
        httpClient: clientWithSha,
        platformDelegate: delegate,
        initialIncludeBeta: true,
        persistPreferences: false,
        releaseSigningPublicKey: signer.publicKeyBytes,
      );
      addTearDown(service2.dispose);
      expect(await service2.checkForUpdate(), isTrue);
      final verifyDlFuture = service2.downloadUpdate();
      await Future<void>.delayed(Duration.zero);
      expect(service2.phase, AppUpdatePhase.verifying);
      await service2.setIncludeBetaUpdates(false, recheck: false);
      verifyCompleter.complete(expectedSha);
      expect(await verifyDlFuture, isFalse);
      expect(service2.downloadedFilePath, isNull);
      expect(service2.phase, isNot(AppUpdatePhase.readyToInstall));
      expect(
        delegate.deletedTempPaths,
        contains('/tmp/v1.2.0-beta.2/ExMind-v1.2.0-beta.2-windows-x64.zip'),
      );
    });

    test('downloadUpdate 补拉 SHA256SUMS.txt：成功时放行，无法解析或不匹配时删除临时包并报错',
        () async {
      final signer = await _TestReleaseSigner.generate();
      final payload = Uint8List.fromList(utf8.encode('verified-update-zip'));
      final expectedSha = AppReleaseUpdateService.sha256HexOfBytes(payload);
      final validSums = '$expectedSha  ExMind-v1.4.0-windows-x64.zip\n';
      final validSig = await signer.signBase64(validSums);
      final missingEntrySums = '$expectedSha  Other-File.zip\n';
      final missingEntrySig = await signer.signBase64(missingEntrySums);
      const mismatchSums =
          '0000000000000000000000000000000000000000000000000000000000000000  ExMind-v1.4.0-windows-x64.zip\n';
      final mismatchSig = await signer.signBase64(mismatchSums);
      var checksumMode = 'fail_check';

      final client = MockClient((req) async {
        if (req.url.path.endsWith('/releases/latest')) {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode(
                makeGhRelease(
                  tag: 'v1.4.0',
                  prerelease: false,
                  size: payload.length,
                  extraAssets: <Map<String, Object?>>[
                    <String, Object?>{
                      'name': 'SHA256SUMS.txt',
                      'browser_download_url':
                          'https://github.com/Zsdhak1/ExMind/releases/download/v1.4.0/SHA256SUMS.txt',
                      'size': 128,
                    },
                    <String, Object?>{
                      'name': 'SHA256SUMS.txt.sig',
                      'browser_download_url':
                          'https://github.com/Zsdhak1/ExMind/releases/download/v1.4.0/SHA256SUMS.txt.sig',
                      'size': 96,
                    },
                  ],
                ),
              ),
            ),
            200,
          );
        }
        if (req.url.path.endsWith('SHA256SUMS.txt')) {
          if (checksumMode == 'fail_check') {
            checksumMode = 'valid';
            return http.Response('transient error', 503);
          }
          if (checksumMode == 'valid') {
            return http.Response(validSums, 200);
          }
          if (checksumMode == 'missing_entry') {
            return http.Response(missingEntrySums, 200);
          }
          if (checksumMode == 'mismatch') {
            return http.Response(mismatchSums, 200);
          }
        }
        if (req.url.path.endsWith('SHA256SUMS.txt.sig')) {
          if (checksumMode == 'valid') {
            return http.Response(validSig, 200);
          }
          if (checksumMode == 'missing_entry') {
            return http.Response(missingEntrySig, 200);
          }
          if (checksumMode == 'mismatch') {
            return http.Response(mismatchSig, 200);
          }
        }
        return http.Response('not found', 404);
      });

      final delegate = _FakePlatformDelegate(fakePayload: payload);
      final service = AppReleaseUpdateService(
        currentVersion: const AppVersionInfo(version: '1.0.0', buildId: 's1'),
        httpClient: client,
        platformDelegate: delegate,
        persistPreferences: false,
        releaseSigningPublicKey: signer.publicKeyBytes,
      );
      addTearDown(service.dispose);

      // 1. checkForUpdate 时 SHA256SUMS.txt 暂时 503，downloadUpdate 补拉成功并放行
      expect(await service.checkForUpdate(), isTrue);
      expect(service.availableRelease?.matchedAsset?.sha256, isNull);
      expect(await service.downloadUpdate(), isTrue);
      expect(service.phase, AppUpdatePhase.readyToInstall);
      expect(delegate.deletedTempPaths, isEmpty);

      // 2. SHA256SUMS.txt 缺少对应文件名 -> 在下载安装包前即拒绝，不产生临时包
      checksumMode = 'missing_entry';
      expect(await service.downloadUpdate(), isFalse);
      expect(service.phase, AppUpdatePhase.error);
      expect(delegate.deletedTempPaths, isEmpty);

      // 3. SHA256SUMS.txt 摘要不匹配 -> 拒绝并删除临时包
      delegate.deletedTempPaths.clear();
      checksumMode = 'mismatch';
      expect(await service.downloadUpdate(), isFalse);
      expect(service.phase, AppUpdatePhase.error);
      expect(service.lastError, contains('SHA-256'));
      expect(
        delegate.deletedTempPaths,
        contains('/tmp/v1.4.0/ExMind-v1.4.0-windows-x64.zip'),
      );
    });

    test('openReleasePage 拒绝 file:// 与 UNC 路径，仅放行 http/https', () async {
      for (final unsafeUrl in const <String>[
        'file:///C:/Windows/System32/cmd.exe',
        r'\\evil\share\x.exe',
        'javascript:alert(1)',
      ]) {
        final client = MockClient((req) async {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode(
                makeGhRelease(
                  tag: 'v1.5.0',
                  prerelease: false,
                  htmlUrl: unsafeUrl,
                ),
              ),
            ),
            200,
          );
        });
        final delegate = _FakePlatformDelegate();
        final service = AppReleaseUpdateService(
          currentVersion: const AppVersionInfo(version: '1.0.0', buildId: 's1'),
          httpClient: client,
          platformDelegate: delegate,
          persistPreferences: false,
        );
        expect(await service.checkForUpdate(), isTrue);
        expect(await service.openReleasePage(), isFalse);
        expect(delegate.openedPageUri, isNull);
        service.dispose();
      }
    });

    test('并发 loadPreferences 共享同一个 Future，且不覆盖用户手动切换的通道', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        AppReleaseUpdateService.betaChannelPrefsKey: true,
      });

      final service = AppReleaseUpdateService(
        currentVersion: const AppVersionInfo(version: '1.0.0', buildId: 's1'),
        httpClient: MockClient((_) async => http.Response('not found', 404)),
        platformDelegate: _FakePlatformDelegate(),
        initialIncludeBeta: false,
        persistPreferences: true,
      );
      addTearDown(service.dispose);

      // 并发触发两次 loadPreferences，两者必须等待同一份 Future 完成后才结束
      final f1 = service.loadPreferences();
      final f2 = service.loadPreferences();
      await Future.wait(<Future<void>>[f1, f2]);
      expect(service.includeBetaUpdates, isTrue);

      // 另一实例在偏好尚未完成加载时用户手动切换为 false，随后 loadPreferences 返回不得覆盖
      SharedPreferences.setMockInitialValues(<String, Object>{
        AppReleaseUpdateService.betaChannelPrefsKey: true,
      });
      final service2 = AppReleaseUpdateService(
        currentVersion: const AppVersionInfo(version: '1.0.0', buildId: 's1'),
        httpClient: MockClient((_) async => http.Response('not found', 404)),
        platformDelegate: _FakePlatformDelegate(),
        initialIncludeBeta: false,
        persistPreferences: true,
      );
      addTearDown(service2.dispose);
      final pendingLoad = service2.loadPreferences();
      await service2.setIncludeBetaUpdates(false, recheck: false);
      await pendingLoad;
      expect(service2.includeBetaUpdates, isFalse);
    });
  });

  group('IO 更新下载、SHA-256 与安全解包回归测试', () {
    test('computeFileSha256 返回与已知摘要一致的小写十六进制值', () async {
      final root = await Directory.systemTemp.createTemp('exmind_sha_test_');
      addTearDown(() async {
        if (await root.exists()) await root.delete(recursive: true);
      });

      final file = File('${root.path}${Platform.pathSeparator}sample.bin');
      await file.writeAsBytes(utf8.encode('abc'), flush: true);

      final delegate = createAppReleasePlatformDelegate();
      final actual = await delegate.computeFileSha256(file.path);
      expect(
        actual,
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
    });

    test('downloadToTempFile 拒绝提前断开的截断响应并清理 .part 文件', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async {
        await server.close();
      });

      server.listen((socket) {
        socket.listen(
          (_) {},
          onError: (_) {},
        );
        socket.write(
          'HTTP/1.1 200 OK\r\n'
          'Content-Length: 100\r\n'
          'Connection: close\r\n'
          '\r\n'
          '01234567890123456789',
        );
        unawaited(
          socket.flush().whenComplete(() {
            socket.destroy();
          }),
        );
      });

      final tag = 'test_trunc_${DateTime.now().microsecondsSinceEpoch}';
      final updateDir = Directory(
        '${Directory.systemTemp.path}${Platform.pathSeparator}'
        'exmind_updates${Platform.pathSeparator}$tag',
      );
      addTearDown(() async {
        if (await updateDir.exists()) {
          await updateDir.delete(recursive: true);
        }
      });

      final client = http.Client();
      addTearDown(client.close);
      final delegate = createAppReleasePlatformDelegate();
      const fileName = 'truncated.zip';

      await expectLater(
        delegate.downloadToTempFile(
          client: client,
          url: Uri.parse('http://127.0.0.1:${server.port}/$fileName'),
          versionTag: tag,
          fileName: fileName,
          onProgress: (_, _) {},
          isCancelled: () => false,
          validateUri: (uri) => uri.host == '127.0.0.1',
        ),
        throwsA(anyOf(isA<HttpException>(), isA<http.ClientException>())),
      );

      final partFile = File(
        '${updateDir.path}${Platform.pathSeparator}$fileName.part',
      );
      final finalFile = File(
        '${updateDir.path}${Platform.pathSeparator}$fileName',
      );
      expect(await partFile.exists(), isFalse);
      expect(await finalFile.exists(), isFalse);
    });

    test('unpackZipSafelyToDirectory 允许 notes..txt 并拒绝 ../escape.txt 与 C:/escape.txt',
        () async {
      final root = await Directory.systemTemp.createTemp('exmind_zip_test_');
      addTearDown(() async {
        if (await root.exists()) await root.delete(recursive: true);
      });
      final sep = Platform.pathSeparator;

      Future<String> writeZip(String name, Map<String, String> entries) async {
        final archive = Archive();
        entries.forEach((entryName, content) {
          final bytes = utf8.encode(content);
          archive.addFile(ArchiveFile(entryName, bytes.length, bytes));
        });
        final encoded = ZipEncoder().encode(archive);
        final file = File('${root.path}$sep$name');
        await file.writeAsBytes(encoded, flush: true);
        return file.path;
      }

      // 1. 合法文件（含连续点号文件名）正常解包
      final validZip = await writeZip('valid.zip', <String, String>{
        'notes..txt': 'hello dots',
        'sub/v1..2.dll': 'binary-stub',
      });
      final validStage = '${root.path}${sep}valid_stage';
      await unpackZipSafelyToDirectory(validZip, validStage);
      expect(
        await File('$validStage${sep}notes..txt').readAsString(),
        'hello dots',
      );
      expect(
        await File('$validStage${sep}sub${sep}v1..2.dll').readAsString(),
        'binary-stub',
      );

      // 2. 拒绝 ../escape.txt，且不得在暂存目录外创建文件
      final traversalZip = await writeZip('traversal.zip', <String, String>{
        '../escape.txt': 'evil',
      });
      final traversalStage = '${root.path}${sep}traversal_stage';
      await expectLater(
        unpackZipSafelyToDirectory(traversalZip, traversalStage),
        throwsA(isA<FormatException>()),
      );
      expect(await File('${root.path}${sep}escape.txt').exists(), isFalse);

      // 3. 拒绝 C:/escape.txt 绝对盘符路径
      final driveZip = await writeZip('drive.zip', <String, String>{
        'C:/escape.txt': 'evil-drive',
      });
      final driveStage = '${root.path}${sep}drive_stage';
      await expectLater(
        unpackZipSafelyToDirectory(driveZip, driveStage),
        throwsA(isA<FormatException>()),
      );
      expect(await Directory(driveStage).list().isEmpty, isTrue);

      // 4. 超出 maxTotalBytes 上限时中止并清理半成品
      final bigZip = await writeZip('big.zip', <String, String>{
        'payload.bin': List<String>.filled(200, 'A').join(),
      });
      final bigStage = '${root.path}${sep}big_stage';
      await expectLater(
        unpackZipSafelyToDirectory(bigZip, bigStage, maxTotalBytes: 64),
        throwsA(isA<FormatException>()),
      );
      expect(await File('$bigStage${sep}payload.bin').exists(), isFalse);

      // 5. 伪造较小 uncompressedSize 头绕过预检时，流式限额仍拦截并清理半成品
      final forgedBytes = Uint8List.fromList(
        await File(bigZip).readAsBytes(),
      );
      // Local file header (offset 22..25) 与 Central Directory header 的 uncompressedSize 字段均改为 16
      void patchSize(int sig) {
        for (var i = 0; i <= forgedBytes.length - 4; i++) {
          final v = forgedBytes[i] |
              (forgedBytes[i + 1] << 8) |
              (forgedBytes[i + 2] << 16) |
              (forgedBytes[i + 3] << 24);
          if (v == sig) {
            final sizeOffset = sig == 0x04034b50 ? i + 22 : i + 24;
            if (sizeOffset + 4 <= forgedBytes.length) {
              forgedBytes[sizeOffset] = 16;
              forgedBytes[sizeOffset + 1] = 0;
              forgedBytes[sizeOffset + 2] = 0;
              forgedBytes[sizeOffset + 3] = 0;
            }
          }
        }
      }

      patchSize(0x04034b50);
      patchSize(0x02014b50);
      final forgedZip = '${root.path}${sep}forged.zip';
      await File(forgedZip).writeAsBytes(forgedBytes, flush: true);
      final forgedStage = '${root.path}${sep}forged_stage';
      await expectLater(
        unpackZipSafelyToDirectory(forgedZip, forgedStage, maxTotalBytes: 64),
        throwsA(isA<FormatException>()),
      );
      expect(await File('$forgedStage${sep}payload.bin').exists(), isFalse);

      // 6. 损坏的 CRC 校验必须被 verify: true 拦截而非静默写出
      final corruptBytes = Uint8List.fromList(
        await File(validZip).readAsBytes(),
      );
      for (var i = 0; i <= corruptBytes.length - 4; i++) {
        final v = corruptBytes[i] |
            (corruptBytes[i + 1] << 8) |
            (corruptBytes[i + 2] << 16) |
            (corruptBytes[i + 3] << 24);
        if (v == 0x04034b50) {
          corruptBytes[i + 14] ^= 0xFF;
          break;
        }
      }
      final corruptZip = '${root.path}${sep}corrupt.zip';
      await File(corruptZip).writeAsBytes(corruptBytes, flush: true);
      final corruptStage = '${root.path}${sep}corrupt_stage';
      await expectLater(
        unpackZipSafelyToDirectory(corruptZip, corruptStage),
        throwsA(isA<Object>()),
      );
      expect(await File('$corruptStage${sep}notes..txt').exists(), isFalse);
    });
  });

  group('Release 缓存代理、ETag 304 与 GitHub 限流兜底测试', () {
    test('优先请求 exmind.hljup.cn 代理，绝不发送 Token，并支持 If-None-Match 304 复用',
        () async {
      final seenRequests = <http.Request>[];
      final mock = MockClient((req) async {
        seenRequests.add(req);
        if (seenRequests.length == 1) {
          return http.Response.bytes(
            utf8.encode(jsonEncode(<Map<String, dynamic>>[
              <String, dynamic>{
                'tag_name': 'v1.0.2-beta.1',
                'name': 'ExMind v1.0.2-beta.1',
                'prerelease': true,
                'draft': false,
                'assets': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'name': 'ExMind-v1.0.2-beta.1-windows-x64.zip',
                    'browser_download_url':
                        'https://example.com/ExMind-v1.0.2-beta.1-windows-x64.zip',
                    'size': 1024,
                  },
                ],
              },
            ])),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
              'etag': '"proxy_etag_1"',
            },
          );
        }
        return http.Response('', 304);
      });

      final service = AppReleaseUpdateService(
        currentVersion: const AppVersionInfo(
          version: '1.0.1-beta.8',
          buildId: 'test-build-8',
        ),
        httpClient: mock,
        platformDelegate: _FakePlatformDelegate(isWindows: true),
        initialIncludeBeta: true,
        persistPreferences: false,
        authTokenProvider: () => 'gho_never_leak_to_proxy',
      );
      addTearDown(service.dispose);

      expect(await service.checkForUpdate(), isTrue);
      expect(seenRequests.single.url.host, 'exmind.hljup.cn');
      expect(seenRequests.single.url.path, '/api/releases');
      expect(seenRequests.single.headers['Authorization'], isNull);
      expect(service.availableRelease?.tagName, 'v1.0.2-beta.1');

      expect(await service.checkForUpdate(), isTrue);
      expect(seenRequests.last.headers['If-None-Match'], '"proxy_etag_1"');
      expect(service.availableRelease?.tagName, 'v1.0.2-beta.1');
    });

    test('代理 502 回退 api.github.com 并附带 Token，401 时匿名重试', () async {
      final seen = <({String host, String? auth})>[];
      var githubCalls = 0;
      final mock = MockClient((req) async {
        seen.add((host: req.url.host, auth: req.headers['Authorization']));
        if (req.url.host == 'exmind.hljup.cn') {
          return http.Response('Bad Gateway', 502);
        }
        githubCalls++;
        if (githubCalls == 1) {
          return http.Response('{"message":"Bad credentials"}', 401);
        }
        return http.Response.bytes(
          utf8.encode(jsonEncode(<Map<String, dynamic>>[
            <String, dynamic>{
              'tag_name': 'v1.0.2-beta.2',
              'prerelease': true,
              'draft': false,
              'assets': <Map<String, dynamic>>[
                <String, dynamic>{
                  'name': 'ExMind-v1.0.2-beta.2-windows-x64.zip',
                  'browser_download_url':
                      'https://example.com/ExMind-v1.0.2-beta.2-windows-x64.zip',
                  'size': 2048,
                },
              ],
            },
          ])),
          200,
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        );
      });

      final service = AppReleaseUpdateService(
        currentVersion: const AppVersionInfo(
          version: '1.0.1-beta.8',
          buildId: 'test-build-8',
        ),
        httpClient: mock,
        platformDelegate: _FakePlatformDelegate(isWindows: true),
        initialIncludeBeta: true,
        persistPreferences: false,
        authTokenProvider: () => 'ghp_expired_token',
      );
      addTearDown(service.dispose);

      expect(await service.checkForUpdate(), isTrue);
      expect(seen.length, 3);
      expect(seen[0].host, 'exmind.hljup.cn');
      expect(seen[0].auth, isNull);
      expect(seen[1].host, 'api.github.com');
      expect(seen[1].auth, 'Bearer ghp_expired_token');
      expect(seen[2].host, 'api.github.com');
      expect(seen[2].auth, isNull);
      expect(service.availableRelease?.tagName, 'v1.0.2-beta.2');
    });

    test('GitHub API 403 限流返回可读中文恢复提示', () async {
      final resetEpoch =
          DateTime.now().add(const Duration(minutes: 25)).millisecondsSinceEpoch ~/
              1000;
      final mock = MockClient((req) async {
        if (req.url.host == 'exmind.hljup.cn') {
          return http.Response('offline', 503);
        }
        return http.Response(
          '{"message":"API rate limit exceeded"}',
          403,
          headers: <String, String>{
            'x-ratelimit-remaining': '0',
            'x-ratelimit-reset': '$resetEpoch',
          },
        );
      });

      final service = AppReleaseUpdateService(
        currentVersion: const AppVersionInfo(
          version: '1.0.1-beta.8',
          buildId: 'test-build-8',
        ),
        httpClient: mock,
        platformDelegate: _FakePlatformDelegate(isWindows: true),
        initialIncludeBeta: true,
        persistPreferences: false,
      );
      addTearDown(service.dispose);

      expect(await service.checkForUpdate(), isFalse);
      expect(service.phase, AppUpdatePhase.error);
      expect(service.lastError, contains('每小时上限'));
      expect(service.lastError, contains('恢复'));
      expect(service.lastError, contains('登录 GitHub'));
    });
  });

  group('HTTPS 白名单、强制 SHA-256 与 Ed25519 分离签名安全回归测试', () {
    test('downloadUpdate 拒绝缺少 SHA256SUMS.txt 的发布（即便清单包含未签名 sha256 字段）',
        () async {
      final signer = await _TestReleaseSigner.generate();
      final payload = Uint8List.fromList(utf8.encode('unsigned-release-zip'));
      final sha = AppReleaseUpdateService.sha256HexOfBytes(payload);

      final client = MockClient((req) async {
        if (req.url.path.endsWith('/releases/latest')) {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode(<String, Object?>{
                'tag_name': 'v2.0.0',
                'name': 'ExMind v2.0.0',
                'prerelease': false,
                'assets': <Map<String, Object?>>[
                  <String, Object?>{
                    'name': 'ExMind-v2.0.0-windows-x64.zip',
                    'browser_download_url':
                        'https://github.com/Zsdhak1/ExMind/releases/download/v2.0.0/ExMind-v2.0.0-windows-x64.zip',
                    'size': payload.length,
                    'sha256': sha,
                  },
                ],
              }),
            ),
            200,
          );
        }
        return http.Response('not found', 404);
      });

      var downloadInvoked = false;
      final delegate = _FakePlatformDelegate(
        fakePayload: payload,
        onDownload: ({
          required http.Client client,
          required Uri url,
          required String versionTag,
          required String fileName,
          required void Function(int received, int total) onProgress,
          required bool Function() isCancelled,
        }) async {
          downloadInvoked = true;
          return '/tmp/$versionTag/$fileName';
        },
      );
      final service = AppReleaseUpdateService(
        currentVersion: const AppVersionInfo(version: '1.0.0', buildId: 's1'),
        httpClient: client,
        platformDelegate: delegate,
        persistPreferences: false,
        releaseSigningPublicKey: signer.publicKeyBytes,
      );
      addTearDown(service.dispose);

      expect(await service.checkForUpdate(), isTrue);
      expect(await service.downloadUpdate(), isFalse);
      expect(downloadInvoked, isFalse);
      expect(service.phase, AppUpdatePhase.error);
      expect(service.lastError, contains('SHA256SUMS.txt'));
      expect(service.isReadyToInstall, isFalse);
    });

    test('downloadUpdate 拒绝 http:// 或非白名单域名的下载地址且不触发文件下载', () async {
      final signer = await _TestReleaseSigner.generate();
      final payload = Uint8List.fromList(utf8.encode('evil-payload'));
      final sha = AppReleaseUpdateService.sha256HexOfBytes(payload);
      final sumsContent = '$sha  ExMind-v2.0.1-windows-x64.zip\n';
      final sumsSig = await signer.signBase64(sumsContent);

      for (final badUrl in const <String>[
        'http://github.com/Zsdhak1/ExMind/releases/download/v2.0.1/ExMind-v2.0.1-windows-x64.zip',
        'https://evil.attacker.example/ExMind-v2.0.1-windows-x64.zip',
        'https://github.com:8443/Zsdhak1/ExMind/releases/download/v2.0.1/ExMind-v2.0.1-windows-x64.zip',
        'https://github.com@evil.attacker.example/ExMind-v2.0.1-windows-x64.zip',
      ]) {
        var downloadInvoked = false;
        var checksumFetched = false;
        final client = MockClient((req) async {
          if (req.url.path.endsWith('/releases/latest')) {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode(<String, Object?>{
                  'tag_name': 'v2.0.1',
                  'name': 'ExMind v2.0.1',
                  'prerelease': false,
                  'assets': <Map<String, Object?>>[
                    <String, Object?>{
                      'name': 'ExMind-v2.0.1-windows-x64.zip',
                      'browser_download_url': badUrl,
                      'size': payload.length,
                    },
                    <String, Object?>{
                      'name': 'SHA256SUMS.txt',
                      'browser_download_url':
                          'https://github.com/Zsdhak1/ExMind/releases/download/v2.0.1/SHA256SUMS.txt',
                      'size': sumsContent.length,
                    },
                    <String, Object?>{
                      'name': 'SHA256SUMS.txt.sig',
                      'browser_download_url':
                          'https://github.com/Zsdhak1/ExMind/releases/download/v2.0.1/SHA256SUMS.txt.sig',
                      'size': sumsSig.length,
                    },
                  ],
                }),
              ),
              200,
            );
          }
          if (req.url.path.endsWith('SHA256SUMS.txt') ||
              req.url.path.endsWith('SHA256SUMS.txt.sig')) {
            checksumFetched = true;
          }
          return http.Response('not found', 404);
        });

        final delegate = _FakePlatformDelegate(
          fakePayload: payload,
          onDownload: ({
            required http.Client client,
            required Uri url,
            required String versionTag,
            required String fileName,
            required void Function(int received, int total) onProgress,
            required bool Function() isCancelled,
          }) async {
            downloadInvoked = true;
            return '/tmp/$versionTag/$fileName';
          },
        );
        final service = AppReleaseUpdateService(
          currentVersion: const AppVersionInfo(version: '1.0.0', buildId: 's1'),
          httpClient: client,
          platformDelegate: delegate,
          persistPreferences: false,
          releaseSigningPublicKey: signer.publicKeyBytes,
        );

        expect(await service.checkForUpdate(), isTrue);
        expect(checksumFetched, isFalse);
        expect(await service.downloadUpdate(), isFalse);
        expect(downloadInvoked, isFalse);
        expect(service.phase, AppUpdatePhase.error);
        expect(service.lastError, contains('不受信任'));
        service.dispose();
      }
    });

    test('downloadUpdate 拒绝缺失或无效的 Ed25519 分离签名，放行合法签名及显式配置的受信任镜像',
        () async {
      final trustedSigner = await _TestReleaseSigner.generate();
      final untrustedSigner = await _TestReleaseSigner.generate();
      final payload = Uint8List.fromList(utf8.encode('signed-release-zip'));
      final sha = AppReleaseUpdateService.sha256HexOfBytes(payload);
      final sumsContent = '$sha  ExMind-v2.1.0-windows-x64.zip\n';
      final validSig = await trustedSigner.signBase64(sumsContent);
      final wrongKeySig = await untrustedSigner.signBase64(sumsContent);

      // 1. 缺失 SHA256SUMS.txt.sig -> 拒绝
      {
        final client = MockClient((req) async {
          if (req.url.path.endsWith('/releases/latest')) {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode(<String, Object?>{
                  'tag_name': 'v2.1.0',
                  'assets': <Map<String, Object?>>[
                    <String, Object?>{
                      'name': 'ExMind-v2.1.0-windows-x64.zip',
                      'browser_download_url':
                          'https://github.com/Zsdhak1/ExMind/releases/download/v2.1.0/ExMind-v2.1.0-windows-x64.zip',
                      'size': payload.length,
                    },
                    <String, Object?>{
                      'name': 'SHA256SUMS.txt',
                      'browser_download_url':
                          'https://github.com/Zsdhak1/ExMind/releases/download/v2.1.0/SHA256SUMS.txt',
                      'size': sumsContent.length,
                    },
                  ],
                }),
              ),
              200,
            );
          }
          if (req.url.path.endsWith('SHA256SUMS.txt')) {
            return http.Response(sumsContent, 200);
          }
          return http.Response('not found', 404);
        });
        var downloadInvoked = false;
        final delegate = _FakePlatformDelegate(
          fakePayload: payload,
          onDownload: ({
            required http.Client client,
            required Uri url,
            required String versionTag,
            required String fileName,
            required void Function(int received, int total) onProgress,
            required bool Function() isCancelled,
          }) async {
            downloadInvoked = true;
            return '/tmp/$versionTag/$fileName';
          },
        );
        final service = AppReleaseUpdateService(
          currentVersion: const AppVersionInfo(version: '1.0.0', buildId: 's1'),
          httpClient: client,
          platformDelegate: delegate,
          persistPreferences: false,
          releaseSigningPublicKey: trustedSigner.publicKeyBytes,
        );
        expect(await service.checkForUpdate(), isTrue);
        expect(await service.downloadUpdate(), isFalse);
        expect(downloadInvoked, isFalse);
        expect(service.phase, AppUpdatePhase.error);
        expect(service.lastError, contains('SHA256SUMS.txt.sig'));
        service.dispose();
      }

      // 2. 使用错误私钥签名的 SHA256SUMS.txt.sig -> 在下载安装包前即拒绝
      {
        final client = MockClient((req) async {
          if (req.url.path.endsWith('/releases/latest')) {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode(<String, Object?>{
                  'tag_name': 'v2.1.0',
                  'assets': <Map<String, Object?>>[
                    <String, Object?>{
                      'name': 'ExMind-v2.1.0-windows-x64.zip',
                      'browser_download_url':
                          'https://github.com/Zsdhak1/ExMind/releases/download/v2.1.0/ExMind-v2.1.0-windows-x64.zip',
                      'size': payload.length,
                    },
                    <String, Object?>{
                      'name': 'SHA256SUMS.txt',
                      'browser_download_url':
                          'https://github.com/Zsdhak1/ExMind/releases/download/v2.1.0/SHA256SUMS.txt',
                      'size': sumsContent.length,
                    },
                    <String, Object?>{
                      'name': 'SHA256SUMS.txt.sig',
                      'browser_download_url':
                          'https://github.com/Zsdhak1/ExMind/releases/download/v2.1.0/SHA256SUMS.txt.sig',
                      'size': wrongKeySig.length,
                    },
                  ],
                }),
              ),
              200,
            );
          }
          if (req.url.path.endsWith('SHA256SUMS.txt')) {
            return http.Response(sumsContent, 200);
          }
          if (req.url.path.endsWith('SHA256SUMS.txt.sig')) {
            return http.Response(wrongKeySig, 200);
          }
          return http.Response('not found', 404);
        });
        var downloadInvoked = false;
        final delegate = _FakePlatformDelegate(
          fakePayload: payload,
          onDownload: ({
            required http.Client client,
            required Uri url,
            required String versionTag,
            required String fileName,
            required void Function(int received, int total) onProgress,
            required bool Function() isCancelled,
          }) async {
            downloadInvoked = true;
            return '/tmp/$versionTag/$fileName';
          },
        );
        final service = AppReleaseUpdateService(
          currentVersion: const AppVersionInfo(version: '1.0.0', buildId: 's1'),
          httpClient: client,
          platformDelegate: delegate,
          persistPreferences: false,
          releaseSigningPublicKey: trustedSigner.publicKeyBytes,
        );
        expect(await service.checkForUpdate(), isTrue);
        expect(service.availableRelease?.matchedAsset?.sha256, isNull);
        expect(await service.downloadUpdate(), isFalse);
        expect(downloadInvoked, isFalse);
        expect(service.phase, AppUpdatePhase.error);
        expect(service.lastError, contains('签名'));
        service.dispose();
      }

      // 3. 显式配置的受信任镜像域名 + 合法 Ed25519 签名 -> 放行
      {
        final client = MockClient((req) async {
          if (req.url.path.endsWith('/releases/latest')) {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode(<String, Object?>{
                  'tag_name': 'v2.1.0',
                  'assets': <Map<String, Object?>>[
                    <String, Object?>{
                      'name': 'ExMind-v2.1.0-windows-x64.zip',
                      'browser_download_url':
                          'https://mirror.trusted.example/releases/v2.1.0/ExMind-v2.1.0-windows-x64.zip',
                      'size': payload.length,
                    },
                    <String, Object?>{
                      'name': 'SHA256SUMS.txt',
                      'browser_download_url':
                          'https://mirror.trusted.example/releases/v2.1.0/SHA256SUMS.txt',
                      'size': sumsContent.length,
                    },
                    <String, Object?>{
                      'name': 'SHA256SUMS.txt.sig',
                      'browser_download_url':
                          'https://mirror.trusted.example/releases/v2.1.0/SHA256SUMS.txt.sig',
                      'size': validSig.length,
                    },
                  ],
                }),
              ),
              200,
            );
          }
          if (req.url.path.endsWith('SHA256SUMS.txt')) {
            return http.Response(sumsContent, 200);
          }
          if (req.url.path.endsWith('SHA256SUMS.txt.sig')) {
            return http.Response(validSig, 200);
          }
          return http.Response('not found', 404);
        });
        final delegate = _FakePlatformDelegate(fakePayload: payload);
        final service = AppReleaseUpdateService(
          currentVersion: const AppVersionInfo(version: '1.0.0', buildId: 's1'),
          httpClient: client,
          platformDelegate: delegate,
          persistPreferences: false,
          allowedDownloadHosts: const <String>['mirror.trusted.example'],
          releaseSigningPublicKey: trustedSigner.publicKeyBytes,
        );
        expect(await service.checkForUpdate(), isTrue);
        expect(await service.downloadUpdate(), isTrue);
        expect(service.phase, AppUpdatePhase.readyToInstall);
        service.dispose();
      }
    });

    test('downloadToTempFile 拦截非 HTTPS / 非白名单地址及不安全重定向，放行白名单 HTTPS 重定向',
        () async {
      final delegate = createAppReleasePlatformDelegate();
      final tag = 'test_redir_${DateTime.now().microsecondsSinceEpoch}';
      final updateDir = Directory(
        '${Directory.systemTemp.path}${Platform.pathSeparator}'
        'exmind_updates${Platform.pathSeparator}$tag',
      );
      addTearDown(() async {
        if (await updateDir.exists()) {
          await updateDir.delete(recursive: true);
        }
      });

      // 1. 拒绝初始 http:// 或非白名单域名（不发送任何请求）
      var sentRequests = 0;
      final neverSendClient = MockClient((req) async {
        sentRequests++;
        return http.Response('unexpected', 200);
      });
      await expectLater(
        delegate.downloadToTempFile(
          client: neverSendClient,
          url: Uri.parse('http://github.com/Zsdhak1/ExMind/releases/download/v2.0.0/pkg.zip'),
          versionTag: tag,
          fileName: 'pkg.zip',
          onProgress: (_, _) {},
          isCancelled: () => false,
        ),
        throwsA(isA<HttpException>()),
      );
      await expectLater(
        delegate.downloadToTempFile(
          client: neverSendClient,
          url: Uri.parse('https://evil.example.com/pkg.zip'),
          versionTag: tag,
          fileName: 'pkg.zip',
          onProgress: (_, _) {},
          isCancelled: () => false,
        ),
        throwsA(isA<HttpException>()),
      );
      expect(sentRequests, 0);

      // 2. 拒绝从 github.com 重定向到非白名单或 http:// 目标
      final badRedirectClient = MockClient((req) async {
        expect(req.followRedirects, isFalse);
        if (req.url.host == 'github.com') {
          return http.Response(
            '',
            302,
            headers: const <String, String>{
              'location': 'https://evil.example.com/malicious.zip',
            },
          );
        }
        return http.Response('should not reach evil host', 200);
      });
      await expectLater(
        delegate.downloadToTempFile(
          client: badRedirectClient,
          url: Uri.parse('https://github.com/Zsdhak1/ExMind/releases/download/v2.0.0/pkg.zip'),
          versionTag: tag,
          fileName: 'pkg.zip',
          onProgress: (_, _) {},
          isCancelled: () => false,
        ),
        throwsA(isA<HttpException>()),
      );

      // 3. 放行从 github.com 重定向到 release-assets.githubusercontent.com
      final goodRedirectClient = MockClient((req) async {
        expect(req.followRedirects, isFalse);
        if (req.url.host == 'github.com') {
          return http.Response(
            '',
            302,
            headers: const <String, String>{
              'location':
                  'https://release-assets.githubusercontent.com/github-production-release-asset/pkg.zip',
            },
          );
        }
        if (req.url.host == 'release-assets.githubusercontent.com') {
          return http.Response.bytes(utf8.encode('trusted-zip-content'), 200);
        }
        return http.Response('not found', 404);
      });
      final savedPath = await delegate.downloadToTempFile(
        client: goodRedirectClient,
        url: Uri.parse('https://github.com/Zsdhak1/ExMind/releases/download/v2.0.0/pkg.zip'),
        versionTag: tag,
        fileName: 'pkg.zip',
        onProgress: (_, _) {},
        isCancelled: () => false,
      );
      expect(await File(savedPath).readAsString(), 'trusted-zip-content');
    });

    test('未配置 Ed25519 公钥时兼容历史未签名版本（如 v1.0.1-beta.11）并放行 exmind.hljup.cn 默认白名单，配置损坏公钥时仍 fail-closed',
        () async {
      final payload = Uint8List.fromList(utf8.encode('legacy-beta-11-zip'));
      final sha = AppReleaseUpdateService.sha256HexOfBytes(payload);
      final sumsContent = '$sha  ExMind-v1.0.1-beta.11-windows-x64.zip\n';

      final client = MockClient((req) async {
        if (req.url.path.endsWith('/api/releases') ||
            req.url.path.endsWith('/releases')) {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode(<Map<String, Object?>>[
                <String, Object?>{
                  'tag_name': 'v1.0.1-beta.11',
                  'name': 'ExMind v1.0.1-beta.11',
                  'prerelease': true,
                  'assets': <Map<String, Object?>>[
                    <String, Object?>{
                      'name': 'ExMind-v1.0.1-beta.11-windows-x64.zip',
                      'browser_download_url':
                          'https://exmind.hljup.cn/releases/v1.0.1-beta.11/ExMind-v1.0.1-beta.11-windows-x64.zip',
                      'size': payload.length,
                    },
                    <String, Object?>{
                      'name': 'SHA256SUMS.txt',
                      'browser_download_url':
                          'https://exmind.hljup.cn/releases/v1.0.1-beta.11/SHA256SUMS.txt',
                      'size': sumsContent.length,
                    },
                  ],
                },
              ]),
            ),
            200,
          );
        }
        if (req.url.path.endsWith('SHA256SUMS.txt')) {
          return http.Response(sumsContent, 200);
        }
        return http.Response('not found', 404);
      });

      // 1. 默认未配置公钥：兼容无 .sig 的历史版本，且默认允许 exmind.hljup.cn + 强制校验 SHA-256
      final delegate = _FakePlatformDelegate(fakePayload: payload);
      final service = AppReleaseUpdateService(
        currentVersion: const AppVersionInfo(
          version: '1.0.1-beta.10',
          buildId: 'b10',
        ),
        httpClient: client,
        platformDelegate: delegate,
        initialIncludeBeta: true,
        persistPreferences: false,
      );
      addTearDown(service.dispose);

      expect(service.isSignatureVerificationEnabled, isFalse);
      expect(await service.checkForUpdate(), isTrue);
      expect(await service.downloadUpdate(), isTrue);
      expect(service.phase, AppUpdatePhase.readyToInstall);

      // 2. 若显式配置了格式损坏的公钥 -> fail-closed 且不触发下载
      var badKeyDownloadInvoked = false;
      final badKeyService = AppReleaseUpdateService(
        currentVersion: const AppVersionInfo(
          version: '1.0.1-beta.10',
          buildId: 'b10',
        ),
        httpClient: client,
        platformDelegate: _FakePlatformDelegate(
          fakePayload: payload,
          onDownload: ({
            required http.Client client,
            required Uri url,
            required String versionTag,
            required String fileName,
            required void Function(int received, int total) onProgress,
            required bool Function() isCancelled,
          }) async {
            badKeyDownloadInvoked = true;
            return '/tmp/$versionTag/$fileName';
          },
        ),
        initialIncludeBeta: true,
        persistPreferences: false,
        releaseSigningPublicKeyBase64: 'not-a-valid-32-byte-key',
      );
      addTearDown(badKeyService.dispose);

      expect(badKeyService.isSignatureVerificationEnabled, isTrue);
      expect(await badKeyService.checkForUpdate(), isTrue);
      expect(await badKeyService.downloadUpdate(), isFalse);
      expect(badKeyDownloadInvoked, isFalse);
      expect(badKeyService.phase, AppUpdatePhase.error);
      expect(badKeyService.lastError, contains('公钥无效'));
    });
  });
}
