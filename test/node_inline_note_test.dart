import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/canvas/markdown_node_content.dart';
import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/canvas/tree_layout_engine.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/node_inspector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> _projects = <String, MindMapProject>{};

  @override
  Future<void> deleteNodeChat(String chatKey) async {}

  @override
  Future<void> deleteProject(String projectId) async =>
      _projects.remove(projectId);

  @override
  Future<void> deleteProjectChats(
    String projectId,
    Iterable<String> nodeIds,
  ) async {}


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
      _projects[projectId];

  @override
  Future<void> saveIndex(ProjectIndex index) async => _index = index;

  @override
  Future<void> saveNodeChat(NodeChatHistory history) async {}

  @override
  Future<void> saveProject(MindMapProject project) async =>
      _projects[project.id] = project;
}

MindMapProject _buildProjectWithMarkdownNote(String markdownNote) {
  final root = MindNode(
    id: 'root',
    title: '产品方案',
    childrenIds: const <String>['n1', 'n2'],
  );
  final n1 = MindNode(
    id: 'n1',
    parentId: 'root',
    title: 'API 设计',
    note: markdownNote,
  );
  final n2 = MindNode(
    id: 'n2',
    parentId: 'root',
    title: '测试计划',
  );
  return MindMapProject(
    id: 'proj_note_test',
    name: '备注展开测试',
    rootNodeId: 'root',
    nodes: <String, MindNode>{
      'root': root,
      'n1': n1,
      'n2': n2,
    },
  );
}

