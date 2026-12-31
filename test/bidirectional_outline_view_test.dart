import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/outline_editor_view.dart';
import 'package:exmind/ui/workbench_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _MemoryStorage implements ProjectStorageRepository {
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

Widget _wrapApp(
  Widget child, {
  AetherDensity density = AetherDensity.standard,
}) {
  final aether = AppTheme.aetherData(
    brightness: Brightness.light,
    seedColor: AppTheme.defaultSeed,
    density: density,
  );
  return MaterialApp(
    theme: AppTheme.enhanceMaterialTheme(aether.toThemeData()),
    builder: (context, inner) => AetherTheme(
      data: aether,
      child: AetherOverlayHost(child: inner!),
    ),
    home: child,
  );
}

Future<MindMapController> _initController() async {
  final ctrl = MindMapController(
    storage: _MemoryStorage(),
    persistAppearance: false,
    enableLocalBridge: false,
  );
  await ctrl.initialize();
  return ctrl;
}

Future<void> _pumpWorkbench(
  WidgetTester tester,
  MindMapController ctrl, {
  Size size = const Size(1360, 860),
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));

  await tester.pumpWidget(
    _wrapApp(
      WorkbenchPage(
        controller: ctrl,
        enableAutoOnboarding: false,
        persistOnboarding: false,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('工具栏切换导图/分栏/大纲模式，保留当前画布、选中节点与撤销栈，且支持分栏拖拽调宽',
      (tester) async {
    final ctrl = await _initController();
    addTearDown(ctrl.dispose);

    final project = ctrl.activeProject!;
    final rootId = project.rootNodeId;
    final firstBranchId = project.nodes[rootId]!.childrenIds.first;
    final initialSheetId = project.activeSheetId;

    // 预先制造一条撤销记录并选中指定分支
    ctrl.renameNode(firstBranchId, '保留分支标题');
    ctrl.selectNode(firstBranchId);
    expect(ctrl.canUndo, isTrue);

    await _pumpWorkbench(tester, ctrl, size: const Size(1360, 860));

    // 默认处于导图模式
    expect(find.byKey(const ValueKey('view_mode_switcher')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('bidirectional_outline_editor')),
      findsNothing,
    );

    // 切换至分栏模式
    await tester.tap(find.byKey(const ValueKey('view_mode_split_btn')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('bidirectional_outline_editor')),
      findsOneWidget,
    );
    expect(find.byType(MindMapCanvas), findsOneWidget);
    expect(find.byKey(const ValueKey('split_pane_divider')), findsOneWidget);
    expect(ctrl.activeProject!.activeSheetId, initialSheetId);
    expect(ctrl.selectedNodeId, firstBranchId);
    expect(ctrl.canUndo, isTrue);

    // 拖拽分栏分隔线调整左侧大纲宽度
    final beforeRect = tester.getRect(
      find.byKey(const ValueKey('bidirectional_outline_editor')),
    );
    await tester.drag(
      find.byKey(const ValueKey('split_pane_divider')),
      const Offset(80, 0),
    );
    await tester.pumpAndSettle();
    final afterRect = tester.getRect(
      find.byKey(const ValueKey('bidirectional_outline_editor')),
    );
    expect(afterRect.width, greaterThan(beforeRect.width + 40));

    // 切换至全屏大纲模式
    await tester.tap(find.byKey(const ValueKey('view_mode_outline_btn')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('bidirectional_outline_editor')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('split_pane_divider')), findsNothing);
    expect(ctrl.activeProject!.activeSheetId, initialSheetId);
    expect(ctrl.selectedNodeId, firstBranchId);
    expect(ctrl.canUndo, isTrue);

    // 切回导图模式
    await tester.tap(find.byKey(const ValueKey('view_mode_canvas_btn')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('bidirectional_outline_editor')),
      findsNothing,
    );
    expect(ctrl.selectedNodeId, firstBranchId);
    expect(tester.takeException(), isNull);
  });

  testWidgets('键盘优先大纲起草：Enter 同级、Tab 缩进、Shift+Tab 提升、Alt+↑↓ 排序及边界保护',
      (tester) async {
    final ctrl = await _initController();
    addTearDown(ctrl.dispose);

    final rootId = ctrl.activeProject!.rootNodeId;
    final initialChildren = List<String>.from(
      ctrl.activeProject!.nodes[rootId]!.childrenIds,
    );
    final firstId = initialChildren[0];
    final secondId = initialChildren[1];

    await _pumpWorkbench(tester, ctrl, size: const Size(1360, 860));

    // 进入全屏大纲模式
    await tester.tap(find.byKey(const ValueKey('view_mode_outline_btn')));
    await tester.pumpAndSettle();

    // 1) 边界情况：根节点按 Tab / Shift+Tab 均为无操作
    await tester.tap(find.byKey(ValueKey('outline_title_$rootId')));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.nodes[rootId]!.parentId, isNull);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.nodes[rootId]!.parentId, isNull);

    // 2) 边界情况：首个兄弟节点按 Tab 无上一兄弟，不缩进；根直属子节点按 Shift+Tab 不提升
    await tester.tap(find.byKey(ValueKey('outline_title_$firstId')));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.nodes[firstId]!.parentId, rootId);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.nodes[firstId]!.parentId, rootId);

    // 3) Enter 新建同级节点并自动聚焦
    final countBefore = ctrl.activeProject!.nodes.length;
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.nodes.length, countBefore + 1);
    final addedSiblingId = ctrl.selectedNodeId!;
    expect(addedSiblingId, isNot(firstId));
    expect(ctrl.activeProject!.nodes[addedSiblingId]!.parentId, rootId);
    expect(
      ctrl.activeProject!.nodes[rootId]!.childrenIds.indexOf(addedSiblingId),
      1,
    );

    // 4) Tab 将新建节点缩进为 firstId 的子节点
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.nodes[addedSiblingId]!.parentId, firstId);
    expect(
      ctrl.activeProject!.nodes[firstId]!.childrenIds,
      contains(addedSiblingId),
    );

    // 5) Shift+Tab 将其提升回 rootId 下（紧跟在 firstId 之后）
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.nodes[addedSiblingId]!.parentId, rootId);

    // 6) Alt+Down / Alt+Up 重排同级顺序
    // 先将 addedSiblingId 缩进到 firstId 下，再新增第二个子节点测试同级排序
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    final secondChildId = ctrl.selectedNodeId!;
    expect(ctrl.activeProject!.nodes[secondChildId]!.parentId, firstId);

    final childrenBeforeReorder = List<String>.from(
      ctrl.activeProject!.nodes[firstId]!.childrenIds,
    );
    final posBefore = childrenBeforeReorder.indexOf(secondChildId);
    expect(posBefore, greaterThan(0));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(
      ctrl.activeProject!.nodes[firstId]!.childrenIds.indexOf(secondChildId),
      posBefore - 1,
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(
      ctrl.activeProject!.nodes[firstId]!.childrenIds.indexOf(secondChildId),
      posBefore,
    );

    // 确认 secondId 仍健在且无任何框架异常
    expect(ctrl.activeProject!.nodes.containsKey(secondId), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('内联标题编辑、可折叠内联备注、任务复选框与单步撤销/重做同步', (tester) async {
    final ctrl = await _initController();
    addTearDown(ctrl.dispose);

    final rootId = ctrl.activeProject!.rootNodeId;
    final branchId = ctrl.activeProject!.nodes[rootId]!.childrenIds.first;
    final originalTitle = ctrl.activeProject!.nodes[branchId]!.title;
    final originalNote = ctrl.activeProject!.nodes[branchId]!.note;

    await _pumpWorkbench(tester, ctrl, size: const Size(1360, 860));
    await tester.tap(find.byKey(const ValueKey('view_mode_split_btn')));
    await tester.pumpAndSettle();

    // 1) 编辑内联标题并失焦提交，形成单条撤销记录
    final titleField = find.byKey(ValueKey('outline_title_$branchId'));
    await tester.tap(titleField);
    await tester.pumpAndSettle();
    await tester.enterText(titleField, '季度产品路线图');
    await tester.tap(find.byKey(ValueKey('outline_title_$rootId')));
    await tester.pumpAndSettle();

    expect(ctrl.activeProject!.nodes[branchId]!.title, '季度产品路线图');

    // 单步撤销回到原标题，单步重做恢复新标题
    ctrl.undo();
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.nodes[branchId]!.title, originalTitle);
    expect(
      tester.widget<TextField>(titleField).controller!.text,
      originalTitle,
    );

    ctrl.redo();
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.nodes[branchId]!.title, '季度产品路线图');

    // 2) 展开内联备注、输入备注并失焦保存，支持单步撤销/重做
    await tester.tap(find.byKey(ValueKey('outline_title_$branchId')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('outline_toggle_note_$branchId')));
    await tester.pumpAndSettle();

    final noteField = find.byKey(ValueKey('outline_note_field_$branchId'));
    expect(noteField, findsOneWidget);
    await tester.enterText(noteField, '需要同步评审移动端与桌面端大纲体验');
    await tester.tap(find.byKey(ValueKey('outline_title_$rootId')));
    await tester.pumpAndSettle();

    expect(
      ctrl.activeProject!.nodes[branchId]!.note,
      '需要同步评审移动端与桌面端大纲体验',
    );

    ctrl.undo();
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.nodes[branchId]!.note, originalNote);

    ctrl.redo();
    await tester.pumpAndSettle();
    expect(
      ctrl.activeProject!.nodes[branchId]!.note,
      '需要同步评审移动端与桌面端大纲体验',
    );

    // 3) 任务项与完成状态勾选同步
    await tester.tap(find.byKey(ValueKey('outline_title_$branchId')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('outline_toggle_task_$branchId')));
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.nodes[branchId]!.isTask, isTrue);
    expect(ctrl.activeProject!.nodes[branchId]!.isDone, isFalse);

    await tester.tap(find.byKey(ValueKey('outline_done_$branchId')));
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.nodes[branchId]!.isDone, isTrue);

    ctrl.undo();
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.nodes[branchId]!.isDone, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('大纲拖拽重挂父节点与搜索筛选、折叠状态双向同步', (tester) async {
    final ctrl = await _initController();
    addTearDown(ctrl.dispose);

    final rootId = ctrl.activeProject!.rootNodeId;
    final children = ctrl.activeProject!.nodes[rootId]!.childrenIds;
    final firstBranchId = children[0];
    final secondBranchId = children[1];

    await _pumpWorkbench(tester, ctrl, size: const Size(1360, 860));
    await tester.tap(find.byKey(const ValueKey('view_mode_outline_btn')));
    await tester.pumpAndSettle();

    // 拖拽 secondBranchId 的手柄到 firstBranchId 中部，完成重挂父节点
    final handleFinder =
        find.byKey(ValueKey('outline_drag_handle_$secondBranchId'));
    final targetRowFinder = find.byKey(ValueKey('outline_row_$firstBranchId'));
    final start = tester.getCenter(handleFinder);
    final end = tester.getCenter(targetRowFinder);

    final gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveTo(end);
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(
      ctrl.activeProject!.nodes[secondBranchId]!.parentId,
      firstBranchId,
    );
    expect(
      ctrl.activeProject!.nodes[firstBranchId]!.childrenIds,
      contains(secondBranchId),
    );
    // 根节点约束未被破坏
    expect(ctrl.activeProject!.nodes[rootId]!.parentId, isNull);

    // 折叠 firstBranchId -> 其子节点在大纲中被隐藏且控制器状态同步
    await tester.tap(find.byKey(ValueKey('outline_collapse_$firstBranchId')));
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.nodes[firstBranchId]!.isCollapsed, isTrue);
    expect(
      find.byKey(ValueKey('outline_row_$secondBranchId')),
      findsNothing,
    );

    // 搜索关键词命中折叠子节点时直接展示匹配项
    final secondTitle = ctrl.activeProject!.nodes[secondBranchId]!.title;
    await tester.enterText(
      find.byKey(const ValueKey('outline_editor_search_field')),
      secondTitle,
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(ValueKey('outline_row_$secondBranchId')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏与移动端响应式降级：自动隐藏分栏模式并支持导图/大纲一键切换',
      (tester) async {
    final ctrl = await _initController();
    addTearDown(ctrl.dispose);

    // 1) 手机端（390x844）：顶栏提供紧凑导图/大纲切换按钮且无分栏模式
    await _pumpWorkbench(tester, ctrl, size: const Size(390, 844));
    expect(
      find.byKey(const ValueKey('mobile_view_mode_toggle_btn')),
      findsOneWidget,
    );
    expect(find.text('分栏'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('mobile_view_mode_toggle_btn')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('bidirectional_outline_editor')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('split_pane_divider')), findsNothing);

    // 再次点击切回导图
    await tester.tap(find.byKey(const ValueKey('mobile_view_mode_toggle_btn')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('bidirectional_outline_editor')),
      findsNothing,
    );

    // 2) 桌面宽屏进入分栏模式后缩窄至 < 760dp -> 自动降级并隐藏分栏分隔线
    await tester.binding.setSurfaceSize(const Size(1360, 860));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('view_mode_split_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('split_pane_divider')), findsOneWidget);

    await tester.binding.setSurfaceSize(const Size(680, 844));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('split_pane_divider')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('切画布/切项目卸载行时 dispose 不写回控制器，不覆写新画布同 ID 节点且无生命周期异常',
      (tester) async {
    final ctrl = await _initController();
    addTearDown(ctrl.dispose);

    final project1Id = ctrl.activeProject!.id;
    final project1RootId = ctrl.activeProject!.rootNodeId;
    await ctrl.createProject('项目二');
    final project2Id = ctrl.activeProject!.id;
    final project2RootId = ctrl.activeProject!.rootNodeId;
    final project2RootTitle = ctrl.activeProject!.nodes[project2RootId]!.title;
    final project2RootNote = ctrl.activeProject!.nodes[project2RootId]!.note;
    expect(project1RootId, project2RootId); // 两个项目拥有相同 root 节点 ID

    // 切回项目 1
    await ctrl.switchProject(project1Id);
    expect(ctrl.activeProject!.id, project1Id);

    await _pumpWorkbench(tester, ctrl, size: const Size(1360, 860));
    await tester.tap(find.byKey(const ValueKey('view_mode_outline_btn')));
    await tester.pumpAndSettle();

    // 在项目 1 编辑 root 标题与备注但不失焦，保持脏草稿状态
    final rootTitleField = find.byKey(ValueKey('outline_title_$project1RootId'));
    await tester.tap(rootTitleField);
    await tester.pumpAndSettle();
    await tester.enterText(rootTitleField, '项目一未提交标题草稿');

    await tester.tap(find.byKey(ValueKey('outline_toggle_note_$project1RootId')));
    await tester.pumpAndSettle();
    final rootNoteField =
        find.byKey(ValueKey('outline_note_field_$project1RootId'));
    await tester.tap(rootNoteField);
    await tester.pumpAndSettle();
    await tester.enterText(rootNoteField, '项目一未提交备注草稿');

    // 直接切换到项目 2：旧行卸载/复用绝不能把项目 1 的文本覆写到项目 2 的同 ID root 节点
    await ctrl.switchProject(project2Id);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(ctrl.activeProject!.id, project2Id);
    expect(ctrl.activeProject!.nodes[project2RootId]!.title, project2RootTitle);
    expect(ctrl.activeProject!.nodes[project2RootId]!.note, project2RootNote);
    expect(
      tester
          .widget<TextField>(
            find.byKey(ValueKey('outline_title_$project2RootId')),
          )
          .controller!
          .text,
      project2RootTitle,
    );

    // 同画布切换子画布（Sheet）同样不触发异常
    final sheet2Id = ctrl.addSheet(title: '第二画布');
    expect(sheet2Id, isNotNull);
    await tester.pumpAndSettle();
    final sheet2RootId = ctrl.activeProject!.rootNodeId;
    expect(tester.takeException(), isNull);

    // 同画布编辑后切回导图视图，应无异常并正常保存同画布编辑
    await tester.tap(find.byKey(ValueKey('outline_title_$sheet2RootId')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(ValueKey('outline_title_$sheet2RootId')),
      '画布二更新标题',
    );
    await tester.tap(find.byKey(const ValueKey('view_mode_canvas_btn')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(ctrl.activeProject!.nodes[sheet2RootId]!.title, '画布二更新标题');
  });

  testWidgets('标题与备注输入框存在未提交草稿时，Ctrl+Y / Ctrl+Shift+Z 仍能正常 Redo 不清空重做栈',
      (tester) async {
    final ctrl = await _initController();
    addTearDown(ctrl.dispose);

    final rootId = ctrl.activeProject!.rootNodeId;
    final branchId = ctrl.activeProject!.nodes[rootId]!.childrenIds.first;
    final originalTitle = ctrl.activeProject!.nodes[branchId]!.title;
    final originalNote = ctrl.activeProject!.nodes[branchId]!.note;

    await _pumpWorkbench(tester, ctrl, size: const Size(1360, 860));
    await tester.tap(find.byKey(const ValueKey('view_mode_outline_btn')));
    await tester.pumpAndSettle();

    // 1) 标题场景：先提交一次修改并撤销，制造非空 redo 栈
    final titleField = find.byKey(ValueKey('outline_title_$branchId'));
    await tester.tap(titleField);
    await tester.pumpAndSettle();
    await tester.enterText(titleField, '已提交的新标题');
    await tester.tap(find.byKey(ValueKey('outline_title_$rootId')));
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.nodes[branchId]!.title, '已提交的新标题');

    ctrl.undo();
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.nodes[branchId]!.title, originalTitle);
    expect(ctrl.canRedo, isTrue);

    // 重新聚焦标题框并输入未提交脏草稿，然后按 Ctrl+Y
    await tester.tap(titleField);
    await tester.pumpAndSettle();
    await tester.enterText(titleField, '临时脏草稿');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    expect(ctrl.activeProject!.nodes[branchId]!.title, '已提交的新标题');
    expect(
      tester.widget<TextField>(titleField).controller!.text,
      '已提交的新标题',
    );

    // 再次撤销并输入脏草稿，验证 Ctrl+Shift+Z 同样正常 Redo
    ctrl.undo();
    await tester.pumpAndSettle();
    expect(ctrl.canRedo, isTrue);
    await tester.enterText(titleField, '另一段脏草稿');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    expect(ctrl.activeProject!.nodes[branchId]!.title, '已提交的新标题');

    // 2) 备注场景：提交备注 -> 撤销 -> 输入未提交备注草稿 -> Ctrl+Y 重做成功
    await tester.tap(find.byKey(ValueKey('outline_toggle_note_$branchId')));
    await tester.pumpAndSettle();
    final noteField = find.byKey(ValueKey('outline_note_field_$branchId'));
    await tester.tap(noteField);
    await tester.pumpAndSettle();
    await tester.enterText(noteField, '已提交的备注内容');
    await tester.tap(find.byKey(ValueKey('outline_title_$rootId')));
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.nodes[branchId]!.note, '已提交的备注内容');

    ctrl.undo();
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.nodes[branchId]!.note, originalNote);
    expect(ctrl.canRedo, isTrue);

    await tester.tap(noteField);
    await tester.pumpAndSettle();
    await tester.enterText(noteField, '未提交备注草稿');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    expect(ctrl.activeProject!.nodes[branchId]!.note, '已提交的备注内容');
    expect(tester.takeException(), isNull);
  });

  testWidgets('大图虚拟化下点击视口外画布节点可滚动定位，且无关控制器通知不触发全量重建',
      (tester) async {
    final ctrl = await _initController();
    addTearDown(ctrl.dispose);

    final rootId = ctrl.activeProject!.rootNodeId;
    late String farNodeId;
    for (var i = 0; i < 90; i++) {
      final id = ctrl.addChildNode(rootId, startEdit: false)!;
      ctrl.renameNode(id, '大图分支节点 $i');
      if (i == 85) farNodeId = id;
    }
    ctrl.selectNode(rootId);

    final focusScopeNode = FocusScopeNode();
    final scrollController = ScrollController();
    addTearDown(focusScopeNode.dispose);
    addTearDown(scrollController.dispose);

    var buildCount = 0;
    await tester.binding.setSurfaceSize(const Size(900, 520));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      _wrapApp(
        Scaffold(
          body: BidirectionalOutlineEditor(
            controller: ctrl,
            focusScopeNode: focusScopeNode,
            scrollController: scrollController,
            isSplitPane: true,
            topClearance: 0,
            bottomClearance: 0,
            onDebugBuild: () => buildCount++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 确认远端节点初始在视口外未被构建（虚拟化生效）
    expect(find.byKey(ValueKey('outline_row_$farNodeId')), findsNothing);
    final initialMountedFields = find.byType(TextField).evaluate().length;
    expect(initialMountedFields, lessThan(40));

    // 模拟在画布上点击远端节点（此时大纲无焦点）：应自动滚到视口内并挂载该行
    ctrl.selectNode(farNodeId);
    await tester.pumpAndSettle();

    expect(scrollController.offset, greaterThan(500));
    expect(find.byKey(ValueKey('outline_row_$farNodeId')), findsOneWidget);
    // 滚动后依然保持虚拟化，仅挂载视口附近行，无持续累积泄漏
    expect(find.byType(TextField).evaluate().length, lessThan(40));

    // 无关通知（如画布编辑态切换）不改变 activeProject 与 selection，不应触发重建
    final buildsBeforeUnrelated = buildCount;
    ctrl.startEditing(farNodeId);
    await tester.pump();
    ctrl.stopEditing();
    await tester.pump();
    expect(buildCount, buildsBeforeUnrelated);
    expect(tester.takeException(), isNull);
  });
}
