import 'dart:convert';
import 'dart:io';

import 'package:aether_ui/aether_ui.dart';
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
import 'package:exmind/ui/floating_pdf_pip_window.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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

final Uint8List _samplePng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==',
);

void main() {
  testWidgets(
    'Single-pointer relationship reconnection, anchor selection, and curve controls work without dragging',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(ExMindApp(storage: _MemStorage()));
      await tester.pumpAndSettle();

      final ctrl = tester
          .widget<MindMapCanvas>(find.byType(MindMapCanvas))
          .controller;
      final rootId = ctrl.activeProject!.rootNodeId;
      final nodeA = ctrl.addChildNode(rootId)!;
      ctrl.renameNode(nodeA, '源节点A');
      final nodeB = ctrl.addRichNode(
        floatingRelativeToRoot: const Offset(280, -180),
        kind: NodeKind.topic,
        title: '目标节点B',
        payload: NodePayload(),
      )!;
      final nodeC = ctrl.addRichNode(
        floatingRelativeToRoot: const Offset(280, 180),
        kind: NodeKind.topic,
        title: '目标节点C',
        payload: NodePayload(),
      )!;
      ctrl.stopEditing();
      final relId = ctrl.addRelationship(nodeA, nodeB, label: '关联')!;
      await tester.pumpAndSettle();

      // 1. Relationship start handle: >= 24x24px, semantic label, anchor side via AetherMenu
      final startHandle = find.byKey(ValueKey('rel_start_handle_$relId'));
      final endHandle = find.byKey(ValueKey('rel_end_handle_$relId'));
      expect(startHandle, findsOneWidget);
      expect(endHandle, findsOneWidget);
      expect(tester.getSize(startHandle).width, greaterThanOrEqualTo(24));
      expect(tester.getSize(startHandle).height, greaterThanOrEqualTo(24));
      expect(tester.getSize(endHandle).width, greaterThanOrEqualTo(24));
      expect(tester.getSize(endHandle).height, greaterThanOrEqualTo(24));

      await tester.tap(startHandle);
      await tester.pumpAndSettle();
      expect(find.text('起点接入方向'), findsOneWidget);
      await tester.tap(find.text('顶部'));
      await tester.pumpAndSettle();
      expect(
        ctrl.activeProject!.relationships
            .firstWhere((r) => r.id == relId)
            .sourceAnchor,
        const Offset(0.0, -1.0),
      );

      // 2. Relationship end handle: anchor side + click-to-target reconnect + Cancel + Escape + Complete
      await tester.tap(endHandle);
      await tester.pumpAndSettle();
      await tester.tap(find.text('左侧'));
      await tester.pumpAndSettle();
      expect(
        ctrl.activeProject!.relationships
            .firstWhere((r) => r.id == relId)
            .targetAnchor,
        const Offset(-1.0, 0.0),
      );

      // Enter reconnect mode -> cancel via Cancel button
      await tester.tap(endHandle);
      await tester.pumpAndSettle();
      await tester.tap(find.text('选择目标节点...'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('reconnect_relationship_banner')),
        findsOneWidget,
      );
      final cancelReconnectBtn = find.byKey(
        const ValueKey('cancel_reconnect_relationship_btn'),
      );
      expect(
        tester.getSize(cancelReconnectBtn).height,
        greaterThanOrEqualTo(24),
      );
      await tester.tap(cancelReconnectBtn);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('reconnect_relationship_banner')),
        findsNothing,
      );
      expect(
        ctrl.activeProject!.relationships
            .firstWhere((r) => r.id == relId)
            .targetNodeId,
        nodeB,
      );

      // Enter reconnect mode -> cancel via Escape key
      await tester.tap(endHandle);
      await tester.pumpAndSettle();
      await tester.tap(find.text('选择目标节点...'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('reconnect_relationship_banner')),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('reconnect_relationship_banner')),
        findsNothing,
      );

      // Enter reconnect mode -> tap nodeC to complete reconnection
      await tester.tap(endHandle);
      await tester.pumpAndSettle();
      await tester.tap(find.text('选择目标节点...'));
      await tester.pumpAndSettle();
      final cardC = find
          .ancestor(
            of: find.descendant(
              of: find.byType(MindMapCanvas),
              matching: find.text('目标节点C'),
            ),
            matching: find.byType(NodeCard),
          )
          .first;
      await tester.tap(cardC);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('reconnect_relationship_banner')),
        findsNothing,
      );
      expect(
        ctrl.activeProject!.relationships
            .firstWhere((r) => r.id == relId)
            .targetNodeId,
        nodeC,
      );

      // 3. Relationship curve midpoint handle: directional bend buttons & Reset curve
      final pill = find.byKey(ValueKey('rel_pill_$relId'));
      expect(pill, findsOneWidget);
      await tester.tap(pill);
      await tester.pumpAndSettle();

      final upBtn = find.byKey(const ValueKey('rel_curve_up_btn'));
      final rightBtn = find.byKey(const ValueKey('rel_curve_right_btn'));
      final resetBtn = find.byKey(const ValueKey('rel_curve_reset_btn'));
      expect(upBtn, findsOneWidget);
      expect(rightBtn, findsOneWidget);
      expect(resetBtn, findsOneWidget);
      expect(tester.getSize(upBtn).width, greaterThanOrEqualTo(24));
      expect(tester.getSize(upBtn).height, greaterThanOrEqualTo(24));
      expect(find.bySemanticsLabel('向上弯曲'), findsOneWidget);

      await tester.tap(upBtn);
      await tester.pumpAndSettle();
      await tester.tap(rightBtn);
      await tester.pumpAndSettle();
      expect(
        ctrl.activeProject!.relationships
            .firstWhere((r) => r.id == relId)
            .controlOffset,
        const Offset(24, -24),
      );

      await tester.tap(resetBtn);
      await tester.pumpAndSettle();
      expect(
        ctrl.activeProject!.relationships
            .firstWhere((r) => r.id == relId)
            .controlOffset,
        Offset.zero,
      );
    },
  );

  testWidgets(
    'Single-pointer node & media resize popover and branch reparenting work without dragging',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final tempDir = Directory.systemTemp.createTempSync('exmind_a11y_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final imgFile = File('${tempDir.path}/sample.png')
        ..writeAsBytesSync(_samplePng);

      await tester.pumpWidget(ExMindApp(storage: _MemStorage()));
      await tester.pumpAndSettle();

      final ctrl = tester
          .widget<MindMapCanvas>(find.byType(MindMapCanvas))
          .controller;
      final rootId = ctrl.activeProject!.rootNodeId;
      final branchA = ctrl.addChildNode(rootId)!;
      ctrl.renameNode(branchA, '分支甲');
      final branchB = ctrl.addChildNode(rootId)!;
      ctrl.renameNode(branchB, '分支乙');
      ctrl.stopEditing();
      final imgNodeId = ctrl.addRichNode(
        floatingRelativeToRoot: const Offset(-140, -160),
        kind: NodeKind.image,
        title: '配图.png',
        payload: NodePayload(
          imageLocalPath: imgFile.path,
          imageNaturalWidth: 640,
          imageNaturalHeight: 400,
          displayWidth: 240,
        ),
      )!;
      ctrl.selectNode(branchA);
      await tester.pumpAndSettle();

      // 1. Topic node resize via corner handle single tap
      final cornerHandle = find.byKey(
        const ValueKey('resize_handle_bottomRight'),
      );
      expect(cornerHandle, findsOneWidget);
      expect(tester.getSize(cornerHandle).width, greaterThanOrEqualTo(24));
      expect(tester.getSize(cornerHandle).height, greaterThanOrEqualTo(24));

      await tester.tap(cornerHandle);
      await tester.pump(const Duration(milliseconds: 360));
      await tester.pumpAndSettle();
      expect(find.text('调整节点宽度'), findsOneWidget);

      await tester.tap(find.text('增大宽度 (+24px)'));
      await tester.pumpAndSettle();
      final widthAfterStep =
          ctrl.activeProject!.nodes[branchA]!.style.fixedWidth;
      expect(widthAfterStep, isNotNull);
      // Menu stays open (keepOpen: true) for repeated clicks
      expect(find.text('减小宽度 (-24px)'), findsOneWidget);

      await tester.tap(find.text('宽幅宽度 (420px)'));
      await tester.pumpAndSettle();
      expect(ctrl.activeProject!.nodes[branchA]!.style.fixedWidth, 420.0);

      await tester.tap(cornerHandle);
      await tester.pump(const Duration(milliseconds: 360));
      await tester.pumpAndSettle();
      await tester.tap(find.text('恢复默认宽度'));
      await tester.pumpAndSettle();
      expect(ctrl.activeProject!.nodes[branchA]!.style.fixedWidth, isNull);

      // 2. Proportional media node resize via corner handle single tap
      ctrl.selectNode(imgNodeId);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('resize_handle_bottomRight')));
      await tester.pump(const Duration(milliseconds: 360));
      await tester.pumpAndSettle();
      await tester.tap(find.text('标准宽度 (280px)'));
      await tester.pumpAndSettle();
      expect(
        ctrl.activeProject!.nodes[imgNodeId]!.payload?.displayWidth,
        280.0,
      );

      // 3. Branch reparenting via "移动到..." context menu item + Cancel + Escape + Complete
      Finder cardOf(String text) => find
          .ancestor(
            of: find.descendant(
              of: find.byType(MindMapCanvas),
              matching: find.text(text),
            ),
            matching: find.byType(NodeCard),
          )
          .first;

      Future<void> openMoveModeForBranchA() async {
        await tester.tap(cardOf('分支甲'), buttons: kSecondaryMouseButton);
        await tester.pumpAndSettle();
        await tester.tap(find.text('移动到...'));
        await tester.pumpAndSettle();
      }

      await openMoveModeForBranchA();
      expect(find.byKey(const ValueKey('move_node_banner')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('cancel_move_node_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('move_node_banner')), findsNothing);
      expect(ctrl.activeProject!.nodes[branchA]!.parentId, rootId);

      await openMoveModeForBranchA();
      expect(find.byKey(const ValueKey('move_node_banner')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('move_node_banner')), findsNothing);

      await openMoveModeForBranchA();
      await tester.tap(cardOf('分支乙'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('move_node_banner')), findsNothing);
      expect(ctrl.activeProject!.nodes[branchA]!.parentId, branchB);
    },
  );

  testWidgets(
    'FloatingPdfPipWindow moves, nudges, and resizes via single-pointer AetherMenu',
    (tester) async {
      const viewport = Size(1200, 800);
      await tester.binding.setSurfaceSize(viewport);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final node = MindNode(
        id: 'pdf_1',
        title: 'spec.pdf',
        kind: NodeKind.file,
        payload: NodePayload(pageCount: 5, previewPage: 1),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AetherTheme(
            data: AetherThemeData(),
            child: AetherOverlayHost(
              child: Scaffold(
                body: SizedBox(
                  width: viewport.width,
                  height: viewport.height,
                  child: Stack(
                    children: [
                      FloatingPdfPipWindow(
                        node: node,
                        viewportSize: viewport,
                        pdfStrokes: const <MindInkStroke>[],
                        onChangePage: (_, {pageCount, aspectRatio}) {},
                        onAddStroke: (_) {},
                        onEraseStrokes: (_) {},
                        onCreateNodeFromPage: (_) {},
                        onExpandLightbox: () {},
                        onClose: () {},
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final pip = find.byKey(const ValueKey('floating_pdf_pip_window'));
      final controlsBtn = find.byKey(const ValueKey('pip_window_controls_btn'));
      expect(controlsBtn, findsOneWidget);
      expect(tester.getSize(controlsBtn).width, greaterThanOrEqualTo(24));
      expect(tester.getSize(controlsBtn).height, greaterThanOrEqualTo(24));
      expect(find.bySemanticsLabel('小窗位置与尺寸'), findsOneWidget);

      // Corner snap: top-left
      await tester.tap(controlsBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('移至左上角'));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(pip), const Offset(16, 64));

      // Directional nudge steps (keepOpen: true)
      await tester.tap(controlsBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('右移'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('下移'));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(pip), const Offset(48, 96));

      // Size preset: large (480 x 620)
      await tester.tap(find.text('大号 (480 × 620)'));
      await tester.pumpAndSettle();
      expect(tester.getSize(pip), const Size(480, 620));

      // Size preset: compact (280 x 360) -> collapses controls into title bar
      await tester.tap(controlsBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('紧凑 (280 × 360)'));
      await tester.pumpAndSettle();
      expect(tester.getSize(pip), const Size(280, 360));
      expect(
        find.descendant(
          of: controlsBtn,
          matching: find.byType(AetherIconButton),
        ),
        findsNothing,
      );
      expect(tester.getSize(controlsBtn).width, greaterThanOrEqualTo(24));
      expect(tester.getSize(controlsBtn).height, greaterThanOrEqualTo(24));

      // Tapping the collapsed title-bar trigger still opens the menu to restore Standard
      await tester.tap(controlsBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('标准 (360 × 480)'));
      await tester.pumpAndSettle();
      expect(tester.getSize(pip), const Size(360, 480));
      expect(find.byType(AetherIconButton), findsNWidgets(5));
    },
  );

  testWidgets(
    'FloatingPdfPipWindow collapses controls into title bar on narrow 360dp viewport without squeezing title or blocking drag',
    (tester) async {
      const viewport = Size(360, 640);
      await tester.binding.setSurfaceSize(viewport);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final node = MindNode(
        id: 'pdf_narrow',
        title: 'Accessibility_Report_Long_Name.pdf',
        kind: NodeKind.file,
        payload: NodePayload(pageCount: 12, previewPage: 3),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: AetherTheme(
            data: AetherThemeData(),
            child: AetherOverlayHost(
              child: Scaffold(
                body: SizedBox(
                  width: viewport.width,
                  height: viewport.height,
                  child: Stack(
                    children: [
                      FloatingPdfPipWindow(
                        node: node,
                        viewportSize: viewport,
                        pdfStrokes: const <MindInkStroke>[],
                        onChangePage: (_, {pageCount, aspectRatio}) {},
                        onAddStroke: (_) {},
                        onEraseStrokes: (_) {},
                        onCreateNodeFromPage: (_) {},
                        onExpandLightbox: () {},
                        onClose: () {},
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final pip = find.byKey(const ValueKey('floating_pdf_pip_window'));
      final controlsBtn = find.byKey(const ValueKey('pip_window_controls_btn'));
      final titleFinder = find.text('Accessibility_Report_Long_Name.pdf');

      // Only the 4 core header icon buttons are shown; 5th button is collapsed into title bar.
      expect(find.byType(AetherIconButton), findsNWidgets(4));
      expect(controlsBtn, findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('小窗位置与尺寸')), findsOneWidget);
      expect(tester.getSize(controlsBtn).width, greaterThanOrEqualTo(24));
      expect(tester.getSize(controlsBtn).height, greaterThanOrEqualTo(24));
      expect(tester.getSize(titleFinder).width, greaterThanOrEqualTo(40));

      // Header pan-drag still moves the PiP window cleanly.
      final beforeDrag = tester.getTopLeft(pip);
      final headerDragStart = tester.getCenter(controlsBtn);
      await tester.dragFrom(headerDragStart, const Offset(-40, 0));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(pip).dx, lessThan(beforeDrag.dx - 10));

      // Single tap on the title-bar trigger opens the single-pointer AetherMenu.
      await tester.tap(controlsBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('移至左上角'));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(pip), const Offset(16, 64));
    },
  );

  testWidgets(
    'Pick modes are mutually exclusive and stale relationship/move IDs clear without trapping node taps',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(ExMindApp(storage: _MemStorage()));
      await tester.pumpAndSettle();

      final ctrl = tester
          .widget<MindMapCanvas>(find.byType(MindMapCanvas))
          .controller;
      final rootId = ctrl.activeProject!.rootNodeId;
      final branchA = ctrl.addChildNode(rootId, startEdit: false)!;
      ctrl.renameNode(branchA, '移动源A');
      final branchB = ctrl.addChildNode(rootId, startEdit: false)!;
      ctrl.renameNode(branchB, '普通目标B');
      final branchC = ctrl.addRichNode(
        floatingRelativeToRoot: const Offset(280, -160),
        kind: NodeKind.topic,
        title: '联系节点C',
        payload: NodePayload(),
      )!;
      ctrl.stopEditing();
      final relId = ctrl.addRelationship(branchA, branchC, label: '关联')!;
      await tester.pumpAndSettle();
      final viewportCtrl = tester
          .widget<MindMapCanvas>(find.byType(MindMapCanvas))
          .viewportController;
      viewportCtrl.centerOnNode(branchA);
      await tester.pumpAndSettle();

      Finder cardOf(String text) => find
          .ancestor(
            of: find.descendant(
              of: find.byType(MindMapCanvas),
              matching: find.text(text),
            ),
            matching: find.byType(NodeCard),
          )
          .first;

      // (a) Enter move-node mode, then trigger add-relationship via Ctrl+Shift+R:
      // move mode clears and only the relationship banner is rendered.
      ctrl.clearSelection();
      await tester.pumpAndSettle();
      await tester.tap(cardOf('移动源A'), buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('移动到...'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('move_node_banner')), findsOneWidget);

      ctrl.selectNode(branchA);
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('move_node_banner')), findsNothing);
      expect(
        find.byKey(const ValueKey('relationship_pick_banner')),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      // (b1) Delete reconnecting relationship while reconnect mode is active:
      // banner clears and tapping another node restores normal selection.
      viewportCtrl.centerOnNode(branchC);
      await tester.pumpAndSettle();
      final endHandle = find.byKey(ValueKey('rel_end_handle_$relId'));
      await tester.tap(endHandle);
      await tester.pumpAndSettle();
      await tester.tap(find.text('选择目标节点...'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('reconnect_relationship_banner')),
        findsOneWidget,
      );
      ctrl.deleteRelationship(relId);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('reconnect_relationship_banner')),
        findsNothing,
      );
      ctrl.clearSelection();
      viewportCtrl.centerOnNode(branchB);
      await tester.pumpAndSettle();
      await tester.tap(cardOf('普通目标B'));
      await tester.pumpAndSettle();
      expect(ctrl.selectedNodeId, branchB);

      // (b2) Delete moving node while move mode is active:
      // banner clears and tapping another node restores normal selection.
      viewportCtrl.centerOnNode(branchA);
      await tester.pumpAndSettle();
      await tester.tap(cardOf('移动源A'), buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('移动到...'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('move_node_banner')), findsOneWidget);
      ctrl.deleteNode(branchA);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('move_node_banner')), findsNothing);
      ctrl.clearSelection();
      viewportCtrl.centerOnNode(branchB);
      await tester.pumpAndSettle();
      await tester.tap(cardOf('普通目标B'));
      await tester.pumpAndSettle();
      expect(ctrl.selectedNodeId, branchB);
    },
  );

  testWidgets(
    'Escape closes Find Bar before cancelling underlying move or reconnect pick mode in WorkbenchPage',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(ExMindApp(storage: _MemStorage()));
      await tester.pumpAndSettle();

      final ctrl = tester
          .widget<MindMapCanvas>(find.byType(MindMapCanvas))
          .controller;
      final rootId = ctrl.activeProject!.rootNodeId;
      final branchA = ctrl.addChildNode(rootId, startEdit: false)!;
      ctrl.renameNode(branchA, '顶层节点A');
      final branchB = ctrl.addRichNode(
        floatingRelativeToRoot: const Offset(280, -140),
        kind: NodeKind.topic,
        title: '顶层节点B',
        payload: NodePayload(),
      )!;
      ctrl.stopEditing();
      final relId = ctrl.addRelationship(branchA, branchB, label: '连接')!;
      await tester.pumpAndSettle();

      Finder cardOf(String text) => find
          .ancestor(
            of: find.descendant(
              of: find.byType(MindMapCanvas),
              matching: find.text(text),
            ),
            matching: find.byType(NodeCard),
          )
          .first;

      Future<void> openFindBar() async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
      }

      // Move mode + Find Bar
      await tester.tap(cardOf('顶层节点A'), buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('移动到...'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('move_node_banner')), findsOneWidget);

      await openFindBar();
      expect(find.byKey(const ValueKey('canvas_find_bar')), findsOneWidget);
      expect(find.byKey(const ValueKey('move_node_banner')), findsOneWidget);

      // First Escape closes only the Find Bar.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('canvas_find_bar')), findsNothing);
      expect(find.byKey(const ValueKey('move_node_banner')), findsOneWidget);

      // Second Escape cancels move mode.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('move_node_banner')), findsNothing);

      // Reconnect mode + Find Bar
      await tester.tap(find.byKey(ValueKey('rel_end_handle_$relId')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('选择目标节点...'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('reconnect_relationship_banner')),
        findsOneWidget,
      );

      await openFindBar();
      expect(find.byKey(const ValueKey('canvas_find_bar')), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('canvas_find_bar')), findsNothing);
      expect(
        find.byKey(const ValueKey('reconnect_relationship_banner')),
        findsOneWidget,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('reconnect_relationship_banner')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'Pick-mode banners render with zero overflow at 360dp width and 2.0x text scale',
    (tester) async {
      const viewport = Size(360, 740);
      await tester.binding.setSurfaceSize(viewport);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final ctrl = MindMapController(
        storage: _MemStorage(),
        persistAppearance: false,
        enableLocalBridge: false,
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();
      final rootId = ctrl.activeProject!.rootNodeId;
      final branchA = ctrl.addChildNode(rootId, startEdit: false)!;
      final floating = ctrl.addRichNode(
        floatingRelativeToRoot: const Offset(200, -100),
        kind: NodeKind.topic,
        title: '自由节点',
        payload: NodePayload(),
      )!;
      ctrl.stopEditing();

      final viewportCtrl = CanvasViewportController();
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: viewport,
              textScaler: TextScaler.linear(2.0),
            ),
            child: AetherTheme(
              data: AetherThemeData(reduceMotion: true),
              child: AetherOverlayHost(
                child: Scaffold(
                  body: MindMapCanvas(
                    controller: ctrl,
                    viewportController: viewportCtrl,
                    hideFloatingQuickBars: true,
                    onEditNote: (_) {},
                    onEditStyle: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Longest banner: relationship pick mode
      expect(viewportCtrl.startAddRelationship(branchA), isTrue);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('relationship_pick_banner')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      expect(viewportCtrl.cancelAddRelationship(), isTrue);
      await tester.pumpAndSettle();

      // Connect-to-parent banner
      expect(viewportCtrl.startConnectToParent(floating), isTrue);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('connect_parent_banner')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
