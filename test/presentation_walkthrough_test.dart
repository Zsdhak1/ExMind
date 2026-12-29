import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/canvas/presentation_laser_overlay.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:flutter/gestures.dart';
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

MindMapProject _buildSamplePitchProject() {
  final now = DateTime.utc(2026, 12, 1);
  return MindMapProject(
    id: 'proj_pitch',
    name: 'Q4 产品路线图演讲',
    rootNodeId: 'root',
    createdAt: now,
    updatedAt: now,
    nodes: <String, MindNode>{
      'root': MindNode(
        id: 'root',
        title: 'Q4 核心发布计划',
        note: '开场：介绍本季度三大战略支柱与预期指标。',
        childrenIds: const <String>['b1', 'b2'],
        createdAt: now,
        updatedAt: now,
      ),
      'b1': MindNode(
        id: 'b1',
        parentId: 'root',
        title: '核心增长指标',
        kind: NodeKind.metric,
        payload: NodePayload(
          metricValue: '128%',
          metricUnit: 'YoY',
          metricTarget: '100%',
          metricProgress: 0.85,
        ),
        note: '重点强调留存率提升与企业席位增长。',
        isCollapsed: true,
        childrenIds: const <String>['b1_1'],
        createdAt: now,
        updatedAt: now,
      ),
      'b1_1': MindNode(
        id: 'b1_1',
        parentId: 'b1',
        title: '关键提示',
        kind: NodeKind.callout,
        payload: NodePayload(
          calloutTone: 'tip',
        ),
        note: '提醒与会者关注灰度放量节奏。',
        createdAt: now,
        updatedAt: now,
      ),
      'b2': MindNode(
        id: 'b2',
        parentId: 'root',
        title: '交付清单',
        kind: NodeKind.checklist,
        payload: NodePayload(
          checklistItems: const <NodeChecklistItem>[
            NodeChecklistItem(id: 'c1', text: '性能基准达标', isDone: true),
            NodeChecklistItem(id: 'c2', text: '移动端触控适配', isDone: false),
          ],
        ),
        note: '收尾：同步待办责任人与截止日期。',
        createdAt: now,
        updatedAt: now,
      ),
    },
  );
}

