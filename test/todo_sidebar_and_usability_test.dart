import 'package:aether_ui/aether_ui.dart';
import 'package:aether_ui/surface_lab.dart';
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
import 'package:exmind/ui/project_todo_floating_sidebar.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_finders.dart';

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
  testWidgets('左侧独立项目 Todo 悬浮侧栏支持展开收起、勾选联动、折叠分支定位展开、与左侧全局栏并存不重叠及快捷键速查',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final storage = _MemStorage();
    final proj = MindMapProject(
      id: 'proj_todo_sidebar',
      name: '待办聚合测试项目',
      rootNodeId: 'root',
      nodes: <String, MindNode>{
        'root': MindNode(
          id: 'root',
          title: '待办聚合测试项目',
          childrenIds: const ['branch_a', 'chk_node'],
        ),
        // 已折叠分支里的隐藏任务
        'branch_a': MindNode(
          id: 'branch_a',
          parentId: 'root',
          title: '折叠分支 A',
          isCollapsed: true,
          childrenIds: const ['hidden_task'],
        ),
        'hidden_task': MindNode(
          id: 'hidden_task',
          parentId: 'branch_a',
          title: '藏在折叠分支中的核心任务',
          isTask: true,
          isDone: false,
        ),
        // 微型清单节点（包含 2 条清单子项）
        'chk_node': MindNode(
          id: 'chk_node',
          parentId: 'root',
          title: '联调清单',
          kind: NodeKind.checklist,
          payload: NodePayload(
            checklistItems: const <NodeChecklistItem>[
              NodeChecklistItem(id: 'm1', text: '清单子项一', isDone: true),
              NodeChecklistItem(id: 'm2', text: '清单子项二', isDone: false),
            ],
          ),
        ),
      },
    );
    await storage.saveProject(proj);
    await storage.saveIndex(
      ProjectIndex(
        lastActiveProjectId: proj.id,
        projects: <ProjectSummary>[
          ProjectSummary(
            id: proj.id,
            name: proj.name,
            updatedAt: proj.updatedAt,
            nodeCount: proj.nodes.length,
          ),
        ],
      ),
    );

    await tester.pumpWidget(ExMindApp(storage: storage));
    await tester.pumpAndSettle();

    // 1. 默认左侧为紧凑悬浮胶囊「待办 1/3」（1 个任务节点 + 2 条清单项）
    final pill = find.byKey(const ValueKey('project_todo_floating_pill'));
    expect(pill, findsOneWidget);
    expect(find.descendant(of: pill, matching: find.text('1/3')), findsOneWidget);

    // 折叠分支里的隐藏任务当前未渲染在画布上
    expect(
      find.descendant(
        of: find.byType(MindMapCanvas),
        matching: find.text('藏在折叠分支中的核心任务'),
      ),
      findsNothing,
    );

    // 2. 按 Ctrl+Shift+T 展开左侧独立 Todo 悬浮侧栏
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    final panel = find.byKey(const ValueKey('project_todo_floating_panel'));
    expect(panel, findsOneWidget);
    expect(
      find.descendant(of: panel, matching: find.text('藏在折叠分支中的核心任务')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: panel, matching: find.text('清单子项二')),
      findsOneWidget,
    );

    // 3. 点击藏在折叠分支里的 Todo 条目 -> 自动展开父分支并在画布中渲染且选中
    await tester.tap(find.byKey(const ValueKey('todo_row_task_hidden_task')));
    await tester.pumpAndSettle();
    final revealedCard = find
        .ancestor(
          of: find.descendant(
            of: find.byType(MindMapCanvas),
            matching: find.text('藏在折叠分支中的核心任务'),
          ),
          matching: find.byType(NodeCard),
        )
        .first;
    expect(revealedCard, findsOneWidget);
    expect(tester.widget<NodeCard>(revealedCard).isSelected, true);

    // 4. 在悬浮侧栏勾选该任务，画布节点同步变已完成，Ctrl+Z 可一步撤销
    await tester.tap(find.byKey(const ValueKey('todo_check_task_hidden_task')));
    await tester.pumpAndSettle();
    expect(tester.widget<NodeCard>(revealedCard).node.isDone, true);
    expect(find.descendant(of: panel, matching: find.text('2/3')), findsOneWidget);

    await tester.tap(findExMindTooltip('撤销 (Ctrl+Z)'));
    await tester.pumpAndSettle();
    expect(tester.widget<NodeCard>(revealedCard).node.isDone, false);

    // 5. 底部快速添加新待办，自动变成画布可勾选任务节点
    final quickAdd = find.byKey(const ValueKey('todo_floating_quick_add'));
    await tester.enterText(quickAdd, '新补齐的验收待办');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('新补齐的验收待办'), findsWidgets);

    // 6. 同时展开左侧全局导航栏（Ctrl+\），验证悬浮 Todo 侧栏自动向右让位不重叠且窄窗无溢出
    await tester.tap(find.byKey(const ValueKey('toggle_left_sidebar_btn')));
    await tester.pumpAndSettle();
    final leftNavRect = tester.getRect(
      find.byKey(const ValueKey('close_left_sidebar_btn')),
    );
    final todoPanelRect = tester.getRect(panel);
    expect(todoPanelRect.left, greaterThan(leftNavRect.right));

    await tester.binding.setSurfaceSize(const Size(900, 620));
    await tester.pumpAndSettle();

    // 7. 打开快捷键速查浮层（Ctrl+Shift+/），画布保留底层，Esc 关闭无残影
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.slash);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('shortcuts_cheatsheet_sheet')), findsOneWidget);
    expect(find.byType(MindMapCanvas), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('shortcuts_cheatsheet_sheet')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('悬浮 Todo 胶囊与面板通过单一容器连续形变展开与收起，支持中途打断且全程无溢出',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final storage = _MemStorage();
    final proj = MindMapProject(
      id: 'proj_todo_morph',
      name: '待办形变动效测试项目',
      rootNodeId: 'root',
      nodes: <String, MindNode>{
        'root': MindNode(
          id: 'root',
          title: '待办形变动效测试项目',
          childrenIds: const ['t1', 't2', 't3'],
        ),
        't1': MindNode(
          id: 't1',
          parentId: 'root',
          title: '待办一：完成共享容器形变',
          isTask: true,
          isDone: true,
        ),
        't2': MindNode(
          id: 't2',
          parentId: 'root',
          title: '待办二：校验展开收起中间态尺寸',
          isTask: true,
          isDone: false,
        ),
        't3': MindNode(
          id: 't3',
          parentId: 'root',
          title: '待办三：支持中途打断反向回弹',
          isTask: true,
          isDone: false,
        ),
      },
    );
    await storage.saveProject(proj);
    await storage.saveIndex(
      ProjectIndex(
        lastActiveProjectId: proj.id,
        projects: <ProjectSummary>[
          ProjectSummary(
            id: proj.id,
            name: proj.name,
            updatedAt: proj.updatedAt,
            nodeCount: proj.nodes.length,
          ),
        ],
      ),
    );

    await tester.pumpWidget(ExMindApp(storage: storage));
    await tester.pumpAndSettle();

    final surfaceFinder =
        find.byKey(const ValueKey('project_todo_floating_surface'));
    final pillFinder = find.byKey(const ValueKey('project_todo_floating_pill'));
    final panelFinder =
        find.byKey(const ValueKey('project_todo_floating_panel'));

    expect(surfaceFinder, findsOneWidget);
    expect(pillFinder, findsOneWidget);
    expect(panelFinder, findsNothing);

    final collapsedSize = tester.getSize(surfaceFinder);
    expect(collapsedSize.height, 34.0);
    expect(collapsedSize.width, greaterThanOrEqualTo(108.0));
    expect(collapsedSize.width, lessThan(220.0));

    // 记录外层单一 AetherSurfaceBox 的 Element，确保展开/收起全程不重建替换
    final outerSurfaceBoxFinder = find
        .descendant(
          of: surfaceFinder,
          matching: find.byType(AetherSurfaceBox),
        )
        .first;
    final initialSurfaceElement = tester.element(outerSurfaceBoxFinder);

    // 1. 点击收起态胶囊触发展开形变，校验展开中途尺寸严格位于胶囊与 280xExpandedHeight 之间且无溢出
    await tester.tap(pillFinder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));

    final midExpandSize = tester.getSize(surfaceFinder);
    expect(midExpandSize.width, greaterThan(collapsedSize.width));
    expect(midExpandSize.width, lessThan(280.0));
    expect(midExpandSize.height, greaterThan(34.0));
    expect(tester.element(outerSurfaceBoxFinder), same(initialSurfaceElement));
    expect(tester.takeException(), isNull);

    // 展开完成
    await tester.pumpAndSettle();
    final expandedSize = tester.getSize(surfaceFinder);
    expect(expandedSize.width, 280.0);
    expect(expandedSize.height, greaterThan(midExpandSize.height));
    expect(panelFinder, findsOneWidget);
    expect(pillFinder, findsNothing);
    expect(tester.element(outerSurfaceBoxFinder), same(initialSurfaceElement));
    expect(tester.takeException(), isNull);

    // 2. 点击关闭按钮触发收起形变，校验收起中途尺寸严格位于胶囊与展开面板之间且无溢出
    await tester.tap(find.byKey(const ValueKey('close_todo_floating_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));

    final midCollapseSize = tester.getSize(surfaceFinder);
    expect(midCollapseSize.width, greaterThan(collapsedSize.width));
    expect(midCollapseSize.width, lessThan(280.0));
    expect(midCollapseSize.height, greaterThan(34.0));
    expect(midCollapseSize.height, lessThan(expandedSize.height));
    expect(tester.element(outerSurfaceBoxFinder), same(initialSurfaceElement));
    expect(tester.takeException(), isNull);

    // 收起完成
    await tester.pumpAndSettle();
    final recollapsedSize = tester.getSize(surfaceFinder);
    expect(recollapsedSize.width, closeTo(collapsedSize.width, 0.01));
    expect(recollapsedSize.height, closeTo(34.0, 0.01));
    expect(pillFinder, findsOneWidget);
    expect(panelFinder, findsNothing);
    expect(tester.element(outerSurfaceBoxFinder), same(initialSurfaceElement));
    expect(tester.takeException(), isNull);

    // 3. 展开中途快速按 Ctrl+Shift+T 打断，应从当前进度连续平滑回弹而不跳变
    await tester.tap(pillFinder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final interruptedSize = tester.getSize(surfaceFinder);
    expect(interruptedSize.width, greaterThan(collapsedSize.width));
    expect(interruptedSize.width, lessThan(280.0));
    expect(interruptedSize.height, greaterThan(34.0));
    expect(interruptedSize.height, lessThan(expandedSize.height));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    final reverseStartSize = tester.getSize(surfaceFinder);
    // 反向起始帧紧接当前进度，不瞬间跳到 280 或 34
    expect(reverseStartSize.width, closeTo(interruptedSize.width, 1.0));
    expect(reverseStartSize.height, closeTo(interruptedSize.height, 1.0));

    await tester.pump(const Duration(milliseconds: 80));
    final reverseMidSize = tester.getSize(surfaceFinder);
    expect(reverseMidSize.width, lessThan(interruptedSize.width));
    expect(reverseMidSize.height, lessThan(interruptedSize.height));
    expect(tester.takeException(), isNull);

    await tester.pumpAndSettle();
    expect(tester.getSize(surfaceFinder).height, closeTo(34.0, 0.01));
    expect(pillFinder, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ProjectTodoFloatingSidebar 支持 maxExpandedHeight 与 reduceMotion 即时切换',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final storage = _MemStorage();
    final proj = MindMapProject(
      id: 'proj_todo_direct',
      name: '直测项目',
      rootNodeId: 'root',
      nodes: <String, MindNode>{
        'root': MindNode(
          id: 'root',
          title: '直测项目',
          childrenIds: const ['t1'],
        ),
        't1': MindNode(
          id: 't1',
          parentId: 'root',
          title: '任务项',
          isTask: true,
        ),
      },
    );
    await storage.saveProject(proj);
    await storage.saveIndex(
      ProjectIndex(
        lastActiveProjectId: proj.id,
        projects: <ProjectSummary>[
          ProjectSummary(
            id: proj.id,
            name: proj.name,
            updatedAt: proj.updatedAt,
            nodeCount: proj.nodes.length,
          ),
        ],
      ),
    );
    final controller = MindMapController(
      storage: storage,
      persistAppearance: false,
      enableLocalBridge: false,
    );
    await controller.initialize();
    addTearDown(controller.dispose);

    var expanded = false;
    var reduceMotion = false;
    late StateSetter hostSetState;

    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) {
          hostSetState = setState;
          return MaterialApp(
            home: AetherTheme(
              data: AetherThemeData(
                brightness: Brightness.light,
                reduceMotion: reduceMotion,
              ),
              child: Scaffold(
                body: Stack(
                  children: [
                    Positioned(
                      left: 16,
                      top: 56,
                      child: ProjectTodoFloatingSidebar(
                        controller: controller,
                        expanded: expanded,
                        maxExpandedHeight: 420.0,
                        onToggleExpanded: () =>
                            setState(() => expanded = !expanded),
                        onFocusNode: (_) {},
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    await tester.pumpAndSettle();

    final surfaceFinder =
        find.byKey(const ValueKey('project_todo_floating_surface'));
    final collapsedSize = tester.getSize(surfaceFinder);
    expect(collapsedSize.height, 34.0);

    // 展开到显式 maxExpandedHeight = 420.0
    await tester.tap(find.byKey(const ValueKey('project_todo_floating_pill')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    final midExpand = tester.getSize(surfaceFinder);
    expect(midExpand.width, greaterThan(collapsedSize.width));
    expect(midExpand.width, lessThan(280.0));
    expect(midExpand.height, greaterThan(34.0));
    expect(midExpand.height, lessThan(420.0));
    expect(tester.takeException(), isNull);

    await tester.pumpAndSettle();
    expect(tester.getSize(surfaceFinder), const Size(280.0, 420.0));

    // 收起中途检验
    await tester.tap(find.byKey(const ValueKey('close_todo_floating_btn')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final midCollapse = tester.getSize(surfaceFinder);
    expect(midCollapse.width, greaterThan(collapsedSize.width));
    expect(midCollapse.width, lessThan(280.0));
    expect(midCollapse.height, greaterThan(34.0));
    expect(midCollapse.height, lessThan(420.0));
    expect(tester.takeException(), isNull);

    await tester.pumpAndSettle();
    expect(tester.getSize(surfaceFinder).height, closeTo(34.0, 0.01));

    // 开启 reduceMotion：一帧直接到位，无动画中间态
    hostSetState(() {
      reduceMotion = true;
      expanded = true;
    });
    await tester.pump();
    expect(tester.getSize(surfaceFinder), const Size(280.0, 420.0));

    hostSetState(() => expanded = false);
    await tester.pump();
    expect(tester.getSize(surfaceFinder).height, closeTo(34.0, 0.01));
    expect(tester.takeException(), isNull);
  });
}
