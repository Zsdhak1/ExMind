import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/canvas/node_card.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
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
  testWidgets('M4：画布内 Ctrl+F 查找高亮、类型快筛、批量替换撤销与 Ctrl+Shift+F 专注分支面包屑',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ExMindApp(storage: _MemStorage()));
    await tester.pumpAndSettle();

    final ctrl =
        tester.widget<MindMapCanvas>(find.byType(MindMapCanvas)).controller;

    // 1. 按 Ctrl+F 呼出画布右上角查找条
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('canvas_find_bar')), findsOneWidget);

    // 2. 输入「阶段」命中包含标题与备注的多个节点并高亮外环
    await tester.enterText(
      find.byKey(const ValueKey('canvas_find_input')),
      '阶段',
    );
    await tester.pumpAndSettle();
    final totalHits = ctrl.searchHighlightedNodeIds.length;
    expect(totalHits, greaterThanOrEqualTo(3));
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('canvas_find_counter'))).data,
      '1/$totalHits',
    );

    // 点击下一个按钮切换到 2/N
    await tester.tap(find.byKey(const ValueKey('canvas_find_next_btn')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('canvas_find_counter'))).data,
      '2/$totalHits',
    );

    // 3. 展开替换行并全部替换「阶段」->「里程碑」，支持一步撤销
    await tester.tap(find.byKey(const ValueKey('canvas_toggle_replace_btn')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('canvas_replace_input')),
      '里程碑',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('canvas_replace_all_btn')));
    await tester.pumpAndSettle();
    expect(
      ctrl.activeProject!.nodes.values
          .where((n) => n.title.contains('里程碑'))
          .length,
      3,
    );

    ctrl.undo();
    await tester.pumpAndSettle();
    expect(
      ctrl.activeProject!.nodes.values
          .where((n) => n.title.contains('阶段'))
          .length,
      3,
    );

    // 点击关闭查找条，清空高亮
    await tester.tap(find.byKey(const ValueKey('canvas_find_close_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('canvas_find_bar')), findsNothing);
    expect(ctrl.searchHighlightedNodeIds, isEmpty);

    // 4. 选中「阶段二：AI 差异化闭环」按 Ctrl+Shift+F 进入专注当前分支视图
    final stage2Id = ctrl.activeProject!.nodes.values
        .firstWhere((n) => n.title.contains('阶段二'))
        .id;
    ctrl.selectNode(stage2Id);
    await tester.pumpAndSettle();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    expect(ctrl.isDrilledDown, true);
    expect(ctrl.drillDownRootId, stage2Id);
    expect(find.byKey(const ValueKey('drill_down_banner')), findsOneWidget);
    // 专注分支视图下仅展示阶段二及其子孙，阶段一节点不在画布上渲染
    expect(
      find.descendant(
        of: find.byType(MindMapCanvas),
        matching: find.text('阶段一：核心骨架'),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(MindMapCanvas),
        matching: find.text('内置本地 MCP 与 Hook 服务'),
      ),
      findsOneWidget,
    );

    // 点击返回全图退出专注模式，全图节点重新完整出现
    await tester.tap(find.byKey(const ValueKey('exit_drill_down_btn')));
    await tester.pumpAndSettle();
    expect(ctrl.isDrilledDown, false);
    expect(find.byKey(const ValueKey('drill_down_banner')), findsNothing);
    expect(
      find.descendant(
        of: find.byType(MindMapCanvas),
        matching: find.text('阶段一：核心骨架'),
      ),
      findsOneWidget,
    );
    expect(find.byType(NodeCard), findsWidgets);
    expect(tester.takeException(), isNull);

    // 5. Ctrl+Shift+K 打开跨项目全局搜索（不被命令面板抢占），Ctrl+K 仍打开命令面板
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('global_search_dialog')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('global_search_dialog')), findsNothing);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('global_search_dialog')), findsNothing);
    expect(find.text('跨项目全局搜索'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
