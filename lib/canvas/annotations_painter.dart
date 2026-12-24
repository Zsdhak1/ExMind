import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/mind_map_project.dart';
import '../theme/node_palette.dart';
import 'tree_layout_engine.dart';

/// 联系线解析后的世界坐标几何，供绘制器与交互标签共用。
class ResolvedRelationshipGeometry {
  const ResolvedRelationshipGeometry({
    required this.relationship,
    required this.start,
    required this.control,
    required this.end,
    required this.midpoint,
    required this.tangentAtEnd,
    required this.color,
  });

  final MindRelationship relationship;
  final Offset start;
  final Offset control;
  final Offset end;
  final Offset midpoint;
  final Offset tangentAtEnd;
  final Color color;
}

/// 节点外框解析后的世界坐标矩形。
class ResolvedBoundaryGeometry {
  const ResolvedBoundaryGeometry({
    required this.boundary,
    required this.rect,
    required this.color,
  });

  final MindBoundary boundary;
  final Rect rect;
  final Color color;
}

/// 节点概要解析后的花括号与概要卡片锚点。
class ResolvedSummaryGeometry {
  const ResolvedSummaryGeometry({
    required this.summary,
    required this.topY,
    required this.bottomY,
    required this.braceX,
    required this.tipPoint,
    required this.isLeftSide,
    required this.color,
  });

  final MindSummary summary;
  final double topY;
  final double bottomY;
  final double braceX;
  final Offset tipPoint;
  final bool isLeftSide;
  final Color color;
}

/// 统一计算外框、概要与跨分支联系线的世界坐标几何。
class MindAnnotationsResolver {
  static Rect? _subtreeRect(
    MindMapProject project,
    LayoutResult layout,
    String rootId,
  ) {
    final rects = <Rect>[];
    final visited = <String>{};
    void walk(String id) {
      if (!visited.add(id)) return;
      final r = layout.nodeRects[id];
      if (r != null) rects.add(r);
      final node = project.nodes[id];
      if (node == null || node.isCollapsed) return;
      for (final cid in node.childrenIds) {
        walk(cid);
      }
    }

    walk(rootId);
    if (rects.isEmpty) return null;
    var acc = rects.first;
    for (var i = 1; i < rects.length; i++) {
      acc = acc.expandToInclude(rects[i]);
    }
    return acc;
  }

  static List<ResolvedBoundaryGeometry> resolveBoundaries(
    MindMapProject project,
    LayoutResult layout,
    Color fallbackAccent,
  ) {
    final out = <ResolvedBoundaryGeometry>[];
    for (final b in project.boundaries) {
      Rect? combined;
      for (final id in b.nodeIds) {
        final r = _subtreeRect(project, layout, id);
        if (r == null) continue;
        combined = combined == null ? r : combined.expandToInclude(r);
      }
      if (combined == null) continue;
      final inflated = Rect.fromLTRB(
        combined.left - 16,
        combined.top - 22,
        combined.right + 16,
        combined.bottom + 14,
      );
      final color = NodePalette.parseHex(b.colorHex) ?? fallbackAccent;
      out.add(
        ResolvedBoundaryGeometry(
          boundary: b,
          rect: inflated,
          color: color,
        ),
      );
    }
    return out;
  }

  static List<ResolvedSummaryGeometry> resolveSummaries(
    MindMapProject project,
    LayoutResult layout,
    Color fallbackAccent,
  ) {
    final out = <ResolvedSummaryGeometry>[];
    final rootRect = layout.nodeRects[project.rootNodeId];
    for (final s in project.summaries) {
      Rect? combined;
      for (final cid in s.childIds) {
        final r = _subtreeRect(project, layout, cid);
        if (r == null) continue;
        combined = combined == null ? r : combined.expandToInclude(r);
      }
      if (combined == null) continue;
      final isLeftSide = rootRect != null &&
          combined.center.dx < rootRect.center.dx &&
          project.canvasStyle.structure != MapStructure.logicRight &&
          project.canvasStyle.structure != MapStructure.brace;
      final braceX = isLeftSide ? combined.left - 18.0 : combined.right + 18.0;
      final midY = (combined.top + combined.bottom) * 0.5;
      final tipX = isLeftSide ? braceX - 16.0 : braceX + 16.0;
      final color = NodePalette.parseHex(s.colorHex) ?? fallbackAccent;
      out.add(
        ResolvedSummaryGeometry(
          summary: s,
          topY: combined.top + 4,
          bottomY: combined.bottom - 4,
          braceX: braceX,
          tipPoint: Offset(tipX, midY),
          isLeftSide: isLeftSide,
          color: color,
        ),
      );
    }
    return out;
  }

