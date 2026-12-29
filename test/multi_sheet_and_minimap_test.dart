import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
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
  test('M6 多画布数据模型与控制器：新建、隔离编辑、切换、重命名、JSON 持久化与删除保护', () async {
    final storage = _MemStorage();
    final ctrl = MindMapController(storage: storage);
    await ctrl.initialize();

    expect(ctrl.activeProjectSheets.length, 1);
    final sheet1Id = ctrl.activeSheetId!;
    final sheet1NodeCount = ctrl.activeProject!.nodes.length;

    // 1. 新建第二张画布并添加独立节点
    final sheet2Id = ctrl.addSheet(title: '排期计划')!;
    expect(ctrl.activeProjectSheets.length, 2);
    expect(ctrl.activeSheetId, sheet2Id);
    expect(ctrl.activeProject!.nodes.length, 1);
    ctrl.addChildNode(ctrl.activeProject!.rootNodeId, startEdit: false);
    expect(ctrl.activeProject!.nodes.length, 2);

    // 2. 切回画布 1：画布 1 节点完整无损，再切回画布 2 依然保留 2 个节点
    expect(ctrl.switchSheet(sheet1Id), true);
    expect(ctrl.activeProject!.nodes.length, sheet1NodeCount);

    expect(ctrl.switchSheet(sheet2Id), true);
    expect(ctrl.activeProject!.nodes.length, 2);

    // 3. 重命名画布 2 并验证 JSON 往返完整保留两张画布
    expect(ctrl.renameSheet(sheet2Id, 'Q1 排期'), true);
    final restored = MindMapProject.fromJson(ctrl.activeProject!.toJson());
    expect(restored.resolvedSheets.length, 2);
    expect(
      restored.resolvedSheets.firstWhere((s) => s.id == sheet2Id).title,
      'Q1 排期',
    );

    // 4. 删除画布 2 自动切回画布 1；只剩 1 张画布时禁止删除
    expect(ctrl.deleteSheet(sheet2Id), true);
    expect(ctrl.activeSheetId, sheet1Id);
    expect(ctrl.activeProjectSheets.length, 1);
    expect(ctrl.deleteSheet(sheet1Id), false);
  });

  test('多画布唯一根 ID、副画布重命名隔离、撤销栈隔离与专注分支全选回归 (#8 & #17B)', () async {
    final storage = _MemStorage();
    final ctrl = MindMapController(storage: storage);
    await ctrl.initialize();
    addTearDown(ctrl.dispose);

    final sheet1Id = ctrl.activeSheetId!;
    final sheet1RootId = ctrl.activeProject!.rootNodeId;
    final originalProjectName = ctrl.activeProject!.name;

    // 1. 新建画布 2 应生成唯一根 ID（不与画布 1 冲突），且重命名画布 2 根节点不影响项目名
    final sheet2Id = ctrl.addSheet(title: '附表')!;
    final sheet2RootId = ctrl.activeProject!.rootNodeId;
    expect(sheet2RootId, isNot(sheet1RootId));
    expect(sheet2RootId, isNot('root'));
    ctrl.renameNode(sheet2RootId, '附表新标题');
    expect(ctrl.activeProject!.name, originalProjectName);

    // 2. 分画布撤销栈隔离：在画布 1 新增节点后切回画布 2 撤销，不会撤掉画布 1 的节点
    ctrl.switchSheet(sheet1Id);
    final s1Child = ctrl.addChildNode(sheet1RootId, startEdit: false)!;
    ctrl.renameNode(s1Child, '画布1专属节点');
    final s1CountBefore = ctrl.activeProject!.nodes.length;

    ctrl.switchSheet(sheet2Id);
    final s2Child = ctrl.addChildNode(sheet2RootId, startEdit: false)!;
    ctrl.renameNode(s2Child, '画布2专属节点');
    ctrl.undo(); // 撤销画布 2 renameNode
    ctrl.undo(); // 撤销画布 2 addChildNode
    expect(ctrl.activeProject!.nodes.length, 1);

    // 2b. 反向撤销保护：画布 1 编辑 -> 画布 2 编辑 + 新建画布 3 -> 切回画布 1 撤销/重做，不抹掉画布 2/3
    ctrl.switchSheet(sheet2Id);
    final s2KeepChild = ctrl.addChildNode(sheet2RootId, startEdit: false)!;
    ctrl.renameNode(s2KeepChild, '画布2保留节点');
    final sheet3Id = ctrl.addSheet(title: '画布3')!;
    ctrl.switchSheet(sheet1Id);
    ctrl.undo(); // 撤销画布 1 renameNode
    expect(ctrl.activeProject!.nodes[s1Child]!.title, isNot('画布1专属节点'));
    expect(
      ctrl.activeProject!.resolvedSheets.map((s) => s.id),
      containsAll(<String>[sheet1Id, sheet2Id, sheet3Id]),
    );
    final s2AfterUndo = ctrl.activeProject!.resolvedSheets
        .firstWhere((s) => s.id == sheet2Id);
    expect(s2AfterUndo.nodes[s2KeepChild]?.title, '画布2保留节点');
    ctrl.redo(); // 重做画布 1 renameNode，仍保留画布 2/3
    expect(ctrl.activeProject!.nodes[s1Child]!.title, '画布1专属节点');
    expect(
      ctrl.activeProject!.resolvedSheets.map((s) => s.id),
      containsAll(<String>[sheet1Id, sheet2Id, sheet3Id]),
    );

    ctrl.switchSheet(sheet1Id);
    expect(ctrl.activeProject!.nodes.length, s1CountBefore);
    expect(ctrl.activeProject!.nodes.containsKey(s1Child), isTrue);

    // 3. 专注分支（Drill Down）下 Ctrl+A 只选中钻取子树；删除钻取根节点会自动退出钻取
    final subChild = ctrl.addChildNode(s1Child, startEdit: false)!;
    final otherBranch = ctrl.addChildNode(sheet1RootId, startEdit: false)!;
    expect(ctrl.enterDrillDown(s1Child), isTrue);
    ctrl.selectAllVisibleNodes();
    expect(ctrl.selectedNodeIds, <String>{s1Child, subChild});
    expect(ctrl.selectedNodeIds.contains(sheet1RootId), isFalse);
    expect(ctrl.selectedNodeIds.contains(otherBranch), isFalse);

    expect(ctrl.deleteNode(s1Child), isTrue);
    expect(ctrl.isDrilledDown, isFalse);
    expect(ctrl.drillDownRootId, isNull);
  });

  testWidgets('M6 画布：左下角多画布标签新建/切换/删除 + 右下角小地图 Ctrl+M 开关与点击跳转',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ExMindApp(storage: _MemStorage()));
    await tester.pumpAndSettle();

    final ctrl =
        tester.widget<MindMapCanvas>(find.byType(MindMapCanvas)).controller;

    // 1. 左下角多画布标签条存在且默认显示「画布 1」（采用 AUI AetherTabBar）
    expect(find.byKey(const ValueKey('sheet_tabs_pill')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('sheet_tabs_pill')),
        matching: find.byType(AetherTabBar),
      ),
      findsOneWidget,
    );
    expect(find.text('画布 1'), findsOneWidget);

    // 点击「+」新建画布 2 并自动切换
    await tester.tap(find.byKey(const ValueKey('add_sheet_btn')));
    await tester.pumpAndSettle();
    expect(ctrl.activeProjectSheets.length, 2);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('sheet_tabs_pill')),
        matching: find.text('画布 2'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(MindMapCanvas),
        matching: find.text('画布 2'),
      ),
      findsOneWidget,
    );

    // 点击「画布 1」标签切回原路线图
    await tester.tap(find.text('画布 1'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(MindMapCanvas),
        matching: find.text('ExMind 开发路线图'),
      ),
      findsOneWidget,
    );

    // 连续新增「画布 3」并模拟动画中途快速连续切换（3 -> 1 -> 2 -> 3），验证无异常、零重挂报错
    await tester.tap(find.byKey(const ValueKey('add_sheet_btn')));
    await tester.pump(const Duration(milliseconds: 60));
    expect(ctrl.activeProjectSheets.length, 3);
    await tester.tap(find.text('画布 1'));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(find.text('画布 2'));
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(find.text('画布 3'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(MindMapCanvas),
        matching: find.text('画布 3'),
      ),
      findsOneWidget,
    );

    // 切回「画布 1」继续后续小地图测试
    await tester.tap(find.text('画布 1'));
    await tester.pumpAndSettle();

    // 双击当前激活的「画布 1」标签应弹出重命名画布弹窗
    final tab1Center = tester.getCenter(find.text('画布 1'));
    await tester.tapAt(tab1Center);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(tab1Center);
    await tester.pumpAndSettle();
    expect(find.text('重命名画布'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    // 2. 按 Ctrl+M 展开右下角实时小地图，支持点击小地图跳转视口，再次按 Ctrl+M 收起
    expect(find.byKey(const ValueKey('canvas_minimap_card')), findsNothing);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('canvas_minimap_card')), findsOneWidget);

    final miniRect =
        tester.getRect(find.byKey(const ValueKey('canvas_minimap_card')));
    await tester.tapAt(miniRect.topLeft + const Offset(24, 24));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('toggle_minimap_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('canvas_minimap_card')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
