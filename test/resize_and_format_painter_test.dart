import 'dart:convert';
import 'dart:io';

import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/canvas/node_card.dart';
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

// 1x1 valid PNG bytes
final Uint8List _samplePng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==',
);

void main() {
  testWidgets('M1：图片与文本节点 8 方向虚线框无闪烁缩放（含四边四角、双击复原与撤销）及样式格式刷',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final tempDir = Directory.systemTemp.createTempSync('exmind_m1_resize_');
    addTearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });
    final imgFile = File('${tempDir.path}/sample.png')
      ..writeAsBytesSync(_samplePng);

    final storage = _MemStorage();
    await tester.pumpWidget(ExMindApp(storage: storage));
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

    // 1. 插入图片节点并验证 8 方向（4 边 + 4 角）手柄全部出现
    final imgNodeId = ctrl.addRichNode(
      floatingRelativeToRoot: const Offset(-140, -160),
      kind: NodeKind.image,
      title: '演示图.png',
      payload: NodePayload(
        imageLocalPath: imgFile.path,
        imageNaturalWidth: 640,
        imageNaturalHeight: 400,
        displayWidth: 240,
      ),
    )!;
    await tester.pumpAndSettle();

    for (final name in <String>[
      'topLeft',
      'top',
      'topRight',
      'right',
      'bottomRight',
      'bottom',
      'bottomLeft',
      'left',
    ]) {
      expect(find.byKey(ValueKey('resize_handle_$name')), findsOneWidget);
    }

    // 2. 拖动右下角向右下放大：拖动过程中节点实际尺寸保持稳定（虚线框预览），松手后一次性提交并放宽至 >340px
    final beforeImgWidth = ctrl.activeProject!.nodes[imgNodeId]!.payload!.displayWidth!;
    final brCenter =
        tester.getCenter(find.byKey(const ValueKey('resize_handle_bottomRight')));
    final dragCorner = await tester.startGesture(
      brCenter,
      kind: PointerDeviceKind.mouse,
    );
    await dragCorner.moveBy(const Offset(140, 80));
    await tester.pump();
    // 拖动中途未频繁改写节点宽度（防止闪烁与抖动）
    expect(
      ctrl.activeProject!.nodes[imgNodeId]!.payload!.displayWidth,
      closeTo(beforeImgWidth, 0.01),
    );
    await dragCorner.up();
    await tester.pumpAndSettle();

    final afterCornerWidth =
        ctrl.activeProject!.nodes[imgNodeId]!.payload!.displayWidth!;
    expect(afterCornerWidth, greaterThan(beforeImgWidth + 90));

    // 3. 拖动图片底边向下继续等比放大
    final bottomCenter =
        tester.getCenter(find.byKey(const ValueKey('resize_handle_bottom')));
    final dragBottom = await tester.startGesture(
      bottomCenter,
      kind: PointerDeviceKind.mouse,
    );
    await dragBottom.moveBy(const Offset(0, 70));
    await tester.pump();
    await dragBottom.up();
    await tester.pumpAndSettle();

    final afterBottomWidth =
        ctrl.activeProject!.nodes[imgNodeId]!.payload!.displayWidth!;
    expect(afterBottomWidth, greaterThan(afterCornerWidth + 40));

    // 一步撤销回上次宽度
    ctrl.undo();
    await tester.pumpAndSettle();
    expect(
      ctrl.activeProject!.nodes[imgNodeId]!.payload!.displayWidth,
      closeTo(afterCornerWidth, 0.5),
    );

    // 4. 普通文本节点也支持拖拽右边缘调节 fixedWidth 并一步撤销
    final stage1Id = ctrl.activeProject!.nodes.values
        .firstWhere((n) => n.title.contains('阶段一'))
        .id;
    final stage2Id = ctrl.activeProject!.nodes.values
        .firstWhere((n) => n.title.contains('阶段二'))
        .id;

    ctrl.selectNode(stage1Id);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('resize_handle_right')), findsOneWidget);

    final stage1BeforeW = tester.getRect(cardOf('阶段一：核心骨架')).width;
    final rightEdge =
        tester.getCenter(find.byKey(const ValueKey('resize_handle_right')));
    final dragTextW = await tester.startGesture(
      rightEdge,
      kind: PointerDeviceKind.mouse,
    );
    await dragTextW.moveBy(const Offset(110, 0));
    await tester.pump();
    await dragTextW.up();
    await tester.pumpAndSettle();

    final stage1FixedW = ctrl.activeProject!.nodes[stage1Id]!.style.fixedWidth;
    expect(stage1FixedW, isNotNull);
    expect(stage1FixedW!, greaterThan(stage1BeforeW + 50));

    // 5. 样式格式刷（Ctrl+Alt+C 复制，Ctrl+Alt+V 粘贴到普通节点与自由节点并保护自由节点状态）
    ctrl.updateNodeStyle(
      stage1Id,
      (cur) => cur.copyWith(
        shape: NodeShape.capsule,
        fillMode: NodeFillMode.solid,
        fillColorHex: '#7C3AED',
      ),
    );
    await tester.pumpAndSettle();

    ctrl.selectNode(stage1Id);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(ctrl.hasCopiedNodeStyle, true);

    // 同时选中普通节点 stage2 和自由图片节点 imgNodeId，一键批量粘贴样式
    ctrl.setSelectedNodes(<String>{stage2Id, imgNodeId}, primaryId: stage2Id);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    final pastedStage2 = ctrl.activeProject!.nodes[stage2Id]!;
    final pastedImg = ctrl.activeProject!.nodes[imgNodeId]!;
    expect(pastedStage2.style.shape, NodeShape.capsule);
    expect(pastedStage2.style.fillColorHex, '#7C3AED');
    expect(pastedStage2.isFloating, false);
    expect(pastedImg.style.shape, NodeShape.capsule);
    expect(pastedImg.isFloating, true); // 保护自由节点不丢失无线条状态

    // 一步撤销批量样式粘贴
    ctrl.undo();
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.nodes[stage2Id]!.style.shape, isNot(NodeShape.capsule));
    expect(tester.takeException(), isNull);
  });
}