void main() {
  group('节点备注 Markdown 渲染与排版测算', () {
    test('MindNode.isNoteExpanded 稀疏序列化与清空备注时自动收起', () async {
      final collapsed = MindNode(id: 'a', title: '主题', note: '内容');
      expect(collapsed.isNoteExpanded, isFalse);
      expect(collapsed.toJson().containsKey('isNoteExpanded'), isFalse);

      final expanded = collapsed.copyWith(isNoteExpanded: true);
      expect(expanded.toJson()['isNoteExpanded'], isTrue);
      expect(MindNode.fromJson(expanded.toJson()).isNoteExpanded, isTrue);

      final storage = _MemStorage();
      final project = _buildProjectWithMarkdownNote('**重要说明**');
      await storage.saveProject(project);
      await storage.saveIndex(
        ProjectIndex(
          lastActiveProjectId: project.id,
          projects: <ProjectSummary>[
            ProjectSummary(
              id: project.id,
              name: project.name,
              updatedAt: project.updatedAt,
              nodeCount: project.nodes.length,
            ),
          ],
        ),
      );

      final ctrl = MindMapController(
        storage: storage,
        persistAppearance: false,
        enableLocalBridge: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);

      ctrl.toggleNodeNoteExpanded('n1');
      expect(ctrl.activeProject!.nodes['n1']!.isNoteExpanded, isTrue);

      // 清空备注文本时自动重置展开态
      ctrl.updateNodeDetails(nodeId: 'n1', note: '   ', dueDate: null);
      expect(ctrl.activeProject!.nodes['n1']!.isNoteExpanded, isFalse);
    });

    test('Markdown 解析支持多级标题、分隔线、缩进子列表与任务项', () {
      const md = '''
#### 接口契约
- 第一项
  - 子项 **加粗**
- [x] 已完成条目
---
> 引用说明 `POST /api`
''';
      final blocks = parseNodeMarkdown(md);
      expect(blocks.map((b) => b.type).toList(), <MdBlockType>[
        MdBlockType.heading,
        MdBlockType.bullet,
        MdBlockType.bullet,
        MdBlockType.task,
        MdBlockType.divider,
        MdBlockType.quote,
      ]);
      expect(blocks[0].level, 4);
      expect(blocks[1].level, 0);
      expect(blocks[2].level, 1);
      expect(blocks[3].checked, isTrue);
    });

    test('TreeLayoutEngine 展开 Markdown 备注时自动扩增节点尺寸且相邻节点零重叠', () {
      const engine = TreeLayoutEngine();
      const longMd = '''
## 评审要点
- **兼容性**：支持桌面端与移动端
- `GET /auth/github/health` 返回 200
---
> 如遇异常需打印诊断日志
''';
      final collapsedProject = _buildProjectWithMarkdownNote(longMd);
      final expandedProject = collapsedProject.copyWith(
        nodes: <String, MindNode>{
          ...collapsedProject.nodes,
          'n1': collapsedProject.nodes['n1']!.copyWith(isNoteExpanded: true),
        },
      );

      final collapsedLayout = engine.compute(collapsedProject);
      final expandedLayout = engine.compute(expandedProject);

      final r1Before = collapsedLayout.nodeRects['n1']!;
      final r1After = expandedLayout.nodeRects['n1']!;
      final r2After = expandedLayout.nodeRects['n2']!;

      expect(r1After.height, greaterThan(r1Before.height + 60.0));
      expect(r1After.width, greaterThanOrEqualTo(kNodeInlineNoteMinExpandedWidth));
      expect(r1After.overlaps(r2After), isFalse);

      // 超长备注高度受 kNodeInlineNoteMaxHeight 封顶保护
      final hugeNote = List<String>.generate(40, (i) => '- 第 ${i + 1} 条超长备注').join('\n');
      final hugeBox = measureNodeInlineNoteBox(
        hugeNote,
        maxContainerWidth: 280,
      );
      expect(
        hugeBox.height,
        lessThanOrEqualTo(
          kNodeInlineNoteTopGap +
              kNodeInlineNoteMaxHeight +
              kNodeInlineNotePadV * 2 +
              kNodeInlineNoteBorderChrome +
              1.0,
        ),
      );
    });
  });

  group('画布节点备注按钮交互与 Markdown 渲染组件测试', () {
    testWidgets('点击节点备注图标按钮在节点内展开并按 Markdown 渲染，再次点击收起且不误触编辑',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const mdNote = '''
## 架构说明
- **核心目标**：点击即展开
- 接口 `POST /sync`
---
> 引用提示文本
''';
      final storage = _MemStorage();
      final project = _buildProjectWithMarkdownNote(mdNote);
      await storage.saveProject(project);
      await storage.saveIndex(
        ProjectIndex(
          lastActiveProjectId: project.id,
          projects: <ProjectSummary>[
            ProjectSummary(
              id: project.id,
              name: project.name,
              updatedAt: project.updatedAt,
              nodeCount: project.nodes.length,
            ),
          ],
        ),
      );

      final ctrl = MindMapController(
        storage: storage,
        persistAppearance: false,
        enableLocalBridge: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);

      final viewportController = CanvasViewportController();
      final aether = AppTheme.aetherData(brightness: Brightness.light);
      final material = AppTheme.enhanceMaterialTheme(aether.toThemeData());

      await tester.pumpWidget(
        MaterialApp(
          theme: material,
          home: AetherTheme(
            data: aether,
            child: AetherOverlayHost(
              child: Scaffold(
                body: MindMapCanvas(
                  controller: ctrl,
                  viewportController: viewportController,
                  onEditNote: (_) {},
                  onEditStyle: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final toggleFinder = find.byKey(const ValueKey('node_note_toggle_n1'));
      final noteBoxFinder = find.byKey(const ValueKey('node_inline_note_n1'));

      // 初始状态：备注图标按钮存在，内联备注容器未展开；无备注节点 n2 不显示按钮
      expect(toggleFinder, findsOneWidget);
      expect(noteBoxFinder, findsNothing);
      expect(find.byKey(const ValueKey('node_note_toggle_n2')), findsNothing);

      // 第一次点击：在节点内展开 Markdown 备注，不进入编辑态
      await tester.tap(toggleFinder);
      await tester.pumpAndSettle();

      expect(ctrl.activeProject!.nodes['n1']!.isNoteExpanded, isTrue);
      expect(ctrl.editingNodeId, isNull);
      expect(noteBoxFinder, findsOneWidget);

      // 验证节点内嵌了 MarkdownNodeContent 且按 Markdown 语法渲染（而非原文 ** / ##）
      final mdFinder = find.descendant(
        of: noteBoxFinder,
        matching: find.byType(MarkdownNodeContent),
      );
      expect(mdFinder, findsOneWidget);
      expect(
        find.descendant(
          of: noteBoxFinder,
          matching: find.textContaining('架构说明', findRichText: true),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: noteBoxFinder,
          matching: find.textContaining('核心目标', findRichText: true),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: noteBoxFinder,
          matching: find.textContaining('POST /sync', findRichText: true),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: noteBoxFinder,
          matching: find.textContaining('引用提示文本', findRichText: true),
        ),
        findsOneWidget,
      );
      // 确认原始 Markdown 标记符号（## / **）已被解析剥离而非原文显示
      expect(
        find.descendant(
          of: noteBoxFinder,
          matching: find.textContaining('**核心目标**', findRichText: true),
        ),
        findsNothing,
      );

      // 再次点击：平滑收起备注，依然不触发双击重命名编辑
      await tester.tap(toggleFinder);
      await tester.pumpAndSettle();

      expect(ctrl.activeProject!.nodes['n1']!.isNoteExpanded, isFalse);
      expect(ctrl.editingNodeId, isNull);
      expect(noteBoxFinder, findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('上下文备注编辑/预览模式持久化与恢复测试', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    testWidgets('切换节点、切换检查器页签及重启控制器后仍记住并恢复上次选择的模式',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final storage = _MemStorage();
      final project = MindMapProject(
        id: 'proj_note_mode',
        name: '模式记忆测试',
        rootNodeId: 'root',
        nodes: <String, MindNode>{
          'root': MindNode(
            id: 'root',
            title: '通信协议',
            childrenIds: const <String>['n1', 'n2'],
          ),
          'n1': MindNode(
            id: 'n1',
            parentId: 'root',
            title: '节点一',
            note: '''
## 指令清单
- `KeyboardMouseControl`（**75Hz 上行**）
- 标识符 `cmd_id` 保持下划线

| 指令 | 编号 |
|:---|:---:|
| `CustomControl` | `0x0311` |
''',
          ),
          'n2': MindNode(
            id: 'n2',
            parentId: 'root',
            title: '节点二',
            note: '**第二个节点** 的 `CustomByteBlock` 说明',
          ),
        },
      );
      await storage.saveProject(project);
      await storage.saveIndex(
        ProjectIndex(
          lastActiveProjectId: project.id,
          projects: <ProjectSummary>[
            ProjectSummary(
              id: project.id,
              name: project.name,
              updatedAt: project.updatedAt,
              nodeCount: project.nodes.length,
            ),
          ],
        ),
      );

      final ctrl = MindMapController(
        storage: storage,
        persistAppearance: true,
        enableLocalBridge: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);

      ctrl.selectNode('n1');
      final aether = AppTheme.aetherData(brightness: Brightness.dark);
      var currentTab = 2;
      var focusToken = 0;

      Widget buildInspectorHost(MindMapController c) => MaterialApp(
            theme: AppTheme.enhanceMaterialTheme(aether.toThemeData()),
            home: AetherTheme(
              data: aether,
              child: AetherOverlayHost(
                child: Scaffold(
                  body: StatefulBuilder(
                    builder: (ctx, setState) => ListenableBuilder(
                      listenable: c,
                      builder: (_, _) => NodeInspector(
                        controller: c,
                        tabIndex: currentTab,
                        focusNoteRequestToken: focusToken,
                        onTabChanged: (t) => setState(() => currentTab = t),
                        onClose: () {},
                        onOpenAiSettings: () {},
                        onOpenMcpSettings: () {},
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );

      await tester.pumpWidget(buildInspectorHost(ctrl));
      await tester.pumpAndSettle();

      // 初始为编辑态
      expect(ctrl.inspectorNotePreview, isFalse);
      expect(
        find.byKey(const ValueKey('inspector_note_preview_box')),
        findsNothing,
      );

      // 切换到「预览」
      final segFinder = find.byKey(const ValueKey('inspector_note_mode_segmented'));
      final detailsScroll = find
          .descendant(
            of: find.byType(NodeInspector),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        segFinder,
        240,
        scrollable: detailsScroll,
      );
      await tester.ensureVisible(segFinder);
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: segFinder, matching: find.text('预览')));
      await tester.pumpAndSettle();

      expect(ctrl.inspectorNotePreview, isTrue);
      final previewBox = find.byKey(const ValueKey('inspector_note_preview_box'));
      expect(previewBox, findsOneWidget);
      expect(
        find.descendant(of: previewBox, matching: find.byType(Table)),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: previewBox,
          matching: find.textContaining('KeyboardMouseControl', findRichText: true),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: previewBox,
          matching: find.textContaining('cmd_id', findRichText: true),
        ),
        findsOneWidget,
      );

      // 切换节点 n1 -> n2：保持「预览」不重置！
      ctrl.selectNode('n2');
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('inspector_note_preview_box')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('inspector_note_preview_box')),
          matching: find.textContaining('CustomByteBlock', findRichText: true),
        ),
        findsOneWidget,
      );

      // 切换检视器页签（样式 -> 详情）：保持「预览」不重置
      await tester.tap(find.text('样式'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('详情'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('inspector_note_preview_box')),
        240,
        scrollable: find
            .descendant(
              of: find.byType(NodeInspector),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(
        find.byKey(const ValueKey('inspector_note_preview_box')),
        findsOneWidget,
      );

      // 触发聚焦备注（模拟 Ctrl+Alt+M）：临时进入编辑且不篡改持久化偏好
      focusToken++;
      await tester.pumpWidget(buildInspectorHost(ctrl));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('inspector_note_preview_box')),
        findsNothing,
      );
      expect(ctrl.inspectorNotePreview, isTrue);

      // 等待防抖落盘完成（> 260ms）
      await tester.pump(const Duration(milliseconds: 400));

      // 模拟重启应用：新控制器应从 SharedPreferences 恢复「预览」模式
      final ctrl2 = MindMapController(
        storage: storage,
        persistAppearance: true,
        enableLocalBridge: false,
      );
      await ctrl2.initialize();
      addTearDown(ctrl2.dispose);
      expect(ctrl2.inspectorNotePreview, isTrue);

      ctrl2.selectNode('n1');
      focusToken = 0;
      await tester.pumpWidget(buildInspectorHost(ctrl2));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        segFinder,
        240,
        scrollable: find
            .descendant(
              of: find.byType(NodeInspector),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(segFinder);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('inspector_note_preview_box')),
        findsOneWidget,
      );

      // 切回「编辑」并验证再次重启恢复为「编辑」
      await tester.tap(find.descendant(of: segFinder, matching: find.text('编辑')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 400));
      expect(ctrl2.inspectorNotePreview, isFalse);

      final ctrl3 = MindMapController(
        storage: storage,
        persistAppearance: true,
        enableLocalBridge: false,
      );
      await ctrl3.initialize();
      addTearDown(ctrl3.dispose);
      expect(ctrl3.inspectorNotePreview, isFalse);
      expect(tester.takeException(), isNull);
    });
  });
}
