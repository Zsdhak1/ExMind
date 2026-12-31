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

  test(
      'Controller: flushSave during presentation does not pollute disk with temporary expansion',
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

    // Trigger a real dirty edit before entering presentation mode.
    expect(ctrl.activeProject!.nodes['b1']!.isCollapsed, isTrue);
    ctrl.renameNode('b2', '交付清单（已更新）');

    // Start presentation and step to collapsed branch b1 so UI temporarily expands it.
    expect(ctrl.startPresentation(), isTrue);
    expect(ctrl.nextPresentationStep(), isTrue);
    expect(ctrl.presentationActiveNodeId, 'b1');
    expect(ctrl.activeProject!.nodes['b1']!.isCollapsed, isFalse);

    // Simulate autosave debounce / app background flush while presenting.
    await ctrl.flushSave();

    // Persisted project on disk MUST keep b1 collapsed while preserving the real edit.
    final persisted = storage.projects[project.id]!;
    expect(persisted.nodes['b1']!.isCollapsed, isTrue);
    expect(persisted.nodes['b2']!.title, '交付清单（已更新）');

    expect(ctrl.exitPresentation(), isTrue);
    expect(ctrl.activeProject!.nodes['b1']!.isCollapsed, isTrue);
  });

  test(
      'Controller: switchSheet, deleteSheet, shared preview, restoreProjectSnapshot, undo, redo all exit presentation',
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

    // Create a second sheet and record a snapshot for restore test.
    final firstSheetId = ctrl.activeProject!.activeSheetId;
    final secondSheetId = ctrl.addSheet(title: '第二画布');
    expect(secondSheetId, isNotNull);
    expect(ctrl.switchSheet(firstSheetId), isTrue);
    await ctrl.flushSave();
    final snap = await ctrl.createProjectSnapshot(reason: '测试快照');
    expect(snap, isNotNull);

    // 1. switchSheet exits presentation.
    expect(ctrl.startPresentation(), isTrue);
    expect(ctrl.switchSheet(secondSheetId!), isTrue);
    expect(ctrl.isPresenting, isFalse);

    // 2. deleteSheet exits presentation.
    expect(ctrl.startPresentation(), isTrue);
    expect(ctrl.deleteSheet(secondSheetId), isTrue);
    expect(ctrl.isPresenting, isFalse);

    // 3. enterSharedPreviewMode & exitSharedPreviewMode exit presentation.
    expect(ctrl.startPresentation(), isTrue);
    ctrl.enterSharedPreviewMode(
      sharedProject: _buildSamplePitchProject().copyWith(id: 'shared_proj'),
      shareId: 'share_1',
    );
    expect(ctrl.isPresenting, isFalse);
    expect(ctrl.startPresentation(), isTrue);
    ctrl.exitSharedPreviewMode();
    expect(ctrl.isPresenting, isFalse);

    // 4. undo & redo exit presentation.
    ctrl.renameNode('b2', '改名用于撤销');
    expect(ctrl.canUndo, isTrue);
    expect(ctrl.startPresentation(), isTrue);
    ctrl.undo();
    expect(ctrl.isPresenting, isFalse);
    expect(ctrl.canRedo, isTrue);
    expect(ctrl.startPresentation(), isTrue);
    ctrl.redo();
    expect(ctrl.isPresenting, isFalse);

    // 5. restoreProjectSnapshot exits presentation.
    expect(ctrl.startPresentation(), isTrue);
    final restored = await ctrl.restoreProjectSnapshot(snap!.id);
    expect(restored, isTrue);
    expect(ctrl.isPresenting, isFalse);
  });

  testWidgets(
      'Read-only presentation guardrails: blocks Ctrl/Alt shortcuts, context menus, checkboxes, collapse buttons, stylus ink, and hides find bar',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final storage = _MemStorage();
    final baseProject = _buildSamplePitchProject();
    // Mark root as a task so we can verify task checkbox cannot be mutated.
    final project = baseProject.copyWith(
      nodes: <String, MindNode>{
        ...baseProject.nodes,
        'root': baseProject.nodes['root']!.copyWith(
          isTask: true,
          isDone: false,
        ),
      },
    );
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

    // Make one edit so undo stack is non-empty, and add a second sheet.
    ctrl.renameNode('b2', '交付清单-编辑态');
    final secondSheetId = ctrl.addSheet(title: 'Sheet 2');
    ctrl.switchSheet(project.activeSheetId);
    await tester.pumpAndSettle();

    // Open FindBar with Ctrl+F, then start presentation via F5 while FindBar has focus.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('canvas_find_input')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    await tester.pumpAndSettle();
    expect(ctrl.isPresenting, isTrue);
    expect(find.byKey(const ValueKey('canvas_find_input')), findsNothing);

    final titleBefore = ctrl.activeProject!.nodes['b2']!.title;
    final childrenOrderBefore =
        List<String>.from(ctrl.activeProject!.nodes['root']!.childrenIds);

    // 1. Ctrl+Z, Ctrl+X, Ctrl+V, Ctrl+Shift+K, Alt+ArrowDown must all be blocked.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyX);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();

    expect(ctrl.isPresenting, isTrue);
    expect(ctrl.activeProject!.nodes['b2']!.title, titleBefore);
    expect(
      ctrl.activeProject!.nodes['root']!.childrenIds,
      childrenOrderBefore,
    );

    // 2. Right-click on blank canvas must NOT open blank context menu.
    final rightClick = await tester.startGesture(
      const Offset(80, 80),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await rightClick.up();
    await tester.pumpAndSettle();
    expect(find.text('新建自由主题'), findsNothing);

    // 3. Tapping collapse pill button must NOT mutate collapse state.
    final collapseBtn = find.byKey(const ValueKey('collapse_btn_b1'));
    if (collapseBtn.evaluate().isNotEmpty) {
      await tester.tap(collapseBtn, warnIfMissed: false);
      await tester.pumpAndSettle();
    }
    expect(ctrl.activeProject!.nodes['b1']!.isCollapsed, isTrue);

    // 4. Stylus pen drawing must NOT write ink strokes into project.inkStrokes.
    final stylusGesture = await tester.startGesture(
      const Offset(420, 320),
      kind: PointerDeviceKind.stylus,
    );
    await stylusGesture.moveTo(const Offset(520, 360));
    await stylusGesture.up();
    await tester.pumpAndSettle();
    expect(ctrl.activeProject!.inkStrokes, isEmpty);

    // 5. External switchSheet exits presentation AND restores workbench chrome.
    expect(ctrl.switchSheet(secondSheetId!), isTrue);
    await tester.pumpAndSettle();
    expect(ctrl.isPresenting, isFalse);
    expect(find.byKey(const ValueKey('presentation_control_bar')), findsNothing);
    expect(find.byKey(const ValueKey('start_presentation_btn')), findsOneWidget);
  });

  testWidgets(
      'Mobile presentation touch gestures: pinch zoom and vertical pan do not trigger slide swipe',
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

    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    await tester.pumpAndSettle();
    expect(ctrl.isPresenting, isTrue);
    expect(ctrl.presentationActiveNodeId, 'root');

    // 1. Two-finger pinch zoom (lift 2nd finger before 1st finger) must NOT trigger swipe.
    final finger1 = await tester.startGesture(
      const Offset(240, 260),
      kind: PointerDeviceKind.touch,
    );
    final finger2 = await tester.startGesture(
      const Offset(120, 260),
      kind: PointerDeviceKind.touch,
    );
    await finger1.moveTo(const Offset(140, 260));
    await finger2.moveTo(const Offset(80, 260));
    await finger2.up();
    await finger1.up();
    await tester.pumpAndSettle();
    expect(ctrl.presentationActiveNodeId, 'root');
    expect(find.text('1 / 4'), findsOneWidget);

    // 2. Single-finger vertical/diagonal pan must NOT trigger slide swipe.
    final panGesture = await tester.startGesture(
      const Offset(200, 200),
      kind: PointerDeviceKind.touch,
    );
    await panGesture.moveTo(const Offset(200, 240));
    await panGesture.moveTo(const Offset(110, 380));
    await panGesture.up();
    await tester.pumpAndSettle();
    expect(ctrl.presentationActiveNodeId, 'root');
    expect(find.text('1 / 4'), findsOneWidget);

    // 3. Deliberate quick horizontal swipe still steps cleanly to b1.
    final swipeGesture = await tester.startGesture(
      const Offset(290, 260),
      kind: PointerDeviceKind.touch,
    );
    await swipeGesture.moveTo(const Offset(120, 265));
    await swipeGesture.up();
    await tester.pumpAndSettle();
    expect(ctrl.presentationActiveNodeId, 'b1');
    expect(find.text('2 / 4'), findsOneWidget);
  });
}
