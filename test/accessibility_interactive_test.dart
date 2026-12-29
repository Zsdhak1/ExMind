import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/inspector_details_tab.dart';
import 'package:exmind/ui/left_global_sidebar.dart';
import 'package:exmind/ui/node_inspector.dart';
import 'package:exmind/ui/settings_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _TestStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> _projects = <String, MindMapProject>{};
  final Map<String, NodeChatHistory> _chats = <String, NodeChatHistory>{};

  void seedProject(MindMapProject project) {
    _projects[project.id] = project;
    _index = ProjectIndex(
      projects: <ProjectSummary>[
        ProjectSummary(
          id: project.id,
          name: project.name,
          nodeCount: project.nodes.length,
          updatedAt: project.updatedAt,
        ),
      ],
      lastActiveProjectId: project.id,
    );
  }

  void seedChat(String projectId, String nodeId, List<ChatMessage> messages) {
    final key = MindMapController.chatStorageKey(projectId, nodeId);
    _chats[key] = NodeChatHistory(
      nodeId: key,
      messages: messages,
      updatedAt: DateTime.now().toUtc(),
    );
  }

  @override
  Future<void> deleteNodeChat(String chatKey) async => _chats.remove(chatKey);

  @override
  Future<void> deleteProject(String projectId) async =>
      _projects.remove(projectId);

  @override
  Future<void> deleteProjectChats(
    String projectId,
    Iterable<String> nodeIds,
  ) async {}

  @override
  Future<String> getStorageDescription() async => '内存测试';

  @override
  Future<ProjectIndex> loadIndex() async => _index;

  @override
  Future<NodeChatHistory?> loadNodeChat(String nodeId) async => _chats[nodeId];

  @override
  Future<MindMapProject?> loadProject(String projectId) async =>
      _projects[projectId];

  @override
  Future<void> saveIndex(ProjectIndex index) async => _index = index;

  @override
  Future<void> saveNodeChat(NodeChatHistory history) async =>
      _chats[history.nodeId] = history;

  @override
  Future<void> saveProject(MindMapProject project) async =>
      _projects[project.id] = project;
}

Widget _wrapAether(Widget child) {
  final themeData = AetherThemeData(reduceMotion: true);
  return MaterialApp(
    theme: themeData.toThemeData(),
    home: AetherTheme(
      data: themeData,
      child: AetherOverlayHost(
        child: Scaffold(body: child),
      ),
    ),
  );
}

