part of 'controls.dart';

/// Decimal arithmetic grammar with bounded input and recursion, no eval.
class AetherNumericParser {
  AetherNumericParser._(this.source);
  final String source;
  int i = 0;
  static final _number = RegExp(r'(?:\d+(?:\.\d*)?|\.\d+)');
  static double? tryParse(String input) {
    if (input.length > 1024) return null;
    final p = AetherNumericParser._(input);
    try {
      final v = p._sum(0);
      p._skip();
      return p.i == input.length && v.isFinite ? v : null;
    } on FormatException {
      return null;
    }
  }

  static double parse(String input) =>
      tryParse(input) ??
      (throw FormatException('Invalid numeric expression', input));
  void _skip() {
    while (i < source.length && source[i].trim().isEmpty) {
      i++;
    }
  }

  bool _take(String s) {
    _skip();
    if (!source.startsWith(s, i)) return false;
    i++;
    return true;
  }

  double _sum(int depth) {
    var v = _product(depth);
    while (true) {
      if (_take('+')) {
        v += _product(depth);
      } else if (_take('-')) {
        v -= _product(depth);
      } else {
        return v;
      }
    }
  }

  double _product(int depth) {
    var v = _atom(depth);
    while (true) {
      if (_take('*')) {
        v *= _atom(depth);
      } else if (_take('/')) {
        v /= _atom(depth);
      } else {
        return v;
      }
      if (!v.isFinite) throw const FormatException();
    }
  }

  double _atom(int depth) {
    if (depth > 48) throw const FormatException();
    if (_take('-')) return -_atom(depth + 1);
    if (_take('+')) return _atom(depth + 1);
    if (_take('(')) {
      final v = _sum(depth + 1);
      if (!_take(')')) throw const FormatException();
      return v;
    }
    final m = _number.matchAsPrefix(source, i);
    if (m == null) throw const FormatException();
    i = m.end;
    final v = double.parse(m.group(0)!);
    if (!v.isFinite) throw const FormatException();
    return v;
  }
}

class AetherSpinBox extends StatefulWidget {
  const AetherSpinBox({
    super.key,
    required this.value,
    required this.onChanged,
    this.from = 0,
    this.to = 100,
    this.stepSize = 1,
    this.prefix,
    this.suffix,
    this.wrap = false,
    this.editable = true,
    this.invalid = false,
    this.pill = false,
  });
  final int value, from, to, stepSize;
  final ValueChanged<int>? onChanged;
  final String? prefix, suffix;
  final bool wrap, editable, invalid, pill;
  @override
  AetherSpinBoxState createState() => AetherSpinBoxState();
}

class AetherSpinBoxState extends State<AetherSpinBox> {
  final _inner = GlobalKey<AetherDoubleSpinBoxState>();

  /// Triggers the 250 ms horizontal rejection shake without modifying value.
  void shake() => _inner.currentState?.shake();

  @override
  Widget build(BuildContext context) => AetherDoubleSpinBox(
    key: _inner,
    value: widget.value.toDouble(),
    from: widget.from.toDouble(),
    to: widget.to.toDouble(),
    stepSize: widget.stepSize.toDouble(),
    decimals: 0,
    prefix: widget.prefix,
    suffix: widget.suffix,
    scrubbable: false,
    wrap: widget.wrap,
    editable: widget.editable,
    invalid: widget.invalid,
    pill: widget.pill,
    onChanged: widget.onChanged == null
        ? null
        : (v) => widget.onChanged!(v.round()),
  );
}

class AetherDoubleSpinBox extends StatefulWidget {
  const AetherDoubleSpinBox({
    super.key,
    required this.value,
    required this.onChanged,
    this.from = 0,
    this.to = 100,
    this.stepSize = .1,
    this.prefix,
    this.suffix,
    this.decimals = 2,
    this.scrubbable = true,
    this.editable = true,
    this.wrap = false,
    this.invalid = false,
    this.pill = false,
  }) : assert(from <= to && stepSize > 0),
       assert(decimals >= 0 && decimals <= 20);
  final double value, from, to, stepSize;
  final int decimals;
  final ValueChanged<double>? onChanged;
  final String? prefix, suffix;
  final bool scrubbable, editable, wrap, invalid, pill;
  @override
  AetherDoubleSpinBoxState createState() => AetherDoubleSpinBoxState();
}

