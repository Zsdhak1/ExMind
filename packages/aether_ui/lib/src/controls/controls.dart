import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FragmentShader;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../aether_ui.dart';
import '../../surface_lab.dart';
import '../core/motion_effects.dart';
import '../interaction/magnetic.dart';
import '../rendering/runtime_shader.dart';

export '../interaction/magnetic.dart'
    show AetherMagneticController, AetherMagneticRegion;

part 'buttons.dart';
part 'progress.dart';
part 'feedback.dart';
part 'numeric.dart';
part 'forms.dart';
part 'range.dart';
part 'containers.dart';
part 'fab.dart';

part 'badge.dart';
part 'card.dart';
part 'choices.dart';
part 'divider.dart';
part 'segmented_control.dart';
part 'slider.dart';
part 'tag.dart';
part 'text_field.dart';

enum AetherControlSize {
  small,
  standard,
  large;

  double height(AetherMetrics m) =>
      [m.smallControlHeight, m.controlHeight, m.largeControlHeight][index];
  double icon(AetherMetrics m) =>
      math.max(14, m.iconSizeButton + 2 * (index - 1));
  AetherTypeRole get body => [
    AetherTypeRole.bodySmall,
    AetherTypeRole.bodyMedium,
    AetherTypeRole.bodyLarge,
  ][index];
}

enum AetherTone {
  primary,
  secondary,
  neutral,
  success,
  warning,
  danger;

  AetherColorGroup resolve(AetherColorPalette c) => switch (this) {
    primary => AetherColorGroup(
      c.primary,
      c.onPrimary,
      c.primaryContainer,
      c.onPrimaryContainer,
    ),
    secondary => AetherColorGroup(
      c.secondary,
      c.onSecondary,
      c.secondaryContainer,
      c.onSecondaryContainer,
    ),
    neutral => AetherColorGroup(
      c.inverseSurface,
      c.inverseOnSurface,
      c.surfaceContainerHigh,
      c.onSurface,
    ),
    success => c.semantic.success,
    warning => c.semantic.warning,
    danger => c.semantic.danger,
  };
}

void _feedback([AetherHapticStyle style = AetherHapticStyle.selection]) =>
    unawaited(AetherHaptics.shared.trigger(style));

extension _Drive on AetherSpringController {
  void drive(AetherSpringPair pair, bool enter, [double? goal]) {
    updateSpec(enter ? pair.enter : pair.exit);
    animateTo(goal ?? (enter ? 1 : 0));
  }
}

/// A detent is a resting place, not a pointer dead zone. After a pause,
/// remember the grab offset so that a tiny reversal doesn't jump the handle.
class _MovingDetent {
  final latch = AetherDetent();
  int? captured;
  Timer? _idle;
  double? _anchor;
  double _bias = 0;

  void reset() {
    _idle?.cancel();
    _anchor = null;
    captured = null;
    latch.reset();
  }

  double track(
    double raw,
    double strength,
    int last,
    void Function(double) settle, {
    bool Function(int)? enabled,
  }) {
    _idle?.cancel();
    final stop = latch.capture(raw, strength);
    captured = stop;
    if (stop == null ||
        raw < 0 ||
        raw > last ||
        !(enabled?.call(stop) ?? true)) {
      _anchor = null;
      return raw;
    }
    final anchor = _anchor;
    final offset = anchor == null
        ? 0.0
        : _bias * (1 - (raw - anchor).abs() / .30).clamp(0.0, 1.0);
    _idle = Timer(const Duration(milliseconds: 90), () {
      _anchor = raw;
      _bias = raw - stop;
      settle(stop.toDouble());
    });
    return raw - offset;
  }
}

/// Owns the lifetime and accessibility policy of a control's paint channels.
mixin _Springs<W extends StatefulWidget> on State<W> {
  final _channels = <AetherSpringController>[];
  bool reduced = false;
  AetherSpringController spring([double value = 0]) {
    final s = AetherSpringController(value: value)..reduceMotion = reduced;
    _channels.add(s);
    return s;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    reduced = AetherTheme.motionOf(context).reduceMotion;
    for (final s in _channels) {
      s.reduceMotion = reduced;
    }
  }

  @override
  void dispose() {
    for (final s in _channels) {
      s.dispose();
    }
    super.dispose();
  }
}

class _Paint extends CustomPainter {
  _Paint(List<Listenable> channels, this.draw, {required this.key})
    : super(repaint: Listenable.merge(channels));
  final void Function(Canvas, Size) draw;
  final Object key;
  @override
  void paint(Canvas canvas, Size size) => draw(canvas, size);
  @override
  bool shouldRepaint(_Paint old) => old.key != key;
  @override
  bool? hitTest(Offset position) => false;
}

void _shadow(Canvas canvas, RRect box, List<BoxShadow> layers) {
  for (final shadow in layers) {
    canvas.drawRRect(
      box.shift(shadow.offset).inflate(shadow.spreadRadius),
      shadow.toPaint(),
    );
  }
}

void _stroke(Canvas canvas, RRect box, Color color, double width) {
  canvas.drawRRect(
    box.deflate(width / 2),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = color,
  );
}

class _Busy extends StatelessWidget {
  const _Busy(this.size, this.color);
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: _Loop(
      period: 1350,
      builder: (clock) => RotationTransition(
        turns: clock,
        child: CircularProgressIndicator(
          strokeWidth: 1.5,
          color: color,
          value: .7,
        ),
      ),
    ),
  );
}

