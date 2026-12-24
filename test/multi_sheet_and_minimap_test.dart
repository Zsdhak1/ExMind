import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/canvas/mind_map_canvas.dart';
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
