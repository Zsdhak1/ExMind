import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../surface_lab.dart';
import '../motion/controller.dart';
import '../motion/viewport_activity.dart';
import '../rendering/runtime_shader.dart';
import '../rendering/shape_geometry.dart';
import '../rendering/shape_painter.dart';
import '../theme/theme.dart';
import '../tokens/motion.dart';

class AetherExpressiveShape extends StatefulWidget {
  const AetherExpressiveShape({
    super.key,
    this.shape = AetherShapeType.cookie9,
    this.size = 64,
    this.color,
    this.strokeColor = const Color(0x00000000),
    this.strokeWidth = 0,
    this.glowColor,
    this.glowRadius = 0,
    this.glowOpacity = .42,
    this.highlight = 0,
    this.overlayColor = const Color(0x00000000),
    this.overlayOpacity = 0,
    this.amplitude = 1,
    this.rotation = 0,
    this.spinning = false,
    this.degreesPerSecond = 24,
    this.pulse = false,
    this.morphEnabled = true,
    this.forceFallback = false,
    this.rotationListenable,
    this.child,
  }) : assert(glowOpacity >= 0 && glowOpacity <= 1),
       assert(highlight >= 0 && highlight <= 1),
       assert(overlayOpacity >= 0 && overlayOpacity <= 1),
       assert(strokeWidth >= 0 && glowRadius >= 0);
  final AetherShapeType shape;
  final double size,
      strokeWidth,
      glowRadius,
      glowOpacity,
      highlight,
      overlayOpacity,
      amplitude,
      rotation,
      degreesPerSecond;
  final Color? color, glowColor;
  final Color strokeColor, overlayColor;
  final bool spinning, pulse, morphEnabled, forceFallback;
  final Listenable? rotationListenable;
  final Widget? child;
  @override
  AetherExpressiveShapeState createState() => AetherExpressiveShapeState();
}

class AetherExpressiveShapeState extends State<AetherExpressiveShape>
    with SingleTickerProviderStateMixin, RuntimeShader {
  late final _morph = AetherSpringController(
    value: 1,
    spec: AetherMotionTokens.expressiveMorph.enter,
  );
  late final _amp = AetherSpringController(
    value: widget.amplitude,
    spec: AetherMotionTokens.expressiveAmplitude.enter,
  );
  late AetherContour _from = widget.shape.contour;
  late final Ticker _ticker = createTicker(_tick);
  final _time = ValueNotifier(0.0);
  final rotationNotifier = ValueNotifier(0.0);
  final _samples = AetherShapeSamples();
  late final _changes = Listenable.merge([_time, _amp, _morph]);
  bool _active = false, _reduce = false;
  double _angle = 0;
  Duration _last = Duration.zero;
  double get effectiveRotation => widget.rotation + _angle;
  bool get isTicking => _ticker.isActive;
  double get morphProgress => _morph.value.clamp(0, 1.18);

  @visibleForTesting
  AetherShapeSamples get debugSamples => _samples;

  AetherShapeGeometry _readGeometry() => geometry;
  AetherShapeGeometry get geometry => AetherShapeGeometry(
    _from.blend(widget.shape.contour, morphProgress),
    amplitude:
        _amp.value *
        (widget.pulse && !_reduce
            ? 1 + .12 * math.sin(_time.value * math.pi)
            : 1),
    rotation:
        (widget.rotationListenable is ValueListenable<double>
            ? (widget.rotationListenable! as ValueListenable<double>).value
            : widget.rotation) +
        _angle,
  );
  bool containsPoint(Offset position, Size size) =>
      geometry.containsPoint(position, size);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduce = AetherTheme.motionOf(context).reduceMotion;
    _morph.reduceMotion = _reduce;
    _amp.reduceMotion = _reduce;
    _sync();
  }

  @override
  void didUpdateWidget(AetherExpressiveShape oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.morphEnabled) {
      _morph.snapTo(1);
    } else if (oldWidget.shape != widget.shape) {
      _from = _from.blend(oldWidget.shape.contour, morphProgress);
      _morph
        ..snapTo(0)
        ..animateTo(1);
    }
    _amp.animateTo(widget.amplitude);
    _sync();
  }

  void _tick(Duration elapsed) {
    final dt = math.min(.05, (elapsed - _last).inMicroseconds / 1e6);
    _last = elapsed;
    if (widget.spinning) _angle = (_angle + dt * widget.degreesPerSecond) % 360;
    rotationNotifier.value = widget.rotation + _angle;
    _time.value += dt;
  }

  void _sync() {
    if (!_active) {
      _morph.pause();
      _amp.pause();
    } else {
      _morph.resume();
      _amp.resume();
    }
    final run =
        _active &&
        !_reduce &&
        ((widget.spinning && widget.degreesPerSecond != 0) || widget.pulse);
    if (run == isTicking) return;
    if (run) {
      _last = Duration.zero;
      _ticker.start();
    } else {
      _ticker.stop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final opaque = AetherTheme.accessibilityOf(context).reduceTransparency;
    final lab = AetherSurfaceLab.maybeOf(context);
    final fill = widget.color ?? AetherTheme.colorsOf(context).primary;
    return AetherViewportActivity(
      onChanged: (active) {
        _active = active;
        _sync();
      },
      child: SizedBox.square(
        dimension: widget.size,
        child: _ShapeTarget(
          containsPoint: containsPoint,
          child: CustomPaint(
            painter: AetherShapePainter(
              lab: lab,
              anchor: context,
              geometry: _readGeometry,
              samples: _samples,
              repaint: Listenable.merge([
                _changes,
                ?widget.rotationListenable,
                ?lab?.pageLight?.scroll,
              ]),
              fill: fill,
              stroke: widget.strokeColor,
              strokeWidth: widget.strokeWidth,
              glow: widget.glowColor ?? fill,
              glowRadius: opaque ? 0 : widget.glowRadius,
              glowOpacity: widget.glowOpacity,
              highlight: opaque ? 0 : widget.highlight,
              overlayColor: widget.overlayColor,
              overlayOpacity: widget.overlayOpacity,
              dpr: MediaQuery.maybeDevicePixelRatioOf(context) ?? 1,
              shader: shaderFor(
                'aether_expressive_shape',
                forceFallback: widget.forceFallback,
              ),
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _ticker.dispose();
    _morph.dispose();
    _amp.dispose();
    _time.dispose();
    rotationNotifier.dispose();
    super.dispose();
  }
}

/// Pointer dispatch and the public geometry query share one analytical test.
/// Read live geometry at event time, including before the first paint.
class _ShapeTarget extends SingleChildRenderObjectWidget {
  const _ShapeTarget({required this.containsPoint, required super.child});
  final bool Function(Offset, Size) containsPoint;

  @override
  _ShapeBox createRenderObject(BuildContext context) =>
      _ShapeBox(containsPoint);
  @override
  void updateRenderObject(BuildContext context, _ShapeBox renderObject) {
    renderObject.containsPoint = containsPoint;
  }
}

class _ShapeBox extends RenderProxyBox {
  _ShapeBox(this.containsPoint);
  bool Function(Offset, Size) containsPoint;
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      containsPoint(position, size) &&
      super.hitTest(result, position: position);

  @override
  bool hitTestSelf(Offset position) => true;
}