class AetherDoubleSpinBoxState extends State<AetherDoubleSpinBox>
    with _Springs<AetherDoubleSpinBox> {
  final editor = AetherTextFieldController();
  late final node = FocusNode(onKeyEvent: key)..addListener(focus);
  late final kick = spring()..updateSpec(AetherMotionTokens.valueKick);
  late final _scrubGrab = spring();
  double pixels = 0;
  bool dirty = false;
  bool _scrubbing = false;
  late double _lastValue;
  Timer? _repeatTimer;
  bool _repeatUp = true;
  bool _repeatPrimed = false;

  /// Triggers the 250 ms horizontal rejection shake without modifying value.
  void shake() => editor.shake();

  bool get enabled => widget.onChanged != null;
  double normalize(double v) {
    final lo = widget.from;
    final hi = widget.to;
    final rounded = double.parse(v.toStringAsFixed(widget.decimals));
    if (widget.wrap && hi > lo) {
      final span = hi - lo;
      if (rounded > hi + 1e-12) {
        return lo + ((rounded - lo) % span);
      }
      if (rounded < lo - 1e-12) {
        return hi - ((lo - rounded) % span);
      }
    }
    return rounded.clamp(lo, hi);
  }

  double get current => normalize(widget.value);
  bool get _downEnabled => enabled && (widget.wrap || current > widget.from + 1e-12);
  bool get _upEnabled => enabled && (widget.wrap || current < widget.to - 1e-12);

  void show(double v) {
    dirty = false;
    final s = v.toStringAsFixed(widget.decimals);
    if (editor.text != s) {
      editor.value = TextEditingValue(
        text: s,
        selection: TextSelection.collapsed(offset: s.length),
      );
    }
  }

  void _triggerKick(bool increased) {
    if (reduced) return;
    final mag = _scrubbing ? 1.5 : 3.5;
    kick
      ..snapTo(increased ? mag : -mag)
      ..animateTo(0.0);
  }

  @override
  void initState() {
    super.initState();
    _lastValue = current;
    show(_lastValue);
  }

  @override
  void didUpdateWidget(AetherDoubleSpinBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = current;
    if (oldWidget.value != widget.value ||
        oldWidget.decimals != widget.decimals ||
        oldWidget.from != widget.from ||
        oldWidget.to != widget.to) {
      if (next != _lastValue) {
        _triggerKick(next > _lastValue);
        _lastValue = next;
      }
      show(next);
    }
    if (!enabled) _stopRepeat();
  }

  void focus() {
    if (!node.hasFocus && dirty) _commitInput(shakeOnInvalid: false);
  }

  void _commitInput({required bool shakeOnInvalid}) {
    final v = AetherNumericParser.tryParse(editor.text);
    if (v == null) {
      if (shakeOnInvalid && editor.text.trim().isNotEmpty) {
        editor.shake();
      }
      show(current);
      return;
    }
    change(v);
  }

  void _commitIfDirty() {
    if (dirty && editor.text != current.toStringAsFixed(widget.decimals)) {
      _commitInput(shakeOnInvalid: false);
    }
  }

  void change(double v) {
    final next = normalize(v);
    show(next);
    if (next != current && enabled) {
      _triggerKick(next > current);
      _lastValue = next;
      widget.onChanged!(next);
    }
  }

  double _modifierFactor() {
    if (!widget.scrubbable) return 1.0;
    final k = HardwareKeyboard.instance;
    if (k.isShiftPressed) return 10.0;
    if (k.isControlPressed) return 0.1;
    return 1.0;
  }

  void step(double steps) {
    final multiplier = _modifierFactor();
    change(
      (AetherNumericParser.tryParse(editor.text) ?? current) +
          steps * widget.stepSize * multiplier,
    );
  }

  void _startRepeat(bool up) {
    _stopRepeat();
    _repeatUp = up;
    _repeatPrimed = false;
    _commitIfDirty();
    step(up ? 1 : -1);
    _scheduleRepeat();
  }

  void _scheduleRepeat() {
    _repeatTimer = Timer(
      Duration(milliseconds: _repeatPrimed ? 75 : 420),
      () {
        if (!mounted) return;
        _repeatPrimed = true;
        if (_repeatUp ? _upEnabled : _downEnabled) {
          step(_repeatUp ? 1 : -1);
          _scheduleRepeat();
        } else {
          _stopRepeat();
        }
      },
    );
  }

  void _stopRepeat() {
    _repeatTimer?.cancel();
    _repeatTimer = null;
  }

  void _setScrubbing(bool active) {
    if (_scrubbing == active) return;
    setState(() => _scrubbing = active);
    _scrubGrab
      ..updateSpec(
        AetherSpringSpec.withStiffnessAndDampingRatio(
          stiffness: active ? 1600.0 : 950.0,
          dampingRatio: active ? 0.66 : 0.64,
        ),
      )
      ..animateTo(active ? 1.0 : 0.0);
  }

  void _beginScrub(DragStartDetails _) {
    _commitIfDirty();
    node.requestFocus();
    pixels = 0;
    _setScrubbing(true);
  }

  void _updateScrub(DragUpdateDetails d) {
    if (!enabled) return;
    pixels += d.delta.dx;
    final n = (pixels / 4.0).truncate();
    pixels -= n * 4.0;
    if (n != 0) step(n.toDouble());
  }

  void _endScrub([Object? _]) {
    pixels = 0;
    _setScrubbing(false);
  }

  KeyEventResult key(FocusNode _, KeyEvent e) {
    if (!enabled || e is KeyUpEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.escape && dirty) {
      show(current);
      return KeyEventResult.handled;
    }
    if (![
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowDown,
    ].contains(e.logicalKey)) {
      return KeyEventResult.ignored;
    }
    _commitIfDirty();
    step(_direction(e.logicalKey).toDouble());
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    _stopRepeat();
    node.dispose();
    editor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final c = AetherTheme.colorsOf(context);
    final m = AetherTheme.metricsOf(context);
    final bodyScrub = enabled && !w.editable && w.scrubbable;
    final prefixScrub = enabled && w.scrubbable;
    final prefixColor = _scrubbing
        ? c.primary
        : (enabled ? c.onSurfaceVariant : c.outline);
    final divider = SizedBox(
      width: AetherTheme.layoutOf(context).hairline,
      height: (m.controlHeight - 2) * 0.56,
      child: ColoredBox(color: c.outlineVariant),
    );
    return Listener(
      onPointerSignal: (e) {
        if (enabled && node.hasFocus && e is PointerScrollEvent) {
          final delta = e.scrollDelta.dy != 0
              ? -e.scrollDelta.dy
              : e.scrollDelta.dx;
          if (delta != 0) {
            GestureBinding.instance.pointerSignalResolver.register(
              e,
              (_) {
                _commitIfDirty();
                step(delta.sign);
              },
            );
          }
        }
      },
      child: AetherTextField(
        controller: editor,
        focusNode: node,
        enabled: enabled,
        readOnly: !w.editable,
        invalid: w.invalid,
        pill: w.pill,
        tabularFigures: true,
        valueOffset: kick,
        valueScale: _scrubGrab,
        expandOnReadOnlyFocus: true,
        centerText: true,
        onChanged: (_) => dirty = true,
        onSubmitted: (_) => _commitInput(shakeOnInvalid: true),
        prefix: w.scrubbable ? null : w.prefix,
        suffix: w.suffix,
        inputOverlay: !bodyScrub
            ? null
            : MouseRegion(
                cursor: SystemMouseCursors.resizeLeftRight,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  dragStartBehavior: DragStartBehavior.down,
                  onHorizontalDragStart: _beginScrub,
                  onHorizontalDragUpdate: _updateScrub,
                  onHorizontalDragEnd: _endScrub,
                  onHorizontalDragCancel: _endScrub,
                ),
              ),
        prefixWidget: !w.scrubbable
            ? null
            : MouseRegion(
                cursor: prefixScrub
                    ? SystemMouseCursors.resizeLeftRight
                    : MouseCursor.defer,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  dragStartBehavior: DragStartBehavior.down,
                  onHorizontalDragStart: prefixScrub ? _beginScrub : null,
                  onHorizontalDragUpdate: prefixScrub ? _updateScrub : null,
                  onHorizontalDragEnd: prefixScrub ? _endScrub : null,
                  onHorizontalDragCancel: prefixScrub ? _endScrub : null,
                  child: ListenableBuilder(
                    listenable: _scrubGrab,
                    builder: (_, child) => Transform.scale(
                      scale: 1.0 + _scrubGrab.value * 0.08,
                      child: child,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: w.prefix == null
                          ? AetherIcon(
                              AetherIcons.dragIndicator,
                              size: 16,
                              color: prefixColor,
                            )
                          : AetherText(
                              w.prefix!,
                              color: prefixColor,
                            ),
                    ),
                  ),
                ),
              ),
        suffixWidget: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            divider,
            _SpinStepButton(
              icon: AetherIcons.remove,
              semanticLabel: 'Decrease',
              enabled: _downEnabled,
              pill: w.pill,
              onPressStart: () => _startRepeat(false),
              onPressEnd: _stopRepeat,
              onSemanticTap: () => step(-1),
            ),
            divider,
            _SpinStepButton(
              icon: AetherIcons.add,
              semanticLabel: 'Increase',
              enabled: _upEnabled,
              pill: w.pill,
              onPressStart: () => _startRepeat(true),
              onPressEnd: _stopRepeat,
              onSemanticTap: () => step(1),
            ),
          ],
        ),
      ),
    );
  }
}

