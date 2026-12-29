import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/canvas/node_card.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/storage/storage_repository.dart';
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

final Uint8List _samplePng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==',
);

void main() {
  testWidgets('M2：桌面图片与文件拖入画布：拖到节点生成子节点，拖到空白处生成自由节点', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final tempDir = Directory.systemTemp.createTempSync('exmind_m2_drop_');
    addTearDown(() {
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      } catch (_) {}
    });
    final imgFile = File('${tempDir.path}/banner.png')
      ..writeAsBytesSync(_samplePng);
    final mdFile = File('${tempDir.path}/notes.md')
      ..writeAsStringSync('# 拖入文档测试\n\n支持自动识别为文件节点');

    await tester.pumpWidget(ExMindApp(storage: _MemStorage()));
    await tester.pumpAndSettle();

    final canvasWidget =
        tester.widget<MindMapCanvas>(find.byType(MindMapCanvas));
    final ctrl = canvasWidget.controller;
    final vpCtrl = canvasWidget.viewportController;

    Finder cardOf(String text) => find
        .ancestor(
          of: find.descendant(
            of: find.byType(MindMapCanvas),
            matching: find.text(text),
          ),
          matching: find.byType(NodeCard),
        )
        .first;

    final stage2Id = ctrl.activeProject!.nodes.values
        .firstWhere((n) => n.title.contains('阶段二'))
        .id;
    final stage2Center = tester.getCenter(cardOf('阶段二：AI 差异化闭环'));
    final canvasTopLeft = tester.getTopLeft(find.byType(MindMapCanvas));

    // 1. 拖入一张图片到「阶段二」节点上 -> 成为其图片子节点并探测真实尺寸
    await tester.runAsync(() async {
      vpCtrl.handleExternalFilesDrop(
        <String>[imgFile.path],
        stage2Center - canvasTopLeft,
      );
      await Future<void>.delayed(const Duration(milliseconds: 120));
    });
    await tester.pumpAndSettle();

    final droppedImgNode = ctrl.activeProject!.nodes.values
        .firstWhere((n) => n.title == 'banner.png');
    expect(droppedImgNode.kind, NodeKind.image);
    expect(droppedImgNode.parentId, stage2Id);
    expect(droppedImgNode.isFloating, false);
    expect(droppedImgNode.payload?.imageNaturalWidth, 1.0);

    // 2. 拖入一个 Markdown 文件到空白画布 -> 成为独立自由文件节点
    await tester.runAsync(() async {
      vpCtrl.handleExternalFilesDrop(
        <String>[mdFile.path],
        const Offset(100, 180),
      );
      await Future<void>.delayed(const Duration(milliseconds: 120));
    });
    await tester.pumpAndSettle();

    final droppedFileNode = ctrl.activeProject!.nodes.values
        .firstWhere((n) => n.title == 'notes.md');
    expect(droppedFileNode.kind, NodeKind.file);
    expect(droppedFileNode.isFloating, true);
    expect(droppedFileNode.payload?.fileRef?.localPath, mdFile.path);
    expect(droppedFileNode.payload?.fileSizeBytes, greaterThan(0));
    expect(tester.takeException(), isNull);
  });
}
