import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../surface_lab.dart';
import '../controls/controls.dart';
import '../core/icon.dart';
import '../core/motion_effects.dart';
import '../core/state_layer.dart';
import '../foundation/icons.dart';
import '../motion/controller.dart';
import '../motion/spring_spec.dart';
import '../theme/theme.dart';
import '../tokens/typography.dart';

/// A pending sequence is separate from the committed value until finish().
class AetherKeySequenceCapture extends ChangeNotifier {
  AetherKeySequenceCapture({
    this.maxChordLength = 1,
    List<String> initialValue = const [],
  }) : assert(maxChordLength >= 1 && maxChordLength <= 4),
       _value = List.unmodifiable(initialValue);
  final int maxChordLength;
  List<String> _value;
  List<String> get value => _value;
  final _pending = <String>[];
  List<String> get displayed => recording ? List.unmodifiable(_pending) : value;
  bool _recording = false;
  bool get recording => _recording;
  Timer? _timer;
  void start() {
    _timer?.cancel();
    _pending.clear();
    _recording = true;
    notifyListeners();
  }

  void cancel() {
    _timer?.cancel();
    _pending.clear();
    _recording = false;
    notifyListeners();
  }

  void finish() {
    if (_pending.isNotEmpty) _value = List.unmodifiable(_pending);
    cancel();
  }

  void clear() {
    setSequence(const []);
  }

  void setSequence(List<String> chords) {
    if (chords.length > maxChordLength) throw ArgumentError.value(chords);
    _value = List.unmodifiable(chords);
    cancel();
  }

  KeyEventResult handle(KeyEvent event) {
    final key = event.logicalKey;
    if (event is! KeyDownEvent) {
      return recording ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    if (!recording) {
      if (key == LogicalKeyboardKey.backspace) {
        clear();
      } else if (key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.space) {
        start();
      } else {
        return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      cancel();
      return KeyEventResult.handled;
    }
    if (const [
          LogicalKeyboardKey.controlLeft,
          LogicalKeyboardKey.controlRight,
          LogicalKeyboardKey.shiftLeft,
          LogicalKeyboardKey.shiftRight,
          LogicalKeyboardKey.altLeft,
          LogicalKeyboardKey.altRight,
          LogicalKeyboardKey.metaLeft,
          LogicalKeyboardKey.metaRight,
        ].contains(key) ||
        key.keyLabel.isEmpty) {
      return KeyEventResult.handled;
    }
    final kb = HardwareKeyboard.instance;
    _pending.add(
      [
        if (kb.isControlPressed) 'Ctrl',
        if (kb.isShiftPressed) 'Shift',
        if (kb.isAltPressed) 'Alt',
        if (kb.isMetaPressed) 'Meta',
        key.keyLabel == '+' ? 'Plus' : key.keyLabel,
      ].join('+'),
    );
    _timer?.cancel();
    if (_pending.length == maxChordLength) {
      finish();
    } else {
      _timer = Timer(const Duration(milliseconds: 1200), finish);
      notifyListeners();
    }
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

class AetherKeySequenceInput extends StatefulWidget {
  const AetherKeySequenceInput({
    super.key,
    this.initialValue = const [],
    this.maxChordLength = 1,
    this.onChanged,
    this.conflictChecker,
    this.invalid = false,
    this.clearable = true,
    this.enabled = true,
  }) : assert(maxChordLength >= 1 && maxChordLength <= 4);
  final List<String> initialValue;
  final int maxChordLength;
  final ValueChanged<List<String>>? onChanged;

  /// Return a warning message for a conflicting shortcut, otherwise null.
  final String? Function(List<String>)? conflictChecker;
  final bool invalid, clearable, enabled;
  @override
  AetherKeySequenceInputState createState() => AetherKeySequenceInputState();
}

class AetherKeySequenceInputState extends State<AetherKeySequenceInput>
    with SingleTickerProviderStateMixin {
  final _focus = FocusNode();
  final _shake = AetherShakeController(style: AetherShakeStyle.standard);
  final _focusExpand = AetherSpringController(
    spec: AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: 560,
      dampingRatio: 0.52,
    ),
  );
  final _clearSpring = AetherSpringController(
    spec: AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: 900,
      dampingRatio: 0.56,
    ),
  );
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 680),
  );
  AetherTimedColor? _bgColor, _borderColor;
  late AetherKeySequenceCapture _capture;
  late List<String> _last;
  String? _warning;
  bool _hovered = false, _clearHovered = false, _clearPressed = false;
  bool _wasFocused = false, _clearInit = false, _reduced = false;
  void _init(List<String> initial) {
    _capture = AetherKeySequenceCapture(
      initialValue: initial,
      maxChordLength: widget.maxChordLength,
    )..addListener(_change);
    _last = _capture.value;
    _warning = widget.conflictChecker?.call(_last);
  }