  static Offset _anchorOnRect(Rect rect, Offset toward) {
    final c = rect.center;
    final dx = toward.dx - c.dx;
    final dy = toward.dy - c.dy;
    if (dx.abs() < 0.001 && dy.abs() < 0.001) return c;
    final hw = rect.width * 0.5;
    final hh = rect.height * 0.5;
    final tx = dx.abs() < 0.001 ? double.infinity : hw / dx.abs();
    final ty = dy.abs() < 0.001 ? double.infinity : hh / dy.abs();
    final t = math.min(tx, ty);
    return Offset(c.dx + dx * t, c.dy + dy * t);
  }

  static List<ResolvedRelationshipGeometry> resolveRelationships(
    MindMapProject project,
    LayoutResult layout,
    Color fallbackAccent, {
    String? overrideRelId,
    Offset? overrideControlOffset,
  }) {
    final out = <ResolvedRelationshipGeometry>[];
    for (final rel in project.relationships) {
      final srcRect = layout.nodeRects[rel.sourceNodeId];
      final dstRect = layout.nodeRects[rel.targetNodeId];
      if (srcRect == null || dstRect == null) continue;

      final ctrlOffset = (overrideRelId == rel.id && overrideControlOffset != null)
          ? overrideControlOffset
          : rel.controlOffset;

      final rawMid = (srcRect.center + dstRect.center) * 0.5;
      final diff = dstRect.center - srcRect.center;
      final dist = math.max(1.0, diff.distance);
      final normal = Offset(-diff.dy / dist, diff.dx / dist);
      // 默认带轻微自然弧度，再叠加用户拖拽的 controlOffset
      final defaultArch = normal * math.min(64.0, math.max(26.0, dist * 0.16));
      final control = rawMid + defaultArch + ctrlOffset;

      final start = _anchorOnRect(srcRect, control);
      final end = _anchorOnRect(dstRect, control);
      // 二次贝塞尔 t=0.5 中点：0.25*P0 + 0.5*P1 + 0.25*P2
      final midpoint = start * 0.25 + control * 0.5 + end * 0.25;
      final tangent = end - control;
      final color = NodePalette.parseHex(rel.colorHex) ?? fallbackAccent;

      out.add(
        ResolvedRelationshipGeometry(
          relationship: rel,
          start: start,
          control: control,
          end: end,
          midpoint: midpoint,
          tangentAtEnd: tangent,
          color: color,
        ),
      );
    }
    return out;
  }
}

/// 底层绘制器：绘制外框圆角虚线区域与概要花括号（固定在世界场景坐标内）。
class MindAnnotationsBackdropPainter extends CustomPainter {
  const MindAnnotationsBackdropPainter({
    required this.boundaries,
    required this.summaries,
    required this.worldOrigin,
  });

  final List<ResolvedBoundaryGeometry> boundaries;
  final List<ResolvedSummaryGeometry> summaries;
  final Offset worldOrigin;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(-worldOrigin.dx, -worldOrigin.dy);

    // 1. 绘制节点外框
    for (final b in boundaries) {
      final rrect = RRect.fromRectAndRadius(b.rect, const Radius.circular(14));
      canvas.drawRRect(
        rrect,
        Paint()
          ..color = b.color.withValues(alpha: 0.065)
          ..style = PaintingStyle.fill,
      );
      final borderPath = Path()..addRRect(rrect);
      _drawDashed(
        canvas,
        borderPath,
        Paint()
          ..color = b.color.withValues(alpha: 0.62)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round,
        7.0,
        5.0,
      );
    }

