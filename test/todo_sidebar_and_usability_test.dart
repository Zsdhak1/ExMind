import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/canvas/node_card.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_finders.dart';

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
}
