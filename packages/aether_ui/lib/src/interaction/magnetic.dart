import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../surface_lab.dart';
import '../motion/controller.dart';
import '../motion/spring_spec.dart';
import '../theme/theme.dart';
import '../tokens/motion.dart';

/// A paint-only transform. Child layout, dispatch and coordinate conversions
/// intentionally stay in the original local coordinate system.
class MotionTransform extends SingleChildRenderObjectWidget {
  const MotionTransform({
    super.key,
    required this.motion,
    required this.matrix,
    required super.child,
  });
  final Listenable motion;
  final Matrix4 Function(Size) matrix;
  @override
  RenderObject createRenderObject(BuildContext context) =>
      MotionTransformBox(this);
  @override
  void updateRenderObject(
    BuildContext context,
    covariant MotionTransformBox renderObject,
  ) {
    renderObject.configuration = this;
  }
}

class MotionTransformBox extends RenderProxyBox {
  MotionTransformBox(this._config);
  MotionTransform _config;
  set configuration(MotionTransform next) {
    if (attached) _config.motion.removeListener(markNeedsPaint);
    _config = next;
    if (attached) _config.motion.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _config.motion.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _config.motion.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    layer = context.pushTransform(
      needsCompositing,
      offset,
      _config.matrix(size),
      super.paint,
      oldLayer: layer as TransformLayer?,
    );
  }
}

Matrix4 centeredMatrix(Size size, double scale, [Offset shift = Offset.zero]) =>
    Matrix4.identity()
      ..translateByDouble(
        shift.dx + size.width * (1 - scale) / 2,
        shift.dy + size.height * (1 - scale) / 2,
        0,
        1,
      )
      ..scaleByDouble(scale, scale, 1, 1);

class AetherMagneticController extends ChangeNotifier {
  AetherMagneticController({
    this.maxOffsetX = 4,
    this.maxOffsetY = 2.8,
    this.pressedRetention = .5,
    AetherSpringSpec? enterSpec,
    AetherSpringSpec? exitSpec,
  }) : enterSpec = enterSpec ?? AetherMotionTokens.magnetic.enter,
       exitSpec = exitSpec ?? AetherMotionTokens.magnetic.exit {
    _x.addListener(notifyListeners);
    _y.addListener(notifyListeners);
  }
  final double maxOffsetX, maxOffsetY, pressedRetention;
  final AetherSpringSpec enterSpec, exitSpec;
  final _x = AetherSpringController(), _y = AetherSpringController();
  Offset get offset => Offset(_x.value, _y.value);
  Offset get target => Offset(_x.target, _y.target);
  Offset _normal = Offset.zero;
  Offset _localPos = Offset.zero;
  Offset get localPosition => _localPos;
  bool _inside = false, _pressed = false, _reduce = false, _suppressed = false;
  bool get pressed => _pressed;
  set pressed(bool value) {
    if (value != _pressed) {
      _pressed = value;
      _sync();
    }
  }

  AetherDepth? _depth;
  void configure({
    required bool reduceMotion,
    required bool hoverSuppressed,
    AetherDepth? depth,
  }) {
    if (_reduce == reduceMotion &&
        _suppressed == hoverSuppressed &&
        _depth == depth) {
      return;
    }
    _depth = depth;
    _reduce = reduceMotion;
    _suppressed = hoverSuppressed;
    if (_reduce || _suppressed) _inside = false;
    _x.reduceMotion = _y.reduceMotion = _reduce;
    _sync();
  }

  void track(Offset point, Size bounds) {
    if (_reduce || _suppressed || bounds.isEmpty) return;
    _inside = true;
    _localPos = point;
    _normal = Offset(
      (2 * point.dx / bounds.width - 1).clamp(-1, 1),
      (2 * point.dy / bounds.height - 1).clamp(-1, 1),
    );
    _sync();
  }

  void exit() {
    _inside = false;
    _sync();
  }

  void _sync() {
    var factor = _inside ? (_pressed ? pressedRetention : 1.0) : 0.0;
    final feel = _depth;
    if (feel != null) {
      // Zero pull on the hit boundary, even on a diagonal entry. The smooth
      // envelope peaks inside the face rather than jumping as the mouse enters.
      final x = _normal.dx, y = _normal.dy;
      factor *= 2.3 * feel.pull * (1 - x * x) * (1 - y * y);
    }
    final spec = _inside ? enterSpec : (feel?.follow.exit ?? exitSpec);
    _x
      ..updateSpec(spec)
      ..animateTo(_normal.dx * maxOffsetX * factor);
    _y
      ..updateSpec(spec)
      ..animateTo(_normal.dy * maxOffsetY * factor);
  }

