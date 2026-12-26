import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../models/mind_map_project.dart';
import '../models/mind_node.dart';
import '../theme/node_palette.dart';

/// 右侧检视器里使用的微型图形预览：形状轮廓、结构简图、配色方案缩略导图。
class ShapeMiniPreview extends StatelessWidget {
  const ShapeMiniPreview({
    super.key,
    required this.shape,
    required this.color,
    this.size = const Size(28, 16),
  });

  final NodeShape shape;
  final Color color;
  final Size size;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: size,
      painter: _ShapeMiniPainter(shape: shape, color: color),
    );
  }
}

class _ShapeMiniPainter extends CustomPainter {
  const _ShapeMiniPainter({required this.shape, required this.color});

  final NodeShape shape;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final inset = rect.deflate(1.4);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;

    switch (shape) {
      case NodeShape.roundedRect:
        canvas.drawRRect(
          RRect.fromRectAndRadius(inset, const Radius.circular(4)),
          stroke,
        );
      case NodeShape.rect:
        canvas.drawRect(inset, stroke);
      case NodeShape.capsule:
        canvas.drawRRect(
          RRect.fromRectAndRadius(inset, Radius.circular(inset.height / 2)),
          stroke,
        );
      case NodeShape.ellipse:
        canvas.drawOval(inset, stroke);
      case NodeShape.diamond:
        final p = Path()
          ..moveTo(inset.center.dx, inset.top)
          ..lineTo(inset.right, inset.center.dy)
          ..lineTo(inset.center.dx, inset.bottom)
          ..lineTo(inset.left, inset.center.dy)
          ..close();
        canvas.drawPath(p, stroke);
      case NodeShape.parallelogram:
        final dx = inset.width * 0.18;
        final p = Path()
          ..moveTo(inset.left + dx, inset.top)
          ..lineTo(inset.right, inset.top)
          ..lineTo(inset.right - dx, inset.bottom)
          ..lineTo(inset.left, inset.bottom)
          ..close();
        canvas.drawPath(p, stroke);
      case NodeShape.hexagon:
        final dx = inset.width * 0.2;
        final p = Path()
          ..moveTo(inset.left + dx, inset.top)
          ..lineTo(inset.right - dx, inset.top)
          ..lineTo(inset.right, inset.center.dy)
          ..lineTo(inset.right - dx, inset.bottom)
          ..lineTo(inset.left + dx, inset.bottom)
          ..lineTo(inset.left, inset.center.dy)
          ..close();
        canvas.drawPath(p, stroke);
      case NodeShape.underline:
        canvas.drawLine(
          Offset(inset.left + 1, inset.bottom - 2),
          Offset(inset.right - 1, inset.bottom - 2),
          stroke,
        );
      case NodeShape.doubleUnderline:
        canvas.drawLine(
          Offset(inset.left + 1, inset.bottom - 4.5),
          Offset(inset.right - 1, inset.bottom - 4.5),
          stroke,
        );
        canvas.drawLine(
          Offset(inset.left + 1, inset.bottom - 1.2),
          Offset(inset.right - 1, inset.bottom - 1.2),
          stroke,
        );
    }
  }

  @override
  bool shouldRepaint(covariant _ShapeMiniPainter oldDelegate) =>
      oldDelegate.shape != shape || oldDelegate.color != color;
}

/// 5 种导图结构的微型示意图。
class StructureMiniPreview extends StatelessWidget {
  const StructureMiniPreview({
    super.key,
    required this.structure,
    required this.accentColor,
    required this.lineColor,
    this.size = const Size(42, 24),
  });

  final MapStructure structure;
  final Color accentColor;
  final Color lineColor;
  final Size size;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: size,
      painter: _StructureMiniPainter(
        structure: structure,
        accentColor: accentColor,
        lineColor: lineColor,
      ),
    );
  }
}

class _StructureMiniPainter extends CustomPainter {
  const _StructureMiniPainter({
    required this.structure,
    required this.accentColor,
    required this.lineColor,
  });

