import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/services/bounded_zip_reader.dart';
import 'package:exmind/services/mind_map_io_codec.dart';
import 'package:exmind/state/mind_map_controller.dart';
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
  group('M5 导入导出编解码测试', () {
    test('Markdown 与 JSON 往返导出导入保留任务、备注与三件套标注', () async {
      final storage = _MemStorage();
      final ctrl = MindMapController(storage: storage);
      await ctrl.initialize();

      final stage1Id = ctrl.activeProject!.nodes.values
          .firstWhere((n) => n.title.contains('阶段一'))
          .id;
      final stage2Id = ctrl.activeProject!.nodes.values
          .firstWhere((n) => n.title.contains('阶段二'))
          .id;
      ctrl.addRelationship(stage1Id, stage2Id, label: '流转');
      ctrl.addBoundaryForNodes(<String>[stage1Id], title: '基础层');

      final project = ctrl.activeProject!;
      final md = MindMapIoCodec.exportProjectToMarkdown(project);
      expect(md, contains('# ExMind 开发路线图'));
      expect(md, contains('[x]'));
      expect(md, contains('跨分支联系'));

      final fromMd = MindMapIoCodec.importProjectFromMarkdown(md);
      expect(fromMd.name, 'ExMind 开发路线图');
      expect(fromMd.nodes.length, greaterThan(5));
      expect(fromMd.nodes.values.any((n) => n.isTask && n.isDone), true);

      final jsonStr = MindMapIoCodec.exportProjectToJson(project);
      final fromJson = MindMapIoCodec.importProjectFromJson(jsonStr);
      expect(fromJson.id, isNot(project.id));
      expect(fromJson.nodes.length, project.nodes.length);
      expect(fromJson.relationships.length, 1);
      expect(fromJson.boundaries.length, 1);
    });

    test('支持解析 XMind 2020+/Zen (.xmind content.json) 含自由主题、外框、概要与联系线，及旧版 XMind 8 content.xml', () {
      // 1. 构造标准 XMind Zen content.json 压缩包
      final zenContent = <Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'sheet_1',
          'title': '画布 1',
          'rootTopic': <String, dynamic>{
            'id': 'x_root',
            'title': '产品规划',
            'children': <String, dynamic>{
              'attached': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'x_a',
                  'title': '需求调研',
                  'markers': <Map<String, String>>[
                    <String, String>{'markerId': 'task-done'},
                  ],
                  'notes': <String, dynamic>{
                    'plain': <String, String>{'content': '访谈 10 位用户'},
                  },
                },
                <String, dynamic>{
                  'id': 'x_b',
                  'title': '原型设计',
                  'markers': <Map<String, String>>[
                    <String, String>{'markerId': 'star-orange'},
                  ],
                },
              ],
              'detached': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'x_float',
                  'title': '临时灵感',
                  'position': <String, double>{'x': 220, 'y': -120},
                },
              ],
              'summary': <Map<String, dynamic>>[
                <String, dynamic>{'id': 'x_sum_topic', 'title': '前期准备'},
              ],
            },
            'boundaries': <Map<String, dynamic>>[
              <String, dynamic>{'range': '(0,1)', 'title': '设计阶段'},
            ],
            'summaries': <Map<String, dynamic>>[
              <String, dynamic>{'range': '(0,1)', 'topicId': 'x_sum_topic'},
            ],
          },
          'relationships': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'x_rel_1',
              'end1Id': 'x_a',
              'end2Id': 'x_b',
              'title': '输入给',
            },
          ],
        },
      ];
      final zenArchive = Archive()
        ..addFile(
          ArchiveFile.string('content.json', jsonEncode(zenContent)),
        );
      final zenBytes = Uint8List.fromList(ZipEncoder().encode(zenArchive));

      final importedZen = MindMapIoCodec.importProjectFromXmindBytes(zenBytes);
      expect(importedZen.name, '产品规划');
      final nodeA = importedZen.nodes.values.firstWhere((n) => n.title == '需求调研');
      final nodeB = importedZen.nodes.values.firstWhere((n) => n.title == '原型设计');
      final nodeFloat = importedZen.nodes.values.firstWhere((n) => n.title == '临时灵感');
      expect(nodeA.isTask, true);
      expect(nodeA.isDone, true);
      expect(nodeA.note, '访谈 10 位用户');
      expect(nodeB.isDeliverable, true);
      expect(nodeFloat.isFloating, true);
      expect(nodeFloat.freePosition, const Offset(220, -120));
      expect(importedZen.boundaries.single.title, '设计阶段');
      expect(importedZen.summaries.single.title, '前期准备');
      expect(importedZen.relationships.single.label, '输入给');

      // 2. 构造旧版 XMind 8 content.xml 压缩包
      const xml = '''
<xmap-content>
  <sheet id="s1">
    <topic id="t0">
      <title>旧版导图</title>
      <children>
        <topics type="attached">
          <topic id="t1"><title>分支甲</title></topic>
          <topic id="t2"><title>分支乙</title></topic>
        </topics>
      </children>
    </topic>
  </sheet>
</xmap-content>
''';
      final xmlArchive = Archive()
        ..addFile(ArchiveFile.string('content.xml', xml));
      final xmlBytes = Uint8List.fromList(ZipEncoder().encode(xmlArchive));
      final importedXml = MindMapIoCodec.importProjectFromXmindBytes(xmlBytes);
      expect(importedXml.name, '旧版导图');
      expect(importedXml.nodes.length, 3);
    });

    test('XMind 8 自闭合 topic、boundary 标题隔离与 &amp;lt; 实体反转义正确', () {
      const xml = '''
<xmap-content>
  <sheet id="s1">
    <topic id="t0">
      <title>A &amp;lt;B&amp;gt;</title>
      <boundaries>
        <boundary id="b1"><title>Group</title></boundary>
      </boundaries>
      <children>
        <topics type="attached">
          <topic id="t1"/>
          <topic id="t2"><title>兄弟节点</title></topic>
        </topics>
      </children>
    </topic>
  </sheet>
</xmap-content>
''';
      final archive = Archive()..addFile(ArchiveFile.string('content.xml', xml));
      final bytes = Uint8List.fromList(ZipEncoder().encode(archive));
      final imported = MindMapIoCodec.importProjectFromXmindBytes(bytes);

      expect(imported.name, 'A &lt;B&gt;');
      final root = imported.rootNode!;
      expect(root.title, 'A &lt;B&gt;');
      expect(root.childrenIds.length, 2);
      final sibling = imported.nodes.values
          .firstWhere((n) => n.title == '兄弟节点');
      expect(sibling.parentId, root.id);
      expect(
        imported.nodes.values.any((n) => n.title == 'Group'),
        false,
      );
    });

    test('有界 ZIP 拒绝超限条目，且 XMind JSON 超过 128 层嵌套抛出 FormatException', () {
      final largePayload = 'Z' * 4096;
      final zipArchive = Archive()
        ..addFile(ArchiveFile.string('big.txt', largePayload));
      final zipBytes = Uint8List.fromList(ZipEncoder().encode(zipArchive));
      final decoded = decodeZipArchiveBounded(zipBytes);
      expect(
        () => readZipEntryBytesBounded(decoded.files.single, maxBytes: 1024),
        throwsFormatException,
      );

      Map<String, dynamic> node = <String, dynamic>{
        'id': 'leaf',
        'title': 'Leaf',
      };
      for (var i = 0; i < 130; i++) {
        node = <String, dynamic>{
          'id': 'n_$i',
          'title': 'Level $i',
          'children': <String, dynamic>{
            'attached': <Map<String, dynamic>>[node],
          },
        };
      }
      final deepJson = jsonEncode(<Map<String, dynamic>>[
        <String, dynamic>{'id': 'sheet_1', 'title': '深层', 'rootTopic': node},
      ]);
      final deepArchive = Archive()
        ..addFile(ArchiveFile.string('content.json', deepJson));
      final deepBytes = Uint8List.fromList(ZipEncoder().encode(deepArchive));
      expect(
        () => MindMapIoCodec.importProjectFromXmindBytes(deepBytes),
        throwsFormatException,
      );
    });
  });

  testWidgets('M5 画布：Ctrl+Shift+E 打开导入导出中心并支持高清 PNG 场景渲染抓取', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ExMindApp(storage: _MemStorage()));
    await tester.pumpAndSettle();

    // 1. Ctrl+Shift+E 呼出导入导出中心
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('import_export_dialog')), findsOneWidget);
    expect(find.byKey(const ValueKey('action_export_png')), findsOneWidget);
    expect(find.byKey(const ValueKey('action_copy_png')), findsOneWidget);
    expect(find.byKey(const ValueKey('action_import_file')), findsOneWidget);

    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();

    // 2. 验证画布离屏 2x PNG 截图返回合法 PNG 文件头
    final vpCtrl =
        tester.widget<MindMapCanvas>(find.byType(MindMapCanvas)).viewportController;
    final pngBytes = await tester.runAsync(
      () => vpCtrl.captureScenePngBytes(pixelRatio: 1.5),
    );
    expect(pngBytes, isNotNull);
    expect(pngBytes!.length, greaterThan(200));
    // PNG 魔数 0x89 0x50 0x4E 0x47
    expect(pngBytes.sublist(0, 4), <int>[0x89, 0x50, 0x4E, 0x47]);
    expect(tester.takeException(), isNull);
  });
}
