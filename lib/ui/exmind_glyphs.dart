import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/mind_node.dart';

/// ExMind 专属思维导图与空间白板领域矢量图符（24×24 网格，[2.5, 21.5] 安全区，
/// 1.75px 主描边 + Round 端点/拐角，与 AetherUI Material Symbols Rounded Weight 400 严格等重）。
enum ExMindGlyph {
  // ── S 级：悬浮快捷条 / 顶栏 / 底栏核心导图语义 ──
  nodeShape,
  nodeBoundary,
  nodeRelationship,
  addChildNode,
  canvasMinimap,
  layoutAuto,
  layoutFree,

  // ── A 级：完整拓扑操作、花括号概要、分支专注与 AI 拆解 ──
  branchSummary,
  addSiblingBelow,
  addSiblingAbove,
  insertParentNode,
  connectParent,
  detachParent,
  focusBranch,
  aiDecompose,

  // ── B 级：高阶工作流与 MCP Harness 联动 ──
  drillDownBranch,
  addFloatingNode,
  splitBranchSheet,
  removeKeepChildren,
  syncStyleToChildren,
  mcpHarnessLink,

  // ── 紧凑连线线型图符 ──
  edgeBezier,
  edgeOrthogonal,
  edgeDashed,
  stylusPen,
  highlighterPen,
  inkEraser,
  pdfPipWindow,
  ballpointPen,
}

/// 渲染 [ExMindGlyph] 的无状态图标组件。
///
/// 自动继承最近的 [IconTheme] 尺寸、颜色与透明度，可直接传入
/// `AetherIconButton(iconWidget: ...)`、`AetherButton(iconWidget: ...)` 与
/// `AetherMenuItem(iconWidget: ...)`，无缝适配明暗主题、选中态与禁用态。
class ExMindGlyphIcon extends StatelessWidget {
  const ExMindGlyphIcon(
    this.glyph, {
    super.key,
    this.size,
    this.color,
    this.activeNodeShape,
  });

  final ExMindGlyph glyph;
  final double? size;
  final Color? color;
  final NodeShape? activeNodeShape;

  @override
  Widget build(BuildContext context) {
    final iconTheme = IconTheme.of(context);
    final resolvedSize = size ?? iconTheme.size ?? 18.0;
    final baseColor =
        color ?? iconTheme.color ?? Theme.of(context).colorScheme.onSurface;
    final opacity = iconTheme.opacity ?? 1.0;
    final resolvedColor = opacity >= 1.0
        ? baseColor
        : baseColor.withValues(alpha: (baseColor.a * opacity).clamp(0.0, 1.0));

    return SizedBox.square(
      dimension: resolvedSize,
      child: CustomPaint(
        size: Size.square(resolvedSize),
        painter: _ExMindGlyphPainter(
          glyph: glyph,
          color: resolvedColor,
          activeNodeShape: activeNodeShape,
        ),
      ),
    );
  }
}

class _ExMindGlyphPainter extends CustomPainter {
  const _ExMindGlyphPainter({
    required this.glyph,
    required this.color,
    this.activeNodeShape,
  });

  final ExMindGlyph glyph;
  final Color color;
  final NodeShape? activeNodeShape;

  static const double _primaryStroke = 1.75;
  static const double _secondaryStroke = 1.45;

  Color _withAlphaFactor(double factor) =>
      color.withValues(alpha: (color.a * factor).clamp(0.0, 1.0));

  Paint _stroke({double width = _primaryStroke, double alpha = 1.0}) => Paint()
    ..color = alpha >= 1.0 ? color : _withAlphaFactor(alpha)
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  Paint _fill({double alpha = 1.0}) => Paint()
    ..color = alpha >= 1.0 ? color : _withAlphaFactor(alpha)
    ..style = PaintingStyle.fill;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    canvas.save();
    canvas.scale(size.width / 24.0, size.height / 24.0);

    switch (glyph) {
      case ExMindGlyph.nodeShape:
        _paintNodeShape(canvas);
      case ExMindGlyph.nodeBoundary:
        _paintNodeBoundary(canvas);
      case ExMindGlyph.nodeRelationship:
        _paintNodeRelationship(canvas);
      case ExMindGlyph.addChildNode:
        _paintAddChildNode(canvas);
      case ExMindGlyph.canvasMinimap:
        _paintCanvasMinimap(canvas);
      case ExMindGlyph.layoutAuto:
        _paintLayoutAuto(canvas);
      case ExMindGlyph.layoutFree:
        _paintLayoutFree(canvas);
      case ExMindGlyph.branchSummary:
        _paintBranchSummary(canvas);
      case ExMindGlyph.addSiblingBelow:
        _paintAddSiblingBelow(canvas);
      case ExMindGlyph.addSiblingAbove:
        _paintAddSiblingAbove(canvas);
      case ExMindGlyph.insertParentNode:
        _paintInsertParentNode(canvas);
      case ExMindGlyph.connectParent:
        _paintConnectParent(canvas);
      case ExMindGlyph.detachParent:
        _paintDetachParent(canvas);
      case ExMindGlyph.focusBranch:
        _paintFocusBranch(canvas);
      case ExMindGlyph.aiDecompose:
        _paintAiDecompose(canvas);
      case ExMindGlyph.drillDownBranch:
        _paintDrillDownBranch(canvas);
      case ExMindGlyph.addFloatingNode:
        _paintAddFloatingNode(canvas);
      case ExMindGlyph.splitBranchSheet:
        _paintSplitBranchSheet(canvas);
      case ExMindGlyph.removeKeepChildren:
        _paintRemoveKeepChildren(canvas);
      case ExMindGlyph.syncStyleToChildren:
        _paintSyncStyleToChildren(canvas);
      case ExMindGlyph.mcpHarnessLink:
        _paintMcpHarnessLink(canvas);
      case ExMindGlyph.edgeBezier:
        _paintEdgeBezier(canvas);
      case ExMindGlyph.edgeOrthogonal:
        _paintEdgeOrthogonal(canvas);
      case ExMindGlyph.edgeDashed:
        _paintEdgeDashed(canvas);
      case ExMindGlyph.ballpointPen:
        _paintBallpointPen(canvas);
      case ExMindGlyph.stylusPen:
        _paintStylusPen(canvas);
      case ExMindGlyph.highlighterPen:
        _paintHighlighterPen(canvas);
      case ExMindGlyph.inkEraser:
        _paintInkEraser(canvas);
      case ExMindGlyph.pdfPipWindow:
        _paintPdfPipWindow(canvas);
    }