  final MapStructure structure;
  final Color accentColor;
  final Color lineColor;

  @override
  void paint(Canvas canvas, Size size) {
    final rootFill = Paint()..color = accentColor;
    final childFill = Paint()..color = lineColor.withValues(alpha: 0.72);
    final linePaint = Paint()
      ..color = lineColor.withValues(alpha: 0.6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;

    void box(Rect r, Paint paint, [double radius = 2.0]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(r, Radius.circular(radius)),
        paint,
      );
    }

    final w = size.width;
    final h = size.height;
    final cy = h / 2;

    switch (structure) {
      case MapStructure.mindMap:
        final root = Rect.fromCenter(center: Offset(w / 2, cy), width: 10, height: 6);
        box(root, rootFill, 2.5);
        for (final dy in [-7.0, 0.0, 7.0]) {
          final rChild = Rect.fromLTWH(w - 9, cy + dy - 1.8, 8, 3.6);
          final lChild = Rect.fromLTWH(1, cy + dy - 1.8, 8, 3.6);
          canvas.drawLine(Offset(root.right, cy), Offset(rChild.left, rChild.center.dy), linePaint);
          canvas.drawLine(Offset(root.left, cy), Offset(lChild.right, lChild.center.dy), linePaint);
          box(rChild, childFill, 1.4);
          box(lChild, childFill, 1.4);
        }
      case MapStructure.logicRight:
        final root = Rect.fromLTWH(2, cy - 3.5, 11, 7);
        box(root, rootFill, 2.2);
        final trunkX = root.right + 5;
        canvas.drawLine(Offset(root.right, cy), Offset(trunkX, cy), linePaint);
        canvas.drawLine(Offset(trunkX, 4.5), Offset(trunkX, h - 4.5), linePaint);
        for (final y in [4.5, cy, h - 4.5]) {
          canvas.drawLine(Offset(trunkX, y), Offset(w - 13, y), linePaint);
          box(Rect.fromLTWH(w - 13, y - 2, 11, 4), childFill, 1.5);
        }
      case MapStructure.logicLeft:
        final root = Rect.fromLTWH(w - 13, cy - 3.5, 11, 7);
        box(root, rootFill, 2.2);
        final trunkX = root.left - 5;
        canvas.drawLine(Offset(root.left, cy), Offset(trunkX, cy), linePaint);
        canvas.drawLine(Offset(trunkX, 4.5), Offset(trunkX, h - 4.5), linePaint);
        for (final y in [4.5, cy, h - 4.5]) {
          canvas.drawLine(Offset(trunkX, y), Offset(13, y), linePaint);
          box(Rect.fromLTWH(2, y - 2, 11, 4), childFill, 1.5);
        }
      case MapStructure.brace:
        final root = Rect.fromLTWH(2, cy - 3.5, 11, 7);
        box(root, rootFill, 2.2);
        final bx = root.right + 5;
        final brace = Path()
          ..moveTo(bx + 3.5, 3.5)
          ..quadraticBezierTo(bx, 3.5, bx, 8)
          ..lineTo(bx, cy - 2)
          ..quadraticBezierTo(bx, cy, bx - 3, cy)
          ..quadraticBezierTo(bx, cy, bx, cy + 2)
          ..lineTo(bx, h - 8)
          ..quadraticBezierTo(bx, h - 3.5, bx + 3.5, h - 3.5);
        canvas.drawPath(brace, linePaint);
        for (final y in [4.5, cy, h - 4.5]) {
          box(Rect.fromLTWH(w - 14, y - 2, 12, 4), childFill, 1.5);
        }
      case MapStructure.orgChart:
        final root = Rect.fromCenter(center: Offset(w / 2, 5.5), width: 14, height: 6.5);
        box(root, rootFill, 2.2);
        final midY = h * 0.56;
        canvas.drawLine(Offset(w / 2, root.bottom), Offset(w / 2, midY), linePaint);
        canvas.drawLine(Offset(7, midY), Offset(w - 7, midY), linePaint);
        for (final x in [7.0, w / 2, w - 7.0]) {
          canvas.drawLine(Offset(x, midY), Offset(x, h - 7), linePaint);
          box(Rect.fromCenter(center: Offset(x, h - 4.5), width: 9.5, height: 4.5), childFill, 1.5);
        }
    }
  }

