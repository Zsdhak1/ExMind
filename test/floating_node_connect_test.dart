import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/canvas/node_card.dart';
import 'package:exmind/canvas/tree_layout_engine.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:flutter/gestures.dart';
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
  group('自由节点连接到上一级 - 控制器与布局引擎测试', () {
    test('支持单/多自由节点连接到任意上一级（含根节点与折叠父节点），防循环嵌套并可一步撤销', () async {
      final storage = _MemStorage();
      final ctrl = MindMapController(storage: storage);
      await ctrl.initialize();

      final project = ctrl.activeProject!;
      final rootId = project.rootNodeId;
      final stage1Id = project.nodes.values
          .firstWhere((n) => n.title.contains('阶段一'))
          .id;

      // 折叠阶段一，验证连接时会自动展开
      ctrl.toggleCollapse(stage1Id);
      expect(ctrl.activeProject!.nodes[stage1Id]!.isCollapsed, true);

      // 创建两个独立自由节点，并给第一个自由节点挂一个子节点用于测防循环嵌套
      final floatA = ctrl.addFloatingNodeAt(
        const Offset(-260, -140),
        title: '灵感卡片A',
        startEdit: false,
      )!;
      final childOfA = ctrl.addChildNode(floatA, startEdit: false)!;
      ctrl.renameNode(childOfA, 'A的子项');
      final floatB = ctrl.addFloatingNodeAt(
        const Offset(320, 180),
        title: '灵感卡片B',
        startEdit: false,
      )!;

      expect(ctrl.activeProject!.nodes[floatA]!.isFloating, true);
      expect(ctrl.activeProject!.nodes[floatB]!.isFloating, true);

      // 1. 禁止连接到自身或自身子孙
      expect(ctrl.attachFloatingNodesToParent(<String>[floatA], floatA), false);
      expect(
        ctrl.attachFloatingNodesToParent(<String>[floatA], childOfA),
        false,
      );

      // 2. 自动排版下批量连接到折叠的阶段一：恢复连线、清空自由坐标、自动展开父节点
      expect(
        ctrl.attachFloatingNodesToParent(<String>[floatA, floatB], stage1Id),
        true,
      );
      final afterBatch = ctrl.activeProject!;
      expect(afterBatch.nodes[stage1Id]!.isCollapsed, false);
      expect(afterBatch.nodes[floatA]!.parentId, stage1Id);
      expect(afterBatch.nodes[floatB]!.parentId, stage1Id);
      expect(afterBatch.nodes[floatA]!.isFloating, false);
      expect(afterBatch.nodes[floatB]!.isFloating, false);
      expect(afterBatch.nodes[floatA]!.isFreePositioned, false);
      expect(afterBatch.nodes[floatB]!.isFreePositioned, false);

      // 一步撤销后两个自由节点完整还原
      ctrl.undo();
      final afterUndo = ctrl.activeProject!;
      expect(afterUndo.nodes[floatA]!.isFloating, true);
      expect(afterUndo.nodes[floatB]!.isFloating, true);
      expect(afterUndo.nodes[floatA]!.parentId, rootId);
      expect(afterUndo.nodes[stage1Id]!.isCollapsed, true);

      // 3. 自由节点直接连接到根节点（即使底层 parentId 本就是 rootId）也应生效并生成连线
      expect(
        ctrl.attachFloatingNodesToParent(
          <String>[floatA],
          rootId,
          preservedRelativePositions: <String, Offset>{
            floatA: const Offset(-260, -140),
          },
        ),
        true,
      );
      final connectedToRoot = ctrl.activeProject!.nodes[floatA]!;
      expect(connectedToRoot.isFloating, false);
      expect(connectedToRoot.parentId, rootId);
      expect(connectedToRoot.freePosition, const Offset(-260, -140));

      // 验证位于父节点左侧的自由定位节点，其连线自动从父节点左边缘引出（isLeftward == true）
      final layout = const TreeLayoutEngine().compute(ctrl.activeProject!);
      final edge = layout.edges.firstWhere((e) => e.childId == floatA);
      expect(edge.style, isNot(EdgeStyle.none));
      expect(edge.isLeftward, true);

      // 4. 断开已连接分支与上一级连线：原地转为自由节点、保留整棵子分支、一步可撤销
      final beforeDetachParentChildren =
          List<String>.from(ctrl.activeProject!.nodes[stage1Id]!.childrenIds);
      expect(
        ctrl.detachNodesToFloating(
          <String>[stage1Id],
          relativeToRootPositions: <String, Offset>{
            stage1Id: const Offset(190, -110),
          },
        ),
        true,
      );
      final detachedStage1 = ctrl.activeProject!.nodes[stage1Id]!;
      expect(detachedStage1.isFloating, true);
      expect(detachedStage1.freePosition, const Offset(190, -110));
      expect(detachedStage1.childrenIds, beforeDetachParentChildren);
      // 根节点自身不可断开
      expect(ctrl.detachNodesToFloating(<String>[rootId]), false);
      // 一步撤销还原回原父节点
      ctrl.undo();
      expect(ctrl.activeProject!.nodes[stage1Id]!.isFloating, false);
      expect(ctrl.activeProject!.nodes[stage1Id]!.parentId, rootId);
    });
  });

  testWidgets('画布支持连线手柄点选连接、拖线直接吸附连接、右键菜单快捷连接、自由模式保位连线与 Alt+L/Esc',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final storage = _MemStorage();
    await tester.pumpWidget(ExMindApp(storage: storage));
    await tester.pumpAndSettle();

    final ctrl = tester.widget<MindMapCanvas>(find.byType(MindMapCanvas)).controller;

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
    final rootId = ctrl.activeProject!.rootNodeId;

    // 1. 创建自由节点 -> 选中后显示「连接到上一级」悬浮手柄，单击手柄进入连线模式并点选「阶段二」完成连接
    final float1 = ctrl.addFloatingNodeAt(
      const Offset(-180, -180),
      title: '自由点选测试',
      startEdit: false,
    )!;
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('quick_connect_parent')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('quick_connect_parent')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('connect_parent_banner')), findsOneWidget);

    await tester.tap(cardOf('阶段二：AI 差异化闭环'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('connect_parent_banner')), findsNothing);
    expect(ctrl.activeProject!.nodes[float1]!.parentId, stage2Id);
    expect(ctrl.activeProject!.nodes[float1]!.isFloating, false);
    expect(ctrl.activeProject!.nodes[float1]!.isFreePositioned, false);

    // 撤销后恢复为自由节点，手柄重新出现
    ctrl.undo();
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.nodes[float1]!.isFloating, true);

    // 2. 直接按住连线手柄拖到「阶段一」松手 -> 一步吸附连接（同时兼容触控/鼠标）
    ctrl.selectNode(float1);
    await tester.pumpAndSettle();
    final handleCenter =
        tester.getCenter(find.byKey(const ValueKey('quick_connect_parent')));
    final stage1Center = tester.getCenter(cardOf('阶段一：核心骨架'));

    final dragConnect = await tester.startGesture(
      handleCenter,
      kind: PointerDeviceKind.touch,
    );
    await dragConnect.moveTo(stage1Center);
    await tester.pump();
    await dragConnect.up();
    await tester.pumpAndSettle();

    expect(ctrl.activeProject!.nodes[float1]!.parentId, stage1Id);
    expect(ctrl.activeProject!.nodes[float1]!.isFloating, false);

    // 3. Alt+L 快捷键进入连线模式 + Esc 取消不清除选中；右键菜单支持「快速连接到中心主题」
    final float2 = ctrl.addFloatingNodeAt(
      const Offset(260, -160),
      title: '右键快捷连接',
      startEdit: false,
    )!;
    await tester.pumpAndSettle();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('connect_parent_banner')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('connect_parent_banner')), findsNothing);
    expect(ctrl.selectedNodeId, float2);

    // 右键自由节点弹出菜单 -> 点击「快速连接到中心主题」
    final rightClick = await tester.startGesture(
      tester.getCenter(cardOf('右键快捷连接')),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await rightClick.up();
    await tester.pumpAndSettle();
    expect(find.text('连接到上一级...'), findsOneWidget);
    expect(find.text('快速连接到中心主题'), findsOneWidget);

    await tester.tap(find.text('快速连接到中心主题'));
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.nodes[float2]!.parentId, rootId);
    expect(ctrl.activeProject!.nodes[float2]!.isFloating, false);

    // 4. 自由排版模式下连接自由节点：保留原地视觉坐标同时建立正式父子连线
    ctrl.setLayoutMode(LayoutMode.free);
    final float3 = ctrl.addFloatingNodeAt(
      const Offset(240, 170),
      title: '自由模式保位连接',
      startEdit: false,
    )!;
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('quick_connect_parent')));
    await tester.pumpAndSettle();
    await tester.tap(cardOf('阶段二：AI 差异化闭环'));
    await tester.pumpAndSettle();

    final connectedFreeNode = ctrl.activeProject!.nodes[float3]!;
    expect(connectedFreeNode.parentId, stage2Id);
    expect(connectedFreeNode.isFloating, false);
    expect(connectedFreeNode.isFreePositioned, true);

    // 5. 右键已连接节点 -> 点击「断开与上一级连接」：原地转为自由节点且立刻出现连线手柄，不跳位
    final rectBeforeDetach = tester.getRect(cardOf('自由模式保位连接'));
    final rightClickConnected = await tester.startGesture(
      tester.getCenter(cardOf('自由模式保位连接')),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await rightClickConnected.up();
    await tester.pumpAndSettle();
    expect(find.text('断开与上一级连接'), findsOneWidget);

    await tester.tap(find.text('断开与上一级连接'));
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.nodes[float3]!.isFloating, true);
    expect(find.byKey(const ValueKey('quick_connect_parent')), findsOneWidget);
    final rectAfterDetach = tester.getRect(cardOf('自由模式保位连接'));
    expect((rectAfterDetach.topLeft - rectBeforeDetach.topLeft).distance, lessThan(2.0));

    // 6. 撤销恢复连接后，使用快捷键 Alt+Shift+L 一键断开
    ctrl.undo();
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.nodes[float3]!.isFloating, false);
    expect(ctrl.activeProject!.nodes[float3]!.parentId, stage2Id);

    ctrl.selectNode(float3);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.nodes[float3]!.isFloating, true);
    expect(tester.takeException(), isNull);
  });
}
