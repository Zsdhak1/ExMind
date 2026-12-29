import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/widgets.dart' hide Gradient;

import '../../surface_lab.dart';
import 'runtime_shader.dart';
import 'shape_geometry.dart';

class AetherShapePainter extends CustomPainter {
  AetherShapePainter({
    required this.geometry,
    required this.fill,
    this.stroke = const Color(0x00000000),
    this.strokeWidth = 0,
    this.glow = const Color(0x00000000),
    this.glowRadius = 0,
    this.glowOpacity = .42,
    this.highlight = 0,
    this.overlayColor = const Color(0x00000000),
    this.overlayOpacity = 0,
    this.lab,
    this.anchor,
    this.shader,
    this.dpr = 1,
    AetherShapeSamples? samples,
    super.repaint,
  }) : _samples = samples ?? AetherShapeSamples(),
       _geometrySnapshot = geometry();
  final AetherShapeGeometry Function() geometry;
  final Color fill, stroke, glow, overlayColor;
  final double strokeWidth,
      glowRadius,
      glowOpacity,
      highlight,
      overlayOpacity,
      dpr;
  final FragmentShader? shader;
  final AetherSurfaceLab? lab;
  final BuildContext? anchor;
  final AetherShapeSamples _samples;
  final AetherShapeGeometry _geometrySnapshot;

  @override
  void paint(Canvas canvas, Size size) {
    final g = geometry();
    final width = stroke.a > 0 ? strokeWidth : 0.0;
    if (size.shortestSide - width <= 1) return;
    final rx = (size.width - width) / 2, ry = (size.height - width) / 2;
    // The contact shadow and rim must follow the actual polar silhouette.
    final travel = ((g.amplitude - 1) / .22).clamp(-1.0, 0.0);
    Path? silhouette;
    if (lab != null && lab!.finish != AetherFinish.flat) {
      _samples.update(g);
      silhouette = _samples.path(rx, ry, 0).shift(size.center(Offset.zero));
      lab!.cast(canvas, silhouette, fill: fill, travel: travel, anchor: anchor);
    }
    final effect = shader;
    if (effect != null) {
      final c = g.contour;
      effect
        ..setFloat(0, size.width)
        ..setFloat(1, size.height)
        ..setFloat(2, c.base)
        ..setFloat(3, c.square)
        ..setFloat(4, c.c4)
        ..setFloat(5, c.c7)
        ..setFloat(6, c.c9)
        ..setFloat(7, c.c12)
        ..setFloat(8, c.c8)
        ..setFloat(9, g.amplitude)
        ..setFloat(10, g.radians)
        ..setColor(11, fill)
        ..setColor(15, stroke)
        ..setColor(19, glow)
        ..setFloat(23, width)
        ..setFloat(24, glowRadius)
        ..setFloat(25, glowOpacity)
        ..setFloat(26, highlight)
        ..setFloat(27, .8 / dpr)
        ..setColor(
          28,
          overlayOpacity > 0.004 && overlayColor.a > 0
              ? overlayColor.withValues(
                  alpha: (overlayColor.a * overlayOpacity).clamp(0.0, 1.0),
                )
              : const Color(0x00000000),
        );
      final overflow = math.max(0.0, g.radiusBound - 1) * size.longestSide / 2;
      final pad = overflow + (glowRadius > 0 ? glowRadius + 6 : 2.0);
      canvas.drawRect(
        (Offset.zero & size).inflate(pad),
        Paint()..shader = effect,
      );
      if (silhouette != null) {
        lab!.rim(canvas, silhouette, travel: travel, anchor: anchor);
      }
      return;
    }

    _samples.update(g);
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    final paint = Paint();
    if (glowRadius > .5 && glowOpacity > .005 && glow.a > 0) {
      for (var i = 10; i > 0; i--) {
        final t = i / 10;
        final a = glowOpacity * .22 * math.exp(-3 * t * t);
        if (a > .002) {
          canvas.drawPath(
            _samples.path(rx, ry, glowRadius * t),
            paint..color = glow.withValues(alpha: a * glow.a),
          );
        }
      }
    }
    final path = _samples.path(rx, ry, 0);
    canvas.drawPath(path, paint..color = fill);
    if (overlayOpacity > 0.004 && overlayColor.a > 0) {
      canvas.drawPath(
        path,
        paint
          ..color = overlayColor.withValues(
            alpha: (overlayColor.a * overlayOpacity).clamp(0.0, 1.0),
          ),
      );
    }
    if (highlight > 0) {
      final top = -.96 * ry;
      canvas.drawPath(
        path,
        Paint()
          ..shader = Gradient.linear(
            Offset(0, top),
            Offset(0, top + .8064 * ry),
            [
              const Color(0xffffffff).withValues(alpha: .30 * highlight),
              const Color(0x00ffffff),
            ],
          ),
      );
    }
    if (width > 0) {
      canvas.drawPath(
        path,
        paint
          ..color = stroke
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeJoin = StrokeJoin.round,
      );
    }
    canvas.restore();
    if (silhouette != null) {
      lab!.rim(canvas, silhouette, travel: travel, anchor: anchor);
    }
  }

