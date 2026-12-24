import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

import '../models/mind_node.dart';
import '../state/mind_map_controller.dart';
import 'tree_layout_engine.dart';

/// 共享画布相机状态：平移、缩放与窗口尺寸居中偏移只驱动轻量 GPU 变换，不重建节点树。
class CanvasCameraNotifier extends ChangeNotifier {
  Offset _pan = Offset.zero;
  double _scale = 1.0;

  Offset get pan => _pan;
  double get scale => _scale;

  void setTransform(Offset pan, double scale) {
    if (_pan == pan && (_scale - scale).abs() < 0.0001) return;
    _pan = pan;
    _scale = scale;
    notifyListeners();
  }

  /// 在 build 阶段同步预对齐相机坐标（不触发额外通知，避免切换画布时出现 1 帧旧相机闪烁）。
  void setTransformSilent(Offset pan, double scale) {
    _pan = pan;
    _scale = scale;
  }

  void panBy(Offset delta) {
    if (delta == Offset.zero) return;
    _pan += delta;
    notifyListeners();
  }
}

/// 随画布平移与缩放同步流动的柔和点阵背景：
/// 使用缓存的单格高分纹理 + ImageShader 平铺，无论 1080p 还是 4K 全屏仅需 1 次 GPU 绘制调用。
class CanvasGridPainter extends CustomPainter {
  CanvasGridPainter({
    required this.camera,
    required this.dotColor,
    required this.devicePixelRatio,
  }) : super(repaint: camera);

  final CanvasCameraNotifier camera;
  final Color dotColor;
  final double devicePixelRatio;

  static const int _maxTileCacheEntries = 8;
  static final Map<int, ({ui.Image image, double invScale})> _tileCache =
      <int, ({ui.Image image, double invScale})>{};

  static ({ui.Image image, double invScale}) _getOrCreateTile({
    required double spacing,
    required double radius,
    required Color dotColor,
    required double dpr,
  }) {
    final oversample = dpr.clamp(1.0, 2.5);
    final tilePx = (spacing * oversample).round().clamp(12, 512);
    final radiusPx = (radius * oversample).clamp(0.8, 12.0);
    final radiusKey = (radiusPx * 10).round();
    final key = Object.hash(tilePx, radiusKey, dotColor.toARGB32());

    final cached = _tileCache[key];
    if (cached != null) return cached;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final paint = Paint()
      ..color = dotColor
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    final center = tilePx * 0.5;
    canvas.drawCircle(Offset(center, center), radiusPx, paint);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(tilePx, tilePx);
    picture.dispose();

    final entry = (image: image, invScale: spacing / tilePx);
    if (_tileCache.length >= _maxTileCacheEntries) {
      _tileCache.remove(_tileCache.keys.first)?.image.dispose();
    }
    _tileCache[key] = entry;
    return entry;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final scale = camera.scale;
    final spacing = 28.0 * scale;
    if (spacing < 10.0 || size.isEmpty) return;

    final radius = (1.35 * scale).clamp(0.85, 1.85);
    final tile = _getOrCreateTile(
      spacing: spacing,
      radius: radius,
      dotColor: dotColor,
      dpr: devicePixelRatio,
    );

    final startX = (camera.pan.dx % spacing) - spacing * 0.5;
    final startY = (camera.pan.dy % spacing) - spacing * 0.5;
    final matrix = Float64List(16)
      ..[0] = tile.invScale
      ..[5] = tile.invScale
      ..[10] = 1.0
      ..[15] = 1.0
      ..[12] = startX
      ..[13] = startY;

    final paint = Paint()
      ..shader = ui.ImageShader(
        tile.image,
        TileMode.repeated,
        TileMode.repeated,
        matrix,
        filterQuality: FilterQuality.low,
      );
    canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(covariant CanvasGridPainter oldDelegate) {
    return oldDelegate.camera != camera ||
        oldDelegate.dotColor != dotColor ||
        (oldDelegate.devicePixelRatio - devicePixelRatio).abs() > 0.01;
  }
}

/// 自动排版拖拽时的目标落点指示信息。
class DropPreviewTarget {
  const DropPreviewTarget({
    required this.targetId,
    required this.targetRect,
    required this.zone,
  });

