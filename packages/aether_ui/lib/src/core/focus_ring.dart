import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../theme/theme.dart';

/// Tracks keyboard focus in the child subtree. Supply [focused] when
/// painting as a sibling overlay instead.
class AetherFocusRing extends StatefulWidget {
  const AetherFocusRing({
    super.key,
    this.child,
    this.focused,
    this.keyboardHighlight,
    this.invalid = false,
    this.color,
    this.width,
    this.gap,
    this.borderRadius = const BorderRadius.all(Radius.circular(8)),
    this.radiusListenable,
    this.radiusResolver,
    this.superellipse = false,
  });
  final Widget? child;
  final bool? focused, keyboardHighlight;
  final bool invalid, superellipse;
  final Color? color;
  final double? width, gap;
  final BorderRadius borderRadius;
  final Listenable? radiusListenable;
  final BorderRadius Function()? radiusResolver;
  @override
  State<AetherFocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<AetherFocusRing>
    with SingleTickerProviderStateMixin {
  late final _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 120),
  );
  ValueListenable<bool>? _keyboard;
  bool _focused = false, _reduce = false;
  double? _target;
  void _sync() {
    final show =
        (widget.focused ?? _focused) &&
        (widget.keyboardHighlight ?? _keyboard!.value);
    final next = show ? 1.0 : 0.0;
    if (_target == null || _reduce) {
      _fade.value = next;
    } else if (next != _target) {
      _fade.animateTo(
        next,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
      );
    }
    _target = next;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _keyboard?.removeListener(_sync);
    _keyboard = AetherTheme.inputOf(context).keyboardHighlight
      ..addListener(_sync);
    _reduce = AetherTheme.motionOf(context).reduceMotion;
  }

  @override
  Widget build(BuildContext context) {
    _sync();
    final colors = AetherTheme.colorsOf(context);
    final shape = AetherTheme.shapesOf(context);
    return CustomPaint(
      size: Size.infinite,
      foregroundPainter: _RingPaint(
        _fade,
        widget.color ?? (widget.invalid ? colors.danger : colors.primary),
        widget.width ?? shape.focusRingWidth,
        widget.gap ?? shape.focusRingGap,
        widget.borderRadius,
        widget.radiusListenable,
        widget.radiusResolver,
        widget.superellipse,
      ),
      child: widget.child == null
          ? null
          : Focus(
              canRequestFocus: false,
              onFocusChange: (v) {
                _focused = v;
                _sync();
              },
              child: widget.child!,
            ),
    );
  }

  @override
  void dispose() {
    _keyboard?.removeListener(_sync);
    _fade.dispose();
    super.dispose();
  }
}

class _RingPaint extends CustomPainter {
  _RingPaint(
    this.fade,
    this.color,
    this.width,
    this.gap,
    this.radius,
    this.radiusListenable,
    this.radiusResolver,
    this.superellipse,
  ) : super(
        repaint: radiusListenable == null
            ? fade
            : Listenable.merge([fade, radiusListenable]),
      );
  final Animation<double> fade;
  final Color color;
  final double width, gap;
  final BorderRadius radius;
  final Listenable? radiusListenable;
  final BorderRadius Function()? radiusResolver;
  final bool superellipse;
  @override
  void paint(Canvas canvas, Size size) {
    if (fade.value <= 0 || width <= 0) return;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = color.withValues(alpha: color.a * fade.value);
    final extent = gap + width / 2;
    final rect = (Offset.zero & size).inflate(extent);
    final corners =
        (radiusResolver?.call() ?? radius) + BorderRadius.circular(extent);
    if (superellipse) {
      canvas.drawRSuperellipse(corners.toRSuperellipse(rect), paint);
    } else {
      canvas.drawRRect(corners.toRRect(rect), paint);
    }
  }

  @override
  bool shouldRepaint(_RingPaint old) =>
      old.color != color ||
      old.width != width ||
      old.gap != gap ||
      old.radius != radius ||
      old.radiusListenable != radiusListenable ||
      old.radiusResolver != radiusResolver ||
      old.superellipse != superellipse ||
      old.fade != fade;
  @override
  bool? hitTest(Offset position) => false;
}
