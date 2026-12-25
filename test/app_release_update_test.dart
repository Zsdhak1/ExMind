import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/services/app_release_update_io.dart';
import 'package:exmind/services/app_release_update_service.dart';
import 'package:exmind/services/app_version_info.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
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
        ],
      };
    }

    test('默认正式版通道绝不推送测试版；开启后正确比较 beta.10 > beta.2 并可下载安装；关闭立即清零防串扰',
        () async {
      final payload = Uint8List.fromList(utf8.encode('beta-10-zip-bytes'));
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
                ),
                makeGhRelease(
                  tag: 'v1.1.0-beta.10',
                  prerelease: true,
                  size: payload.length,
                ),
                makeGhRelease(tag: 'v1.0.0', prerelease: false),
              ]),
            ),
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
        currentVersion: const AppVersionInfo(version: '1.0.0', buildId: 's1'),
        httpClient: client,
        platformDelegate: delegate,
        persistPreferences: true,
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
    test('优先定位更新包中的 exmind_updater.exe，缺失时回退安装目录，均缺失返回 null', () async {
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

      // 2. 仅安装目录存在 -> 回退安装目录
      final installUpdater = File(
        '${installDir.path}${Platform.pathSeparator}${WindowsUpdaterLauncher.updaterExeName}',
      );
      await installUpdater.writeAsString('old-updater');
      final resolvedFallback = WindowsUpdaterLauncher.resolveUpdaterExecutable(
        payloadDir: payloadDir,
        installDir: installDir,
      );
      expect(resolvedFallback?.path, installUpdater.path);

      // 3. 更新包内存在新版更新程序 -> 优先使用更新包内副本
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
      final normalFile = File('${installDir.path}${sep}exmind.exe');
      await pendingFile.writeAsString('stale');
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
      expect(await normalFile.exists(), isTrue);
    });
  });
}