  final String targetId;
  final Rect targetRect;
  final DropZone zone;
}

/// 绘制节点间连线、花括号、终点箭头与自动排版拖拽指示器（固定在世界场景坐标内，相机平移/缩放零重绘）。
class MindMapEdgePainter extends CustomPainter {
  const MindMapEdgePainter({
    required this.edges,
    required this.braceGroups,
    required this.worldOrigin,
    required this.edgeColor,
    required this.activeEdgeColor,
    required this.dropAccentColor,
    required this.selectedPathIds,
    required this.focusedIds,
    required this.dropTarget,
    this.selectedEdgeChildId,
  });

  final List<LayoutEdge> edges;
  final List<BraceGroup> braceGroups;
  final Offset worldOrigin;
  final Color edgeColor;
  final Color activeEdgeColor;
  final Color dropAccentColor;
  final Set<String> selectedPathIds;
  final Set<String> focusedIds;
  final DropPreviewTarget? dropTarget;
  final String? selectedEdgeChildId;

  /// 在世界坐标下沿所有可见连线的实际几何路径做精确命中检测，返回距离光标最近的连线。
  static LayoutEdge? hitTestEdge(
    List<LayoutEdge> edges,
    Offset worldPoint, {
    double tolerance = 11.0,
  }) {
    LayoutEdge? bestEdge;
    var bestDist = tolerance;

    for (final edge in edges) {
      if (edge.style == EdgeStyle.none) continue;
      final bbox = Rect.fromPoints(edge.start, edge.end).inflate(tolerance + 32);
      if (!bbox.contains(worldPoint)) continue;

      final path = buildEdgePath(edge);
      for (final metric in path.computeMetrics()) {
        final len = metric.length;
        if (len <= 0) continue;
        final steps = math.max(8, (len / 8.0).ceil());
        for (var i = 0; i <= steps; i++) {
          final tangent = metric.getTangentForOffset(len * i / steps);
          if (tangent == null) continue;
          final d = (tangent.position - worldPoint).distance;
          if (d < bestDist) {
            bestDist = d;
            bestEdge = edge;
          }
        }
      }
    }
    return bestEdge;
  }

