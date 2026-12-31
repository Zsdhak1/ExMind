import 'package:aether_ui/aether_ui.dart';
import 'package:aether_window/aether_window.dart';
import 'package:exmind/canvas/canvas_quick_bars.dart';
import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/canvas/node_card.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/github_sync_config.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/services/web_update_service.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/state/onboarding_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/deliverables_hub_page.dart';
import 'package:exmind/ui/import_export_dialog.dart';
import 'package:exmind/ui/onboarding_guide_sheet.dart';
import 'package:exmind/ui/shortcuts_cheatsheet_sheet.dart';
import 'package:exmind/ui/workbench_center_overlay.dart';
import 'package:exmind/ui/workbench_chrome.dart';
import 'package:exmind/ui/workbench_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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
  AetherDensity density = AetherDensity.standard,
}) {
  final aether = AppTheme.aetherData(
    brightness: Brightness.light,
    seedColor: AppTheme.defaultSeed,
    density: density,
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
  testWidgets('360x740 手机端：单行极简顶栏、上下文拇指底栏、非模态底部抽屉、动作表与查找/待办互斥零溢出',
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

    // 1) 顶部极简单行栏（<= 52dp）不溢出屏幕
    final topBarFinder = find.byKey(const ValueKey('mobile_workbench_top_bar'));
    expect(topBarFinder, findsOneWidget);
    final topBarRect = tester.getRect(topBarFinder);
    expect(topBarRect.left, greaterThanOrEqualTo(0));
    expect(topBarRect.right, lessThanOrEqualTo(360.5));
    expect(topBarRect.height, lessThanOrEqualTo(52.0));

    // 2) 选中子节点：手机端由底部上下文拇指栏接管，不弹出遮挡画布的桌面浮窗条
    final project = ctrl.activeProject!;
    final firstChildId = project.nodes[project.rootNodeId]!.childrenIds.first;
    ctrl.selectNode(firstChildId);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('node_quick_edit_bar')), findsNothing);
    final nodeThumbBar = find.byKey(const ValueKey('mobile_node_thumb_bar'));
    expect(nodeThumbBar, findsOneWidget);
    final nodeBarRect = tester.getRect(nodeThumbBar);
    expect(nodeBarRect.left, greaterThanOrEqualTo(0));
    expect(nodeBarRect.right, lessThanOrEqualTo(360.5));
    expect(nodeBarRect.top - topBarRect.bottom, greaterThanOrEqualTo(540.0));

    // 3) 点击「样式」弹出非模态半屏底部抽屉，支持半屏/全屏切换，再切「详情」自动扩展
    await tester.tap(find.byKey(const ValueKey('mobile_node_style_btn')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('mobile_inspector_bottom_sheet')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('inspector_toggle_sheet_detent_btn')),
      findsOneWidget,
    );
    await tester
        .tap(find.byKey(const ValueKey('inspector_toggle_sheet_detent_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('收起右侧面板'));
    await tester.pumpAndSettle();
    expect(nodeThumbBar, findsOneWidget);

    // 4) 点击「更多」呼出 AetherActionSheet 并安全取消
    await tester.tap(find.byKey(const ValueKey('mobile_node_more_btn')));
    await tester.pumpAndSettle();
    expect(find.text('取消'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    // 5) 取消选中进入浏览底栏（含 FAB 菜单）-> 打开待办底部抽屉 -> Ctrl+F 互斥切到查找条
    ctrl.selectNode(null);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mobile_canvas_thumb_bar')), findsOneWidget);
    expect(find.byKey(const ValueKey('mobile_canvas_fab_menu')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('mobile_todo_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mobile_todo_bottom_sheet')), findsOneWidget);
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

    await tester.tap(find.byKey(const ValueKey('canvas_find_close_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('canvas_find_bar')), findsNothing);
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

  testWidgets('390x844 手机端：自动启用触控密度、左右/大纲与检视底部抽屉互斥；640dp 平板端保留遮罩抽屉与浮窗快捷栏',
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

    // 1) < 600dp 手机端自动将标准密度提升为 AetherDensity.touch
    final canvasCtx = tester.element(find.byType(MindMapCanvas));
    expect(AetherTheme.of(canvasCtx).density, AetherDensity.touch);

    // 2) 点击顶栏左侧大纲按钮 -> 展开非模态大纲与画布切换底部抽屉
    await tester.tap(find.byKey(const ValueKey('toggle_left_sidebar_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mobile_left_bottom_sheet')), findsOneWidget);
    expect(find.byKey(const ValueKey('close_left_sidebar_btn')), findsOneWidget);

    // 关闭大纲抽屉
    await tester.tap(find.byKey(const ValueKey('close_left_sidebar_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('close_left_sidebar_btn')), findsNothing);

    // 3) 切至 640x844 平板窄窗：验证桌面浮窗快捷栏与半透明点击收起抽屉零退化
    await tester.binding.setSurfaceSize(const Size(640, 844));
    await tester.pumpAndSettle();
    final tabletCtx = tester.element(find.byType(MindMapCanvas));
    expect(AetherTheme.of(tabletCtx).density, AetherDensity.standard);

    await tester.tap(find.byKey(const ValueKey('toggle_left_sidebar_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mobile_side_panel_scrim')), findsOneWidget);
    await tester.tapAt(const Offset(580, 420));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mobile_side_panel_scrim')), findsNothing);

    await tester.tap(find.bySemanticsLabel('展开右侧样式与详情面板'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mobile_side_panel_scrim')), findsOneWidget);
    await tester.tapAt(const Offset(40, 420));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mobile_side_panel_scrim')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('360x740 窄屏设置页：通过手机顶栏底部菜单打开并完整遍历 5 个分组零溢出',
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

    // 通过手机顶栏「更多」自适应底部菜单打开偏好设置
    await tester.tap(find.byKey(const ValueKey('mobile_more_menu_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('偏好设置'));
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
      'settings_nav_general',
      'settings_nav_appearance',
      'settings_nav_ai',
      'settings_nav_mcp',
      'settings_nav_cloud_sync',
      'settings_nav_privacy_about',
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

  testWidgets('390x844 软键盘弹起避让：编辑态切出紧贴键盘顶部的格式辅助条，中心浮层上抬避让键盘',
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

    // 1. 软键盘关闭时底部拇指操作栏可见；软键盘弹起 280px 且编辑节点时切换为键盘格式辅助条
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
    expect(find.byKey(const ValueKey('mobile_node_thumb_bar')), findsOneWidget);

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
    expect(find.byKey(const ValueKey('mobile_node_thumb_bar')), findsNothing);
    final kbBar = find.byKey(const ValueKey('mobile_keyboard_accessory_bar'));
    expect(kbBar, findsOneWidget);
    expect(tester.getRect(kbBar).bottom, lessThanOrEqualTo(844.0 - 280.0 + 1.0));
    expect(find.byKey(const ValueKey('mobile_edit_done_btn')), findsOneWidget);
    expect(find.byType(NodeCard), findsWidgets);
    expect(find.byType(MindMapCanvas), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 2. 移动端行内编辑：输入文字 -> 加粗辅助按钮 -> 点击完成，验证 **...** 持久化
    final firstChildId =
        ctrl.activeProject!.nodes[rootId]!.childrenIds.first;
    ctrl.startEditing(firstChildId);
    await tester.pumpAndSettle();

    final editorField = find.byType(TextField);
    expect(editorField, findsOneWidget);
    await tester.enterText(editorField, '重点内容');
    await tester.pump();
    final editableState = tester.state<EditableTextState>(
      find.descendant(of: editorField, matching: find.byType(EditableText)),
    );
    editableState.userUpdateTextEditingValue(
      const TextEditingValue(
        text: '重点内容',
        selection: TextSelection(baseOffset: 0, extentOffset: 4),
      ),
      SelectionChangedCause.tap,
    );
    await tester.pump();

    await tester.tap(find.bySemanticsLabel('加粗'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('mobile_edit_done_btn')));
    await tester.pumpAndSettle();
    expect(ctrl.editingNodeId, isNull);
    expect(ctrl.activeProject!.nodes[firstChildId]!.title, '**重点内容**');
    expect(tester.takeException(), isNull);

    // 3. 行内编辑时点击「+ 子主题」：先同步提交父节点标题，再新建子主题并保持编辑态
    final prevChildCount =
        ctrl.activeProject!.nodes[firstChildId]!.childrenIds.length;
    ctrl.startEditing(firstChildId);
    await tester.pumpAndSettle();
    final nextEditorField = find.byType(TextField);
    await tester.enterText(nextEditorField, '父节点新标题');
    await tester.pump();

    await tester.tap(find.text('+ 子主题'));
    await tester.pumpAndSettle();
    final updatedParent = ctrl.activeProject!.nodes[firstChildId]!;
    expect(updatedParent.title, '父节点新标题');
    expect(updatedParent.childrenIds.length, prevChildCount + 1);
    final newChildId = updatedParent.childrenIds.last;
    expect(ctrl.editingNodeId, newChildId);
    expect(tester.takeException(), isNull);

    // 4. WorkbenchCenterOverlay 感知 viewInsets.bottom=280 并上抬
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

  testWidgets('桌面端窄窗（420x840）：顶栏位于 40px 窗控带下方且上报可点击热区，主页亦不被拖拽带拦截',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 840));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    const channel = MethodChannel('exmind.test.narrow_window');
    final recorded = <Map<Object?, Object?>>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async {
        if (call.method == 'attach') return true;
        if (call.method == 'setHitRegions') {
          recorded.add(call.arguments as Map<Object?, Object?>);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    final windowController = AetherWindowController(channel: channel);
    expect(await windowController.attach(), true);
    addTearDown(windowController.dispose);

    final ctrl = MindMapController(
      storage: _MemStorage(),
      persistAppearance: false,
      enableLocalBridge: false,
    );
    await ctrl.initialize();
    addTearDown(ctrl.dispose);

    AetherWindowHitGeometry latestGeometry() {
      expect(recorded, isNotEmpty);
      final map = recorded.last;
      final maxRaw = (map['maximizeButtonRect'] as List<Object?>).cast<double>();
      final rectsRaw = map['interactiveRects'] as List<Object?>;
      return AetherWindowHitGeometry(
        titleBarHeight: (map['titleBarHeight'] as num).toDouble(),
        dpr: (map['dpr'] as num).toDouble(),
        maximizeButtonRect: Rect.fromLTRB(
          maxRaw[0],
          maxRaw[1],
          maxRaw[2],
          maxRaw[3],
        ),
        interactiveRects: [
          for (final raw in rectsRaw)
            () {
              final r = (raw as List<Object?>).cast<double>();
              return Rect.fromLTRB(r[0], r[1], r[2], r[3]);
            }(),
        ],
      );
    }

    await tester.pumpWidget(
      _wrapAetherApp(
        WorkbenchPage(
          controller: ctrl,
          windowController: windowController,
          enableAutoOnboarding: false,
          persistOnboarding: false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final topBarRect = tester.getRect(
      find.byKey(const ValueKey('mobile_workbench_top_bar')),
    );
    final captionRect = tester.getRect(
      find.byType(WorkbenchWindowCaptionButtons),
    );
    expect(topBarRect.top, greaterThanOrEqualTo(40.0));
    expect(topBarRect.overlaps(captionRect), isFalse);

    AetherWindowHit hitLogical(
      AetherWindowHitGeometry g,
      Offset logicalPoint,
      Size logicalSize,
    ) =>
        g.hitTest(logicalPoint * g.dpr, logicalSize * g.dpr);

    final homeBtnRect = tester.getRect(
      find.byKey(const ValueKey('open_home_page_btn')),
    );
    final moreBtnRect = tester.getRect(
      find.byKey(const ValueKey('mobile_more_menu_btn')),
    );
    final geom = latestGeometry();
    expect(
      hitLogical(geom, homeBtnRect.center, const Size(420, 840)),
      AetherWindowHit.client,
    );
    expect(
      hitLogical(
        geom,
        Offset(homeBtnRect.center.dx, topBarRect.top + 2.0),
        const Size(420, 840),
      ),
      AetherWindowHit.client,
    );
    expect(
      hitLogical(geom, moreBtnRect.center, const Size(420, 840)),
      AetherWindowHit.client,
    );
    expect(
      hitLogical(geom, const Offset(80, 18), const Size(420, 840)),
      AetherWindowHit.caption,
    );

    // 切到项目主页，校验窄窗主页顶栏也在 40px 窗控带下方且按钮属于 client 热区
    await tester.tap(find.byKey(const ValueKey('open_home_page_btn')));
    await tester.pumpAndSettle();

    final homeBackRect = tester.getRect(
      find.byKey(const ValueKey('home_return_canvas_btn')),
    );
    final homeSearchRect = tester.getRect(
      find.byKey(const ValueKey('home_search_btn')),
    );
    expect(homeBackRect.top, greaterThanOrEqualTo(40.0));
    expect(homeSearchRect.top, greaterThanOrEqualTo(40.0));
    final homeGeom = latestGeometry();
    expect(
      hitLogical(homeGeom, homeBackRect.center, const Size(420, 840)),
      AetherWindowHit.client,
    );
    if (homeBackRect.top + 2.0 < 48.0) {
      expect(
        hitLogical(
          homeGeom,
          Offset(homeBackRect.center.dx, homeBackRect.top + 2.0),
          const Size(420, 840),
        ),
        AetherWindowHit.client,
      );
    }
    expect(
      hitLogical(homeGeom, homeSearchRect.center, const Size(420, 840)),
      AetherWindowHit.client,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('桌面端全部宽度（620..1280）：顶栏始终单行对齐、渐进折叠且与窗控按钮两两零重叠',
      (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));

    const channel = MethodChannel('exmind.test.medium_window');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'attach' ? true : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    final windowController = AetherWindowController(channel: channel);
    expect(await windowController.attach(), true);
    addTearDown(windowController.dispose);

    final ctrl = MindMapController(
      storage: _MemStorage(),
      persistAppearance: false,
      enableLocalBridge: false,
    );
    await ctrl.initialize();
    addTearDown(ctrl.dispose);

    for (final size in const [
      Size(620, 760),
      Size(720, 760),
      Size(800, 760),
      Size(900, 760),
      Size(980, 760),
      Size(1060, 760),
      Size(1120, 760),
      Size(1280, 800),
    ]) {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpWidget(
        _wrapAetherApp(
          WorkbenchPage(
            controller: ctrl,
            windowController: windowController,
            enableAutoOnboarding: false,
            persistOnboarding: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final leftRect =
          tester.getRect(find.byType(WorkbenchLeftHeaderPill));
      final centerRect =
          tester.getRect(find.byType(WorkbenchCenterToolbarPill));
      final rightRect =
          tester.getRect(find.byType(WorkbenchRightHeaderPill));
      final captionRect =
          tester.getRect(find.byType(WorkbenchWindowCaptionButtons));

      expect(
        leftRect.overlaps(centerRect),
        isFalse,
        reason: 'left/center $size left=$leftRect center=$centerRect right=$rightRect',
      );
      expect(
        leftRect.overlaps(rightRect),
        isFalse,
        reason: 'left/right $size left=$leftRect center=$centerRect right=$rightRect',
      );
      expect(
        centerRect.overlaps(rightRect),
        isFalse,
        reason: 'center/right $size left=$leftRect center=$centerRect right=$rightRect',
      );
      expect(
        rightRect.overlaps(captionRect),
        isFalse,
        reason: 'right/caption $size right=$rightRect caption=$captionRect',
      );
      expect(
        (leftRect.center.dy - centerRect.center.dy).abs(),
        lessThan(4.0),
        reason: 'single row left/center $size',
      );
      expect(
        (rightRect.center.dy - centerRect.center.dy).abs(),
        lessThan(4.0),
        reason: 'single row right/center $size',
      );
      if (size.width == 980) {
        expect(
          find.byKey(const ValueKey('open_deliverables_hub_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('right_header_more_btn')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('center_toolbar_more_btn')),
          findsNothing,
        );
      } else if (size.width == 800) {
        expect(
          find.byKey(const ValueKey('right_header_more_btn')),
          findsOneWidget,
        );
      }
      expect(tester.takeException(), isNull, reason: 'exception at $size');
    }
  });

  testWidgets('桌面端左侧折叠分支徽章（+N）向外锚定，不遮挡节点标题区域',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final now = DateTime(2026, 12, 26).toUtc();
    final children = <String>[
      for (var i = 0; i < 14; i++) 'sub_$i',
    ];
    final nodes = <String, MindNode>{
      'root': MindNode(
        id: 'root',
        parentId: null,
        title: '中心主题',
        childrenIds: const ['left_branch'],
        createdAt: now,
        updatedAt: now,
      ),
      'left_branch': MindNode(
        id: 'left_branch',
        parentId: 'root',
        title: 'v1.0.1-beta.6',
        branchSide: -1,
        isCollapsed: true,
        childrenIds: children,
        createdAt: now,
        updatedAt: now,
      ),
      for (final id in children)
        id: MindNode(
          id: id,
          parentId: 'left_branch',
          title: '子项 $id',
          createdAt: now,
          updatedAt: now,
        ),
    };
    final project = MindMapProject(
      id: 'proj_left_collapse',
      name: '左侧折叠徽章测试',
      rootNodeId: 'root',
      nodes: nodes,
      createdAt: now,
      updatedAt: now,
    );
    final storage = _MemStorage();
    storage.projects[project.id] = project;
    await storage.saveIndex(
      ProjectIndex(
        projects: [
          ProjectSummary(
            id: project.id,
            name: project.name,
            nodeCount: nodes.length,
            updatedAt: now,
          ),
        ],
        lastActiveProjectId: project.id,
      ),
    );

    final ctrl = MindMapController(
      storage: storage,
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

    final branchCardRect = tester.getRect(
      find.ancestor(
        of: find.descendant(
          of: find.byType(MindMapCanvas),
          matching: find.text('v1.0.1-beta.6'),
        ),
        matching: find.byType(NodeCard),
      ),
    );
    final collapseRect = tester.getRect(
      find.byKey(const ValueKey('collapse_btn_left_branch')),
    );
    expect(collapseRect.center.dx, lessThan(branchCardRect.left));
    expect(collapseRect.right, lessThanOrEqualTo(branchCardRect.left + 12.0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('舒展密度（AetherDensity.touch）全宽度（620..1440）：含已同步徽标单行零重叠、浮岛 48px 自适应且不遮挡待办浮岛',
      (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));

    const channel = MethodChannel('exmind.test.touch_density_window');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'attach' ? true : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );

    final windowController = AetherWindowController(channel: channel);
    expect(await windowController.attach(), true);
    addTearDown(windowController.dispose);

    final ctrl = MindMapController(
      storage: _MemStorage(),
      persistAppearance: false,
      enableLocalBridge: false,
    );
    await ctrl.initialize();
    ctrl.setDensity(AetherDensity.touch);
    ctrl.updateGitHubSyncConfig(
      GitHubSyncConfig(
        enabled: true,
        owner: 'tester',
        repo: 'exmind-vault',
        token: 'tok_test',
        accountLogin: 'tester',
        lastSyncedAt: DateTime(2026, 12, 27, 12, 0),
      ),
    );
    addTearDown(ctrl.dispose);

    for (final size in const [
      Size(620, 760),
      Size(720, 760),
      Size(860, 760),
      Size(1024, 760),
      Size(1200, 800),
      Size(1360, 820),
      Size(1440, 900),
    ]) {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpWidget(
        _wrapAetherApp(
          WorkbenchPage(
            controller: ctrl,
            windowController: windowController,
            enableAutoOnboarding: false,
            persistOnboarding: false,
          ),
          density: AetherDensity.touch,
        ),
      );
      await tester.pumpAndSettle();

      final leftRect = tester.getRect(find.byType(WorkbenchLeftHeaderPill));
      final centerRect =
          tester.getRect(find.byType(WorkbenchCenterToolbarPill));
      final rightRect = tester.getRect(find.byType(WorkbenchRightHeaderPill));
      final captionRect =
          tester.getRect(find.byType(WorkbenchWindowCaptionButtons));

      expect(leftRect.height, 48.0, reason: 'touch left bar height $size');
      expect(centerRect.height, 48.0, reason: 'touch center bar height $size');
      expect(
        leftRect.overlaps(centerRect),
        isFalse,
        reason: 'touch left/center $size left=$leftRect center=$centerRect right=$rightRect',
      );
      expect(
        leftRect.overlaps(rightRect),
        isFalse,
        reason: 'touch left/right $size left=$leftRect center=$centerRect right=$rightRect',
      );
      expect(
        centerRect.overlaps(rightRect),
        isFalse,
        reason: 'touch center/right $size left=$leftRect center=$centerRect right=$rightRect',
      );
      expect(
        rightRect.overlaps(captionRect),
        isFalse,
        reason: 'touch right/caption $size right=$rightRect caption=$captionRect',
      );
      expect(
        (leftRect.center.dy - centerRect.center.dy).abs(),
        lessThan(4.0),
        reason: 'touch single row left/center $size',
      );
      expect(
        (rightRect.center.dy - centerRect.center.dy).abs(),
        lessThan(4.0),
        reason: 'touch single row right/center $size',
      );
      final todoFinder = find.textContaining('待办');
      if (todoFinder.evaluate().isNotEmpty) {
        final todoRect = tester.getRect(todoFinder.first);
        expect(
          todoRect.top,
          greaterThanOrEqualTo(leftRect.bottom + 6.0),
          reason: 'touch todo clearance $size todo=$todoRect left=$leftRect',
        );
      }
      expect(tester.takeException(), isNull, reason: 'touch exception $size');
    }
  });

  testWidgets('620px ultraCompact 下右侧 ⋯ 菜单保留成果汇总/主题/设置，且有更新徽标时不挤压左侧胶囊',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(620, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final ctrl = MindMapController(
      storage: _MemStorage(),
      persistAppearance: false,
      enableLocalBridge: false,
    );
    await ctrl.initialize();
    addTearDown(ctrl.dispose);

    final fakeUpdater = WebUpdateService(
      enabled: true,
      currentVersion: const AppVersionInfo(version: '1.0.0', buildId: 'build_a'),
      manifestUri: Uri.parse('https://example.invalid/version.json'),
      httpClient: MockClient(
        (_) async => http.Response(
          '{"version":"1.0.1","buildId":"build_b","builtAt":"2026-12-27"}',
          200,
        ),
      ),
    );
    addTearDown(fakeUpdater.dispose);
    await fakeUpdater.checkForUpdate(forceCheckDev: true);
    expect(fakeUpdater.availableUpdate, isNotNull);

    await tester.pumpWidget(
      _wrapAetherApp(
        Scaffold(
          body: Row(
            children: [
              WorkbenchRightHeaderPill(
                controller: ctrl,
                showInspector: false,
                onToggleInspector: () {},
                onOpenDeliverablesHub: () {},
                onOpenSettings: () {},
                updateService: fakeUpdater,
                onApplyWebUpdate: () {},
                ultraCompact: true,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // ultraCompact 下不再渲染宽文本 AetherTag，避免挤压左侧胶囊
    expect(find.byKey(const ValueKey('web_update_available_btn')), findsNothing);
    expect(find.byKey(const ValueKey('right_header_more_btn')), findsOneWidget);
    final rightW =
        tester.getRect(find.byType(WorkbenchRightHeaderPill)).width;
    expect(rightW, lessThanOrEqualTo(80.0));

    // 打开右侧 ⋯ 菜单，确认更新/成果汇总/主题/设置全部可达
    await tester.tap(find.byKey(const ValueKey('right_header_more_btn')));
    await tester.pumpAndSettle();
    expect(find.text('有新版本'), findsOneWidget);
    expect(find.text('跨项目成果汇总'), findsOneWidget);
    expect(find.text('分支专注模式'), findsOneWidget);
    expect(find.text('外观与光影设置'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      '390x844 窄屏设置页密度选择器与生效密度一致：默认显示两项并选中舒展、可切换紧凑、未修改时扩宽至 640px 恢复标准',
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

    // 通过手机顶栏「更多」打开偏好设置，并切换至「外观与光影」分区
    await tester.tap(find.byKey(const ValueKey('mobile_more_menu_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('偏好设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings_nav_appearance')));
    await tester.pumpAndSettle();

    final densityFinder = find.byKey(
      const ValueKey('settings_density_segmented_control'),
    );
    expect(densityFinder, findsOneWidget);

    // 1) 390x844 下仅展示「紧凑 / 舒展」两项，默认选中「舒展」并显示窄屏说明文案
    final narrowControl =
        tester.widget<AetherSegmentedControl<AetherDensity>>(densityFinder);
    expect(narrowControl.segments.length, 2);
    expect(
      narrowControl.segments.map((s) => s.value).toList(),
      const <AetherDensity>[AetherDensity.compact, AetherDensity.touch],
    );
    expect(narrowControl.value, AetherDensity.touch);
    expect(
      find.descendant(of: densityFinder, matching: find.text('标准')),
      findsNothing,
    );
    expect(find.text('窄屏默认采用舒展触控密度，可按需切换为紧凑'), findsOneWidget);

    // 2) 未改动密度时将视口拓宽至 640px -> 自动恢复标准密度并展示全部三项
    await tester.binding.setSurfaceSize(const Size(640, 844));
    await tester.pumpAndSettle();

    final wideControl =
        tester.widget<AetherSegmentedControl<AetherDensity>>(densityFinder);
    expect(wideControl.segments.length, 3);
    expect(
      wideControl.segments.map((s) => s.value).toList(),
      const <AetherDensity>[
        AetherDensity.compact,
        AetherDensity.standard,
        AetherDensity.touch,
      ],
    );
    expect(wideControl.value, AetherDensity.standard);
    expect(
      AetherTheme.of(tester.element(densityFinder)).density,
      AetherDensity.standard,
    );

    // 3) 缩回 390x844 并显式点击「紧凑」-> 生效密度立即切换为 AetherDensity.compact
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await tester.pumpAndSettle();
    expect(
      tester.widget<AetherSegmentedControl<AetherDensity>>(densityFinder).value,
      AetherDensity.touch,
    );

    final compactOption = find.descendant(
      of: densityFinder,
      matching: find.text('紧凑'),
    );
    await tester.ensureVisible(compactOption);
    await tester.tap(compactOption);
    await tester.pumpAndSettle();

    expect(
      tester.widget<AetherSegmentedControl<AetherDensity>>(densityFinder).value,
      AetherDensity.compact,
    );
    expect(
      AetherTheme.of(tester.element(densityFinder)).density,
      AetherDensity.compact,
    );
    expect(tester.takeException(), isNull);
  });
}
