import 'dart:convert';
import 'dart:io';

import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/ui/left_global_sidebar.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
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

Rect _globalSemanticRect(SemanticsNode node) {
  var rect = node.rect;
  SemanticsNode? cur = node;
  while (cur != null) {
    final t = cur.transform;
    if (t != null) {
      rect = MatrixUtils.transformRect(t, rect);
    }
    cur = cur.parent;
  }
  return rect;
}

final Uint8List _samplePng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==',
);

void main() {
  testWidgets(
    'sidebar chevrons and task checkboxes expose >=24x24 non-overlapping hit and semantic bounds',
    (tester) async {
      final handle = tester.ensureSemantics();
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(ExMindApp(storage: _MemStorage()));
      await tester.pumpAndSettle();

      final ctrl = tester
          .widget<MindMapCanvas>(find.byType(MindMapCanvas))
          .controller;

      // Ensure a node with children is also a task so chevron & checkbox sit side-by-side.
      final project = ctrl.activeProject!;
      final parentTaskNode = project.nodes.values.firstWhere(
        (n) => !n.isRoot && n.childrenIds.isNotEmpty,
      );
      ctrl.selectNode(parentTaskNode.id);
      if (!parentTaskNode.isTask) {
        ctrl.toggleTask(parentTaskNode.id);
      }
      await tester.pumpAndSettle();

      // Open left global sidebar if not already visible.
      if (find.byType(LeftGlobalSidebar).evaluate().isEmpty) {
        await tester.tap(find.byKey(const ValueKey('toggle_left_sidebar_btn')));
        await tester.pumpAndSettle();
      }

      // Switch to outline tab in left sidebar if needed.
      final outlineTab = find.descendant(
        of: find.byType(LeftGlobalSidebar),
        matching: find.text('大纲'),
      );
      if (outlineTab.evaluate().isNotEmpty) {
        await tester.tap(outlineTab.first);
        await tester.pumpAndSettle();
      }

      final sidebarFinder = find.byType(LeftGlobalSidebar);
      final chevronFinder = find.descendant(
        of: sidebarFinder,
        matching: find.bySemanticsLabel('折叠子节点'),
      );
      final taskCheckboxFinder = find.descendant(
        of: sidebarFinder,
        matching: find.bySemanticsLabel('切换任务完成状态'),
      );

      expect(chevronFinder, findsWidgets);
      expect(taskCheckboxFinder, findsWidgets);

      // Find the chevron and checkbox on parentTaskNode's row.
      final targetRowTitle = find.descendant(
        of: sidebarFinder,
        matching: find.text(parentTaskNode.title),
      );
      expect(targetRowTitle, findsWidgets);
      final targetY = tester.getCenter(targetRowTitle.first).dy;

      Finder? matchedChevron;
      Finder? matchedCheckbox;
      for (var i = 0; i < chevronFinder.evaluate().length; i++) {
        final cRect = tester.getRect(chevronFinder.at(i));
        if ((cRect.center.dy - targetY).abs() < 8.0) {
          matchedChevron = chevronFinder.at(i);
          break;
        }
      }
      for (var j = 0; j < taskCheckboxFinder.evaluate().length; j++) {
        final tRect = tester.getRect(taskCheckboxFinder.at(j));
        if ((tRect.center.dy - targetY).abs() < 8.0) {
          matchedCheckbox = taskCheckboxFinder.at(j);
          break;
        }
      }

      expect(matchedChevron, isNotNull);
      expect(matchedCheckbox, isNotNull);

      final chevronSem = tester.getSemantics(matchedChevron!);
      final checkboxSem = tester.getSemantics(matchedCheckbox!);
      expect(chevronSem.rect.width, greaterThanOrEqualTo(24.0));
      expect(chevronSem.rect.height, greaterThanOrEqualTo(24.0));
      expect(checkboxSem.rect.width, greaterThanOrEqualTo(24.0));
      expect(checkboxSem.rect.height, greaterThanOrEqualTo(24.0));

      final chevronGlobal = _globalSemanticRect(chevronSem);
      final checkboxGlobal = _globalSemanticRect(checkboxSem);
      expect(
        chevronGlobal.intersect(checkboxGlobal).isEmpty,
        isTrue,
        reason: 'Sidebar chevron and task checkbox semantic bounds must not overlap',
      );

      // Tapping 11px vertically from checkbox center toggles task done state.
      final wasDone = ctrl.activeProject!.nodes[parentTaskNode.id]!.isDone;
      final checkboxCenter = tester.getCenter(matchedCheckbox);
      await tester.tapAt(checkboxCenter + const Offset(0, -11));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(ctrl.activeProject!.nodes[parentTaskNode.id]!.isDone, !wasDone);

      // Tapping 11px vertically from chevron center toggles collapsed state.
      final wasCollapsed =
          ctrl.activeProject!.nodes[parentTaskNode.id]!.isCollapsed;
      final chevronCenter = tester.getCenter(matchedChevron);
      await tester.tapAt(chevronCenter + const Offset(0, 11));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(
        ctrl.activeProject!.nodes[parentTaskNode.id]!.isCollapsed,
        !wasCollapsed,
      );

      handle.dispose();
    },
  );

  testWidgets(
    'canvas quick-add buttons accept hits across >=24x24px with >=24x24 semanticBounds',
    (tester) async {
      final handle = tester.ensureSemantics();
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(ExMindApp(storage: _MemStorage()));
      await tester.pumpAndSettle();

      final ctrl = tester
          .widget<MindMapCanvas>(find.byType(MindMapCanvas))
          .controller;

      // Select root node to show quick_add_child dot button.
      final rootId = ctrl.activeProject!.rootNodeId;
      ctrl.selectNode(rootId);
      await tester.pumpAndSettle();

      final quickAddFinder = find.byKey(const ValueKey('quick_add_child'));
      expect(quickAddFinder, findsOneWidget);
      final quickAddSem = tester.getSemantics(quickAddFinder);
      expect(quickAddSem.rect.width, greaterThanOrEqualTo(24.0));
      expect(quickAddSem.rect.height, greaterThanOrEqualTo(24.0));

      final childCountBefore =
          ctrl.activeProject!.nodes[rootId]!.childrenIds.length;
      final qaCenter = tester.getCenter(quickAddFinder);
      await tester.tapAt(qaCenter + const Offset(11, 0));
      await tester.pumpAndSettle();
      expect(
        ctrl.activeProject!.nodes[rootId]!.childrenIds.length,
        childCountBefore + 1,
      );

      handle.dispose();
    },
  );

  testWidgets(
    'canvas resize corner handles accept hits across >=24x24px with >=24x24 semanticBounds',
    (tester) async {
      final handle = tester.ensureSemantics();
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final tempDir = Directory.systemTemp.createTempSync('exmind_a11y_hit_');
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

      // Insert an image node to verify resize corner handle >=24x24 hit & semantics.
      final imgNodeId = ctrl.addRichNode(
        floatingRelativeToRoot: const Offset(-140, -140),
        kind: NodeKind.image,
        title: '演示图.png',
        payload: NodePayload(
          imageLocalPath: imgFile.path,
          imageNaturalWidth: 640,
          imageNaturalHeight: 400,
          displayWidth: 240,
        ),
      )!;
      await tester.pumpAndSettle();

      final brFinder = find.byKey(const ValueKey('resize_handle_bottomRight'));
      expect(brFinder, findsOneWidget);
      final brSem = tester.getSemantics(brFinder);
      expect(brSem.rect.width, greaterThanOrEqualTo(24.0));
      expect(brSem.rect.height, greaterThanOrEqualTo(24.0));

      final beforeWidth =
          ctrl.activeProject!.nodes[imgNodeId]!.payload!.displayWidth!;
      final brCenter = tester.getCenter(brFinder);
      // Start drag 11px away from corner center (still within 24x24 hit box).
      final drag = await tester.startGesture(
        brCenter + const Offset(11, 0),
        kind: PointerDeviceKind.mouse,
      );
      await drag.moveBy(const Offset(100, 50));
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();

      expect(
        ctrl.activeProject!.nodes[imgNodeId]!.payload!.displayWidth!,
        greaterThan(beforeWidth + 60),
      );

      handle.dispose();
    },
  );

  testWidgets(
    'inline node action buttons in functional and rich nodes expose >=24x24 non-overlapping semantics',
    (tester) async {
      final handle = tester.ensureSemantics();
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(ExMindApp(storage: _MemStorage()));
      await tester.pumpAndSettle();

      final ctrl = tester
          .widget<MindMapCanvas>(find.byType(MindMapCanvas))
          .controller;

      // 1. Add a code functional node with adjacent _SmallActionIcon buttons.
      final codeNodeId = ctrl.addRichNode(
        floatingRelativeToRoot: const Offset(-120, -120),
        kind: NodeKind.code,
        title: '代码片段',
        payload: NodePayload(
          codeLanguage: 'dart',
          codeContent: 'void main() {}',
          displayWidth: 280,
        ),
      )!;
      await tester.pumpAndSettle();

      final copyCodeFinder = find.byKey(ValueKey('copy_code_$codeNodeId'));
      final collapseCodeFinder = find.byKey(
        ValueKey('toggle_content_collapse_$codeNodeId'),
      );
      expect(copyCodeFinder, findsOneWidget);
      expect(collapseCodeFinder, findsOneWidget);

      final copySem = tester.getSemantics(copyCodeFinder);
      final collapseSem = tester.getSemantics(collapseCodeFinder);
      expect(copySem.rect.width, greaterThanOrEqualTo(24.0));
      expect(copySem.rect.height, greaterThanOrEqualTo(24.0));
      expect(collapseSem.rect.width, greaterThanOrEqualTo(24.0));
      expect(collapseSem.rect.height, greaterThanOrEqualTo(24.0));

      final copyGlobal = _globalSemanticRect(copySem);
      final collapseGlobal = _globalSemanticRect(collapseSem);
      expect(
        copyGlobal.intersect(collapseGlobal).isEmpty,
        isTrue,
        reason: 'Functional node action icons must not overlap',
      );

      // Tapping 11px horizontally from collapse button center toggles collapse.
      final collapseCenter = tester.getCenter(collapseCodeFinder);
      await tester.tapAt(collapseCenter + const Offset(11, 0));
      await tester.pumpAndSettle();
      expect(ctrl.activeProject!.nodes[codeNodeId]!.isContentCollapsed, isTrue);

      // 2. Add a file rich node with adjacent _MiniNodeActionBtn buttons.
      final fileNodeId = ctrl.addRichNode(
        floatingRelativeToRoot: const Offset(120, 120),
        kind: NodeKind.file,
        title: '设计文档.pdf',
        payload: NodePayload(
          fileDisplayMode: FileNodeDisplayMode.badgeCard,
          displayWidth: 280,
        ),
      )!;
      await tester.pumpAndSettle();

      final collapseFileFinder = find.byKey(
        ValueKey('toggle_content_collapse_$fileNodeId'),
      );
      expect(collapseFileFinder, findsOneWidget);
      final fileCollapseSem = tester.getSemantics(collapseFileFinder);
      expect(fileCollapseSem.rect.width, greaterThanOrEqualTo(24.0));
      expect(fileCollapseSem.rect.height, greaterThanOrEqualTo(24.0));

      final fileCollapseCenter = tester.getCenter(collapseFileFinder);
      await tester.tapAt(fileCollapseCenter + const Offset(-11, 0));
      await tester.pumpAndSettle();
      expect(ctrl.activeProject!.nodes[fileNodeId]!.isContentCollapsed, isTrue);

      handle.dispose();
    },
  );
}