  /// 计算指定连线在世界坐标中的曲线中点，用于锚定悬浮连线样式调节条。
  static Offset edgeMidpoint(LayoutEdge edge) {
    final path = buildEdgePath(edge);
    for (final metric in path.computeMetrics()) {
      final tangent = metric.getTangentForOffset(metric.length * 0.5);
      if (tangent != null) return tangent.position;
    }
    return (edge.start + edge.end) * 0.5;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(-worldOrigin.dx, -worldOrigin.dy);

    final hasFocusFilter = focusedIds.isNotEmpty;

    // 1. 绘制普通结构连线
    for (final edge in edges) {
      if (edge.style == EdgeStyle.none) continue;

      final isEdgeSelected = selectedEdgeChildId == edge.childId;
      final isOnSelectedPath = isEdgeSelected ||
          (selectedPathIds.contains(edge.parentId) &&
              selectedPathIds.contains(edge.childId));
      final isFocused = isEdgeSelected ||
          !hasFocusFilter ||
          (focusedIds.contains(edge.parentId) &&
              focusedIds.contains(edge.childId));

      final baseColor = edge.color ?? edgeColor;
      final strokeColor = isEdgeSelected
          ? (edge.color ?? activeEdgeColor)
          : (isOnSelectedPath ? (edge.color ?? activeEdgeColor) : baseColor);
      final effectiveWidth = isEdgeSelected
          ? edge.strokeWidth + 1.2
          : (isOnSelectedPath ? edge.strokeWidth + 0.8 : edge.strokeWidth);
      final resolvedColor = strokeColor.withValues(
        alpha: isFocused ? (isOnSelectedPath ? 0.98 : 0.72) : 0.14,
      );

      final path = buildEdgePath(edge);

      // 连线被直接选中时绘制柔和外发光轨道与起止端点标识
      if (isEdgeSelected) {
        final haloPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = effectiveWidth + 7.0
          ..color = activeEdgeColor.withValues(alpha: 0.22);
        canvas.drawPath(path, haloPaint);
      }

      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = effectiveWidth
        ..color = resolvedColor;

      if (edge.style == EdgeStyle.dashed) {
        _drawDashedPath(canvas, path, paint, 6, 4);
      } else {
        canvas.drawPath(path, paint);
      }

      if (edge.endpoint != BranchEndpointStyle.none) {
        _drawEndpoint(
          canvas,
          edge.endpoint,
          edge.end,
          edge.isVertical
              ? const Offset(0, 1)
              : (edge.isLeftward ? const Offset(-1, 0) : const Offset(1, 0)),
          resolvedColor,
          effectiveWidth,
        );
      }

      if (isEdgeSelected) {
        final dotFill = Paint()..color = const Color(0xFFFFFFFF);
        final dotStroke = Paint()
          ..color = activeEdgeColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8;
        for (final pt in <Offset>[edge.start, edge.end]) {
          canvas.drawCircle(pt, 4.2, dotFill);
          canvas.drawCircle(pt, 4.2, dotStroke);
        }
      }
    }

    // 2. 绘制括号图花括号 `{`
    for (final group in braceGroups) {
      final isFocused = !hasFocusFilter || focusedIds.contains(group.parentId);
      final isSelected = selectedPathIds.contains(group.parentId);
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = isSelected ? group.strokeWidth + 0.6 : group.strokeWidth
        ..color = group.color.withValues(
          alpha: isFocused ? (isSelected ? 0.96 : 0.72) : 0.14,
        );

      _drawBraceGroup(canvas, group, paint);
    }

    // 3. 绘制自动排版拖拽落点提示
    final drop = dropTarget;
    if (drop != null) {
      final rect = drop.targetRect;
      if (drop.zone == DropZone.inside) {
        final highlightPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..color = dropAccentColor;
        final fillPaint = Paint()
          ..style = PaintingStyle.fill
          ..color = dropAccentColor.withValues(alpha: 0.10);
        final rrect = RRect.fromRectAndRadius(
          rect.inflate(5),
          const Radius.circular(14),
        );
        canvas.drawRRect(rrect, fillPaint);
        canvas.drawRRect(rrect, highlightPaint);
      } else {
        final y = drop.zone == DropZone.above ? rect.top - 9 : rect.bottom + 9;
        final linePaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.0
          ..strokeCap = StrokeCap.round
          ..color = dropAccentColor;
        final dotPaint = Paint()
          ..style = PaintingStyle.fill
          ..color = dropAccentColor;
        canvas.drawLine(
          Offset(rect.left + 4, y),
          Offset(rect.right - 4, y),
          linePaint,
        );
        canvas.drawCircle(Offset(rect.left + 4, y), 4.5, dotPaint);
      }
    }

    canvas.restore();
  }

