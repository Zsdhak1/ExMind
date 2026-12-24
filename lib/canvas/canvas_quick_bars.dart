import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../models/mind_map_project.dart';
import '../models/mind_node.dart';
import '../theme/node_palette.dart';
import '../ui/exmind_tooltip.dart';
import 'markdown_node_content.dart';

/// 节点上方 XMind 风格悬浮快捷编辑栏（支持格式、配色、形状、任务/交付物、联系线、外框与详情直达）。
class CanvasNodeQuickBar extends StatefulWidget {
  const CanvasNodeQuickBar({
    super.key,
    required this.node,
    required this.selectedCount,
    required this.onAddChild,
    required this.onToggleTask,
    required this.onToggleDeliverable,
    required this.onToggleFormat,
    required this.onApplyQuickFill,
    required this.onApplyShape,
    required this.onToggleContentCollapse,
    required this.onAddRelationship,
    required this.onAddBoundary,
    required this.onEditNote,
    required this.onOpenStylePanel,
  });

  final MindNode node;
  final int selectedCount;
  final VoidCallback onAddChild;
  final VoidCallback onToggleTask;
  final VoidCallback onToggleDeliverable;
  final ValueChanged<MdInlineFormat> onToggleFormat;
  final void Function(String? fillHex) onApplyQuickFill;
  final ValueChanged<NodeShape> onApplyShape;
  final VoidCallback? onToggleContentCollapse;
  final VoidCallback onAddRelationship;
  final VoidCallback onAddBoundary;
  final VoidCallback onEditNote;
  final VoidCallback onOpenStylePanel;

  @override
  State<CanvasNodeQuickBar> createState() => _CanvasNodeQuickBarState();
}

enum _NodeQuickSubPanel {
  none,
  color,
  shape,
}

class _CanvasNodeQuickBarState extends State<CanvasNodeQuickBar> {
  _NodeQuickSubPanel _subPanel = _NodeQuickSubPanel.none;

  static const List<({String label, String? hex, Color color})> _quickColors = [
    (label: '默认', hex: null, color: Color(0xFF94A3B8)),
    (label: '晴空蓝', hex: '#2563EB', color: Color(0xFF2563EB)),
    (label: '松石绿', hex: '#059669', color: Color(0xFF059669)),
    (label: '琥珀橙', hex: '#D97706', color: Color(0xFFD97706)),
    (label: '绯红', hex: '#DC2626', color: Color(0xFFDC2626)),
    (label: '靛紫', hex: '#7C3AED', color: Color(0xFF7C3AED)),
    (label: '石墨', hex: '#334155', color: Color(0xFF334155)),
  ];

  static const List<({String label, NodeShape shape})> _quickShapes = [
    (label: '圆角', shape: NodeShape.roundedRect),
    (label: '胶囊', shape: NodeShape.capsule),
    (label: '下划线', shape: NodeShape.underline),
    (label: '椭圆', shape: NodeShape.ellipse),
    (label: '菱形', shape: NodeShape.diamond),
    (label: '六边形', shape: NodeShape.hexagon),
  ];

  void _toggleSub(_NodeQuickSubPanel target) {
    setState(() {
      _subPanel = _subPanel == target ? _NodeQuickSubPanel.none : target;
    });
  }