  @override
  void dispose() {
    _x.dispose();
    _y.dispose();
    super.dispose();
  }
}

class AetherMagneticRegion extends StatefulWidget {
  const AetherMagneticRegion({
    super.key,
    required this.child,
    this.controller,
    this.enabled = true,
    this.pressed,
    this.maxOffsetX = 4,
    this.maxOffsetY = 2.8,
    this.pressedRetention = .5,
    this.enterSpec,
    this.exitSpec,
    this.deferToChild = false,
    this.scale,
    this.hoverScale = 1,
    this.pressScale = 1,
    this.hoverTravel = 0,
    this.pressTravel = 0,
    this.limitWidePress = false,
    this.suppressHoverOnReduceMotion = false,
  });
  final Widget child;

  /// When supplied, the controller owns range, retention and spring settings.
  final AetherMagneticController? controller;
  final bool enabled, deferToChild, limitWidePress, suppressHoverOnReduceMotion;
  final bool? pressed;
  final double maxOffsetX, maxOffsetY, pressedRetention;
  final AetherSpringSpec? enterSpec, exitSpec;

  /// Signed progress: -1 pressed, 0 idle, 1 hovered.
  final AetherSpringController? scale;
  final double hoverScale, pressScale, hoverTravel, pressTravel;
  @override
  State<AetherMagneticRegion> createState() => _MagneticState();
}

class _MagneticState extends State<AetherMagneticRegion> {
  AetherMagneticController? _own;
  AetherMagneticController get _c =>
      widget.controller ??
      (_own ??= AetherMagneticController(
        maxOffsetX: widget.maxOffsetX,
        maxOffsetY: widget.maxOffsetY,
        pressedRetention: widget.pressedRetention,
        enterSpec: widget.enterSpec,
        exitSpec: widget.exitSpec,
      ));
  bool _down = false;
  @override
  void didUpdateWidget(AetherMagneticRegion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        oldWidget.maxOffsetX != widget.maxOffsetX ||
        oldWidget.maxOffsetY != widget.maxOffsetY ||
        oldWidget.pressedRetention != widget.pressedRetention ||
        oldWidget.enterSpec != widget.enterSpec ||
        oldWidget.exitSpec != widget.exitSpec) {
      _own?.dispose();
      _own = null;
    }
  }

  void _track(PointerEvent e) {
    if (e.kind == PointerDeviceKind.touch) return;
    _c.track(e.localPosition, context.size!);
  }

  void _press(bool down) {
    _down = down;
    _c.pressed = widget.pressed ?? down;
  }

  Matrix4 _matrix(Size size) {
    final t = widget.scale?.value ?? 0;
    final raw = widget.pressScale;
    final press = widget.limitWidePress && size.width > 180
        ? raw.clamp(1 - 8 / size.width, 1.0)
        : raw;
    final grounded = _c._depth != null;
    final suppressHover = _c._reduce && widget.suppressHoverOnReduceMotion;
    final s = t < 0
        ? 1 + t * (1 - press)
        : suppressHover
        ? 1.0
        : 1 + t * (widget.hoverScale - 1) * (grounded ? .22 : 1);
    return centeredMatrix(
      size,
      s,
      _c.offset +
          Offset(
            0,
            t < 0
                ? -t * widget.pressTravel
                : grounded || suppressHover
                ? 0
                : t * widget.hoverTravel,
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = _c
      ..configure(
        depth: AetherSurfaceLab.maybeOf(context)?.feel,
        reduceMotion:
            AetherTheme.motionOf(context).reduceMotion ||
            !AetherTheme.performanceOf(context).decorativeMotionEnabled,
        hoverSuppressed:
            AetherTheme.modalityOf(context).hoverSuppressed || !widget.enabled,
      )
      ..pressed = widget.pressed ?? _down;
    return MouseRegion(
      hitTestBehavior: widget.deferToChild
          ? HitTestBehavior.deferToChild
          : HitTestBehavior.opaque,
      onEnter: _track,
      onHover: _track,
      onExit: (_) => c.exit(),
      child: Listener(
        behavior: widget.deferToChild
            ? HitTestBehavior.deferToChild
            : HitTestBehavior.opaque,
        onPointerDown: (_) => _press(true),
        onPointerUp: (_) => _press(false),
        onPointerCancel: (_) => _press(false),
        child: RepaintBoundary(
          child: MotionTransform(
            motion: Listenable.merge([c, widget.scale]),
            matrix: _matrix,
            child: widget.child,
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }
}
