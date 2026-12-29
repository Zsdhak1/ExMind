import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/ai_config.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/project_home_page.dart';
import 'package:exmind/ui/project_preview_painter.dart';
import 'package:exmind/ui/settings_page.dart';
import 'package:exmind/ui/workbench_chrome.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _InMemoryStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> _projects = <String, MindMapProject>{};
  final Map<String, NodeChatHistory> _chats = <String, NodeChatHistory>{};

  @override
  Future<ProjectIndex> loadIndex() async => _index;

  @override
  Future<void> saveIndex(ProjectIndex index) async {
    _index = ProjectIndex.fromJson(index.toJson());
  }

  @override
  Future<MindMapProject?> loadProject(String projectId) async {
    final p = _projects[projectId];
    return p == null ? null : MindMapProject.fromJson(p.toJson());
  }

  @override
  Future<void> saveProject(MindMapProject project) async {
    _projects[project.id] = MindMapProject.fromJson(project.toJson());
  }

  @override
  Future<void> deleteProject(String projectId) async {
    _projects.remove(projectId);
  }

  @override
  Future<NodeChatHistory?> loadNodeChat(String nodeId) async => _chats[nodeId];

  @override
  Future<void> saveNodeChat(NodeChatHistory history) async {
    _chats[history.nodeId] = history;
  }

  @override
  Future<void> deleteNodeChat(String chatKey) async {
    _chats.remove(chatKey);
  }

  @override
  Future<void> deleteProjectChats(
    String projectId,
    Iterable<String> nodeIds,
  ) async {
    _chats.removeWhere((k, _) => k.startsWith('${projectId}__'));
  }


  final Map<String, SavedDeliverableReport> _reports =
      <String, SavedDeliverableReport>{};

  @override
  Future<List<SavedDeliverableReport>> loadReportHistory() async {
    final list = _reports.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  @override
  Future<void> saveReportHistory(SavedDeliverableReport report) async {
    _reports[report.id] = report;
  }

  @override
  Future<void> deleteReportHistory(String reportId) async {
    _reports.remove(reportId);
  }

  @override
  Future<String> getStorageDescription() async => '内存测试存档';
}

class _TestSyncSettingsController extends MindMapController {
  _TestSyncSettingsController({
    required super.storage,
    this.fakeSyncing = false,
    this.fakeEphemeralStore = false,
    this.fakeCredentialWarning,
  }) : super(persistAppearance: false, enableLocalBridge: false);

  final bool fakeSyncing;
  final bool fakeEphemeralStore;
  final String? fakeCredentialWarning;

  @override
  bool get isSyncingGitHub => fakeSyncing;

  @override
  bool get usesEphemeralCredentialStore => fakeEphemeralStore;

  @override
  String? get credentialStorageWarning => fakeCredentialWarning;
}

