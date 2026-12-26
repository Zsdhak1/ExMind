import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/mind_map_project.dart';
import '../theme/node_palette.dart';
import 'tree_layout_engine.dart';

/// 联系线解析后的世界坐标几何，供绘制器与交互标签/端点拖拽共用。
class ResolvedRelationshipGeometry {
  const ResolvedRelationshipGeometry({
    required this.relationship,
    required this.start,
    required this.control1,
    required this.control2,
    required this.end,
    required this.midpoint,
    required this.tangentAtEnd,
    required this.color,
    this.isHighlighted = false,
  });

  final MindRelationship relationship;
  final Offset start;
  final Offset control1;
  final Offset control2;
  final Offset end;
  final Offset midpoint;
  final Offset tangentAtEnd;
  final Color color;
  final bool isHighlighted;

  ResolvedRelationshipGeometry copyWithHighlight(bool highlighted) {
    if (highlighted == isHighlighted) return this;
    return ResolvedRelationshipGeometry(
      relationship: relationship,
      start: start,
      control1: control1,
      control2: control2,
      end: end,
      midpoint: midpoint,
      tangentAtEnd: tangentAtEnd,
      color: color,
      isHighlighted: highlighted,
    );
  }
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
        if (project.nodes[cid]?.parentId != s.parentId) continue;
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
    String? overrideSourceNodeId,
    Offset? overrideSourceAnchor,
    Offset? overrideFreeStartWorld,
    String? overrideTargetNodeId,
    Offset? overrideTargetAnchor,
    Offset? overrideFreeEndWorld,
    String? highlightedRelId,
  }) {
    final out = <ResolvedRelationshipGeometry>[];
    for (final rel in project.relationships) {
      final isOverriding = overrideRelId == rel.id;
      final effectiveSrcId = (isOverriding && overrideSourceNodeId != null)
          ? overrideSourceNodeId
          : rel.sourceNodeId;
      final effectiveDstId = (isOverriding && overrideTargetNodeId != null)
          ? overrideTargetNodeId
          : rel.targetNodeId;
      final srcRect = layout.nodeRects[effectiveSrcId];
      final dstRect = layout.nodeRects[effectiveDstId];
      if (srcRect == null && !(isOverriding && overrideFreeStartWorld != null)) {
        continue;
      }
      if (dstRect == null && !(isOverriding && overrideFreeEndWorld != null)) {
        continue;
      }

      final ctrlOffset = (isOverriding && overrideControlOffset != null)
          ? overrideControlOffset
          : rel.controlOffset;

      final effSrcAnchor = isOverriding && overrideSourceAnchor != null
          ? overrideSourceAnchor
          : rel.sourceAnchor;
      final effDstAnchor = isOverriding && overrideTargetAnchor != null
          ? overrideTargetAnchor
          : rel.targetAnchor;

      final hasFreeStart = isOverriding && overrideFreeStartWorld != null;
      final hasFreeEnd = isOverriding && overrideFreeEndWorld != null;
      final hasCustomAnchors = effSrcAnchor != null ||
          effDstAnchor != null ||
          hasFreeStart ||
          hasFreeEnd;

      final Offset start;
      final Offset end;
      final Offset c1;
      final Offset c2;

      if (hasCustomAnchors) {
        final rawStartHint = hasFreeStart
            ? overrideFreeStartWorld
            : (effSrcAnchor != null && srcRect != null
                ? MindRelationship.resolveAnchorPoint(srcRect, effSrcAnchor)
                : srcRect!.center);
        final rawEndHint = hasFreeEnd
            ? overrideFreeEndWorld
            : (effDstAnchor != null && dstRect != null
                ? MindRelationship.resolveAnchorPoint(dstRect, effDstAnchor)
                : dstRect!.center);

        final resolvedSrcAnchor = hasFreeStart
            ? null
            : (effSrcAnchor ??
                MindRelationship.normalizeAnchorOnRect(srcRect!, rawEndHint));
        final resolvedDstAnchor = hasFreeEnd
            ? null
            : (effDstAnchor ??
                MindRelationship.normalizeAnchorOnRect(dstRect!, rawStartHint));

        start = hasFreeStart
            ? overrideFreeStartWorld
            : MindRelationship.resolveAnchorPoint(srcRect!, resolvedSrcAnchor!);
        end = hasFreeEnd
            ? overrideFreeEndWorld
            : MindRelationship.resolveAnchorPoint(dstRect!, resolvedDstAnchor!);

        final diff = end - start;
        final dist = math.max(1.0, diff.distance);
        final handleLen = (dist * 0.34).clamp(44.0, 220.0);

        final srcNormal = resolvedSrcAnchor != null
            ? MindRelationship.resolveAnchorNormal(resolvedSrcAnchor)
            : Offset(diff.dx / dist, diff.dy / dist);
        final dstNormal = resolvedDstAnchor != null
            ? MindRelationship.resolveAnchorNormal(resolvedDstAnchor)
            : Offset(-diff.dx / dist, -diff.dy / dist);

        // 三次贝塞尔中点（t=0.5）为 0.125*P0 + 0.375*C1 + 0.375*C2 + 0.125*P3，
        // 将用户 controlOffset 按 0.75 倍叠加到两个控制点（或等量叠加），使中点拖拽 1:1 跟手。
        c1 = start + srcNormal * handleLen + ctrlOffset * (2.0 / 3.0);
        c2 = end + dstNormal * handleLen + ctrlOffset * (2.0 / 3.0);
      } else {
        final rawMid = (srcRect!.center + dstRect!.center) * 0.5;
        final diff = dstRect.center - srcRect.center;
        final dist = math.max(1.0, diff.distance);
        final normal = Offset(-diff.dy / dist, diff.dx / dist);
        final defaultArch = normal * math.min(64.0, math.max(26.0, dist * 0.16));
        final quadCtrl = rawMid + defaultArch + ctrlOffset;

        start = _anchorOnRect(srcRect, quadCtrl);
        end = _anchorOnRect(dstRect, quadCtrl);
        // 精确升阶为等价三次贝塞尔（保证历史旧数据弧度完全不变）
        c1 = start + (quadCtrl - start) * (2.0 / 3.0);
        c2 = end + (quadCtrl - end) * (2.0 / 3.0);
      }

      // 三次贝塞尔 t=0.5 中点与终点切线
      final midpoint =
          start * 0.125 + c1 * 0.375 + c2 * 0.375 + end * 0.125;
      final tangent = (end - c2).distance > 0.001 ? (end - c2) : (end - start);
      final color = NodePalette.parseHex(rel.colorHex) ?? fallbackAccent;

      out.add(
        ResolvedRelationshipGeometry(
          relationship: rel,
          start: start,
          control1: c1,
          control2: c2,
          end: end,
          midpoint: midpoint,
          tangentAtEnd: tangent,
          color: color,
          isHighlighted: isOverriding || highlightedRelId == rel.id,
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
    return oldDelegate.worldOrigin != worldOrigin ||
        !_sameBoundaries(oldDelegate.boundaries, boundaries) ||
        !_sameSummaries(oldDelegate.summaries, summaries);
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
        ..color = r.color.withValues(alpha: r.isHighlighted ? 0.98 : 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = r.isHighlighted ? 2.4 : 1.85
        ..strokeCap = StrokeCap.round;

      final path = Path()
        ..moveTo(r.start.dx, r.start.dy)
        ..cubicTo(
          r.control1.dx,
          r.control1.dy,
          r.control2.dx,
          r.control2.dy,
          r.end.dx,
          r.end.dy,
        );

      if (r.relationship.dashed) {
        _drawDashed(canvas, path, paint, 6.5, 4.5);
      } else {
        canvas.drawPath(path, paint);
      }

      // 起点圆点（高亮拖拽态带白色外环，提示可拖曳改方向或改连节点）
      if (r.isHighlighted) {
        canvas.drawCircle(
          r.start,
          6.0,
          Paint()..color = r.color.withValues(alpha: 0.22),
        );
      }
      canvas.drawCircle(
        r.start,
        r.isHighlighted ? 4.2 : 3.4,
        Paint()..color = r.color.withValues(alpha: 0.95),
      );

      // 终点箭头
      final t = r.tangentAtEnd;
      final len = t.distance;
      if (len > 0.001) {
        final u = Offset(t.dx / len, t.dy / len);
        final perp = Offset(-u.dy, u.dx);
        final arrowLen = r.isHighlighted ? 10.5 : 9.0;
        final arrowHalfW = r.isHighlighted ? 5.2 : 4.6;
        final tip = r.end;
        final p1 = tip - u * arrowLen + perp * arrowHalfW;
        final p2 = tip - u * arrowLen - perp * arrowHalfW;
        final arrow = Path()
          ..moveTo(tip.dx, tip.dy)
          ..lineTo(p1.dx, p1.dy)
          ..lineTo(p2.dx, p2.dy)
          ..close();
        if (r.isHighlighted) {
          canvas.drawCircle(
            tip,
            6.5,
            Paint()..color = r.color.withValues(alpha: 0.20),
          );
        }
        canvas.drawPath(arrow, Paint()..color = r.color);
      }
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant MindRelationshipsPainter oldDelegate) {
    return oldDelegate.worldOrigin != worldOrigin ||
        !_sameRelationships(oldDelegate.relationships, relationships);
  }
}

bool _sameBoundaries(
  List<ResolvedBoundaryGeometry> a,
  List<ResolvedBoundaryGeometry> b,
) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    final x = a[i];
    final y = b[i];
    if (x.rect != y.rect || x.color != y.color) return false;
  }
  return true;
}

bool _sameSummaries(
  List<ResolvedSummaryGeometry> a,
  List<ResolvedSummaryGeometry> b,
) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    final x = a[i];
    final y = b[i];
    if (x.topY != y.topY ||
        x.bottomY != y.bottomY ||
        x.braceX != y.braceX ||
        x.tipPoint != y.tipPoint ||
        x.isLeftSide != y.isLeftSide ||
        x.color != y.color) {
      return false;
    }
  }
  return true;
}

bool _sameRelationships(
  List<ResolvedRelationshipGeometry> a,
  List<ResolvedRelationshipGeometry> b,
) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    final x = a[i];
    final y = b[i];
    if (x.start != y.start ||
        x.control1 != y.control1 ||
        x.control2 != y.control2 ||
        x.end != y.end ||
        x.tangentAtEnd != y.tangentAtEnd ||
        x.color != y.color ||
        x.isHighlighted != y.isHighlighted ||
        x.relationship.dashed != y.relationship.dashed) {
      return false;
    }
  }
  return true;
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