  @override
  void didUpdateWidget(covariant CanvasNodeQuickBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.node.id != widget.node.id) {
      _subPanel = _NodeQuickSubPanel.none;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final hairline = scheme.onSurface.withValues(alpha: isDark ? 0.10 : 0.10);
    final bg = isDark
        ? const Color(0xFF1C2029).withValues(alpha: 0.96)
        : Colors.white.withValues(alpha: 0.98);
    final node = widget.node;
    final boldActive = isMarkdownFormatActive(node.title, MdInlineFormat.bold);
    final strikeActive =
        isMarkdownFormatActive(node.title, MdInlineFormat.strikethrough);
    final activeFill = NodePalette.parseHex(node.style.fillColorHex);
    final activeShape = node.style.shape ?? NodeShape.roundedRect;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // 可展开的二级紧凑微面板（配色 / 形状）
        if (_subPanel != _NodeQuickSubPanel.none)
          Container(
            key: ValueKey('node_quick_subpanel_${_subPanel.name}'),
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: hairline),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.10),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: _subPanel == _NodeQuickSubPanel.color
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final c in _quickColors)
                        ExMindTooltip(
                          message: c.label,
                          child: GestureDetector(
                            key: ValueKey('quick_fill_${c.hex ?? 'default'}'),
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              widget.onApplyQuickFill(c.hex);
                              setState(() => _subPanel = _NodeQuickSubPanel.none);
                            },
                            child: Container(
                              width: 22,
                              height: 22,
                              margin: const EdgeInsets.symmetric(horizontal: 2.5),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: c.hex == null
                                    ? Colors.transparent
                                    : c.color,
                                border: Border.all(
                                  color: node.style.fillColorHex == c.hex
                                      ? scheme.onSurface
                                      : (c.hex == null
                                          ? scheme.outlineVariant
                                          : Colors.transparent),
                                  width: node.style.fillColorHex == c.hex
                                      ? 2.0
                                      : 1.2,
                                ),
                              ),
                              child: c.hex == null
                                  ? AetherIcon(
                                      AetherIcons.restartAlt,
                                      size: 12,
                                      color: scheme.onSurfaceVariant,
                                    )
                                  : null,
                            ),
                          ),
                        ),
                    ],
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final s in _quickShapes)
                        GestureDetector(
                          key: ValueKey('quick_shape_${s.shape.name}'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            widget.onApplyShape(s.shape);
                            setState(() => _subPanel = _NodeQuickSubPanel.none);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: BoxDecoration(
                              color: activeShape == s.shape
                                  ? scheme.primary
                                      .withValues(alpha: isDark ? 0.24 : 0.12)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              s.label,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: activeShape == s.shape
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: activeShape == s.shape
                                    ? scheme.primary
                                    : scheme.onSurface,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),

        // 主快捷编辑条（XMind 风格紧凑悬浮条）
        Material(
          key: const ValueKey('node_quick_edit_bar'),
          color: bg,
          elevation: 8,
          shadowColor: Colors.black.withValues(alpha: isDark ? 0.40 : 0.12),
          borderRadius: BorderRadius.circular(10),
          child: Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: hairline),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.selectedCount > 1) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text(
                      '已选 ${widget.selectedCount}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: scheme.primary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  _QuickBarDivider(color: hairline),
                ],
                _QuickIconBtn(
                  key: const ValueKey('quick_bar_add_child'),
                  tooltip: '添加子节点 (Tab)',
                  icon: AetherIcons.subdirectoryArrowRight,
                  onTap: widget.onAddChild,
                ),
                _QuickIconBtn(
                  key: const ValueKey('quick_bar_task'),
                  tooltip: node.isTask ? '取消任务复选框' : '转为任务节点',
                  icon: AetherIcons.taskAlt,
                  active: node.isTask,
                  onTap: widget.onToggleTask,
                ),
                _QuickIconBtn(
                  key: const ValueKey('quick_bar_deliverable'),
                  tooltip: node.isDeliverable ? '取消核心交付物' : '标记为核心交付物',
                  icon: AetherIcons.star,
                  active: node.isDeliverable,
                  activeColor: const Color(0xFFD97706),
                  onTap: widget.onToggleDeliverable,
                ),
                _QuickBarDivider(color: hairline),
                _QuickTextBtn(
                  key: const ValueKey('quick_bar_bold'),
                  tooltip: '加粗 (**文本**)',
                  label: 'B',
                  fontWeight: FontWeight.w800,
                  active: boldActive,
                  onTap: () => widget.onToggleFormat(MdInlineFormat.bold),
                ),
                _QuickTextBtn(
                  key: const ValueKey('quick_bar_strike'),
                  tooltip: '删除线 (~~文本~~)',
                  label: 'S',
                  decoration: TextDecoration.lineThrough,
                  active: strikeActive,
                  onTap: () =>
                      widget.onToggleFormat(MdInlineFormat.strikethrough),
                ),
                ExMindTooltip(
                  message: '快速主题配色',
                  child: InkWell(
                    key: const ValueKey('quick_bar_color'),
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => _toggleSub(_NodeQuickSubPanel.color),
                    child: Container(
                      width: 26,
                      height: 26,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _subPanel == _NodeQuickSubPanel.color
                            ? scheme.primary.withValues(alpha: 0.14)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Container(
                        width: 13,
                        height: 13,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: activeFill ?? scheme.primary,
                          border: Border.all(
                            color: scheme.onSurface.withValues(alpha: 0.25),
                            width: 1.2,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                _QuickIconBtn(
                  key: const ValueKey('quick_bar_shape'),
                  tooltip: '快速切换节点形状',
                  icon: AetherIcons.dashboard,
                  active: _subPanel == _NodeQuickSubPanel.shape,
                  onTap: () => _toggleSub(_NodeQuickSubPanel.shape),
                ),
                _QuickBarDivider(color: hairline),
                if (widget.onToggleContentCollapse != null)
                  _QuickIconBtn(
                    key: const ValueKey('quick_bar_content_collapse'),
                    tooltip: node.isContentCollapsed ? '展开内容 (Alt+E)' : '收起收纳 (Alt+E)',
                    icon: node.isContentCollapsed
                        ? AetherIcons.expandMore
                        : AetherIcons.expandLess,
                    onTap: widget.onToggleContentCollapse!,
                  ),
                _QuickIconBtn(
                  key: const ValueKey('quick_bar_relationship'),
                  tooltip: '添加跨分支联系线 (Ctrl+Shift+R)',
                  icon: AetherIcons.link,
                  onTap: widget.onAddRelationship,
                ),
                _QuickIconBtn(
                  key: const ValueKey('quick_bar_boundary'),
                  tooltip: '添加节点外框 (Ctrl+Shift+B)',
                  icon: AetherIcons.layers,
                  onTap: widget.onAddBoundary,
                ),
                _QuickIconBtn(
                  key: const ValueKey('quick_bar_note'),
                  tooltip: '备注与附件',
                  icon: AetherIcons.stickyNote2,
                  active: node.hasNote || node.attachments.isNotEmpty,
                  onTap: widget.onEditNote,
                ),
                _QuickIconBtn(
                  key: const ValueKey('quick_bar_more_style'),
                  tooltip: '打开完整样式检查器',
                  icon: AetherIcons.tune,
                  onTap: widget.onOpenStylePanel,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 选中分支连线时弹出的悬浮样式调节条（直接切换线型、粗细、终点箭头、颜色、断开连接与重置）。
class CanvasEdgeQuickBar extends StatelessWidget {
  const CanvasEdgeQuickBar({
    super.key,
    required this.childNode,
    required this.canvasStyle,
    required this.onChangeEdgeStyle,
    required this.onChangeWeight,
    required this.onChangeEndpoint,
    required this.onChangeColor,
    required this.onDetach,
    required this.onResetEdgeStyle,
    required this.onClose,
  });

  final MindNode childNode;
  final CanvasStyle canvasStyle;
  final ValueChanged<EdgeStyle> onChangeEdgeStyle;
  final ValueChanged<NodeLineWeight> onChangeWeight;
  final ValueChanged<BranchEndpointStyle> onChangeEndpoint;
  final ValueChanged<String?> onChangeColor;
  final VoidCallback onDetach;
  final VoidCallback onResetEdgeStyle;
  final VoidCallback onClose;

  static const List<({String label, EdgeStyle style})> _edgeStyles = [
    (label: '曲线', style: EdgeStyle.bezier),
    (label: '折线', style: EdgeStyle.orthogonal),
    (label: '虚线', style: EdgeStyle.dashed),
  ];

  static const List<({String label, NodeLineWeight weight, double thickness})>
      _weights = [
    (label: '细', weight: NodeLineWeight.thin, thickness: 1.3),
    (label: '标准', weight: NodeLineWeight.medium, thickness: 2.2),
    (label: '粗', weight: NodeLineWeight.thick, thickness: 3.4),
  ];

  static const List<({String label, BranchEndpointStyle endpoint})> _endpoints =
      [
    (label: '无终点', endpoint: BranchEndpointStyle.none),
    (label: '箭头', endpoint: BranchEndpointStyle.arrow),
    (label: '实心三角', endpoint: BranchEndpointStyle.triangle),
    (label: '圆点', endpoint: BranchEndpointStyle.dot),
    (label: '菱形', endpoint: BranchEndpointStyle.diamond),
  ];

  static const List<({String label, String? hex, Color color})> _edgeColors = [
    (label: '跟随主题', hex: null, color: Color(0xFF94A3B8)),
    (label: '晴空蓝', hex: '#2563EB', color: Color(0xFF2563EB)),
    (label: '松石绿', hex: '#059669', color: Color(0xFF059669)),
    (label: '琥珀橙', hex: '#D97706', color: Color(0xFFD97706)),
    (label: '绯红', hex: '#DC2626', color: Color(0xFFDC2626)),
    (label: '靛紫', hex: '#7C3AED', color: Color(0xFF7C3AED)),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final hairline = scheme.onSurface.withValues(alpha: isDark ? 0.10 : 0.10);
    final bg = isDark
        ? const Color(0xFF1C2029).withValues(alpha: 0.96)
        : Colors.white.withValues(alpha: 0.98);

    final activeStyle = childNode.style.edgeStyle ??
        (canvasStyle.structure == MapStructure.orgChart
            ? EdgeStyle.orthogonal
            : EdgeStyle.bezier);
    final activeWeight =
        childNode.style.branchLineWeight ?? canvasStyle.globalBranchWeight;
    final activeEndpoint =
        childNode.style.branchEndpoint ?? BranchEndpointStyle.none;
    final activeColorHex = childNode.style.branchColorHex;

    final nextEndpointIdx =
        (_endpoints.indexWhere((e) => e.endpoint == activeEndpoint) + 1) %
            _endpoints.length;
    final currentEndpointLabel = _endpoints
        .firstWhere(
          (e) => e.endpoint == activeEndpoint,
          orElse: () => _endpoints.first,
        )
        .label;

    return Material(
      key: const ValueKey('edge_quick_style_bar'),
      color: bg,
      elevation: 8,
      shadowColor: Colors.black.withValues(alpha: isDark ? 0.40 : 0.12),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: hairline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 1. 线型速切（曲线 / 折线 / 虚线）
            for (final item in _edgeStyles)
              GestureDetector(
                key: ValueKey('edge_style_${item.style.name}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => onChangeEdgeStyle(item.style),
                child: Container(
                  height: 24,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  margin: const EdgeInsets.symmetric(horizontal: 1),
                  decoration: BoxDecoration(
                    color: activeStyle == item.style
                        ? scheme.primary.withValues(alpha: isDark ? 0.24 : 0.13)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    item.label,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: activeStyle == item.style
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: activeStyle == item.style
                          ? scheme.primary
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            _QuickBarDivider(color: hairline),
            // 2. 线条粗细（细 / 标准 / 粗）
            for (final w in _weights)
              ExMindTooltip(
                message: '线宽：${w.label}',
                child: GestureDetector(
                  key: ValueKey('edge_weight_${w.weight.name}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onChangeWeight(w.weight),
                  child: Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    decoration: BoxDecoration(
                      color: activeWeight == w.weight
                          ? scheme.primary
                              .withValues(alpha: isDark ? 0.24 : 0.13)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Container(
                      width: 13,
                      height: w.thickness,
                      decoration: BoxDecoration(
                        color: activeWeight == w.weight
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
              ),
            _QuickBarDivider(color: hairline),
            // 3. 终点箭头循环切换
            ExMindTooltip(
              message: '点击切换终点样式（当前：$currentEndpointLabel）',
              child: GestureDetector(
                key: const ValueKey('edge_endpoint_cycle_btn'),
                behavior: HitTestBehavior.opaque,
                onTap: () =>
                    onChangeEndpoint(_endpoints[nextEndpointIdx].endpoint),
                child: Container(
                  height: 24,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  decoration: BoxDecoration(
                    color: activeEndpoint != BranchEndpointStyle.none
                        ? scheme.primary.withValues(alpha: isDark ? 0.22 : 0.12)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    currentEndpointLabel,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: activeEndpoint != BranchEndpointStyle.none
                          ? scheme.primary
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
            _QuickBarDivider(color: hairline),
            // 4. 分支颜色点
            for (final c in _edgeColors)
              ExMindTooltip(
                message: c.label,
                child: GestureDetector(
                  key: ValueKey('edge_color_${c.hex ?? 'auto'}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onChangeColor(c.hex),
                  child: Container(
                    width: 18,
                    height: 18,
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: c.hex == null ? Colors.transparent : c.color,
                      border: Border.all(
                        color: activeColorHex == c.hex
                            ? scheme.onSurface
                            : (c.hex == null
                                ? scheme.outlineVariant
                                : Colors.transparent),
                        width: activeColorHex == c.hex ? 1.8 : 1.1,
                      ),
                    ),
                    child: c.hex == null
                        ? AetherIcon(
                            AetherIcons.restartAlt,
                            size: 10.5,
                            color: scheme.onSurfaceVariant,
                          )
                        : null,
                  ),
                ),
              ),
            _QuickBarDivider(color: hairline),
            // 5. 断开连线 / 重置样式 / 关闭
            _QuickIconBtn(
              key: const ValueKey('edge_detach_btn'),
              tooltip: '断开此连线（转为自由节点）',
              icon: AetherIcons.openWith,
              onTap: onDetach,
            ),
            _QuickIconBtn(
              key: const ValueKey('edge_reset_btn'),
              tooltip: '恢复默认连线样式',
              icon: AetherIcons.restartAlt,
              onTap: onResetEdgeStyle,
            ),
            _QuickIconBtn(
              key: const ValueKey('edge_bar_close_btn'),
              tooltip: '取消选中连线 (Esc)',
              icon: AetherIcons.close,
              onTap: onClose,
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickBarDivider extends StatelessWidget {
  const _QuickBarDivider({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 15,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      color: color,
    );
  }
}

class _QuickIconBtn extends StatelessWidget {
  const _QuickIconBtn({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.active = false,
    this.activeColor,
  });

  final String tooltip;
  final AetherIconName icon;
  final VoidCallback onTap;
  final bool active;
  final Color? activeColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final tint = activeColor ?? scheme.primary;
    return ExMindTooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active
                ? tint.withValues(alpha: isDark ? 0.24 : 0.13)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: AetherIcon(
            icon,
            size: 14.5,
            color: active ? tint : scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _QuickTextBtn extends StatelessWidget {
  const _QuickTextBtn({
    super.key,
    required this.tooltip,
    required this.label,
    required this.onTap,
    this.active = false,
    this.fontWeight = FontWeight.w600,
    this.decoration,
  });

  final String tooltip;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final FontWeight fontWeight;
  final TextDecoration? decoration;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    return ExMindTooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active
                ? scheme.primary.withValues(alpha: isDark ? 0.24 : 0.13)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: fontWeight,
              decoration: decoration,
              color: active ? scheme.primary : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}
