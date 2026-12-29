import 'package:exmind/canvas/markdown_node_content.dart';
import 'package:exmind/canvas/tree_layout_engine.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/node_palette.dart';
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

Future<MindMapController> _makeController() async {
  final controller = MindMapController(
    storage: _MemStorage(),
    persistAppearance: false,
  );
  addTearDown(controller.dispose);
  await controller.initialize();
  return controller;
}

const Color _kRootPrimary = Color(0xFF111827);

void main() {
  group('NodeStyle 序列化与纯函数', () {
    test('branchColorSlot 支持 JSON 往返且兼容旧版缺失字段', () {
      const style = NodeStyle(
        shape: NodeShape.diamond,
        branchColorSlot: 4,
      );
      final json = style.toJson();
      expect(json['branchColorSlot'], 4);
      expect(NodeStyle.fromJson(json), style);

      final legacy = NodeStyle.fromJson(const <String, dynamic>{
        'shape': 'capsule',
      });
      expect(legacy.branchColorSlot, isNull);
      expect(legacy.shape, NodeShape.capsule);
    });

    test('inheritedForNewNode、resetVisualStylePreservingStructure 与 appliedFromStyleSource', () {
      const rich = NodeStyle(
        variant: NodeCardVariant.solidEmphasis,
        accentColorHex: '#2563EB',
        emoji: '🔥',
        fontSize: 18,
        borderRadius: 12,
        widthTier: NodeWidthTier.wide,
        edgeStyle: EdgeStyle.none,
        shape: NodeShape.hexagon,
        fillMode: NodeFillMode.solid,
        fillColorHex: '#DBEAFE',
        borderStyle: NodeBorderStyle.dashed,
        borderColorHex: '#1D4ED8',
        borderWidth: NodeLineWeight.thick,
        fixedWidth: 260,
        fontWeightName: 'bold',
        textColorHex: '#1E3A8A',
        textAlign: NodeTextAlign.center,
        branchEndpoint: BranchEndpointStyle.arrow,
        branchLineWeight: NodeLineWeight.medium,
        branchTapered: true,
        branchColorHex: '#3B82F6',
        numberingStyle: NodeNumberingStyle.decimal,
        branchColorSlot: 2,
      );

      expect(rich.inheritedForNewNode(fromRoot: true).isEmpty, isTrue);

      final childStyle = rich.inheritedForNewNode(fromRoot: false);
      expect(childStyle.shape, NodeShape.hexagon);
      expect(childStyle.fillColorHex, '#DBEAFE');
      expect(childStyle.borderStyle, NodeBorderStyle.dashed);
      expect(childStyle.fontSize, 18);
      expect(childStyle.branchEndpoint, BranchEndpointStyle.arrow);
      expect(childStyle.branchTapered, isTrue);
      expect(childStyle.edgeStyle, isNull);
      expect(childStyle.emoji, isNull);
      expect(childStyle.fixedWidth, isNull);
      expect(childStyle.numberingStyle, isNull);
      expect(childStyle.branchColorSlot, isNull);

      final reset = rich.resetVisualStylePreservingStructure();
      expect(reset.edgeStyle, EdgeStyle.none);
      expect(reset.branchColorSlot, 2);
      expect(reset.shape, isNull);
      expect(reset.fillColorHex, isNull);
      expect(reset.emoji, isNull);

      const targetFloating = NodeStyle(
        edgeStyle: EdgeStyle.none,
        branchColorSlot: 5,
        emoji: '⭐',
      );
      final applied = targetFloating.appliedFromStyleSource(
        rich.copyWith(edgeStyle: EdgeStyle.orthogonal),
        targetIsFloating: true,
      );
      expect(applied.edgeStyle, EdgeStyle.none);
      expect(applied.branchColorSlot, 5);
      expect(applied.emoji, '⭐');
      expect(applied.shape, NodeShape.hexagon);
    });
  });

  group('分支配色稳定性与 S1–S7 同类修复', () {
    test('重排一级分支后各分支及子树颜色保持不变，切换色盘联动且保留显式覆盖', () async {
      final ctrl = await _makeController();
      // 切到逻辑图避免 mindMap 分边跳过，测试纯顺序连续重排
      ctrl.updateCanvasStyle(
        (cs) => cs.copyWith(structure: MapStructure.logicRight),
      );
      final before = ctrl.activeProject!;
      final c1 = NodePalette.resolveBranchColor(before, 'stage_1', _kRootPrimary);
      final c2 = NodePalette.resolveBranchColor(before, 'stage_2', _kRootPrimary);
      final c3 = NodePalette.resolveBranchColor(before, 'stage_3', _kRootPrimary);
      final c1Child = NodePalette.resolveBranchColor(before, 's1_t1', _kRootPrimary);
      expect(c1, isNot(equals(c2)));
      expect(c2, isNot(equals(c3)));
      expect(c1Child, equals(c1));

      // 为 stage_3 设置显式颜色覆盖，校验切换色盘时不丢失显式覆盖
      ctrl.updateNodeStyle(
        'stage_3',
        (s) => s.copyWith(accentColorHex: '#E11D48'),
      );
      final explicitC3 = NodePalette.resolveBranchColor(
        ctrl.activeProject!,
        'stage_3',
        _kRootPrimary,
      );
      expect(explicitC3, const Color(0xFFE11D48));

      expect(ctrl.reorderNode('stage_1', 1), isTrue);
      expect(ctrl.reorderNode('stage_1', 1), isTrue);
      final after = ctrl.activeProject!;
      expect(
        NodePalette.resolveBranchColor(after, 'stage_1', _kRootPrimary),
        c1,
      );
      expect(
        NodePalette.resolveBranchColor(after, 's1_t1', _kRootPrimary),
        c1,
      );
      expect(
        NodePalette.resolveBranchColor(after, 'stage_2', _kRootPrimary),
        c2,
      );
      expect(
        NodePalette.resolveBranchColor(after, 'stage_3', _kRootPrimary),
        const Color(0xFFE11D48),
      );

      // 切换彩虹色盘：槽位绑定分支跟随新色盘更新，显式 hex 保持不变
      final palettes = NodePalette.rainbowPalettes;
      final currentPaletteId = after.canvasStyle.rainbowPaletteId;
      final altPalette = palettes.firstWhere((p) => p.id != currentPaletteId);
      ctrl.updateCanvasStyle(
        (cs) => cs.copyWith(rainbowPaletteId: altPalette.id),
      );
      final switched = ctrl.activeProject!;
      final slot1 = switched.nodes['stage_1']!.style.branchColorSlot!;
      expect(
        NodePalette.resolveBranchColor(switched, 'stage_1', _kRootPrimary),
        altPalette.colors[slot1 % altPalette.colors.length],
      );
      expect(
        NodePalette.resolveBranchColor(switched, 'stage_3', _kRootPrimary),
        const Color(0xFFE11D48),
      );
    });

    test('Tab 新增子节点继承视觉样式但排除结构与内容属性，根节点 Tab 不继承重胶囊', () async {
      final ctrl = await _makeController();
      ctrl.updateNodeStyle(
        ctrl.activeProject!.rootNodeId,
        (s) => s.copyWith(
          shape: NodeShape.capsule,
          fillMode: NodeFillMode.solid,
          fillColorHex: '#0F172A',
          emoji: '🧭',
        ),
      );
      final topId = ctrl.addChildNode(ctrl.activeProject!.rootNodeId)!;
      final topNode = ctrl.activeProject!.nodes[topId]!;
      expect(topNode.style.shape, isNull);
      expect(topNode.style.fillMode, isNull);
      expect(topNode.style.fillColorHex, isNull);
      expect(topNode.style.emoji, isNull);
      expect(topNode.style.branchColorSlot, isNotNull);

      ctrl.updateNodeStyle(
        'stage_1',
        (s) => s.copyWith(
          shape: NodeShape.parallelogram,
          fillMode: NodeFillMode.solid,
          fillColorHex: '#FEF3C7',
          borderStyle: NodeBorderStyle.dashed,
          borderColorHex: '#D97706',
          borderWidth: NodeLineWeight.thick,
          fontSize: 16.0,
          fontWeightName: 'bold',
          textColorHex: '#92400E',
          branchLineWeight: NodeLineWeight.thick,
          branchEndpoint: BranchEndpointStyle.dot,
          emoji: '🎯',
          fixedWidth: 280.0,
          numberingStyle: NodeNumberingStyle.roman,
        ),
      );
      ctrl.toggleTask('stage_1');
      ctrl.updateNodeDetails(nodeId: 'stage_1', note: '父节点备注', dueDate: '2026-12-31');

      final childId = ctrl.addChildNode('stage_1')!;
      final child = ctrl.activeProject!.nodes[childId]!;
      expect(child.style.shape, NodeShape.parallelogram);
      expect(child.style.fillMode, NodeFillMode.solid);
      expect(child.style.fillColorHex, '#FEF3C7');
      expect(child.style.borderStyle, NodeBorderStyle.dashed);
      expect(child.style.borderColorHex, '#D97706');
      expect(child.style.fontSize, 16);
      expect(child.style.branchEndpoint, BranchEndpointStyle.dot);
      expect(child.style.emoji, isNull);
      expect(child.style.fixedWidth, isNull);
      expect(child.style.numberingStyle, isNull);
      expect(child.style.edgeStyle, isNull);
      expect(child.isTask, isFalse);
      expect(child.note, isEmpty);
      expect(ctrl.editingReplaceInitialText, isNull);
    });

    test('S1：同级新建（含 Shift+Enter）继承外观、分配新色槽且不改变兄弟颜色与分边', () async {
      final ctrl = await _makeController();
      ctrl.updateCanvasStyle(
        (cs) => cs.copyWith(structure: MapStructure.mindMap),
      );
      final initial = ctrl.activeProject!;
      final c1 = NodePalette.resolveBranchColor(initial, 'stage_1', _kRootPrimary);
      final c2 = NodePalette.resolveBranchColor(initial, 'stage_2', _kRootPrimary);
      final c3 = NodePalette.resolveBranchColor(initial, 'stage_3', _kRootPrimary);

      ctrl.updateNodeStyle(
        'stage_1',
        (s) => s.copyWith(shape: NodeShape.hexagon, borderStyle: NodeBorderStyle.dashed),
      );
      final beforeLayout = const TreeLayoutEngine().compute(ctrl.activeProject!);
      final stage1Side = beforeLayout.branchSides['stage_1'];

      final siblingId = ctrl.addSiblingNode('stage_1', insertBefore: true)!;
      final after = ctrl.activeProject!;
      final sib = after.nodes[siblingId]!;
      expect(sib.style.shape, NodeShape.hexagon);
      expect(sib.style.borderStyle, NodeBorderStyle.dashed);
      expect(sib.style.branchColorSlot, isNotNull);
      expect(sib.branchSide, stage1Side);
      expect(NodePalette.resolveBranchColor(after, 'stage_1', _kRootPrimary), c1);
      expect(NodePalette.resolveBranchColor(after, 'stage_2', _kRootPrimary), c2);
      expect(NodePalette.resolveBranchColor(after, 'stage_3', _kRootPrimary), c3);
    });

    test('S2：resetNodeStyle 与 defaultStyle 预设保留自由节点 EdgeStyle.none 与色槽', () async {
      final ctrl = await _makeController();
      final floatId = ctrl.addFloatingNodeAt(const Offset(300, 120))!;
      ctrl.updateNodeStyle(
        floatId,
        (s) => s.copyWith(fillColorHex: '#FEE2E2', shape: NodeShape.diamond),
      );
      ctrl.resetNodeStyle(floatId);
      expect(ctrl.activeProject!.nodes[floatId]!.isFloating, isTrue);
      expect(ctrl.activeProject!.nodes[floatId]!.style.edgeStyle, EdgeStyle.none);
      expect(ctrl.activeProject!.nodes[floatId]!.style.fillColorHex, isNull);

      ctrl.applyTopicQuickPreset(floatId, TopicQuickPreset.important);
      ctrl.applyTopicQuickPreset(floatId, TopicQuickPreset.defaultStyle);
      expect(ctrl.activeProject!.nodes[floatId]!.isFloating, isTrue);
      expect(ctrl.activeProject!.nodes[floatId]!.style.fillColorHex, isNull);

      // 一级分支固化色槽后重置样式保留 branchColorSlot
      ctrl.updateCanvasStyle(
        (cs) => cs.copyWith(structure: MapStructure.logicRight),
      );
      ctrl.reorderNode('stage_1', 1);
      final slotBefore = ctrl.activeProject!.nodes['stage_1']!.style.branchColorSlot;
      expect(slotBefore, isNotNull);
      ctrl.updateNodeStyle('stage_1', (s) => s.copyWith(fillColorHex: '#DBEAFE'));
      ctrl.resetNodeStyle('stage_1');
      expect(
        ctrl.activeProject!.nodes['stage_1']!.style.branchColorSlot,
        slotBefore,
      );
      expect(ctrl.activeProject!.nodes['stage_1']!.style.fillColorHex, isNull);
    });

    test('S3：删除单节点或多选节点不引发颜色漂移并同步清理悬空标注', () async {
      final ctrl = await _makeController();
      final base = ctrl.activeProject!;
      final c2 = NodePalette.resolveBranchColor(base, 'stage_2', _kRootPrimary);
      final c3 = NodePalette.resolveBranchColor(base, 'stage_3', _kRootPrimary);

      final relId = ctrl.addRelationship('stage_1', 'stage_2', label: '依赖');
      final bndId = ctrl.addBoundaryForNodes(const <String>['stage_1', 'stage_2']);
      final sumId = ctrl.addSummaryForNodes(const <String>['stage_1', 'stage_2']);
      expect(relId, isNotNull);
      expect(bndId, isNotNull);
      expect(sumId, isNotNull);

      expect(ctrl.deleteNode('stage_1'), isTrue);
      final afterDelete = ctrl.activeProject!;
      expect(NodePalette.resolveBranchColor(afterDelete, 'stage_2', _kRootPrimary), c2);
      expect(NodePalette.resolveBranchColor(afterDelete, 'stage_3', _kRootPrimary), c3);
      expect(afterDelete.relationships, isEmpty);
      expect(afterDelete.boundaries.single.nodeIds, const <String>['stage_2']);
      expect(afterDelete.summaries.single.childIds, const <String>['stage_2']);

      // 一步撤销完整恢复标注与被删节点
      ctrl.undo();
      final undone = ctrl.activeProject!;
      expect(undone.nodes.containsKey('stage_1'), isTrue);
      expect(undone.relationships.length, 1);

      // 批量删除同样保持剩余分支颜色并清理标注
      ctrl.setSelectedNodes(const <String>{'stage_1', 'stage_2'}, primaryId: 'stage_1');
      expect(ctrl.deleteSelectedNodes(), isTrue);
      final afterMulti = ctrl.activeProject!;
      expect(NodePalette.resolveBranchColor(afterMulti, 'stage_3', _kRootPrimary), c3);
      expect(afterMulti.relationships, isEmpty);
      expect(afterMulti.boundaries, isEmpty);
      expect(afterMulti.summaries, isEmpty);
    });

    test('S4：detachNodesToFloating 与 moveNode 保持原分支色且不推移兄弟色', () async {
      final ctrl = await _makeController();
      final base = ctrl.activeProject!;
      final c1 = NodePalette.resolveBranchColor(base, 'stage_1', _kRootPrimary);
      final c2 = NodePalette.resolveBranchColor(base, 'stage_2', _kRootPrimary);
      final c3 = NodePalette.resolveBranchColor(base, 'stage_3', _kRootPrimary);

      expect(
        ctrl.detachNodesToFloating(const <String>['stage_1']),
        isTrue,
      );
      final detached = ctrl.activeProject!;
      expect(detached.nodes['stage_1']!.isFloating, isTrue);
      expect(NodePalette.resolveBranchColor(detached, 'stage_1', _kRootPrimary), c1);
      expect(NodePalette.resolveBranchColor(detached, 'stage_2', _kRootPrimary), c2);
      expect(NodePalette.resolveBranchColor(detached, 'stage_3', _kRootPrimary), c3);

      // 将二级节点移动到根节点直下，应保留其原分支槽位且不影响兄弟颜色
      final s2ChildColor = NodePalette.resolveBranchColor(
        ctrl.activeProject!,
        's2_t1',
        _kRootPrimary,
      );
      expect(
        ctrl.moveNode('s2_t1', ctrl.activeProject!.rootNodeId, DropZone.inside),
        isTrue,
      );
      final moved = ctrl.activeProject!;
      expect(NodePalette.resolveBranchColor(moved, 's2_t1', _kRootPrimary), s2ChildColor);
      expect(NodePalette.resolveBranchColor(moved, 'stage_3', _kRootPrimary), c3);
    });

    test('S5：insertParentNode 与 removeNodeKeepingChildren 保持 branchSide 与色槽', () async {
      final ctrl = await _makeController();
      ctrl.updateCanvasStyle(
        (cs) => cs.copyWith(structure: MapStructure.mindMap),
      );
      final base = ctrl.activeProject!;
      final c1 = NodePalette.resolveBranchColor(base, 'stage_1', _kRootPrimary);
      final c2 = NodePalette.resolveBranchColor(base, 'stage_2', _kRootPrimary);
      final baseLayout = const TreeLayoutEngine().compute(base);
      final side1 = baseLayout.branchSides['stage_1'];

      final wrapperId = ctrl.insertParentNode('stage_1', startEdit: false)!;
      final wrapped = ctrl.activeProject!;
      expect(wrapped.nodes[wrapperId]!.branchSide, side1);
      expect(NodePalette.resolveBranchColor(wrapped, wrapperId, _kRootPrimary), c1);
      expect(NodePalette.resolveBranchColor(wrapped, 'stage_1', _kRootPrimary), c1);
      expect(wrapped.nodes['stage_1']!.branchSide, isNull);
      expect(wrapped.nodes['stage_1']!.style.branchColorSlot, isNull);
      expect(NodePalette.resolveBranchColor(wrapped, 'stage_2', _kRootPrimary), c2);

      expect(ctrl.removeNodeKeepingChildren(wrapperId), isTrue);
      final unwrapped = ctrl.activeProject!;
      expect(unwrapped.nodes['stage_1']!.branchSide, side1);
      expect(NodePalette.resolveBranchColor(unwrapped, 'stage_1', _kRootPrimary), c1);
      expect(NodePalette.resolveBranchColor(unwrapped, 'stage_2', _kRootPrimary), c2);
    });

    test('S6：pasteNodeStyleToNodes 与 applyStyleToSubtree 保护自由态与目标色槽', () async {
      final ctrl = await _makeController();
      final floatId = ctrl.addFloatingNodeAt(const Offset(260, 80))!;
      ctrl.updateNodeStyle(
        floatId,
        (s) => s.copyWith(shape: NodeShape.ellipse, fillColorHex: '#DBEAFE'),
      );
      ctrl.reorderNode('stage_1', 1); // 固化槽位
      final slot1 = ctrl.activeProject!.nodes['stage_1']!.style.branchColorSlot;

      expect(ctrl.copyNodeStyle(floatId), isTrue);
      expect(ctrl.pasteNodeStyleToNodes(const <String>['stage_1']), 1);
      final target = ctrl.activeProject!.nodes['stage_1']!;
      expect(target.isFloating, isFalse);
      expect(target.style.edgeStyle, isNull);
      expect(target.style.shape, NodeShape.ellipse);
      expect(target.style.branchColorSlot, slot1);

      // 反向把普通节点样式同步给挂在下面的自由子节点，仍保护其 EdgeStyle.none 与色槽
      final floatChildId = ctrl.addChildNode('stage_1', startEdit: false)!;
      ctrl.updateNodeStyle(
        floatChildId,
        (s) => s.copyWith(edgeStyle: EdgeStyle.none, branchColorSlot: 6, emoji: '🚀'),
      );
      ctrl.applyStyleToSubtree('stage_1');
      final fc = ctrl.activeProject!.nodes[floatChildId]!;
      expect(fc.style.edgeStyle, EdgeStyle.none);
      expect(fc.style.branchColorSlot, 6);
      expect(fc.style.emoji, '🚀');
    });

    test('S7：mindMap 模式重排一级分支不会把其他分支挤到对侧', () async {
      final ctrl = await _makeController();
      ctrl.updateCanvasStyle(
        (cs) => cs.copyWith(structure: MapStructure.mindMap),
      );
      // 补足 4 个一级分支确保左右两侧均有节点
      ctrl.addChildNode(ctrl.activeProject!.rootNodeId, startEdit: false);
      final layoutBefore = const TreeLayoutEngine().compute(ctrl.activeProject!);
      final sidesBefore = Map<String, int>.from(layoutBefore.branchSides);
      final rootChildren = ctrl.activeProject!.rootNode!.childrenIds;
      final rightBranches = rootChildren
          .where((id) => (sidesBefore[id] ?? 1) > 0)
          .toList();
      final leftBranches = rootChildren
          .where((id) => (sidesBefore[id] ?? 1) < 0)
          .toList();
      expect(rightBranches.length, greaterThanOrEqualTo(2));
      expect(leftBranches, isNotEmpty);

      expect(ctrl.reorderNode(rightBranches.first, 1), isTrue);
      final layoutAfter = const TreeLayoutEngine().compute(ctrl.activeProject!);
      for (final id in rootChildren) {
        expect(layoutAfter.branchSides[id], sidesBefore[id]);
      }
      // 已在同侧顶端再上移应返回 false
      expect(ctrl.reorderNode(rightBranches[1], -1), isFalse);
    });
  });

  group('Stage 2 行内 Markdown 与编辑原语', () {
    test('MdInlineFormat.code 与 applyInlineMarkdownToTextSelection 全分支验证', () {
      // 整行切换行内代码且不误剥离 ``` 围栏
      final coded = toggleMarkdownFormat('函数名', MdInlineFormat.code);
      expect(coded, '`函数名`');
      expect(isMarkdownFormatActive(coded, MdInlineFormat.code), isTrue);
      expect(toggleMarkdownFormat(coded, MdInlineFormat.code), '函数名');

      final boldCode = toggleMarkdownFormat('**函数名**', MdInlineFormat.code);
      expect(boldCode, '**`函数名`**');
      expect(isMarkdownFormatActive(boldCode, MdInlineFormat.bold), isTrue);
      expect(isMarkdownFormatActive(boldCode, MdInlineFormat.code), isTrue);
      expect(toggleMarkdownFormat(boldCode, MdInlineFormat.code), '**函数名**');

      const fenced = '```dart\nfinal a = 1;\n```';
      expect(isMarkdownFormatActive(fenced, MdInlineFormat.code), isFalse);
      expect(toggleMarkdownFormat(fenced, MdInlineFormat.code), fenced);

      // 折叠光标插入与删除空标记对
      final inserted = applyInlineMarkdownToTextSelection(
        const TextEditingValue(
          text: 'ab',
          selection: TextSelection.collapsed(offset: 1),
        ),
        MdInlineFormat.code,
      );
      expect(inserted.text, 'a``b');
      expect(inserted.selection, const TextSelection.collapsed(offset: 2));

      final removedEmpty = applyInlineMarkdownToTextSelection(
        inserted,
        MdInlineFormat.code,
      );
      expect(removedEmpty.text, 'ab');
      expect(removedEmpty.selection, const TextSelection.collapsed(offset: 1));

      // 选区外侧已有标记时剥离外侧并保持选区落在原文
      final unwrapOuter = applyInlineMarkdownToTextSelection(
        const TextEditingValue(
          text: 'hello **world**!',
          selection: TextSelection(baseOffset: 8, extentOffset: 13),
        ),
        MdInlineFormat.bold,
      );
      expect(unwrapOuter.text, 'hello world!');
      expect(
        unwrapOuter.selection,
        const TextSelection(baseOffset: 6, extentOffset: 11),
      );

      // 选区包含自身标记时剥离
      final unwrapInner = applyInlineMarkdownToTextSelection(
        const TextEditingValue(
          text: 'hello ~~old~~!',
          selection: TextSelection(baseOffset: 6, extentOffset: 13),
        ),
        MdInlineFormat.strikethrough,
      );
      expect(unwrapInner.text, 'hello old!');
      expect(
        unwrapInner.selection,
        const TextSelection(baseOffset: 6, extentOffset: 9),
      );

      // 对粗体选区内部应用斜体应升级为粗斜体而非破坏粗体
      final italicInsideBold = applyInlineMarkdownToTextSelection(
        const TextEditingValue(
          text: '**bold**',
          selection: TextSelection(baseOffset: 2, extentOffset: 6),
        ),
        MdInlineFormat.italic,
      );
      expect(italicInsideBold.text, '***bold***');
      expect(
        italicInsideBold.selection,
        const TextSelection(baseOffset: 3, extentOffset: 7),
      );

      // 再次对粗斜体内部应用斜体应降回粗体
      final backToBold = applyInlineMarkdownToTextSelection(
        italicInsideBold,
        MdInlineFormat.italic,
      );
      expect(backToBold.text, '**bold**');
      expect(
        backToBold.selection,
        const TextSelection(baseOffset: 2, extentOffset: 6),
      );
    });

    test('adjustNodeFontSize 支持单选、多选、上下限钳制与一步撤销', () async {
      final ctrl = await _makeController();
      expect(ctrl.adjustNodeFontSize('stage_1', 1), isTrue);
      expect(ctrl.activeProject!.nodes['stage_1']!.style.fontSize, 14.0);
      ctrl.undo();
      expect(ctrl.activeProject!.nodes['stage_1']!.style.fontSize, isNull);

      ctrl.setSelectedNodes(
        const <String>{'stage_1', 'stage_2'},
        primaryId: 'stage_1',
      );
      expect(ctrl.adjustNodeFontSize('stage_1', -1), isTrue);
      expect(ctrl.activeProject!.nodes['stage_1']!.style.fontSize, 13.0);
      expect(ctrl.activeProject!.nodes['stage_2']!.style.fontSize, 13.0);

      // 上限钳制
      ctrl.updateNodeStyle('stage_1', (s) => s.copyWith(fontSize: 36.0));
      ctrl.selectNode('stage_1');
      expect(ctrl.adjustNodeFontSize('stage_1', 1), isFalse);
      ctrl.updateNodeStyle('stage_1', (s) => s.copyWith(fontSize: 10.0));
      expect(ctrl.adjustNodeFontSize('stage_1', -1), isFalse);
    });

    test('promoteNode 与 demoteNode 支持单/多选、边界无操作、颜色稳定与一步撤销', () async {
      final ctrl = await _makeController();
      final c1 = NodePalette.resolveBranchColor(
        ctrl.activeProject!,
        'stage_1',
        _kRootPrimary,
      );

      // 一级节点无法再提升
      expect(ctrl.promoteNode('stage_1'), isFalse);
      // 首个同级无法降级
      expect(ctrl.demoteNode('s1_t1'), isFalse);

      // 二级节点多选提升到根节点下并保留原分支颜色
      ctrl.setSelectedNodes(const <String>{'s1_t1', 's1_t2'}, primaryId: 's1_t1');
      expect(ctrl.promoteNode('s1_t1'), isTrue);
      final promoted = ctrl.activeProject!;
      final rootChildren = promoted.rootNode!.childrenIds;
      final stage1Idx = rootChildren.indexOf('stage_1');
      expect(rootChildren[stage1Idx + 1], 's1_t1');
      expect(rootChildren[stage1Idx + 2], 's1_t2');
      expect(NodePalette.resolveBranchColor(promoted, 's1_t1', _kRootPrimary), c1);
      expect(NodePalette.resolveBranchColor(promoted, 's1_t2', _kRootPrimary), c1);
      expect(ctrl.selectedNodeIds, containsAll(const <String>['s1_t1', 's1_t2']));

      // 一步撤销
      ctrl.undo();
      expect(ctrl.activeProject!.nodes['s1_t1']!.parentId, 'stage_1');
      expect(ctrl.activeProject!.nodes['s1_t2']!.parentId, 'stage_1');

      // 多选降级：s1_t2 与 s1_t3 并入 s1_t1
      ctrl.setSelectedNodes(const <String>{'s1_t2', 's1_t3'}, primaryId: 's1_t2');
      expect(ctrl.demoteNode('s1_t2'), isTrue);
      final demoted = ctrl.activeProject!;
      expect(demoted.nodes['s1_t2']!.parentId, 's1_t1');
      expect(demoted.nodes['s1_t3']!.parentId, 's1_t1');
      expect(demoted.nodes['s1_t1']!.isCollapsed, isFalse);
      ctrl.undo();
      expect(ctrl.activeProject!.nodes['s1_t2']!.parentId, 'stage_1');
    });

    test('expandToLevel、extendSiblingSelection 与 editingReplaceInitialText', () async {
      final ctrl = await _makeController();
      // 创建三级节点用于验证展开层级
      final deepId = ctrl.addChildNode('s1_t1', startEdit: false)!;
      expect(ctrl.activeProject!.nodes[deepId]!.parentId, 's1_t1');

      expect(ctrl.expandToLevel(1), isTrue);
      expect(ctrl.activeProject!.rootNode!.isCollapsed, isFalse);
      expect(ctrl.activeProject!.nodes['stage_1']!.isCollapsed, isTrue);

      expect(ctrl.expandToLevel(2), isTrue);
      expect(ctrl.activeProject!.nodes['stage_1']!.isCollapsed, isFalse);
      expect(ctrl.activeProject!.nodes['s1_t1']!.isCollapsed, isTrue);

      expect(ctrl.expandToLevel(9), isTrue);
      expect(ctrl.activeProject!.nodes['s1_t1']!.isCollapsed, isFalse);
      expect(ctrl.expandToLevel(9), isFalse);

      // Shift+↑/↓ 跨锚点扩选与缩回
      ctrl.selectNode('s1_t1');
      expect(ctrl.extendSiblingSelection(1), isTrue);
      expect(ctrl.selectedNodeIds, const <String>{'s1_t1', 's1_t2'});
      expect(ctrl.selectedNodeId, 's1_t2');
      expect(ctrl.extendSiblingSelection(1), isTrue);
      expect(ctrl.selectedNodeIds, const <String>{'s1_t1', 's1_t2', 's1_t3'});
      expect(ctrl.extendSiblingSelection(-1), isTrue);
      expect(ctrl.selectedNodeIds, const <String>{'s1_t1', 's1_t2'});
      expect(ctrl.extendSiblingSelection(-1), isTrue);
      expect(ctrl.selectedNodeIds, const <String>{'s1_t1'});
      expect(ctrl.extendSiblingSelection(-1), isFalse);

      // replaceInitialText 状态生命周期
      ctrl.startEditing('stage_1', replaceInitialText: 'a');
      expect(ctrl.editingNodeId, 'stage_1');
      expect(ctrl.editingReplaceInitialText, 'a');
      ctrl.stopEditing();
      expect(ctrl.editingNodeId, isNull);
      expect(ctrl.editingReplaceInitialText, isNull);

      ctrl.startEditing('stage_1', replaceInitialText: 'b');
      ctrl.clearSelection();
      expect(ctrl.editingReplaceInitialText, isNull);
    });
  });

  group('#19A 样式槽位清理、克隆稳定性与概要裁剪回归', () {
    test('demote/move/paste 至非根父节点时清除 branchColorSlot', () async {
      final ctrl = await _makeController();
      // 先触发固化色槽
      ctrl.updateCanvasStyle(
        (cs) => cs.copyWith(structure: MapStructure.logicRight),
      );
      ctrl.reorderNode('stage_1', 1);
      expect(
        ctrl.activeProject!.nodes['stage_2']!.style.branchColorSlot,
        isNotNull,
      );

      // demoteNode 将一级分支降级到前一个兄弟下 -> 清除 branchColorSlot
      final stage1Idx = ctrl.activeProject!.rootNode!.childrenIds.indexOf('stage_1');
      final firstChild = ctrl.activeProject!.rootNode!.childrenIds.first;
      final demoteTarget = ctrl.activeProject!.rootNode!.childrenIds[1];
      expect(stage1Idx, greaterThanOrEqualTo(0));
      ctrl.selectNode(demoteTarget);
      expect(ctrl.demoteNode(demoteTarget), isTrue);
      expect(
        ctrl.activeProject!.nodes[demoteTarget]!.parentId,
        firstChild,
      );
      expect(
        ctrl.activeProject!.nodes[demoteTarget]!.style.branchColorSlot,
        isNull,
      );
      ctrl.undo();

      // moveNode 将 stage_2 移入 stage_1 -> 清除 branchColorSlot
      expect(ctrl.moveNode('stage_2', 'stage_1', DropZone.inside), isTrue);
      expect(ctrl.activeProject!.nodes['stage_2']!.style.branchColorSlot, isNull);
      ctrl.undo();

      // pasteInternalSubtrees 将带色槽的一级节点粘贴到 stage_1 下 -> 清除 branchColorSlot
      ctrl.selectNode('stage_2');
      expect(ctrl.copySelectedNodes(), isNotNull);
      expect(ctrl.pasteInternalSubtrees(targetParentId: 'stage_1'), 1);
      final pastedId = ctrl.selectedNodeId!;
      expect(ctrl.activeProject!.nodes[pastedId]!.style.branchColorSlot, isNull);
    });

    test('duplicateSelectedNodes 保留兄弟颜色与分边并分配新色槽', () async {
      final ctrl = await _makeController();
      ctrl.updateCanvasStyle(
        (cs) => cs.copyWith(structure: MapStructure.mindMap),
      );
      final base = ctrl.activeProject!;
      final baseLayout = const TreeLayoutEngine().compute(base);
      final side1 = baseLayout.branchSides['stage_1'];
      final c1 = NodePalette.resolveBranchColor(base, 'stage_1', _kRootPrimary);
      final c2 = NodePalette.resolveBranchColor(base, 'stage_2', _kRootPrimary);
      final c3 = NodePalette.resolveBranchColor(base, 'stage_3', _kRootPrimary);

      ctrl.selectNode('stage_1');
      final clonedId = ctrl.duplicateSelectedNodes().single;
      final after = ctrl.activeProject!;
      final slot1 = after.nodes['stage_1']!.style.branchColorSlot;
      final slotClone = after.nodes[clonedId]!.style.branchColorSlot;
      expect(slot1, isNotNull);
      expect(slotClone, isNotNull);
      expect(slotClone, isNot(slot1));
      expect(after.nodes[clonedId]!.branchSide, side1);
      expect(NodePalette.resolveBranchColor(after, 'stage_1', _kRootPrimary), c1);
      expect(NodePalette.resolveBranchColor(after, 'stage_2', _kRootPrimary), c2);
      expect(NodePalette.resolveBranchColor(after, 'stage_3', _kRootPrimary), c3);
    });

    test('重挂/降级/提升/脱离时裁剪 MindSummary，且 removeNodeKeepingChildren 清除 freePosition', () async {
      final ctrl = await _makeController();
      final sumId = ctrl.addSummaryForNodes(const <String>['s1_t1', 's1_t2']);
      expect(sumId, isNotNull);

      // moveNode 将 s1_t1 移到 stage_2 下 -> 概要仅保留 s1_t2
      expect(ctrl.moveNode('s1_t1', 'stage_2', DropZone.inside), isTrue);
      expect(ctrl.activeProject!.summaries.single.childIds, const <String>['s1_t2']);
      ctrl.undo();

      // promoteNode 将 s1_t1 提升至根节点 -> 概要仅保留 s1_t2
      ctrl.selectNode('s1_t1');
      expect(ctrl.promoteNode('s1_t1'), isTrue);
      expect(ctrl.activeProject!.summaries.single.childIds, const <String>['s1_t2']);
      ctrl.undo();

      // demoteNode 将 s1_t2 降级到 s1_t1 下 -> 概要仅保留 s1_t1
      ctrl.selectNode('s1_t2');
      expect(ctrl.demoteNode('s1_t2'), isTrue);
      expect(ctrl.activeProject!.summaries.single.childIds, const <String>['s1_t1']);
      ctrl.undo();

      // detachNodesToFloating 将 s1_t1 转为自由节点 -> 概要仅保留 s1_t2
      expect(ctrl.detachNodesToFloating(const <String>['s1_t1']), isTrue);
      expect(ctrl.activeProject!.summaries.single.childIds, const <String>['s1_t2']);
      ctrl.undo();

      // moveNodes 传入重复项及父子同时存在时自动去重且剥离后代
      expect(
        ctrl.moveNodes(
          const <String>['stage_1', 's1_t1', 'stage_1'],
          'stage_2',
          DropZone.inside,
        ),
        isTrue,
      );
      expect(ctrl.activeProject!.nodes['stage_1']!.parentId, 'stage_2');
      expect(ctrl.activeProject!.nodes['s1_t1']!.parentId, 'stage_1');
      expect(
        ctrl.activeProject!.nodes['stage_2']!.childrenIds
            .where((id) => id == 'stage_1')
            .length,
        1,
      );
      ctrl.undo();

      // removeNodeKeepingChildren 提升自由子节点时清除 freePosition 防止跳变
      ctrl.beginFreeDrag('s1_t1', const Offset(100, 80));
      ctrl.updateFreePositionLive('s1_t1', const Offset(20, 10));
      ctrl.endFreeDrag();
      expect(ctrl.activeProject!.nodes['s1_t1']!.freePosition, isNotNull);
      expect(ctrl.removeNodeKeepingChildren('stage_1'), isTrue);
      expect(ctrl.activeProject!.nodes['s1_t1']!.parentId, ctrl.activeProject!.rootNodeId);
      expect(ctrl.activeProject!.nodes['s1_t1']!.freePosition, isNull);
    });
  });
}
