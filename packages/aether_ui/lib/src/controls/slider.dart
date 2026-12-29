part of 'controls.dart';

class AetherSlider extends StatefulWidget {
  const AetherSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = 0,
    this.max = 1,
    this.divisions,
    this.snapIntervals,
    this.snapStrength = .68,
    this.bipolar = false,
    this.defaultValue,
    this.showTicks = false,
    this.showValueBubble = true,
    this.alwaysShowBubble = false,
    this.prefix = '',
    this.suffix = '',
    this.decimals = 0,
    this.size = AetherControlSize.standard,
    this.tone = AetherTone.primary,
    this.focusNode,
    this.semanticLabel,
    this.showValueLabel = false,
    this.valueLabelWidth,
    this.tapValueToReset = true,
  }) : assert(max > min),
       assert(divisions == null || divisions > 0),
       assert(snapIntervals == null || snapIntervals > 0),
       assert(snapStrength >= 0 && snapStrength <= 1),
       assert(decimals >= 0 && decimals <= 20);
  final double value, min, max;
  final ValueChanged<double>? onChanged;
  final int? divisions;

  /// Optional magnetic stops for pointer input only. Keyboard and semantic
  /// increments retain the full precision of [divisions].
  final int? snapIntervals;
  final double snapStrength;
  final double? defaultValue, valueLabelWidth;
  final bool bipolar,
      showTicks,
      showValueBubble,
      alwaysShowBubble,
      showValueLabel,
      tapValueToReset;
  final String prefix, suffix;
  final String? semanticLabel;
  final int decimals;
  final AetherControlSize size;
  final AetherTone tone;
  final FocusNode? focusNode;
  @override
  State<AetherSlider> createState() => _SliderState();
}

