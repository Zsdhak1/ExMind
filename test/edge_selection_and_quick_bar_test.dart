import 'package:exmind/canvas/edge_painter.dart';
import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/canvas/node_card.dart';
import 'package:exmind/canvas/tree_layout_engine.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/storage/storage_repository.dart';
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
  test('连线精确曲线命中检测在曲线中点命中、远离区域不误命中', () {
    final project = MindMapProject.createStarter();
    final layout = const TreeLayoutEngine().compute(project);
    final edge = layout.edges.firstWhere((e) => e.childId == 'stage_1');
    final mid = MindMapEdgePainter.edgeMidpoint(edge);

    final hit = MindMapEdgePainter.hitTestEdge(layout.edges, mid);
    expect(hit, isNotNull);
    expect(hit!.childId, 'stage_1');

    final miss = MindMapEdgePainter.hitTestEdge(
      layout.edges,
      const Offset(-9999, -9999),
    );
    expect(miss, isNull);
  });

  testWidgets('直接点击连线选中并调节线型/粗细/终点/颜色/断连，且选中节点上方弹出 XMind 快捷编辑栏',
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

    // 1. 选中「阶段一：核心骨架」-> 上方立即弹出 XMind 风格快捷编辑栏
    final stage1Id = ctrl.activeProject!.nodes.values
        .firstWhere((n) => n.title.contains('阶段一'))
        .id;
    ctrl.selectNode(stage1Id);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('node_quick_edit_bar')), findsOneWidget);

    // 验证快捷栏：点击加粗 -> 节点标题包裹 **...**
    await tester.tap(find.bySemanticsLabel('加粗 (**文本**)'));
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.nodes[stage1Id]!.title, contains('**'));

    // 点击快配色按钮 -> 展开色板并点击松石绿 (#059669)
    await tester.tap(find.byKey(const ValueKey('quick_bar_color')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quick_fill_#059669')));
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.nodes[stage1Id]!.style.fillColorHex, '#059669');
    expect(
      ctrl.activeProject!.nodes[stage1Id]!.style.fillMode,
      NodeFillMode.solid,
    );

    // 点击形状按钮 -> 切换为胶囊形
    await tester.tap(find.byKey(const ValueKey('quick_bar_shape')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quick_shape_capsule')));
    await tester.pumpAndSettle();
    expect(
      ctrl.activeProject!.nodes[stage1Id]!.style.shape,
      NodeShape.capsule,
    );

    // 2. 直接点击主节点到「阶段二」的连线中点 -> 选中连线并弹出连线样式条（节点快捷栏自动隐藏）
    final rootRect = tester.getRect(cardOf('ExMind 开发路线图'));
    final stage2Rect = tester.getRect(cardOf('阶段二：AI 差异化闭环'));
    final stage2Id = ctrl.activeProject!.nodes.values
        .firstWhere((n) => n.title.contains('阶段二'))
        .id;

    // 主节点右缘到阶段二左缘中点即连线曲线中点
    final edgeMidScreen = Offset(
      (rootRect.right + stage2Rect.left) * 0.5,
      (rootRect.center.dy + stage2Rect.center.dy) * 0.5,
    );
    await tester.tapAt(edgeMidScreen);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('edge_quick_style_bar')), findsOneWidget);
    expect(find.byKey(const ValueKey('node_quick_edit_bar')), findsNothing);

    // 切换线型为虚线、线宽为粗、终点为箭头、颜色为靛紫 (#7C3AED)
    await tester.tap(find.byKey(const ValueKey('edge_style_dashed')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('edge_weight_thick')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('edge_endpoint_cycle_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('edge_color_#7C3AED')));
    await tester.pumpAndSettle();

    final styledStage2 = ctrl.activeProject!.nodes[stage2Id]!.style;
    expect(styledStage2.edgeStyle, EdgeStyle.dashed);
    expect(styledStage2.branchLineWeight, NodeLineWeight.thick);
    expect(styledStage2.branchEndpoint, BranchEndpointStyle.arrow);
    expect(styledStage2.branchColorHex, '#7C3AED');

    // 按 Esc 取消连线选中
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('edge_quick_style_bar')), findsNothing);

    // 重新选中连线后直接按 Delete 键应断开节点连接（原地转为自由节点），且一步可撤销
    await tester.tapAt(edgeMidScreen);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('edge_quick_style_bar')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('edge_quick_style_bar')), findsNothing);
    expect(ctrl.activeProject!.nodes[stage2Id]!.isFloating, isTrue);

    ctrl.undo();
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.nodes[stage2Id]!.isFloating, isFalse);
    expect(tester.takeException(), isNull);
  });
}
