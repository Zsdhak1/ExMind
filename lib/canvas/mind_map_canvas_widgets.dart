part of 'mind_map_canvas.dart';

enum _ResizeHandleKind {
  topLeft,
  top,
  topRight,
  right,
  bottomRight,
  bottom,
  bottomLeft,
  left,
}

/// 8 方向缩放过程中的纯 GPU 虚线框与实时像素尺寸标签（零重排、零图片重载闪烁）。
class _ResizeGhostPreviewPainter extends CustomPainter {
  _ResizeGhostPreviewPainter({
    required this.camera,
    required this.rectListenable,
    required this.labelListenable,
    required this.color,
  }) : super(
          repaint: Listenable.merge(<Listenable>[
            camera,
            rectListenable,
            labelListenable,
          ]),
        );

  final CanvasCameraNotifier camera;
  final ValueNotifier<Rect?> rectListenable;
  final ValueNotifier<String?> labelListenable;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final worldRect = rectListenable.value;
    if (worldRect == null) return;

    final s = camera.scale;
    final p = camera.pan;
    final vpRect = Rect.fromLTRB(
      worldRect.left * s + p.dx,
      worldRect.top * s + p.dy,
      worldRect.right * s + p.dx,
      worldRect.bottom * s + p.dy,
    );

    final rrect = RRect.fromRectAndRadius(vpRect, const Radius.circular(10));
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = color.withValues(alpha: 0.08)
        ..style = PaintingStyle.fill,
    );

    // 绘制虚线边框
    final dashPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      double distance = 0;
      const double dashLen = 7.0;
      const double gapLen = 4.5;
      while (distance < metric.length) {
        final next = math.min(distance + dashLen, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), dashPaint);
        distance = next + gapLen;
      }
    }

    // 绘制 4 个角落圆点标识
    final dotFill = Paint()..color = Colors.white;
    final dotStroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    for (final corner in <Offset>[
      vpRect.topLeft,
      vpRect.topRight,
      vpRect.bottomLeft,
      vpRect.bottomRight,
    ]) {
      canvas.drawCircle(corner, 4.0, dotFill);
      canvas.drawCircle(corner, 4.0, dotStroke);
    }

    // 绘制下方居中实时尺寸微标签
    final label = labelListenable.value;
    if (label != null && label.isNotEmpty) {
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.w600,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final pillW = tp.width + 14;
      final pillH = tp.height + 6;
      final pillRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          vpRect.center.dx - pillW / 2,
          vpRect.bottom + 8,
          pillW,
          pillH,
        ),
        const Radius.circular(6),
      );
      canvas.drawRRect(
        pillRect,
        Paint()..color = const Color(0xFF18181B).withValues(alpha: 0.88),
      );
      tp.paint(
        canvas,
        Offset(pillRect.left + 7, pillRect.top + 3),
      );
      tp.dispose();
    }
  }

  @override
  bool shouldRepaint(covariant _ResizeGhostPreviewPainter oldDelegate) {
    return oldDelegate.color != color;
  }
}

/// 注解编辑弹窗内容体：自行持有并释放输入控制器，确保退场动画完成后再 dispose。
class _AnnotationEditDialogBody extends StatefulWidget {
  const _AnnotationEditDialogBody({
    required this.initialText,
    required this.initialColorHex,
    required this.onSave,
    required this.onDelete,
    this.initialControlOffset,
    this.onCurveOffsetChanged,
    this.onResetCurve,
  });

  final String initialText;
  final String? initialColorHex;
  final void Function(String nextText, String? nextColorHex) onSave;
  final VoidCallback onDelete;
  final Offset? initialControlOffset;
  final ValueChanged<Offset>? onCurveOffsetChanged;
  final VoidCallback? onResetCurve;

  @override
  State<_AnnotationEditDialogBody> createState() =>
      _AnnotationEditDialogBodyState();
}

class _AnnotationEditDialogBodyState extends State<_AnnotationEditDialogBody> {
  static const _palette = <({String label, String? hex, Color color})>[
    (label: '默认', hex: null, color: Color(0xFF3B6EF5)),
    (label: '翠绿', hex: '#059669', color: Color(0xFF059669)),
    (label: '琥珀', hex: '#D97706', color: Color(0xFFD97706)),
    (label: '绯红', hex: '#DC2626', color: Color(0xFFDC2626)),
    (label: '靛紫', hex: '#7C3AED', color: Color(0xFF7C3AED)),
    (label: '石板', hex: '#64748B', color: Color(0xFF64748B)),
  ];

