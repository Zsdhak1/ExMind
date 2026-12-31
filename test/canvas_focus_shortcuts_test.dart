import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/canvas/node_card.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/ui/settings_page.dart';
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

void main() {
  testWidgets(
    'non-canvas focused controls pass through Space and single-char typing while preserving Tab/Shift+Tab/Enter/F2 continuity',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final ctrl = await _pumpWorkbench(tester);
      final rootId = ctrl.activeProject!.rootNodeId;
      final childId = ctrl.addChildNode(rootId, startEdit: false)!;
      ctrl.renameNode(childId, '任务节点');
      ctrl.toggleTask(childId);
      ctrl.selectNode(childId);
      await tester.pumpAndSettle();

      // Move focus to the top-bar "分支专注模式" button outside MindMapCanvas.
      final focusBranchBtn = find.bySemanticsLabel('分支专注模式');
      expect(focusBranchBtn, findsOneWidget);
      final toolbarFocus = tester
          .widgetList<Focus>(
            find.descendant(
              of: focusBranchBtn,
              matching: find.byType(Focus),
            ),
          )
          .firstWhere((f) => f.focusNode != null && f.focusNode!.canRequestFocus)
          .focusNode!;
      toolbarFocus.requestFocus();
      await tester.pumpAndSettle();
      expect(toolbarFocus.hasPrimaryFocus, isTrue);

      // Printable single character should not overwrite the selected node title.
      await _sendCombo(tester, LogicalKeyboardKey.keyA, character: 'a');
      expect(ctrl.isEditing, isFalse);
      expect(ctrl.activeProject!.nodes[childId]!.title, '任务节点');

      // Space should pass through to the focused button (toggling focusBranchMode),
      // not toggle task completion on the selected node.
      expect(ctrl.isFocusBranchMode, isFalse);
      await _sendCombo(tester, LogicalKeyboardKey.space, character: ' ');
      expect(ctrl.isFocusBranchMode, isTrue);
      expect(ctrl.activeProject!.nodes[childId]!.isDone, isFalse);

      // Core desktop shortcuts (Tab / Shift+Tab / F2) keep working continuously.
      final countBeforeTab = ctrl.activeProject!.nodes.length;
      await _sendCombo(tester, LogicalKeyboardKey.tab);
      expect(ctrl.activeProject!.nodes.length, countBeforeTab + 1);
      // Cancel auto-edit on the newly created child and re-select original task node.
      ctrl.stopEditing();
      ctrl.selectNode(childId);
      toolbarFocus.requestFocus();
      await tester.pumpAndSettle();

      final countBeforeShiftTab = ctrl.activeProject!.nodes.length;
      await _sendCombo(tester, LogicalKeyboardKey.tab, shift: true);
      expect(ctrl.activeProject!.nodes.length, countBeforeShiftTab + 1);
      ctrl.stopEditing();
      ctrl.selectNode(childId);
      await tester.pumpAndSettle();

      // Tapping back on a NodeCard releases the external button focus so Space and typing resume.
      final taskCard = find.ancestor(
        of: find.text('任务节点'),
        matching: find.byType(NodeCard),
      );
      expect(taskCard, findsOneWidget);
      await tester.tap(taskCard);
      await tester.pumpAndSettle();
      expect(toolbarFocus.hasPrimaryFocus, isFalse);

      await _sendCombo(tester, LogicalKeyboardKey.space, character: ' ');
      expect(ctrl.activeProject!.nodes[childId]!.isDone, isTrue);

      await _sendCombo(tester, LogicalKeyboardKey.keyZ, character: 'z');
      expect(ctrl.isEditing, isTrue);
      expect(ctrl.editingNodeId, childId);
      expect(ctrl.editingReplaceInitialText, 'z');
    },
  );

  testWidgets(
    'singleCharTypeToEditEnabled toggle in Settings persists and preserves shortcut continuity after closing Settings',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final ctrl = await _pumpWorkbench(tester);
      final rootId = ctrl.activeProject!.rootNodeId;
      final childId = ctrl.addChildNode(rootId, startEdit: false)!;
      ctrl.renameNode(childId, '保留标题');
      ctrl.selectNode(childId);
      await tester.pumpAndSettle();

      expect(ctrl.singleCharTypeToEditEnabled, isTrue);

      // Open Settings via Ctrl+, and toggle off single-character type-to-edit.
      await _sendCombo(tester, LogicalKeyboardKey.comma, ctrl: true);
      expect(find.byType(SettingsPage), findsOneWidget);

      final switchFinder = find.byKey(
        const ValueKey('single_char_type_to_edit_switch'),
      );
      await tester.ensureVisible(switchFinder);
      await tester.pumpAndSettle();
      await tester.tap(switchFinder);
      await tester.pumpAndSettle();

      expect(ctrl.singleCharTypeToEditEnabled, isFalse);

      // Close Settings with Escape — no manual focus restoration needed.
      await _sendCombo(tester, LogicalKeyboardKey.escape);
      expect(find.byType(SettingsPage), findsNothing);

      // Printable character and IME process key must not overwrite the selected node.
      await _sendCombo(tester, LogicalKeyboardKey.keyX, character: 'x');
      expect(ctrl.isEditing, isFalse);
      expect(ctrl.activeProject!.nodes[childId]!.title, '保留标题');

      HardwareKeyboard.instance.handleKeyEvent(
        const KeyDownEvent(
          physicalKey: PhysicalKeyboardKey.lang1,
          logicalKey: LogicalKeyboardKey.process,
          timeStamp: Duration.zero,
        ),
      );
      HardwareKeyboard.instance.handleKeyEvent(
        const KeyUpEvent(
          physicalKey: PhysicalKeyboardKey.lang1,
          logicalKey: LogicalKeyboardKey.process,
          timeStamp: Duration.zero,
        ),
      );
      await tester.pumpAndSettle();
      expect(ctrl.isEditing, isFalse);
      expect(ctrl.activeProject!.nodes[childId]!.title, '保留标题');

      // F2 and Tab still work immediately after closing Settings.
      await _sendCombo(tester, LogicalKeyboardKey.f2);
      expect(ctrl.isEditing, isTrue);
      expect(ctrl.editingNodeId, childId);
      ctrl.stopEditing();
      await tester.pumpAndSettle();

      final countBeforeTab = ctrl.activeProject!.nodes.length;
      await _sendCombo(tester, LogicalKeyboardKey.tab);
      expect(ctrl.activeProject!.nodes.length, countBeforeTab + 1);

      // Verify persistence in SharedPreferences and reload in a fresh controller.
      final persisting = MindMapController(
        storage: _MemStorage(),
        persistAppearance: true,
      );
      addTearDown(persisting.dispose);
      await persisting.initialize();
      expect(persisting.singleCharTypeToEditEnabled, isTrue);
      persisting.setSingleCharTypeToEditEnabled(false);
      await tester.pump(const Duration(milliseconds: 400));

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('exmind.appearance.singleCharTypeToEdit'), isFalse);

      final reloaded = MindMapController(
        storage: _MemStorage(),
        persistAppearance: true,
      );
      addTearDown(reloaded.dispose);
      await reloaded.initialize();
      expect(reloaded.singleCharTypeToEditEnabled, isFalse);

      // Verify resetAppearanceSettings restores default true.
      reloaded.resetAppearanceSettings();
      expect(reloaded.singleCharTypeToEditEnabled, isTrue);
    },
  );

  testWidgets(
    'clicking a task node releases focus from an inner MindMapCanvas button so Space toggles task completion',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final ctrl = await _pumpWorkbench(tester);
      final rootId = ctrl.activeProject!.rootNodeId;
      final childId = ctrl.addChildNode(rootId, startEdit: false)!;
      ctrl.renameNode(childId, '画布内焦点测试任务');
      ctrl.toggleTask(childId);
      ctrl.selectNode(childId);
      await tester.pumpAndSettle();

      // Focus an inner focusable button inside MindMapCanvas (e.g. node quick bar button).
      final innerFocus = tester
          .widgetList<Focus>(
            find.descendant(
              of: find.byKey(const ValueKey('node_quick_bar_layer')),
              matching: find.byType(Focus),
            ),
          )
          .firstWhere((f) => f.focusNode != null && f.focusNode!.canRequestFocus)
          .focusNode!;
      innerFocus.requestFocus();
      await tester.pumpAndSettle();
      expect(innerFocus.hasPrimaryFocus, isTrue);

      final taskCard = find.ancestor(
        of: find.text('画布内焦点测试任务'),
        matching: find.byType(NodeCard),
      );
      expect(taskCard, findsOneWidget);
      await tester.tap(taskCard);
      await tester.pumpAndSettle();
      expect(innerFocus.hasPrimaryFocus, isFalse);

      await _sendCombo(tester, LogicalKeyboardKey.space, character: ' ');
      expect(ctrl.activeProject!.nodes[childId]!.isDone, isTrue);
    },
  );

  testWidgets(
    '根节点与自由节点在思维导图及组织结构图下按方向键导航不抛出不可变列表异常',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final ctrl = await _pumpWorkbench(tester);
      final rootId = ctrl.activeProject!.rootNodeId;
      final floatingId = ctrl.addFloatingNodeAt(const Offset(0, -180))!;
      await tester.pumpAndSettle();

      // 1) 思维导图模式：根节点与自由节点按 ↑ / ↓
      ctrl.selectNode(rootId);
      await tester.pumpAndSettle();
      await _sendCombo(tester, LogicalKeyboardKey.arrowUp);
      await _sendCombo(tester, LogicalKeyboardKey.arrowDown);
      expect(tester.takeException(), isNull);

      ctrl.selectNode(floatingId);
      await tester.pumpAndSettle();
      await _sendCombo(tester, LogicalKeyboardKey.arrowUp);
      await _sendCombo(tester, LogicalKeyboardKey.arrowDown);
      expect(tester.takeException(), isNull);

      // 2) 组织结构图模式：根节点与自由节点按 ← / →
      ctrl.updateCanvasStyle(
        (s) => s.copyWith(structure: MapStructure.orgChart),
      );
      await tester.pumpAndSettle();

      ctrl.selectNode(rootId);
      await tester.pumpAndSettle();
      await _sendCombo(tester, LogicalKeyboardKey.arrowLeft);
      await _sendCombo(tester, LogicalKeyboardKey.arrowRight);
      expect(tester.takeException(), isNull);

      ctrl.selectNode(floatingId);
      await tester.pumpAndSettle();
      await _sendCombo(tester, LogicalKeyboardKey.arrowLeft);
      await _sendCombo(tester, LogicalKeyboardKey.arrowRight);
      expect(tester.takeException(), isNull);
    },
  );
}
