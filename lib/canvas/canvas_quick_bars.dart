import 'dart:math' as math;

import 'package:aether_ui/aether_ui.dart';
import 'package:aether_ui/surface_lab.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../models/mind_map_project.dart';
import '../models/mind_node.dart';
import '../theme/node_palette.dart';
import '../ui/exmind_glyphs.dart';
import '../ui/exmind_tooltip.dart';
import '../ui/inspector_previews.dart';
import 'markdown_node_content.dart';

/// 节点上方悬浮快捷编辑栏（基于 AUI `AetherFloatingBar`、`AetherIconButton` 与 `AetherToggleGroup`）。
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
  bool _colorHover = false;
  bool _colorPressed = false;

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

  Widget _divider() => const Padding(
        padding: EdgeInsets.symmetric(horizontal: 3),
        child: SizedBox(
          height: 15,
          child: AetherDivider(axis: Axis.vertical),
        ),
      );

  Widget _iconBtn({
    required Key key,
    required String tooltip,
    AetherIconName? icon,
    Widget? iconWidget,
    required VoidCallback onTap,
    bool active = false,
    AetherTone tone = AetherTone.neutral,
  }) {
    assert(icon != null || iconWidget != null);
    return ExMindTooltip(
      message: tooltip,
      child: AetherIconButton(
        key: key,
        icon: icon,
        iconWidget: iconWidget,
        semanticLabel: tooltip,
        size: AetherControlSize.small,
        flat: true,
        selected: active,
        tone: active && tone == AetherTone.neutral ? AetherTone.primary : tone,
        onPressed: onTap,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final dark = scheme.brightness == Brightness.dark;
    final lab = AetherSurfaceLab.maybeOf(context);
    final line = AetherTheme.layoutOf(context).hairline;
    final node = widget.node;
    final boldActive = isMarkdownFormatActive(node.title, MdInlineFormat.bold);
    final strikeActive =
        isMarkdownFormatActive(node.title, MdInlineFormat.strikethrough);
    final activeFill = NodePalette.parseHex(node.style.fillColorHex);
    final activeShape = node.style.shape ?? NodeShape.roundedRect;
    final subFill =
        dark ? colors.surfaceContainerHigh : colors.surfaceContainerLowest;
    final barItems = <Widget>[
      if (widget.selectedCount > 1) ...[
        AetherBadge(
          label: '已选 ${widget.selectedCount}',
          tone: AetherTone.primary,
          bordered: false,
        ),
        _divider(),
      ],
      _iconBtn(
        key: const ValueKey('quick_bar_add_child'),
        tooltip: '添加子节点 (Insert)',
        iconWidget: const ExMindGlyphIcon(ExMindGlyph.addChildNode),
        onTap: widget.onAddChild,
      ),
      _iconBtn(
        key: const ValueKey('quick_bar_task'),
        tooltip: node.isTask ? '取消任务复选框' : '转为任务节点',
        icon: AetherIcons.taskAlt,
        active: node.isTask,
        onTap: widget.onToggleTask,
      ),
      _iconBtn(
        key: const ValueKey('quick_bar_deliverable'),
        tooltip: node.isDeliverable ? '取消核心交付物' : '标记为核心交付物',
        icon: AetherIcons.workspacePremium,
        active: node.isDeliverable,
        tone: node.isDeliverable ? AetherTone.warning : AetherTone.neutral,
        onTap: widget.onToggleDeliverable,
      ),
      _divider(),
      AetherToggleGroup(
        key: const ValueKey('quick_bar_format_group'),
        size: AetherControlSize.small,
        items: [
          AetherToggleItem(
            icon: AetherIcons.formatBold,
            semanticLabel: '加粗 (**文本**)',
            tooltip: '加粗 (**文本**)',
            selected: boldActive,
            onChanged: (_) => widget.onToggleFormat(MdInlineFormat.bold),
          ),
          AetherToggleItem(
            icon: AetherIcons.formatStrikethrough,
            semanticLabel: '删除线 (~~文本~~)',
            tooltip: '删除线 (~~文本~~)',
            selected: strikeActive,
            onChanged: (_) =>
                widget.onToggleFormat(MdInlineFormat.strikethrough),
          ),
        ],
      ),
      ExMindTooltip(
        message: '快速主题配色',
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _colorHover = true),
          onExit: (_) => setState(() {
            _colorHover = false;
            _colorPressed = false;
          }),
          child: GestureDetector(
            key: const ValueKey('quick_bar_color'),
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => setState(() => _colorPressed = true),
            onTapUp: (_) => setState(() => _colorPressed = false),
            onTapCancel: () => setState(() => _colorPressed = false),
            onTap: () => _toggleSub(_NodeQuickSubPanel.color),
            child: AetherStateLayer(
              hovered: _colorHover,
              pressed: _colorPressed,
              selected: _subPanel == _NodeQuickSubPanel.color,
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 28,
                height: 28,
                child: Center(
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
          ),
        ),
      ),
      _iconBtn(
        key: const ValueKey('quick_bar_shape'),
        tooltip: '快速切换节点形状',
        iconWidget: ExMindGlyphIcon(
          ExMindGlyph.nodeShape,
          activeNodeShape: node.style.shape,
        ),
        active: _subPanel == _NodeQuickSubPanel.shape,
        onTap: () => _toggleSub(_NodeQuickSubPanel.shape),
      ),
      _divider(),
      if (widget.onToggleContentCollapse != null)
        _iconBtn(
          key: const ValueKey('quick_bar_content_collapse'),
          tooltip: node.isContentCollapsed ? '展开内容 (Alt+E)' : '收起收纳 (Alt+E)',
          icon: node.isContentCollapsed
              ? AetherIcons.expandMore
              : AetherIcons.expandLess,
          onTap: widget.onToggleContentCollapse!,
        ),
      _iconBtn(
        key: const ValueKey('quick_bar_relationship'),
        tooltip: '添加跨分支联系线 (Ctrl+Shift+R)',
        iconWidget: const ExMindGlyphIcon(ExMindGlyph.nodeRelationship),
        onTap: widget.onAddRelationship,
      ),
      _iconBtn(
        key: const ValueKey('quick_bar_boundary'),
        tooltip: '添加节点外框 (Ctrl+Shift+B)',
        iconWidget: const ExMindGlyphIcon(ExMindGlyph.nodeBoundary),
        onTap: widget.onAddBoundary,
      ),
      _iconBtn(
        key: const ValueKey('quick_bar_note'),
        tooltip: '备注与附件',
        icon: AetherIcons.stickyNote2,
        active: node.hasNote || node.attachments.isNotEmpty,
        onTap: widget.onEditNote,
      ),
      _iconBtn(
        key: const ValueKey('quick_bar_more_style'),
        tooltip: '打开完整样式检查器',
        icon: AetherIcons.tune,
        onTap: widget.onOpenStylePanel,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final boundedWidth =
            constraints.hasBoundedWidth && constraints.maxWidth.isFinite;
        final subPanelContent = _subPanel == _NodeQuickSubPanel.color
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
                        child: SizedBox(
                          width: 26,
                          height: 26,
                          child: Center(
                            child: Container(
                              width: 21,
                              height: 21,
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
                      ),
                    ),
                ],
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 4,
                children: [
                  for (final s in _quickShapes)
                    _QuickPreviewTag(
                      key: ValueKey('quick_shape_${s.shape.name}'),
                      label: s.label,
                      selected: activeShape == s.shape,
                      leadingBuilder: (fg) => ShapeMiniPreview(
                        shape: s.shape,
                        color: fg,
                        size: const Size(18, 11),
                      ),
                      onTap: () {
                        widget.onApplyShape(s.shape);
                        setState(() => _subPanel = _NodeQuickSubPanel.none);
                      },
                    ),
                ],
              );

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 可展开的二级紧凑微面板（配色 / 形状，窄屏自动横向滚动不溢出）
            if (_subPanel != _NodeQuickSubPanel.none)
              Padding(
                key: ValueKey('node_quick_subpanel_${_subPanel.name}'),
                padding: const EdgeInsets.only(bottom: 6),
                child: AetherSurfaceBox(
                  lab: lab,
                  borderRadius: BorderRadius.circular(10),
                  fill: subFill,
                  borderColor: colors.outlineVariant,
                  borderWidth: line,
                  elevation: 2,
                  height: 1.4,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(
                      math.max(0.0, 10.0 - line),
                    ),
                    child: Material(
                      type: MaterialType.transparency,
                      child: boundedWidth
                          ? ScrollConfiguration(
                              behavior: _quickBarScrollBehavior(context),
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                physics: const ClampingScrollPhysics(),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 4,
                                ),
                                child: subPanelContent,
                              ),
                            )
                          : Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 4,
                              ),
                              child: subPanelContent,
                            ),
                    ),
                  ),
                ),
              ),

            // 主快捷编辑条（AUI 原生 AetherFloatingBar，窄屏在圆角容器内平滑横向滚动）
            _buildAdaptiveFloatingBar(
              context: context,
              barKey: const ValueKey('node_quick_edit_bar'),
              boundedWidth: boundedWidth,
              height: 36,
              horizontalPadding: 5,
              spacing: 2,
              children: barItems,
            ),
          ],
        );
      },
    );
  }
}

