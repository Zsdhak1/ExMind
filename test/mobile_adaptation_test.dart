import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/canvas/canvas_quick_bars.dart';
import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/canvas/node_card.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/state/onboarding_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/deliverables_hub_page.dart';
import 'package:exmind/ui/import_export_dialog.dart';
import 'package:exmind/ui/onboarding_guide_sheet.dart';
import 'package:exmind/ui/shortcuts_cheatsheet_sheet.dart';
import 'package:exmind/ui/workbench_center_overlay.dart';
import 'package:exmind/ui/workbench_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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

Widget _wrapAetherApp(
  Widget child, {
  EdgeInsets viewInsets = EdgeInsets.zero,
  EdgeInsets padding = EdgeInsets.zero,
}) {
  final aether = AppTheme.aetherData(
    brightness: Brightness.light,
    seedColor: AppTheme.defaultSeed,
    density: AetherDensity.standard,
  );
  return MaterialApp(
    theme: AppTheme.enhanceMaterialTheme(aether.toThemeData()),
    builder: (context, inner) {
      final mq = MediaQuery.of(context);
      return MediaQuery(
        data: mq.copyWith(viewInsets: viewInsets, padding: padding),
        child: AetherTheme(
          data: aether,
          child: AetherOverlayHost(child: inner!),
        ),
      );
    },
    home: child,
  );
}