void main() {
  test('Controller: DFS order, custom reorder/skip, collapse restore, zero undo mutation',
      () async {
    final storage = _MemStorage();
    final project = _buildSamplePitchProject();
    storage.projects[project.id] = project;
    await storage.saveIndex(
      ProjectIndex(
        projects: <ProjectSummary>[
          ProjectSummary(
            id: project.id,
            name: project.name,
            updatedAt: project.updatedAt,
            nodeCount: project.nodes.length,
          ),
        ],
        lastActiveProjectId: project.id,
      ),
    );

    final ctrl = MindMapController(
      storage: storage,
      persistAppearance: false,
      enableLocalBridge: false,
    );
    await ctrl.initialize();
    addTearDown(ctrl.dispose);

    // Pre-existing state: b1 is collapsed, focus branch mode off, drill down on b2.
    expect(ctrl.activeProject!.nodes['b1']!.isCollapsed, isTrue);
    ctrl.enterDrillDown('b2');
    expect(ctrl.drillDownRootId, 'b2');
    final undoBefore = ctrl.canUndo;
    final inkBefore = ctrl.activeProject!.inkStrokes.length;

    // 1. Start presentation: default DFS order is [root, b1, b1_1, b2].
    expect(ctrl.startPresentation(), isTrue);
    expect(ctrl.isPresenting, isTrue);
    expect(ctrl.drillDownRootId, isNull);
    expect(
      ctrl.presentationSession.visibleSteps,
      const <String>['root', 'b1', 'b1_1', 'b2'],
    );
    expect(ctrl.presentationActiveNodeId, 'root');

    // 2. Step to collapsed branch b1 -> temporarily expands in memory.
    expect(ctrl.nextPresentationStep(), isTrue);
    expect(ctrl.presentationActiveNodeId, 'b1');
    expect(ctrl.activeProject!.nodes['b1']!.isCollapsed, isFalse);

    // Sibling b2 is NOT in focused set while b1 is active.
    final focusedOnB1 = ctrl.computeFocusedNodeIds();
    expect(focusedOnB1, containsAll(<String>['root', 'b1', 'b1_1']));
    expect(focusedOnB1, isNot(contains('b2')));

    // 3. Reorder & skip steps.
    ctrl.reorderPresentationStep(3, 1); // move b2 to index 1
    expect(
      ctrl.presentationSession.allSteps,
      const <String>['root', 'b2', 'b1', 'b1_1'],
    );
    expect(ctrl.togglePresentationStepSkipped('b1_1'), isTrue);
    expect(
      ctrl.presentationSession.visibleSteps,
      const <String>['root', 'b2', 'b1'],
    );

    // Guard: cannot skip all remaining visible steps.
    expect(ctrl.togglePresentationStepSkipped('root'), isTrue);
    expect(ctrl.togglePresentationStepSkipped('b2'), isTrue);
    expect(ctrl.togglePresentationStepSkipped('b1'), isFalse);
    expect(ctrl.presentationSession.visibleSteps, const <String>['b1']);

    // Reset restores default DFS order.
    ctrl.resetPresentationOrder();
    expect(
      ctrl.presentationSession.visibleSteps,
      const <String>['root', 'b1', 'b1_1', 'b2'],
    );

    // 4. Exit presentation restores original collapse, drill-down, and focus mode
    // without touching undo stack or persisted ink strokes.
    expect(ctrl.exitPresentation(), isTrue);
    expect(ctrl.isPresenting, isFalse);
    expect(ctrl.activeProject!.nodes['b1']!.isCollapsed, isTrue);
    expect(ctrl.drillDownRootId, 'b2');
    expect(ctrl.isFocusBranchMode, isFalse);
    expect(ctrl.canUndo, undoBefore);
    expect(ctrl.activeProject!.inkStrokes.length, inkBefore);
  });

  testWidgets(
      'WorkbenchPage: enter presentation, keyboard navigation, speaker notes, laser ink, and Esc exit',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final storage = _MemStorage();
    final project = _buildSamplePitchProject();
    storage.projects[project.id] = project;
    await storage.saveIndex(
      ProjectIndex(
        projects: <ProjectSummary>[
          ProjectSummary(
            id: project.id,
            name: project.name,
            updatedAt: project.updatedAt,
            nodeCount: project.nodes.length,
          ),
        ],
        lastActiveProjectId: project.id,
      ),
    );

    await tester.pumpWidget(ExMindApp(storage: storage));
    await tester.pumpAndSettle();

    final canvas = tester.widget<MindMapCanvas>(find.byType(MindMapCanvas));
    final ctrl = canvas.controller;
    final viewport = canvas.viewportController;
    final cameraBefore = viewport.captureCameraTransform();

    // Enter presentation mode via top-bar Play button.
    expect(find.byKey(const ValueKey('start_presentation_btn')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('start_presentation_btn')));
    await tester.pumpAndSettle();

    expect(ctrl.isPresenting, isTrue);
    expect(find.byKey(const ValueKey('presentation_control_bar')), findsOneWidget);
    expect(find.byKey(const ValueKey('start_presentation_btn')), findsNothing);
    expect(find.text('1 / 4'), findsOneWidget);

    // Toggle speaker notes with 'N' and verify root note renders.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('presentation_speaker_notes_drawer')),
      findsOneWidget,
    );
    expect(find.textContaining('开场：介绍本季度三大战略支柱'), findsOneWidget);

    // Step forward with Space -> moves to b1 (2 / 4) and updates notes live.
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(find.text('2 / 4'), findsOneWidget);
    expect(ctrl.presentationActiveNodeId, 'b1');
    expect(find.textContaining('重点强调留存率提升'), findsOneWidget);

    // Step forward with ArrowRight -> moves to b1_1 (3 / 4).
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.text('3 / 4'), findsOneWidget);
    expect(ctrl.presentationActiveNodeId, 'b1_1');

    // Step backward with ArrowLeft -> back to b1 (2 / 4).
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(find.text('2 / 4'), findsOneWidget);

    // Jump to End -> moves to b2 (4 / 4), then Home -> root (1 / 4).
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    expect(find.text('4 / 4'), findsOneWidget);
    expect(ctrl.presentationActiveNodeId, 'b2');

    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await tester.pumpAndSettle();
    expect(find.text('1 / 4'), findsOneWidget);
    expect(ctrl.presentationActiveNodeId, 'root');

    // Toggle laser pointer with 'L' and draw ephemeral stroke without modifying project.inkStrokes.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('presentation_laser_overlay')), findsOneWidget);

    final laserWidget = tester.widget<PresentationLaserOverlay>(
      find.byType(PresentationLaserOverlay),
    );
    final gesture = await tester.startGesture(const Offset(500, 420));
    await gesture.moveTo(const Offset(620, 460));
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 40));

    expect(laserWidget.controller.strokes, isNotEmpty);
    expect(ctrl.activeProject!.inkStrokes, isEmpty);

    // Stepping forward automatically clears ephemeral laser ink.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(laserWidget.controller.strokes, isEmpty);

    // Pressing Esc exits presentation mode cleanly and restores toolbars & collapse state.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(ctrl.isPresenting, isFalse);
    expect(find.byKey(const ValueKey('presentation_control_bar')), findsNothing);
    expect(find.byKey(const ValueKey('start_presentation_btn')), findsOneWidget);
    expect(ctrl.activeProject!.nodes['b1']!.isCollapsed, isTrue);

    final cameraAfter = viewport.captureCameraTransform();
    expect(cameraAfter, isNotNull);
    if (cameraBefore != null && cameraAfter != null) {
      expect((cameraAfter.scale - cameraBefore.scale).abs(), lessThan(0.05));
    }
  });

  testWidgets(
      'Mobile viewport (360dp) and reduced motion: no overflow and touch swipe stepping works',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final storage = _MemStorage();
    final project = _buildSamplePitchProject();
    storage.projects[project.id] = project;
    await storage.saveIndex(
      ProjectIndex(
        projects: <ProjectSummary>[
          ProjectSummary(
            id: project.id,
            name: project.name,
            updatedAt: project.updatedAt,
            nodeCount: project.nodes.length,
          ),
        ],
        lastActiveProjectId: project.id,
      ),
    );

    await tester.pumpWidget(ExMindApp(storage: storage));
    await tester.pumpAndSettle();

    final ctrl =
        tester.widget<MindMapCanvas>(find.byType(MindMapCanvas)).controller;
    ctrl.setTactileMotionEnabled(false);

    // Start presentation via F5.
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    await tester.pumpAndSettle();
    expect(ctrl.isPresenting, isTrue);
    expect(find.byKey(const ValueKey('presentation_control_bar')), findsOneWidget);

    // Open speaker notes and sequence drawer on 360dp screen — verify no RenderFlex overflow.
    await tester.tap(find.byKey(const ValueKey('presentation_notes_btn')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('presentation_speaker_notes_drawer')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('close_speaker_notes_btn')));
    await tester.pumpAndSettle();

    // Touch horizontal swipe left steps forward to 2 / 4.
    final touch = await tester.startGesture(
      const Offset(290, 260),
      kind: PointerDeviceKind.touch,
    );
    await touch.moveTo(const Offset(120, 265));
    await touch.up();
    await tester.pumpAndSettle();
    expect(ctrl.presentationActiveNodeId, 'b1');
    expect(find.text('2 / 4'), findsOneWidget);

    // Touch horizontal swipe right steps backward to 1 / 4.
    final touchBack = await tester.startGesture(
      const Offset(100, 260),
      kind: PointerDeviceKind.touch,
    );
    await touchBack.moveTo(const Offset(270, 265));
    await touchBack.up();
    await tester.pumpAndSettle();
    expect(ctrl.presentationActiveNodeId, 'root');
    expect(find.text('1 / 4'), findsOneWidget);

    // Exit cleanly via Exit button.
    await tester.tap(find.byKey(const ValueKey('presentation_exit_btn')));
    await tester.pumpAndSettle();
    expect(ctrl.isPresenting, isFalse);
  });
}
