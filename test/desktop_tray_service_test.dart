import 'dart:convert';
import 'dart:io' show HttpOverrides;

import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/services/desktop_tray_service.dart';
import 'package:exmind/services/global_search_service.dart';
import 'package:exmind/services/harness_bridge_service.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/settings_page.dart';
import 'package:exmind/ui/workbench_page.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart' show MethodCall, MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _AllowRealHttpOverrides extends HttpOverrides {}

class _MemStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> projects = <String, MindMapProject>{};

  @override
  Future<void> deleteProject(String projectId) async =>
      projects.remove(projectId);

  @override
  Future<String> getStorageDescription() async => '内存测试';

  @override
  Future<ProjectIndex> loadIndex() async => _index;

  @override
  Future<NodeChatHistory?> loadNodeChat(String nodeId) async => null;

  @override
  Future<MindMapProject?> loadProject(String projectId) async =>
      projects[projectId];

  @override
  Future<void> saveIndex(ProjectIndex index) async => _index = index;

  @override
  Future<void> saveNodeChat(NodeChatHistory history) async {}

  @override
  Future<void> deleteNodeChat(String chatKey) async {}

  @override
  Future<void> deleteProjectChats(
    String projectId,
    Iterable<String> nodeIds,
  ) async {}

  @override
  Future<void> saveProject(MindMapProject project) async =>
      projects[project.id] = project;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(DesktopTrayService.channelName);

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    DesktopTrayService.instance.resetForTest();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    DesktopTrayService.instance.resetForTest();
  });

  test(
    '进入托盘低内存模式会清理缓存并压低图片缓存上限，同时本地 MCP 保持可写入，唤醒后恢复并可见新节点',
    () async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return switch (call.method) {
          'trimMemory' => 42 * 1024 * 1024,
          'getMemoryUsageBytes' => 42 * 1024 * 1024,
          'getLaunchAtStartup' => false,
          'setLaunchAtStartup' => true,
          _ => null,
        };
      });

      final tray = DesktopTrayService(
        channel: channel,
        isSupportedOverride: true,
        trimDelay: Duration.zero,
      );
      addTearDown(tray.dispose);

      final storage = _MemStorage();
      final ctrl = MindMapController(
        storage: storage,
        persistAppearance: false,
        enableLocalBridge: false,
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();
      await ctrl.startLocalMcpServer(port: 0);
      addTearDown(ctrl.stopLocalMcpServer);

      final project = ctrl.activeProject!;
      final rootId = project.rootNodeId;
      // 预热全局搜索缓存与图片缓存基线
      await GlobalSearchService.searchAllProjects(
        controller: ctrl,
        query: project.name,
      );
      final originalMaxBytes = PaintingBinding.instance.imageCache.maximumSizeBytes;
      final originalMaxCount = PaintingBinding.instance.imageCache.maximumSize;
      expect(GlobalSearchService.debugHasActiveEntry(ctrl), isTrue);

      // 退入托盘后台低内存模式
      await tray.enterHeadlessTrayMode(ctrl, hideNativeWindow: true);
      expect(tray.isHeadlessMode, isTrue);
      expect(
        PaintingBinding.instance.imageCache.maximumSizeBytes,
        DesktopTrayService.backgroundImageCacheMaxBytes,
      );
      expect(GlobalSearchService.debugHasActiveEntry(ctrl), isFalse);
      expect(calls.any((c) => c.method == 'hideToTray'), isTrue);
      expect(calls.any((c) => c.method == 'trimMemory'), isTrue);
      expect(tray.lastMemoryUsageBytes, 42 * 1024 * 1024);

      // 确认首次退入托盘携带了气泡提示参数
      final hideCall = calls.firstWhere((c) => c.method == 'hideToTray');
      expect((hideCall.arguments as Map<dynamic, dynamic>)['showBalloon'], isTrue);

      // 后台保活期间，外部 AI 通过本地 MCP 正常查询并新增子节点
      final mcpPort = ctrl.mcpActivePort;
      expect(ctrl.mcpServerState, HarnessServerState.running);
      final addRes = await HttpOverrides.runWithHttpOverrides(
        () async {
          final client = http.Client();
          try {
            return await client.post(
              Uri.parse('http://127.0.0.1:$mcpPort/mcp'),
              headers: <String, String>{
                'Content-Type': 'application/json',
                'Authorization': 'Bearer ${ctrl.mcpAuthToken}',
              },
              body: jsonEncode(<String, dynamic>{
                'jsonrpc': '2.0',
                'id': 1,
                'method': 'tools/call',
                'params': <String, dynamic>{
                  'name': 'add_child_nodes',
                  'arguments': <String, dynamic>{
                    'projectId': project.id,
                    'sheetId': project.activeSheetId,
                    'parentNodeId': rootId,
                    'nodes': const <Map<String, dynamic>>[
                      <String, dynamic>{'title': '后台 AI 写入节点'},
                    ],
                  },
                },
              }),
            );
          } finally {
            client.close();
          }
        },
        _AllowRealHttpOverrides(),
      );
      expect(addRes.statusCode, 200);
      expect(addRes.body, contains('addedCount'));
      expect(addRes.body, contains('createdNodeIds'));

      // 唤醒主窗口：恢复图片缓存上限并通知原生层显示窗口
      await tray.wakeFromTray();
      expect(tray.isHeadlessMode, isFalse);
      expect(
        PaintingBinding.instance.imageCache.maximumSizeBytes,
        originalMaxBytes,
      );
      expect(PaintingBinding.instance.imageCache.maximumSize, originalMaxCount);
      expect(calls.any((c) => c.method == 'showWindow'), isTrue);
      expect(
        ctrl.activeProject!.nodes.values
            .any((n) => n.title == '后台 AI 写入节点'),
        isTrue,
      );
    },
  );

  testWidgets(
    'ExMindApp 以 startInBackground 启动时仅渲染空壳，唤醒后正常挂载工作台',
    (tester) async {
      final headless = ValueNotifier<bool>(true);
      addTearDown(headless.dispose);

      await tester.pumpWidget(
        ExMindApp(
          storage: _MemStorage(),
          enableAutoOnboarding: false,
          persistOnboarding: false,
          startInBackground: true,
          headlessModeListenable: headless,
        ),
      );
      await tester.pump();

      expect(
        find.byKey(const ValueKey('tray_headless_placeholder')),
        findsOneWidget,
      );
      expect(find.byType(WorkbenchPage), findsNothing);

      // 模拟点击托盘图标唤醒
      headless.value = false;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(
        find.byKey(const ValueKey('tray_headless_placeholder')),
        findsNothing,
      );
      expect(find.byType(WorkbenchPage), findsOneWidget);
    },
  );

  testWidgets(
    'trayKeepAliveEnabled 默认开启且可持久化，设置页「本地 MCP」正确展示保活与自启控件',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        return switch (call.method) {
          'getMemoryUsageBytes' => 38 * 1024 * 1024,
          'getLaunchAtStartup' => false,
          'setLaunchAtStartup' => true,
          _ => null,
        };
      });

      final ctrl = MindMapController(
        storage: _MemStorage(),
        persistAppearance: true,
        enableLocalBridge: false,
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();
      expect(ctrl.trayKeepAliveEnabled, isTrue);

      ctrl.setTrayKeepAliveEnabled(false);
      await ctrl.flushSave();
      expect(ctrl.trayKeepAliveEnabled, isFalse);

      // 重建控制器确认持久化生效
      final ctrl2 = MindMapController(
        storage: _MemStorage(),
        persistAppearance: true,
        enableLocalBridge: false,
      );
      addTearDown(ctrl2.dispose);
      await ctrl2.initialize();
      expect(ctrl2.trayKeepAliveEnabled, isFalse);

      final aether = AppTheme.aetherData(
        brightness: Brightness.dark,
        seedColor: AppTheme.defaultSeed,
      );
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.enhanceMaterialTheme(aether.toThemeData()),
          home: AetherTheme(
            data: aether,
            child: AetherOverlayHost(
              child: Scaffold(
                body: SettingsPage(
                  controller: ctrl2,
                  focusMcpSection: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        find.byKey(const ValueKey('settings_tray_keep_alive_switch')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('settings_launch_at_startup_switch')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('settings_minimize_to_tray_now_btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('settings_quit_app_btn')),
        findsOneWidget,
      );
    },
  );
}