    // 2. 绘制概要花括号 `}` / `{`
    for (final s in summaries) {
      final paint = Paint()
        ..color = s.color.withValues(alpha: 0.78)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

      final dir = s.isLeftSide ? -1.0 : 1.0;
      final x0 = s.braceX - dir * 8.0;
      final xMid = s.braceX;
      final xTip = s.tipPoint.dx;
      final topY = s.topY;
      final botY = s.bottomY;
      final midY = s.tipPoint.dy;
      final span = math.max(12.0, botY - topY);
      final r = math.min(12.0, span * 0.22);

      final path = Path()
        ..moveTo(x0, topY)
        ..quadraticBezierTo(xMid, topY, xMid, topY + r)
        ..lineTo(xMid, midY - r)
        ..quadraticBezierTo(xMid, midY, xTip, midY)
        ..quadraticBezierTo(xMid, midY, xMid, midY + r)
        ..lineTo(xMid, botY - r)
        ..quadraticBezierTo(xMid, botY, x0, botY);
      canvas.drawPath(path, paint);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant MindAnnotationsBackdropPainter oldDelegate) {
    return oldDelegate.boundaries != boundaries ||
        oldDelegate.summaries != summaries ||
        oldDelegate.worldOrigin != worldOrigin;
  }
}

/// 顶层绘制器：绘制跨分支联系线与箭头（固定在世界场景坐标内）。
class MindRelationshipsPainter extends CustomPainter {
  const MindRelationshipsPainter({
    required this.relationships,
    required this.worldOrigin,
  });

  final List<ResolvedRelationshipGeometry> relationships;
  final Offset worldOrigin;

  @override
  void paint(Canvas canvas, Size size) {
    if (relationships.isEmpty) return;
    canvas.save();
    canvas.translate(-worldOrigin.dx, -worldOrigin.dy);

    for (final r in relationships) {
      final paint = Paint()
        ..color = r.color.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.85
        ..strokeCap = StrokeCap.round;

      final path = Path()
        ..moveTo(r.start.dx, r.start.dy)
        ..quadraticBezierTo(r.control.dx, r.control.dy, r.end.dx, r.end.dy);

      if (r.relationship.dashed) {
        _drawDashed(canvas, path, paint, 6.5, 4.5);
      } else {
        canvas.drawPath(path, paint);
      }

      // 起点小圆点
      canvas.drawCircle(
        r.start,
        3.2,
        Paint()..color = r.color.withValues(alpha: 0.9),
      );

      // 终点箭头
      final t = r.tangentAtEnd;
      final len = t.distance;
      if (len > 0.001) {
        final u = Offset(t.dx / len, t.dy / len);
        final perp = Offset(-u.dy, u.dx);
        const arrowLen = 9.0;
        const arrowHalfW = 4.6;
        final tip = r.end;
        final p1 = tip - u * arrowLen + perp * arrowHalfW;
        final p2 = tip - u * arrowLen - perp * arrowHalfW;
        final arrow = Path()
          ..moveTo(tip.dx, tip.dy)
          ..lineTo(p1.dx, p1.dy)
          ..lineTo(p2.dx, p2.dy)
          ..close();
        canvas.drawPath(arrow, Paint()..color = r.color);
      }
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant MindRelationshipsPainter oldDelegate) {
    return oldDelegate.relationships != relationships ||
        oldDelegate.worldOrigin != worldOrigin;
  }
}

void _drawDashed(
  Canvas canvas,
  Path path,
  Paint paint,
  double dashLen,
  double gapLen,
) {
  for (final metric in path.computeMetrics()) {
    var dist = 0.0;
    while (dist < metric.length) {
      final next = math.min(dist + dashLen, metric.length);
      canvas.drawPath(metric.extractPath(dist, next), paint);
      dist = next + gapLen;
    }
  }
}
