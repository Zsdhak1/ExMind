import 'package:exmind/canvas/markdown_node_content.dart';
import 'package:exmind/canvas/tree_layout_engine.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _MemStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> _projects = <String, MindMapProject>{};

  @override
  Future<void> deleteProject(String projectId) async =>
      _projects.remove(projectId);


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
  Future<void> deleteNodeChat(String chatKey) async {}

  @override
  Future<void> deleteProjectChats(
    String projectId,
    Iterable<String> nodeIds,
  ) async {}

  @override
  Future<void> saveProject(MindMapProject project) async =>
      _projects[project.id] = project;
}

void main() {
  Future<MindMapController> createSeededController() async {
    final storage = _MemStorage();
    final ctrl = MindMapController(
      storage: storage,
      persistAppearance: false,
      enableLocalBridge: false,
    );
    await ctrl.initialize();
    return ctrl;
  }

  group('Stage 1 Controller Editing Capabilities', () {
    test('removeNodeKeepingChildren promotes children in-place and is undoable',
        () async {
      final ctrl = await createSeededController();
      addTearDown(ctrl.dispose);

      final rootId = ctrl.activeProject!.rootNodeId;
      final a = ctrl.addChildNode(rootId, startEdit: false)!;
      ctrl.renameNode(a, '分支 A');
      final b = ctrl.addChildNode(rootId, startEdit: false)!;
      ctrl.renameNode(b, '分支 B');
      final c1 = ctrl.addChildNode(a, startEdit: false)!;
      ctrl.renameNode(c1, '子项 A1');
      final c2 = ctrl.addChildNode(a, startEdit: false)!;
      ctrl.renameNode(c2, '子项 A2');
      final gc1 = ctrl.addChildNode(c1, startEdit: false)!;
      ctrl.renameNode(gc1, '孙项 A1-1');

      // Root cannot be removed keeping children
      expect(ctrl.removeNodeKeepingChildren(rootId), isFalse);

      final removed = ctrl.removeNodeKeepingChildren(a);
      expect(removed, isTrue);

      final project = ctrl.activeProject!;
      expect(project.nodes.containsKey(a), isFalse);
      expect(project.nodes[c1]?.parentId, rootId);
      expect(project.nodes[c2]?.parentId, rootId);
      expect(project.nodes[gc1]?.parentId, c1);
      // Children inserted at exact index of A (before B)
      final rootChildren = project.nodes[rootId]!.childrenIds;
      expect(rootChildren.indexOf(c1), lessThan(rootChildren.indexOf(c2)));
      expect(rootChildren.indexOf(c2), lessThan(rootChildren.indexOf(b)));
      expect(ctrl.selectedNodeId, c1);

      // Undo restores A and original parent-child links
      ctrl.undo();
      final restored = ctrl.activeProject!;
      expect(restored.nodes.containsKey(a), isTrue);
      expect(restored.nodes[c1]?.parentId, a);
      expect(restored.nodes[c2]?.parentId, a);
    });

    test('duplicateSelectedNodes deep-clones tree and floating nodes cleanly',
        () async {
      final ctrl = await createSeededController();
      addTearDown(ctrl.dispose);

      final rootId = ctrl.activeProject!.rootNodeId;
      final branch = ctrl.addChildNode(rootId, startEdit: false)!;
      ctrl.renameNode(branch, '核心模块');
      ctrl.updateNodeDetails(nodeId: branch, note: '保留备注', dueDate: null);
      final leaf = ctrl.addChildNode(branch, startEdit: false)!;
      ctrl.renameNode(leaf, '子任务');
      final floating = ctrl.addFloatingNodeAt(
        const Offset(240, 120),
        title: '自由便签',
        startEdit: false,
      )!;

      ctrl.setSelectedNodes(<String>{branch, floating}, primaryId: branch);
      final clonedIds = ctrl.duplicateSelectedNodes();
      expect(clonedIds.length, 2);

      final project = ctrl.activeProject!;
      final clonedTree = project.nodes.values.firstWhere(
        (n) => clonedIds.contains(n.id) && n.title == '核心模块',
      );
      expect(clonedTree.note, '保留备注');
      expect(clonedTree.childrenIds.length, 1);
      expect(project.nodes[clonedTree.childrenIds.first]?.title, '子任务');

      final clonedFloat = project.nodes.values.firstWhere(
        (n) => clonedIds.contains(n.id) && n.title == '自由便签',
      );
      expect(clonedFloat.freePosition, const Offset(268, 148));
      expect(clonedFloat.style.edgeStyle, EdgeStyle.none);

      ctrl.undo();
      expect(ctrl.activeProject!.nodes.containsKey(clonedTree.id), isFalse);
      expect(ctrl.activeProject!.nodes.containsKey(clonedFloat.id), isFalse);
    });

    test('alignSelectedNodes aligns left and distributes vertically accurately',
        () async {
      final ctrl = await createSeededController();
      addTearDown(ctrl.dispose);

      final f1 = ctrl.addFloatingNodeAt(
        const Offset(100, 40),
        title: '卡片一',
        startEdit: false,
      )!;
      final f2 = ctrl.addFloatingNodeAt(
        const Offset(260, 110),
        title: '卡片二（更宽）',
        startEdit: false,
      )!;
      final f3 = ctrl.addFloatingNodeAt(
        const Offset(180, 340),
        title: '卡片三',
        startEdit: false,
      )!;

      ctrl.setSelectedNodes(<String>{f1, f2, f3}, primaryId: f1);
      expect(ctrl.alignSelectedNodes(NodeAlignment.left), isTrue);

      final afterLeft = const TreeLayoutEngine().compute(ctrl.activeProject!);
      final l1 = afterLeft.nodeRects[f1]!.left;
      final l2 = afterLeft.nodeRects[f2]!.left;
      final l3 = afterLeft.nodeRects[f3]!.left;
      expect((l1 - l2).abs(), lessThan(1.0));
      expect((l2 - l3).abs(), lessThan(1.0));

      expect(ctrl.alignSelectedNodes(NodeAlignment.distributeVertical), isTrue);
      final afterDist = const TreeLayoutEngine().compute(ctrl.activeProject!);
      final r1 = afterDist.nodeRects[f1]!;
      final r2 = afterDist.nodeRects[f2]!;
      final r3 = afterDist.nodeRects[f3]!;
      final gap1 = r2.top - r1.bottom;
      final gap2 = r3.top - r2.bottom;
      expect((gap1 - gap2).abs(), lessThan(1.5));

      ctrl.undo();
      final afterUndo = const TreeLayoutEngine().compute(ctrl.activeProject!);
      expect(
        (afterUndo.nodeRects[f2]!.top - afterLeft.nodeRects[f2]!.top).abs(),
        lessThan(1.0),
      );
    });

    test('splitBranchToNewSheet extracts branch into new sheet and is undoable',
        () async {
      final ctrl = await createSeededController();
      addTearDown(ctrl.dispose);

      final rootId = ctrl.activeProject!.rootNodeId;
      final branch = ctrl.addChildNode(rootId, startEdit: false)!;
      ctrl.renameNode(branch, '移动端研发');
      final sub = ctrl.addChildNode(branch, startEdit: false)!;
      ctrl.renameNode(sub, '离线同步');
      final originalSheetId = ctrl.activeProject!.activeSheetId;

      expect(ctrl.splitBranchToNewSheet(rootId), isNull);

      final newSheetId = ctrl.splitBranchToNewSheet(branch);
      expect(newSheetId, isNotNull);
      expect(newSheetId, isNot(originalSheetId));

      final project = ctrl.activeProject!;
      expect(project.activeSheetId, newSheetId);
      expect(project.resolvedSheets.length, greaterThanOrEqualTo(2));
      expect(project.rootNode?.title, '移动端研发');
      expect(project.nodes.values.any((n) => n.title == '离线同步'), isTrue);

      // Original sheet still intact
      final origSheet =
          project.resolvedSheets.firstWhere((s) => s.id == originalSheetId);
      expect(origSheet.nodes.containsKey(branch), isTrue);

      // Undo returns to original sheet and removes created sheet
      ctrl.undo();
      expect(ctrl.activeProject!.activeSheetId, originalSheetId);
      expect(
        ctrl.activeProject!.resolvedSheets.any((s) => s.id == newSheetId),
        isFalse,
      );
    });
  });

  group('Workbench Main Cascading Menu & Immersive Canvas Mode', () {
    testWidgets('main menu opens with de-traced labels and immersive mode toggles cleanly',
        (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ExMindApp(storage: _MemStorage()),
      );
      await tester.pumpAndSettle();

      // Main menu trigger exists inside left header pill
      final menuBtn = find.byKey(const ValueKey('app_main_menu_btn'));
      expect(menuBtn, findsOneWidget);

      await tester.tap(menuBtn);
      await tester.pumpAndSettle();

      expect(find.text('项目'), findsOneWidget);
      expect(find.text('编辑'), findsOneWidget);
      expect(find.text('插入'), findsOneWidget);
      expect(find.text('视图'), findsOneWidget);
      expect(find.text('帮助'), findsOneWidget);
      // Verify no forbidden brand trace in menu overlay
      expect(find.textContaining('XMind'), findsNothing);
      expect(find.textContaining('ZEN'), findsNothing);

      // Dismiss menu by tapping canvas corner
      await tester.tapAt(const Offset(1200, 700));
      await tester.pumpAndSettle();

      // Enter immersive canvas mode via Ctrl+Alt+F
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('immersive_exit_pill')), findsOneWidget);
      expect(find.byKey(const ValueKey('app_main_menu_btn')), findsNothing);

      // Exit immersive mode via Esc
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('immersive_exit_pill')), findsNothing);
      expect(find.byKey(const ValueKey('app_main_menu_btn')), findsOneWidget);
    });
  });

  group('Markdown Inline Format Nesting Regression', () {
    test('bold and strikethrough (plus italic/underline) can be toggled on and off independently in any order',
        () {
      // Bold -> Strikethrough -> turn off Bold -> turn off Strikethrough
      var text = '任务节点';
      text = toggleMarkdownFormat(text, MdInlineFormat.bold);
      expect(text, '**任务节点**');
      expect(isMarkdownFormatActive(text, MdInlineFormat.bold), isTrue);
      expect(
        isMarkdownFormatActive(text, MdInlineFormat.strikethrough),
        isFalse,
      );

      text = toggleMarkdownFormat(text, MdInlineFormat.strikethrough);
      expect(isMarkdownFormatActive(text, MdInlineFormat.bold), isTrue);
      expect(
        isMarkdownFormatActive(text, MdInlineFormat.strikethrough),
        isTrue,
      );

      // Turning off Bold while Strikethrough is active must leave only Strikethrough
      text = toggleMarkdownFormat(text, MdInlineFormat.bold);
      expect(text, '~~任务节点~~');
      expect(isMarkdownFormatActive(text, MdInlineFormat.bold), isFalse);
      expect(
        isMarkdownFormatActive(text, MdInlineFormat.strikethrough),
        isTrue,
      );

      // Turning off Strikethrough leaves plain text (neither stuck!)
      text = toggleMarkdownFormat(text, MdInlineFormat.strikethrough);
      expect(text, '任务节点');
      expect(isMarkdownFormatActive(text, MdInlineFormat.bold), isFalse);
      expect(
        isMarkdownFormatActive(text, MdInlineFormat.strikethrough),
        isFalse,
      );

      // Reverse order: Strikethrough -> Bold -> turn off Strikethrough -> turn off Bold
      text = toggleMarkdownFormat(text, MdInlineFormat.strikethrough);
      text = toggleMarkdownFormat(text, MdInlineFormat.bold);
      expect(isMarkdownFormatActive(text, MdInlineFormat.bold), isTrue);
      expect(
        isMarkdownFormatActive(text, MdInlineFormat.strikethrough),
        isTrue,
      );
      text = toggleMarkdownFormat(text, MdInlineFormat.strikethrough);
      expect(text, '**任务节点**');
      text = toggleMarkdownFormat(text, MdInlineFormat.bold);
      expect(text, '任务节点');

      // All 4 combined: B + I + S + U and peel in arbitrary order
      text = toggleMarkdownFormat(text, MdInlineFormat.bold);
      text = toggleMarkdownFormat(text, MdInlineFormat.italic);
      text = toggleMarkdownFormat(text, MdInlineFormat.strikethrough);
      text = toggleMarkdownFormat(text, MdInlineFormat.underline);
      expect(text, '<u>~~***任务节点***~~</u>');
      for (final fmt in const <MdInlineFormat>[
        MdInlineFormat.bold,
        MdInlineFormat.italic,
        MdInlineFormat.strikethrough,
        MdInlineFormat.underline,
      ]) {
        expect(isMarkdownFormatActive(text, fmt), isTrue);
      }
      expect(isMarkdownFormatActive(text, MdInlineFormat.code), isFalse);
      text = toggleMarkdownFormat(text, MdInlineFormat.italic);
      expect(text, '<u>~~**任务节点**~~</u>');
      text = toggleMarkdownFormat(text, MdInlineFormat.underline);
      expect(text, '~~**任务节点**~~');
      text = toggleMarkdownFormat(text, MdInlineFormat.bold);
      expect(text, '~~任务节点~~');
      text = toggleMarkdownFormat(text, MdInlineFormat.strikethrough);
      expect(text, '任务节点');

      // Self-heals legacy doubly-wrapped text from previous bug
      const legacyBroken = '**~~**旧节点**~~**';
      expect(isMarkdownFormatActive(legacyBroken, MdInlineFormat.bold), isTrue);
      expect(
        isMarkdownFormatActive(legacyBroken, MdInlineFormat.strikethrough),
        isTrue,
      );
      expect(
        toggleMarkdownFormat(legacyBroken, MdInlineFormat.bold),
        '~~旧节点~~',
      );

      // Does not misclassify partial inline spans as whole-line formatted
      const partialBold = '**甲** 乙 **丙**';
      expect(isMarkdownFormatActive(partialBold, MdInlineFormat.bold), isFalse);
      const partialStrike = '~~甲~~ 乙 ~~丙~~';
      expect(
        isMarkdownFormatActive(partialStrike, MdInlineFormat.strikethrough),
        isFalse,
      );
    });
  });

  group('Auto-Layout Branch Side & Edge Delete Detach', () {
    test('setBranchSide and moveNode preserve manual left/right side in auto layout and JSON',
        () async {
      final ctrl = await createSeededController();
      addTearDown(ctrl.dispose);

      final rootId = ctrl.activeProject!.rootNodeId;
      final rightNode = ctrl.addChildNode(rootId, startEdit: false)!;
      ctrl.renameNode(rightNode, '可换边分支');
      final childOfMoved = ctrl.addChildNode(rightNode, startEdit: false)!;
      ctrl.renameNode(childOfMoved, '跟随子项');

      // Initially placed on right side (+1) or auto side -> move explicitly to left (-1)
      expect(ctrl.setBranchSide(<String>[rightNode], -1), isTrue);
      final leftLayout = const TreeLayoutEngine().compute(ctrl.activeProject!);
      expect(leftLayout.branchSides[rightNode], -1);
      expect(leftLayout.branchSides[childOfMoved], -1);
      expect(
        leftLayout.nodeRects[rightNode]!.center.dx,
        lessThan(leftLayout.nodeRects[rootId]!.center.dx),
      );
      expect(
        leftLayout.nodeRects[childOfMoved]!.center.dx,
        lessThan(leftLayout.nodeRects[rightNode]!.center.dx),
      );

      // JSON round-trip preserves branchSide
      final roundTrip =
          MindNode.fromJson(ctrl.activeProject!.nodes[rightNode]!.toJson());
      expect(roundTrip.branchSide, -1);

      // Move explicitly back to right (+1) via moveNode
      expect(
        ctrl.moveNode(rightNode, rootId, DropZone.inside, targetBranchSide: 1),
        isTrue,
      );
      final rightLayout = const TreeLayoutEngine().compute(ctrl.activeProject!);
      expect(rightLayout.branchSides[rightNode], 1);
      expect(rightLayout.branchSides[childOfMoved], 1);
      expect(
        rightLayout.nodeRects[rightNode]!.center.dx,
        greaterThan(rightLayout.nodeRects[rootId]!.center.dx),
      );

      // Undo restores left side
      ctrl.undo();
      final afterUndo = const TreeLayoutEngine().compute(ctrl.activeProject!);
      expect(afterUndo.branchSides[rightNode], -1);
    });

    testWidgets('narrow 720px and ultra-narrow 360px windows keep top & bottom bars unclipped and non-overlapping',
        (tester) async {
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1.0;

      // 1. Medium-narrow 720x800
      tester.view.physicalSize = const Size(720, 800);
      await tester.pumpWidget(ExMindApp(storage: _MemStorage()));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('app_main_menu_btn')), findsOneWidget);
      final bottomLeft720 =
          tester.getRect(find.byKey(const ValueKey('layout_auto_btn')));
      final bottomRight720 =
          tester.getRect(find.byKey(const ValueKey('toggle_minimap_btn')));
      expect(bottomLeft720.overlaps(bottomRight720), isFalse);

      // 2. Narrow tablet 620x800 keeps stacked desktop bars unclipped & non-overlapping
      tester.view.physicalSize = const Size(620, 800);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('app_main_menu_btn')), findsOneWidget);
      final bottomLeft620 =
          tester.getRect(find.byKey(const ValueKey('layout_auto_btn')));
      final bottomRight620 =
          tester.getRect(find.byKey(const ValueKey('toggle_minimap_btn')));
      expect(bottomLeft620.overlaps(bottomRight620), isFalse);

      // 3. Phone 360x800 switches to native single-row mobile top bar + bottom thumb bar
      tester.view.physicalSize = const Size(360, 800);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final mobileTopRect =
          tester.getRect(find.byKey(const ValueKey('mobile_workbench_top_bar')));
      expect(mobileTopRect.left, greaterThanOrEqualTo(0));
      expect(mobileTopRect.right, lessThanOrEqualTo(360.5));
      expect(mobileTopRect.height, lessThanOrEqualTo(52.0));
      expect(find.byKey(const ValueKey('mobile_more_menu_btn')), findsOneWidget);
      final mobileBottomFinder =
          find.byKey(const ValueKey('mobile_node_thumb_bar')).evaluate().isNotEmpty
              ? find.byKey(const ValueKey('mobile_node_thumb_bar'))
              : find.byKey(const ValueKey('mobile_canvas_thumb_bar'));
      expect(mobileBottomFinder, findsOneWidget);
      final mobileBottomRect = tester.getRect(mobileBottomFinder);
      expect(mobileTopRect.overlaps(mobileBottomRect), isFalse);
      expect(
        mobileBottomRect.top - mobileTopRect.bottom,
        greaterThanOrEqualTo(800.0 * 0.72),
      );
    });
  });
}