/// Only input transitions rebuild the subtree. Spring samples go directly to paint.
class _Action extends StatefulWidget {
  const _Action({
    required this.activate,
    required this.builder,
    this.shapeHit = false,
    this.excludeFromSemantics = false,
    this.onDelete,
    this.focusNode,
    this.canRequestFocus = true,
    this.haptic = AetherHapticStyle.light,
    this.dragStart,
    this.dragUpdate,
    this.dragEnd,
    this.dragCancel,
  });
  final VoidCallback? activate, onDelete, dragCancel;
  final GestureDragStartCallback? dragStart;
  final GestureDragUpdateCallback? dragUpdate;
  final GestureDragEndCallback? dragEnd;
  final bool shapeHit, excludeFromSemantics, canRequestFocus;
  final FocusNode? focusNode;
  final AetherHapticStyle haptic;
  final Widget Function(bool hover, bool pressed, bool focused) builder;
  @override
  State<_Action> createState() => _ActionState();
}

class _ActionState extends State<_Action> {
  bool _hover = false, _pressed = false, _focus = false;
  bool _externalCanRequestFocus = true;
  bool? _lastWrittenCanRequestFocus;
  final _owned = FocusNode();
  FocusNode get node => widget.focusNode ?? _owned;
  void _press(bool down) {
    if (_pressed != down) setState(() => _pressed = down);
  }

  void _invoke() {
    if (widget.activate != null) {
      _feedback(widget.haptic);
      widget.activate!();
    }
  }

  @override
  void initState() {
    super.initState();
    _externalCanRequestFocus = widget.focusNode?.canRequestFocus ?? true;
  }

  @override
  void didUpdateWidget(_Action oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusNode != oldWidget.focusNode) {
      _externalCanRequestFocus = widget.focusNode?.canRequestFocus ?? true;
      _lastWrittenCanRequestFocus = null;
    }
  }

  @override
  void dispose() {
    _owned.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.activate != null;
    final suppressed = AetherTheme.modalityOf(context).hoverSuppressed;
    if (suppressed) _hover = false;
    if (!enabled) _pressed = false;
    if (widget.focusNode != null &&
        _lastWrittenCanRequestFocus != null &&
        widget.focusNode!.canRequestFocus != _lastWrittenCanRequestFocus) {
      _externalCanRequestFocus = widget.focusNode!.canRequestFocus;
    }
    final allowFocus =
        widget.canRequestFocus &&
        _externalCanRequestFocus &&
        (enabled || widget.onDelete != null);
    _lastWrittenCanRequestFocus = allowFocus;
    final behavior = widget.shapeHit
        ? HitTestBehavior.deferToChild
        : HitTestBehavior.opaque;
    return Focus(
      focusNode: node,
      canRequestFocus: allowFocus,
      onFocusChange: (v) {
        if (mounted) {
          setState(() {
            _focus = v;
            if (!v) _pressed = false;
          });
        }
      },
      onKeyEvent: (node, event) {
        if (!node.hasPrimaryFocus) return KeyEventResult.ignored;
        final key = event.logicalKey;
        if (widget.onDelete != null &&
            (key == LogicalKeyboardKey.delete ||
                key == LogicalKeyboardKey.backspace)) {
          if (event is KeyDownEvent) {
            _feedback();
            widget.onDelete!();
          }
          return KeyEventResult.handled;
        }
        if (!enabled) return KeyEventResult.ignored;
        if (key != LogicalKeyboardKey.enter &&
            key != LogicalKeyboardKey.space &&
            key != LogicalKeyboardKey.numpadEnter) {
          return KeyEventResult.ignored;
        }
        if (event is KeyDownEvent) _press(true);
        if (event is KeyUpEvent && _pressed) {
          _press(false);
          _invoke();
        }
        return KeyEventResult.handled;
      },
      child: MouseRegion(
        hitTestBehavior: behavior,
        cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) {
          if (!suppressed) setState(() => _hover = true);
        },
        onHover: (_) {
          if (!suppressed && !_hover) setState(() => _hover = true);
        },
        onExit: (_) => setState(() => _hover = false),
        child: Listener(
          behavior: behavior,
          onPointerDown: enabled
              ? (e) {
                  if (e.buttons == kPrimaryButton) {
                    if (allowFocus) node.requestFocus();
                    _press(true);
                  }
                }
              : null,
          onPointerUp: (_) => _press(false),
          onPointerCancel: (_) => _press(false),
          child: GestureDetector(
            excludeFromSemantics: widget.excludeFromSemantics,
            behavior: behavior,
            onTap: enabled ? _invoke : null,
            onTapCancel: widget.dragStart == null ? () => _press(false) : null,
            dragStartBehavior: DragStartBehavior.down,
            onHorizontalDragStart: enabled ? widget.dragStart : null,
            onHorizontalDragUpdate: enabled ? widget.dragUpdate : null,
            onHorizontalDragEnd: enabled ? widget.dragEnd : null,
            onHorizontalDragCancel: enabled ? widget.dragCancel : null,
            child: widget.builder(enabled && _hover, _pressed, _focus),
          ),
        ),
      ),
    );
  }
}

int _direction(LogicalKeyboardKey key) {
  if (key == LogicalKeyboardKey.arrowLeft ||
      key == LogicalKeyboardKey.arrowDown) {
    return -1;
  }
  if (key == LogicalKeyboardKey.arrowRight ||
      key == LogicalKeyboardKey.arrowUp) {
    return 1;
  }
  return 0;
}