  late final TextEditingController _textCtrl;
  late String? _selectedHex;
  Offset? _controlOffset;

  @override
  void initState() {
    super.initState();
    _textCtrl = TextEditingController(text: widget.initialText);
    _selectedHex = widget.initialColorHex;
    _controlOffset = widget.initialControlOffset;
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  void _stepCurve(Offset delta) {
    final next = (_controlOffset ?? Offset.zero) + delta;
    setState(() => _controlOffset = next);
    widget.onCurveOffsetChanged?.call(next);
  }

  void _resetCurve() {
    setState(() => _controlOffset = Offset.zero);
    widget.onResetCurve?.call();
  }

  @override
  Widget build(BuildContext context) {
    final curveOffset = _controlOffset;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AetherTextField(
          controller: _textCtrl,
          autofocus: true,
          label: '文字标签',
          hintText: '输入说明文字',
          size: AetherControlSize.small,
          clearOnEscape: false,
          onSubmitted: (_) {
            widget.onSave(_textCtrl.text, _selectedHex);
            Navigator.of(context).pop();
          },
        ),
        const SizedBox(height: 14),
        const Text('配色', style: TextStyle(fontSize: 12)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final item in _palette)
              GestureDetector(
                onTap: () => setState(() => _selectedHex = item.hex),
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: item.color,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: _selectedHex == item.hex
                          ? Theme.of(context).colorScheme.onSurface
                          : Colors.transparent,
                      width: 2.2,
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (curveOffset != null && widget.onCurveOffsetChanged != null) ...[
          const SizedBox(height: 14),
          Row(
            children: [
              const Text('曲线弧度', style: TextStyle(fontSize: 12)),
              const Spacer(),
              Text(
                '(${curveOffset.dx.round()}, ${curveOffset.dy.round()})',
                style: TextStyle(
                  fontSize: 11,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            spacing: 6,
            children: [
              AetherIconButton(
                key: const ValueKey('rel_curve_up_btn'),
                icon: AetherIcons.arrowUpward,
                semanticLabel: '向上弯曲',
                tooltip: '向上弯曲',
                variant: AetherIconButtonVariant.tonal,
                size: AetherControlSize.small,
                onPressed: () => _stepCurve(const Offset(0, -24)),
              ),
              AetherIconButton(
                key: const ValueKey('rel_curve_down_btn'),
                icon: AetherIcons.arrowDownward,
                semanticLabel: '向下弯曲',
                tooltip: '向下弯曲',
                variant: AetherIconButtonVariant.tonal,
                size: AetherControlSize.small,
                onPressed: () => _stepCurve(const Offset(0, 24)),
              ),
              AetherIconButton(
                key: const ValueKey('rel_curve_left_btn'),
                icon: AetherIcons.arrowBack,
                semanticLabel: '向左弯曲',
                tooltip: '向左弯曲',
                variant: AetherIconButtonVariant.tonal,
                size: AetherControlSize.small,
                onPressed: () => _stepCurve(const Offset(-24, 0)),
              ),
              AetherIconButton(
                key: const ValueKey('rel_curve_right_btn'),
                icon: AetherIcons.arrowForward,
                semanticLabel: '向右弯曲',
                tooltip: '向右弯曲',
                variant: AetherIconButtonVariant.tonal,
                size: AetherControlSize.small,
                onPressed: () => _stepCurve(const Offset(24, 0)),
              ),
              const Spacer(),
              AetherButton(
                key: const ValueKey('rel_curve_reset_btn'),
                label: '重置弧度',
                variant: AetherButtonVariant.outlined,
                size: AetherControlSize.small,
                onPressed: _resetCurve,
              ),
            ],
          ),
        ],
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          spacing: 8,
          children: [
            AetherButton(
              label: '删除',
              variant: AetherButtonVariant.text,
              tone: AetherTone.danger,
              size: AetherControlSize.small,
              onPressed: () {
                widget.onDelete();
                Navigator.of(context).pop();
              },
            ),
            AetherButton(
              label: '取消',
              variant: AetherButtonVariant.text,
              tone: AetherTone.neutral,
              size: AetherControlSize.small,
              onPressed: () => Navigator.of(context).pop(),
            ),
            AetherButton(
              label: '保存',
              variant: AetherButtonVariant.filled,
              size: AetherControlSize.small,
              onPressed: () {
                widget.onSave(_textCtrl.text, _selectedHex);
                Navigator.of(context).pop();
              },
            ),
          ],
        ),
      ],
    );
  }
}

/// 桌面外部文件拖入画布时的边框提示与命中目标节点高亮绘制层。
class _ExternalDropTargetPainter extends CustomPainter {
  _ExternalDropTargetPainter({
    required this.camera,
    required this.pointerListenable,
    required this.hoverNodeListenable,
    required this.nodeRects,
    required this.color,
  }) : super(
          repaint: Listenable.merge(<Listenable>[
            camera,
            pointerListenable,
            hoverNodeListenable,
          ]),
        );

  final CanvasCameraNotifier camera;
  final ValueNotifier<Offset?> pointerListenable;
  final ValueNotifier<String?> hoverNodeListenable;
  final Map<String, Rect> nodeRects;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // 1. 画布四边柔和提示框
    final borderRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(6, 6, math.max(0, size.width - 12), math.max(0, size.height - 12)),
      const Radius.circular(12),
    );
    canvas.drawRRect(
      borderRect,
      Paint()
        ..color = color.withValues(alpha: 0.04)
        ..style = PaintingStyle.fill,
    );
    canvas.drawRRect(
      borderRect,
      Paint()
        ..color = color.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    // 2. 悬停节点高亮或空白落点圆环
    final hoverId = hoverNodeListenable.value;
    final hoverWorld = hoverId == null ? null : nodeRects[hoverId];
    if (hoverWorld != null) {
      final s = camera.scale;
      final p = camera.pan;
      final vpRect = Rect.fromLTRB(
        hoverWorld.left * s + p.dx,
        hoverWorld.top * s + p.dy,
        hoverWorld.right * s + p.dx,
        hoverWorld.bottom * s + p.dy,
      ).inflate(5);
      final rrect = RRect.fromRectAndRadius(vpRect, const Radius.circular(12));
      canvas.drawRRect(
        rrect,
        Paint()
          ..color = color.withValues(alpha: 0.14)
          ..style = PaintingStyle.fill,
      );
      canvas.drawRRect(
        rrect,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2,
      );
    } else if (pointerListenable.value != null) {
      final pt = pointerListenable.value!;
      canvas.drawCircle(
        pt,
        14,
        Paint()
          ..color = color.withValues(alpha: 0.16)
          ..style = PaintingStyle.fill,
      );
      canvas.drawCircle(
        pt,
        5,
        Paint()
          ..color = color
          ..style = PaintingStyle.fill,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ExternalDropTargetPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.nodeRects != nodeRects;
  }
}

/// 右下角可折叠实时画布小地图（Minimap）：展示全图节点缩略分布与当前视口框，支持点击/拖动直达任意位置。
class _CanvasMinimapCard extends StatelessWidget {
  const _CanvasMinimapCard({
    super.key,
    required this.camera,
    required this.viewportSize,
    required this.layout,
    required this.rootNodeId,
    required this.selectedNodeIds,
    required this.accentColor,
    required this.isDark,
    required this.onJumpCameraPan,
  });

  static const double _width = 196.0;
  static const double _height = 128.0;
  static const double _pad = 10.0;

  final CanvasCameraNotifier camera;
  final Size viewportSize;
  final LayoutResult layout;
  final String rootNodeId;
  final Set<String> selectedNodeIds;
  final Color accentColor;
  final bool isDark;
  final ValueChanged<Offset> onJumpCameraPan;

  ({Rect worldBounds, double scale, Offset origin}) _computeMapping() {
    final wb = layout.bounds.inflate(80);
    final innerW = _width - _pad * 2;
    final innerH = _height - _pad * 2;
    final sx = innerW / math.max(1.0, wb.width);
    final sy = innerH / math.max(1.0, wb.height);
    final s = math.min(sx, sy);
    final drawnW = wb.width * s;
    final drawnH = wb.height * s;
    final ox = _pad + (innerW - drawnW) * 0.5 - wb.left * s;
    final oy = _pad + (innerH - drawnH) * 0.5 - wb.top * s;
    return (worldBounds: wb, scale: s, origin: Offset(ox, oy));
  }

  void _jumpToLocal(Offset localPos) {
    final m = _computeMapping();
    final worldPt = Offset(
      (localPos.dx - m.origin.dx) / m.scale,
      (localPos.dy - m.origin.dy) / m.scale,
    );
    final nextPan = Offset(
      viewportSize.width * 0.5 - worldPt.dx * camera.scale,
      viewportSize.height * 0.5 - worldPt.dy * camera.scale,
    );
    onJumpCameraPan(nextPan);
  }

  @override
  Widget build(BuildContext context) {
    final m = _computeMapping();
    return Container(
      width: _width,
      height: _height,
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF1A1E28).withValues(alpha: 0.90)
            : Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.10),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.36 : 0.10),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(11),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _jumpToLocal(d.localPosition),
          onPanStart: (d) => _jumpToLocal(d.localPosition),
          onPanUpdate: (d) => _jumpToLocal(d.localPosition),
          child: CustomPaint(
            painter: _MinimapPainter(
              camera: camera,
              viewportSize: viewportSize,
              layout: layout,
              rootNodeId: rootNodeId,
              selectedNodeIds: selectedNodeIds,
              accentColor: accentColor,
              isDark: isDark,
              mapScale: m.scale,
              mapOrigin: m.origin,
            ),
          ),
        ),
      ),
    );
  }
}