void main() {
  test('MindMapController 支持标星收藏、复制副本、跨项目重命名及回收站恢复/清空', () async {
    final storage = _InMemoryStorage();
    final ctrl = MindMapController(
      storage: storage,
      persistAppearance: false,
      enableLocalBridge: false,
    );
    await ctrl.initialize();

    final firstId = ctrl.activeProject!.id;
    await ctrl.createProject('项目 Beta');
    final secondId = ctrl.activeProject!.id;
    expect(ctrl.projects.length, 2);

    // 标星非当前项目
    await ctrl.toggleProjectStarred(firstId);
    expect(ctrl.starredProjects.map((e) => e.id), contains(firstId));

    // 直接重命名非当前项目
    await ctrl.renameProject(firstId, '核心路线图 v2');
    expect(
      ctrl.projects.firstWhere((e) => e.id == firstId).name,
      '核心路线图 v2',
    );
    final loadedFirst = await ctrl.loadProjectSnapshot(firstId);
    expect(loadedFirst?.name, '核心路线图 v2');

    // 复制副本（不强切活动项目）
    final copy = await ctrl.duplicateProject(firstId);
    expect(copy, isNotNull);
    expect(copy!.name, '核心路线图 v2 (副本)');
    expect(ctrl.activeProject!.id, secondId);
    expect(ctrl.projects.length, 3);

    // 移入回收站并恢复
    await ctrl.moveProjectToTrash(copy.id);
    expect(ctrl.projects.length, 2);
    expect(ctrl.trashedProjects.length, 1);
    expect(ctrl.trashedProjects.first.id, copy.id);

    await ctrl.restoreProjectFromTrash(copy.id);
    expect(ctrl.projects.length, 3);
    expect(ctrl.trashedProjects, isEmpty);

    // 再次移入回收站并清空
    await ctrl.moveProjectToTrash(copy.id);
    final removed = await ctrl.emptyTrash();
    expect(removed, 1);
    expect(ctrl.trashedProjects, isEmpty);
    expect(ctrl.projects.length, 2);

    ctrl.dispose();
  });

  testWidgets('统一项目管理主页支持矢量微缩预览卡、星标筛选、搜索、回收站与无损切回画布', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = _InMemoryStorage();
    await tester.pumpWidget(ExMindApp(storage: storage));
    await tester.pumpAndSettle();

    // 1. 点击顶栏主页图标按钮进入统一项目管理主页
    final openHomeBtn = find.byKey(const ValueKey('open_home_page_btn'));
    expect(openHomeBtn, findsOneWidget);
    await tester.tap(openHomeBtn);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('project_home_page')), findsOneWidget);
    expect(find.byKey(const ValueKey('home_create_project_card')), findsOneWidget);
    expect(find.byType(ProjectThumbnailPreview), findsOneWidget);
    expect(find.text('ExMind 开发路线图'), findsWidgets);

    // 2. 在主页通过「新建项目」卡片创建第二个项目并自动进入画布
    await tester.tap(find.byKey(const ValueKey('home_create_project_card')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(AetherTextField).last, 'Q4 产品规划');
    await tester.tap(find.text('创建'));
    await tester.pumpAndSettle();

    // 创建后已退出主页并切到新项目画布
    expect(find.byKey(const ValueKey('project_home_page')), findsNothing);
    expect(find.text('Q4 产品规划'), findsWidgets);

    // 3. 使用 Ctrl+H 再次打开主页，现在能看到 2 张实时微缩预览卡
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyH);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyH);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('project_home_page')), findsOneWidget);
    expect(find.byType(ProjectThumbnailPreview), findsNWidgets(2));

    // 4. 在主页搜索过滤
    await tester.tap(find.byKey(const ValueKey('home_search_btn')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('home_search_field')),
      '产品规划',
    );
    await tester.pumpAndSettle();
    expect(find.byType(ProjectThumbnailPreview), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('home_search_close_btn')));
    await tester.pumpAndSettle();

    // 5. 切换「星标项目」空状态 & 「回收站」空状态
    await tester.tap(find.byKey(const ValueKey('home_nav_starred')));
    await tester.pumpAndSettle();
    expect(find.text('还没有星标项目'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('home_nav_trash')));
    await tester.pumpAndSettle();
    expect(find.text('回收站为空'), findsOneWidget);

    // 6. 点击「返回画布」无缝回到当前画布
    await tester.tap(find.byKey(const ValueKey('home_return_canvas_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('project_home_page')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('手机端(<600dp)采用原生顶栏+底栏导航+FAB+滑卡，平板窄窗(640dp)保留抽屉导航且零溢出',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = _InMemoryStorage();
    await tester.pumpWidget(ExMindApp(storage: storage));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('open_home_page_btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('project_home_page')), findsOneWidget);
    expect(find.byType(AetherTopAppBar), findsOneWidget);
    expect(find.byKey(const ValueKey('home_mobile_nav_bar')), findsOneWidget);
    expect(find.byKey(const ValueKey('home_mobile_fab_menu')), findsOneWidget);
    expect(find.byKey(const ValueKey('home_mobile_more_btn')), findsOneWidget);
    expect(find.byType(AetherPullToRefresh), findsOneWidget);
    expect(find.byType(AetherSwipeListItem), findsWidgets);

    // 切换底部 4 个导航页签（收藏 / 回收站 / 全部 / 最近）零溢出
    await tester.tap(find.descendant(
      of: find.byKey(const ValueKey('home_mobile_nav_bar')),
      matching: find.text('收藏'),
    ));
    await tester.pumpAndSettle();
    expect(find.text('还没有收藏导图'), findsOneWidget);

    await tester.tap(find.descendant(
      of: find.byKey(const ValueKey('home_mobile_nav_bar')),
      matching: find.text('回收站'),
    ));
    await tester.pumpAndSettle();
    expect(find.text('回收站为空'), findsOneWidget);

    await tester.tap(find.descendant(
      of: find.byKey(const ValueKey('home_mobile_nav_bar')),
      matching: find.text('最近'),
    ));
    await tester.pumpAndSettle();

    // 展开底部 AetherFabMenu 验证「AI 一键生成」「导入本地文件」等快捷入口
    await tester.tap(find.byKey(const ValueKey('home_mobile_fab_menu')));
    await tester.pumpAndSettle();
    expect(find.text('AI 一键生成'), findsOneWidget);
    expect(find.text('导入本地文件'), findsOneWidget);
    expect(find.text('新建导图'), findsWidgets);
    // 关闭 FAB 菜单
    await tester.tap(find.byKey(const ValueKey('home_mobile_fab_menu')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // 切至 640x844 平板窄窗验证折叠抽屉导航仍保持可用
    tester.view.physicalSize = const Size(640, 844);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home_mobile_drawer_btn')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('home_mobile_drawer_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home_ai_generate_btn')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AetherDensity.touch 下主页搜索框零溢出（宽屏与窄屏）', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = _InMemoryStorage();
    final ctrl = MindMapController(
      storage: storage,
      persistAppearance: false,
      enableLocalBridge: false,
    );
    await ctrl.initialize();
    addTearDown(ctrl.dispose);

    final aether = AppTheme.aetherData(
      brightness: Brightness.light,
      density: AetherDensity.touch,
    );
    final material = AppTheme.enhanceMaterialTheme(aether.toThemeData());

    await tester.pumpWidget(
      MaterialApp(
        theme: material,
        home: AetherTheme(
          data: aether,
          child: AetherOverlayHost(
            child: ProjectHomePage(
              controller: ctrl,
              onOpenProject: (_) async {},
              onReturnToCanvas: () {},
              onCreateProject: () async {},
              onAiGenerateProject: () async {},
              onImportLocalFile: () async {},
              onExportProject: (_) async {},
              onOpenDeliverablesHub: () {},
              onOpenSettings: () {},
              onOpenAiSettings: () {},
              onOpenCloudSyncSettings: () {},
              onOpenGitHubAuth: () {},
              onCheckForUpdate: () {},
              onOpenAbout: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 宽屏展开搜索框零溢出
    await tester.tap(find.byKey(const ValueKey('home_search_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home_search_field')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 窄屏（680dp）搜索框零溢出
    tester.view.physicalSize = const Size(680, 800);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home_search_field')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('移动端列表卡片与平板网格卡片长按均可弹出项目更多操作菜单且不误打开项目',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = _InMemoryStorage();
    final ctrl = MindMapController(
      storage: storage,
      persistAppearance: false,
      enableLocalBridge: false,
    );
    await ctrl.initialize();
    addTearDown(ctrl.dispose);

    final projectId = ctrl.activeProject!.id;
    final openedIds = <String>[];
    final aether = AppTheme.aetherData(
      brightness: Brightness.light,
      density: AetherDensity.standard,
    );
    final material = AppTheme.enhanceMaterialTheme(aether.toThemeData());

    await tester.pumpWidget(
      MaterialApp(
        theme: material,
        home: AetherTheme(
          data: aether,
          child: AetherOverlayHost(
            child: ProjectHomePage(
              controller: ctrl,
              onOpenProject: (id) async => openedIds.add(id),
              onReturnToCanvas: () {},
              onCreateProject: () async {},
              onAiGenerateProject: () async {},
              onImportLocalFile: () async {},
              onExportProject: (_) async {},
              onOpenDeliverablesHub: () {},
              onOpenSettings: () {},
              onOpenAiSettings: () {},
              onOpenCloudSyncSettings: () {},
              onOpenGitHubAuth: () {},
              onCheckForUpdate: () {},
              onOpenAbout: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final cardFinder = find.byKey(ValueKey('home_project_card_$projectId'));
    expect(cardFinder, findsOneWidget);

    // 1. 手机端（390x844）列表卡片长按弹出更多操作菜单且不误打开项目
    await tester.longPress(cardFinder);
    await tester.pumpAndSettle();
    expect(find.text('重命名'), findsOneWidget);
    expect(find.text('移入回收站'), findsOneWidget);
    expect(openedIds, isEmpty);

    // 关闭菜单
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    // 2. 平板/横屏（840x600）网格卡片长按弹出更多操作菜单且不误打开项目
    tester.view.physicalSize = const Size(840, 600);
    await tester.pumpAndSettle();
    await tester.longPress(cardFinder);
    await tester.pumpAndSettle();
    expect(find.text('重命名'), findsOneWidget);
    expect(find.text('复制副本'), findsOneWidget);
    expect(openedIds, isEmpty);
    expect(tester.takeException(), isNull);
  });

  test('分享预览态下移入回收站/删除项目不损坏 lastActiveProjectId 且不落盘临时导图', () async {
    final storage = _InMemoryStorage();
    final ctrl = MindMapController(
      storage: storage,
      persistAppearance: false,
      enableLocalBridge: false,
    );
    await ctrl.initialize();
    addTearDown(ctrl.dispose);

    final firstId = ctrl.activeProject!.id;
    await ctrl.createProject('项目二');
    final secondId = ctrl.activeProject!.id;

    final shared = MindMapProject.createEmpty(
      id: 'shared_temp_preview',
      name: '临时分享导图',
    );
    ctrl.enterSharedPreviewMode(
      sharedProject: shared,
      shareId: 'share_demo',
    );
    expect(ctrl.isViewingSharedProject, isTrue);

    await ctrl.moveProjectToTrash(firstId);
    final idxAfterTrash = await storage.loadIndex();
    expect(idxAfterTrash.lastActiveProjectId, secondId);
    expect(ctrl.activeProject!.id, secondId);
    expect(await storage.loadProject('shared_temp_preview'), isNull);

    // 再次进入分享预览后彻底删除回收站项目
    ctrl.enterSharedPreviewMode(
      sharedProject: shared,
      shareId: 'share_demo_2',
    );
    await ctrl.deleteProject(firstId);
    final idxAfterDelete = await storage.loadIndex();
    expect(idxAfterDelete.lastActiveProjectId, secondId);
    expect(ctrl.activeProject!.id, secondId);
    expect(await storage.loadProject('shared_temp_preview'), isNull);
  });

  testWidgets('长模型名下主页侧栏 AI 助手条目采用上下两行排版，不挤压标题为竖排',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = _InMemoryStorage();
    final ctrl = MindMapController(
      storage: storage,
      initialAiConfig: const AiConfig(
        apiKey: 'sk-test-demo',
        model: 'auto/kimi-k3.2-flash',
      ),
      persistAppearance: false,
      enableLocalBridge: false,
    );
    await ctrl.initialize();
    addTearDown(ctrl.dispose);

    final aether = AppTheme.aetherData(
      brightness: Brightness.dark,
      density: AetherDensity.standard,
    );
    final material = AppTheme.enhanceMaterialTheme(aether.toThemeData());

    await tester.pumpWidget(
      MaterialApp(
        theme: material,
        home: AetherTheme(
          data: aether,
          child: AetherOverlayHost(
            child: ProjectHomePage(
              controller: ctrl,
              onOpenProject: (_) async {},
              onReturnToCanvas: () {},
              onCreateProject: () async {},
              onAiGenerateProject: () async {},
              onImportLocalFile: () async {},
              onExportProject: (_) async {},
              onOpenDeliverablesHub: () {},
              onOpenSettings: () {},
              onOpenAiSettings: () {},
              onOpenCloudSyncSettings: () {},
              onOpenGitHubAuth: () {},
              onCheckForUpdate: () {},
              onOpenAbout: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final tileFinder = find.byKey(const ValueKey('home_ai_status_tile'));
    expect(tileFinder, findsOneWidget);
    final tile = tester.widget<AetherListItem>(tileFinder);
    expect(tile.title, 'AI 助手');
    expect(tile.subtitle, 'auto/kimi-k3.2-flash');
    expect(tile.trailingText, isNull);

    final titleRect = tester.getRect(
      find.descendant(of: tileFinder, matching: find.text('AI 助手')),
    );
    final modelRect = tester.getRect(
      find.descendant(
        of: tileFinder,
        matching: find.text('auto/kimi-k3.2-flash'),
      ),
    );
    // 标题保持单行紧凑高度，模型名位于标题下方而非右侧挤压
    expect(titleRect.height, lessThan(28));
    expect(modelRect.top, greaterThanOrEqualTo(titleRect.bottom - 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('pullGitHubProjectsWithToast 并发同步时展示 info 提示而非成功提示',
      (tester) async {
    final storage = _InMemoryStorage();
    final ctrl = _TestSyncSettingsController(
      storage: storage,
      fakeSyncing: true,
    );
    await ctrl.initialize();
    addTearDown(ctrl.dispose);

    final aether = AppTheme.aetherData(
      brightness: Brightness.light,
      density: AetherDensity.standard,
    );
    final material = AppTheme.enhanceMaterialTheme(aether.toThemeData());

    await tester.pumpWidget(
      MaterialApp(
        theme: material,
        home: AetherTheme(
          data: aether,
          child: AetherOverlayHost(
            child: Scaffold(
              body: Builder(
                builder: (context) => AetherButton(
                  key: const ValueKey('trigger_pull_btn'),
                  label: '拉取',
                  onPressed: () => pullGitHubProjectsWithToast(context, ctrl),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('trigger_pull_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('正在同步中，请稍候'), findsOneWidget);
    final toast = tester.widget<AetherToastBanner>(
      find.byType(AetherToastBanner),
    );
    expect(toast.tone, AetherFeedbackTone.info);
    expect(tester.takeException(), isNull);
  });

  testWidgets('设置页渲染安全存储受限警告、临时凭证开关及强制全量拉取按钮', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final storage = _InMemoryStorage();
    final ctrl = _TestSyncSettingsController(
      storage: storage,
      fakeEphemeralStore: true,
      fakeCredentialWarning: '系统钥匙串不可用，敏感凭证仅保留在当前会话。',
    );
    await ctrl.initialize();
    addTearDown(ctrl.dispose);

    final aether = AppTheme.aetherData(
      brightness: Brightness.light,
      density: AetherDensity.standard,
    );
    final material = AppTheme.enhanceMaterialTheme(aether.toThemeData());

    await tester.pumpWidget(
      MaterialApp(
        theme: material,
        home: AetherTheme(
          data: aether,
          child: AetherOverlayHost(
            child: Scaffold(
              body: SettingsPage(controller: ctrl),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('settings_credential_warning_alert')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('settings_web_ephemeral_credentials_switch')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    // 切换至云端同步页验证强制全量拉取按钮渲染
    await tester.pumpWidget(
      MaterialApp(
        theme: material,
        home: AetherTheme(
          data: aether,
          child: AetherOverlayHost(
            child: Scaffold(
              body: SettingsPage(
                key: const ValueKey('settings_cloud_tab'),
                controller: ctrl,
                focusCloudSyncSection: true,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('gh_force_pull_btn')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
