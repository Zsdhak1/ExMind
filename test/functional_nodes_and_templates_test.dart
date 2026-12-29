import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/canvas/node_card.dart';
import 'package:exmind/canvas/tree_layout_engine.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/node_template.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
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
  group('阶段 C：功能性节点、模板系统与无损类型转换', () {
    test('五类功能节点 JSON 往返、排版零重叠且清单子项自动计入父节点进度', () async {
      final ctrl = MindMapController(
        storage: _MemStorage(),
        persistAppearance: false,
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();
      final rootId = ctrl.activeProject!.rootNodeId;

      final checklistTpl =
          BuiltinNodeTemplates.all.firstWhere((e) => e.id == 'tpl_checklist');
      final codeTpl =
          BuiltinNodeTemplates.all.firstWhere((e) => e.id == 'tpl_code');
      final linkTpl =
          BuiltinNodeTemplates.all.firstWhere((e) => e.id == 'tpl_link');
      final metricTpl =
          BuiltinNodeTemplates.all.firstWhere((e) => e.id == 'tpl_metric');
      final calloutTpl =
          BuiltinNodeTemplates.all.firstWhere((e) => e.id == 'tpl_callout');

      final chkId = ctrl.insertNodeTemplate(checklistTpl, parentId: rootId)!;
      final codeId = ctrl.insertNodeTemplate(codeTpl, parentId: rootId)!;
      final linkId = ctrl.insertNodeTemplate(linkTpl, parentId: rootId)!;
      final metricId = ctrl.insertNodeTemplate(metricTpl, parentId: rootId)!;
      final calloutId = ctrl.insertNodeTemplate(calloutTpl, parentId: rootId)!;

      // 勾选微型清单第 1 项并验证父级汇总同步 + 可撤销
      final beforeProg = ctrl.activeProject!.computeTaskProgress(rootId);
      ctrl.toggleChecklistItem(chkId, 'c1');
      final afterProg = ctrl.activeProject!.computeTaskProgress(rootId);
      expect(afterProg.done, beforeProg.done + 1);
      expect(afterProg.total, beforeProg.total);

      ctrl.undo();
      expect(ctrl.activeProject!.computeTaskProgress(rootId).done, beforeProg.done);

      // 全部 5 类功能节点与旧节点混排零重叠
      const engine = TreeLayoutEngine();
      final layout = engine.compute(ctrl.activeProject!);
      final rects = layout.nodeRects.values.toList();
      for (var i = 0; i < rects.length; i++) {
        for (var j = i + 1; j < rects.length; j++) {
          expect(rects[i].overlaps(rects[j]), false);
        }
      }

      // 任意功能节点收起收纳后高度显著收缩
      for (final id in [chkId, codeId, linkId, metricId, calloutId]) {
        final expandedH = layout.nodeRects[id]!.height;
        ctrl.toggleNodeContentCollapsed(id, collapsed: true);
        final collapsedH =
            engine.compute(ctrl.activeProject!).nodeRects[id]!.height;
        expect(collapsedH, lessThan(expandedH));
      }

      // JSON 往返完整保留全部字段
      final roundTrip = MindMapProject.fromJson(ctrl.activeProject!.toJson());
      expect(roundTrip.nodes[chkId]!.kind, NodeKind.checklist);
      expect(roundTrip.nodes[chkId]!.isContentCollapsed, true);
      expect(roundTrip.nodes[codeId]!.payload?.codeLanguage, 'bash');
      expect(roundTrip.nodes[linkId]!.payload?.linkDomain, 'docs.flutter.dev');
      expect(roundTrip.nodes[metricId]!.payload?.metricUnit, 'FPS');
      expect(roundTrip.nodes[calloutId]!.payload?.calloutTone, 'decision');
    });

    test('子树模板插入、自定义模板保存删除与现有节点无损类型互转（一步撤销零丢失）', () async {
      final ctrl = MindMapController(
        storage: _MemStorage(),
        persistAppearance: false,
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();
      final rootId = ctrl.activeProject!.rootNodeId;

      // 1. 插入子树模板「方案评审三段式」
      final rfcTpl =
          BuiltinNodeTemplates.all.firstWhere((e) => e.id == 'tpl_tree_rfc');
      final rfcId = ctrl.insertNodeTemplate(rfcTpl, parentId: rootId)!;
      final rfcNode = ctrl.activeProject!.nodes[rfcId]!;
      expect(rfcNode.childrenIds.length, 3);

      // 2. 将该节点子树保存为自定义模板并支持再插入与删除
      final saved = ctrl.saveNodeAsCustomTemplate(rfcId, '我的评审模板');
      expect(saved, isNotNull);
      expect(ctrl.customTemplates.any((e) => e.name == '我的评审模板'), true);
      ctrl.deleteCustomTemplate(saved!.id);
      expect(ctrl.customTemplates.any((e) => e.id == saved.id), false);

      // 3. 无损转换：多行要点主题 → 微型清单 → 还原主题（清单安全落入备注）→ 一步撤销
      final topicId = ctrl.addChildNode(rootId, startEdit: false)!;
      ctrl.renameNode(topicId, '上线前核对\n- [x] 静态分析\n- [ ] 全量单测');
      expect(ctrl.convertNodeKind(topicId, NodeKind.checklist), true);
      final asChecklist = ctrl.activeProject!.nodes[topicId]!;
      expect(asChecklist.kind, NodeKind.checklist);
      expect(asChecklist.title, '上线前核对');
      expect(asChecklist.payload!.checklistItems.length, 2);
      expect(asChecklist.payload!.checklistItems.first.isDone, true);

      expect(ctrl.convertNodeKind(topicId, NodeKind.topic), true);
      final backTopic = ctrl.activeProject!.nodes[topicId]!;
      expect(backTopic.kind, NodeKind.topic);
      expect(backTopic.note, contains('静态分析'));
      expect(backTopic.note, contains('全量单测'));

      ctrl.undo();
      expect(ctrl.activeProject!.nodes[topicId]!.kind, NodeKind.checklist);

      // 4. 无损转换：带 URL 主题 → 书签节点；带代码块主题 → 代码节点；带附件主题 → 文件节点 → 主题保留附件
      final urlId = ctrl.addChildNode(rootId, startEdit: false)!;
      ctrl.renameNode(urlId, 'https://github.com/Zsdhak1/ExMind');
      expect(ctrl.convertNodeKind(urlId, NodeKind.link), true);
      expect(
        ctrl.activeProject!.nodes[urlId]!.payload?.linkDomain,
        'github.com',
      );

      final codeId = ctrl.addChildNode(rootId, startEdit: false)!;
      ctrl.renameNode(codeId, '运行脚本');
      ctrl.updateNodeDetails(
        nodeId: codeId,
        note: '```dart\nvoid main() {}\n```',
        dueDate: null,
      );
      expect(ctrl.convertNodeKind(codeId, NodeKind.code), true);
      expect(ctrl.activeProject!.nodes[codeId]!.payload?.codeLanguage, 'dart');
      expect(
        ctrl.activeProject!.nodes[codeId]!.payload?.codeContent,
        'void main() {}',
      );

      final fileId = ctrl.addChildNode(rootId, startEdit: false)!;
      ctrl.addNodeAttachment(
        fileId,
        name: '设计稿.pdf',
        localPath: r'C:\tmp\设计稿.pdf',
        mimeType: 'application/pdf',
      );
      expect(ctrl.convertNodeKind(fileId, NodeKind.file), true);
      expect(
        ctrl.activeProject!.nodes[fileId]!.payload?.fileRef?.name,
        '设计稿.pdf',
      );
      expect(ctrl.convertNodeKind(fileId, NodeKind.topic), true);
      expect(
        ctrl.activeProject!.nodes[fileId]!.attachments
            .any((a) => a.name == '设计稿.pdf'),
        true,
      );
    });
  });

  testWidgets('Ctrl+Shift+N 模板插入微型清单可就地勾选与收起，粘贴单条 URL 自动建网页书签',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    String mockClipboard = 'https://docs.flutter.dev/ui';
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.getData') {
          return <String, dynamic>{'text': mockClipboard};
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await tester.pumpWidget(ExMindApp(storage: _MemStorage()));
    await tester.pumpAndSettle();

    // 1. Ctrl+Shift+N 打开模板选择器，插入「微型清单卡」
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('node_template_picker_dialog')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('template_item_tpl_checklist')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    final chkCardFinder = find
        .ancestor(
          of: find.descendant(
            of: find.byType(MindMapCanvas),
            matching: find.text('执行清单'),
          ),
          matching: find.byType(NodeCard),
        )
        .first;
    expect(chkCardFinder, findsOneWidget);
    expect(
      find.descendant(of: chkCardFinder, matching: find.text('0/3')),
      findsWidgets,
    );

    // 直接点击清单第 1 项勾选，进度实时变为 1/3
    await tester.tap(find.text('明确目标边界'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: chkCardFinder, matching: find.text('1/3')),
      findsWidgets,
    );

    // 按 Alt+E 收起收纳微型清单，再按 Alt+E 展开
    final expH = tester.getRect(chkCardFinder).height;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(tester.getRect(chkCardFinder).height, lessThan(expH - 40));

    // 2. Ctrl+V 粘贴单条 URL，自动生成网页书签节点并展示域名 docs.flutter.dev
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(MindMapCanvas),
        matching: find.text('docs.flutter.dev'),
      ),
      findsWidgets,
    );
    expect(tester.takeException(), isNull);
  });
}