class _SpinStepButton extends StatefulWidget {
  const _SpinStepButton({
    required this.icon,
    required this.semanticLabel,
    required this.enabled,
    required this.pill,
    required this.onPressStart,
    required this.onPressEnd,
    required this.onSemanticTap,
  });
  final AetherIconName icon;
  final String semanticLabel;
  final bool enabled, pill;
  final VoidCallback onPressStart, onPressEnd, onSemanticTap;
  @override
  State<_SpinStepButton> createState() => _SpinStepButtonState();
}

class _SpinStepButtonState extends State<_SpinStepButton>
    with _Springs<_SpinStepButton> {
  late final _press = spring();
  bool _hovered = false, _pressed = false;

  void _setPressed(bool down) {
    final active = down && widget.enabled;
    if (_pressed == active) return;
    setState(() => _pressed = active);
    _press
      ..updateSpec(
        AetherSpringSpec.withStiffnessAndDampingRatio(
          stiffness: active ? 1600.0 : 760.0,
          dampingRatio: active ? 0.72 : 0.48,
        ),
      )
      ..animateTo(active ? 1.0 : 0.0);
  }

  @override
  void didUpdateWidget(_SpinStepButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _pressed) {
      _setPressed(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final m = AetherTheme.metricsOf(context);
    final shape = AetherTheme.shapesOf(context);
    final enabled = widget.enabled;
    final btnSize = math.max(22.0, m.smallControlHeight - 4.0);
    final radius = BorderRadius.circular(
      widget.pill ? btnSize / 2 : math.max(2.0, shape.sm - 2.0),
    );
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticLabel,
      onTap: enabled ? widget.onSemanticTap : null,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) {
          if (_hovered) setState(() => _hovered = false);
        },
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: enabled
              ? (e) {
                  if (e.buttons == kPrimaryButton) {
                    _setPressed(true);
                    widget.onPressStart();
                  }
                }
              : null,
          onPointerUp: (_) {
            if (_pressed) {
              _setPressed(false);
              widget.onPressEnd();
            }
          },
          onPointerCancel: (_) {
            if (_pressed) {
              _setPressed(false);
              widget.onPressEnd();
            }
          },
          child: SizedBox(
            width: btnSize,
            height: btnSize,
            child: AetherStateLayer(
              hovered: enabled && _hovered,
              pressed: enabled && _pressed,
              color: c.onSurface,
              borderRadius: radius,
              child: Center(
                child: ListenableBuilder(
                  listenable: _press,
                  builder: (_, child) => Transform.scale(
                    scale: 1.0 - _press.value * 0.20,
                    child: child,
                  ),
                  child: AetherIcon(
                    widget.icon,
                    size: 16,
                    color: enabled ? c.onSurface : c.outline,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