void main() {
  testWidgets('360x740 窄屏手机：画布、节点快捷编辑栏（含色板与形状子面板）、查找条与待办面板零溢出',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final ctrl = MindMapController(
      storage: _MemStorage(),
      persistAppearance: false,
      enableLocalBridge: false,
    );
    await ctrl.initialize();
    addTearDown(ctrl.dispose);

    await tester.pumpWidget(
      _wrapAetherApp(
        WorkbenchPage(
          controller: ctrl,
          enableAutoOnboarding: false,
          persistOnboarding: false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 选中一个子节点，触发 CanvasNodeQuickBar
    final project = ctrl.activeProject!;
    final firstChildId = project.nodes[project.rootNodeId]!.childrenIds.first;
    ctrl.selectNode(firstChildId);
    await tester.pumpAndSettle();

    final quickBarFinder = find.byKey(const ValueKey('node_quick_edit_bar'));
    expect(quickBarFinder, findsOneWidget);
    final quickBarRect = tester.getRect(quickBarFinder);
    expect(quickBarRect.left, greaterThanOrEqualTo(0));
    expect(quickBarRect.right, lessThanOrEqualTo(360.5));

    // 打开填充色子面板与节点形状子面板（在 360px 屏内部横向滚动且零溢出）
    await tester.tap(find.byKey(const ValueKey('quick_bar_color')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('node_quick_subpanel_color')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('quick_bar_shape')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('node_quick_subpanel_shape')),
      findsOneWidget,
    );

    // 1) 先展开待办面板，再按 Ctrl+F 唤起查找条：移动端应自动互斥收起待办面板并隐藏收起态待办胶囊
    await tester.tap(find.byKey(const ValueKey('project_todo_floating_pill')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('project_todo_floating_panel')),
      findsOneWidget,
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('canvas_find_bar')), findsOneWidget);
    expect(find.byKey(const ValueKey('project_todo_floating_panel')), findsNothing);
    expect(find.byKey(const ValueKey('project_todo_floating_pill')), findsNothing);

    // 关闭查找条后待办胶囊恢复显示
    await tester.tap(find.byKey(const ValueKey('canvas_find_close_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('canvas_find_bar')), findsNothing);
    expect(
      find.byKey(const ValueKey('project_todo_floating_pill')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('336px 窄屏宽度约束：CanvasEdgeQuickBar 内部横向滚动零溢出且交互可用',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final project = MindMapProject.createStarter();
    final childNode = project.nodes[
        project.nodes[project.rootNodeId]!.childrenIds.first]!;
    EdgeStyle? selectedStyle;
    bool detached = false;

    await tester.pumpWidget(
      _wrapAetherApp(
        Scaffold(
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 336),
              child: CanvasEdgeQuickBar(
                childNode: childNode,
                canvasStyle: project.canvasStyle,
                onChangeEdgeStyle: (s) => selectedStyle = s,
                onChangeWeight: (_) {},
                onChangeEndpoint: (_) {},
                onChangeColor: (_) {},
                onDetach: () => detached = true,
                onResetEdgeStyle: () {},
                onClose: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final barRect =
        tester.getRect(find.byKey(const ValueKey('edge_quick_style_bar')));
    expect(barRect.width, lessThanOrEqualTo(336.5));

    await tester.tap(find.byKey(const ValueKey('edge_style_dashed')));
    await tester.pumpAndSettle();
    expect(selectedStyle, EdgeStyle.dashed);

    // 横向滚动到右侧后点击断开连接按钮
    final scrollable = find.descendant(
      of: find.byKey(const ValueKey('edge_quick_style_bar')),
      matching: find.byType(SingleChildScrollView),
    );
    expect(scrollable, findsOneWidget);
    await tester.drag(scrollable, const Offset(-260, 0));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('edge_detach_btn')));
    await tester.pumpAndSettle();
    expect(detached, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('390x844 手机端：左右侧栏抽屉互斥、半透明遮罩点击收起，不残留双侧栏叠加',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ExMindApp(
        storage: _MemStorage(),
        enableAutoOnboarding: false,
        persistOnboarding: false,
      ),
    );
    await tester.pumpAndSettle();

    // 展开左侧抽屉 -> 左侧大纲展开且出现半透明点击收起遮罩
    await tester.tap(find.byKey(const ValueKey('toggle_left_sidebar_btn')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('close_left_sidebar_btn')),
      findsOneWidget,
      reason: '点击左侧导航按钮后左侧抽屉应展开',
    );
    expect(find.byKey(const ValueKey('mobile_side_panel_scrim')), findsOneWidget);

    // 点击遮罩右侧留白区域 -> 收起左侧抽屉
    await tester.tapAt(const Offset(360, 420));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mobile_side_panel_scrim')), findsNothing);

    // 展开右侧检视面板 -> 遮罩再次出现，且点击左侧留白收起
    await tester.tap(find.bySemanticsLabel('展开右侧样式与详情面板'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mobile_side_panel_scrim')), findsOneWidget);

    await tester.tapAt(const Offset(30, 420));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mobile_side_panel_scrim')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('360x740 窄屏设置页：切换顶部单列分类胶囊栏并完整遍历 5 个分组零溢出',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ExMindApp(
        storage: _MemStorage(),
        enableAutoOnboarding: false,
        persistOnboarding: false,
      ),
    );
    await tester.pumpAndSettle();

    // 打开偏好设置
    await tester.tap(find.bySemanticsLabel('外观与光影设置'));
    await tester.pumpAndSettle();

    // < 600px 应铺满手机宽度并显示顶部横向分类栏
    final surfaceRect = tester.getRect(
      find.byKey(const ValueKey('workbench_center_overlay_surface')),
    );
    expect(surfaceRect.width, closeTo(360.0, 1.0));
    expect(
      find.byKey(const ValueKey('settings_mobile_category_bar')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('settings_category_sidebar')), findsNothing);

    for (final navKey in const <String>[
      'settings_nav_appearance',
      'settings_nav_surface',
      'settings_nav_ai',
      'settings_nav_mcp',
      'settings_nav_cloud_sync',
    ]) {
      final tab = find.byKey(ValueKey(navKey));
      await tester.ensureVisible(tab);
      await tester.tap(tab);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '分类 $navKey 渲染异常');
    }
  });

  testWidgets('360x740 与 740x360 横屏：成果汇总、快捷键速查、引导弹窗、项目主页搜索与导入导出零溢出',
      (tester) async {
    final ctrl = MindMapController(
      storage: _MemStorage(),
      persistAppearance: false,
      enableLocalBridge: false,
    );
    await ctrl.initialize();
    addTearDown(ctrl.dispose);

    // 1. 360x740 竖屏测试：成果汇总页 + 快捷键速查 + 4 步上手引导页
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      _wrapAetherApp(
        DeliverablesHubPage(
          controller: ctrl,
          onOpenAiSettings: () {},
          onClose: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('export_offline_digest_btn')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      _wrapAetherApp(ShortcutsCheatsheetSheet(onClose: () {})),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      _wrapAetherApp(
        OnboardingGuideSheet(
          controller: ctrl,
          onClose: () {},
          onStartInteractiveTutorial: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (var step = 0; step < 4; step++) {
      await tester.tap(find.byKey(ValueKey('onboarding_stepper_$step')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '引导第 ${step + 1} 步溢出');
    }

    // 2. 740x360 横屏手机测试：导入导出弹窗与长项目名省略
    await tester.binding.setSurfaceSize(const Size(740, 360));
    await tester.pumpWidget(
      _wrapAetherApp(
        Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: AetherButton(
                key: const ValueKey('open_io_dialog_btn'),
                label: '打开',
                onPressed: () {
                  showImportExportDialog(
                    ctx,
                    projectName: '超长项目名称用于验证移动端导入导出弹窗头部省略与横屏滚动能力',
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open_io_dialog_btn')));
    await tester.pumpAndSettle();
    expect(find.text('导入与导出'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 关闭弹窗，再切回 360x740 验证项目主页展开搜索条
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    // 3. 360x740 项目主页展开搜索条
    await tester.binding.setSurfaceSize(const Size(360, 740));
    await tester.pumpWidget(
      _wrapAetherApp(
        WorkbenchPage(
          controller: ctrl,
          enableAutoOnboarding: false,
          persistOnboarding: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open_home_page_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('project_home_page')), findsOneWidget);
    final returnBtnRect = tester.getRect(
      find.byKey(const ValueKey('home_return_canvas_btn')),
    );
    expect(returnBtnRect.right, lessThanOrEqualTo(360.0));
    await tester.tap(find.byKey(const ValueKey('home_search_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home_search_field')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('390x844 软键盘弹起避让：画布隐藏底栏不遮挡编辑节点，中心浮层上抬避让键盘',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final ctrl = MindMapController(
      storage: _MemStorage(),
      persistAppearance: false,
      enableLocalBridge: false,
    );
    await ctrl.initialize();
    addTearDown(ctrl.dispose);

    // 1. 软键盘关闭时底部画布页签可见；软键盘弹起 280px 时自动隐藏底栏
    await tester.pumpWidget(
      _wrapAetherApp(
        WorkbenchPage(
          controller: ctrl,
          enableAutoOnboarding: false,
          persistOnboarding: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sheet_tabs_pill')), findsOneWidget);

    final rootId = ctrl.activeProject!.rootNodeId;
    ctrl.startEditing(rootId);
    await tester.pumpWidget(
      _wrapAetherApp(
        WorkbenchPage(
          controller: ctrl,
          enableAutoOnboarding: false,
          persistOnboarding: false,
        ),
        viewInsets: const EdgeInsets.only(bottom: 280),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sheet_tabs_pill')), findsNothing);
    expect(find.byType(NodeCard), findsWidgets);
    expect(find.byType(MindMapCanvas), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 2. WorkbenchCenterOverlay 感知 viewInsets.bottom=280 并上抬
    final anim = AnimationController(
      vsync: tester,
      value: 1.0,
      duration: const Duration(milliseconds: 100),
    );
    addTearDown(anim.dispose);
    await tester.pumpWidget(
      _wrapAetherApp(
        WorkbenchCenterOverlay(
          animation: anim,
          isActive: true,
          maxWidth: 880,
          maxHeight: 780,
          topClearance: 28,
          onDismiss: () {},
          child: const SizedBox.expand(child: Center(child: Text('内容'))),
        ),
        viewInsets: const EdgeInsets.only(bottom: 280),
        padding: const EdgeInsets.only(top: 32, bottom: 16),
      ),
    );
    await tester.pumpAndSettle();
    final overlayRect = tester.getRect(
      find.byKey(const ValueKey('workbench_center_overlay_surface')),
    );
    expect(overlayRect.bottom, lessThanOrEqualTo(844.0 - 280.0 + 1.0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('360x740 五模式新手引导浮层（Tour / Walkthrough / Checklist）零溢出',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final ctrl = MindMapController(
      storage: _MemStorage(),
      persistAppearance: false,
      enableLocalBridge: false,
    );
    await ctrl.initialize();
    addTearDown(ctrl.dispose);

    final onboarding = OnboardingController(
      mindMapController: ctrl,
      persist: false,
    );
    await onboarding.initialize();
    addTearDown(onboarding.dispose);

    await tester.pumpWidget(
      _wrapAetherApp(
        WorkbenchPage(
          controller: ctrl,
          onboardingController: onboarding,
          enableAutoOnboarding: false,
          persistOnboarding: false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 启动 Product Tour -> 跳至 Interactive Walkthrough + 展开 Checklist
    // 注意：Tour/Walkthrough 含持续脉冲动画，使用定长 pump 避免 pumpAndSettle 超时
    onboarding.startProductTour();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('onboarding_tour_card')), findsOneWidget);
    expect(tester.takeException(), isNull);

    onboarding.skipProductTour(enterWalkthrough: true);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      find.byKey(const ValueKey('onboarding_walkthrough_banner')),
      findsOneWidget,
    );

    onboarding.setChecklistExpanded(true);
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      find.byKey(const ValueKey('onboarding_checklist_card')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
