import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/markdown_node_content.dart';
import '../models/mind_map_project.dart';
import '../models/mind_node.dart';
import '../services/attachment_service.dart';
import '../state/mind_map_controller.dart';
import '../theme/node_palette.dart';
import 'ai_assistant_widgets.dart';
import 'color_picker_popover.dart';
import 'harness_widgets.dart';
import 'inspector_previews.dart';

/// 右侧可收起检查器面板（全面对齐 XMind）：
/// - `样式`：次级预设、可折叠形状/填充/边框/固定宽、文本（含 B/I/S/U 与 Markdown 双向联动）、结构、分支终点与粗细、自动编号、Emoji、同步子分支与重设；
/// - `画布`：结构预览选择、8 套整图配色方案、背景色、点阵网格、全局字体/线宽/彩虹分支、紧凑布局、统一同级宽度、显示所有笔记；
/// - `详情`：任务开关、截止日期、Markdown 正文与备注编辑/预览。
class NodeInspector extends StatelessWidget {
  const NodeInspector({
    super.key,
    required this.controller,
    required this.tabIndex,
    required this.onTabChanged,
    required this.onClose,
    required this.onOpenAiSettings,
    required this.onOpenMcpSettings,
  });

  final MindMapController controller;
  final int tabIndex;
  final ValueChanged<int> onTabChanged;
  final VoidCallback onClose;
  final VoidCallback onOpenAiSettings;
  final VoidCallback onOpenMcpSettings;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final node = controller.selectedNode;