  @override
  bool shouldRepaint(covariant _StructureMiniPainter oldDelegate) =>
      oldDelegate.structure != structure ||
      oldDelegate.accentColor != accentColor ||
      oldDelegate.lineColor != lineColor;
}

/// 配色方案微型导图预览卡片。
class ColorSchemeThumbnailCard extends StatelessWidget {
  const ColorSchemeThumbnailCard({
    super.key,
    required this.palette,
    required this.selected,
    required this.isDark,
    required this.onTap,
  });

  final MapColorScheme palette;
  final bool selected;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = isDark ? palette.canvasBgDark : palette.canvasBgLight;
    final darkCanvas = bg.computeLuminance() < 0.45;
    final swatches = palette.previewSwatches;

    return AetherCard(
      compact: true,
      selected: selected,
      variant:
          selected ? AetherCardVariant.outlined : AetherCardVariant.filled,
      magneticHover: false,
      elevateOnHover: false,
      borderRadius: BorderRadius.circular(10),
      padding: EdgeInsets.all(selected ? 1.5 : 1.0),
      onPressed: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8.5),
        child: ColoredBox(
          color: bg,
          child: Stack(
            children: [
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 7, 8, 22),
                  child: CustomPaint(
                    painter: _MiniMapPalettePainter(
                      rootColor: palette.rootFill,
                      branchColors: swatches,
                      lineColor: (darkCanvas ? Colors.white : Colors.black)
                          .withValues(alpha: 0.28),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 6,
                right: 6,
                bottom: 4,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        palette.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: darkCanvas
                              ? Colors.white.withValues(alpha: 0.92)
                              : const Color(0xFF1F2937),
                        ),
                      ),
                    ),
                    if (selected) ...[
                      const SizedBox(width: 4),
                      AetherIcon(
                        AetherIcons.checkCircle,
                        size: 13,
                        filled: true,
                        color: scheme.primary,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniMapPalettePainter extends CustomPainter {
  const _MiniMapPalettePainter({
    required this.rootColor,
    required this.branchColors,
    required this.lineColor,
  });

  final Color rootColor;
  final List<Color> branchColors;
  final Color lineColor;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final root = Rect.fromLTWH(2, cy - 5.5, size.width * 0.34, 11);
    canvas.drawRRect(
      RRect.fromRectAndRadius(root, const Radius.circular(3.5)),
      Paint()..color = rootColor,
    );

    final count = branchColors.length >= 3 ? 3 : branchColors.length;
    if (count == 0) return;

    final startX = root.right;
    final childX = size.width * 0.56;
    final childW = size.width * 0.4;
    final ys = count == 3
        ? <double>[4.5, cy, size.height - 4.5]
        : List<double>.generate(
            count,
            (i) => (i + 1) * size.height / (count + 1),
          );

    for (var i = 0; i < count; i++) {
      final y = ys[i];
      final color = branchColors[i % branchColors.length];
      final path = Path()
        ..moveTo(startX, cy)
        ..cubicTo(
          (startX + childX) / 2,
          cy,
          (startX + childX) / 2,
          y,
          childX,
          y,
        );
      canvas.drawPath(
        path,
        Paint()
          ..color = color.withValues(alpha: 0.78)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(childX, y - 3.2, childW, 6.4),
          const Radius.circular(2.4),
        ),
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MiniMapPalettePainter oldDelegate) =>
      oldDelegate.rootColor != rootColor ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.branchColors != branchColors;
}
