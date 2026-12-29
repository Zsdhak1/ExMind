import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/canvas/edge_painter.dart';
import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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

Widget _wrapCanvas(MindMapController ctrl, CanvasViewportController vp) {
  final aether = AppTheme.aetherData(
    brightness: Brightness.light,
    seedColor: AppTheme.defaultSeed,
    density: AetherDensity.standard,
  );
  return MaterialApp(
    theme: AppTheme.enhanceMaterialTheme(aether.toThemeData()),
    builder: (context, inner) => AetherTheme(
      data: aether,
      child: AetherOverlayHost(child: inner!),
    ),
    home: Scaffold(
      body: SizedBox(
        width: 1200,
        height: 800,
        child: MindMapCanvas(
          controller: ctrl,
          viewportController: vp,
          onEditNote: (_) {},
          onEditStyle: (_) {},
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('自由排版拖动连续 30 次移动期间 controller 零通知，松手一次提交且一步撤销',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final ctrl = MindMapController(
      storage: _MemStorage(),
      persistAppearance: false,
      enableLocalBridge: false,
    );
    await ctrl.initialize();
    addTearDown(ctrl.dispose);

    final rootId = ctrl.activeProject!.rootNodeId;
    final childId = ctrl.addChildNode(rootId, startEdit: false)!;
    ctrl.renameNode(childId, '自由拖动节点');
    ctrl.setLayoutMode(LayoutMode.free);
    ctrl.selectNode(childId);

    final vp = CanvasViewportController();
    await tester.pumpWidget(_wrapCanvas(ctrl, vp));
    await tester.pumpAndSettle();

    final beforePos = ctrl.activeProject!.nodes[childId]!.freePosition;
    var notifyCount = 0;
    ctrl.addListener(() => notifyCount++);

    final nodeCenter = tester.getCenter(find.byKey(ValueKey('node_$childId')));
    final gesture = await tester.startGesture(nodeCenter);
    await gesture.moveBy(const Offset(24, 0));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('free_drag_live_nodes_layer')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('free_drag_live_nodes_layer')),
        matching: find.byType(ExcludeSemantics),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('free_drag_live_edges_layer')),
      findsOneWidget,
    );

    final notifyAfterStart = notifyCount;
    for (var i = 0; i < 30; i++) {
      await gesture.moveBy(const Offset(4, 2));
      await tester.pump();
    }

    // 拖动过程纯 GPU 偏移，不触发 controller 通知或全树重排
    expect(notifyCount, notifyAfterStart);
    expect(ctrl.activeProject!.nodes[childId]!.freePosition, beforePos);

    await gesture.up();
    await tester.pumpAndSettle();

    // 松手一次性提交真实位移，并移除镜像层
    expect(
      find.byKey(const ValueKey('free_drag_live_nodes_layer')),
      findsNothing,
    );
    final afterPos = ctrl.activeProject!.nodes[childId]!.freePosition;
    expect(afterPos, isNotNull);
    if (beforePos != null) {
      expect(afterPos!.dx, greaterThan(beforePos.dx + 40));
      expect(afterPos.dy, greaterThan(beforePos.dy + 20));
    }

    // 撤销一步即还原到拖动前坐标
    ctrl.undo();
    expect(ctrl.activeProject!.nodes[childId]!.freePosition, beforePos);
  });

  testWidgets('自动排版拖动落点解耦于 worldScene，连续 30 次移动零重建主连线层',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final ctrl = MindMapController(
      storage: _MemStorage(),
      persistAppearance: false,
      enableLocalBridge: false,
    );
    await ctrl.initialize();
    addTearDown(ctrl.dispose);

    final rootId = ctrl.activeProject!.rootNodeId;
    final aId = ctrl.addChildNode(rootId, startEdit: false)!;
    ctrl.renameNode(aId, '节点 A');
    final bId = ctrl.addChildNode(rootId, startEdit: false)!;
    ctrl.renameNode(bId, '节点 B');
    ctrl.selectNode(aId);

    final vp = CanvasViewportController();
    await tester.pumpWidget(_wrapCanvas(ctrl, vp));
    await tester.pumpAndSettle();

    var notifyCount = 0;
    ctrl.addListener(() => notifyCount++);

    final aCenter = tester.getCenter(find.byKey(ValueKey('node_$aId')));
    final bCenter = tester.getCenter(find.byKey(ValueKey('node_$bId')));
    final gesture = await tester.startGesture(aCenter);
    await tester.pump();
    expect(
      find.byKey(const ValueKey('auto_drag_drop_overlay_layer')),
      findsOneWidget,
    );

    final notifyAfterStart = notifyCount;
    final step = (bCenter - aCenter) / 30;
    for (var i = 0; i < 30; i++) {
      await gesture.moveBy(step);
      await tester.pump();
    }

    expect(notifyCount, notifyAfterStart);

    // 确认 worldScene 内部 MindMapEdgePainter 不再接收 dropTarget（零重绘大纹理）
    final edgePainters = tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((w) => w.painter)
        .whereType<MindMapEdgePainter>()
        .toList();
    expect(edgePainters, isNotEmpty);
    for (final p in edgePainters) {
      expect(p.dropTarget, isNull);
    }

    await gesture.up();
    await tester.pumpAndSettle();

    // 松手后节点 A 准确移动为节点 B 的子节点（或同级排序发生变化）
    expect(ctrl.activeProject!.nodes[aId]!.parentId, isNotNull);
    expect(
      ctrl.activeProject!.nodes[aId]!.parentId == bId ||
          ctrl.activeProject!.nodes[rootId]!.childrenIds.indexOf(aId) !=
              ctrl.activeProject!.nodes[rootId]!.childrenIds.indexOf(bId),
      isTrue,
    );
  });
}
