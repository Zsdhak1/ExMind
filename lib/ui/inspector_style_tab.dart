import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/markdown_node_content.dart';
import '../models/mind_map_project.dart';
import '../models/mind_node.dart';
import '../state/mind_map_controller.dart';
import '../theme/node_palette.dart';
import 'color_picker_popover.dart';
import 'exmind_tooltip.dart';
import 'inspector_previews.dart';
import 'inspector_shared.dart';

/// 样式标签页：次级预设、可折叠形状/填充/边框/固定宽、文本（含 B/I/S/U 与 Markdown 双向联动）、
/// 分支终点与粗细、自动编号、Emoji、同步子分支与重设。
class InspectorStyleTab extends StatefulWidget {
  const InspectorStyleTab({
    super.key,
    required this.controller,
    required this.node,
  });

  final MindMapController controller;
  final MindNode node;

  @override
  State<InspectorStyleTab> createState() => _InspectorStyleTabState();
}

class _InspectorStyleTabState extends State<InspectorStyleTab> {
  bool _openShape = true;
  bool _openText = true;
  bool _openBranch = false;
  bool _openNumbering = false;
  bool _openEmoji = false;

  late TextEditingController _widthController;
  final FocusNode _widthFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _widthController = TextEditingController(
      text: _formatWidth(widget.node.style.fixedWidth),
    );
    _widthFocus.addListener(() {
      if (!_widthFocus.hasFocus) _commitFixedWidth();
    });
  }

  @override
  void didUpdateWidget(covariant InspectorStyleTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.node.id != widget.node.id) {
      _scheduleCommitFixedWidth(
        controller: oldWidget.controller,
        node: oldWidget.node,
        rawText: _widthController.text,
      );
      _widthController.text = _formatWidth(widget.node.style.fixedWidth);
    } else if (!_widthFocus.hasFocus &&
        oldWidget.node.style.fixedWidth != widget.node.style.fixedWidth) {
      _widthController.text = _formatWidth(widget.node.style.fixedWidth);
    }
  }

  @override
  void dispose() {
    _scheduleCommitFixedWidth(
      controller: widget.controller,
      node: widget.node,
      rawText: _widthController.text,
    );
    _widthFocus.dispose();
    _widthController.dispose();
    super.dispose();
  }

  String _formatWidth(double? w) => w == null ? '' : '${w.round()}';

  void _commitFixedWidth() {
    final raw = _widthController.text.trim();
    if (raw.isEmpty) {
      if (widget.node.style.fixedWidth != null) {
        widget.controller.updateNodeStyle(
          widget.node.id,
          (s) => s.copyWith(fixedWidth: null),
        );
      }
      return;
    }
    final parsed = double.tryParse(raw);
    if (parsed == null) return;
    final clamped = parsed.clamp(96.0, 560.0);
    widget.controller.updateNodeStyle(
      widget.node.id,
      (s) => s.copyWith(fixedWidth: clamped),
    );
  }

  void _scheduleCommitFixedWidth({
    required MindMapController controller,
    required MindNode node,
    required String rawText,
  }) {
    final raw = rawText.trim();
    final double? nextWidth;
    if (raw.isEmpty) {
      if (node.style.fixedWidth == null) return;
      nextWidth = null;
    } else {
      final parsed = double.tryParse(raw);
      if (parsed == null) return;
      final clamped = parsed.clamp(96.0, 560.0);
      if (node.style.fixedWidth == clamped) return;
      nextWidth = clamped;
    }

    Future<void>.microtask(() {
      try {
        final current = controller.activeProject?.nodes[node.id];
        if (current == null) return;
        if (current.style.fixedWidth == nextWidth) return;
        controller.updateNodeStyle(
          node.id,
          (s) => s.copyWith(fixedWidth: nextWidth),
        );
      } catch (_) {
        // 忽略控制器已释放的情况（如退出应用时）
      }
    });
  }

  Future<void> _pickColor({
    required String title,
    required String? currentHex,
    required ValueChanged<String?> onSelected,
  }) async {
    final project = widget.controller.activeProject;
    final mapScheme = NodePalette.schemeById(
      project?.canvasStyle.colorSchemeId ?? 'colorful',
    );
    final result = await showXMindColorPicker(
      context,
      title: title,
      currentHex: currentHex,
      schemeColors: mapScheme.previewSwatches,
      recentHexes: widget.controller.recentColors,
    );
    if (result == null) return;
    if (result.isEmpty) {
      onSelected(null);
    } else {
      widget.controller.recordRecentColor(result);
      onSelected(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ctrl = widget.controller;
    final node = widget.node;
    final project = ctrl.activeProject;
    final cs = project?.canvasStyle ?? const CanvasStyle();
    final depth = node.isRoot ? 0 : 1;
    final resolvedAccent = project == null
        ? scheme.primary
        : NodePalette.resolveBranchColor(project, node.id, scheme.primary);

    final activeShape = NodePalette.resolveShape(node, depth);
    final activeFillMode = NodePalette.resolveFillMode(node, depth);
    final activeBorderStyle = NodePalette.resolveBorderStyle(node, depth);
    final activeBorderWeight = node.style.borderWidth ?? NodeLineWeight.thin;
    final activeFontSize = node.style.fontSize ?? (node.isRoot ? 15.5 : 13.5);
    final activeFontWeight =
        node.style.fontWeightName ?? (node.isRoot ? 'bold' : 'medium');
    final activeAlign = node.style.textAlign ?? NodeTextAlign.left;
    final activeEdgeStyle = node.style.edgeStyle ??
        (cs.structure == MapStructure.orgChart
            ? EdgeStyle.orthogonal
            : EdgeStyle.bezier);
    final activeEndpoint =
        node.style.branchEndpoint ?? BranchEndpointStyle.none;
    final activeBranchWeight =
        node.style.branchLineWeight ?? cs.globalBranchWeight;
    final activeTapered = node.style.branchTapered ?? cs.globalBranchTapered;
    final activeNumbering =
        node.style.numberingStyle ?? NodeNumberingStyle.none;

    final fillPreviewColor =
        NodePalette.parseHex(node.style.fillColorHex) ?? resolvedAccent;
    final borderPreviewColor =
        NodePalette.parseHex(node.style.borderColorHex) ?? resolvedAccent;
    final textPreviewColor = NodePalette.parseHex(node.style.textColorHex) ??
        (activeFillMode == NodeFillMode.solid
            ? Colors.white
            : scheme.onSurface);
    final branchPreviewColor =
        NodePalette.parseHex(node.style.branchColorHex) ?? resolvedAccent;

    void update(NodeStyle Function(NodeStyle s) fn) =>
        ctrl.updateNodeStyle(node.id, fn);

    final selectedNodes = ctrl.selectedCount > 1 && project != null
        ? ctrl.selectedNodeIds
            .map((id) => project.nodes[id])
            .whereType<MindNode>()
            .toList()
        : <MindNode>[node];
    final isMultiSelect = selectedNodes.length > 1;
    final anyStyled = selectedNodes.any((n) => !n.style.isEmpty);
    final anyHasChildren = selectedNodes.any((n) => n.hasChildren);

    final boldOn = selectedNodes.every(
      (n) => isMarkdownFormatActive(n.title, MdInlineFormat.bold),
    );
    final italicOn = selectedNodes.every(
      (n) => isMarkdownFormatActive(n.title, MdInlineFormat.italic),
    );
    final strikeOn = selectedNodes.every(
      (n) => isMarkdownFormatActive(n.title, MdInlineFormat.strikethrough),
    );
    final underlineOn = selectedNodes.every(
      (n) => isMarkdownFormatActive(n.title, MdInlineFormat.underline),
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        // 选中节点摘要 + 次级主题语义预设
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: isMultiSelect
                ? scheme.primaryContainer.withValues(alpha: 0.45)
                : scheme.surfaceContainerHighest.withValues(alpha: 0.42),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isMultiSelect ? scheme.primary : resolvedAccent,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isMultiSelect
                      ? '已多选 ${selectedNodes.length} 个节点（批量样式编辑）'
                      : extractPlainFirstLine(node.title),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (!node.isRoot || isMultiSelect) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              for (final preset in const [
                (
                  p: TopicQuickPreset.extremelyImportant,
                  label: '极重要',
                  color: Color(0xFF7C3AED),
                ),
                (
                  p: TopicQuickPreset.important,
                  label: '重要',
                  color: Color(0xFF9D174D),
                ),
                (
                  p: TopicQuickPreset.crossedOut,
                  label: '删去',
                  color: Color(0xFF6B7280),
                ),
                (
                  p: TopicQuickPreset.defaultStyle,
                  label: '默认',
                  color: Color(0xFF2563EB),
                ),
              ]) ...[
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: InkWell(
                      onTap: () => ctrl.applyTopicQuickPreset(node.id, preset.p),
                      borderRadius: BorderRadius.circular(7),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: preset.p == TopicQuickPreset.crossedOut
                              ? Colors.transparent
                              : preset.color.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(
                            color: preset.color.withValues(alpha: 0.55),
                          ),
                        ),
                        child: Text(
                          preset.label,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: preset.p == TopicQuickPreset.crossedOut
                                ? scheme.onSurfaceVariant
                                : preset.color,
                            decoration: preset.p == TopicQuickPreset.crossedOut
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
        const SizedBox(height: 10),

        // ── 1. 形状 / 填充 / 边框 / 宽度 ──
        InspectorCollapsibleSection(
          title: '形状',
          expanded: _openShape,
          onToggle: () => setState(() => _openShape = !_openShape),
          children: [
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 5,
              crossAxisSpacing: 5,
              childAspectRatio: 1.68,
              children: [
                for (final item in const [
                  (s: NodeShape.roundedRect, label: '圆角'),
                  (s: NodeShape.rect, label: '直角'),
                  (s: NodeShape.capsule, label: '胶囊'),
                  (s: NodeShape.ellipse, label: '椭圆'),
                  (s: NodeShape.diamond, label: '菱形'),
                  (s: NodeShape.parallelogram, label: '平行'),
                  (s: NodeShape.hexagon, label: '六边'),
                  (s: NodeShape.underline, label: '底线'),
                  (s: NodeShape.doubleUnderline, label: '双底线'),
                ])
                  Builder(
                    builder: (_) {
                      final selected = activeShape == item.s;
                      final fg = selected ? scheme.primary : scheme.onSurface;
                      return InkWell(
                        onTap: () => update((s) => s.copyWith(shape: item.s)),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          decoration: BoxDecoration(
                            color: selected
                                ? scheme.primaryContainer
                                    .withValues(alpha: 0.55)
                                : scheme.surfaceContainerHighest
                                    .withValues(alpha: 0.42),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: selected
                                  ? scheme.primary
                                  : scheme.outlineVariant
                                      .withValues(alpha: 0.45),
                              width: selected ? 1.5 : 1.0,
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              ShapeMiniPreview(
                                shape: item.s,
                                color: fg,
                                size: const Size(26, 14),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                item.label,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: selected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: fg,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
            const SizedBox(height: 10),
            // 填充行
            InspectorLabeledRow(
              label: '填充',
              child: Row(
                children: [
                  Expanded(
                    child: AetherComboBox<NodeFillMode>(
                      size: AetherControlSize.small,
                      items: NodeFillMode.values,
                      value: activeFillMode,
                      labelFor: (v) => switch (v) {
                        NodeFillMode.solid => '实心填充',
                        NodeFillMode.soft => '柔和填充',
                        NodeFillMode.none => '无填充',
                      },
                      onChanged: (v) {
                        if (v != null) update((s) => s.copyWith(fillMode: v));
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                  InspectorColorTile(
                    color: fillPreviewColor,
                    onTap: () => _pickColor(
                      title: '填充颜色',
                      currentHex: node.style.fillColorHex,
                      onSelected: (hex) =>
                          update((s) => s.copyWith(fillColorHex: hex)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            // 边框行
            InspectorLabeledRow(
              label: '边框',
              child: Row(
                children: [
                  Expanded(
                    child: AetherComboBox<NodeBorderStyle>(
                      size: AetherControlSize.small,
                      items: NodeBorderStyle.values,
                      value: activeBorderStyle,
                      labelFor: (v) => switch (v) {
                        NodeBorderStyle.solid => '实线',
                        NodeBorderStyle.dashed => '虚线',
                        NodeBorderStyle.none => '无边框',
                      },
                      onChanged: (v) {
                        if (v != null) {
                          update((s) => s.copyWith(borderStyle: v));
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                  InspectorColorTile(
                    color: borderPreviewColor,
                    onTap: () => _pickColor(
                      title: '边框颜色',
                      currentHex: node.style.borderColorHex,
                      onSelected: (hex) =>
                          update((s) => s.copyWith(borderColorHex: hex)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            InspectorLabeledRow(
              label: '粗细',
              child: AetherComboBox<NodeLineWeight>(
                size: AetherControlSize.small,
                items: NodeLineWeight.values,
                value: activeBorderWeight,
                labelFor: (w) => w.label,
                onChanged: (v) {
                  if (v != null) update((s) => s.copyWith(borderWidth: v));
                },
              ),
            ),
            const SizedBox(height: 8),
            InspectorLabeledRow(
              label: '宽度',
              child: Row(
                children: [
                  Expanded(
                    child: AetherTextField(
                      controller: _widthController,
                      focusNode: _widthFocus,
                      keyboardType: TextInputType.number,
                      size: AetherControlSize.small,
                      hintText: '自动',
                      suffix: 'px',
                      tabularFigures: true,
                      onSubmitted: (_) => _commitFixedWidth(),
                    ),
                  ),
                  const SizedBox(width: 6),
                  AetherButton(
                    label: '适应',
                    variant: AetherButtonVariant.outlined,
                    tone: AetherTone.neutral,
                    size: AetherControlSize.small,
                    onPressed: () {
                      _widthController.clear();
                      update((s) => s.copyWith(fixedWidth: null));
                    },
                  ),
                ],
              ),
            ),
          ],
        ),

        // ── 2. 文本（B / I / S / U 与 Markdown 完全联动）──
        InspectorCollapsibleSection(
          title: '文本',
          expanded: _openText,
          onToggle: () => setState(() => _openText = !_openText),
          children: [
            Row(
              children: [
                Expanded(
                  child: AetherComboBox<String>(
                    size: AetherControlSize.small,
                    items: const ['light', 'regular', 'medium', 'bold'],
                    value: activeFontWeight,
                    labelFor: (v) => switch (v) {
                      'light' => '细体',
                      'regular' => '常规',
                      'medium' => '中等',
                      _ => '加粗',
                    },
                    onChanged: (v) {
                      if (v != null) {
                        update((s) => s.copyWith(fontWeightName: v));
                      }
                    },
                  ),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  width: 96,
                  child: AetherComboBox<double>(
                    size: AetherControlSize.small,
                    items: const [12.0, 13.5, 15.0, 15.5, 17.0, 20.0, 24.0],
                    value: const [12.0, 13.5, 15.0, 15.5, 17.0, 20.0, 24.0]
                            .contains(activeFontSize)
                        ? activeFontSize
                        : 13.5,
                    labelFor: (v) =>
                        v == v.roundToDouble() ? '${v.toInt()}' : '$v',
                    onChanged: (v) {
                      if (v != null) update((s) => s.copyWith(fontSize: v));
                    },
                  ),
                ),
                const SizedBox(width: 6),
                InspectorColorTile(
                  color: textPreviewColor,
                  onTap: () => _pickColor(
                    title: '文字颜色',
                    currentHex: node.style.textColorHex,
                    onSelected: (hex) =>
                        update((s) => s.copyWith(textColorHex: hex)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // B / I / S / U 连体工具条（对齐 XMind，直接联动 Markdown 符号）
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Container(
                height: 28,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: scheme.outlineVariant.withValues(alpha: 0.5),
                  ),
                ),
                child: Row(
                  children: [
                    _MdFormatButton(
                      label: 'B',
                      tooltip: '切换 Markdown 粗体 (**...**)',
                      active: boldOn,
                      fontWeight: FontWeight.w800,
                      onTap: () => ctrl.toggleNodeMarkdownFormat(
                        node.id,
                        MdInlineFormat.bold,
                      ),
                    ),
                    _barDivider(scheme),
                    _MdFormatButton(
                      label: 'I',
                      tooltip: '切换 Markdown 斜体 (*...*)',
                      active: italicOn,
                      fontStyle: FontStyle.italic,
                      onTap: () => ctrl.toggleNodeMarkdownFormat(
                        node.id,
                        MdInlineFormat.italic,
                      ),
                    ),
                    _barDivider(scheme),
                    _MdFormatButton(
                      label: 'S',
                      tooltip: '切换 Markdown 删除线 (~~...~~)',
                      active: strikeOn,
                      decoration: TextDecoration.lineThrough,
                      onTap: () => ctrl.toggleNodeMarkdownFormat(
                        node.id,
                        MdInlineFormat.strikethrough,
                      ),
                    ),
                    _barDivider(scheme),
                    _MdFormatButton(
                      label: 'U',
                      tooltip: '切换下划线 (<u>...</u>)',
                      active: underlineOn,
                      decoration: TextDecoration.underline,
                      onTap: () => ctrl.toggleNodeMarkdownFormat(
                        node.id,
                        MdInlineFormat.underline,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            AetherSegmentedControl<NodeTextAlign>(
              size: AetherControlSize.small,
              value: activeAlign,
              onChanged: (align) =>
                  update((s) => s.copyWith(textAlign: align)),
              segments: const [
                AetherSegment(
                  value: NodeTextAlign.left,
                  icon: AetherIcons.formatAlignLeft,
                  label: '',
                ),
                AetherSegment(
                  value: NodeTextAlign.center,
                  icon: AetherIcons.formatAlignCenter,
                  label: '',
                ),
                AetherSegment(
                  value: NodeTextAlign.right,
                  icon: AetherIcons.formatAlignRight,
                  label: '',
                ),
              ],
            ),
          ],
        ),

        // ── 3. 分支（全局结构与彩虹分支统一归口在「画布」页，避免重复）──
        InspectorCollapsibleSection(
          title: '分支',
          expanded: _openBranch,
          onToggle: () => setState(() => _openBranch = !_openBranch),
          children: [
            InspectorLabeledRow(
              label: '线条',
              child: AetherComboBox<EdgeStyle>(
                size: AetherControlSize.small,
                items: EdgeStyle.values,
                value: activeEdgeStyle,
                labelFor: (v) => switch (v) {
                  EdgeStyle.bezier => '平滑曲线',
                  EdgeStyle.orthogonal => '圆角折线',
                  EdgeStyle.dashed => '虚线',
                  EdgeStyle.none => '无线条',
                },
                onChanged: (v) {
                  if (v != null) update((s) => s.copyWith(edgeStyle: v));
                },
              ),
            ),
            const SizedBox(height: 8),
            InspectorLabeledRow(
              label: '终点',
              child: AetherComboBox<BranchEndpointStyle>(
                size: AetherControlSize.small,
                items: BranchEndpointStyle.values,
                value: activeEndpoint,
                labelFor: (v) => switch (v) {
                  BranchEndpointStyle.none => '无终点',
                  BranchEndpointStyle.dot => '圆点',
                  BranchEndpointStyle.arrow => '箭头',
                  BranchEndpointStyle.triangle => '实心三角',
                  BranchEndpointStyle.square => '方块',
                  BranchEndpointStyle.diamond => '菱形',
                },
                onChanged: (v) {
                  if (v != null) update((s) => s.copyWith(branchEndpoint: v));
                },
              ),
            ),
            const SizedBox(height: 8),
            InspectorLabeledRow(
              label: '粗细',
              child: Row(
                children: [
                  Expanded(
                    child: AetherComboBox<NodeLineWeight>(
                      size: AetherControlSize.small,
                      items: NodeLineWeight.values,
                      value: activeBranchWeight,
                      labelFor: (w) => w.label,
                      onChanged: (v) {
                        if (v != null) {
                          update((s) => s.copyWith(branchLineWeight: v));
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                  InspectorColorTile(
                    color: branchPreviewColor,
                    onTap: () => _pickColor(
                      title: '分支颜色',
                      currentHex: node.style.branchColorHex,
                      onSelected: (hex) => update(
                        (s) => s.copyWith(
                          branchColorHex: hex,
                          accentColorHex: hex,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            InspectorAetherSwitchRow(
              label: '线条按层级渐细',
              fontSize: 12,
              value: activeTapered,
              onChanged: (v) => update((s) => s.copyWith(branchTapered: v)),
            ),
          ],
        ),

        // ── 5. 编号（次级节点）──
        if (!node.isRoot)
          InspectorCollapsibleSection(
            title: '编号',
            expanded: _openNumbering,
            onToggle: () => setState(() => _openNumbering = !_openNumbering),
            children: [
              AetherComboBox<NodeNumberingStyle>(
                size: AetherControlSize.small,
                items: NodeNumberingStyle.values,
                value: activeNumbering,
                labelFor: (v) => switch (v) {
                  NodeNumberingStyle.none => '无编号',
                  NodeNumberingStyle.decimal => '1. 2. 3.',
                  NodeNumberingStyle.upperAlpha => 'A. B. C.',
                  NodeNumberingStyle.lowerAlpha => 'a. b. c.',
                  NodeNumberingStyle.roman => 'I. II. III.',
                },
                onChanged: (v) {
                  if (v != null) {
                    update((s) => s.copyWith(numberingStyle: v));
                  }
                },
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: AetherButton(
                  label: '应用到并列主题',
                  variant: AetherButtonVariant.outlined,
                  tone: AetherTone.neutral,
                  size: AetherControlSize.small,
                  onPressed: () {
                    ctrl.applyNumberingToSiblings(node.id);
                    AetherToastManager.of(context).show(
                      '已将编号样式应用到同级主题',
                      tone: AetherFeedbackTone.success,
                    );
                  },
                ),
              ),
            ],
          ),

        // ── 6. 语义标记 Emoji ──
        InspectorCollapsibleSection(
          title: '语义标记',
          expanded: _openEmoji,
          onToggle: () => setState(() => _openEmoji = !_openEmoji),
          children: [
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [
                for (final emoji in NodePalette.quickEmojis)
                  InkWell(
                    onTap: () => update(
                      (s) => s.copyWith(emoji: s.emoji == emoji ? null : emoji),
                    ),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      width: 32,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: node.style.emoji == emoji
                            ? scheme.primaryContainer
                            : scheme.surfaceContainerHighest
                                .withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: node.style.emoji == emoji
                              ? scheme.primary
                              : Colors.transparent,
                        ),
                      ),
                      child: Text(emoji, style: const TextStyle(fontSize: 15)),
                    ),
                  ),
              ],
            ),
          ],
        ),

        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: AetherButton(
            label: '同步样式到子分支',
            leadingIcon: AetherIcons.lan,
            variant: AetherButtonVariant.tonal,
            tone: AetherTone.primary,
            size: AetherControlSize.small,
            pill: false,
            onPressed: anyHasChildren
                ? () {
                    ctrl.applyStyleToSubtree(node.id);
                    AetherToastManager.of(context).show(
                      '已同步样式到子分支',
                      tone: AetherFeedbackTone.success,
                    );
                  }
                : null,
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: AetherButton(
            label: '重设样式',
            leadingIcon: AetherIcons.restartAlt,
            variant: AetherButtonVariant.outlined,
            tone: AetherTone.neutral,
            size: AetherControlSize.small,
            pill: false,
            onPressed: anyStyled
                ? () {
                    ctrl.resetNodeStyle(node.id);
                    AetherToastManager.of(context).show(
                      '已恢复默认样式',
                      tone: AetherFeedbackTone.info,
                    );
                  }
                : null,
          ),
        ),
      ],
    );
  }
}

Widget _barDivider(ColorScheme scheme) => Container(
      width: 1,
      height: 14,
      color: scheme.outlineVariant.withValues(alpha: 0.6),
    );

class _MdFormatButton extends StatelessWidget {
  const _MdFormatButton({
    required this.label,
    required this.tooltip,
    required this.active,
    required this.onTap,
    this.fontWeight = FontWeight.w600,
    this.fontStyle = FontStyle.normal,
    this.decoration,
  });

  final String label;
  final String tooltip;
  final bool active;
  final VoidCallback onTap;
  final FontWeight fontWeight;
  final FontStyle fontStyle;
  final TextDecoration? decoration;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: ExMindTooltip(
        message: tooltip,
        child: InkWell(
          onTap: onTap,
          child: Container(
            height: 28,
            alignment: Alignment.center,
            color: active
                ? scheme.primaryContainer.withValues(alpha: 0.85)
                : Colors.transparent,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: fontWeight,
                fontStyle: fontStyle,
                decoration: decoration,
                color: active ? scheme.primary : scheme.onSurface,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