  void _drawBraceGroup(Canvas canvas, BraceGroup group, Paint paint) {
    final anchors = group.childAnchors;
    if (anchors.isEmpty) return;

    final p = group.parentAnchor;
    final bx = group.bracketX;
    final topY = anchors.first.dy;
    final botY = anchors.last.dy;

    // 只有单个子节点时直接平滑连接
    if (anchors.length == 1) {
      final path = Path()
        ..moveTo(p.dx, p.dy)
        ..cubicTo(bx, p.dy, bx, anchors.first.dy, anchors.first.dx, anchors.first.dy);
      canvas.drawPath(path, paint);
      return;
    }

    final midY = (topY + botY) / 2;
    final r = math.min(12.0, (botY - topY) * 0.18);

    // 父节点到括号尖端的连杆
    canvas.drawLine(p, Offset(bx - r * 0.7, midY), paint);

    // 上半段花括号
    final topPath = Path()
      ..moveTo(bx - r * 0.7, midY)
      ..quadraticBezierTo(bx, midY, bx, midY - r)
      ..lineTo(bx, topY + r)
      ..quadraticBezierTo(bx, topY, bx + r, topY)
      ..lineTo(anchors.first.dx, topY);
    canvas.drawPath(topPath, paint);

    // 下半段花括号
    final botPath = Path()
      ..moveTo(bx - r * 0.7, midY)
      ..quadraticBezierTo(bx, midY, bx, midY + r)
      ..lineTo(bx, botY - r)
      ..quadraticBezierTo(bx, botY, bx + r, botY)
      ..lineTo(anchors.last.dx, botY);
    canvas.drawPath(botPath, paint);

    // 中间子节点的短引线
    for (var i = 1; i < anchors.length - 1; i++) {
      canvas.drawLine(Offset(bx, anchors[i].dy), anchors[i], paint);
    }
  }

  static Path buildEdgePath(LayoutEdge edge) {
    final path = Path()..moveTo(edge.start.dx, edge.start.dy);

    if (edge.isVertical) {
      final midY = (edge.start.dy + edge.end.dy) / 2;
      final dyHalf = (edge.end.dy - edge.start.dy).abs() / 2;
      final dx = edge.end.dx - edge.start.dx;
      if (edge.style == EdgeStyle.bezier) {
        final handle = math.max(24.0, dyHalf * 0.9);
        final dirY = edge.end.dy >= edge.start.dy ? 1.0 : -1.0;
        path.cubicTo(
          edge.start.dx,
          edge.start.dy + handle * dirY,
          edge.end.dx,
          edge.end.dy - handle * dirY,
          edge.end.dx,
          edge.end.dy,
        );
        return path;
      }
      final r = math.min(10.0, math.min(dyHalf, dx.abs() / 2));
      if (r < 1.0) {
        path
          ..lineTo(edge.start.dx, midY)
          ..lineTo(edge.end.dx, midY)
          ..lineTo(edge.end.dx, edge.end.dy);
        return path;
      }
      final dirY = edge.end.dy >= edge.start.dy ? 1.0 : -1.0;
      final dirX = dx >= 0 ? 1.0 : -1.0;
      path
        ..lineTo(edge.start.dx, midY - r * dirY)
        ..quadraticBezierTo(
          edge.start.dx,
          midY,
          edge.start.dx + r * dirX,
          midY,
        )
        ..lineTo(edge.end.dx - r * dirX, midY)
        ..quadraticBezierTo(
          edge.end.dx,
          midY,
          edge.end.dx,
          midY + r * dirY,
        )
        ..lineTo(edge.end.dx, edge.end.dy);
      return path;
    }

    if (edge.style == EdgeStyle.orthogonal) {
      final midX = (edge.start.dx + edge.end.dx) / 2;
      final dxHalf = (edge.end.dx - edge.start.dx).abs() / 2;
      final dy = edge.end.dy - edge.start.dy;
      final r = math.min(10.0, math.min(dxHalf, dy.abs() / 2));
      if (r < 1.0) {
        path
          ..lineTo(midX, edge.start.dy)
          ..lineTo(midX, edge.end.dy)
          ..lineTo(edge.end.dx, edge.end.dy);
        return path;
      }
      final dirX = edge.end.dx >= edge.start.dx ? 1.0 : -1.0;
      final dirY = dy >= 0 ? 1.0 : -1.0;
      path
        ..lineTo(midX - r * dirX, edge.start.dy)
        ..quadraticBezierTo(
          midX,
          edge.start.dy,
          midX,
          edge.start.dy + r * dirY,
        )
        ..lineTo(midX, edge.end.dy - r * dirY)
        ..quadraticBezierTo(
          midX,
          edge.end.dy,
          midX + r * dirX,
          edge.end.dy,
        )
        ..lineTo(edge.end.dx, edge.end.dy);
      return path;
    }

    final dx = (edge.end.dx - edge.start.dx).abs();
    final handle = math.max(32.0, dx * 0.48);
    final dir = edge.isLeftward ? -1.0 : 1.0;
    path.cubicTo(
      edge.start.dx + handle * dir,
      edge.start.dy,
      edge.end.dx - handle * dir,
      edge.end.dy,
      edge.end.dx,
      edge.end.dy,
    );
    return path;
  }

