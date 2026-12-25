import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/widgets.dart';

import '../rendering/runtime_shader.dart';
import '../theme/theme.dart';

class AetherElevationShadow extends StatefulWidget {
  const AetherElevationShadow({
    super.key,
    this.elevation = 1,
    this.borderRadius = const BorderRadius.all(Radius.circular(10)),
    this.shadowColor,
    this.blur,
    this.spread = 0,
    this.offset,
    this.forceFallback = false,
    this.child,
  }) : assert(blur == null || blur >= 0);
  final int elevation;
  final BorderRadius borderRadius;
  final Color? shadowColor;
  final double? blur;
  final double spread;

  /// Override the key shadow's offset. Ambient stays at (0, 1).
  final Offset? offset;
  final bool forceFallback;
  final Widget? child;
  @override
  State<AetherElevationShadow> createState() => _ElevationState();
}

class _ElevationState extends State<AetherElevationShadow> with RuntimeShader {
  @override
  Widget build(BuildContext context) {
    final layers = AetherTheme.elevationOf(context).shadows(
      widget.elevation.clamp(0, 4),
      color: widget.shadowColor ?? AetherTheme.colorsOf(context).shadow,
      keyBlur: widget.blur,
    );
    CustomPainter? painter;
    if (layers.isNotEmpty) {
      final key = layers.first.copyWith(
        offset: widget.offset,
        spreadRadius: widget.spread,
      );
      final shader = shaderFor(
        'aether_elevation_shadow',
        forceFallback: widget.forceFallback,
      );
      painter = shader == null
          ? AetherShadowFallbackPainter(key, layers.last, widget.borderRadius)
          : AetherShadowShaderPainter(
              shader,
              key,
              layers.last,
              widget.borderRadius,
            );
    }
    return CustomPaint(
      size: Size.infinite,
      painter: painter,
      child: widget.child,
    );
  }
}

class AetherShadowFallbackPainter extends CustomPainter {
  const AetherShadowFallbackPainter(
    this.keyShadow,
    this.ambientShadow,
    this.radius,
  );
  final BoxShadow keyShadow, ambientShadow;
  final BorderRadius radius;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final box = radius.toRRect(Offset.zero & size);
    void layer(BoxShadow shadow) {
      final rect = box.inflate(shadow.spreadRadius).shift(shadow.offset);
      if (rect.isEmpty) return;
      final paint = Paint()
        ..color = shadow.color
        ..maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          math.max(.35, shadow.blurRadius * .5),
        );
      canvas.drawRRect(rect, paint);
    }

    layer(ambientShadow);
    layer(keyShadow);
  }

  @override
  bool shouldRepaint(AetherShadowFallbackPainter old) =>
      old.keyShadow != keyShadow ||
      old.ambientShadow != ambientShadow ||
      old.radius != radius;
  @override
  bool? hitTest(Offset position) => false;
}

class AetherShadowShaderPainter extends AetherShadowFallbackPainter {
  const AetherShadowShaderPainter(
    this.shader,
    super.keyShadow,
    super.ambientShadow,
    super.radius,
  );
  final FragmentShader shader;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final offset = keyShadow.offset;
    final pad =
        (math.max(keyShadow.blurRadius, ambientShadow.blurRadius) * 2.2 +
                offset.dx.abs() +
                offset.dy.abs() +
                math.max(0, keyShadow.spreadRadius) +
                4)
            .ceilToDouble();
    shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, offset.dx)
      ..setFloat(3, offset.dy)
      ..setFloat(4, radius.topRight.x)
      ..setFloat(5, radius.bottomRight.x)
      ..setFloat(6, radius.topLeft.x)
      ..setFloat(7, radius.bottomLeft.x)
      ..setColor(8, keyShadow.color)
      ..setColor(12, ambientShadow.color)
      ..setFloat(16, keyShadow.blurRadius)
      ..setFloat(17, keyShadow.spreadRadius)
      ..setFloat(18, ambientShadow.blurRadius)
      ..setFloat(19, ambientShadow.offset.dy)
      ..setFloat(20, pad);
    canvas.drawRect(
      (Offset.zero & size).inflate(pad),
      Paint()..shader = shader,
    );
  }

  @override
  bool shouldRepaint(AetherShadowFallbackPainter old) =>
      old is! AetherShadowShaderPainter ||
      old.shader != shader ||
      super.shouldRepaint(old);
}