    canvas.restore();
  }

  void _paintBallpointPen(Canvas canvas) {
    canvas.drawPath(
      Path()
        ..moveTo(4, 20)
        ..lineTo(6, 15)
        ..lineTo(17, 4)
        ..quadraticBezierTo(18.5, 2.5, 20, 4)
        ..quadraticBezierTo(21.5, 5.5, 20, 7)
        ..lineTo(9, 18)
        ..close()
        ..moveTo(6, 15)
        ..lineTo(9, 18)
        ..moveTo(14, 7)
        ..lineTo(17, 10)
        ..moveTo(15, 6)
        ..lineTo(13.5, 4.5)
        ..lineTo(9, 9),
      _stroke(),
    );
  }

  void _paintStylusPen(Canvas canvas) {
    canvas.drawPath(
      Path()
        ..moveTo(4, 19)
        ..lineTo(6, 13)
        ..lineTo(15, 4)
        ..quadraticBezierTo(16, 3, 17, 4)
        ..lineTo(19, 6)
        ..quadraticBezierTo(20, 7, 19, 8)
        ..lineTo(10, 17)
        ..close()
        ..moveTo(6, 13)
        ..lineTo(10, 17)
        ..moveTo(10, 20)
        ..cubicTo(14, 17, 16, 22, 20, 19),
      _stroke(),
    );
  }

  void _paintHighlighterPen(Canvas canvas) {
    canvas.drawLine(
      const Offset(4, 20), const Offset(20, 20),
      _stroke(width: 3, alpha: 0.4),
    );
    canvas.drawPath(
      Path()
        ..moveTo(4, 17)
        ..lineTo(7, 14)
        ..lineTo(7, 11)
        ..lineTo(15, 3.5)
        ..lineTo(20.5, 9)
        ..lineTo(13, 17)
        ..lineTo(10, 17)
        ..lineTo(9, 18)
        ..close()
        ..moveTo(7, 11)
        ..lineTo(13, 17),
      _stroke(),
    );
  }

  void _paintInkEraser(Canvas canvas) {
    canvas.save();
    canvas.translate(12, 11.5);
    canvas.rotate(-math.pi / 4);
    canvas.drawRRect(
      RRect.fromLTRBR(-8.5, -5, 8.5, 5, const Radius.circular(2)),
      _stroke(),
    );
    canvas.drawLine(const Offset(-2, -5), const Offset(-2, 5), _stroke());
    canvas.restore();
    canvas.drawLine(const Offset(12, 20), const Offset(20, 20), _stroke());
  }

  void _paintPdfPipWindow(Canvas canvas) {
    canvas.drawRRect(
      RRect.fromLTRBR(3.5, 5, 20.5, 19, const Radius.circular(2)),
      _stroke(),
    );
    canvas.drawRRect(
      RRect.fromLTRBR(11, 11, 18, 16.5, const Radius.circular(1)),
      _fill(),
    );
  }

  // ── 通用绘图基元 ──

  void _drawPlus(Canvas canvas, Offset c, double half, Paint paint) {
    canvas.drawLine(Offset(c.dx - half, c.dy), Offset(c.dx + half, c.dy), paint);
    canvas.drawLine(Offset(c.dx, c.dy - half), Offset(c.dx, c.dy + half), paint);
  }

  void _drawArrowHead(
    Canvas canvas,
    Offset tip,
    double angleRad,
    double armLength,
    Paint paint, {
    double spreadRad = 0.56,
  }) {
    final left = Offset(
      tip.dx - armLength * math.cos(angleRad - spreadRad),
      tip.dy - armLength * math.sin(angleRad - spreadRad),
    );
    final right = Offset(
      tip.dx - armLength * math.cos(angleRad + spreadRad),
      tip.dy - armLength * math.sin(angleRad + spreadRad),
    );
    final path = Path()
      ..moveTo(left.dx, left.dy)
      ..lineTo(tip.dx, tip.dy)
      ..lineTo(right.dx, right.dy);
    canvas.drawPath(path, paint);
  }

  void _drawDashedPath(
    Canvas canvas,
    Path path,
    Paint paint, {
    required double dash,
    required double gap,
    double startOffset = 0.0,
    double endTrim = 0.0,
  }) {
    for (final metric in path.computeMetrics()) {
      final limit = metric.length - endTrim;
      var d = startOffset;
      while (d < limit) {
        final next = math.min(d + dash, limit);
        if (next > d + 0.1) {
          canvas.drawPath(metric.extractPath(d, next), paint);
        }
        d += dash + gap;
      }
    }
  }

  void _drawUniformDashedPath(
    Canvas canvas,
    Path path,
    Paint paint, {
    required int segments,
    double dutyCycle = 0.5,
  }) {
    for (final metric in path.computeMetrics()) {
      final total = metric.length;
      if (total <= 0 || segments <= 0) continue;
      final stride = total / segments;
      final dash = stride * dutyCycle;
      for (var i = 0; i < segments; i++) {
        final start = i * stride;
        final end = math.min(start + dash, total);
        if (end > start + 0.1) {
          canvas.drawPath(metric.extractPath(start, end), paint);
        }
      }
    }
  }

  // ── S1. nodeShape：前景节点形状 + 右后上方错位次级轮廓 ──
  void _paintNodeShape(Canvas canvas) {
    final shape = activeNodeShape ?? NodeShape.roundedRect;
    final backPaint = _stroke(width: 1.5, alpha: 0.42);

    // 右后上方错位露出半个对比轮廓（若前景本身为六边形则露出圆润胶囊，其余露出切角六边形）
    if (shape == NodeShape.hexagon) {
      final backCapsule = Path()
        ..moveTo(9.4, 8.8)
        ..cubicTo(9.4, 5.4, 11.4, 4.4, 14.0, 4.4)
        ..lineTo(17.2, 4.4)
        ..cubicTo(19.9, 4.4, 21.0, 6.4, 21.0, 8.8)
        ..cubicTo(21.0, 11.2, 19.8, 13.0, 17.5, 13.2);
      canvas.drawPath(backCapsule, backPaint);
    } else {
      final backHex = Path()
        ..moveTo(9.6, 8.2)
        ..lineTo(11.6, 4.4)
        ..lineTo(18.0, 4.4)
        ..lineTo(20.9, 8.8)
        ..lineTo(18.4, 13.2)
        ..lineTo(17.1, 13.2);
      canvas.drawPath(backHex, backPaint);
    }

    final frontRect = const Rect.fromLTRB(3.0, 9.5, 16.4, 19.2);
    final fillPaint = _fill(alpha: 0.12);
    final strokePaint = _stroke(width: _primaryStroke);

    switch (shape) {
      case NodeShape.roundedRect:
        final rr = RRect.fromRectAndRadius(frontRect, const Radius.circular(3.0));
        canvas.drawRRect(rr, fillPaint);
        canvas.drawRRect(rr, strokePaint);
      case NodeShape.rect:
        final rr = RRect.fromRectAndRadius(frontRect, const Radius.circular(0.8));
        canvas.drawRRect(rr, fillPaint);
        canvas.drawRRect(rr, strokePaint);
      case NodeShape.capsule:
        final rr = RRect.fromRectAndRadius(
          frontRect,
          Radius.circular(frontRect.height / 2),
        );
        canvas.drawRRect(rr, fillPaint);
        canvas.drawRRect(rr, strokePaint);
      case NodeShape.ellipse:
        canvas.drawOval(frontRect, fillPaint);
        canvas.drawOval(frontRect, strokePaint);
      case NodeShape.diamond:
        const r = Rect.fromLTRB(2.8, 8.8, 16.8, 19.8);
        final p = Path()
          ..moveTo(r.center.dx, r.top)
          ..lineTo(r.right, r.center.dy)
          ..lineTo(r.center.dx, r.bottom)
          ..lineTo(r.left, r.center.dy)
          ..close();
        canvas.drawPath(p, fillPaint);
        canvas.drawPath(p, strokePaint);
      case NodeShape.parallelogram:
        const skew = 2.6;
        final p = Path()
          ..moveTo(frontRect.left + skew, frontRect.top)
          ..lineTo(frontRect.right, frontRect.top)
          ..lineTo(frontRect.right - skew, frontRect.bottom)
          ..lineTo(frontRect.left, frontRect.bottom)
          ..close();
        canvas.drawPath(p, fillPaint);
        canvas.drawPath(p, strokePaint);
      case NodeShape.hexagon:
        const cut = 2.8;
        final p = Path()
          ..moveTo(frontRect.left + cut, frontRect.top)
          ..lineTo(frontRect.right - cut, frontRect.top)
          ..lineTo(frontRect.right, frontRect.center.dy)
          ..lineTo(frontRect.right - cut, frontRect.bottom)
          ..lineTo(frontRect.left + cut, frontRect.bottom)
          ..lineTo(frontRect.left, frontRect.center.dy)
          ..close();
        canvas.drawPath(p, fillPaint);
        canvas.drawPath(p, strokePaint);
      case NodeShape.underline:
        canvas.drawLine(
          const Offset(4.4, 13.0),
          const Offset(14.8, 13.0),
          _stroke(width: 1.6, alpha: 0.45),
        );
        canvas.drawLine(
          const Offset(3.0, 17.6),
          const Offset(16.4, 17.6),
          strokePaint,
        );
      case NodeShape.doubleUnderline:
        canvas.drawLine(
          const Offset(4.4, 12.2),
          const Offset(14.8, 12.2),
          _stroke(width: 1.5, alpha: 0.45),
        );
        canvas.drawLine(
          const Offset(3.0, 16.0),
          const Offset(16.4, 16.0),
          strokePaint,
        );
        canvas.drawLine(
          const Offset(3.0, 19.0),
          const Offset(16.4, 19.0),
          strokePaint,
        );
    }
  }

  // ── S2. nodeBoundary：圆角虚线外框 + 12% 淡填充 + 内部 2 个微型节点条 ──
  void _paintNodeBoundary(Canvas canvas) {
    final outer = RRect.fromLTRBR(3.0, 3.5, 21.0, 20.5, const Radius.circular(4.0));
    canvas.drawRRect(outer, _fill(alpha: 0.11));

    final borderPath = Path()..addRRect(outer);
    _drawUniformDashedPath(
      canvas,
      borderPath,
      _stroke(width: 1.65),
      segments: 12,
      dutyCycle: 0.46,
    );

    // 内部两个错落水平微型节点条
    canvas.drawRRect(
      RRect.fromLTRBR(6.8, 7.6, 15.6, 10.6, const Radius.circular(1.5)),
      _fill(alpha: 0.92),
    );
    canvas.drawRRect(
      RRect.fromLTRBR(8.6, 13.4, 17.4, 16.4, const Radius.circular(1.5)),
      _fill(alpha: 0.56),
    );
  }

  // ── S3. nodeRelationship：左下实心圆点 + 拱形虚线三次贝塞尔 + 尖箭头 ──
  void _paintNodeRelationship(Canvas canvas) {
    // 起点实心圆点
    canvas.drawCircle(const Offset(4.8, 18.2), 2.1, _fill());

    // 拱形虚线贝塞尔
    final curve = Path()
      ..moveTo(5.1, 15.8)
      ..cubicTo(5.0, 7.2, 12.6, 4.2, 19.0, 7.2);
    _drawUniformDashedPath(
      canvas,
      curve,
      _stroke(width: 1.7),
      segments: 4,
      dutyCycle: 0.52,
    );

    // 末端圆润小箭头
    final tip = const Offset(19.6, 7.6);
    final angle = math.atan2(7.2 - 4.2, 19.0 - 12.6);
    _drawArrowHead(canvas, tip, angle, 4.1, _stroke(width: _primaryStroke));
  }

  // ── S4. addChildNode：左上小圆角父块平滑折向右下方带 + 的子节点卡 ──
  void _paintAddChildNode(Canvas canvas) {
    final parent = RRect.fromLTRBR(3.0, 3.8, 10.2, 9.0, const Radius.circular(1.8));
    canvas.drawRRect(parent, _fill(alpha: 0.14));
    canvas.drawRRect(parent, _stroke(width: 1.65));

    // 父底边折向右下方子卡左缘
    final elbow = Path()
      ..moveTo(6.2, 9.0)
      ..lineTo(6.2, 12.8)
      ..quadraticBezierTo(6.2, 15.2, 8.6, 15.2)
      ..lineTo(11.0, 15.2);
    canvas.drawPath(elbow, _stroke(width: 1.65, alpha: 0.72));

    // 右下方带 + 子节点卡片
    final child = RRect.fromLTRBR(11.0, 10.6, 21.0, 19.8, const Radius.circular(2.6));
    canvas.drawRRect(child, _fill(alpha: 0.12));
    canvas.drawRRect(child, _stroke(width: _primaryStroke));
    _drawPlus(canvas, const Offset(16.0, 15.2), 2.15, _stroke(width: 1.65));
  }

  // ── S5. canvasMinimap：扁圆角画布框 + 左上淡化微导图 + 右下高亮视口取景窗 ──
  void _paintCanvasMinimap(Canvas canvas) {
    final frame = RRect.fromLTRBR(2.8, 4.2, 21.2, 19.8, const Radius.circular(2.8));
    canvas.drawRRect(frame, _stroke(width: _primaryStroke));

    // 左上微型导图分支（alpha 0.38）
    canvas.drawRRect(
      RRect.fromLTRBR(5.2, 8.2, 8.4, 10.4, const Radius.circular(0.9)),
      _fill(alpha: 0.42),
    );
    final miniStroke = _stroke(width: 1.3, alpha: 0.38);
    final topBranch = Path()
      ..moveTo(8.4, 9.3)
      ..quadraticBezierTo(10.0, 9.3, 10.8, 7.4)
      ..lineTo(13.6, 7.4);
    final botBranch = Path()
      ..moveTo(8.4, 9.3)
      ..quadraticBezierTo(9.8, 9.3, 10.2, 11.4);
    canvas.drawPath(topBranch, miniStroke);
    canvas.drawPath(botBranch, miniStroke);

    // 右下视口取景窗
    final viewport = RRect.fromLTRBR(11.6, 11.6, 19.0, 17.6, const Radius.circular(1.6));
    canvas.drawRRect(viewport, _fill(alpha: 0.16));
    canvas.drawRRect(viewport, _stroke(width: 1.6));
  }

  // ── S6. layoutAuto：左侧根节点向右平滑展开 3 条等距对称贝塞尔分支与整齐短横条 ──
  void _paintLayoutAuto(Canvas canvas) {
    final root = RRect.fromLTRBR(2.8, 9.2, 7.6, 14.8, const Radius.circular(1.6));
    canvas.drawRRect(root, _fill(alpha: 0.16));
    canvas.drawRRect(root, _stroke(width: _primaryStroke));

    final branchPaint = _stroke(width: _secondaryStroke, alpha: 0.65);
    final topCurve = Path()
      ..moveTo(7.6, 11.2)
      ..cubicTo(11.0, 11.2, 10.8, 5.8, 14.4, 5.8);
    final botCurve = Path()
      ..moveTo(7.6, 12.8)
      ..cubicTo(11.0, 12.8, 10.8, 18.2, 14.4, 18.2);
    canvas.drawPath(topCurve, branchPaint);
    canvas.drawLine(const Offset(7.6, 12.0), const Offset(14.4, 12.0), branchPaint);
    canvas.drawPath(botCurve, branchPaint);

    // 右侧 3 条整齐短横条
    final barPaint = _stroke(width: 2.1);
    canvas.drawLine(const Offset(14.8, 5.8), const Offset(20.8, 5.8), barPaint);
    canvas.drawLine(const Offset(14.8, 12.0), const Offset(20.8, 12.0), barPaint);
    canvas.drawLine(const Offset(14.8, 18.2), const Offset(20.8, 18.2), barPaint);
  }

  // ── S7. layoutFree：左上、右下两张错落圆角卡片 + 右上自由定位指针 ──
  void _paintLayoutFree(Canvas canvas) {
    final topLeftCard = RRect.fromLTRBR(3.0, 4.0, 11.8, 10.0, const Radius.circular(2.2));
    canvas.drawRRect(topLeftCard, _fill(alpha: 0.12));
    canvas.drawRRect(topLeftCard, _stroke(width: _primaryStroke));

    final botRightCard = RRect.fromLTRBR(10.8, 13.8, 20.6, 19.8, const Radius.circular(2.2));
    canvas.drawRRect(botRightCard, _fill(alpha: 0.12));
    canvas.drawRRect(botRightCard, _stroke(width: _primaryStroke));

    // 左下轻点缀平衡视觉空间
    canvas.drawRRect(
      RRect.fromLTRBR(3.6, 15.4, 7.6, 18.2, const Radius.circular(1.2)),
      _stroke(width: 1.4, alpha: 0.35),
    );

    // 右上自由拖动指针
    final pointer = Path()
      ..moveTo(15.2, 3.8)
      ..lineTo(15.2, 10.6)
      ..lineTo(17.1, 8.7)
      ..lineTo(20.2, 8.7)
      ..close();
    canvas.drawPath(pointer, _fill(alpha: 0.18));
    canvas.drawPath(pointer, _stroke(width: 1.55));
  }

  // ── A1. branchSummary：左 3 分支短杠 → 中间饱满右花括号 } → 右侧高亮概要胶囊 ──
  void _paintBranchSummary(Canvas canvas) {
    final barPaint = _stroke(width: 1.65, alpha: 0.48);
    canvas.drawLine(const Offset(3.0, 6.2), const Offset(8.0, 6.2), barPaint);
    canvas.drawLine(const Offset(3.0, 12.0), const Offset(8.0, 12.0), barPaint);
    canvas.drawLine(const Offset(3.0, 17.8), const Offset(8.0, 17.8), barPaint);

    // 饱满右花括号 }
    final brace = Path()
      ..moveTo(10.0, 4.6)
      ..cubicTo(11.9, 4.6, 11.9, 6.2, 11.9, 8.2)
      ..lineTo(11.9, 9.7)
      ..quadraticBezierTo(11.9, 12.0, 13.8, 12.0)
      ..quadraticBezierTo(11.9, 12.0, 11.9, 14.3)
      ..lineTo(11.9, 15.8)
      ..cubicTo(11.9, 17.8, 11.9, 19.4, 10.0, 19.4);
    canvas.drawPath(brace, _stroke(width: _primaryStroke));

    // 右侧高亮概要胶囊块
    final pill = RRect.fromLTRBR(15.6, 8.8, 21.2, 15.2, const Radius.circular(2.6));
    canvas.drawRRect(pill, _fill(alpha: 0.16));
    canvas.drawRRect(pill, _stroke(width: _primaryStroke));
  }

  // ── A2. addSiblingBelow：共享纵脊 + 上方淡化既有节点 + 下方高亮带 + 新同级卡 ──
  void _paintAddSiblingBelow(Canvas canvas) {
    // 纵脊连接既有上节点（淡化）
    final mutedStroke = _stroke(width: 1.5, alpha: 0.42);
    final upperSpine = Path()
      ..moveTo(4.6, 4.2)
      ..lineTo(4.6, 11.6)
      ..moveTo(4.6, 7.0)
      ..lineTo(8.4, 7.0);
    canvas.drawPath(upperSpine, mutedStroke);

    final existing = RRect.fromLTRBR(8.4, 4.4, 20.0, 9.4, const Radius.circular(2.0));
    canvas.drawRRect(existing, mutedStroke);

    // 下段主折线接入下方新同级卡
    final lowerSpine = Path()
      ..moveTo(4.6, 10.0)
      ..lineTo(4.6, 13.6)
      ..quadraticBezierTo(4.6, 16.0, 7.0, 16.0)
      ..lineTo(8.4, 16.0);
    canvas.drawPath(lowerSpine, _stroke(width: 1.65, alpha: 0.78));

    final added = RRect.fromLTRBR(8.4, 12.2, 20.8, 19.8, const Radius.circular(2.4));
    canvas.drawRRect(added, _fill(alpha: 0.12));
    canvas.drawRRect(added, _stroke(width: _primaryStroke));
    _drawPlus(canvas, const Offset(14.6, 16.0), 2.05, _stroke(width: 1.65));
  }

  // ── A3. addSiblingAbove：A2 上下镜像（上新下旧）──
  void _paintAddSiblingAbove(Canvas canvas) {
    canvas.save();
    canvas.translate(0, 24.0);
    canvas.scale(1.0, -1.0);
    _paintAddSiblingBelow(canvas);
    canvas.restore();
  }

  // ── A4. insertParentNode：左高亮带 + 新父卡向右分叉包裹右 2 个淡化既有子节点 ──
  void _paintInsertParentNode(Canvas canvas) {
    final parent = RRect.fromLTRBR(2.8, 7.6, 11.4, 16.4, const Radius.circular(2.4));
    canvas.drawRRect(parent, _fill(alpha: 0.14));
    canvas.drawRRect(parent, _stroke(width: _primaryStroke));
    _drawPlus(canvas, const Offset(7.1, 12.0), 2.0, _stroke(width: 1.65));

    final forkPaint = _stroke(width: _secondaryStroke, alpha: 0.65);
    final topFork = Path()
      ..moveTo(11.4, 11.2)
      ..cubicTo(13.6, 11.2, 13.2, 6.8, 15.4, 6.8);
    final botFork = Path()
      ..moveTo(11.4, 12.8)
      ..cubicTo(13.6, 12.8, 13.2, 17.2, 15.4, 17.2);
    canvas.drawPath(topFork, forkPaint);
    canvas.drawPath(botFork, forkPaint);

    final childStroke = _stroke(width: 1.5, alpha: 0.46);
    canvas.drawRRect(
      RRect.fromLTRBR(15.4, 4.4, 21.2, 9.2, const Radius.circular(1.8)),
      childStroke,
    );
    canvas.drawRRect(
      RRect.fromLTRBR(15.4, 14.8, 21.2, 19.6, const Radius.circular(1.8)),
      childStroke,
    );
  }

  // ── A5. connectParent：左上父块与右下自由卡 S 形吸连线 + 微型箭头 ──
  void _paintConnectParent(Canvas canvas) {
    final parent = RRect.fromLTRBR(2.8, 3.6, 9.2, 8.8, const Radius.circular(1.9));
    canvas.drawRRect(parent, _fill(alpha: 0.12));
    canvas.drawRRect(parent, _stroke(width: 1.65));

    final child = RRect.fromLTRBR(14.8, 15.2, 21.2, 20.4, const Radius.circular(1.9));
    canvas.drawRRect(child, _fill(alpha: 0.14));
    canvas.drawRRect(child, _stroke(width: 1.65));

    final curve = Path()
      ..moveTo(9.2, 6.2)
      ..cubicTo(14.2, 6.2, 9.8, 17.8, 14.4, 17.8);
    canvas.drawPath(curve, _stroke(width: 1.7));

    _drawArrowHead(
      canvas,
      const Offset(14.6, 17.8),
      0.0,
      2.6,
      _stroke(width: 1.65),
    );
  }

  // ── A6. detachParent：A5 断连镜像，连线正中拉开缺口并加清晰短劈线 / ──
  void _paintDetachParent(Canvas canvas) {
    final parent = RRect.fromLTRBR(2.8, 3.6, 9.2, 8.8, const Radius.circular(1.9));
    canvas.drawRRect(parent, _stroke(width: 1.55, alpha: 0.52));

    final child = RRect.fromLTRBR(14.8, 15.2, 21.2, 20.4, const Radius.circular(1.9));
    canvas.drawRRect(child, _fill(alpha: 0.12));
    canvas.drawRRect(child, _stroke(width: 1.65));

    // 两端断开的残线
    final stubPaint = _stroke(width: 1.65, alpha: 0.72);
    final topStub = Path()
      ..moveTo(9.2, 6.2)
      ..quadraticBezierTo(11.3, 6.2, 11.7, 7.9);
    final botStub = Path()
      ..moveTo(12.3, 16.1)
      ..quadraticBezierTo(12.7, 17.8, 14.8, 17.8);
    canvas.drawPath(topStub, stubPaint);
    canvas.drawPath(botStub, stubPaint);

    // 正中清晰斜劈断线 /
    canvas.drawLine(
      const Offset(9.4, 14.6),
      const Offset(14.6, 9.4),
      _stroke(width: 1.85),
    );
  }

  // ── A7. focusBranch：双叉导图，上支路 100% 实线高亮，下支路 0.28 淡化虚线 ──
  void _paintFocusBranch(Canvas canvas) {
    final root = RRect.fromLTRBR(2.8, 9.2, 7.6, 14.8, const Radius.circular(1.8));
    canvas.drawRRect(root, _fill(alpha: 0.15));
    canvas.drawRRect(root, _stroke(width: _primaryStroke));

    // 上支路高亮
    final topCurve = Path()
      ..moveTo(7.6, 11.1)
      ..cubicTo(11.0, 11.1, 10.8, 6.5, 14.2, 6.5);
    canvas.drawPath(topCurve, _stroke(width: 1.85));
    final topNode = RRect.fromLTRBR(14.2, 4.0, 21.2, 9.0, const Radius.circular(2.0));
    canvas.drawRRect(topNode, _fill(alpha: 0.18));
    canvas.drawRRect(topNode, _stroke(width: 1.85));

    // 下支路淡化虚线
    final dimStroke = _stroke(width: _secondaryStroke, alpha: 0.28);
    final botCurve = Path()
      ..moveTo(7.6, 12.9)
      ..cubicTo(11.0, 12.9, 10.8, 17.5, 14.2, 17.5);
    _drawDashedPath(canvas, botCurve, dimStroke, dash: 2.0, gap: 2.4);
    canvas.drawRRect(
      RRect.fromLTRBR(14.2, 15.0, 21.2, 20.0, const Radius.circular(2.0)),
      dimStroke,
    );
  }

  // ── A8. aiDecompose：左上 4 角弧边 AI 星芒 + 节点裂变为 3 条子分支 ──
  void _paintAiDecompose(Canvas canvas) {
    // 4 角弧边 AI 星芒（中心 (6.6, 6.6)）
    const cx = 6.6;
    const cy = 6.6;
    const r = 3.7;
    const w = 0.95;
    final star = Path()
      ..moveTo(cx, cy - r)
      ..quadraticBezierTo(cx + w * 0.6, cy - w * 0.6, cx + r, cy)
      ..quadraticBezierTo(cx + w * 0.6, cy + w * 0.6, cx, cy + r)
      ..quadraticBezierTo(cx - w * 0.6, cy + w * 0.6, cx - r, cy)
      ..quadraticBezierTo(cx - w * 0.6, cy - w * 0.6, cx, cy - r)
      ..close();
    canvas.drawPath(star, _fill());

    // 左下源节点
    final source = RRect.fromLTRBR(3.2, 12.8, 9.2, 17.6, const Radius.circular(1.8));
    canvas.drawRRect(source, _fill(alpha: 0.14));
    canvas.drawRRect(source, _stroke(width: 1.65));

    // 裂变为右侧 3 条子分支
    final branchPaint = _stroke(width: _secondaryStroke, alpha: 0.68);
    final c1 = Path()
      ..moveTo(9.2, 14.4)
      ..cubicTo(12.2, 14.4, 11.8, 6.8, 15.2, 6.8);
    final c2 = Path()
      ..moveTo(9.2, 15.2)
      ..cubicTo(12.0, 15.2, 12.4, 12.4, 15.2, 12.4);
    final c3 = Path()
      ..moveTo(9.2, 16.0)
      ..cubicTo(11.8, 16.0, 12.4, 18.0, 15.2, 18.0);
    canvas.drawPath(c1, branchPaint);
    canvas.drawPath(c2, branchPaint);
    canvas.drawPath(c3, branchPaint);

    final leafPaint = _stroke(width: 2.0);
    canvas.drawLine(const Offset(15.6, 6.8), const Offset(20.8, 6.8), leafPaint);
    canvas.drawLine(const Offset(15.6, 12.4), const Offset(20.8, 12.4), leafPaint);
    canvas.drawLine(const Offset(15.6, 18.0), const Offset(20.8, 18.0), leafPaint);
  }

  // ── B1. drillDownBranch：四角 L 形聚光取景框 + 中央 1 拖 2 微型子树 ──
  void _paintDrillDownBranch(Canvas canvas) {
    final framePaint = _stroke(width: 1.65, alpha: 0.72);
    // 左上
    canvas.drawPath(
      Path()
        ..moveTo(3.0, 7.4)
        ..lineTo(3.0, 4.4)
        ..quadraticBezierTo(3.0, 3.4, 4.0, 3.4)
        ..lineTo(7.2, 3.4),
      framePaint,
    );
    // 右上
    canvas.drawPath(
      Path()
        ..moveTo(16.8, 3.4)
        ..lineTo(20.0, 3.4)
        ..quadraticBezierTo(21.0, 3.4, 21.0, 4.4)
        ..lineTo(21.0, 7.4),
      framePaint,
    );
    // 左下
    canvas.drawPath(
      Path()
        ..moveTo(3.0, 16.6)
        ..lineTo(3.0, 19.6)
        ..quadraticBezierTo(3.0, 20.6, 4.0, 20.6)
        ..lineTo(7.2, 20.6),
      framePaint,
    );
    // 右下
    canvas.drawPath(
      Path()
        ..moveTo(16.8, 20.6)
        ..lineTo(20.0, 20.6)
        ..quadraticBezierTo(21.0, 20.6, 21.0, 19.6)
        ..lineTo(21.0, 16.6),
      framePaint,
    );

    // 中央 1 拖 2 独立微型子树
    final miniRoot = RRect.fromLTRBR(6.4, 10.2, 10.4, 13.8, const Radius.circular(1.3));
    canvas.drawRRect(miniRoot, _fill(alpha: 0.18));
    canvas.drawRRect(miniRoot, _stroke(width: 1.6));

    final forkPaint = _stroke(width: 1.45, alpha: 0.8);
    canvas.drawPath(
      Path()
        ..moveTo(10.4, 11.4)
        ..cubicTo(12.2, 11.4, 12.0, 8.8, 14.0, 8.8),
      forkPaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(10.4, 12.6)
        ..cubicTo(12.2, 12.6, 12.0, 15.2, 14.0, 15.2),
      forkPaint,
    );

    final leafPaint = _stroke(width: 2.0);
    canvas.drawLine(const Offset(14.2, 8.8), const Offset(17.8, 8.8), leafPaint);
    canvas.drawLine(const Offset(14.2, 15.2), const Offset(17.8, 15.2), leafPaint);
  }

  // ── B2. addFloatingNode：圆角悬浮卡片 + 底部淡影浮空线 + 右上角小 + 号 ──
  void _paintAddFloatingNode(Canvas canvas) {
    final card = RRect.fromLTRBR(3.2, 7.6, 16.4, 15.8, const Radius.circular(2.6));
    canvas.drawRRect(card, _fill(alpha: 0.12));
    canvas.drawRRect(card, _stroke(width: _primaryStroke));

    // 底部淡影浮空线
    canvas.drawLine(
      const Offset(6.0, 19.4),
      const Offset(13.6, 19.4),
      _stroke(width: 1.6, alpha: 0.35),
    );

    // 右上角 + 号
    _drawPlus(canvas, const Offset(18.8, 5.8), 2.3, _stroke(width: _primaryStroke));
  }

  // ── B3. splitBranchSheet：左下节点弯折箭头飞入右上角带页签耳朵的新画布卡片 ──
  void _paintSplitBranchSheet(Canvas canvas) {
    // 左下源节点
    final source = RRect.fromLTRBR(3.0, 14.4, 10.0, 19.8, const Radius.circular(2.0));
    canvas.drawRRect(source, _stroke(width: 1.6, alpha: 0.52));

    // 向上弯折飞入箭头
    final arrowCurve = Path()
      ..moveTo(5.8, 13.8)
      ..quadraticBezierTo(5.8, 8.6, 9.6, 8.6);
    canvas.drawPath(arrowCurve, _stroke(width: 1.65));
    _drawArrowHead(
      canvas,
      const Offset(9.8, 8.6),
      0.0,
      2.4,
      _stroke(width: 1.65),
    );

    // 右上角带页签耳朵的新画布卡片
    final sheet = Path()
      ..moveTo(11.6, 6.2)
      ..lineTo(11.6, 4.6)
      ..quadraticBezierTo(11.6, 3.6, 12.6, 3.6)
      ..lineTo(15.2, 3.6)
      ..quadraticBezierTo(15.9, 3.6, 16.3, 4.3)
      ..lineTo(16.9, 5.4)
      ..lineTo(19.8, 5.4)
      ..quadraticBezierTo(21.0, 5.4, 21.0, 6.6)
      ..lineTo(21.0, 13.0)
      ..quadraticBezierTo(21.0, 14.2, 19.8, 14.2)
      ..lineTo(12.8, 14.2)
      ..quadraticBezierTo(11.6, 14.2, 11.6, 13.0)
      ..close();
    canvas.drawPath(sheet, _fill(alpha: 0.12));
    canvas.drawPath(sheet, _stroke(width: 1.65));
  }

  // ── B4. removeKeepChildren：中间 0.35 虚线节点带微 × + 上方拱形实线跨越直连左右 ──
  void _paintRemoveKeepChildren(Canvas canvas) {
    // 左侧父端点 & 右侧子端点
    final leftNode = RRect.fromLTRBR(2.8, 12.4, 6.4, 17.6, const Radius.circular(1.3));
    final rightNode = RRect.fromLTRBR(17.6, 12.4, 21.2, 17.6, const Radius.circular(1.3));
    canvas.drawRRect(leftNode, _fill(alpha: 0.16));
    canvas.drawRRect(leftNode, _stroke(width: 1.6));
    canvas.drawRRect(rightNode, _fill(alpha: 0.16));
    canvas.drawRRect(rightNode, _stroke(width: 1.6));

    // 中间待移除虚线节点 + 微 ×
    final midRect = RRect.fromLTRBR(8.6, 12.0, 15.4, 18.0, const Radius.circular(1.7));
    _drawUniformDashedPath(
      canvas,
      Path()..addRRect(midRect),
      _stroke(width: 1.35, alpha: 0.36),
      segments: 8,
      dutyCycle: 0.45,
    );
    final crossPaint = _stroke(width: 1.4, alpha: 0.56);
    canvas.drawLine(const Offset(10.6, 13.6), const Offset(13.4, 16.4), crossPaint);
    canvas.drawLine(const Offset(13.4, 13.6), const Offset(10.6, 16.4), crossPaint);

    // 上方拱形实线跨越连接左父与右子
    final arch = Path()
      ..moveTo(4.6, 11.8)
      ..cubicTo(5.6, 4.4, 18.4, 4.4, 19.4, 11.4);
    canvas.drawPath(arch, _stroke(width: _primaryStroke));
    _drawArrowHead(
      canvas,
      const Offset(19.5, 11.7),
      math.pi * 0.44,
      2.8,
      _stroke(width: 1.65),
    );
  }

  // ── B5. syncStyleToChildren：左侧实心父卡向右发出波纹弧线同步到 2 个子卡 ──
  void _paintSyncStyleToChildren(Canvas canvas) {
    final parent = RRect.fromLTRBR(2.8, 8.6, 8.6, 15.4, const Radius.circular(2.0));
    canvas.drawRRect(parent, _fill());

    // 向右发出的双层波纹弧线
    canvas.drawArc(
      Rect.fromCircle(center: const Offset(8.2, 12.0), radius: 3.3),
      -0.88,
      1.76,
      false,
      _stroke(width: 1.55, alpha: 0.85),
    );
    canvas.drawArc(
      Rect.fromCircle(center: const Offset(8.2, 12.0), radius: 5.7),
      -0.82,
      1.64,
      false,
      _stroke(width: _secondaryStroke, alpha: 0.45),
    );

    // 右侧 2 个同步子卡
    final topChild = RRect.fromLTRBR(15.6, 4.4, 21.2, 9.6, const Radius.circular(1.8));
    final botChild = RRect.fromLTRBR(15.6, 14.4, 21.2, 19.6, const Radius.circular(1.8));
    canvas.drawRRect(topChild, _fill(alpha: 0.16));
    canvas.drawRRect(topChild, _stroke(width: 1.65));
    canvas.drawRRect(botChild, _fill(alpha: 0.16));
    canvas.drawRRect(botChild, _stroke(width: 1.65));
  }

  // ── B6. mcpHarnessLink：左侧导图节点轮廓与右侧圆角终端符 >_ 短实线直连 ──
  void _paintMcpHarnessLink(Canvas canvas) {
    final node = RRect.fromLTRBR(2.8, 8.2, 8.8, 15.8, const Radius.circular(2.2));
    canvas.drawRRect(node, _fill(alpha: 0.12));
    canvas.drawRRect(node, _stroke(width: 1.65));

    // 短实线直连
    canvas.drawLine(
      const Offset(8.8, 12.0),
      const Offset(12.2, 12.0),
      _stroke(width: 1.7),
    );

    // 右侧圆角终端框 >_
    final term = RRect.fromLTRBR(12.2, 6.2, 21.2, 17.8, const Radius.circular(2.4));
    canvas.drawRRect(term, _fill(alpha: 0.10));
    canvas.drawRRect(term, _stroke(width: 1.65));

    final promptPaint = _stroke(width: 1.5);
    canvas.drawPath(
      Path()
        ..moveTo(14.4, 10.0)
        ..lineTo(16.3, 11.9)
        ..lineTo(14.4, 13.8),
      promptPaint,
    );
    canvas.drawLine(
      const Offset(17.2, 14.0),
      const Offset(19.2, 14.0),
      promptPaint,
    );
  }

  // ── 紧凑线型：曲线 / 折线 / 虚线 ──
  void _paintEdgeBezier(Canvas canvas) {
    final dot = _fill(alpha: 0.58);
    canvas.drawCircle(const Offset(4.2, 17.4), 1.65, dot);
    canvas.drawCircle(const Offset(19.8, 6.6), 1.65, dot);
    final path = Path()
      ..moveTo(4.2, 17.4)
      ..cubicTo(12.6, 17.4, 11.4, 6.6, 19.8, 6.6);
    canvas.drawPath(path, _stroke(width: 1.95));
  }

  void _paintEdgeOrthogonal(Canvas canvas) {
    final dot = _fill(alpha: 0.58);
    canvas.drawCircle(const Offset(4.2, 17.4), 1.65, dot);
    canvas.drawCircle(const Offset(19.8, 6.6), 1.65, dot);
    final path = Path()
      ..moveTo(4.2, 17.4)
      ..lineTo(10.0, 17.4)
      ..quadraticBezierTo(12.0, 17.4, 12.0, 15.4)
      ..lineTo(12.0, 8.6)
      ..quadraticBezierTo(12.0, 6.6, 14.0, 6.6)
      ..lineTo(19.8, 6.6);
    canvas.drawPath(path, _stroke(width: 1.95));
  }

  void _paintEdgeDashed(Canvas canvas) {
    final dot = _fill(alpha: 0.58);
    canvas.drawCircle(const Offset(4.2, 17.4), 1.65, dot);
    canvas.drawCircle(const Offset(19.8, 6.6), 1.65, dot);
    final path = Path()
      ..moveTo(5.6, 16.9)
      ..cubicTo(12.2, 16.4, 11.8, 7.6, 18.4, 7.1);
    _drawUniformDashedPath(
      canvas,
      path,
      _stroke(width: 1.95),
      segments: 3,
      dutyCycle: 0.52,
    );
  }

  @override
  bool shouldRepaint(covariant _ExMindGlyphPainter oldDelegate) =>
      oldDelegate.glyph != glyph ||
      oldDelegate.color != color ||
      oldDelegate.activeNodeShape != activeNodeShape;
}