  void _drawEndpoint(
    Canvas canvas,
    BranchEndpointStyle style,
    Offset tip,
    Offset dir,
    Color color,
    double strokeWidth,
  ) {
    final len = math.max(6.5, strokeWidth * 3.4);
    final perp = Offset(-dir.dy, dir.dx);
    final fillPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = color;
    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.5, strokeWidth)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;

    switch (style) {
      case BranchEndpointStyle.none:
        return;
      case BranchEndpointStyle.dot:
        canvas.drawCircle(tip - dir * (len * 0.35), len * 0.42, fillPaint);
      case BranchEndpointStyle.arrow:
        final back = tip - dir * len;
        final path = Path()
          ..moveTo(back.dx + perp.dx * (len * 0.55), back.dy + perp.dy * (len * 0.55))
          ..lineTo(tip.dx, tip.dy)
          ..lineTo(back.dx - perp.dx * (len * 0.55), back.dy - perp.dy * (len * 0.55));
        canvas.drawPath(path, strokePaint);
      case BranchEndpointStyle.triangle:
        final back = tip - dir * len;
        final path = Path()
          ..moveTo(tip.dx, tip.dy)
          ..lineTo(back.dx + perp.dx * (len * 0.52), back.dy + perp.dy * (len * 0.52))
          ..lineTo(back.dx - perp.dx * (len * 0.52), back.dy - perp.dy * (len * 0.52))
          ..close();
        canvas.drawPath(path, fillPaint);
      case BranchEndpointStyle.square:
        final center = tip - dir * (len * 0.45);
        final half = len * 0.38;
        canvas.drawRect(
          Rect.fromCenter(center: center, width: half * 2, height: half * 2),
          fillPaint,
        );
      case BranchEndpointStyle.diamond:
        final half = len * 0.52;
        final mid = tip - dir * half;
        final path = Path()
          ..moveTo(tip.dx, tip.dy)
          ..lineTo(mid.dx + perp.dx * half, mid.dy + perp.dy * half)
          ..lineTo(tip.dx - dir.dx * half * 2, tip.dy - dir.dy * half * 2)
          ..lineTo(mid.dx - perp.dx * half, mid.dy - perp.dy * half)
          ..close();
        canvas.drawPath(path, fillPaint);
    }
  }

  void _drawDashedPath(
    Canvas canvas,
    Path path,
    Paint paint,
    double dashLength,
    double gapLength,
  ) {
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = math.min(distance + dashLength, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance += dashLength + gapLength;
      }
    }
  }

  @override
  bool shouldRepaint(covariant MindMapEdgePainter oldDelegate) {
    return oldDelegate.edges != edges ||
        oldDelegate.braceGroups != braceGroups ||
        oldDelegate.worldOrigin != worldOrigin ||
        oldDelegate.edgeColor != edgeColor ||
        oldDelegate.activeEdgeColor != activeEdgeColor ||
        oldDelegate.dropAccentColor != dropAccentColor ||
        oldDelegate.selectedPathIds != selectedPathIds ||
        oldDelegate.focusedIds != focusedIds ||
        oldDelegate.selectedEdgeChildId != selectedEdgeChildId ||
        oldDelegate.dropTarget?.targetId != dropTarget?.targetId ||
        oldDelegate.dropTarget?.zone != dropTarget?.zone ||
        oldDelegate.dropTarget?.targetRect != dropTarget?.targetRect;
  }
}