class _MinimapPainter extends CustomPainter {
  _MinimapPainter({
    required this.camera,
    required this.viewportSize,
    required this.layout,
    required this.rootNodeId,
    required this.selectedNodeIds,
    required this.accentColor,
    required this.isDark,
    required this.mapScale,
    required this.mapOrigin,
  }) : super(repaint: camera);

  final CanvasCameraNotifier camera;
  final Size viewportSize;
  final LayoutResult layout;
  final String rootNodeId;
  final Set<String> selectedNodeIds;
  final Color accentColor;
  final bool isDark;
  final double mapScale;
  final Offset mapOrigin;

  @override
  void paint(Canvas canvas, Size size) {
    final nodePaint = Paint()
      ..color = (isDark ? Colors.white : const Color(0xFF334155))
          .withValues(alpha: 0.36)
      ..style = PaintingStyle.fill;
    final rootPaint = Paint()
      ..color = accentColor.withValues(alpha: 0.92)
      ..style = PaintingStyle.fill;
    final selectedPaint = Paint()
      ..color = accentColor.withValues(alpha: 0.72)
      ..style = PaintingStyle.fill;
    final edgePaint = Paint()
      ..color = (isDark ? Colors.white : Colors.black).withValues(alpha: 0.16)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;

    for (final edge in layout.edges) {
      if (edge.style == EdgeStyle.none) continue;
      canvas.drawLine(
        Offset(edge.start.dx * mapScale + mapOrigin.dx,
            edge.start.dy * mapScale + mapOrigin.dy),
        Offset(edge.end.dx * mapScale + mapOrigin.dx,
            edge.end.dy * mapScale + mapOrigin.dy),
        edgePaint,
      );
    }

    for (final entry in layout.nodeRects.entries) {
      final r = entry.value;
      final mr = Rect.fromLTRB(
        r.left * mapScale + mapOrigin.dx,
        r.top * mapScale + mapOrigin.dy,
        math.max(r.left * mapScale + mapOrigin.dx + 2.5,
            r.right * mapScale + mapOrigin.dx),
        math.max(r.top * mapScale + mapOrigin.dy + 1.8,
            r.bottom * mapScale + mapOrigin.dy),
      );
      final paint = entry.key == rootNodeId
          ? rootPaint
          : (selectedNodeIds.contains(entry.key) ? selectedPaint : nodePaint);
      canvas.drawRRect(
        RRect.fromRectAndRadius(mr, const Radius.circular(1.5)),
        paint,
      );
    }

    // 当前可见相机视口在世界坐标中的矩形
    final camScale = camera.scale;
    final camPan = camera.pan;
    final vpWorldLeft = -camPan.dx / camScale;
    final vpWorldTop = -camPan.dy / camScale;
    final vpWorldRight = (viewportSize.width - camPan.dx) / camScale;
    final vpWorldBottom = (viewportSize.height - camPan.dy) / camScale;

    final vpMiniRect = Rect.fromLTRB(
      vpWorldLeft * mapScale + mapOrigin.dx,
      vpWorldTop * mapScale + mapOrigin.dy,
      vpWorldRight * mapScale + mapOrigin.dx,
      vpWorldBottom * mapScale + mapOrigin.dy,
    );
    final vpRRect = RRect.fromRectAndRadius(vpMiniRect, const Radius.circular(3));
    canvas.drawRRect(
      vpRRect,
      Paint()
        ..color = accentColor.withValues(alpha: 0.12)
        ..style = PaintingStyle.fill,
    );
    canvas.drawRRect(
      vpRRect,
      Paint()
        ..color = accentColor.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3,
    );
  }