  double _readPulsePhase() => _pulsePhase;

  @override
  void initState() {
    super.initState();
    _init(widget.initialValue);
  }

  @override
  void didUpdateWidget(AetherKeySequenceInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.maxChordLength != widget.maxChordLength) {
      _capture.dispose();
      _init(_last.take(widget.maxChordLength).toList());
    } else if (oldWidget.conflictChecker != widget.conflictChecker) {
      _warning = widget.conflictChecker?.call(_last);
    }
    _syncAnimations();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = AetherTheme.motionOf(context).reduceMotion;
    _shake.reduceMotion = _reduced;
    _focusExpand.reduceMotion = _reduced;
    _clearSpring.reduceMotion = _reduced;
    _bgColor?.reduceMotion = _reduced;
    _borderColor?.reduceMotion = _reduced;
    _syncAnimations();
  }

  void _syncAnimations() {
    final recording = _capture.recording;
    final focused = widget.enabled && (_focus.hasFocus || recording);
    final showClear =
        widget.clearable &&
        widget.enabled &&
        !recording &&
        _capture.value.isNotEmpty;
    _focusExpand.updateSpec(
      AetherSpringSpec.withStiffnessAndDampingRatio(
        stiffness: focused ? 520 : 560,
        dampingRatio: focused ? 0.42 : 0.52,
      ),
    );
    _focusExpand.animateTo(focused ? 1.0 : 0.0);
    if (focused && !_wasFocused && !_reduced && _focusExpand.velocity < 12) {
      _focusExpand.kick(12 - _focusExpand.velocity);
    }
    _wasFocused = focused;
    if (!_clearInit) {
      _clearInit = true;
      _clearSpring.snapTo(showClear ? 1.0 : 0.0);
    } else {
      _clearSpring.animateTo(showClear ? 1.0 : 0.0);
    }
    if (recording && !_reduced) {
      if (!_pulse.isAnimating) {
        unawaited(_pulse.repeat(reverse: true));
      }
    } else {
      _pulse
        ..stop()
        ..value = 0.0;
    }
  }

  double get _pulsePhase => _capture.recording && !_reduced
      ? 1.0 - 0.65 * Curves.easeInOutSine.transform(_pulse.value)
      : 1.0;

  @override
  void dispose() {
    _capture.dispose();
    _focus.dispose();
    _shake.dispose();
    _focusExpand.dispose();
    _clearSpring.dispose();
    _pulse.dispose();
    _bgColor?.dispose();
    _borderColor?.dispose();
    super.dispose();
  }

  /// Triggers the 250 ms 5-segment left-first rejection shake.
  void shake() => _shake.trigger();
  void setSequence(List<String> chords) => _capture.setSequence(chords);
  void _change() {
    setState(() {});
    _syncAnimations();
    if (_last != _capture.value) {
      _last = _capture.value;
      _warning = widget.conflictChecker?.call(_last);
      if (_warning != null || widget.invalid) shake();
      widget.onChanged?.call(_last);
    }
  }

  void _record() {
    if (!widget.enabled) return;
    _focus.requestFocus();
    _capture.start();
  }

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final dark = c.scheme.brightness == Brightness.dark;
    final line = AetherTheme.layoutOf(context).hairline;
    final lab = AetherSurfaceLab.maybeOf(context);
    final recording = _capture.recording;
    final focused = widget.enabled && (_focus.hasFocus || recording);
    final issue = recording ? null : _warning;
    final showClear =
        widget.clearable &&
        widget.enabled &&
        !recording &&
        _capture.value.isNotEmpty;
    final targetBg = !widget.enabled
        ? c.surfaceContainer
        : (dark ? c.surfaceContainerLow : c.surfaceContainerLowest);
    final targetBorder = widget.invalid
        ? c.semantic.danger.base
        : issue != null
        ? c.semantic.warning.base
        : !widget.enabled
        ? c.outlineVariant
        : focused
        ? c.primary
        : _hovered
        ? c.outline
        : c.outlineVariant;
    final haloAccent = widget.invalid
        ? c.semantic.danger.base
        : issue != null
        ? c.semantic.warning.base
        : c.primary;
    final bgColor = _bgColor ??= AetherTimedColor(targetBg);
    final borderColor = _borderColor ??= AetherTimedColor(targetBorder);
    bgColor
      ..reduceMotion = _reduced
      ..animateTo(
        targetBg,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
      );
    borderColor
      ..reduceMotion = _reduced
      ..animateTo(
        targetBorder,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutCubic,
      );
    _syncAnimations();
    final radiusBase = AetherTheme.shapesOf(context).sm;
    return Focus(
      focusNode: _focus,
      canRequestFocus: widget.enabled,
      onFocusChange: (v) {
        if (!v && _capture.recording) {
          _capture.cancel();
        } else {
          setState(() {});
          _syncAnimations();
        }
      },
      onKeyEvent: (_, event) =>
          widget.enabled ? _capture.handle(event) : KeyEventResult.ignored,
      child: Semantics(
        button: true,
        enabled: widget.enabled,
        label: 'Record shortcut',
        child: MouseRegion(
          cursor: widget.enabled ? SystemMouseCursors.click : MouseCursor.defer,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) {
            if (_hovered) setState(() => _hovered = false);
          },
          child: GestureDetector(
            onTap: widget.enabled ? _record : null,
            child: ListenableBuilder(
              listenable: _shake,
              builder: (_, child) => Transform.translate(
                offset: Offset(_shake.value, 0),
                child: child,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CustomPaint(
                    painter: _KeySeqBgPainter(
                      listenable: Listenable.merge([
                        _focusExpand,
                        _pulse,
                        bgColor,
                        borderColor,
                      ]),
                      expand: _focusExpand,
                      bgColor: bgColor,
                      borderColor: borderColor,
                      haloAccent: haloAccent,
                      pulsePhase: _readPulsePhase,
                      recording: recording,
                      dark: dark,
                      radiusBase: radiusBase,
                      line: line,
                      lab: lab,
                      anchor: context,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          Icon(
                            AetherIcons.keyboard.outline,
                            color: !widget.enabled
                                ? c.outline
                                : widget.invalid
                                ? c.semantic.danger.base
                                : focused
                                ? c.primary
                                : c.onSurfaceVariant,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Wrap(
                              spacing: 10,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                for (final (idx, chord)
                                    in _capture.displayed.indexed)
                                  _KeyCapPop(
                                    key: ValueKey('$idx:$chord'),
                                    reduced: _reduced,
                                    child: AetherKbd(chord),
                                  ),
                                if (recording || _capture.value.isEmpty)
                                  Text(
                                    recording
                                        ? 'Press keys…'
                                        : 'Click to record',
                                    style: TextStyle(
                                      color: recording
                                          ? c.primary
                                          : c.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (recording)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: c.primaryContainer,
                                borderRadius: BorderRadius.circular(11),
                                border: Border.all(
                                  color: c.primary.withValues(alpha: 0.35),
                                  width: line,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                spacing: 5,
                                children: [
                                  ListenableBuilder(
                                    listenable: _pulse,
                                    builder: (_, _) => Opacity(
                                      opacity: _pulsePhase,
                                      child: Container(
                                        width: 6,
                                        height: 6,
                                        decoration: BoxDecoration(
                                          color: c.danger,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    ),
                                  ),
                                  Text(
                                    'Recording...',
                                    style: AetherTheme.typographyOf(context)
                                        .style(AetherTypeRole.labelSmall)
                                        .copyWith(color: c.onPrimaryContainer),
                                  ),
                                ],
                              ),
                            ),
                          if (widget.clearable)
                            ListenableBuilder(
                              listenable: _clearSpring,
                              builder: (_, child) {
                                final v = _clearSpring.value;
                                if (!showClear && v <= 0.02) {
                                  return const SizedBox.shrink();
                                }
                                return IgnorePointer(
                                  ignoring: !showClear,
                                  child: Align(
                                    widthFactor: v.clamp(0.0, 1.0),
                                    alignment: Alignment.center,
                                    child: Opacity(
                                      opacity: v.clamp(0.0, 1.0),
                                      child: Transform.scale(
                                        scale: 0.55 + 0.45 * v,
                                        child: child,
                                      ),
                                    ),
                                  ),
                                );
                              },
                              child: Semantics(
                                button: true,
                                label: 'Clear shortcut',
                                child: MouseRegion(
                                  cursor: SystemMouseCursors.click,
                                  onEnter: (_) =>
                                      setState(() => _clearHovered = true),
                                  onExit: (_) =>
                                      setState(() => _clearHovered = false),
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTapDown: (_) =>
                                        setState(() => _clearPressed = true),
                                    onTapCancel: () =>
                                        setState(() => _clearPressed = false),
                                    onTapUp: (_) =>
                                        setState(() => _clearPressed = false),
                                    onTap: () {
                                      _capture.clear();
                                      widget.onChanged?.call(_capture.value);
                                      _focus.requestFocus();
                                    },
                                    child: SizedBox.square(
                                      dimension: 22,
                                      child: AetherStateLayer(
                                        hovered: _clearHovered,
                                        pressed: _clearPressed,
                                        color: c.onSurface,
                                        borderRadius: BorderRadius.circular(11),
                                        child: Center(
                                          child: AetherIcon(
                                            AetherIcons.close,
                                            size: 14,
                                            color: c.onSurfaceVariant,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (issue != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        issue,
                        style: TextStyle(color: c.semantic.warning.base),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _KeyCapPop extends StatelessWidget {
  const _KeyCapPop({super.key, required this.reduced, required this.child});
  final bool reduced;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    if (reduced) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.84, end: 1.0),
      duration: const Duration(milliseconds: 130),
      curve: const AetherOutBackCurve(),
      child: child,
      builder: (_, scale, c) => Transform.scale(scale: scale, child: c),
    );
  }
}

class _KeySeqBgPainter extends CustomPainter {
  _KeySeqBgPainter({
    required Listenable listenable,
    required this.expand,
    required this.bgColor,
    required this.borderColor,
    required this.haloAccent,
    required this.pulsePhase,
    required this.recording,
    required this.dark,
    required this.radiusBase,
    required this.line,
    required this.lab,
    required this.anchor,
  }) : super(repaint: listenable);

  final AetherSpringController expand;
  final AetherTimedColor bgColor, borderColor;
  final Color haloAccent;
  final double Function() pulsePhase;
  final bool recording, dark;
  final double radiusBase, line;
  final AetherSurfaceLab? lab;
  final BuildContext anchor;

  @override
  void paint(Canvas canvas, Size size) {
    final spread = math.max(0.0, expand.value);
    final expandPx = 2.0 * expand.value;
    final rect = (Offset.zero & size).inflate(expandPx);
    final radius = radiusBase + math.max(0.0, expandPx) * 0.5;
    final box = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    if (spread > 0.005) {
      final pulseAlpha = recording ? (0.65 + 0.35 * pulsePhase()) : 1.0;
      final haloAlpha =
          (dark ? 0.26 : 0.18) * math.min(1.0, spread) * pulseAlpha;
      final haloRect = box.inflate(3.0 * spread);
      canvas.drawRRect(
        haloRect.deflate(2.0),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.0
          ..color = haloAccent.withValues(alpha: haloAlpha),
      );
    }
    canvas.drawRRect(box, Paint()..color = bgColor.value);
    lab?.rim(
      canvas,
      Path()..addRRect(box.deflate(line)),
      anchor: anchor,
      inset: true,
      travel: spread,
    );
    canvas.drawRRect(
      box.deflate(line / 2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = line
        ..color = borderColor.value,
    );
  }

  @override
  bool shouldRepaint(_KeySeqBgPainter old) =>
      old.expand != expand ||
      old.bgColor != bgColor ||
      old.borderColor != borderColor ||
      old.haloAccent != haloAccent ||
      old.pulsePhase != pulsePhase ||
      old.recording != recording ||
      old.dark != dark ||
      old.radiusBase != radiusBase ||
      old.line != line ||
      old.lab != lab ||
      old.anchor != anchor;
}