class _SliderState extends State<AetherSlider> with _Springs<AetherSlider> {
  final owned = FocusNode();
  final _trackKey = GlobalKey();
  bool _readoutHover = false;
  FocusNode get node => widget.focusNode ?? owned;
  double get _trackWidth =>
      (_trackKey.currentContext?.findRenderObject() as RenderBox?)
          ?.size
          .width ??
      context.size!.width;
  bool get enabled => widget.onChanged != null;
  double get range => widget.max - widget.min;
  double get thumb => 14.0 + widget.size.index * 4;
  double get ratio => ((widget.value - widget.min) / range).clamp(0, 1);
  double get step => range / (widget.divisions ?? 50);
  late final position = spring(ratio),
      press = spring(),
      bubble = spring(
        widget.alwaysShowBubble && enabled && widget.showValueBubble ? 1 : 0,
      );
  final _haloOpacity = AetherTimedScalar(0);
  final _focusOpacity = AetherTimedScalar(0);
  bool _visualPrimed = false;
  bool down = false, hover = false, focused = false;
  Duration? lastTap;
  Offset? lastPoint;
  int? pointer;
  double? lastSent;
  final detent = _MovingDetent();
  late final stretchX = spring(), stretchY = spring();
  double startY = 0;
  static final _trackMotion = (
    enter: AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: 9200,
      dampingRatio: .78,
    ),
    exit: AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: 840,
      dampingRatio: .5,
    ),
  );
  Duration stamp = Duration.zero;
  String _format(double v) =>
      '${widget.prefix}${v.toStringAsFixed(widget.decimals)}${widget.suffix}';
  void _change(double v) {
    final n = widget.divisions;
    final value =
        (n == null ? v : widget.min + ((v - widget.min) / step).round() * step)
            .clamp(widget.min, widget.max);
    // A movement and its release can arrive before the parent rebuilds.
    if (!enabled || value == (lastSent ?? widget.value)) return;
    if (pointer != null && widget.snapIntervals != null) lastSent = value;
    if (value == widget.min || value == widget.max) {
      _feedback(AetherHapticStyle.impact);
    } else if (n != null) {
      _feedback();
    }
    widget.onChanged!(value);
  }

  void _at(double x) {
    final raw = ((x - thumb / 2) / math.max(1, _trackWidth - thumb)).clamp(
      0.0,
      1.0,
    );
    final stops = widget.snapIntervals;
    if (stops == null) {
      _change(widget.min + range * raw);
      return;
    }
    final moving = detent.track(
      raw * stops,
      widget.snapStrength,
      stops,
      (stop) => _change(widget.min + range * stop / stops),
    );
    _change(widget.min + range * moving / stops);
  }

  void _move(PointerMoveEvent e) {
    if (pointer != e.pointer || e.kind != PointerDeviceKind.mouse) return;
    final x = e.localPosition.dx;
    if (!reduced) {
      double bend(double d) => d / (1 + d.abs() / 16);
      stretchX.drive(
        _trackMotion,
        true,
        bend(
          x - x.clamp(thumb / 2, math.max(thumb / 2, _trackWidth - thumb / 2)),
        ),
      );
      stretchY.drive(_trackMotion, true, bend(e.localPosition.dy - startY));
    }
    _at(x);
  }

  void _down(PointerDownEvent e) {
    if (e.buttons != kPrimaryButton || pointer != null) return;
    pointer = e.pointer;
    startY = e.localPosition.dy;
    detent.reset();
    stamp = e.timeStamp;
    node.requestFocus();
    setState(() => down = true);
    _at(e.localPosition.dx);
  }

  void _up(PointerEvent e) {
    if (pointer != e.pointer) return;
    final stops = widget.snapIntervals;
    final held = detent.captured;
    detent.reset();
    if (stops != null) {
      stretchX.drive(_trackMotion, false);
      stretchY.drive(_trackMotion, false);
      if (held != null && e is PointerUpEvent) {
        _change(widget.min + range * held / stops);
      }
    }
    lastSent = null;
    pointer = null;
    setState(() => down = false);
  }

  void _tap(TapUpDetails d) {
    if (lastTap != null &&
        widget.defaultValue != null &&
        stamp - lastTap! <= kDoubleTapTimeout &&
        (d.localPosition - lastPoint!).distance < kDoubleTapSlop) {
      _change(widget.defaultValue!);
      lastTap = null;
    } else {
      lastTap = stamp;
      lastPoint = d.localPosition;
    }
  }

  KeyEventResult _key(FocusNode node, KeyEvent e) {
    if (!enabled || e is KeyUpEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.home) {
      _change(widget.min);
    } else if (k == LogicalKeyboardKey.end) {
      _change(widget.max);
    } else if (_direction(k) != 0) {
      _change(widget.value + step * _direction(k));
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  void didUpdateWidget(AetherSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.snapIntervals != widget.snapIntervals ||
        oldWidget.snapStrength != widget.snapStrength ||
        !enabled) {
      detent.reset();
      if (oldWidget.snapIntervals != null) {
        stretchX.snapTo(0);
        stretchY.snapTo(0);
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _haloOpacity.reduceMotion = reduced;
    _focusOpacity.reduceMotion = reduced;
  }

  @override
  void dispose() {
    detent.reset();
    _haloOpacity.dispose();
    _focusOpacity.dispose();
    owned.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: AetherTheme.inputOf(context).keyboardHighlight,
    builder: (context, keyboard, _) =>
        _buildSlider(context, keyboard && focused && enabled),
  );
  Widget _buildSlider(BuildContext context, bool visualFocus) {
    final w = widget,
        c = AetherTheme.colorsOf(context),
        m = AetherTheme.metricsOf(context),
        shapes = AetherTheme.shapesOf(context);
    final ink = w.tone.resolve(c),
        accent = enabled ? ink.base : c.outlineVariant;
    final focusColor = w.tone == AetherTone.neutral ? c.primary : accent;
    final shadow = AetherTheme.elevationOf(context)
        .shadows(enabled ? (down ? 3 : 1) : 0, color: c.shadow);
    final bubbleShadow = AetherTheme.elevationOf(context)
        .shadows(2, color: c.shadow);
    final suppressed = AetherTheme.modalityOf(context).hoverSuppressed;
    if (suppressed) hover = false;
    if (!enabled) {
      down = false;
      pointer = null;
      lastSent = null;
    }
    position.drive(
      w.snapIntervals != null
          ? _trackMotion
          : w.divisions == null
          ? AetherMotionTokens.sliderContinuous
          : AetherMotionTokens.sliderDiscrete,
      down,
      ratio,
    );
    press.drive(AetherMotionTokens.sliderBloom, down);
    bubble.drive(
      AetherMotionTokens.sliderBubble,
      enabled &&
          w.showValueBubble &&
          (down || visualFocus || w.alwaysShowBubble),
    );
    final haloTarget = enabled && (down || hover) ? (down ? .12 : .08) : 0.0;
    final focusTarget = visualFocus ? 1.0 : 0.0;
    if (!_visualPrimed) {
      _visualPrimed = true;
      _haloOpacity.snapTo(haloTarget);
      _focusOpacity.snapTo(focusTarget);
    } else {
      _haloOpacity.animateTo(
        haloTarget,
        duration: Duration(milliseconds: down ? 60 : 120),
      );
      _focusOpacity.animateTo(
        focusTarget,
        duration: const Duration(milliseconds: 120),
      );
    }
    final label = _format(w.value);
    final style = AetherTheme.typographyOf(context)
        .style(AetherTypeRole.labelSmall, tabularNumbers: true)
        .copyWith(color: c.inverseOnSurface);
    final tickIntervals = w.snapIntervals ?? w.divisions;
    final count = w.showTicks && tickIntervals != null
        ? math.min(25, tickIntervals + 1)
        : 0;
    final direction = Directionality.of(context);
    final lab = enabled ? AetherSurfaceLab.maybeOf(context) : null;
    final fill = !enabled
        ? c.surfaceContainerLow
        : c.scheme.brightness == Brightness.dark
        ? c.onSurface
        : c.surfaceContainerLowest;
    final sliderControl = Semantics(
      slider: true,
      label: w.semanticLabel,
      enabled: enabled,
      value: label,
      increasedValue: _format(math.min(w.max, w.value + step)),
      decreasedValue: _format(math.max(w.min, w.value - step)),
      onIncrease: enabled ? () => _change(w.value + step) : null,
      onDecrease: enabled ? () => _change(w.value - step) : null,
      child: Focus(
        focusNode: node,
        canRequestFocus: enabled,
        onKeyEvent: _key,
        onFocusChange: (v) {
          if (mounted) setState(() => focused = v);
        },
        child: MouseRegion(
          cursor: enabled
              ? (down ? SystemMouseCursors.grabbing : SystemMouseCursors.click)
              : MouseCursor.defer,
          onEnter: (_) {
            if (!suppressed) setState(() => hover = true);
          },
          onHover: (_) {
            if (!suppressed && !hover) setState(() => hover = true);
          },
          onExit: (_) => setState(() => hover = false),
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: enabled ? _down : null,
            onPointerMove: enabled && w.snapIntervals != null ? _move : null,
            onPointerUp: _up,
            onPointerCancel: _up,
            onPointerSignal: (e) {
              if (e is PointerScrollEvent && focused && enabled) {
                final delta = e.scrollDelta.dy != 0
                    ? e.scrollDelta.dy
                    : e.scrollDelta.dx;
                if (delta == 0) return;
                GestureBinding.instance.pointerSignalResolver.register(
                  e,
                  (_) => _change(w.value - step * delta.sign),
                );
              }
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTapUp: enabled ? _tap : null,
              onTapCancel: () {
                lastTap = null;
              },
              dragStartBehavior: DragStartBehavior.down,
              onHorizontalDragUpdate: enabled
                  ? (d) {
                      if (w.snapIntervals == null ||
                          d.kind != PointerDeviceKind.mouse) {
                        _at(d.localPosition.dx);
                      }
                    }
                  : null,
              child: RepaintBoundary(
                key: _trackKey,
                child: CustomPaint(
                  size: Size(200, math.max(m.smallControlHeight, thumb + 6)),
                  painter: _Paint(
                    [
                      position,
                      press,
                      bubble,
                      _haloOpacity,
                      _focusOpacity,
                      ?lab?.pageLight?.scroll,
                      if (w.snapIntervals != null) ...[stretchX, stretchY],
                    ],
                    key: (
                      thumb,
                      w.size,
                      w.bipolar,
                      enabled,
                      c.surfaceContainerHighest,
                      c.surfaceContainer,
                      c.outline,
                      c.outlineVariant,
                      c.onSurfaceVariant,
                      c.inverseSurface,
                      c.shadow,
                      c.scheme.brightness,
                      lab,
                      accent,
                      count,
                      ink.onBase,
                      reduced,
                      down,
                      hover,
                      w.snapIntervals != null,
                      fill,
                      shapes.focusRingGap,
                      shapes.focusRingWidth,
                      shapes.sm,
                      focusColor,
                      label,
                      style,
                      direction,
                    ),
                    (canvas, size) {
                      final y = size.height / 2,
                          width = math.max(0.0, size.width - thumb),
                          h = 4 + w.size.index + press.value * 1.5;
                      final t = position.value.clamp(0.0, 1.0),
                          origin = w.bipolar ? .5 : 0.0;
                      final x = thumb / 2 + width * t;
                      final start = thumb / 2 + width * math.min(origin, t),
                          end = thumb / 2 + width * math.max(origin, t);
                      RRect track(Rect rect, Color color) {
                        final rrect = RRect.fromRectAndRadius(
                          rect,
                          Radius.circular(h / 2),
                        );
                        canvas.drawRRect(rrect, Paint()..color = color);
                        return rrect;
                      }

                      final baseTrack = track(
                        Rect.fromLTWH(thumb / 2, y - h / 2, width, h),
                        enabled
                            ? c.surfaceContainerHighest
                            : c.surfaceContainer,
                      );
                      if (lab != null && lab.beveled) {
                        lab.rim(
                          canvas,
                          Path()..addRRect(baseTrack),
                          inset: true,
                          anchor: context,
                        );
                      }
                      if (end > start) {
                        track(
                          Rect.fromLTWH(start, y - h / 2, end - start, h),
                          accent,
                        );
                      }
                      if (w.bipolar && width > 12) {
                        track(
                          Rect.fromCenter(
                            center: Offset(size.width / 2, y),
                            width: 2,
                            height: h + 4,
                          ),
                          enabled ? c.outline : c.outlineVariant,
                        );
                      }
                      for (var i = 0; i < count; i++) {
                        final tx = thumb / 2 + i / (count - 1) * width;
                        final tickColor = tx >= start && tx <= end
                            ? ink.onBase
                            : c.onSurfaceVariant;
                        canvas.drawCircle(
                          Offset(tx, y),
                          1.5,
                          Paint()
                            ..color = tickColor.withValues(
                              alpha: tickColor.a * (enabled ? .72 : .35),
                            ),
                        );
                      }
                      final v = reduced
                          ? 0.0
                          : math.min(1.0, position.velocity.abs() / 16);
                      final scale = enabled
                          ? 1 + .22 * press.value + (!down && hover ? .10 : 0)
                          : 1.0;
                      canvas.save();
                      canvas.translate(
                        x + (w.snapIntervals == null ? 0 : stretchX.value),
                        y + (w.snapIntervals == null ? 0 : stretchY.value),
                      );
                      final haloAlpha = _haloOpacity.value;
                      if (enabled && haloAlpha > .001) {
                        canvas.drawCircle(
                          Offset.zero,
                          thumb / 2 + 6,
                          Paint()
                            ..color = accent.withValues(
                              alpha: accent.a * haloAlpha,
                            ),
                        );
                      }
                      canvas.scale(
                        scale * (1 + .12 * v),
                        scale * (1 - .06 * v),
                      );
                      final box = RRect.fromRectAndRadius(
                        Rect.fromCircle(center: Offset.zero, radius: thumb / 2),
                        Radius.circular(thumb / 2),
                      );
                      if (lab != null) {
                        final thumbPath = Path()..addRRect(box);
                        lab.cast(
                          canvas,
                          thumbPath,
                          fill: fill,
                          anchor: context,
                          origin: Offset(x, y),
                          travel: press.value,
                          motion: Offset(
                            position.velocity.clamp(-16.0, 16.0) * .35,
                            0,
                          ),
                        );
                        canvas.drawRRect(box, Paint()..color = fill);
                        lab.rim(
                          canvas,
                          thumbPath,
                          travel: press.value,
                          anchor: context,
                          origin: Offset(x, y),
                        );
                      } else {
                        _shadow(canvas, box, shadow);
                        canvas.drawRRect(box, Paint()..color = fill);
                      }
                      _stroke(canvas, box, accent, down ? 2.5 : 2);
                      final focusAlpha = _focusOpacity.value;
                      if (focusAlpha > .001) {
                        _stroke(
                          canvas,
                          box.inflate(
                            shapes.focusRingGap + shapes.focusRingWidth,
                          ),
                          focusColor.withValues(
                            alpha: focusColor.a * focusAlpha,
                          ),
                          shapes.focusRingWidth,
                        );
                      }
                      canvas.restore();
                      final b = bubble.value;
                      if (b <= .01) return;
                      final text = TextPainter(
                        text: TextSpan(text: label, style: style),
                        textDirection: direction,
                      )..layout();
                      final bw = math.max(30.0, text.width + 14),
                          bh = math.max(22.0, text.height + 6);
                      final bubbleRect = RRect.fromRectAndRadius(
                        Rect.fromLTWH(-bw / 2, -bh, bw, bh),
                        Radius.circular(shapes.sm),
                      );
                      canvas.save();
                      canvas.translate(x, y - thumb / 2 - 10 + (1 - b) * 6);
                      canvas.scale(.82 + b * .18);
                      canvas.saveLayer(
                        Rect.fromLTWH(-bw / 2 - 16, -bh - 16, bw + 32, bh + 32),
                        Paint()
                          ..color = Colors.white.withValues(
                            alpha: b.clamp(0, 1),
                          ),
                      );
                      _shadow(canvas, bubbleRect, bubbleShadow);
                      final paint = Paint()..color = c.inverseSurface;
                      canvas.drawPath(
                        Path()
                          ..moveTo(-5, -1)
                          ..lineTo(5, -1)
                          ..lineTo(0, 4)
                          ..close(),
                        paint,
                      );
                      canvas.drawRRect(bubbleRect, paint);
                      text.paint(
                        canvas,
                        Offset(-text.width / 2, -(bh + text.height) / 2),
                      );
                      text.dispose();
                      canvas.restore();
                      canvas.restore();
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (!w.showValueLabel) return sliderControl;
    final canReset = enabled && w.defaultValue != null && w.tapValueToReset;
    final isModified = w.defaultValue != null && w.value != w.defaultValue;
    final readoutStyle = AetherTheme.typographyOf(context)
        .style(AetherTypeRole.bodySmall, tabularNumbers: true)
        .copyWith(
          color: !enabled
              ? c.outline
              : canReset && isModified
              ? ink.base
              : c.onSurfaceVariant,
        );
    Widget readout = SizedBox(
      width: w.valueLabelWidth ?? 44,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Text(
          label,
          textAlign: TextAlign.right,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          style: readoutStyle,
        ),
      ),
    );
    if (canReset) {
      readout = Semantics(
        button: true,
        label: 'Reset to ${_format(w.defaultValue!)}',
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _readoutHover = true),
          onExit: (_) => setState(() => _readoutHover = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: () => _change(w.defaultValue!),
            onDoubleTap: () => _change(w.defaultValue!),
            child: AetherStateLayer(
              hovered: _readoutHover,
              color: ink.base,
              borderRadius: BorderRadius.circular(6),
              child: readout,
            ),
          ),
        ),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.max,
      crossAxisAlignment: CrossAxisAlignment.center,
      spacing: 8,
      children: [
        Expanded(child: sliderControl),
        readout,
      ],
    );
  }
}
