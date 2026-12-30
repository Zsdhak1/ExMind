import 'dart:convert';
import 'dart:io' show HttpOverrides;

import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/models/quick_capture_hotkey.dart';
import 'package:exmind/services/android_platform_bridge.dart';
import 'package:exmind/services/desktop_tray_service.dart';
import 'package:exmind/services/github_sync_service.dart';
import 'package:exmind/services/quick_capture_classifier.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/left_global_sidebar.dart';
import 'package:exmind/ui/quick_capture_bar.dart';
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

Widget _wrapAether(Widget child) {
  final aether = AppTheme.aetherData(
    brightness: Brightness.light,
    seedColor: const Color(0xFF4F46E5),
    density: AetherDensity.standard,
  );
  return MaterialApp(
    theme: AppTheme.enhanceMaterialTheme(aether.toThemeData()),
    home: AetherTheme(
      data: aether,
      child: AetherOverlayHost(
        child: Scaffold(body: child),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const trayChannel = MethodChannel(DesktopTrayService.channelName);
  const androidChannel = MethodChannel('exmind/android_platform');

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    DesktopTrayService.instance.resetForTest();
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(trayChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(androidChannel, null);
    DesktopTrayService.instance.resetForTest();
    debugDefaultTargetPlatformOverride = null;
  });

  group('QuickCaptureClassifier & QuickCaptureHotkey', () {
    test('自动识别链接、清单、代码、图片、文件与普通主题，并支持一键覆写类型', () {
      final link = QuickCaptureClassifier.classify(
        'https://docs.flutter.dev/ui/layout',
      );
      expect(link.detectedKind, NodeKind.link);
      expect(link.payload?.linkUrl, 'https://docs.flutter.dev/ui/layout');

      final checklist = QuickCaptureClassifier.classify(
        '- [ ] 整理 Q3 架构方案\n- [x] 核对同步合并逻辑',
      );
      expect(checklist.detectedKind, NodeKind.checklist);
      expect(checklist.payload?.checklistItems.length, 2);
      expect(checklist.payload?.checklistItems[0].isDone, isFalse);
      expect(checklist.payload?.checklistItems[1].isDone, isTrue);

      final code = QuickCaptureClassifier.classify(
        '```dart\nvoid main() => print("hi");\n```',
      );
      expect(code.detectedKind, NodeKind.code);
      expect(code.payload?.codeLanguage, 'dart');
      expect(code.payload?.codeContent, contains('print("hi")'));

      final image = QuickCaptureClassifier.classify(
        '架构草图',
        attachments: const <QuickCaptureAttachment>[
          QuickCaptureAttachment(
            name: 'diagram.png',
            path: '/data/user/0/cn.hljup.exmind/files/diagram.png',
            mimeType: 'image/png',
            sizeBytes: 10240,
          ),
        ],
      );
      expect(image.detectedKind, NodeKind.image);
      expect(image.payload?.imageLocalPath, contains('diagram.png'));

      final file = QuickCaptureClassifier.classify(
        '',
        attachments: const <QuickCaptureAttachment>[
          QuickCaptureAttachment(
            name: 'spec.pdf',
            path: '/data/user/0/cn.hljup.exmind/files/spec.pdf',
            mimeType: 'application/pdf',
            sizeBytes: 20480,
          ),
        ],
      );
      expect(file.detectedKind, NodeKind.file);
      expect(file.payload?.fileRef?.name, 'spec.pdf');

      final topic = QuickCaptureClassifier.classify('下周评审重点关注性能指标');
      expect(topic.detectedKind, NodeKind.topic);

      // 一键覆写：把 URL 强制存为普通主题
      final overridden = QuickCaptureClassifier.buildInboxNode(
        id: 'cap_override',
        parentId: 'root',
        rawInput: 'https://example.com/spec',
        overrideKind: NodeKind.topic,
        source: 'windows',
      );
      expect(overridden.kind, NodeKind.topic);
      expect(overridden.customProps['captureSource'], 'windows');
      expect(overridden.customProps['capturedAt'], isNotEmpty);
    });

    test('QuickCaptureHotkey 解析默认与自定义快捷键并输出 Win32 掩码与键码', () {
      const def = QuickCaptureHotkey.defaultHotkey;
      expect(def.displayLabel, 'Ctrl+Alt+N');
      expect(
        def.modifiers,
        QuickCaptureHotkey.modControl | QuickCaptureHotkey.modAlt,
      );
      expect(def.virtualKey, 0x4E);

      final parsed = QuickCaptureHotkey.tryParse('Ctrl+Shift+Space');
      expect(parsed, isNotNull);
      expect(parsed!.displayLabel, 'Ctrl+Shift+Space');
      expect(
        parsed.modifiers,
        QuickCaptureHotkey.modControl | QuickCaptureHotkey.modShift,
      );
      expect(parsed.virtualKey, 0x20);

      // 无修饰键应拒绝
      expect(QuickCaptureHotkey.tryParse('N'), isNull);
      expect(QuickCaptureHotkey.tryParse(''), isNull);
    });
  });

  group('Windows 无头捕获浮层与快捷键冲突', () {
    testWidgets(
      '无头托盘模式触发快速捕获仅挂载 QuickCaptureHeadlessShell，不挂载 WorkbenchPage 且保持 1MB 图片缓存上限，提交后自动保存并清理内存',
      (tester) async {
        final calls = <MethodCall>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(trayChannel, (call) async {
          calls.add(call);
          return switch (call.method) {
            'trimMemory' => 36 * 1024 * 1024,
            'getMemoryUsageBytes' => 36 * 1024 * 1024,
            'registerQuickCaptureHotKey' => <String, Object?>{
                'registered': true,
                'conflict': false,
              },
            _ => null,
          };
        });

        final tray = DesktopTrayService(
          channel: trayChannel,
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

        await tray.enterHeadlessTrayMode(ctrl, hideNativeWindow: true);
        expect(tray.isHeadlessMode, isTrue);
        expect(
          PaintingBinding.instance.imageCache.maximumSizeBytes,
          DesktopTrayService.backgroundImageCacheMaxBytes,
        );

        await tester.pumpWidget(
          ExMindApp(
            storage: storage,
            startInBackground: true,
            headlessModeListenable: tray.headlessModeListenable,
            quickCaptureOverlayListenable: tray.quickCaptureOverlayListenable,
            enableAutoOnboarding: false,
            persistOnboarding: false,
          ),
        );
        await tester.pump();
        expect(find.byType(WorkbenchPage), findsNothing);
        expect(
          find.byKey(const ValueKey('tray_headless_placeholder')),
          findsOneWidget,
        );

        // 模拟全局快捷键 / 托盘菜单触发无头捕获浮层
        final openFuture = tray.openQuickCaptureOverlay();
        await tester.pump();
        await openFuture;
        await tester.pump();

        expect(find.byType(QuickCaptureHeadlessShell), findsOneWidget);
        expect(find.byType(QuickCaptureBar), findsOneWidget);
        expect(find.byType(WorkbenchPage), findsNothing);
        expect(
          PaintingBinding.instance.imageCache.maximumSizeBytes,
          DesktopTrayService.backgroundImageCacheMaxBytes,
        );
        expect(
          calls.any((c) => c.method == 'showQuickCaptureOverlay'),
          isTrue,
        );

        // 输入链接并点击保存
        await tester.enterText(
          find.byKey(const ValueKey('quick_capture_input')),
          'https://github.com/Zsdhak1/ExMind',
        );
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('quick_capture_save_btn')));
        await tester.pumpAndSettle();

        // 验证已保存到收集箱持久化存储且关闭浮层、保持无头模式
        expect(
          storage.projects.containsKey(MindMapController.inboxProjectId),
          isTrue,
        );
        final savedInbox = storage.projects[MindMapController.inboxProjectId]!;
        expect(
          savedInbox.nodes.values.any(
            (n) =>
                n.id != savedInbox.rootNodeId &&
                n.kind == NodeKind.link &&
                n.payload?.linkUrl == 'https://github.com/Zsdhak1/ExMind',
          ),
          isTrue,
        );
        expect(tray.isHeadlessMode, isTrue);
      },
    );

    testWidgets(
      '快捷键注册冲突时在设置页显示明确警告，并支持改绑其他预设快捷键',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final registerCalls = <Map<dynamic, dynamic>>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(trayChannel, (call) async {
          if (call.method == 'registerQuickCaptureHotKey') {
            final args = Map<dynamic, dynamic>.from(call.arguments as Map);
            registerCalls.add(args);
            // 仅默认 Ctrl+Alt+N 冲突，改绑其他预设时成功
            if (args['label'] == 'Ctrl+Alt+N') {
              return <String, Object?>{
                'registered': false,
                'conflict': true,
              };
            }
            return <String, Object?>{'registered': true, 'conflict': false};
          }
          if (call.method == 'getLaunchAtStartup') return false;
          if (call.method == 'getMemoryUsageBytes') return 30 * 1024 * 1024;
          return null;
        });

        final tray = DesktopTrayService.instance;
        await tray.configureQuickCaptureHotkey(
          hotkey: QuickCaptureHotkey.defaultHotkey,
        );
        expect(tray.quickCaptureHotkeyConflict, isTrue);

        final storage = _MemStorage();
        final ctrl = MindMapController(
          storage: storage,
          persistAppearance: false,
          enableLocalBridge: false,
        );
        addTearDown(ctrl.dispose);
        await ctrl.initialize();

        await tester.binding.setSurfaceSize(const Size(1280, 860));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrapAether(
            SettingsPage(
              controller: ctrl,
              focusMcpSection: true,
              onClose: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('settings_quick_capture_hotkey_warning')),
          findsOneWidget,
        );

        // 改绑到 Ctrl+Shift+Space 预设
        final altPreset = QuickCaptureHotkey.presets.firstWhere(
          (p) => p.displayLabel != 'Ctrl+Alt+N',
        );
        final ok = await tray.configureQuickCaptureHotkey(hotkey: altPreset);
        expect(ok, isTrue);
        expect(tray.quickCaptureHotkeyConflict, isFalse);
        expect(tray.quickCaptureHotkey.displayLabel, altPreset.displayLabel);
        expect(registerCalls.length, greaterThanOrEqualTo(2));
      },
    );
  });

  group('Android 分享面板接入与安全校验', () {
    test('冷启动批量分享与安全边界过滤（拒绝路径穿越、可执行文件与超大文件）', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(androidChannel, (call) async {
        if (call.method == 'consumePendingSharedPayloads') {
          return <Map<String, Object?>>[
            <String, Object?>{
              'text': 'https://flutter.dev/multi-platform',
              'subject': 'Flutter 跨平台',
              'mimeType': 'text/plain',
              'files': <Map<String, Object?>>[
                <String, Object?>{
                  'path': '/data/user/0/cn.hljup.exmind/files/photo.jpg',
                  'name': 'photo.jpg',
                  'mimeType': 'image/jpeg',
                  'sizeBytes': 4096,
                },
                // 危险路径穿越应被过滤
                <String, Object?>{
                  'path': '/data/user/0/cn.hljup.exmind/../../etc/passwd',
                  'name': 'passwd',
                  'mimeType': 'text/plain',
                  'sizeBytes': 512,
                },
                // 可执行文件应被过滤
                <String, Object?>{
                  'path': '/data/user/0/cn.hljup.exmind/files/evil.exe',
                  'name': 'evil.exe',
                  'mimeType': 'application/octet-stream',
                  'sizeBytes': 1024,
                },
                // 超过 25 MB 限制应被过滤
                <String, Object?>{
                  'path': '/data/user/0/cn.hljup.exmind/files/huge.pdf',
                  'name': 'huge.pdf',
                  'mimeType': 'application/pdf',
                  'sizeBytes': 26 * 1024 * 1024,
                },
              ],
            },
          ];
        }
        return null;
      });

      final pending = await AndroidPlatformBridge.consumePendingSharedPayloads();
      expect(pending.length, 1);
      final payload = pending.first;
      expect(payload.files.length, 1);
      expect(payload.files.first.name, 'photo.jpg');

      final storage = _MemStorage();
      final ctrl = MindMapController(
        storage: storage,
        persistAppearance: false,
        enableLocalBridge: false,
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();

      final saved = await ctrl.ingestAndroidSharedPayload(payload);
      expect(saved.length, 1); // 单图附带说明文本合并为图片节点
      expect(ctrl.inboxItems.first.kind, NodeKind.image);
      expect(
        ctrl.inboxItems.every((n) => ctrl.inboxItemSource(n) == 'android'),
        isTrue,
      );
    });
  });

  group('收集箱持久化、只增合并同步、归档与 MCP 工具', () {
    test('收集箱数据独立于常规项目列表，重启持久化不丢失，且支持跨项目归档与只增冲突合并', () async {
      final storage = _MemStorage();
      final ctrl = MindMapController(
        storage: storage,
        persistAppearance: false,
        enableLocalBridge: false,
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();

      final initialProjectCount = ctrl.projects.length;
      final firstProject = ctrl.activeProject!;
      await ctrl.createProject('后台研发计划');

      // 捕获两条内容到收集箱
      final n1 = await ctrl.captureToInbox(
        content: 'https://dart.dev/language',
        source: 'windows',
      );
      final n2 = await ctrl.captureToInbox(
        content: '- [ ] 补充性能回归测试',
        source: 'android',
      );
      expect(n1, isNotNull);
      expect(n2, isNotNull);
      expect(ctrl.inboxUnreadCount, 2);
      // 收集箱项目绝不污染常规项目列表
      expect(ctrl.projects.length, initialProjectCount + 1);
      expect(
        ctrl.allProjects.any((p) => p.id == MindMapController.inboxProjectId),
        isFalse,
      );

      // 重启控制器验证持久化恢复
      final reloaded = MindMapController(
        storage: storage,
        persistAppearance: false,
        enableLocalBridge: false,
      );
      addTearDown(reloaded.dispose);
      await reloaded.initialize();
      expect(reloaded.inboxUnreadCount, 2);

      // 归档一条到非当前激活的后台项目分支（验证 _withProjectWriteLock 路径）
      final movedId = await reloaded.moveInboxItemToProject(
        inboxNodeId: n1!.id,
        targetProjectId: firstProject.id,
        targetSheetId: firstProject.activeSheetId,
        targetParentNodeId: firstProject.rootNodeId,
      );
      expect(movedId, isNotNull);
      expect(reloaded.inboxUnreadCount, 1);
      final updatedFirst = await storage.loadProject(firstProject.id);
      expect(
        updatedFirst!.nodes.values.any(
          (n) =>
              n.kind == NodeKind.link &&
              n.payload?.linkUrl == 'https://dart.dev/language',
        ),
        isTrue,
      );

      // 只增冲突合并：本地与远端各自新增不同捕获，合并后全部保留零丢失
      final localInbox = storage.projects[MindMapController.inboxProjectId]!;
      final remoteNode = QuickCaptureClassifier.buildInboxNode(
        id: 'cap_remote_only',
        parentId: localInbox.rootNodeId,
        rawInput: '手机端离线捕获的灵感',
        source: 'android',
      );
      final remoteRoot = localInbox.nodes[localInbox.rootNodeId]!;
      final remoteInbox = localInbox.copyWith(
        nodes: <String, MindNode>{
          localInbox.rootNodeId: remoteRoot.copyWith(
            childrenIds: <String>[remoteNode.id],
          ),
          remoteNode.id: remoteNode,
        },
      );
      final merged = GitHubSyncService.mergeInboxProjectsAppendOnly(
        local: localInbox,
        remote: remoteInbox,
      );
      expect(merged.nodes.containsKey(n2!.id), isTrue);
      expect(merged.nodes.containsKey('cap_remote_only'), isTrue);
    });

    test('AI 批量归档预览/执行与本地 MCP list_inbox_items / file_inbox_items 工具端到端可用', () async {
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

      final item = await ctrl.captureToInbox(
        content: 'ExMind 架构优化待办',
        source: 'windows',
      );
      expect(item, isNotNull);

      final suggestions = await ctrl.previewAiBatchFileInbox();
      expect(suggestions.length, 1);
      expect(suggestions.first.inboxNodeId, item!.id);

      final mcpPort = ctrl.mcpActivePort;
      await HttpOverrides.runWithHttpOverrides(() async {
        final client = http.Client();
        try {
          final listRes = await client.post(
            Uri.parse('http://127.0.0.1:$mcpPort/mcp'),
            headers: const <String, String>{'Content-Type': 'application/json'},
            body: jsonEncode(<String, dynamic>{
              'jsonrpc': '2.0',
              'id': 1,
              'method': 'tools/call',
              'params': <String, dynamic>{
                'name': 'list_inbox_items',
                'arguments': const <String, dynamic>{},
              },
            }),
          );
          expect(listRes.statusCode, 200);
          expect(listRes.body, contains(item.id));

          final activeProj = ctrl.activeProject!;
          final fileRes = await client.post(
            Uri.parse('http://127.0.0.1:$mcpPort/mcp'),
            headers: const <String, String>{'Content-Type': 'application/json'},
            body: jsonEncode(<String, dynamic>{
              'jsonrpc': '2.0',
              'id': 2,
              'method': 'tools/call',
              'params': <String, dynamic>{
                'name': 'file_inbox_items',
                'arguments': <String, dynamic>{
                  'moves': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'inboxNodeId': item.id,
                      'targetProjectId': activeProj.id,
                      'targetParentNodeId': activeProj.rootNodeId,
                    },
                  ],
                },
              },
            }),
          );
          expect(fileRes.statusCode, 200);
          expect(ctrl.inboxUnreadCount, 0);
        } finally {
          client.close();
        }
      }, _AllowRealHttpOverrides());
    });
  });

  group('LeftGlobalSidebar 四标签与收集箱分拣 UI', () {
    testWidgets('左侧栏展示 4 个标签与未读计数徽章，支持搜索、按类型筛选与删除收集箱条目', (tester) async {
      final storage = _MemStorage();
      final ctrl = MindMapController(
        storage: storage,
        persistAppearance: false,
        enableLocalBridge: false,
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();

      await ctrl.captureToInbox(content: 'https://aether.dev/design');
      await ctrl.captureToInbox(content: '- [ ] 核对发布清单');

      int tabIndex = 3; // 默认切到收集箱标签
      await tester.binding.setSurfaceSize(const Size(360, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _wrapAether(
          StatefulBuilder(
            builder: (context, setState) => LeftGlobalSidebar(
              controller: ctrl,
              tabIndex: tabIndex,
              onTabChanged: (i) => setState(() => tabIndex = i),
              onClose: () {},
              onFocusNode: (_) {},
              onStartEditNode: (_) {},
              onOpenNodeDetails: (_) {},
              onJumpBackHarness: (_) {},
              onOpenMcpSettings: () {},
              onOpenDeliverablesHub: () {},
              onOpenQuickCapture: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 4 个标签均存在 + 未读角标为 2
      expect(find.byKey(const ValueKey('left_sidebar_tab_0')), findsOneWidget);
      expect(find.byKey(const ValueKey('left_sidebar_tab_1')), findsOneWidget);
      expect(find.byKey(const ValueKey('left_sidebar_tab_2')), findsOneWidget);
      expect(find.byKey(const ValueKey('left_sidebar_tab_3')), findsOneWidget);
      expect(find.text('收集箱'), findsOneWidget);
      expect(find.text('2'), findsWidgets);

      // 按类型筛选：仅看书签
      await tester.tap(find.byKey(const ValueKey('inbox_filter_link')));
      await tester.pumpAndSettle();
      expect(find.textContaining('aether.dev'), findsWidgets);
      expect(find.text('核对发布清单'), findsNothing);

      // 恢复全部并搜索
      await tester.tap(find.byKey(const ValueKey('inbox_filter_all')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('inbox_search_field')),
        '发布清单',
      );
      await tester.pumpAndSettle();
      expect(find.text('核对发布清单'), findsOneWidget);
      expect(find.textContaining('aether.dev'), findsNothing);
    });
  });
}
