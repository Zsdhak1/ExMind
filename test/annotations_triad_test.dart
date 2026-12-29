import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/canvas/node_card.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/ui/workbench_chrome.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> projects = <String, MindMapProject>{};

  @override
  Future<void> deleteProject(String projectId) async =>
      projects.remove(projectId);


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
  test('M3 数据模型：联系线、外框与概要 JSON 往返与撤销恢复完整', () async {
    final storage = _MemStorage();
    final ctrl = MindMapController(storage: storage);
    await ctrl.initialize();

    final stage1Id = ctrl.activeProject!.nodes.values
        .firstWhere((n) => n.title.contains('阶段一'))
        .id;
    final stage2Id = ctrl.activeProject!.nodes.values
        .firstWhere((n) => n.title.contains('阶段二'))
        .id;

    // 1. 联系线：防自连、创建、改文字与弧度、JSON 往返
    expect(ctrl.addRelationship(stage1Id, stage1Id), isNull);
    final relId = ctrl.addRelationship(stage1Id, stage2Id, label: '前置依赖')!;
    ctrl.updateRelationship(relId, controlOffset: const Offset(24, -40));

    // 2. 外框与概要
    final bndId = ctrl.addBoundaryForNodes(<String>[stage1Id], title: '核心骨架区')!;
    final sumId = ctrl.addSummaryForNodes(
      <String>[stage1Id, stage2Id],
      title: '前半程交付',
    )!;

    final json = ctrl.activeProject!.toJson();
    final restored = MindMapProject.fromJson(json);
    expect(restored.relationships.length, 1);
    expect(restored.relationships.first.label, '前置依赖');
    expect(restored.relationships.first.controlOffset, const Offset(24, -40));
    expect(restored.boundaries.length, 1);
    expect(restored.boundaries.first.title, '核心骨架区');
    expect(restored.summaries.length, 1);
    expect(restored.summaries.first.title, '前半程交付');
    expect(restored.summaries.first.childIds, <String>[stage1Id, stage2Id]);

    // 删除 + 一步撤销还原
    ctrl.deleteSummary(sumId);
    expect(ctrl.activeProject!.summaries, isEmpty);
    ctrl.undo();
    expect(ctrl.activeProject!.summaries.length, 1);

    ctrl.deleteBoundary(bndId);
    expect(ctrl.activeProject!.boundaries, isEmpty);
    ctrl.undo();
    expect(ctrl.activeProject!.boundaries.length, 1);
  });

  testWidgets('M3 画布：Ctrl+Shift+R 点选建立联系线、Ctrl+Shift+B 加外框、Ctrl+Shift+S 加概要及弹窗改名',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ExMindApp(storage: _MemStorage()));
    await tester.pumpAndSettle();

    final ctrl =
        tester.widget<MindMapCanvas>(find.byType(MindMapCanvas)).controller;

    Finder cardOf(String text) => find
        .ancestor(
          of: find.descendant(
            of: find.byType(MindMapCanvas),
            matching: find.text(text),
          ),
          matching: find.byType(NodeCard),
        )
        .first;

    final stage1Id = ctrl.activeProject!.nodes.values
        .firstWhere((n) => n.title.contains('阶段一'))
        .id;
    final stage2Id = ctrl.activeProject!.nodes.values
        .firstWhere((n) => n.title.contains('阶段二'))
        .id;

    // 1. 选中阶段一按 Ctrl+Shift+R 进入联系线拾取模式 -> 点击阶段二完成创建
    ctrl.selectNode(stage1Id);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('relationship_pick_banner')), findsOneWidget);

    await tester.tap(cardOf('阶段二：AI 差异化闭环'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('relationship_pick_banner')), findsNothing);
    expect(ctrl.activeProject!.relationships.length, 1);
    final relId = ctrl.activeProject!.relationships.first.id;
    expect(find.byKey(ValueKey('rel_pill_$relId')), findsOneWidget);

    // 2. 选中阶段一按 Ctrl+Shift+B 添加外框，验证外框标题胶囊真实渲染
    ctrl.selectNode(stage1Id);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.boundaries.length, 1);
    final bndId = ctrl.activeProject!.boundaries.first.id;
    expect(find.byKey(ValueKey('boundary_pill_$bndId')), findsOneWidget);

    // 3. 多选阶段一与阶段二按 Ctrl+Shift+S 添加分支概要，验证概要卡片渲染
    ctrl.setSelectedNodes(<String>{stage1Id, stage2Id}, primaryId: stage1Id);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.summaries.length, 1);
    final sumId = ctrl.activeProject!.summaries.first.id;
    expect(find.byKey(ValueKey('summary_card_$sumId')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('联系线支持自定义接入方向与端点拖拽重连，折叠按钮外侧半边可完整命中，顶栏禁用态与右上圆形栏正常', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ExMindApp(storage: _MemStorage()));
    await tester.pumpAndSettle();

    final ctrl =
        tester.widget<MindMapCanvas>(find.byType(MindMapCanvas)).controller;

    Finder cardOf(String text) => find
        .ancestor(
          of: find.descendant(
            of: find.byType(MindMapCanvas),
            matching: find.text(text),
          ),
          matching: find.byType(NodeCard),
        )
        .first;

    final stage1Id = ctrl.activeProject!.nodes.values
        .firstWhere((n) => n.title.contains('阶段一'))
        .id;
    final stage2Id = ctrl.activeProject!.nodes.values
        .firstWhere((n) => n.title.contains('阶段二'))
        .id;
    final stage3Id = ctrl.activeProject!.nodes.values
        .firstWhere((n) => n.title.contains('阶段三'))
        .id;

    // 1. 添加联系线时点击目标卡片「顶部外缘」，应记录朝上的自定义 targetAnchor (dy == -1.0)
    ctrl.selectNode(stage1Id);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    final stage2Rect = tester.getRect(cardOf('阶段二：AI 差异化闭环'));
    await tester.tapAt(Offset(stage2Rect.center.dx, stage2Rect.top - 4));
    await tester.pumpAndSettle();

    expect(ctrl.activeProject!.relationships.length, 1);
    final rel = ctrl.activeProject!.relationships.first;
    expect(rel.targetNodeId, stage2Id);
    expect(rel.targetAnchor, isNotNull);
    expect(rel.targetAnchor!.dy, closeTo(-1.0, 0.01));

    // JSON 往返保留自定义起止方向锚点
    final roundTrip =
        MindMapProject.fromJson(ctrl.activeProject!.toJson()).relationships.first;
    expect(roundTrip.targetAnchor!.dy, closeTo(-1.0, 0.01));

    // 2. 拖拽已连接联系线的箭头端点手柄到「阶段三」右侧外缘，实现拖拽改连与自定义方向
    final endHandle = find.byKey(ValueKey('rel_end_handle_${rel.id}'));
    expect(endHandle, findsOneWidget);
    final stage3Rect = tester.getRect(cardOf('阶段三：跨端与成果归档'));
    final endCenter = tester.getCenter(endHandle);
    final dropTarget = Offset(stage3Rect.right + 4, stage3Rect.center.dy);
    await tester.timedDragFrom(
      endCenter,
      dropTarget - endCenter,
      const Duration(milliseconds: 220),
    );
    await tester.pumpAndSettle();

    final updatedRel = ctrl.activeProject!.relationships.first;
    expect(updatedRel.targetNodeId, stage3Id);
    expect(updatedRel.targetAnchor, isNotNull);
    expect(updatedRel.targetAnchor!.dx, closeTo(1.0, 0.01));

    // 撤销可恢复回阶段二
    ctrl.undo();
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.relationships.first.targetNodeId, stage2Id);

    // 3. 点击折叠按钮「伸出节点外侧的右半边」，验证 100% 命中并切换折叠/展开
    final collapseBtn = find.byKey(ValueKey('collapse_btn_$stage1Id'));
    expect(collapseBtn, findsOneWidget);
    final stage1Rect = tester.getRect(cardOf('阶段一：核心骨架'));
    final collapseRect = tester.getRect(collapseBtn);
    final outerRightPoint = Offset(
      (stage1Rect.right + collapseRect.right) * 0.5,
      collapseRect.center.dy,
    );
    expect(outerRightPoint.dx, greaterThan(stage1Rect.right));
    expect(ctrl.activeProject!.nodes[stage1Id]!.isCollapsed, isFalse);

    await tester.tapAt(outerRightPoint);
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.nodes[stage1Id]!.isCollapsed, isTrue);

    await tester.tapAt(outerRightPoint);
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.nodes[stage1Id]!.isCollapsed, isFalse);

    // 4. 顶栏禁用态应有明显降不透明度视觉提示，右上角为独立圆形 tonal 按钮组
    ctrl.clearSelection();
    await tester.pumpAndSettle();
    final centerBar = find.byType(WorkbenchCenterToolbarPill);
    final dimmedIcons = find.descendant(
      of: centerBar,
      matching: find.byWidgetPredicate(
        (w) => w is Opacity && w.opacity <= 0.35,
      ),
    );
    expect(dimmedIcons, findsWidgets);

    final rightBar = find.byType(WorkbenchRightHeaderPill);
    final circularRightButtons = find.descendant(
      of: rightBar,
      matching: find.byWidgetPredicate(
        (w) =>
            w is AetherIconButton &&
            w.flat != true &&
            w.variant == AetherIconButtonVariant.tonal,
      ),
    );
    expect(circularRightButtons, findsNWidgets(5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('注解编辑弹窗：保存与取消后完整播放退场动画且无 TextEditingController 提前释放异常', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ExMindApp(storage: _MemStorage()));
    await tester.pumpAndSettle();

    final ctrl =
        tester.widget<MindMapCanvas>(find.byType(MindMapCanvas)).controller;
    final stage1Id = ctrl.activeProject!.nodes.values
        .firstWhere((n) => n.title.contains('阶段一'))
        .id;
    final stage2Id = ctrl.activeProject!.nodes.values
        .firstWhere((n) => n.title.contains('阶段二'))
        .id;

    final bndId = ctrl.addBoundaryForNodes(<String>[stage1Id], title: '原外框')!;
    final sumId = ctrl.addSummaryForNodes(
      <String>[stage1Id, stage2Id],
      title: '原概要',
    )!;
    final relId = ctrl.addRelationship(stage1Id, stage2Id, label: '原联系')!;
    final viewportCtrl = tester
        .widget<MindMapCanvas>(find.byType(MindMapCanvas))
        .viewportController;
    viewportCtrl.zoomOut();
    viewportCtrl.zoomOut();
    await tester.pumpAndSettle();

    Future<void> editPillAndPumpExit({
      required Key pillKey,
      required String nextText,
      required String actionLabel,
    }) async {
      await tester.tap(find.byKey(pillKey));
      await tester.pumpAndSettle();
      final input = find.byType(AetherTextField);
      expect(input, findsOneWidget);
      await tester.enterText(input, nextText);
      await tester.pump();
      await tester.tap(find.text(actionLabel));
      // 逐帧推进弹窗退场动画，确保退场期间不会触发已 dispose 控制器异常
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pump(const Duration(milliseconds: 160));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    await editPillAndPumpExit(
      pillKey: ValueKey('boundary_pill_$bndId'),
      nextText: '已保存外框',
      actionLabel: '保存',
    );
    expect(ctrl.activeProject!.boundaries.first.title, '已保存外框');

    await editPillAndPumpExit(
      pillKey: ValueKey('summary_card_$sumId'),
      nextText: '放弃概要修改',
      actionLabel: '取消',
    );
    expect(ctrl.activeProject!.summaries.first.title, '原概要');

    await editPillAndPumpExit(
      pillKey: ValueKey('rel_pill_$relId'),
      nextText: '已保存联系',
      actionLabel: '保存',
    );
    expect(ctrl.activeProject!.relationships.first.label, '已保存联系');
  });
}