void main() {
  testWidgets(
    'LeftGlobalSidebar exposes semantic expanded/checked states and keyboard activation for chevron and task checkbox',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final storage = _TestStorage();
      storage.seedProject(
        MindMapProject(
          id: 'proj_a11y_sidebar',
          name: '大纲无障碍测试',
          rootNodeId: 'root',
          nodes: <String, MindNode>{
            'root': MindNode(
              id: 'root',
              title: '根节点',
              childrenIds: const ['branch_1'],
            ),
            'branch_1': MindNode(
              id: 'branch_1',
              parentId: 'root',
              title: '分支任务',
              isTask: true,
              isDone: false,
              isCollapsed: false,
              childrenIds: const ['leaf_1'],
            ),
            'leaf_1': MindNode(
              id: 'leaf_1',
              parentId: 'branch_1',
              title: '子项',
            ),
          },
        ),
      );
      final controller = MindMapController(
        storage: storage,
        persistAppearance: false,
      );
      addTearDown(controller.dispose);
      await controller.initialize();

      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          _wrapAether(
            SizedBox(
              width: 320,
              height: 700,
              child: ListenableBuilder(
                listenable: controller,
                builder: (context, _) => LeftGlobalSidebar(
                  controller: controller,
                  tabIndex: 0,
                  onTabChanged: (_) {},
                  onClose: () {},
                  onFocusNode: (_) {},
                  onStartEditNode: (_) {},
                  onOpenNodeDetails: (_) {},
                  onJumpBackHarness: (_) {},
                  onOpenMcpSettings: () {},
                  onOpenDeliverablesHub: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Chevron has expanded: true semantics and toggles collapse on Enter.
        final chevronFinder = find.byWidgetPredicate(
          (w) => w is AetherInteractive && w.label == '折叠 分支任务',
        );
        expect(chevronFinder, findsOneWidget);
        expect(
          tester.getSemantics(chevronFinder),
          matchesSemantics(
            label: '折叠 分支任务',
            isButton: true,
            hasExpandedState: true,
            isExpanded: true,
            hasEnabledState: true,
            isEnabled: true,
            isFocusable: true,
            hasTapAction: true,
          ),
        );

        final chevronFocus = Focus.of(
          tester.element(find.descendant(
            of: chevronFinder,
            matching: find.byType(GestureDetector),
          )),
        );
        chevronFocus.requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(controller.activeProject!.nodes['branch_1']!.isCollapsed, isTrue);

        // Task checkbox has checked: false semantics and toggles done on Space.
        final checkboxFinder = find.byWidgetPredicate(
          (w) => w is AetherInteractive && w.checked != null && w.label == '分支任务',
        );
        expect(checkboxFinder, findsOneWidget);
        expect(
          tester.getSemantics(checkboxFinder),
          matchesSemantics(
            label: '分支任务',
            hasCheckedState: true,
            isChecked: false,
            hasEnabledState: true,
            isEnabled: true,
            isFocusable: true,
            hasTapAction: true,
          ),
        );

        final checkboxFocus = Focus.of(
          tester.element(find.descendant(
            of: checkboxFinder,
            matching: find.byType(GestureDetector),
          )),
        );
        checkboxFocus.requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();
        expect(controller.activeProject!.nodes['branch_1']!.isDone, isTrue);
        expect(
          tester.getSemantics(checkboxFinder),
          matchesSemantics(
            label: '分支任务',
            hasCheckedState: true,
            isChecked: true,
            hasEnabledState: true,
            isEnabled: true,
            isFocusable: true,
            isFocused: true,
            hasTapAction: true,
          ),
        );
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'SettingsPage accent color swatches expose selected semantics and activate via keyboard',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final storage = _TestStorage();
      storage.seedProject(
        MindMapProject(
          id: 'proj_a11y_settings',
          name: '设置测试',
          rootNodeId: 'root',
          nodes: <String, MindNode>{
            'root': MindNode(id: 'root', title: '根节点'),
          },
        ),
      );
      final controller = MindMapController(
        storage: storage,
        persistAppearance: false,
      );
      addTearDown(controller.dispose);
      await controller.initialize();

      final targetPreset = AppTheme.accentPresets.last;

      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          _wrapAether(SettingsPage(controller: controller)),
        );
        await tester.pumpAndSettle();

        final swatchFinder = find.byWidgetPredicate(
          (w) => w is AetherInteractive && w.label == targetPreset.name,
        );
        await tester.scrollUntilVisible(
          swatchFinder,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(swatchFinder, findsOneWidget);

        final initialSelected =
            controller.accentSeed.toARGB32() == targetPreset.color.toARGB32();
        expect(
          tester.getSemantics(swatchFinder),
          matchesSemantics(
            label: targetPreset.name,
            isButton: true,
            hasSelectedState: true,
            isSelected: initialSelected,
            hasEnabledState: true,
            isEnabled: true,
            isFocusable: true,
            hasTapAction: true,
          ),
        );

        final swatchFocus = Focus.of(
          tester.element(find.descendant(
            of: swatchFinder,
            matching: find.byType(GestureDetector),
          )),
        );
        swatchFocus.requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();

        expect(
          controller.accentSeed.toARGB32(),
          targetPreset.color.toARGB32(),
        );
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'AI assistant reasoning toggle exposes expanded/toggled semantics and activates via Space',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final storage = _TestStorage();
      storage.seedProject(
        MindMapProject(
          id: 'proj_a11y_ai',
          name: 'AI 测试',
          rootNodeId: 'root',
          nodes: <String, MindNode>{
            'root': MindNode(id: 'root', title: '根节点'),
          },
        ),
      );
      storage.seedChat('proj_a11y_ai', 'root', <ChatMessage>[
        ChatMessage(
          id: 'msg_1',
          role: 'assistant',
          content: '最终回答内容',
          reasoning: '这是一段详细的思考过程文本',
          createdAt: DateTime.utc(2026, 1, 1),
        ),
      ]);
      final controller = MindMapController(
        storage: storage,
        persistAppearance: false,
      );
      addTearDown(controller.dispose);
      await controller.initialize();
      controller.selectNode('root');

      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          _wrapAether(
            SizedBox(
              width: 340,
              height: 760,
              child: ListenableBuilder(
                listenable: controller,
                builder: (context, _) => NodeInspector(
                  controller: controller,
                  tabIndex: 3,
                  onTabChanged: (_) {},
                  onOpenAiSettings: () {},
                  onOpenMcpSettings: () {},
                  onClose: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final reasoningFinder = find.byWidgetPredicate(
          (w) =>
              w is AetherInteractive &&
              (w.label?.startsWith('思考过程') ?? false),
        );
        expect(reasoningFinder, findsOneWidget);
        expect(
          tester.getSemantics(reasoningFinder),
          matchesSemantics(
            label: '思考过程 (13 字)',
            isButton: true,
            hasExpandedState: true,
            isExpanded: false,
            hasToggledState: true,
            isToggled: false,
            hasEnabledState: true,
            isEnabled: true,
            isFocusable: true,
            hasTapAction: true,
          ),
        );

        final reasoningFocus = Focus.of(
          tester.element(find.descendant(
            of: reasoningFinder,
            matching: find.byType(GestureDetector),
          )),
        );
        reasoningFocus.requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pumpAndSettle();

        expect(find.text('这是一段详细的思考过程文本'), findsOneWidget);
        expect(
          tester.getSemantics(reasoningFinder),
          matchesSemantics(
            label: '思考过程 (13 字)',
            isButton: true,
            hasExpandedState: true,
            isExpanded: true,
            hasToggledState: true,
            isToggled: true,
            hasEnabledState: true,
            isEnabled: true,
            isFocusable: true,
            isFocused: true,
            hasTapAction: true,
          ),
        );
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'InspectorDetailsTab Markdown toolbar buttons are focusable and preserve editor TextSelection on keyboard activation',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(420, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final storage = _TestStorage();
      storage.seedProject(
        MindMapProject(
          id: 'proj_a11y_md',
          name: 'Markdown 工具栏测试',
          rootNodeId: 'root',
          nodes: <String, MindNode>{
            'root': MindNode(id: 'root', title: 'Hello World'),
          },
        ),
      );
      final controller = MindMapController(
        storage: storage,
        persistAppearance: false,
      );
      addTearDown(controller.dispose);
      await controller.initialize();

      await tester.pumpWidget(
        _wrapAether(
          SizedBox(
            width: 360,
            height: 760,
            child: InspectorDetailsTab(
              controller: controller,
              node: controller.activeProject!.nodes['root']!,
              onOpenMcpSettings: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      const toolbarLabels = <String>[
        '粗体',
        '斜体',
        '下划线',
        '行内代码',
        '高亮',
        '标题',
        '列表',
        '待办',
        '引用',
      ];
      for (final label in toolbarLabels) {
        final btnFinder = find.byWidgetPredicate(
          (w) => w is AetherIconButton && w.semanticLabel == label,
        );
        expect(btnFinder, findsOneWidget);
        final btn = tester.widget<AetherIconButton>(btnFinder);
        expect(btn.canRequestFocus, isTrue, reason: '$label should be focusable');
      }

      // Select 'World' in the title field.
      final titleFieldFinder = find.byType(EditableText).first;
      final editable = tester.widget<EditableText>(titleFieldFinder);
      await tester.tap(titleFieldFinder);
      await tester.pump();
      editable.controller.selection = const TextSelection(
        baseOffset: 6,
        extentOffset: 11,
      );
      await tester.pump();

      // Move focus to the Bold toolbar button (simulating Tab traversal).
      final boldBtnFinder = find.byWidgetPredicate(
        (w) => w is AetherIconButton && w.semanticLabel == '粗体',
      );
      final boldFocus = Focus.of(
        tester.element(find
            .descendant(
              of: boldBtnFinder,
              matching: find.byType(GestureDetector),
            )
            .last),
      );
      boldFocus.requestFocus();
      await tester.pump();
      expect(boldFocus.hasFocus, isTrue);

      // Trigger Bold via Space key and verify selection was preserved.
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();

      expect(
        controller.activeProject!.nodes['root']!.title,
        'Hello **World**',
      );
    },
  );
}
