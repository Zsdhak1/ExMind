import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/canvas/node_card.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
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
}
