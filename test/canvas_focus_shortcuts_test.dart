import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/canvas/node_card.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/ui/left_global_sidebar.dart';
import 'package:exmind/ui/node_inspector.dart';
import 'package:exmind/ui/settings_page.dart';
import 'package:exmind/ui/shortcuts_cheatsheet_sheet.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> _projects = <String, MindMapProject>{};
  final Map<String, NodeChatHistory> _chats = <String, NodeChatHistory>{};

  @override
  Future<void> deleteProject(String projectId) async =>
      _projects.remove(projectId);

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
  Future<void> deleteNodeChat(String chatKey) async => _chats.remove(chatKey);

  @override
  Future<void> deleteProjectChats(
    String projectId,
    Iterable<String> nodeIds,
  ) async {}

  @override
  Future<void> saveProject(MindMapProject project) async =>
      _projects[project.id] = project;
}

Future<MindMapController> _pumpWorkbench(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(1440, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  await tester.pumpWidget(ExMindApp(storage: _MemStorage()));
  await tester.pumpAndSettle();

  return tester.widget<MindMapCanvas>(find.byType(MindMapCanvas)).controller;
}

Future<void> _sendCombo(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool ctrl = false,
  bool shift = false,
  bool alt = false,
  String? character,
}) async {
  if (ctrl) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  if (alt) await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  await tester.sendKeyDownEvent(key, character: character);
  await tester.sendKeyUpEvent(key);
  if (alt) await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (ctrl) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

FocusNode? _findCanvasFocusNode(WidgetTester tester) {
  final focusWidgets = tester.widgetList<Focus>(
    find.ancestor(
      of: find.byType(MindMapCanvas),
      matching: find.byType(Focus),
    ),
  );
  for (final focus in focusWidgets) {
    if (focus.focusNode?.debugLabel == 'mind_map_canvas') {
      return focus.focusNode;
    }
  }
  return null;
}

bool _isPrimaryFocusInside(WidgetTester tester, Finder container) {
  final primaryCtx = FocusManager.instance.primaryFocus?.context;
  if (primaryCtx == null) return false;
  final elements = container.evaluate();
  if (elements.isEmpty) return false;
  final targetElement = elements.first;
  var found = false;
  if (primaryCtx == targetElement) return true;
  primaryCtx.visitAncestorElements((ancestor) {
    if (ancestor == targetElement) {
      found = true;
      return false;
    }
    return true;
  });
  return found;
}

void main() {
  group('Canvas-scoped shortcuts and focus traversal (WCAG 2.1.1 / 2.1.2 / 2.1.4)', () {
    testWidgets('Tab moves focus off canvas instead of creating a child node and Shift+Tab reverses', (tester) async {
      final ctrl = await _pumpWorkbench(tester);
      final canvasFocus = _findCanvasFocusNode(tester);
      expect(canvasFocus, isNotNull);
      expect(canvasFocus!.hasPrimaryFocus, isTrue);

      ctrl.selectNode('stage_1');
      await tester.pumpAndSettle();
      final countBefore = ctrl.activeProject!.nodes.length;

      // Press unmodified Tab -> focus leaves canvas, no child node created
      await _sendCombo(tester, LogicalKeyboardKey.tab);
      expect(ctrl.activeProject!.nodes.length, countBefore);
      expect(ctrl.isEditing, isFalse);
      expect(canvasFocus.hasPrimaryFocus, isFalse);

      final firstAfterCanvas = FocusManager.instance.primaryFocus;
      expect(firstAfterCanvas, isNotNull);
      expect(firstAfterCanvas, isNot(canvasFocus));

      // Press Shift+Tab -> focus returns to canvas
      await _sendCombo(tester, LogicalKeyboardKey.tab, shift: true);
      expect(canvasFocus.hasPrimaryFocus, isTrue);
      expect(ctrl.activeProject!.nodes.length, countBefore);
    });

    testWidgets('Tab traverses across canvas, toolbar, left sidebar, and right inspector', (tester) async {
      final ctrl = await _pumpWorkbench(tester);
      ctrl.selectNode('stage_1');
      await tester.pumpAndSettle();

      // Open left sidebar and right inspector so all regions are mounted
      await _sendCombo(tester, LogicalKeyboardKey.backslash, ctrl: true);
      await _sendCombo(
        tester,
        LogicalKeyboardKey.backslash,
        ctrl: true,
        shift: true,
      );
      expect(find.byType(LeftGlobalSidebar), findsOneWidget);
      expect(find.byType(NodeInspector), findsOneWidget);

      final canvasFocus = _findCanvasFocusNode(tester)!;
      canvasFocus.requestFocus();
      await tester.pumpAndSettle();
      expect(canvasFocus.hasPrimaryFocus, isTrue);

      var visitedToolbar = false;
      var visitedLeftSidebar = false;
      var visitedRightInspector = false;

      for (var i = 0; i < 60; i++) {
        await _sendCombo(tester, LogicalKeyboardKey.tab);
        if (_isPrimaryFocusInside(tester, find.byType(LeftGlobalSidebar))) {
          visitedLeftSidebar = true;
        } else if (_isPrimaryFocusInside(tester, find.byType(NodeInspector))) {
          visitedRightInspector = true;
        } else if (!canvasFocus.hasFocus &&
            FocusManager.instance.primaryFocus != null) {
          visitedToolbar = true;
        }
        if (visitedToolbar && visitedLeftSidebar && visitedRightInspector) {
          break;
        }
      }

      expect(visitedToolbar, isTrue);
      expect(visitedLeftSidebar, isTrue);
      expect(visitedRightInspector, isTrue);
    });

    testWidgets('Space and printable keys on toolbar/sidebar/inspector do not toggle tasks or overwrite node title', (tester) async {
      final ctrl = await _pumpWorkbench(tester);
      ctrl.selectNode('s1_t3');
      await tester.pumpAndSettle();

      final taskNode = ctrl.activeProject!.nodes['s1_t3']!;
      expect(taskNode.isTask, isTrue);
      final initialDone = taskNode.isDone;
      final initialTitle = taskNode.title;
      final initialCount = ctrl.activeProject!.nodes.length;

      // Move focus off the canvas (and past any in-canvas quick bar buttons) to a toolbar control via Tab
      final canvasFocus = _findCanvasFocusNode(tester)!;
      expect(canvasFocus.hasPrimaryFocus, isTrue);
      for (var i = 0; i < 20 && canvasFocus.hasFocus; i++) {
        await _sendCombo(tester, LogicalKeyboardKey.tab);
      }
      expect(canvasFocus.hasFocus, isFalse);
      expect(FocusManager.instance.primaryFocus, isNotNull);

      // Pressing printable character 'Q' must NOT start editing or overwrite title
      await _sendCombo(tester, LogicalKeyboardKey.keyQ, character: 'Q');
      expect(ctrl.isEditing, isFalse);
      expect(ctrl.activeProject!.nodes['s1_t3']!.title, initialTitle);

      // Pressing Space must NOT toggle the selected mind-map task node
      await _sendCombo(tester, LogicalKeyboardKey.space, character: ' ');
      expect(ctrl.activeProject!.nodes['s1_t3']!.isDone, initialDone);
      expect(ctrl.activeProject!.nodes['s1_t3']!.title, initialTitle);

      // Pressing Insert / F2 / Enter outside canvas must NOT mutate mind map
      await _sendCombo(tester, LogicalKeyboardKey.insert);
      await _sendCombo(tester, LogicalKeyboardKey.f2);
      expect(ctrl.isEditing, isFalse);
      expect(ctrl.activeProject!.nodes.length, initialCount);

      // Clicking a NodeCard restores focus to the canvas FocusNode
      final nodeCardFinder = find.byType(NodeCard).first;
      await tester.tap(nodeCardFinder);
      await tester.pumpAndSettle();
      expect(canvasFocus.hasPrimaryFocus, isTrue);
    });

    testWidgets('Canvas-focused shortcuts create child, parent, sibling, toggle task, and start F2 edit', (tester) async {
      final ctrl = await _pumpWorkbench(tester);
      final canvasFocus = _findCanvasFocusNode(tester)!;
      expect(canvasFocus.hasPrimaryFocus, isTrue);

      // 1) Insert creates a child node
      ctrl.selectNode('stage_1');
      await tester.pumpAndSettle();
      await _sendCombo(tester, LogicalKeyboardKey.insert);
      final insertedChildId = ctrl.selectedNodeId!;
      expect(ctrl.activeProject!.nodes[insertedChildId]!.parentId, 'stage_1');
      expect(ctrl.isEditing, isTrue);
      await _sendCombo(tester, LogicalKeyboardKey.escape);
      expect(ctrl.isEditing, isFalse);
      expect(canvasFocus.hasPrimaryFocus, isTrue);

      // 2) Ctrl+Shift+Enter creates a child node
      ctrl.selectNode('stage_1');
      await tester.pumpAndSettle();
      await _sendCombo(
        tester,
        LogicalKeyboardKey.enter,
        ctrl: true,
        shift: true,
      );
      final chordChildId = ctrl.selectedNodeId!;
      expect(ctrl.activeProject!.nodes[chordChildId]!.parentId, 'stage_1');
      await _sendCombo(tester, LogicalKeyboardKey.escape);
      expect(canvasFocus.hasPrimaryFocus, isTrue);

      // 3) Ctrl+Shift+P inserts a parent node
      ctrl.selectNode('s1_t1');
      await tester.pumpAndSettle();
      await _sendCombo(
        tester,
        LogicalKeyboardKey.keyP,
        ctrl: true,
        shift: true,
      );
      final wrapperParentId = ctrl.selectedNodeId!;
      expect(wrapperParentId, isNot('s1_t1'));
      expect(ctrl.activeProject!.nodes['s1_t1']!.parentId, wrapperParentId);
      await _sendCombo(tester, LogicalKeyboardKey.escape);
      expect(canvasFocus.hasPrimaryFocus, isTrue);

      // 4) Enter creates a sibling node
      final siblingsBefore =
          ctrl.activeProject!.nodes['root']!.childrenIds.length;
      ctrl.selectNode('stage_2');
      await tester.pumpAndSettle();
      await _sendCombo(tester, LogicalKeyboardKey.enter);
      expect(
        ctrl.activeProject!.nodes['root']!.childrenIds.length,
        siblingsBefore + 1,
      );
      await _sendCombo(tester, LogicalKeyboardKey.escape);
      expect(canvasFocus.hasPrimaryFocus, isTrue);

      // 5) Space toggles task completion on focused canvas
      ctrl.selectNode('s1_t3');
      await tester.pumpAndSettle();
      final wasDone = ctrl.activeProject!.nodes['s1_t3']!.isDone;
      await _sendCombo(tester, LogicalKeyboardKey.space, character: ' ');
      expect(ctrl.activeProject!.nodes['s1_t3']!.isDone, !wasDone);

      // 6) F2 enters inline edit mode
      await _sendCombo(tester, LogicalKeyboardKey.f2);
      expect(ctrl.isEditing, isTrue);
      expect(ctrl.editingNodeId, 's1_t3');
      await _sendCombo(tester, LogicalKeyboardKey.escape);
      expect(ctrl.isEditing, isFalse);
    });

    testWidgets('Turning off single-character type-to-edit in SettingsPage prevents printable overwrite and persists', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final ctrl = await _pumpWorkbench(tester);
      ctrl.selectNode('stage_1');
      await tester.pumpAndSettle();
      final originalTitle = ctrl.activeProject!.nodes['stage_1']!.title;

      // Open Settings via Ctrl+,
      await _sendCombo(tester, LogicalKeyboardKey.comma, ctrl: true);
      expect(find.byType(SettingsPage), findsOneWidget);

      final toggleFinder = find.byKey(
        const ValueKey('single_char_type_to_edit_switch'),
      );
      expect(toggleFinder, findsOneWidget);
      expect(ctrl.singleCharTypeToEditEnabled, isTrue);

      await tester.ensureVisible(toggleFinder);
      await tester.tap(toggleFinder);
      await tester.pumpAndSettle();
      expect(ctrl.singleCharTypeToEditEnabled, isFalse);

      // Close Settings via Escape
      await _sendCombo(tester, LogicalKeyboardKey.escape);
      expect(find.byType(SettingsPage), findsNothing);

      // Focus canvas and press printable letter -> must NOT edit or overwrite
      final canvasFocus = _findCanvasFocusNode(tester)!;
      canvasFocus.requestFocus();
      await tester.pumpAndSettle();

      await _sendCombo(tester, LogicalKeyboardKey.keyA, character: 'A');
      expect(ctrl.isEditing, isFalse);
      expect(ctrl.activeProject!.nodes['stage_1']!.title, originalTitle);

      // F2 still enters inline edit mode
      await _sendCombo(tester, LogicalKeyboardKey.f2);
      expect(ctrl.isEditing, isTrue);
      expect(ctrl.editingNodeId, 'stage_1');
      await _sendCombo(tester, LogicalKeyboardKey.escape);

      // Verify persistence in SharedPreferences via MindMapControllerAppearance
      final persistedCtrl = MindMapController(
        storage: _MemStorage(),
        persistAppearance: true,
      );
      await persistedCtrl.initialize();
      expect(persistedCtrl.singleCharTypeToEditEnabled, isTrue);
      persistedCtrl.setSingleCharTypeToEditEnabled(false);
      await tester.pump(const Duration(milliseconds: 350));

      final reloadedCtrl = MindMapController(
        storage: _MemStorage(),
        persistAppearance: true,
      );
      await reloadedCtrl.initialize();
      expect(reloadedCtrl.singleCharTypeToEditEnabled, isFalse);
      persistedCtrl.dispose();
      reloadedCtrl.dispose();
    });

    testWidgets('ShortcutsCheatsheetSheet reflects updated focus-scoped bindings', (tester) async {
      await _pumpWorkbench(tester);

      await _sendCombo(
        tester,
        LogicalKeyboardKey.slash,
        ctrl: true,
        shift: true,
      );
      expect(find.byType(ShortcutsCheatsheetSheet), findsOneWidget);

      expect(find.text('Insert'), findsOneWidget);
      expect(find.text('画布聚焦时新建子节点（继承样式）'), findsOneWidget);
      expect(find.text('画布聚焦时插入父节点'), findsOneWidget);
      expect(
        find.text('在画布、工具栏、侧栏与检视面板间切换焦点'),
        findsOneWidget,
      );
    });
  });
}
