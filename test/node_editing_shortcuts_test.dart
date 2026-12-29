import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/node_palette.dart';
import 'package:exmind/ui/left_global_sidebar.dart';
import 'package:exmind/ui/node_inspector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _MemStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> _projects = <String, MindMapProject>{};
  final Map<String, NodeChatHistory> _chats = <String, NodeChatHistory>{};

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

const Color _kFallbackPrimary = Color(0xFF111827);

Future<MindMapController> _pumpWorkbench(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(1440, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  await tester.pumpWidget(ExMindApp(storage: _MemStorage()));
  await tester.pumpAndSettle();

  return tester.widget<MindMapCanvas>(find.byType(MindMapCanvas)).controller;
}

Future<void> _sendRawCombo(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  required PhysicalKeyboardKey physicalKey,
  bool ctrl = false,
  bool shift = false,
  bool alt = false,
  String? character,
}) async {
  if (ctrl) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  if (alt) await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  final now = Duration.zero;
  HardwareKeyboard.instance.handleKeyEvent(
    KeyDownEvent(
      physicalKey: physicalKey,
      logicalKey: key,
      character: character,
      timeStamp: now,
    ),
  );
  HardwareKeyboard.instance.handleKeyEvent(
    KeyUpEvent(
      physicalKey: physicalKey,
      logicalKey: key,
      timeStamp: now,
    ),
  );
  if (alt) await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (ctrl) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

Future<void> _sendCombo(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool ctrl = false,
  bool shift = false,
  bool alt = false,
  PhysicalKeyboardKey? physicalKey,
  String? character,
}) async {
  if (ctrl) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  if (alt) await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  await tester.sendKeyDownEvent(
    key,
    physicalKey: physicalKey,
    character: character,
  );
  await tester.sendKeyUpEvent(key, physicalKey: physicalKey);
  if (alt) await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (ctrl) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

Future<void> _sendPrintable(
  WidgetTester tester,
  LogicalKeyboardKey key,
  String character, {
  PhysicalKeyboardKey? physicalKey,
  bool shift = false,
}) async {
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyDownEvent(
    key,
    physicalKey: physicalKey,
    character: character,
  );
  await tester.sendKeyUpEvent(key, physicalKey: physicalKey);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pumpAndSettle();
}

Finder _canvasTextFieldFinder() => find.descendant(
      of: find.byType(MindMapCanvas),
      matching: find.byType(TextField),
    );

void main() {
  group('节点编辑快捷键与样式稳定性 E2E 测试', () {
    testWidgets('Alt+↓ / Alt+↑ 连续重排分支后颜色与自定义样式仍绑定原节点，且一步撤销恢复', (tester) async {
      final ctrl = await _pumpWorkbench(tester);
      ctrl.updateCanvasStyle(
        (cs) => cs.copyWith(structure: MapStructure.logicRight),
      );
      ctrl.updateNodeStyle(
        'stage_1',
        (s) => s.copyWith(
          shape: NodeShape.hexagon,
          fillColorHex: '#DBEAFE',
          fontSize: 16.0,
        ),
      );
      await tester.pumpAndSettle();

      final before = ctrl.activeProject!;
      final color1 =
          NodePalette.resolveBranchColor(before, 'stage_1', _kFallbackPrimary);
      final color2 =
          NodePalette.resolveBranchColor(before, 'stage_2', _kFallbackPrimary);
      final color3 =
          NodePalette.resolveBranchColor(before, 'stage_3', _kFallbackPrimary);
      final child1Color =
          NodePalette.resolveBranchColor(before, 's1_t1', _kFallbackPrimary);
      final initialOrder =
          List<String>.from(before.nodes['root']!.childrenIds);

      ctrl.selectNode('stage_1');
      await tester.pumpAndSettle();

      await _sendCombo(tester, LogicalKeyboardKey.arrowDown, alt: true);
      expect(
        ctrl.activeProject!.nodes['root']!.childrenIds,
        <String>['stage_2', 'stage_1', 'stage_3'],
      );
      await _sendCombo(tester, LogicalKeyboardKey.arrowDown, alt: true);
      expect(
        ctrl.activeProject!.nodes['root']!.childrenIds,
        <String>['stage_2', 'stage_3', 'stage_1'],
      );

      final afterDown = ctrl.activeProject!;
      expect(
        NodePalette.resolveBranchColor(afterDown, 'stage_1', _kFallbackPrimary),
        color1,
      );
      expect(
        NodePalette.resolveBranchColor(afterDown, 'stage_2', _kFallbackPrimary),
        color2,
      );
      expect(
        NodePalette.resolveBranchColor(afterDown, 'stage_3', _kFallbackPrimary),
        color3,
      );
      expect(
        NodePalette.resolveBranchColor(afterDown, 's1_t1', _kFallbackPrimary),
        child1Color,
      );
      expect(afterDown.nodes['stage_1']!.style.shape, NodeShape.hexagon);
      expect(afterDown.nodes['stage_1']!.style.fillColorHex, '#DBEAFE');
      expect(afterDown.nodes['stage_1']!.style.fontSize, 16);

      await _sendCombo(tester, LogicalKeyboardKey.arrowUp, alt: true);
      expect(
        ctrl.activeProject!.nodes['root']!.childrenIds,
        <String>['stage_2', 'stage_1', 'stage_3'],
      );
      expect(
        NodePalette.resolveBranchColor(
          ctrl.activeProject!,
          'stage_1',
          _kFallbackPrimary,
        ),
        color1,
      );

      // 撤销一步回到 stage_2, stage_3, stage_1，再撤销两次回到初始顺序
      await _sendCombo(tester, LogicalKeyboardKey.keyZ, ctrl: true);
      expect(
        ctrl.activeProject!.nodes['root']!.childrenIds,
        <String>['stage_2', 'stage_3', 'stage_1'],
      );
      await _sendCombo(tester, LogicalKeyboardKey.keyZ, ctrl: true);
      await _sendCombo(tester, LogicalKeyboardKey.keyZ, ctrl: true);
      expect(ctrl.activeProject!.nodes['root']!.childrenIds, initialOrder);
      expect(
        NodePalette.resolveBranchColor(
          ctrl.activeProject!,
          'stage_1',
          _kFallbackPrimary,
        ),
        color1,
      );
    });

    testWidgets('Tab 样式继承、多选以主选为准与根节点不继承实心胶囊样式', (tester) async {
      final ctrl = await _pumpWorkbench(tester);

      // 1) 单选自定义样式节点 + Tab：继承外观，不继承 emoji / fixedWidth / isTask
      ctrl.updateNodeStyle(
        's1_t1',
        (s) => s.copyWith(
          shape: NodeShape.diamond,
          fillMode: NodeFillMode.solid,
          fillColorHex: '#FEE2E2',
          borderStyle: NodeBorderStyle.dashed,
          borderColorHex: '#DC2626',
          borderWidth: NodeLineWeight.thick,
          fontSize: 18.0,
          textColorHex: '#991B1B',
          branchEndpoint: BranchEndpointStyle.arrow,
          branchTapered: true,
          emoji: '🔥',
          fixedWidth: 260.0,
        ),
      );
      ctrl.selectNode('s1_t1');
      await tester.pumpAndSettle();

      await _sendCombo(tester, LogicalKeyboardKey.tab);
      final childFromStyledId = ctrl.selectedNodeId!;
      final childFromStyled = ctrl.activeProject!.nodes[childFromStyledId]!;
      expect(childFromStyled.parentId, 's1_t1');
      expect(childFromStyled.style.shape, NodeShape.diamond);
      expect(childFromStyled.style.fillMode, NodeFillMode.solid);
      expect(childFromStyled.style.fillColorHex, '#FEE2E2');
      expect(childFromStyled.style.borderStyle, NodeBorderStyle.dashed);
      expect(childFromStyled.style.borderColorHex, '#DC2626');
      expect(childFromStyled.style.borderWidth, NodeLineWeight.thick);
      expect(childFromStyled.style.fontSize, 18);
      expect(childFromStyled.style.textColorHex, '#991B1B');
      expect(childFromStyled.style.branchEndpoint, BranchEndpointStyle.arrow);
      expect(childFromStyled.style.branchTapered, isTrue);
      expect(childFromStyled.style.emoji, isNull);
      expect(childFromStyled.style.fixedWidth, isNull);
      expect(childFromStyled.isTask, isFalse);

      // 提交退出编辑模式
      await _sendCombo(tester, LogicalKeyboardKey.escape);

      // 2) 多选两个不同样式节点（A 红 18px，B 蓝 12px，主选 B）+ Tab -> 在 B 下建 1 个继承 B 的子节点
      ctrl.updateNodeStyle(
        's1_t2',
        (s) => s.copyWith(
          fillColorHex: '#FF0000',
          fontSize: 18.0,
        ),
      );
      ctrl.updateNodeStyle(
        's1_t3',
        (s) => s.copyWith(
          fillColorHex: '#0000FF',
          fontSize: 12.0,
        ),
      );
      ctrl.selectNode('s1_t2');
      ctrl.toggleNodeSelection('s1_t3');
      expect(ctrl.selectedCount, 2);
      expect(ctrl.selectedNodeId, 's1_t3');
      final beforeCount = ctrl.activeProject!.nodes.length;
      await tester.pumpAndSettle();

      await _sendCombo(tester, LogicalKeyboardKey.tab);
      expect(ctrl.activeProject!.nodes.length, beforeCount + 1);
      final multiChild = ctrl.activeProject!.nodes[ctrl.selectedNodeId!]!;
      expect(multiChild.parentId, 's1_t3');
      expect(multiChild.style.fillColorHex, '#0000FF');
      expect(multiChild.style.fontSize, 12);

      await _sendCombo(tester, LogicalKeyboardKey.escape);

      // 3) 根节点自定义实心胶囊 + Tab -> 不继承根节点实心胶囊
      ctrl.updateNodeStyle(
        'root',
        (s) => s.copyWith(
          variant: NodeCardVariant.solidEmphasis,
          shape: NodeShape.capsule,
          fillMode: NodeFillMode.solid,
          fillColorHex: '#111827',
        ),
      );
      ctrl.selectNode('root');
      await tester.pumpAndSettle();

      await _sendCombo(tester, LogicalKeyboardKey.tab);
      final rootChild = ctrl.activeProject!.nodes[ctrl.selectedNodeId!]!;
      expect(rootChild.parentId, 'root');
      expect(rootChild.style.variant, isNull);
      expect(rootChild.style.shape, isNull);
      expect(rootChild.style.fillMode, isNull);
      expect(rootChild.style.fillColorHex, isNull);
      expect(rootChild.style.branchColorSlot, isNotNull);
    });

    testWidgets('行内编辑按 Tab 提交当前标题并连续新建子节点进入编辑', (tester) async {
      final ctrl = await _pumpWorkbench(tester);
      ctrl.updateNodeStyle(
        'stage_1',
        (s) => s.copyWith(
          shape: NodeShape.capsule,
          fillColorHex: '#DCFCE7',
        ),
      );
      ctrl.selectNode('stage_1');
      await tester.pumpAndSettle();

      await _sendCombo(tester, LogicalKeyboardKey.f2);
      expect(_canvasTextFieldFinder(), findsOneWidget);
      await tester.enterText(_canvasTextFieldFinder(), '模块A');
      await tester.pump();

      await _sendCombo(tester, LogicalKeyboardKey.tab);
      expect(ctrl.activeProject!.nodes['stage_1']!.title, '模块A');
      final newChildId = ctrl.editingNodeId;
      expect(newChildId, isNotNull);
      expect(newChildId, isNot('stage_1'));
      final newChild = ctrl.activeProject!.nodes[newChildId!]!;
      expect(newChild.parentId, 'stage_1');
      expect(newChild.style.shape, NodeShape.capsule);
      expect(newChild.style.fillColorHex, '#DCFCE7');

      final childFieldFinder = _canvasTextFieldFinder();
      expect(childFieldFinder, findsOneWidget);
      final childEditable = tester.widget<EditableText>(
        find.descendant(
          of: childFieldFinder,
          matching: find.byType(EditableText),
        ),
      );
      expect(childEditable.focusNode.hasFocus, isTrue);

      await tester.enterText(childFieldFinder, '子任务1');
      await tester.pump();
      await _sendCombo(tester, LogicalKeyboardKey.enter);
      expect(ctrl.isEditing, isFalse);
      expect(ctrl.activeProject!.nodes[newChildId]!.title, '子任务1');
    });

    testWidgets('选中节点直接打字替换原标题、Esc 无损还原以及多选与 Space/IME 防护', (tester) async {
      final ctrl = await _pumpWorkbench(tester);
      final originalTitle = ctrl.activeProject!.nodes['stage_1']!.title;
      ctrl.selectNode('stage_1');
      await tester.pumpAndSettle();

      // 1) 直接输入 printable 'X' -> 替换进入编辑且光标折叠在末尾
      await _sendPrintable(tester, LogicalKeyboardKey.keyX, 'X');
      expect(ctrl.editingNodeId, 'stage_1');
      expect(ctrl.editingReplaceInitialText, 'X');
      final field = tester.widget<TextField>(_canvasTextFieldFinder());
      expect(field.controller!.text, 'X');
      expect(field.controller!.selection, const TextSelection.collapsed(offset: 1));

      // 按 Esc 取消 -> 原标题 100% 保留且无多余撤销步
      await _sendCombo(tester, LogicalKeyboardKey.escape);
      expect(ctrl.isEditing, isFalse);
      expect(ctrl.activeProject!.nodes['stage_1']!.title, originalTitle);
      expect(ctrl.canUndo, isFalse);

      // 2) 直接输入 'A' -> 继续输入 'ABC' -> Enter 提交 -> Ctrl+Z 恢复原标题
      await _sendPrintable(tester, LogicalKeyboardKey.keyA, 'A');
      expect(tester.widget<TextField>(_canvasTextFieldFinder()).controller!.text, 'A');
      await tester.enterText(_canvasTextFieldFinder(), 'ABC');
      await tester.pump();
      await _sendCombo(tester, LogicalKeyboardKey.enter);
      expect(ctrl.isEditing, isFalse);
      expect(ctrl.activeProject!.nodes['stage_1']!.title, 'ABC');
      expect(ctrl.canUndo, isTrue);

      await _sendCombo(tester, LogicalKeyboardKey.keyZ, ctrl: true);
      expect(ctrl.activeProject!.nodes['stage_1']!.title, originalTitle);

      // 3) Windows 中文 IME Process 键启动 -> 清空并进入编辑
      await _sendRawCombo(
        tester,
        LogicalKeyboardKey.process,
        physicalKey: PhysicalKeyboardKey.lang1,
      );
      expect(ctrl.editingNodeId, 'stage_1');
      expect(ctrl.editingReplaceInitialText, '');
      expect(tester.widget<TextField>(_canvasTextFieldFinder()).controller!.text, '');
      await _sendCombo(tester, LogicalKeyboardKey.escape);
      expect(ctrl.activeProject!.nodes['stage_1']!.title, originalTitle);

      // 4) 多选时打字被安全忽略
      final title2 = ctrl.activeProject!.nodes['stage_2']!.title;
      ctrl.selectNode('stage_1');
      ctrl.toggleNodeSelection('stage_2');
      await tester.pumpAndSettle();
      await _sendPrintable(tester, LogicalKeyboardKey.keyZ, 'Z');
      expect(ctrl.isEditing, isFalse);
      expect(ctrl.activeProject!.nodes['stage_1']!.title, originalTitle);
      expect(ctrl.activeProject!.nodes['stage_2']!.title, title2);

      // 5) 非任务节点按 Space 不触发打字覆盖
      ctrl.selectNode('stage_1');
      await tester.pumpAndSettle();
      await _sendPrintable(tester, LogicalKeyboardKey.space, ' ');
      expect(ctrl.isEditing, isFalse);
      expect(ctrl.activeProject!.nodes['stage_1']!.title, originalTitle);

      // 6) 任务节点按 Space 切换完成状态而不触发打字覆盖
      ctrl.selectNode('s1_t3');
      final wasDone = ctrl.activeProject!.nodes['s1_t3']!.isDone;
      final taskTitle = ctrl.activeProject!.nodes['s1_t3']!.title;
      await tester.pumpAndSettle();
      await _sendPrintable(tester, LogicalKeyboardKey.space, ' ');
      expect(ctrl.isEditing, isFalse);
      expect(ctrl.activeProject!.nodes['s1_t3']!.isDone, !wasDone);
      expect(ctrl.activeProject!.nodes['s1_t3']!.title, taskTitle);
    });

    testWidgets('选中态与行内编辑态的格式快捷键、字号调整与 Ctrl+Shift+Space 清除样式',
        (tester) async {
      final ctrl = await _pumpWorkbench(tester);

      // --- 选中态单选格式化 ---
      ctrl.selectNode('stage_1');
      await tester.pumpAndSettle();
      final baseTitle = ctrl.activeProject!.nodes['stage_1']!.title;

      await _sendCombo(tester, LogicalKeyboardKey.keyB, ctrl: true);
      expect(ctrl.activeProject!.nodes['stage_1']!.title, '**$baseTitle**');
      await _sendCombo(tester, LogicalKeyboardKey.keyB, ctrl: true);
      expect(ctrl.activeProject!.nodes['stage_1']!.title, baseTitle);

      await _sendCombo(tester, LogicalKeyboardKey.keyI, ctrl: true);
      expect(ctrl.activeProject!.nodes['stage_1']!.title, '*$baseTitle*');
      await _sendCombo(tester, LogicalKeyboardKey.keyI, ctrl: true);

      await _sendCombo(tester, LogicalKeyboardKey.keyU, ctrl: true);
      expect(ctrl.activeProject!.nodes['stage_1']!.title, '<u>$baseTitle</u>');
      await _sendCombo(tester, LogicalKeyboardKey.keyU, ctrl: true);

      await _sendCombo(
        tester,
        LogicalKeyboardKey.keyX,
        ctrl: true,
        shift: true,
      );
      expect(ctrl.activeProject!.nodes['stage_1']!.title, '~~$baseTitle~~');
      await _sendCombo(
        tester,
        LogicalKeyboardKey.keyX,
        ctrl: true,
        shift: true,
      );

      // 中文输入法下模拟 logicalKey 为中文符号但 physicalKey 为 backquote
      await _sendCombo(
        tester,
        LogicalKeyboardKey.intlYen,
        ctrl: true,
        physicalKey: PhysicalKeyboardKey.backquote,
      );
      expect(ctrl.activeProject!.nodes['stage_1']!.title, '`$baseTitle`');
      await _sendCombo(tester, LogicalKeyboardKey.backquote, ctrl: true);
      expect(ctrl.activeProject!.nodes['stage_1']!.title, baseTitle);

      // --- 选中态多选格式化 ---
      final t2 = ctrl.activeProject!.nodes['stage_2']!.title;
      ctrl.selectNode('stage_1');
      ctrl.toggleNodeSelection('stage_2');
      await tester.pumpAndSettle();
      await _sendCombo(tester, LogicalKeyboardKey.keyB, ctrl: true);
      expect(ctrl.activeProject!.nodes['stage_1']!.title, '**$baseTitle**');
      expect(ctrl.activeProject!.nodes['stage_2']!.title, '**$t2**');
      await _sendCombo(tester, LogicalKeyboardKey.keyB, ctrl: true);

      // --- 选中态字号调节（含中文 IME physicalKey 与 Ctrl+Shift+< / >）---
      ctrl.selectNode('stage_1');
      await tester.pumpAndSettle();
      await _sendRawCombo(
        tester,
        LogicalKeyboardKey.intlBackslash,
        ctrl: true,
        physicalKey: PhysicalKeyboardKey.bracketRight,
      );
      final grown1 = ctrl.activeProject!.nodes['stage_1']!.style.fontSize!;
      expect(grown1, greaterThan(13.5));

      await _sendCombo(
        tester,
        LogicalKeyboardKey.period,
        ctrl: true,
        shift: true,
      );
      final grown2 = ctrl.activeProject!.nodes['stage_1']!.style.fontSize!;
      expect(grown2, greaterThan(grown1));

      await _sendCombo(
        tester,
        LogicalKeyboardKey.bracketLeft,
        ctrl: true,
        physicalKey: PhysicalKeyboardKey.bracketLeft,
      );
      expect(ctrl.activeProject!.nodes['stage_1']!.style.fontSize, grown1);

      await _sendCombo(
        tester,
        LogicalKeyboardKey.comma,
        ctrl: true,
        shift: true,
      );
      expect(ctrl.activeProject!.nodes['stage_1']!.style.fontSize, 13.0);

      // --- 行内编辑态：选区包裹/剥离、折叠光标与字号调节 ---
      await _sendCombo(tester, LogicalKeyboardKey.f2);
      final editor = tester.widget<TextField>(_canvasTextFieldFinder());
      editor.controller!.text = 'hello world';
      editor.controller!.selection =
          const TextSelection(baseOffset: 0, extentOffset: 5);
      await tester.pump();

      await _sendCombo(tester, LogicalKeyboardKey.keyB, ctrl: true);
      expect(editor.controller!.text, '**hello** world');
      // 再按一次解包
      await _sendCombo(tester, LogicalKeyboardKey.keyB, ctrl: true);
      expect(editor.controller!.text, 'hello world');

      await _sendCombo(
        tester,
        LogicalKeyboardKey.keyX,
        ctrl: true,
        shift: true,
      );
      expect(editor.controller!.text, '~~hello~~ world');
      await _sendCombo(
        tester,
        LogicalKeyboardKey.keyX,
        ctrl: true,
        shift: true,
      );
      await _sendCombo(tester, LogicalKeyboardKey.keyI, ctrl: true);
      expect(editor.controller!.text, '*hello* world');
      await _sendCombo(tester, LogicalKeyboardKey.keyI, ctrl: true);
      await _sendCombo(tester, LogicalKeyboardKey.keyU, ctrl: true);
      expect(editor.controller!.text, '<u>hello</u> world');
      await _sendCombo(tester, LogicalKeyboardKey.keyU, ctrl: true);
      await _sendCombo(tester, LogicalKeyboardKey.backquote, ctrl: true);
      expect(editor.controller!.text, '`hello` world');
      await _sendCombo(tester, LogicalKeyboardKey.backquote, ctrl: true);

      // 折叠光标插入空格式包裹并将光标置于中间
      editor.controller!.selection = const TextSelection.collapsed(offset: 11);
      await tester.pump();
      await _sendCombo(tester, LogicalKeyboardKey.keyB, ctrl: true);
      expect(editor.controller!.text, 'hello world****');
      expect(
        editor.controller!.selection,
        const TextSelection.collapsed(offset: 13),
      );

      // 行内编辑态调整字号
      final sizeBeforeInline =
          ctrl.activeProject!.nodes['stage_1']!.style.fontSize ?? 13.5;
      await _sendCombo(tester, LogicalKeyboardKey.bracketRight, ctrl: true);
      expect(
        ctrl.activeProject!.nodes['stage_1']!.style.fontSize!,
        greaterThan(sizeBeforeInline),
      );
      await _sendCombo(
        tester,
        LogicalKeyboardKey.comma,
        ctrl: true,
        shift: true,
      );
      expect(
        ctrl.activeProject!.nodes['stage_1']!.style.fontSize,
        sizeBeforeInline,
      );

      await _sendCombo(tester, LogicalKeyboardKey.escape);

      // --- Ctrl+Shift+Space 清除外观样式并保留自由主题 EdgeStyle.none 与槽位 ---
      final floatingId =
          ctrl.addFloatingNodeAt(const Offset(360, 220), startEdit: false)!;
      ctrl.updateNodeStyle(
        floatingId,
        (s) => s.copyWith(
          shape: NodeShape.hexagon,
          fillColorHex: '#DBEAFE',
          fontSize: 18.0,
          branchColorSlot: 3,
          edgeStyle: EdgeStyle.none,
        ),
      );
      ctrl.selectNode(floatingId);
      await tester.pumpAndSettle();

      await _sendCombo(
        tester,
        LogicalKeyboardKey.space,
        ctrl: true,
        shift: true,
      );
      final cleared = ctrl.activeProject!.nodes[floatingId]!;
      expect(cleared.style.shape, isNull);
      expect(cleared.style.fillColorHex, isNull);
      expect(cleared.style.fontSize, isNull);
      expect(cleared.style.edgeStyle, EdgeStyle.none);
      expect(cleared.style.branchColorSlot, 3);
      expect(cleared.isFloating, isTrue);

      await _sendCombo(tester, LogicalKeyboardKey.keyZ, ctrl: true);
      expect(
        ctrl.activeProject!.nodes[floatingId]!.style.shape,
        NodeShape.hexagon,
      );
    });

    testWidgets('大纲层级、扩选、升降级、备注聚焦、任务切换与左右面板对称开关', (tester) async {
      final ctrl = await _pumpWorkbench(tester);

      // 1) Shift+↑ / ↓ 围绕锚点扩展与收缩兄弟选区
      ctrl.selectNode('s1_t2');
      await tester.pumpAndSettle();
      await _sendCombo(tester, LogicalKeyboardKey.arrowDown, shift: true);
      expect(ctrl.selectedNodeIds.toSet(), <String>{'s1_t2', 's1_t3'});
      await _sendCombo(tester, LogicalKeyboardKey.arrowDown, shift: true);
      expect(ctrl.selectedNodeIds.toSet(), <String>{'s1_t2', 's1_t3', 's1_t4'});
      await _sendCombo(tester, LogicalKeyboardKey.arrowUp, shift: true);
      expect(ctrl.selectedNodeIds.toSet(), <String>{'s1_t2', 's1_t3'});

      // 2) Alt+Shift+← / → 多选升降级与边缘无操作、一步撤销
      await _sendCombo(
        tester,
        LogicalKeyboardKey.arrowRight,
        alt: true,
        shift: true,
      );
      expect(ctrl.activeProject!.nodes['s1_t2']!.parentId, 's1_t1');
      expect(ctrl.activeProject!.nodes['s1_t3']!.parentId, 's1_t1');

      await _sendCombo(
        tester,
        LogicalKeyboardKey.arrowLeft,
        alt: true,
        shift: true,
      );
      expect(ctrl.activeProject!.nodes['s1_t2']!.parentId, 'stage_1');
      expect(ctrl.activeProject!.nodes['s1_t3']!.parentId, 'stage_1');

      // 撤销恢复到 s1_t1 下，再撤销恢复初始
      await _sendCombo(tester, LogicalKeyboardKey.keyZ, ctrl: true);
      expect(ctrl.activeProject!.nodes['s1_t2']!.parentId, 's1_t1');
      await _sendCombo(tester, LogicalKeyboardKey.keyZ, ctrl: true);
      expect(ctrl.activeProject!.nodes['s1_t2']!.parentId, 'stage_1');

      // 单选第一个子节点时降级与根升级均为安全无操作
      ctrl.selectNode('s1_t1');
      await tester.pumpAndSettle();
      final undoBeforeNoop = ctrl.canUndo;
      await _sendCombo(
        tester,
        LogicalKeyboardKey.arrowRight,
        alt: true,
        shift: true,
      );
      expect(ctrl.activeProject!.nodes['s1_t1']!.parentId, 'stage_1');
      ctrl.selectNode('root');
      await tester.pumpAndSettle();
      await _sendCombo(
        tester,
        LogicalKeyboardKey.arrowLeft,
        alt: true,
        shift: true,
      );
      expect(ctrl.canUndo, undoBeforeNoop);

      // 3) Alt+Shift+1 / 2 / A（使用 Shift 后的符号逻辑键 + 物理数字键）
      await _sendRawCombo(
        tester,
        LogicalKeyboardKey.exclamation,
        alt: true,
        shift: true,
        physicalKey: PhysicalKeyboardKey.digit1,
      );
      expect(ctrl.activeProject!.nodes['stage_1']!.isCollapsed, isTrue);
      expect(ctrl.activeProject!.nodes['stage_2']!.isCollapsed, isTrue);
      expect(ctrl.activeProject!.nodes['stage_3']!.isCollapsed, isTrue);

      await _sendRawCombo(
        tester,
        LogicalKeyboardKey.at,
        alt: true,
        shift: true,
        physicalKey: PhysicalKeyboardKey.digit2,
      );
      expect(ctrl.activeProject!.nodes['stage_1']!.isCollapsed, isFalse);
      expect(ctrl.activeProject!.nodes['stage_2']!.isCollapsed, isFalse);

      // 先折叠后再 Alt+Shift+A 全部展开
      ctrl.toggleCollapse('stage_1');
      ctrl.toggleCollapse('stage_3');
      await tester.pumpAndSettle();
      await _sendCombo(
        tester,
        LogicalKeyboardKey.keyA,
        alt: true,
        shift: true,
      );
      expect(ctrl.activeProject!.nodes['stage_1']!.isCollapsed, isFalse);
      expect(ctrl.activeProject!.nodes['stage_3']!.isCollapsed, isFalse);

      // 4) Ctrl+Shift+9 批量切换任务开关
      ctrl.selectNode('stage_1');
      ctrl.toggleNodeSelection('stage_2');
      await tester.pumpAndSettle();
      expect(ctrl.activeProject!.nodes['stage_1']!.isTask, isFalse);
      expect(ctrl.activeProject!.nodes['stage_2']!.isTask, isFalse);
      await _sendCombo(
        tester,
        LogicalKeyboardKey.digit9,
        ctrl: true,
        shift: true,
        physicalKey: PhysicalKeyboardKey.digit9,
      );
      expect(ctrl.activeProject!.nodes['stage_1']!.isTask, isTrue);
      expect(ctrl.activeProject!.nodes['stage_2']!.isTask, isTrue);

      // 5) Ctrl+Shift+\ 切换右侧检查器，Ctrl+\ 切换左侧边栏
      expect(find.byType(NodeInspector), findsNothing);
      await _sendCombo(tester, LogicalKeyboardKey.backslash, ctrl: true, shift: true);
      expect(find.byType(NodeInspector), findsOneWidget);
      await _sendCombo(tester, LogicalKeyboardKey.backslash, ctrl: true, shift: true);
      expect(find.byType(NodeInspector), findsNothing);

      expect(find.byType(LeftGlobalSidebar), findsNothing);
      await _sendCombo(tester, LogicalKeyboardKey.backslash, ctrl: true);
      expect(find.byType(LeftGlobalSidebar), findsOneWidget);
      await _sendCombo(tester, LogicalKeyboardKey.backslash, ctrl: true);
      expect(find.byType(LeftGlobalSidebar), findsNothing);

      // 6) Ctrl+Alt+M 打开右侧检查器详情页并聚焦备注编辑器
      ctrl.selectNode('stage_1');
      await tester.pumpAndSettle();
      await _sendCombo(
        tester,
        LogicalKeyboardKey.keyM,
        ctrl: true,
        alt: true,
      );
      // 额外 pump 等待 Scrollable.ensureVisible 动画与 postFrame focus
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(find.byType(NodeInspector), findsOneWidget);
      final primaryFocus = FocusManager.instance.primaryFocus;
      expect(primaryFocus, isNotNull);
      final focusCtx = primaryFocus!.context;
      expect(focusCtx, isNotNull);
      expect(
        focusCtx!.findAncestorWidgetOfExactType<NodeInspector>(),
        isNotNull,
      );
      expect(
        focusCtx.findAncestorWidgetOfExactType<AetherTextArea>(),
        isNotNull,
      );
    });
  });
}
