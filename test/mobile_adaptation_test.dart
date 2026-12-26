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
}