  @override
  bool shouldRepaint(covariant _MinimapPainter oldDelegate) {
    return oldDelegate.layout != layout ||
        oldDelegate.selectedNodeIds != selectedNodeIds ||
        oldDelegate.viewportSize != viewportSize ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.isDark != isDark;
  }
}

class _QuickAddDotButton extends StatefulWidget {
  const _QuickAddDotButton({
    super.key,
    required this.tooltip,
    required this.accentColor,
    required this.haloColor,
    required this.onTap,
  });

  final String tooltip;
  final Color accentColor;
  final Color haloColor;
  final VoidCallback onTap;

  @override
  State<_QuickAddDotButton> createState() => _QuickAddDotButtonState();
}

class _QuickAddDotButtonState extends State<_QuickAddDotButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return ExMindTooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedScale(
            scale: _hovered ? 1.15 : 1.0,
            duration: const Duration(milliseconds: 110),
            child: Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: widget.accentColor,
                border: Border.all(color: widget.haloColor, width: 1.6),
                boxShadow: [
                  BoxShadow(
                    color: widget.accentColor.withValues(alpha: 0.28),
                    blurRadius: 5,
                    offset: const Offset(0, 1.5),
                  ),
                ],
              ),
              child: const AetherIcon(
                AetherIcons.add,
                size: 12,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 左键空白画布拖出的半透明框选矩形，直接订阅 ValueNotifier 独立重绘，不触发节点树重建。
class _MarqueeSelectionPainter extends CustomPainter {
  _MarqueeSelectionPainter({
    required this.rectListenable,
    required this.color,
  }) : super(repaint: rectListenable);

  final ValueNotifier<Rect?> rectListenable;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = rectListenable.value;
    if (rect == null || (rect.width < 2 && rect.height < 2)) return;

    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(4));
    final fillPaint = Paint()
      ..color = color.withValues(alpha: 0.12)
      ..style = PaintingStyle.fill;
    final strokePaint = Paint()
      ..color = color.withValues(alpha: 0.78)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25;
    canvas.drawRRect(rrect, fillPaint);
    canvas.drawRRect(rrect, strokePaint);
  }

  @override
  bool shouldRepaint(covariant _MarqueeSelectionPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.rectListenable != rectListenable;
  }
}