/// 选中分支连线时弹出的悬浮样式调节条（基于 AUI `AetherFloatingBar`、`AetherTag` 与 `AetherIconButton`）。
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

  static const List<({String label, EdgeStyle style, ExMindGlyph glyph})>
      _edgeStyles = [
    (label: '曲线', style: EdgeStyle.bezier, glyph: ExMindGlyph.edgeBezier),
    (
      label: '折线',
      style: EdgeStyle.orthogonal,
      glyph: ExMindGlyph.edgeOrthogonal,
    ),
    (label: '虚线', style: EdgeStyle.dashed, glyph: ExMindGlyph.edgeDashed),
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

  Widget _divider() => const Padding(
        padding: EdgeInsets.symmetric(horizontal: 3),
        child: SizedBox(
          height: 15,
          child: AetherDivider(axis: Axis.vertical),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;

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

    final barItems = <Widget>[
      // 1. 线型速切（曲线 / 折线 / 虚线，附带极简线型图符）
      for (final item in _edgeStyles)
        _QuickPreviewTag(
          key: ValueKey('edge_style_${item.style.name}'),
          label: item.label,
          selected: activeStyle == item.style,
          leadingBuilder: (fg) => ExMindGlyphIcon(
            item.glyph,
            size: 13,
            color: fg,
          ),
          onTap: () => onChangeEdgeStyle(item.style),
        ),
      _divider(),
      // 2. 线条粗细（细 / 标准 / 粗，28×28 触控热区包裹 24×24 视觉指示）
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final w in _weights)
            ExMindTooltip(
              message: '线宽：${w.label}',
              child: GestureDetector(
                key: ValueKey('edge_weight_${w.weight.name}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => onChangeWeight(w.weight),
                child: SizedBox(
                  width: 28,
                  height: 28,
                  child: Center(
                    child: Container(
                      width: 24,
                      height: 24,
                      alignment: Alignment.center,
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
              ),
            ),
        ],
      ),
      _divider(),
      // 3. 终点箭头循环切换
      ExMindTooltip(
        message: '点击切换终点样式（当前：$currentEndpointLabel）',
        child: AetherTag(
          key: const ValueKey('edge_endpoint_cycle_btn'),
          label: currentEndpointLabel,
          checked: activeEndpoint != BranchEndpointStyle.none,
          showCheckmark: false,
          size: AetherControlSize.small,
          onChanged: (_) =>
              onChangeEndpoint(_endpoints[nextEndpointIdx].endpoint),
        ),
      ),
      _divider(),
      // 4. 分支颜色点（28×28 触控热区包裹 18×18 视觉色点）
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final c in _edgeColors)
            ExMindTooltip(
              message: c.label,
              child: GestureDetector(
                key: ValueKey('edge_color_${c.hex ?? 'auto'}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => onChangeColor(c.hex),
                child: SizedBox(
                  width: 28,
                  height: 28,
                  child: Center(
                    child: Container(
                      width: 18,
                      height: 18,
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
              ),
            ),
        ],
      ),
      _divider(),
      // 5. 断开连线 / 重置样式 / 关闭
      ExMindTooltip(
        message: '断开此连线（转为自由节点 · Del）',
        child: AetherIconButton(
          key: const ValueKey('edge_detach_btn'),
          iconWidget: const ExMindGlyphIcon(ExMindGlyph.detachParent),
          semanticLabel: '断开此连线',
          size: AetherControlSize.small,
          flat: true,
          onPressed: onDetach,
        ),
      ),
      ExMindTooltip(
        message: '恢复默认连线样式',
        child: AetherIconButton(
          key: const ValueKey('edge_reset_btn'),
          icon: AetherIcons.restartAlt,
          semanticLabel: '恢复默认连线样式',
          size: AetherControlSize.small,
          flat: true,
          onPressed: onResetEdgeStyle,
        ),
      ),
      ExMindTooltip(
        message: '取消选中连线 (Esc)',
        child: AetherIconButton(
          key: const ValueKey('edge_bar_close_btn'),
          icon: AetherIcons.close,
          semanticLabel: '取消选中连线',
          size: AetherControlSize.small,
          flat: true,
          onPressed: onClose,
        ),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final boundedWidth =
            constraints.hasBoundedWidth && constraints.maxWidth.isFinite;
        return _buildAdaptiveFloatingBar(
          context: context,
          barKey: const ValueKey('edge_quick_style_bar'),
          boundedWidth: boundedWidth,
          height: 36,
          horizontalPadding: 6,
          spacing: 2,
          children: barItems,
        );
      },
    );
  }
}

ScrollBehavior _quickBarScrollBehavior(BuildContext context) {
  return ScrollConfiguration.of(context).copyWith(
    scrollbars: false,
    dragDevices: const {
      PointerDeviceKind.touch,
      PointerDeviceKind.mouse,
      PointerDeviceKind.stylus,
      PointerDeviceKind.invertedStylus,
      PointerDeviceKind.trackpad,
    },
  );
}

/// 保持 AUI `AetherFloatingBar` 完整外框与阴影，在父宽度受限时于圆角内缘平滑横向滚动，
/// 桌面宽屏下自动按内容自然宽度收缩，视觉与桌面原貌完全一致。
Widget _buildAdaptiveFloatingBar({
  required BuildContext context,
  required Key barKey,
  required bool boundedWidth,
  required double height,
  required double horizontalPadding,
  required double spacing,
  required List<Widget> children,
}) {
  if (!boundedWidth) {
    return AetherFloatingBar(
      key: barKey,
      pill: false,
      height: height,
      elevation: 2,
      spacing: spacing,
      padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
      children: children,
    );
  }

  final shapes = AetherTheme.shapesOf(context);
  final line = AetherTheme.layoutOf(context).hairline;
  final innerRadius = BorderRadius.circular(math.max(0.0, shapes.md - line));

  return AetherFloatingBar(
    key: barKey,
    pill: false,
    height: height,
    elevation: 2,
    spacing: 0,
    padding: EdgeInsets.zero,
    children: [
      Flexible(
        child: ClipRRect(
          borderRadius: innerRadius,
          child: ScrollConfiguration(
            behavior: _quickBarScrollBehavior(context),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const ClampingScrollPhysics(),
              padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
              child: SizedBox(
                height: height,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  spacing: spacing,
                  children: children,
                ),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

/// 附带微型矢量预览或自定义图符的紧凑选项胶囊（对齐 AUI `AetherTag(small)` 视觉尺度）。
class _QuickPreviewTag extends StatefulWidget {
  const _QuickPreviewTag({
    super.key,
    required this.label,
    required this.selected,
    required this.leadingBuilder,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Widget Function(Color fg) leadingBuilder;
  final VoidCallback onTap;

  @override
  State<_QuickPreviewTag> createState() => _QuickPreviewTagState();
}

class _QuickPreviewTagState extends State<_QuickPreviewTag> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final hairline = AetherTheme.layoutOf(context).hairline;
    final ink = AetherTone.primary.resolve(c);
    final bg = widget.selected ? ink.container : Colors.transparent;
    final borderColor = widget.selected ? ink.base : c.outlineVariant;
    final fg = widget.selected ? ink.onContainer : c.onSurfaceVariant;
    final radius = BorderRadius.circular(6);

    return Semantics(
      button: true,
      checked: widget.selected,
      label: widget.label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onTap,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: bg,
              borderRadius: radius,
              border: Border.all(color: borderColor, width: hairline),
            ),
            child: AetherStateLayer(
              hovered: _hovered,
              pressed: _pressed,
              selected: widget.selected,
              color: fg,
              borderRadius: radius,
              child: Container(
                height: 22,
                padding: const EdgeInsets.symmetric(horizontal: 6.5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    widget.leadingBuilder(fg),
                    const SizedBox(width: 4.5),
                    AetherText(
                      widget.label,
                      role: AetherTypeRole.labelSmall,
                      color: fg,
                      maxLines: 1,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
