import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../canvas/tree_layout_engine.dart';
import '../models/mind_map_project.dart';
import '../models/mind_node.dart';
import '../theme/node_palette.dart';

/// 轻量缓存微缩排版结果，确保主页网格滚动与筛选零重复计算。
class _CachedMiniLayout {
  const _CachedMiniLayout({
    required this.updatedAt,
    required this.activeSheetId,
    required this.rootPrimary,
    required this.layout,
  });

  final DateTime updatedAt;
  final String activeSheetId;
  final Color rootPrimary;
  final LayoutResult layout;
}

/// 实时绘制项目真实思维导图的微缩矢量预览卡。
///
/// 复用 ExMind 真实的 `TreeLayoutEngine` 与 `NodePalette`，自动反映每个项目的
/// 导图结构（思维导图/逻辑图/括号图/组织结构图）、彩虹分支配色、画布底色与节点形状，
/// 无需额外存图且在浅色/深色模式下都清晰通透。
class ProjectThumbnailPreview extends StatelessWidget {
  const ProjectThumbnailPreview({
    super.key,
    required this.project,
    required this.accentColor,
  });

  final MindMapProject project;
  final Color accentColor;

  static const TreeLayoutEngine _engine = TreeLayoutEngine();
  static final Map<String, _CachedMiniLayout> _cache =
      <String, _CachedMiniLayout>{};

  static LayoutResult _resolveLayout(
    MindMapProject project,
    Color rootPrimary,
  ) {
    final hit = _cache[project.id];
    if (hit != null &&
        hit.updatedAt == project.updatedAt &&
        hit.activeSheetId == project.activeSheetId &&
        hit.rootPrimary == rootPrimary) {
      return hit.layout;
    }
    final computed = _engine.compute(project, rootPrimary: rootPrimary);
    if (_cache.length >= 64) {
      _cache.remove(_cache.keys.first);
    }
    _cache[project.id] = _CachedMiniLayout(
      updatedAt: project.updatedAt,
      activeSheetId: project.activeSheetId,
      rootPrimary: rootPrimary,
      layout: computed,
    );
    return computed;
  }