/// 自由节点选中时出现在入边侧的悬浮「连接到上一级」手柄：
/// 支持单击进入点选目标父节点模式，也支持按住直接拖线到目标节点松手即连（鼠标与触控屏均适用）。
class _QuickConnectParentButton extends StatefulWidget {
  const _QuickConnectParentButton({
    super.key,
    required this.tooltip,
    required this.accentColor,
    required this.haloColor,
    required this.onTap,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
    required this.onDragCancel,
  });

  final String tooltip;
  final Color accentColor;
  final Color haloColor;
  final VoidCallback onTap;
  final ValueChanged<Offset> onDragStart;
  final ValueChanged<Offset> onDragUpdate;
  final VoidCallback onDragEnd;
  final VoidCallback onDragCancel;

  @override
  State<_QuickConnectParentButton> createState() =>
      _QuickConnectParentButtonState();
}

class _QuickConnectParentButtonState extends State<_QuickConnectParentButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return ExMindTooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onPanStart: (details) => widget.onDragStart(details.globalPosition),
          onPanUpdate: (details) => widget.onDragUpdate(details.globalPosition),
          onPanEnd: (_) => widget.onDragEnd(),
          onPanCancel: widget.onDragCancel,
          child: AnimatedScale(
            scale: _hovered ? 1.15 : 1.0,
            duration: const Duration(milliseconds: 110),
            child: Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: widget.haloColor,
                border: Border.all(color: widget.accentColor, width: 1.6),
                boxShadow: [
                  BoxShadow(
                    color: widget.accentColor.withValues(alpha: 0.24),
                    blurRadius: 5,
                    offset: const Offset(0, 1.5),
                  ),
                ],
              ),
              child: Center(
                child: ExMindGlyphIcon(
                  ExMindGlyph.connectParent,
                  size: 12,
                  color: widget.accentColor,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 自由节点连接到上一级时的实时弹性贝塞尔连线与目标节点吸附高亮框（60fps 纯绘制层）。
class _ConnectParentPreviewPainter extends CustomPainter {
  _ConnectParentPreviewPainter({
    required this.camera,
    required this.pointerListenable,
    required this.hoverTargetListenable,
    required this.sourceNodeIds,
    required this.nodeRects,
    required this.color,
    this.isRelationshipMode = false,
  }) : super(
          repaint: Listenable.merge(<Listenable>[
            camera,
            pointerListenable,
            hoverTargetListenable,
          ]),
        );

  final CanvasCameraNotifier camera;
  final ValueNotifier<Offset?> pointerListenable;
  final ValueNotifier<String?> hoverTargetListenable;
  final List<String> sourceNodeIds;
  final Map<String, Rect> nodeRects;
  final Color color;
  final bool isRelationshipMode;

  Rect _worldToViewport(Rect worldRect) {
    final s = camera.scale;
    final p = camera.pan;
    return Rect.fromLTRB(
      worldRect.left * s + p.dx,
      worldRect.top * s + p.dy,
      worldRect.right * s + p.dx,
      worldRect.bottom * s + p.dy,
    );
  }

  Offset _worldPointToViewport(Offset worldPoint) =>
      Offset(worldPoint.dx * camera.scale + camera.pan.dx,
          worldPoint.dy * camera.scale + camera.pan.dy);

  @override
  void paint(Canvas canvas, Size size) {
    final hoverId = hoverTargetListenable.value;
    final hoverWorld = hoverId == null ? null : nodeRects[hoverId];
    final hoverVp = hoverWorld == null ? null : _worldToViewport(hoverWorld);
    final pointer = pointerListenable.value;

    // 1. 高亮当前悬停的合法目标节点
    if (hoverVp != null) {
      final highlight = RRect.fromRectAndRadius(
        hoverVp.inflate(4),
        const Radius.circular(12),
      );
      canvas.drawRRect(
        highlight,
        Paint()
          ..color = color.withValues(alpha: 0.14)
          ..style = PaintingStyle.fill,
      );
      canvas.drawRRect(
        highlight,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2,
      );
    }

    // 2. 绘制实时预览连线
    final targetPointFallback = pointer;
    if (hoverVp == null && targetPointFallback == null) return;

    final linePaint = Paint()
      ..color = hoverVp != null ? color : color.withValues(alpha: 0.78)
      ..style = PaintingStyle.stroke
      ..strokeWidth = hoverVp != null ? 2.4 : 1.85
      ..strokeCap = StrokeCap.round;

    final dotPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    for (final srcId in sourceNodeIds) {
      final srcWorld = nodeRects[srcId];
      if (srcWorld == null) continue;
      final srcVp = _worldToViewport(srcWorld);

      if (isRelationshipMode) {
        final pointerWorld = pointer == null
            ? (hoverWorld?.center ?? srcWorld.center)
            : (pointer - camera.pan) / camera.scale;
        final Offset? dstAnchor = hoverWorld == null
            ? null
            : MindRelationship.normalizeAnchorOnRect(hoverWorld, pointerWorld);
        final Offset endWorld = (hoverWorld != null && dstAnchor != null)
            ? MindRelationship.resolveAnchorPoint(hoverWorld, dstAnchor)
            : pointerWorld;
        final srcAnchor =
            MindRelationship.normalizeAnchorOnRect(srcWorld, endWorld);
        final startWorld =
            MindRelationship.resolveAnchorPoint(srcWorld, srcAnchor);

        final start = _worldPointToViewport(startWorld);
        final end = _worldPointToViewport(endWorld);
        final diff = end - start;
        final dist = math.max(1.0, diff.distance);
        final handleLen = (dist * 0.34).clamp(40.0, 200.0);
        final srcNormal = MindRelationship.resolveAnchorNormal(srcAnchor);
        final dstNormal = dstAnchor != null
            ? MindRelationship.resolveAnchorNormal(dstAnchor)
            : Offset(-diff.dx / dist, -diff.dy / dist);

        final c1 = start + srcNormal * handleLen;
        final c2 = end + dstNormal * handleLen;

        final path = Path()
          ..moveTo(start.dx, start.dy)
          ..cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, end.dx, end.dy);

        // 虚线预览（与正式跨分支联系线风格一致）
        for (final metric in path.computeMetrics()) {
          var d = 0.0;
          while (d < metric.length) {
            final next = math.min(d + 7.0, metric.length);
            canvas.drawPath(metric.extractPath(d, next), linePaint);
            d = next + 4.5;
          }
        }

        // 起点端口与自定义方向箭头 + 目标吸附端口外环
        canvas.drawCircle(start, 4.2, dotPaint);
        final t = (end - c2).distance > 0.001 ? (end - c2) : diff;
        final tLen = t.distance;
        if (tLen > 0.001) {
          final u = Offset(t.dx / tLen, t.dy / tLen);
          final perp = Offset(-u.dy, u.dx);
          const arrowLen = 10.0;
          const arrowHalfW = 5.0;
          final arrow = Path()
            ..moveTo(end.dx, end.dy)
            ..lineTo(
              end.dx - u.dx * arrowLen + perp.dx * arrowHalfW,
              end.dy - u.dy * arrowLen + perp.dy * arrowHalfW,
            )
            ..lineTo(
              end.dx - u.dx * arrowLen - perp.dx * arrowHalfW,
              end.dy - u.dy * arrowLen - perp.dy * arrowHalfW,
            )
            ..close();
          canvas.drawPath(arrow, dotPaint);
        }
        if (hoverVp != null) {
          canvas.drawCircle(
            end,
            7.5,
            Paint()..color = color.withValues(alpha: 0.22),
          );
          canvas.drawCircle(
            end,
            4.5,
            Paint()
              ..color = Colors.white
              ..style = PaintingStyle.fill,
          );
          canvas.drawCircle(
            end,
            4.5,
            Paint()
              ..color = color
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.0,
          );
        }
        continue;
      }

      final destCenter = hoverVp?.center ?? targetPointFallback!;
      final targetIsLeft = destCenter.dx < srcVp.center.dx;
      final start = Offset(
        targetIsLeft ? srcVp.left : srcVp.right,
        srcVp.center.dy,
      );
      final end = hoverVp != null
          ? Offset(
              targetIsLeft ? hoverVp.right : hoverVp.left,
              hoverVp.center.dy,
            )
          : targetPointFallback!;

      final dx = (end.dx - start.dx).abs().clamp(36.0, 220.0) * 0.5;
      final c1 = Offset(start.dx + (targetIsLeft ? -dx : dx), start.dy);
      final c2 = Offset(end.dx + (targetIsLeft ? dx : -dx), end.dy);

      final path = Path()
        ..moveTo(start.dx, start.dy)
        ..cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, end.dx, end.dy);
      canvas.drawPath(path, linePaint);

      canvas.drawCircle(start, 3.5, dotPaint);
      canvas.drawCircle(end, hoverVp != null ? 5.0 : 3.5, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _ConnectParentPreviewPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.sourceNodeIds != sourceNodeIds ||
        oldDelegate.nodeRects != nodeRects ||
        oldDelegate.isRelationshipMode != isRelationshipMode;
  }
}

class _AutoDragOverlayState {
  const _AutoDragOverlayState({
    required this.pointerLocal,
    this.dropTarget,
    this.blankBranchSide,
  });

  final Offset pointerLocal;
  final DropPreviewTarget? dropTarget;
  final int? blankBranchSide;
}

/// 自动排版拖拽落点独立覆盖层（纯 CustomPaint，零 worldScene 重绘）。
class _AutoDragDropOverlayPainter extends CustomPainter {
  _AutoDragDropOverlayPainter({
    required this.camera,
    required this.dragStateListenable,
    required this.accentColor,
  }) : super(
          repaint: Listenable.merge(<Listenable>[camera, dragStateListenable]),
        );

  final CanvasCameraNotifier camera;
  final ValueListenable<_AutoDragOverlayState?> dragStateListenable;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final drop = dragStateListenable.value?.dropTarget;
    if (drop == null) return;
    canvas.save();
    canvas.translate(camera.pan.dx, camera.pan.dy);
    canvas.scale(camera.scale);
    MindMapEdgePainter.paintDropPreviewTarget(canvas, drop, accentColor);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _AutoDragDropOverlayPainter oldDelegate) {
    return oldDelegate.accentColor != accentColor ||
        oldDelegate.camera != camera ||
        oldDelegate.dragStateListenable != dragStateListenable;
  }
}

/// 自由排版拖动时的局部动态连线层（仅重绘与被拖子树相连的边，零整树重排）。
class _FreeDragLiveEdgesPainter extends CustomPainter {
  _FreeDragLiveEdgesPainter({
    required this.camera,
    required this.deltaListenable,
    required this.edges,
    required this.movingIds,
    required this.edgeColor,
    required this.activeEdgeColor,
    required this.selectedPathIds,
    required this.focusedIds,
  }) : super(
          repaint: Listenable.merge(<Listenable>[camera, deltaListenable]),
        );

  final CanvasCameraNotifier camera;
  final ValueListenable<Offset> deltaListenable;
  final List<LayoutEdge> edges;
  final Set<String> movingIds;
  final Color edgeColor;
  final Color activeEdgeColor;
  final Set<String> selectedPathIds;
  final Set<String> focusedIds;

  @override
  void paint(Canvas canvas, Size size) {
    if (edges.isEmpty) return;
    final delta = deltaListenable.value;
    final hasFocusFilter = focusedIds.isNotEmpty;
    canvas.save();
    canvas.translate(camera.pan.dx, camera.pan.dy);
    canvas.scale(camera.scale);

    for (final edge in edges) {
      if (edge.style == EdgeStyle.none) continue;
      final parentMoving = movingIds.contains(edge.parentId);
      final childMoving = movingIds.contains(edge.childId);
      final shifted = LayoutEdge(
        parentId: edge.parentId,
        childId: edge.childId,
        start: parentMoving ? edge.start + delta : edge.start,
        end: childMoving ? edge.end + delta : edge.end,
        style: edge.style,
        depth: edge.depth,
        color: edge.color,
        endpoint: edge.endpoint,
        strokeWidth: edge.strokeWidth,
        isVertical: edge.isVertical,
        isLeftward: edge.isLeftward,
      );
      final isOnSelectedPath = selectedPathIds.contains(edge.parentId) &&
          selectedPathIds.contains(edge.childId);
      final isFocused = !hasFocusFilter ||
          (focusedIds.contains(edge.parentId) &&
              focusedIds.contains(edge.childId));
      final baseColor = edge.color ?? edgeColor;
      final strokeColor =
          isOnSelectedPath ? (edge.color ?? activeEdgeColor) : baseColor;
      final effectiveWidth =
          isOnSelectedPath ? edge.strokeWidth + 0.8 : edge.strokeWidth;
      final resolvedColor = strokeColor.withValues(
        alpha: isFocused ? (isOnSelectedPath ? 0.98 : 0.72) : 0.14,
      );
      final path = MindMapEdgePainter.buildEdgePath(shifted);
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = effectiveWidth
        ..color = resolvedColor;

      if (shifted.style == EdgeStyle.dashed) {
        MindMapEdgePainter.drawDashedPath(canvas, path, paint, 6, 4);
      } else {
        canvas.drawPath(path, paint);
      }
      if (shifted.endpoint != BranchEndpointStyle.none) {
        MindMapEdgePainter.drawEndpoint(
          canvas,
          shifted.endpoint,
          shifted.end,
          shifted.isVertical
              ? const Offset(0, 1)
              : (shifted.isLeftward ? const Offset(-1, 0) : const Offset(1, 0)),
          resolvedColor,
          effectiveWidth,
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FreeDragLiveEdgesPainter oldDelegate) {
    return oldDelegate.edgeColor != edgeColor ||
        oldDelegate.activeEdgeColor != activeEdgeColor ||
        oldDelegate.edges != edges ||
        oldDelegate.movingIds != movingIds ||
        !setEquals(oldDelegate.selectedPathIds, selectedPathIds) ||
        !setEquals(oldDelegate.focusedIds, focusedIds);
  }
}