  @override
  bool shouldRepaint(AetherShapePainter old) =>
      old.fill != fill ||
      old.stroke != stroke ||
      old.strokeWidth != strokeWidth ||
      old.glow != glow ||
      old.glowRadius != glowRadius ||
      old.glowOpacity != glowOpacity ||
      old.highlight != highlight ||
      old.overlayColor != overlayColor ||
      old.overlayOpacity != overlayOpacity ||
      old.dpr != dpr ||
      old.shader != shader ||
      old.lab != lab ||
      old.anchor != anchor ||
      old.geometry != geometry ||
      old._geometrySnapshot != _geometrySnapshot ||
      old._samples != _samples;

  @override
  bool? hitTest(Offset position) => false;
}

/// Reuse polar samples across all ten glow layers; rotation alone does not
/// invalidate the radii. Interpolate through the 144 samples with closed cubics.
class AetherShapeSamples {
  static const n = 144;
  static const step = 2 * math.pi / n;
  static final _cos = List.generate(n, (i) => math.cos(i * step));
  static final _sin = List.generate(n, (i) => math.sin(i * step));
  final _r = Float64List(n), _dx = Float64List(n), _dy = Float64List(n);
  final _x = Float64List(n), _y = Float64List(n);
  AetherShapeGeometry? _previous;

  @visibleForTesting
  int debugRadiiComputations = 0;

  void update(AetherShapeGeometry g) {
    if (g.contour != _previous?.contour ||
        g.amplitude != _previous?.amplitude) {
      debugRadiiComputations++;
      for (var i = 0; i < n; i++) {
        _r[i] = g.radiusAt(i * step);
      }
    }
    if (g.rotation != _previous?.rotation) {
      final c = math.cos(g.radians), s = math.sin(g.radians);
      for (var i = 0; i < n; i++) {
        _dx[i] = _cos[i] * c - _sin[i] * s;
        _dy[i] = _sin[i] * c + _cos[i] * s;
      }
    }
    _previous = g;
  }

  Path path(double rx, double ry, double extra) {
    for (var i = 0; i < n; i++) {
      _x[i] = (rx * _r[i] + extra) * _dx[i];
      _y[i] = (ry * _r[i] + extra) * _dy[i];
    }
    final path = Path()..moveTo(_x.first, _y.first);
    for (var i = 0; i < n; i++) {
      final prev = (i + n - 1) % n, j = (i + 1) % n, next = (i + 2) % n;
      path.cubicTo(
        _x[i] + (_x[j] - _x[prev]) / 6,
        _y[i] + (_y[j] - _y[prev]) / 6,
        _x[j] - (_x[next] - _x[i]) / 6,
        _y[j] - (_y[next] - _y[i]) / 6,
        _x[j],
        _y[j],
      );
    }
    return path..close();
  }
}