  @override
  Widget build(BuildContext context) {
    final layout = _resolveLayout(project, accentColor);
    final cs = project.canvasStyle;
    final mapScheme = NodePalette.schemeById(cs.colorSchemeId);
    final customBg = NodePalette.parseHex(cs.backgroundColorHex);
    final canvasBg = customBg ?? mapScheme.canvasBgLight;
    final isDarkCanvas =
        ThemeData.estimateBrightnessForColor(canvasBg) == Brightness.dark;

    return ColoredBox(
      color: canvasBg,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _ProjectThumbnailPainter(
            project: project,
            layout: layout,
            accentColor: accentColor,
            canvasBg: canvasBg,
            isDarkCanvas: isDarkCanvas,
          ),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _ProjectThumbnailPainter extends CustomPainter {
  const _ProjectThumbnailPainter({
    required this.project,
    required this.layout,
    required this.accentColor,
    required this.canvasBg,
    required this.isDarkCanvas,
  });

  final MindMapProject project;
  final LayoutResult layout;
  final Color accentColor;
  final Color canvasBg;
  final bool isDarkCanvas;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final cs = project.canvasStyle;
    final bounds = layout.bounds;

    // 1. 极淡点阵背景（若画布启用了参考网格）
    if (cs.showGrid) {
      final dotPaint = Paint()
        ..color = (isDarkCanvas ? Colors.white : const Color(0xFF0F172A))
            .withValues(alpha: isDarkCanvas ? 0.09 : 0.065);
      const step = 14.0;
      for (double y = 10.0; y < size.height - 4.0; y += step) {
        for (double x = 10.0; x < size.width - 4.0; x += step) {
          canvas.drawCircle(Offset(x, y), 0.75, dotPaint);
        }
      }
    }

    if (layout.nodeRects.isEmpty ||
        bounds.width <= 0.1 ||
        bounds.height <= 0.1) {
      return;
    }

    const padX = 14.0;
    const padY = 12.0;
    final availW = math.max(16.0, size.width - padX * 2);
    final availH = math.max(16.0, size.height - padY * 2);
    final scale = math.min(
      0.42,
      math.min(availW / bounds.width, availH / bounds.height),
    );

    final scaledW = bounds.width * scale;
    final scaledH = bounds.height * scale;
    final dx = (size.width - scaledW) * 0.5 - bounds.left * scale;
    final dy = (size.height - scaledH) * 0.5 - bounds.top * scale;

    canvas.save();
    canvas.translate(dx, dy);
    canvas.scale(scale, scale);

    final defaultEdgeColor =
        isDarkCanvas ? const Color(0xFF64748B) : const Color(0xFF94A3B8);

    // 2. 连线层（还原曲线 / 折线 / 直线与分支色）
    final edgePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    for (final edge in layout.edges) {
      if (edge.style == EdgeStyle.none) continue;
      edgePaint
        ..color = (edge.color ?? defaultEdgeColor).withValues(alpha: 0.85)
        ..strokeWidth = math.max(1.2 / scale, edge.strokeWidth * 1.15);

      final path = Path()..moveTo(edge.start.dx, edge.start.dy);
      if (edge.style == EdgeStyle.orthogonal) {
        if (edge.isVertical) {
          final midY = (edge.start.dy + edge.end.dy) * 0.5;
          path
            ..lineTo(edge.start.dx, midY)
            ..lineTo(edge.end.dx, midY)
            ..lineTo(edge.end.dx, edge.end.dy);
        } else {
          final midX = (edge.start.dx + edge.end.dx) * 0.5;
          path
            ..lineTo(midX, edge.start.dy)
            ..lineTo(midX, edge.end.dy)
            ..lineTo(edge.end.dx, edge.end.dy);
        }
      } else {
        if (edge.isVertical) {
          final midY = (edge.start.dy + edge.end.dy) * 0.5;
          path.cubicTo(
            edge.start.dx,
            midY,
            edge.end.dx,
            midY,
            edge.end.dx,
            edge.end.dy,
          );
        } else {
          final c1x = edge.start.dx + (edge.end.dx - edge.start.dx) * 0.45;
          final c2x = edge.start.dx + (edge.end.dx - edge.start.dx) * 0.55;
          path.cubicTo(
            c1x,
            edge.start.dy,
            c2x,
            edge.end.dy,
            edge.end.dx,
            edge.end.dy,
          );
        }
      }
      canvas.drawPath(path, edgePaint);
    }

    // 2.5 括号图花括号
    for (final group in layout.braceGroups) {
      if (group.childAnchors.isEmpty) continue;
      edgePaint
        ..color = group.color.withValues(alpha: 0.85)
        ..strokeWidth = math.max(1.2 / scale, group.strokeWidth);
      final topY = group.childAnchors
          .map((o) => o.dy)
          .reduce((a, b) => math.min(a, b));
      final botY = group.childAnchors
          .map((o) => o.dy)
          .reduce((a, b) => math.max(a, b));
      final bx = group.bracketX;
      final path = Path()
        ..moveTo(group.parentAnchor.dx, group.parentAnchor.dy)
        ..lineTo(bx, group.parentAnchor.dy)
        ..moveTo(bx, topY)
        ..lineTo(bx, botY);
      for (final a in group.childAnchors) {
        path
          ..moveTo(bx, a.dy)
          ..lineTo(a.dx, a.dy);
      }
      canvas.drawPath(path, edgePaint);
    }

    // 3. 节点层（复用 NodePalette 精确还原主节点 / 一级分支 / 普通卡片视觉层次）
    final mapScheme = NodePalette.schemeById(cs.colorSchemeId);

    var drawn = 0;
    for (final entry in layout.nodeRects.entries) {
      if (drawn >= 160) break;
      final node = project.nodes[entry.key];
      if (node == null) continue;
      drawn++;

      final rect = entry.value;
      final depth = layout.depths[entry.key] ?? 1;
      final isRoot = depth == 0;
      final branchCol = NodePalette.resolveBranchColor(
        project,
        entry.key,
        accentColor,
      );
      final customFill = NodePalette.parseHex(node.style.fillColorHex);
      final customBorder = NodePalette.parseHex(node.style.borderColorHex);

      final Color fill;
      final Color border;
      if (customFill != null) {
        fill = customFill;
        border = customBorder ?? customFill;
      } else if (isRoot) {
        fill = isDarkCanvas ? accentColor : mapScheme.rootFill;
        border = fill;
      } else if (depth == 1) {
        fill = isDarkCanvas
            ? branchCol.withValues(alpha: 0.24)
            : Color.lerp(Colors.white, branchCol, 0.14)!;
        border = customBorder ?? branchCol.withValues(alpha: 0.72);
      } else {
        fill = isDarkCanvas
            ? const Color(0xFF1E293B)
            : const Color(0xFFFFFFFF);
        border = customBorder ??
            (isDarkCanvas
                ? Colors.white.withValues(alpha: 0.18)
                : const Color(0xFFCBD5E1));
      }

      final shape = node.style.shape ??
          (isRoot ? NodeShape.capsule : NodeShape.roundedRect);
      final double radius = switch (shape) {
        NodeShape.capsule => math.min(rect.height * 0.5, 24.0),
        NodeShape.ellipse => rect.height * 0.5,
        NodeShape.rect => 3.0,
        _ => 10.0,
      };

      final fillPaint = Paint()..color = fill;
      final borderPaint = Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.9 / scale, isRoot ? 2.0 : 1.4);

      if (shape == NodeShape.underline || shape == NodeShape.doubleUnderline) {
        canvas.drawLine(
          Offset(rect.left, rect.bottom),
          Offset(rect.right, rect.bottom),
          borderPaint..color = branchCol,
        );
      } else {
        final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius));
        canvas.drawRRect(rrect, fillPaint);
        canvas.drawRRect(rrect, borderPaint);
      }

      // 文本或微缩排版条（当缩放比例足够阅读或为主干节点时绘真实标题，其余绘清晰占位条防发虚）
      final visualH = rect.height * scale;
      final contentColor = isRoot
          ? Colors.white
          : (ThemeData.estimateBrightnessForColor(fill) == Brightness.dark
              ? const Color(0xFFE2E8F0)
              : const Color(0xFF1E293B));

      if (visualH >= 7.5 && drawn <= 24) {
        final title = node.title.trim().replaceAll('\n', ' ');
        if (title.isNotEmpty) {
          final fontSize = isRoot ? 15.0 : (depth == 1 ? 12.5 : 11.5);
          final tp = TextPainter(
            text: TextSpan(
              text: title,
              style: TextStyle(
                color: contentColor,
                fontSize: fontSize,
                fontWeight: isRoot ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
            maxLines: 1,
            ellipsis: '…',
            textDirection: TextDirection.ltr,
          )..layout(maxWidth: math.max(12.0, rect.width - 18.0));
          tp.paint(
            canvas,
            Offset(
              rect.left + (rect.width - tp.width) * 0.5,
              rect.top + (rect.height - tp.height) * 0.5,
            ),
          );
        }
      } else {
        final barH = math.max(2.2 / scale, rect.height * 0.24);
        final barW = math.max(10.0, rect.width * (isRoot ? 0.62 : 0.56));
        final barRect = Rect.fromCenter(
          center: rect.center,
          width: barW,
          height: barH,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(barRect, Radius.circular(barH * 0.5)),
          Paint()..color = contentColor.withValues(alpha: isRoot ? 0.88 : 0.42),
        );
      }
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ProjectThumbnailPainter oldDelegate) {
    return oldDelegate.project.id != project.id ||
        oldDelegate.project.updatedAt != project.updatedAt ||
        oldDelegate.project.activeSheetId != project.activeSheetId ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.canvasBg != canvasBg;
  }
}
