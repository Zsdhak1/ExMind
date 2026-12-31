import 'dart:convert';

import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/services/app_release_update_service.dart';
import 'package:exmind/services/app_version_info.dart';
import 'package:exmind/services/telemetry_service.dart';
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

class _NoopReleasePlatformDelegate implements AppReleasePlatformDelegate {
  @override
  bool get isSupported => false;

  @override
  bool get isWindows => false;

  @override
  bool get isAndroid => false;

  @override
  String get platformLabel => 'Test';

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
  }) =>
      throw UnimplementedError();

  @override
  Future<String> computeFileSha256(String filePath) =>
      throw UnimplementedError();

  @override
  Future<({bool started, String message})> installDownloadedPackage({
    required String packagePath,
    required String versionTag,
  }) =>
      throw UnimplementedError();

  @override
  Future<void> deleteTempFile(String path) async {}

  @override
  Future<bool> openReleasePage(Uri uri) async => false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('sanitizeText scrubs paths, tokens, emails, query strings and truncates',
      () {
    const raw =
        r'Win=C:\Users\alice\Documents\map.exmind '
        r'WinLower=d:\users\bob\cache.json '
        'Mac=/Users/bob/Library/ExMind/data.json '
        'Linux=/home/charlie/.config/exmind/app.json '
        'Auth=Bearer eyJhbGciOiJIUzI1NiJ9.supersecret '
        'Pat1=ghp_1234567890abcdef '
        'Pat2=gho_abcdef1234567890 '
        'Pat3=github_pat_11ABCDEF0123456789 '
        'ApiKey=sk-proj-1234567890abcdef '
        'Mail=alice.smith+dev@example.com '
        'Url=https://exmind.hljup.cn/api/sync?token=secret&user=alice';

    final cleaned = TelemetryService.sanitizeText(raw, maxLength: 1000);

    expect(cleaned, contains(r'C:\Users\<user>\Documents\map.exmind'));
    expect(cleaned, contains(r'd:\users\<user>\cache.json'));
    expect(cleaned, contains('/Users/<user>/Library/ExMind/data.json'));
    expect(cleaned, contains('/home/<user>/.config/exmind/app.json'));
    expect(cleaned, contains('<redacted>'));
    expect(cleaned, contains('<email>'));
    expect(
      cleaned,
      contains('https://exmind.hljup.cn/api/sync?<redacted>'),
    );

    expect(cleaned, isNot(contains('alice')));
    expect(cleaned, isNot(contains('bob')));
    expect(cleaned, isNot(contains('charlie')));
    expect(cleaned, isNot(contains('supersecret')));
    expect(cleaned, isNot(contains('ghp_1234567890abcdef')));
    expect(cleaned, isNot(contains('gho_abcdef1234567890')));
    expect(cleaned, isNot(contains('github_pat_11ABCDEF0123456789')));
    expect(cleaned, isNot(contains('sk-proj-1234567890abcdef')));
    expect(cleaned, isNot(contains('example.com')));
    expect(cleaned, isNot(contains('token=secret')));

    final truncated = TelemetryService.sanitizeText('x' * 50, maxLength: 12);
    expect(truncated, hasLength(12));
  });

  test('dev build sends zero requests for heartbeat and error reports',
      () async {
    final requests = <http.Request>[];
    final client = MockClient((req) async {
      requests.add(req);
      return http.Response('{}', 200);
    });

    final service = TelemetryService(
      client: client,
      baseUri: Uri.parse('https://telemetry.test'),
      versionInfo: const AppVersionInfo(version: '1.0.0', buildId: 'dev-local'),
      heartbeatDelay: Duration.zero,
    );
    addTearDown(service.dispose);

    expect(service.shouldReport, isFalse);
    await service.start(channelProvider: () => AppUpdateChannel.stable);
    final hbSent = await service.maybeSendHeartbeat(force: true);
    final errSent = await service.reportError(
      StateError('boom'),
      StackTrace.current,
    );

    expect(hbSent, isFalse);
    expect(errSent, isFalse);
    expect(requests, isEmpty);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(TelemetryService.installIdPrefsKey), isNull);
  });

  test('release build heartbeats once, deduplicates, and resends on version change',
      () async {
    final requests = <Map<String, Object?>>[];
    final client = MockClient((req) async {
      expect(req.method, 'POST');
      expect(req.url.path, '/api/telemetry/heartbeat');
      requests.add(jsonDecode(req.body) as Map<String, Object?>);
      return http.Response('{"ok":true}', 200);
    });

    var now = DateTime.utc(2026, 12, 29, 8, 0);
    final serviceV1 = TelemetryService(
      client: client,
      baseUri: Uri.parse('https://telemetry.test'),
      versionInfo: const AppVersionInfo(version: '1.0.0', buildId: 'build-100'),
      platformOverride: 'windows',
      osVersionOverride: 'windows-11',
      localeOverride: 'zh-CN',
      clock: () => now,
      heartbeatDelay: Duration.zero,
    );
    addTearDown(serviceV1.dispose);

    await serviceV1.start(channelProvider: () => AppUpdateChannel.stable);
    expect(requests, hasLength(1));
    expect(requests.first['installId'], isNotEmpty);
    expect(requests.first['version'], '1.0.0');
    expect(requests.first['buildId'], 'build-100');
    expect(requests.first['platform'], 'windows');
    expect(requests.first['osVersion'], 'windows-11');
    expect(requests.first['channel'], 'stable');
    expect(requests.first['locale'], 'zh-CN');

    // Same day, version, channel is deduplicated
    expect(await serviceV1.maybeSendHeartbeat(), isFalse);
    expect(requests, hasLength(1));

    // Version change immediately sends again with same installId
    final serviceV2 = TelemetryService(
      client: client,
      baseUri: Uri.parse('https://telemetry.test'),
      versionInfo: const AppVersionInfo(version: '1.0.1', buildId: 'build-101'),
      platformOverride: 'windows',
      osVersionOverride: 'windows-11',
      localeOverride: 'zh-CN',
      clock: () => now,
      heartbeatDelay: Duration.zero,
    );
    addTearDown(serviceV2.dispose);

    expect(await serviceV2.maybeSendHeartbeat(), isTrue);
    expect(requests, hasLength(2));
    expect(requests[1]['installId'], requests[0]['installId']);
    expect(requests[1]['version'], '1.0.1');

    // Next UTC day sends again
    now = now.add(const Duration(days: 1));
    expect(await serviceV2.maybeSendHeartbeat(), isTrue);
    expect(requests, hasLength(3));
  });

  test('setEnabled(false) persists and suppresses heartbeat and error reporting',
      () async {
    var requestCount = 0;
    final client = MockClient((_) async {
      requestCount++;
      return http.Response('{}', 200);
    });

    final service = TelemetryService(
      client: client,
      baseUri: Uri.parse('https://telemetry.test'),
      versionInfo: const AppVersionInfo(version: '1.0.0', buildId: 'build-100'),
      heartbeatDelay: const Duration(hours: 1),
    );
    addTearDown(service.dispose);

    await service.setEnabled(false);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(TelemetryService.enabledPrefsKey), isFalse);
    expect(service.enabled, isFalse);
    expect(service.shouldReport, isFalse);

    expect(await service.maybeSendHeartbeat(force: true), isFalse);
    expect(
      await service.reportError(Exception('suppressed'), StackTrace.current),
      isFalse,
    );
    expect(requestCount, 0);
  });

  test('reportError scrubs payload, deduplicates 5 min, caps at 10, swallows errors',
      () async {
    final payloads = <Map<String, Object?>>[];
    var throwNext = false;
    final client = MockClient((req) async {
      expect(req.url.path, '/api/telemetry/error');
      payloads.add(jsonDecode(req.body) as Map<String, Object?>);
      if (throwNext) {
        throw Exception('network down');
      }
      return http.Response('{"ok":true}', 200);
    });

    var now = DateTime.utc(2026, 12, 29, 9, 0);
    final service = TelemetryService(
      client: client,
      baseUri: Uri.parse('https://telemetry.test'),
      versionInfo: const AppVersionInfo(version: '1.2.0', buildId: 'build-120'),
      platformOverride: 'linux',
      osVersionOverride: 'linux',
      localeOverride: 'en-US',
      clock: () => now,
      heartbeatDelay: const Duration(hours: 1),
    );
    addTearDown(service.dispose);

    final context = <String, Object?>{
      for (var i = 0; i < 15; i++)
        'k$i': i == 0
            ? 'token=ghp_secret123 email=bob@example.com ${'a' * 250}'
            : 'v$i',
    };

    final ok = await service.reportError(
      StateError(r'failed at C:\Users\alice\file.txt Bearer abc123'),
      StackTrace.fromString(
        'at /home/charlie/app.dart https://exmind.hljup.cn/api/fail?secret=1',
      ),
      source: 'flutter_error',
      context: context,
    );
    expect(ok, isTrue);
    expect(payloads, hasLength(1));

    final first = payloads.first;
    expect(first['source'], 'flutter_error');
    expect(first['errorType'], 'StateError');
    expect(first['message'], isNot(contains('alice')));
    expect(first['message'], isNot(contains('abc123')));
    expect(first['stack'], isNot(contains('charlie')));
    expect(first['stack'], isNot(contains('secret=1')));
    expect(
      first['stack'],
      contains('https://exmind.hljup.cn/api/fail?<redacted>'),
    );
    final sentCtx = first['context'] as Map<String, Object?>;
    expect(sentCtx.length, 12);
    expect(sentCtx['k0'], isNot(contains('ghp_secret123')));
    expect(sentCtx['k0'], isNot(contains('bob@example.com')));
    expect((sentCtx['k0'] as String).length, lessThanOrEqualTo(200));

    // Duplicate within 5 minutes is suppressed
    now = now.add(const Duration(minutes: 4));
    final dup = await service.reportError(
      StateError(r'failed at C:\Users\alice\file.txt Bearer abc123'),
      StackTrace.fromString('/home/charlie/app.dart?secret=1'),
      source: 'flutter_error',
    );
    expect(dup, isFalse);
    expect(payloads, hasLength(1));

    // After 5 minutes it sends again (count = 2)
    now = now.add(const Duration(minutes: 2));
    expect(
      await service.reportError(
        StateError(r'failed at C:\Users\alice\file.txt Bearer abc123'),
        null,
        source: 'flutter_error',
      ),
      isTrue,
    );
    expect(payloads, hasLength(2));

    // Network exception is swallowed cleanly (count = 3)
    throwNext = true;
    expect(
      await service.reportError(ArgumentError('net fail'), null),
      isFalse,
    );
    expect(payloads, hasLength(3));
    throwNext = false;

    // Fill up to session cap of 10 (currently 3 sent)
    for (var i = 0; i < 7; i++) {
      expect(
        await service.reportError(Exception('distinct-$i'), null),
        isTrue,
      );
    }
    expect(payloads, hasLength(10));

    // 11th error in same session is dropped
    expect(
      await service.reportError(Exception('over-cap'), null),
      isFalse,
    );
    expect(payloads, hasLength(10));
  });

  testWidgets('SettingsPage renders telemetry switch and toggles singleton',
      (tester) async {
    final prevEnabled = TelemetryService.instance.enabled;
    addTearDown(() async {
      await TelemetryService.instance.setEnabled(prevEnabled);
    });
    await TelemetryService.instance.setEnabled(true);

    final updateService = AppReleaseUpdateService(
      currentVersion:
          const AppVersionInfo(version: '1.0.0', buildId: 'dev-local'),
      platformDelegate: _NoopReleasePlatformDelegate(),
      httpClient: MockClient((_) async => http.Response('{}', 200)),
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

    await tester.tap(find.byKey(const ValueKey('settings_nav_privacy_about')));
    await tester.pumpAndSettle();

    final telemetrySwitchFinder = find.byKey(
      const ValueKey('settings_telemetry_switch'),
    );
    await tester.scrollUntilVisible(
      telemetrySwitchFinder,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();

    expect(telemetrySwitchFinder, findsOneWidget);
    expect(find.text('匿名版本统计与崩溃日志'), findsOneWidget);
    expect(TelemetryService.instance.enabled, isTrue);

    await tester.tap(telemetrySwitchFinder);
    await tester.pumpAndSettle();
    expect(TelemetryService.instance.enabled, isFalse);

    await tester.tap(telemetrySwitchFinder);
    await tester.pumpAndSettle();
    expect(TelemetryService.instance.enabled, isTrue);
  });
}
