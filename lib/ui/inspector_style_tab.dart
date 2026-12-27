import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/markdown_node_content.dart';
import '../models/mind_map_project.dart';
import '../models/mind_node.dart';
import '../state/mind_map_controller.dart';
import '../theme/node_palette.dart';
import 'color_picker_popover.dart';
import 'exmind_glyphs.dart';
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

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = AetherTheme.colorsOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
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

    final colorSwatches = buildCanvasColorSwatches(
      cs,
      recentHexes: ctrl.recentColors,
    );

    void commitPickedColor(Color color) {
      ctrl.recordRecentColor(colorToHexString(color));
    }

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

    final isTouch =
        AetherTheme.metricsOf(context).density == AetherDensity.touch;
    const rowGap = 8.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 420;
        final touchOrNarrow = isTouch || isNarrow;
        const gridGap = 8.0;

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            // 选中节点摘要 + 次级主题语义预设
            InspectorSurfaceCard(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isMultiSelect ? colors.primary : resolvedAccent,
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
                        fontFeatures: [FontFeature.tabularFigures()],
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
                  for (final entry in [
                    (
                      p: TopicQuickPreset.extremelyImportant,
                      label: '极重要',
                      dot: isDark
                          ? const Color(0xFF9C84DF)
                          : const Color(0xFF6D4CB8),
                    ),
                    (
                      p: TopicQuickPreset.important,
                      label: '重要',
                      dot: isDark
                          ? const Color(0xFFD27B9B)
                          : const Color(0xFF9E4466),
                    ),
                    (
                      p: TopicQuickPreset.crossedOut,
                      label: '删去',
                      dot: null,
                    ),
                    (
                      p: TopicQuickPreset.defaultStyle,
                      label: '默认',
                      dot: colors.primary,
                    ),
                  ].indexed) ...[
                    if (entry.$1 > 0) const SizedBox(width: 6),
                    Expanded(
                      child: AetherCard(
                        compact: true,
                        variant: AetherCardVariant.filled,
                        magneticHover: false,
                        elevateOnHover: false,
                        borderRadius: BorderRadius.circular(8),
                        padding: EdgeInsets.zero,
                        onPressed: () =>
                            ctrl.applyTopicQuickPreset(node.id, entry.$2.p),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: isTouch ? 36 : 30,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 4,
                            ),
                            child: Center(
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (entry.$2.dot != null) ...[
                                    Container(
                                      width: 6,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: entry.$2.dot,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                  ],
                                  Flexible(
                                    child: Text(
                                      entry.$2.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: isTouch ? 12 : 11.5,
                                        fontWeight: FontWeight.w500,
                                        color: entry.$2.p ==
                                                TopicQuickPreset.crossedOut
                                            ? colors.onSurfaceVariant
                                            : colors.onSurface,
                                        decoration: entry.$2.p ==
                                                TopicQuickPreset.crossedOut
                                            ? TextDecoration.lineThrough
                                            : null,
                                      ),
                                    ),
                                  ),
                                ],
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
            const SizedBox(height: 12),

            // ── 1. 形状 / 填充 / 边框 / 宽度 ──
            InspectorCollapsibleSection(
              title: '形状',
              expanded: _openShape,
              onToggle: () => setState(() => _openShape = !_openShape),
              children: [
                GridView(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: gridGap,
                    crossAxisSpacing: gridGap,
                    mainAxisExtent: isTouch ? 62 : 54,
                  ),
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
                          final fg =
                              selected ? scheme.primary : scheme.onSurface;
                          return AetherCard(
                            compact: true,
                            selected: selected,
                            variant: selected
                                ? AetherCardVariant.outlined
                                : AetherCardVariant.filled,
                            magneticHover: false,
                            elevateOnHover: false,
                            borderRadius: BorderRadius.circular(8),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 4,
                            ),
                            onPressed: () =>
                                update((s) => s.copyWith(shape: item.s)),
                            child: Center(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  ShapeMiniPreview(
                                    shape: item.s,
                                    color: fg,
                                    size: const Size(26, 14),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    item.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: isTouch ? 11.5 : 10.5,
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
                          adaptToMobileSheet: true,
                          searchHintText: '筛选...',
                          items: NodeFillMode.values,
                          value: activeFillMode,
                          labelFor: (v) => switch (v) {
                            NodeFillMode.solid => '实心填充',
                            NodeFillMode.soft => '柔和填充',
                            NodeFillMode.none => '无填充',
                          },
                          onChanged: (v) {
                            if (v != null) {
                              update((s) => s.copyWith(fillMode: v));
                            }
                          },
                        ),
                      ),
                      SizedBox(width: rowGap),
                      InspectorColorTile(
                        value: fillPreviewColor,
                        swatches: colorSwatches,
                        isDefault: node.style.fillColorHex == null,
                        clearLabel: '恢复默认',
                        tooltip: '填充颜色',
                        onChanged: (color) => update(
                          (s) => s.copyWith(
                            fillColorHex: colorToHexString(color),
                          ),
                        ),
                        onCommitColor: commitPickedColor,
                        onClear: () =>
                            update((s) => s.copyWith(fillColorHex: null)),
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
                          adaptToMobileSheet: true,
                          searchHintText: '筛选...',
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
                      SizedBox(width: rowGap),
                      InspectorColorTile(
                        value: borderPreviewColor,
                        swatches: colorSwatches,
                        isDefault: node.style.borderColorHex == null,
                        clearLabel: '恢复默认',
                        tooltip: '边框颜色',
                        onChanged: (color) => update(
                          (s) => s.copyWith(
                            borderColorHex: colorToHexString(color),
                          ),
                        ),
                        onCommitColor: commitPickedColor,
                        onClear: () =>
                            update((s) => s.copyWith(borderColorHex: null)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                InspectorLabeledRow(
                  label: '粗细',
                  child: AetherComboBox<NodeLineWeight>(
                    size: AetherControlSize.small,
                    adaptToMobileSheet: true,
                    searchHintText: '筛选...',
                    items: NodeLineWeight.values,
                    value: activeBorderWeight,
                    labelFor: (w) => w.label,
                    onChanged: (v) {
                      if (v != null) update((s) => s.copyWith(borderWidth: v));
                    },
                  ),
                ),
                const SizedBox(height: 8),
                InspectorAetherSwitchRow(
                  label: '固定宽度',
                  fontSize: 12,
                  value: node.style.fixedWidth != null,
                  onChanged: (enabled) => update(
                    (s) => s.copyWith(fixedWidth: enabled ? 220.0 : null),
                  ),
                ),
                if (node.style.fixedWidth != null) ...[
                  const SizedBox(height: 8),
                  InspectorLabeledRow(
                    label: '宽度',
                    child: AetherSpinBox(
                      key: ValueKey('fixed_width_spin_${node.id}'),
                      value: node.style.fixedWidth!.round().clamp(120, 520),
                      from: 120,
                      to: 520,
                      stepSize: 10,
                      suffix: 'px',
                      onChanged: (v) => update(
                        (s) => s.copyWith(fixedWidth: v.toDouble()),
                      ),
                    ),
                  ),
                ],
              ],
            ),

            // ── 2. 文本（B / I / S / U 与 Markdown 完全联动）──
            InspectorCollapsibleSection(
              title: '文本',
              expanded: _openText,
              onToggle: () => setState(() => _openText = !_openText),
              children: [
                InspectorLabeledRow(
                  label: '字重',
                  child: Row(
                    children: [
                      Expanded(
                        child: AetherComboBox<String>(
                          size: AetherControlSize.small,
                          adaptToMobileSheet: true,
                          searchHintText: '筛选...',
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
                      SizedBox(width: rowGap),
                      InspectorColorTile(
                        value: textPreviewColor,
                        swatches: colorSwatches,
                        isDefault: node.style.textColorHex == null,
                        clearLabel: '恢复默认',
                        tooltip: '文字颜色',
                        referenceBackground: fillPreviewColor,
                        onChanged: (color) => update(
                          (s) => s.copyWith(
                            textColorHex: colorToHexString(color),
                          ),
                        ),
                        onCommitColor: commitPickedColor,
                        onClear: () =>
                            update((s) => s.copyWith(textColorHex: null)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                InspectorLabeledRow(
                  label: '字号',
                  child: AetherSpinBox(
                    key: ValueKey('font_size_spin_${node.id}'),
                    value: activeFontSize.round().clamp(10, 36),
                    from: 10,
                    to: 36,
                    stepSize: 1,
                    suffix: 'px',
                    onChanged: (v) =>
                        update((s) => s.copyWith(fontSize: v.toDouble())),
                  ),
                ),
                const SizedBox(height: 8),
                // B / I / S / U 连体工具条（直接联动 Markdown 符号）
                AetherToggleGroup(
                  expand: true,
                  size: AetherControlSize.small,
                  items: [
                    AetherToggleItem(
                      icon: AetherIcons.formatBold,
                      semanticLabel: '粗体',
                      tooltip: '切换 Markdown 粗体 (**...**)',
                      selected: boldOn,
                      onChanged: (_) => ctrl.toggleNodeMarkdownFormat(
                        node.id,
                        MdInlineFormat.bold,
                      ),
                    ),
                    AetherToggleItem(
                      icon: AetherIcons.formatItalic,
                      semanticLabel: '斜体',
                      tooltip: '切换 Markdown 斜体 (*...*)',
                      selected: italicOn,
                      onChanged: (_) => ctrl.toggleNodeMarkdownFormat(
                        node.id,
                        MdInlineFormat.italic,
                      ),
                    ),
                    AetherToggleItem(
                      icon: AetherIcons.formatStrikethrough,
                      semanticLabel: '删除线',
                      tooltip: '切换 Markdown 删除线 (~~...~~)',
                      selected: strikeOn,
                      onChanged: (_) => ctrl.toggleNodeMarkdownFormat(
                        node.id,
                        MdInlineFormat.strikethrough,
                      ),
                    ),
                    AetherToggleItem(
                      icon: AetherIcons.formatUnderlined,
                      semanticLabel: '下划线',
                      tooltip: '切换下划线 (<u>...</u>)',
                      selected: underlineOn,
                      onChanged: (_) => ctrl.toggleNodeMarkdownFormat(
                        node.id,
                        MdInlineFormat.underline,
                      ),
                    ),
                  ],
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
                    adaptToMobileSheet: true,
                    searchHintText: '筛选...',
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
                    adaptToMobileSheet: true,
                    searchHintText: '筛选...',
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
                      if (v != null) {
                        update((s) => s.copyWith(branchEndpoint: v));
                      }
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
                          adaptToMobileSheet: true,
                          searchHintText: '筛选...',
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
                      SizedBox(width: rowGap),
                      InspectorColorTile(
                        value: branchPreviewColor,
                        swatches: colorSwatches,
                        isDefault: node.style.branchColorHex == null,
                        clearLabel: '恢复默认',
                        tooltip: '分支颜色',
                        onChanged: (color) {
                          final hex = colorToHexString(color);
                          update(
                            (s) => s.copyWith(
                              branchColorHex: hex,
                              accentColorHex: hex,
                            ),
                          );
                        },
                        onCommitColor: commitPickedColor,
                        onClear: () => update(
                          (s) => s.copyWith(
                            branchColorHex: null,
                            accentColorHex: null,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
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
                onToggle: () =>
                    setState(() => _openNumbering = !_openNumbering),
                children: [
                  AetherComboBox<NodeNumberingStyle>(
                    size: AetherControlSize.small,
                    adaptToMobileSheet: true,
                    searchHintText: '筛选...',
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
                      variant: AetherButtonVariant.tonal,
                      tone: AetherTone.neutral,
                      size: AetherControlSize.small,
                      pill: false,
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
                  spacing: touchOrNarrow ? 8 : 5,
                  runSpacing: touchOrNarrow ? 8 : 5,
                  children: [
                    for (final emoji in NodePalette.quickEmojis)
                      SizedBox(
                        width: isTouch ? 42 : (isNarrow ? 38 : 34),
                        height: isTouch ? 40 : (isNarrow ? 36 : 32),
                        child: AetherCard(
                          compact: true,
                          selected: node.style.emoji == emoji,
                          variant: node.style.emoji == emoji
                              ? AetherCardVariant.outlined
                              : AetherCardVariant.filled,
                          magneticHover: false,
                          elevateOnHover: false,
                          borderRadius: BorderRadius.circular(8),
                          padding: EdgeInsets.zero,
                          onPressed: () => update(
                            (s) => s.copyWith(
                              emoji: s.emoji == emoji ? null : emoji,
                            ),
                          ),
                          child: Center(
                            child: Text(
                              emoji,
                              style: TextStyle(fontSize: isTouch ? 18 : 15),
                            ),
                          ),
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
                iconWidget:
                    const ExMindGlyphIcon(ExMindGlyph.syncStyleToChildren),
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
                variant: AetherButtonVariant.text,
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
      },
    );
  }
}