    return Material(
      color: colors.surfaceContainerLow,
      child: Column(
        children: [
          // 顶部三标签栏 + 收起按钮
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
            child: Row(
              children: [
                Expanded(
                  child: AetherSegmentedControl<int>(
                    size: AetherControlSize.small,
                    dynamicLift: true,
                    value: tabIndex,
                    onChanged: onTabChanged,
                    segments: const [
                      AetherSegment<int>(value: 0, label: '样式'),
                      AetherSegment<int>(value: 1, label: '画布'),
                      AetherSegment<int>(value: 2, label: '详情'),
                      AetherSegment<int>(value: 3, label: 'AI'),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Tooltip(
                  message: '收起右侧面板',
                  child: AetherIconButton(
                    icon: AetherIcons.close,
                    semanticLabel: '收起右侧面板',
                    size: AetherControlSize.small,
                    onPressed: onClose,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: switch (tabIndex) {
              1 => _CanvasTab(controller: controller),
              2 => node == null
                  ? _emptySelection(scheme)
                  : _DetailsTab(
                      controller: controller,
                      node: node,
                      onOpenMcpSettings: onOpenMcpSettings,
                    ),
              3 => node == null
                  ? _emptySelection(scheme)
                  : NodeAiChatTab(
                      controller: controller,
                      node: node,
                      onOpenAiSettings: onOpenAiSettings,
                    ),
              _ => node == null
                  ? _emptySelection(scheme)
                  : _StyleTab(controller: controller, node: node),
            },
          ),
        ],
      ),
    );
  }

  Widget _emptySelection(ColorScheme scheme) {
    return Center(
      child: Text(
        '先选中一个节点再调整样式或详情',
        style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
      ),
    );
  }
}

class _StyleTab extends StatefulWidget {
  const _StyleTab({required this.controller, required this.node});

  final MindMapController controller;
  final MindNode node;

  @override
  State<_StyleTab> createState() => _StyleTabState();
}

class _StyleTabState extends State<_StyleTab> {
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
  void didUpdateWidget(covariant _StyleTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_widthFocus.hasFocus &&
        (oldWidget.node.id != widget.node.id ||
            oldWidget.node.style.fixedWidth != widget.node.style.fixedWidth)) {
      _widthController.text = _formatWidth(widget.node.style.fixedWidth);
    }
  }

  @override
  void dispose() {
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
    final activeFontWeight = node.style.fontWeightName ??
        (node.isRoot ? 'bold' : 'medium');
    final activeAlign = node.style.textAlign ?? NodeTextAlign.left;
    final activeEdgeStyle = node.style.edgeStyle ??
        (cs.structure == MapStructure.orgChart
            ? EdgeStyle.orthogonal
            : EdgeStyle.bezier);
    final activeEndpoint = node.style.branchEndpoint ?? BranchEndpointStyle.none;
    final activeBranchWeight =
        node.style.branchLineWeight ?? cs.globalBranchWeight;
    final activeTapered = node.style.branchTapered ?? cs.globalBranchTapered;
    final activeNumbering = node.style.numberingStyle ?? NodeNumberingStyle.none;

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
                (p: TopicQuickPreset.extremelyImportant, label: '极重要', color: Color(0xFF7C3AED)),
                (p: TopicQuickPreset.important, label: '重要', color: Color(0xFF9D174D)),
                (p: TopicQuickPreset.crossedOut, label: '删去', color: Color(0xFF6B7280)),
                (p: TopicQuickPreset.defaultStyle, label: '默认', color: Color(0xFF2563EB)),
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
        _CollapsibleSection(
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
                                ? scheme.primaryContainer.withValues(alpha: 0.55)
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
            _LabeledRow(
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
                  _ColorTile(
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
            _LabeledRow(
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
                  _ColorTile(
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
            _LabeledRow(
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
            _LabeledRow(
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
        _CollapsibleSection(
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
                _ColorTile(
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
        _CollapsibleSection(
          title: '分支',
          expanded: _openBranch,
          onToggle: () => setState(() => _openBranch = !_openBranch),
          children: [
            _LabeledRow(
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
            _LabeledRow(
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
            _LabeledRow(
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
                  _ColorTile(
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
            _AetherSwitchRow(
              label: '线条按层级渐细',
              fontSize: 12,
              value: activeTapered,
              onChanged: (v) => update((s) => s.copyWith(branchTapered: v)),
            ),
          ],
        ),

        // ── 5. 编号（次级节点）──
        if (!node.isRoot)
          _CollapsibleSection(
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
        _CollapsibleSection(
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

/// 画布标签页（对齐 XMind「画布」）：全局结构、8 套配色方案、背景色、点阵与布局开关。
class _CanvasTab extends StatelessWidget {
  const _CanvasTab({required this.controller});

  final MindMapController controller;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final project = controller.activeProject;
    if (project == null) return const SizedBox.shrink();

    final cs = project.canvasStyle;
    final activeScheme = NodePalette.schemeById(cs.colorSchemeId);
    final bgPreview = NodePalette.parseHex(cs.backgroundColorHex) ??
        (isDark ? activeScheme.canvasBgDark : activeScheme.canvasBgLight);

    void update(CanvasStyle Function(CanvasStyle c) fn) =>
        controller.updateCanvasStyle(fn);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        const _SectionLabel('导图结构'),
        const SizedBox(height: 8),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 6,
          crossAxisSpacing: 6,
          childAspectRatio: 2.05,
          children: [
            for (final item in const [
              (st: MapStructure.mindMap, label: '思维导图'),
              (st: MapStructure.logicRight, label: '逻辑向右'),
              (st: MapStructure.logicLeft, label: '逻辑向左'),
              (st: MapStructure.brace, label: '括号图'),
              (st: MapStructure.orgChart, label: '组织结构图'),
            ])
              InkWell(
                onTap: () => update((c) => c.copyWith(structure: item.st)),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: cs.structure == item.st
                        ? scheme.primaryContainer.withValues(alpha: 0.56)
                        : scheme.surfaceContainerHighest.withValues(alpha: 0.36),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: cs.structure == item.st
                          ? scheme.primary
                          : scheme.outlineVariant.withValues(alpha: 0.45),
                      width: cs.structure == item.st ? 1.5 : 1.0,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      StructureMiniPreview(
                        structure: item.st,
                        accentColor: cs.structure == item.st
                            ? scheme.primary
                            : scheme.onSurface.withValues(alpha: 0.72),
                        lineColor: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        item.label,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: cs.structure == item.st
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),

        const _SectionLabel('配色方案'),
        const SizedBox(height: 8),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 6,
          crossAxisSpacing: 6,
          childAspectRatio: 1.72,
          children: [
            for (final palette in NodePalette.colorSchemes)
              ColorSchemeThumbnailCard(
                palette: palette,
                selected: cs.colorSchemeId == palette.id,
                isDark: isDark,
                onTap: () => controller.applyColorScheme(palette.id),
              ),
          ],
        ),
        const SizedBox(height: 16),

        const _SectionLabel('背景'),
        const SizedBox(height: 8),
        _LabeledRow(
          label: '颜色',
          child: Row(
            children: [
              _ColorTile(
                color: bgPreview,
                onTap: () async {
                  final picked = await showXMindColorPicker(
                    context,
                    title: '画布背景颜色',
                    currentHex: cs.backgroundColorHex,
                    schemeColors: activeScheme.previewSwatches,
                    recentHexes: controller.recentColors,
                  );
                  if (picked == null) return;
                  if (picked.isEmpty) {
                    update((c) => c.copyWith(backgroundColorHex: null));
                  } else {
                    controller.recordRecentColor(picked);
                    update((c) => c.copyWith(backgroundColorHex: picked));
                  }
                },
              ),
              const SizedBox(width: 8),
              if (cs.backgroundColorHex != null)
                AetherButton(
                  label: '恢复默认',
                  variant: AetherButtonVariant.text,
                  tone: AetherTone.neutral,
                  size: AetherControlSize.small,
                  onPressed: () =>
                      update((c) => c.copyWith(backgroundColorHex: null)),
                ),
            ],
          ),
        ),
        _AetherSwitchRow(
          label: '点阵网格',
          value: cs.showGrid,
          onChanged: (v) => update((c) => c.copyWith(showGrid: v)),
        ),
        const Divider(height: 18),

        const _SectionLabel('全局样式'),
        const SizedBox(height: 8),
        _LabeledRow(
          label: '字体',
          child: AetherComboBox<String>(
            size: AetherControlSize.small,
            items: const ['default', 'serif', 'mono'],
            value: cs.globalFontFamily,
            labelFor: (v) => switch (v) {
              'serif' => '雅致衬线',
              'mono' => '等宽代码风',
              _ => '默认无衬线',
            },
            onChanged: (v) {
              if (v != null) update((c) => c.copyWith(globalFontFamily: v));
            },
          ),
        ),
        const SizedBox(height: 8),
        _LabeledRow(
          label: '线宽',
          child: AetherComboBox<NodeLineWeight>(
            size: AetherControlSize.small,
            items: NodeLineWeight.values,
            value: cs.globalBranchWeight,
            labelFor: (w) => w.label,
            onChanged: (v) {
              if (v != null) update((c) => c.copyWith(globalBranchWeight: v));
            },
          ),
        ),
        _AetherSwitchRow(
          label: '分支线渐细',
          value: cs.globalBranchTapered,
          onChanged: (v) => update((c) => c.copyWith(globalBranchTapered: v)),
        ),
        _AetherSwitchRow(
          label: '彩虹分支',
          value: cs.rainbowBranch,
          onChanged: (v) => update((c) => c.copyWith(rainbowBranch: v)),
        ),
        if (cs.rainbowBranch) ...[
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final rp in NodePalette.rainbowPalettes)
                AetherTag(
                  label: rp.name,
                  checked: cs.rainbowPaletteId == rp.id,
                  size: AetherControlSize.small,
                  onChanged: (_) =>
                      update((c) => c.copyWith(rainbowPaletteId: rp.id)),
                ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        const Divider(height: 18),

        const _SectionLabel('导图显示'),
        _AetherSwitchRow(
          label: '紧凑型布局',
          value: cs.compactLayout,
          onChanged: (v) => update((c) => c.copyWith(compactLayout: v)),
        ),
        _AetherSwitchRow(
          label: '统一同级主题长度',
          value: cs.uniformSiblingWidth,
          onChanged: (v) => update((c) => c.copyWith(uniformSiblingWidth: v)),
        ),
        _AetherSwitchRow(
          label: '显示所有笔记',
          value: cs.showAllNotes,
          onChanged: (v) => update((c) => c.copyWith(showAllNotes: v)),
        ),
      ],
    );
  }
}

class _DetailsTab extends StatefulWidget {
  const _DetailsTab({
    required this.controller,
    required this.node,
    required this.onOpenMcpSettings,
  });

  final MindMapController controller;
  final MindNode node;
  final VoidCallback onOpenMcpSettings;

  @override
  State<_DetailsTab> createState() => _DetailsTabState();
}

class _DetailsTabState extends State<_DetailsTab> {
  late TextEditingController _titleController;
  late TextEditingController _noteController;
  final FocusNode _titleFocus = FocusNode();
  final FocusNode _noteFocus = FocusNode();
  final AttachmentService _attachmentService = createAttachmentService();
  bool _previewNote = false;
  bool _pickingFile = false;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.node.title);
    _noteController = TextEditingController(text: widget.node.note);
    _titleFocus.addListener(() {
      if (!_titleFocus.hasFocus) _commitTitle();
    });
    _noteFocus.addListener(() {
      if (!_noteFocus.hasFocus) _commitNote();
    });
  }

  @override
  void didUpdateWidget(covariant _DetailsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.node.id != widget.node.id) {
      _titleController.text = widget.node.title;
      _noteController.text = widget.node.note;
      _previewNote = false;
    } else {
      if (!_titleFocus.hasFocus && _titleController.text != widget.node.title) {
        _titleController.text = widget.node.title;
      }
      if (!_noteFocus.hasFocus && _noteController.text != widget.node.note) {
        _noteController.text = widget.node.note;
      }
    }
  }

  void _commitTitle() {
    if (_titleController.text.trim() != widget.node.title.trim()) {
      widget.controller.renameNode(widget.node.id, _titleController.text);
    }
  }

  void _commitNote() {
    if (_noteController.text != widget.node.note) {
      widget.controller.updateNodeDetails(
        nodeId: widget.node.id,
        note: _noteController.text,
        dueDate: widget.node.dueDate,
      );
    }
  }

  void _insertMarkdownSnippet(String before, String after, String placeholder) {
    final value = _titleController.value;
    final sel = value.selection;
    final start = sel.isValid ? sel.start : value.text.length;
    final end = sel.isValid ? sel.end : value.text.length;
    final selectedText = value.text.substring(start, end);
    final middle = selectedText.isEmpty ? placeholder : selectedText;
    final nextText = value.text.replaceRange(start, end, '$before$middle$after');
    _titleController.value = TextEditingValue(
      text: nextText,
      selection: TextSelection(
        baseOffset: start + before.length,
        extentOffset: start + before.length + middle.length,
      ),
    );
    widget.controller.renameNode(widget.node.id, nextText);
  }

  Future<void> _pickDate() async {
    final current = widget.node.dueDate;
    final initial =
        (current == null ? null : DateTime.tryParse(current)) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
      helpText: '选择截止日期',
    );
    if (picked == null || !mounted) return;
    final formatted =
        '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
    widget.controller.updateNodeDetails(
      nodeId: widget.node.id,
      note: _noteController.text,
      dueDate: formatted,
    );
  }

  Future<void> _pickLocalFiles() async {
    if (_pickingFile) return;
    if (!_attachmentService.supportsLocalFiles) {
      AetherToastManager.of(context).show(
        '网页端无法读取本地磁盘路径，可点击右侧按钮添加在线链接',
        tone: AetherFeedbackTone.info,
      );
      return;
    }
    setState(() => _pickingFile = true);
    try {
      final picked = await _attachmentService.pickLocalFiles();
      if (!mounted || picked.isEmpty) return;
      for (final file in picked) {
        widget.controller.addNodeAttachment(
          widget.node.id,
          name: file.name,
          localPath: file.path,
          mimeType: file.mimeType,
        );
      }
      AetherToastManager.of(context).show(
        '已挂载 ${picked.length} 个本地文件',
        tone: AetherFeedbackTone.success,
      );
    } finally {
      if (mounted) setState(() => _pickingFile = false);
    }
  }

  Future<void> _promptAddManualAttachment() async {
    final result = await showDialog<({String name, String target})>(
      context: context,
      builder: (_) => const _AddAttachmentDialog(),
    );
    if (result == null || !mounted) return;
    final target = result.target.trim();
    if (target.isEmpty) return;
    final isUrl =
        target.startsWith('http://') || target.startsWith('https://');
    final displayName = result.name.trim().isNotEmpty
        ? result.name.trim()
        : _inferDisplayName(target, isUrl: isUrl);
    widget.controller.addNodeAttachment(
      widget.node.id,
      name: displayName,
      localPath: isUrl ? null : target,
      webFallbackUrl: isUrl ? target : null,
      mimeType: isUrl ? 'text/uri-list' : inferMimeFromName(displayName),
    );
    AetherToastManager.of(context).show(
      '已添加附件「$displayName」',
      tone: AetherFeedbackTone.success,
    );
  }

  String _inferDisplayName(String target, {required bool isUrl}) {
    if (isUrl) {
      final uri = Uri.tryParse(target);
      if (uri != null && uri.pathSegments.isNotEmpty) {
        final last = uri.pathSegments.lastWhere(
          (s) => s.isNotEmpty,
          orElse: () => uri.host,
        );
        return last;
      }
      return uri?.host ?? target;
    }
    final normalized = target.replaceAll('\\', '/');
    final idx = normalized.lastIndexOf('/');
    if (idx < 0 || idx == normalized.length - 1) return target;
    return normalized.substring(idx + 1);
  }

  Future<void> _openAttachment(AttachmentRef ref) async {
    final res = await _attachmentService.openAttachment(ref);
    if (!mounted) return;
    if (res.message != null) {
      AetherToastManager.of(context).show(
        res.message!,
        tone: res.ok ? AetherFeedbackTone.info : AetherFeedbackTone.warning,
      );
    }
  }

  Future<void> _revealAttachment(String localPath) async {
    final res = await _attachmentService.revealInFolder(localPath);
    if (!mounted) return;
    if (!res.ok && res.message != null) {
      AetherToastManager.of(context).show(
        res.message!,
        tone: AetherFeedbackTone.warning,
      );
    }
  }

  AetherIconName _iconForAttachment(AttachmentRef ref) {
    if (ref.localPath == null && ref.webFallbackUrl != null) {
      return AetherIcons.link;
    }
    final mime = ref.mimeType ?? inferMimeFromName(ref.name);
    if (mime == 'text/code') return AetherIcons.code;
    if (mime == 'text/markdown' || mime == 'text/plain') {
      return AetherIcons.article;
    }
    return AetherIcons.attachFile;
  }

  @override
  void dispose() {
    _titleFocus.dispose();
    _noteFocus.dispose();
    _titleController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final node = widget.node;
    final progress = widget.controller.computeTaskProgress(node.id);
    final project = widget.controller.activeProject;
    final accent = project == null
        ? scheme.primary
        : NodePalette.resolveBranchColor(project, node.id, scheme.primary);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        const _SectionLabel('任务属性'),
        const SizedBox(height: 6),
        _AetherSwitchRow(
          label: '可勾选任务',
          fontSize: 13,
          value: node.isTask,
          onChanged: (_) => widget.controller.toggleTask(node.id),
        ),
        if (node.isTask)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: AetherCheckBox(
              value: node.isDone,
              label: '已完成',
              size: AetherControlSize.small,
              onChanged: (_) => widget.controller.toggleDone(node.id),
            ),
          ),
        if (progress.hasTasks)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              '子任务进度：${progress.done} / ${progress.total}',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ),
        Row(
          children: [
            const Text('截止日期', style: TextStyle(fontSize: 12.5)),
            const Spacer(),
            AetherButton(
              label: node.dueDate ?? '设置日期',
              leadingIcon: AetherIcons.calendarToday,
              variant: AetherButtonVariant.outlined,
              tone: AetherTone.neutral,
              size: AetherControlSize.small,
              onPressed: _pickDate,
            ),
            if (node.dueDate != null)
              Tooltip(
                message: '清除日期',
                child: AetherIconButton(
                  icon: AetherIcons.close,
                  semanticLabel: '清除日期',
                  size: AetherControlSize.small,
                  onPressed: () => widget.controller.updateNodeDetails(
                    nodeId: node.id,
                    note: _noteController.text,
                    dueDate: null,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),

        NodeHarnessSection(
          controller: widget.controller,
          node: node,
          onOpenMcpSettings: widget.onOpenMcpSettings,
        ),
        const SizedBox(height: 16),

        Row(
          children: [
            _SectionLabel(
              node.attachments.isEmpty
                  ? '文件附件'
                  : '文件附件 (${node.attachments.length})',
            ),
            const Spacer(),
            Tooltip(
              message: '添加在线链接或手动粘贴路径',
              child: AetherIconButton(
                icon: AetherIcons.link,
                semanticLabel: '添加链接或路径',
                size: AetherControlSize.small,
                onPressed: _promptAddManualAttachment,
              ),
            ),
            const SizedBox(width: 4),
            AetherButton(
              label: '添加文件',
              leadingIcon: AetherIcons.attachFile,
              variant: AetherButtonVariant.outlined,
              tone: AetherTone.neutral,
              size: AetherControlSize.small,
              loading: _pickingFile,
              onPressed: _pickLocalFiles,
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (node.attachments.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.32),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.4),
              ),
            ),
            child: Text(
              _attachmentService.supportsLocalFiles
                  ? '可挂载本机文档、代码或资料，点击直接用默认程序打开'
                  : '网页端支持挂载在线参考链接（本机文件需在桌面端打开）',
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          )
        else
          Column(
            spacing: 5,
            children: [
              for (final att in node.attachments)
                InkWell(
                  onTap: () => _openAttachment(att),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(9, 6, 4, 6),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest
                          .withValues(alpha: 0.38),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: scheme.outlineVariant.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      children: [
                        AetherIcon(
                          _iconForAttachment(att),
                          size: 16,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                att.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (att.localPath != null ||
                                  att.webFallbackUrl != null)
                                Text(
                                  att.localPath ?? att.webFallbackUrl!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (_attachmentService.supportsLocalFiles &&
                            att.localPath != null)
                          Tooltip(
                            message: '在文件夹中定位',
                            child: AetherIconButton(
                              icon: AetherIcons.folderOpen,
                              semanticLabel: '在文件夹中定位',
                              size: AetherControlSize.small,
                              onPressed: () =>
                                  _revealAttachment(att.localPath!),
                            ),
                          ),
                        Tooltip(
                          message: '移除附件',
                          child: AetherIconButton(
                            icon: AetherIcons.close,
                            semanticLabel: '移除附件',
                            size: AetherControlSize.small,
                            onPressed: () => widget.controller
                                .removeNodeAttachment(node.id, att.id),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        const SizedBox(height: 16),

        const _SectionLabel('节点正文 (Markdown)'),
        const SizedBox(height: 6),
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            _MdChip('粗体', () => _insertMarkdownSnippet('**', '**', '文字')),
            _MdChip('斜体', () => _insertMarkdownSnippet('*', '*', '文字')),
            _MdChip('下划线', () => _insertMarkdownSnippet('<u>', '</u>', '文字')),
            _MdChip('代码', () => _insertMarkdownSnippet('`', '`', 'code')),
            _MdChip('高亮', () => _insertMarkdownSnippet('==', '==', '重点')),
            _MdChip('标题', () => _insertMarkdownSnippet('# ', '', '标题')),
            _MdChip('列表', () => _insertMarkdownSnippet('\n- ', '', '要点')),
            _MdChip('待办', () => _insertMarkdownSnippet('\n- [ ] ', '', '子项')),
            _MdChip('引用', () => _insertMarkdownSnippet('\n> ', '', '引用')),
          ],
        ),
        const SizedBox(height: 8),
        AetherTextField(
          controller: _titleController,
          focusNode: _titleFocus,
          minLines: 2,
          maxLines: 6,
          size: AetherControlSize.small,
          hintText: '直接写 Markdown（如 **加粗**、`代码`、- 列表）',
          onChanged: (value) {
            if (value.trim().isNotEmpty) {
              widget.controller.renameNode(node.id, value);
            }
          },
        ),
        const SizedBox(height: 6),
        Text(
          '双击卡片可就地编辑：Enter 保存 · Shift+Enter 换行',
          style: TextStyle(
            fontSize: 10.5,
            color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
          ),
        ),
        const SizedBox(height: 18),

        Row(
          children: [
            const _SectionLabel('上下文备注'),
            const Spacer(),
            SizedBox(
              width: 124,
              child: AetherSegmentedControl<bool>(
                size: AetherControlSize.small,
                value: _previewNote,
                segments: const [
                  AetherSegment<bool>(value: false, label: '编辑'),
                  AetherSegment<bool>(value: true, label: '预览'),
                ],
                onChanged: (preview) {
                  if (preview) _commitNote();
                  setState(() => _previewNote = preview);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_previewNote)
          Container(
            width: double.infinity,
            constraints: const BoxConstraints(minHeight: 110),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.6),
              ),
            ),
            child: _noteController.text.trim().isEmpty
                ? Text(
                    '暂无备注内容',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  )
                : MarkdownNodeContent(
                    source: _noteController.text,
                    baseStyle: TextStyle(
                      fontSize: 12.5,
                      color: scheme.onSurface,
                    ),
                    accentColor: accent,
                  ),
          )
        else
          AetherTextField(
            controller: _noteController,
            focusNode: _noteFocus,
            minLines: 5,
            maxLines: 10,
            size: AetherControlSize.small,
            hintText: '写下想法、要点或给 AI 的上下文...',
            onChanged: (_) => _commitNote(),
          ),
      ],
    );
  }
}

class _CollapsibleSection extends StatelessWidget {
  const _CollapsibleSection({
    required this.title,
    required this.expanded,
    required this.onToggle,
    required this.children,
  });

  final String title;
  final bool expanded;
  final VoidCallback onToggle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 10),
        const AetherDivider(),
        const SizedBox(height: 8),
        InkWell(
          onTap: onToggle,
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                AetherIcon(
                  expanded
                      ? AetherIcons.expandMore
                      : AetherIcons.chevronRight,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (expanded) ...[
          const SizedBox(height: 8),
          ...children,
        ],
      ],
    );
  }
}

class _LabeledRow extends StatelessWidget {
  const _LabeledRow({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 34,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(child: child),
      ],
    );
  }
}

class _ColorTile extends StatelessWidget {
  const _ColorTile({required this.color, required this.onTap});

  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '点击选择颜色',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 52,
          height: 28,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: Colors.black.withValues(alpha: 0.16),
            ),
          ),
        ),
      ),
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
      child: Tooltip(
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

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }
}

class _AetherSwitchRow extends StatelessWidget {
  const _AetherSwitchRow({
    required this.label,
    required this.value,
    required this.onChanged,
    this.fontSize = 12.5,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: TextStyle(fontSize: fontSize)),
          ),
          const SizedBox(width: 8),
          AetherSwitch(
            value: value,
            onChanged: onChanged,
            size: AetherControlSize.small,
          ),
        ],
      ),
    );
  }
}

class _AddAttachmentDialog extends StatefulWidget {
  const _AddAttachmentDialog();

  @override
  State<_AddAttachmentDialog> createState() => _AddAttachmentDialogState();
}

class _AddAttachmentDialogState extends State<_AddAttachmentDialog> {
  final TextEditingController _targetCtrl = TextEditingController();
  final TextEditingController _nameCtrl = TextEditingController();

  @override
  void dispose() {
    _targetCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.of(context).pop(
      (name: _nameCtrl.text, target: _targetCtrl.text),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('添加链接或文件路径'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AetherTextField(
              controller: _targetCtrl,
              hintText: '粘贴 https://... 链接或本机路径 C:\\...',
              size: AetherControlSize.small,
            ),
            const SizedBox(height: 10),
            AetherTextField(
              controller: _nameCtrl,
              hintText: '显示名称（留空则自动提取）',
              size: AetherControlSize.small,
              onSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: [
        AetherButton(
          label: '取消',
          variant: AetherButtonVariant.text,
          tone: AetherTone.neutral,
          size: AetherControlSize.small,
          onPressed: () => Navigator.of(context).pop(),
        ),
        AetherButton(
          label: '添加',
          size: AetherControlSize.small,
          onPressed: _submit,
        ),
      ],
    );
  }
}

class _MdChip extends StatelessWidget {
  const _MdChip(this.label, this.onTap);

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: scheme.onSurface,
          ),
        ),
      ),
    );
  }
}
