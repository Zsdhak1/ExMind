part of 'controls.dart';

Widget _labeled(
  BuildContext context,
  Widget indicator,
  AetherControlSize size,
  String? label,
  String? description,
  bool enabled, {
  bool invalid = false,
}) {
  if (label == null && description == null) return indicator;
  final c = AetherTheme.colorsOf(context);
  return Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 8,
    crossAxisAlignment: description == null
        ? CrossAxisAlignment.center
        : CrossAxisAlignment.start,
    children: [
      indicator,
      Flexible(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 2,
          children: [
            if (label != null)
              AetherText(
                label,
                role: size.body,
                color: enabled ? c.onSurface : c.onSurfaceVariant,
              ),
            if (description != null)
              AetherText(
                description,
                role: AetherTypeRole.bodySmall,
                color: !enabled
                    ? c.outline
                    : invalid
                    ? c.danger
                    : c.onSurfaceVariant,
              ),
          ],
        ),
      ),
    ],
  );
}

class AetherCheckBox extends StatelessWidget {
  const AetherCheckBox({
    super.key,
    required this.value,
    required this.onChanged,
    this.tristate = false,
    this.label,
    this.description,
    this.size = AetherControlSize.standard,
    this.tone = AetherTone.primary,
    this.invalid = false,
    this.focusNode,
  }) : assert(tristate || value != null);
  final bool? value;
  final ValueChanged<bool?>? onChanged;
  final bool tristate, invalid;
  final String? label, description;
  final AetherControlSize size;
  final AetherTone tone;
  final FocusNode? focusNode;
  @override
  Widget build(BuildContext context) => _Choice(
    value: value,
    activate: onChanged == null
        ? null
        : () => onChanged!(
            value == true ? (tristate ? null : false) : value == false,
          ),
    label: label,
    description: description,
    size: size,
    tone: tone,
    invalid: invalid,
    focusNode: focusNode,
  );
}

/// Use a native `RadioGroup<T>` for roving focus or supply groupValue/onChanged.
class AetherRadioButton<T> extends StatefulWidget {
  const AetherRadioButton({
    super.key,
    required this.value,
    this.groupValue,
    this.onChanged,
    this.label,
    this.description,
    this.size = AetherControlSize.standard,
    this.tone = AetherTone.primary,
    this.invalid = false,
    this.enabled = true,
    this.focusNode,
  });
  final T value;
  final T? groupValue;
  final ValueChanged<T>? onChanged;
  final bool invalid, enabled;
  final String? label, description;
  final AetherControlSize size;
  final AetherTone tone;
  final FocusNode? focusNode;
  @override
  State<AetherRadioButton<T>> createState() => _RadioState<T>();
}

class _RadioState<T> extends State<AetherRadioButton<T>> with RadioClient<T> {
  final owned = FocusNode();
  @override
  FocusNode get focusNode => widget.focusNode ?? owned;
  @override
  T get radioValue => widget.value;
  @override
  bool get tristate => false;
  @override
  bool get enabled =>
      widget.enabled && (widget.onChanged != null || registry != null);
  @override
  void dispose() {
    registry = null;
    owned.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    registry = RadioGroup.maybeOf<T>(context);
    final w = widget;
    final selected =
        (registry == null ? w.groupValue : registry!.groupValue) == w.value;
    return _Choice(
      value: selected,
      radio: true,
      activate: !enabled
          ? null
          : () {
              if (!selected) {
                if (registry != null) {
                  registry!.onChanged(w.value);
                } else {
                  w.onChanged!(w.value);
                }
              }
            },
      label: w.label,
      description: w.description,
      size: w.size,
      tone: w.tone,
      invalid: w.invalid,
      focusNode: focusNode,
    );
  }
}

class _Choice extends StatefulWidget {
  const _Choice({
    required this.value,
    required this.activate,
    required this.size,
    required this.tone,
    required this.invalid,
    this.radio = false,
    this.label,
    this.description,
    this.focusNode,
  });
  final bool? value;
  final VoidCallback? activate;
  final AetherControlSize size;
  final AetherTone tone;
  final bool radio, invalid;
  final String? label, description;
  final FocusNode? focusNode;
  @override
  State<_Choice> createState() => _ChoiceState();
}

class _ChoiceState extends State<_Choice> with _Springs<_Choice> {
  late final box = spring(), glyph = spring(widget.value == false ? 0 : 1);
  final _haloOpacity = AetherTimedScalar(0);
  final _fillColor = AetherTimedColor(Colors.transparent);
  final _borderColor = AetherTimedColor(Colors.transparent);
  bool _colorsPrimed = false;
  late bool _lastMixed = widget.value == null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _haloOpacity.reduceMotion = reduced;
    _fillColor.reduceMotion = reduced;
    _borderColor.reduceMotion = reduced;
  }

  @override
  void dispose() {
    _haloOpacity.dispose();
    _fillColor.dispose();
    _borderColor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget,
        c = AetherTheme.colorsOf(context),
        active = w.value != false,
        enabled = w.activate != null;
    if (active) _lastMixed = w.value == null;
    final ink = (w.invalid ? AetherTone.danger : w.tone).resolve(c);
    final side = 16.0 + 2 * w.size.index;
    final radius = w.radio
        ? side / 2
        : w.size == AetherControlSize.small
        ? 4.0
        : 5.0;
    glyph.drive(
      w.radio ? AetherMotionTokens.radioDot : AetherMotionTokens.checkboxCheck,
      active,
    );
    return MergeSemantics(
      child: Semantics(
        enabled: enabled,
        checked: w.value == true,
        mixed: w.value == null ? true : null,
        inMutuallyExclusiveGroup: w.radio,
        child: _Action(
          activate: w.activate,
          haptic: AetherHapticStyle.selection,
          focusNode: w.focusNode,
          builder: (hover, down, focus) {
            box.drive(AetherMotionTokens.checkboxBox, down);
            final border = !enabled
                ? c.outlineVariant
                : w.invalid
                ? c.danger
                : hover || focus
                ? c.onSurface
                : c.outline;
            final fg = enabled ? ink.onBase : c.onSurfaceVariant;
            final fill = !enabled
                ? (active ? c.surfaceContainerHighest : c.surfaceContainer)
                : (active ? ink.base : c.surfaceContainerLowest);
            final haloColor = active
                ? ink.base
                : (w.invalid ? c.danger : c.onSurface);
            final haloTarget = !enabled
                ? 0.0
                : down
                ? .12
                : hover
                ? .08
                : 0.0;
            if (!_colorsPrimed) {
              _colorsPrimed = true;
              _fillColor.snapTo(fill);
              _borderColor.snapTo(border);
              _haloOpacity.snapTo(haloTarget);
            } else {
              _fillColor.animateTo(
                fill,
                duration: const Duration(milliseconds: 120),
              );
              _borderColor.animateTo(
                border,
                duration: const Duration(milliseconds: 120),
              );
              _haloOpacity.animateTo(
                haloTarget,
                duration: Duration(milliseconds: down ? 60 : 120),
              );
            }
            final lab = enabled ? AetherSurfaceLab.maybeOf(context) : null;
            final indicator = AetherFocusRing(
              focused: focus,
              invalid: w.invalid,
              borderRadius: BorderRadius.circular(radius),
              child: SizedBox.square(
                dimension: side,
                child: CustomPaint(
                  painter: _Paint(
                    [
                      box,
                      glyph,
                      _haloOpacity,
                      _fillColor,
                      _borderColor,
                      ?lab?.pageLight?.scroll,
                    ],
                    key: (side, haloColor, radius, lab, active, w.radio, fg),
                    (canvas, size) {
                      final mid = size.center(Offset.zero);
                      final haloAlpha = _haloOpacity.value;
                      if (haloAlpha > .001) {
                        canvas.drawCircle(
                          mid,
                          side / 2 + 5,
                          Paint()
                            ..color = haloColor.withValues(
                              alpha: haloColor.a * haloAlpha,
                            ),
                        );
                      }
                      canvas.save();
                      canvas.translate(mid.dx, mid.dy);
                      canvas.scale(1 - .12 * box.value);
                      final rect = RRect.fromRectAndRadius(
                        Rect.fromCenter(
                          center: Offset.zero,
                          width: side,
                          height: side,
                        ),
                        Radius.circular(radius),
                      );
                      final currentFill = _fillColor.value;
                      final currentBorder = _borderColor.value;
                      if (lab != null) {
                        final shape = Path()..addRRect(rect);
                        if (active) {
                          lab.cast(
                            canvas,
                            shape,
                            fill: currentFill,
                            height: .65,
                            travel: -box.value,
                            anchor: context,
                          );
                          canvas.drawRRect(rect, Paint()..color = currentFill);
                          lab.rim(
                            canvas,
                            shape,
                            travel: -box.value,
                            anchor: context,
                          );
                        } else {
                          canvas.drawRRect(rect, Paint()..color = currentFill);
                          lab.rim(canvas, shape, inset: true, anchor: context);
                          _stroke(canvas, rect, currentBorder, 1.5);
                        }
                      } else {
                        canvas.drawRRect(rect, Paint()..color = currentFill);
                        if (!active) _stroke(canvas, rect, currentBorder, 1.5);
                      }
                      if (w.radio) {
                        final progress = math.max(0.0, glyph.value);
                        if (progress > .005) {
                          canvas.drawCircle(
                            Offset.zero,
                            (side == 16 ? 3.0 : 4.0) * progress,
                            Paint()..color = fg,
                          );
                        }
                      }
                      canvas.restore();
                    },
                  ),
                  child: w.radio
                      ? null
                      : MotionTransform(
                          motion: box,
                          matrix: (s) => centeredMatrix(s, 1 - .12 * box.value),
                          child: ListenableBuilder(
                            listenable: glyph,
                            builder: (_, _) {
                              final progress = math.max(0.0, glyph.value);
                              final opacity = progress.clamp(0.0, 1.0);
                              if (opacity <= .005) {
                                return const SizedBox.shrink();
                              }
                              return Opacity(
                                opacity: opacity,
                                child: Transform.scale(
                                  scale: .45 + .55 * progress,
                                  child: Center(
                                    child: AetherIcon(
                                      _lastMixed
                                          ? AetherIcons.remove
                                          : AetherIcons.check,
                                      size: side - 4,
                                      color: fg,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                ),
              ),
            );
            return Padding(
              padding: const EdgeInsets.all(5),
              child: _labeled(
                context,
                indicator,
                w.size,
                w.label,
                w.description,
                enabled,
                invalid: w.invalid,
              ),
            );
          },
        ),
      ),
    );
  }
}

class AetherSwitch extends StatefulWidget {
  const AetherSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.label,
    this.description,
    this.loading = false,
    this.checkedIcon,
    this.uncheckedIcon,
    this.tone = AetherTone.primary,
    this.size = AetherControlSize.standard,
    this.focusNode,
  });
  final bool value, loading;
  final ValueChanged<bool>? onChanged;
  final String? label, description;
  final AetherTone tone;
  final AetherControlSize size;
  final AetherIconName? checkedIcon, uncheckedIcon;
  final FocusNode? focusNode;
  @override
  State<AetherSwitch> createState() => _SwitchState();
}

class _SwitchState extends State<AetherSwitch> with _Springs<AetherSwitch> {
  final detent = _MovingDetent();
  late final pos = spring(widget.value ? 1 : 0), press = spring();
  late final flexY = spring();
  final _trackColor = AetherTimedColor(Colors.transparent);
  final _trackBorderColor = AetherTimedColor(Colors.transparent);
  final _thumbFill = AetherTimedColor(Colors.transparent);
  final _trackStateOpacity = AetherTimedScalar(0);
  bool _colorsPrimed = false;
  double? grabY;
  double? drag, dragTarget;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _trackColor.reduceMotion = reduced;
    _trackBorderColor.reduceMotion = reduced;
    _thumbFill.reduceMotion = reduced;
    _trackStateOpacity.reduceMotion = reduced;
  }

  @override
  void dispose() {
    detent.reset();
    _trackColor.dispose();
    _trackBorderColor.dispose();
    _thumbFill.dispose();
    _trackStateOpacity.dispose();
    super.dispose();
  }

  void _reset() {
    detent.reset();
    dragTarget = null;
    setState(() => drag = null);
  }

  @override
  Widget build(BuildContext context) {
    final w = widget,
        c = AetherTheme.colorsOf(context),
        visuallyEnabled = w.onChanged != null,
        interactive = visuallyEnabled && !w.loading;
    final ink = (w.tone == AetherTone.neutral ? AetherTone.secondary : w.tone)
        .resolve(c);
    final width = 36.0 + 8 * w.size.index,
        h = 20.0 + 4 * w.size.index,
        base = h - 6;
    final icon = w.value ? w.checkedIcon : w.uncheckedIcon;
    final lab = visuallyEnabled ? AetherSurfaceLab.maybeOf(context) : null;
    final feel = reduced || !interactive ? null : lab?.feel;
    final follow = feel?.follow ?? AetherMotionTokens.switchThumb;
    final dark = c.scheme.brightness == Brightness.dark;
    final hairline = AetherTheme.layoutOf(context).hairline;
    if (!interactive) {
      detent.reset();
      drag = dragTarget = null;
    }
    return MergeSemantics(
      child: Semantics(
        toggled: w.value,
        enabled: interactive,
        value: w.loading ? 'Loading' : null,
        child: _Action(
          focusNode: w.focusNode,
          haptic: AetherHapticStyle.selection,
          activate: interactive ? () => w.onChanged!(!w.value) : null,
          dragStart: (_) {
            detent.reset();
            dragTarget = drag = w.value ? 1 : 0;
          },
          dragUpdate: (d) {
            final raw = (drag ?? 0) + d.delta.dx / (width - h);
            final bound = raw.clamp(0.0, 1.0);
            drag = feel == null ? bound : raw;
            if (feel == null) {
              dragTarget = bound;
            } else {
              final moving = detent.track(raw, feel.detent, 1, (value) {
                dragTarget = value;
                pos.drive(follow, false, value);
              });
              dragTarget = raw == bound
                  ? feel.engage(moving)
                  : bound +
                        feel.stretch((raw - bound) * (width - h), 7) /
                            (width - h);
            }
            pos.drive(follow, true, dragTarget);
          },
          dragEnd: (_) {
            final next = (drag ?? pos.target) >= .5;
            _reset();
            if (next != w.value) {
              _feedback();
              w.onChanged!(next);
            }
          },
          dragCancel: () {
            if (drag != null) _reset();
          },
          builder: (hover, down, focus) {
            final activeDown = interactive && down;
            final activeHover = interactive && hover;
            pos.drive(
              follow,
              activeDown || drag != null,
              dragTarget ?? (w.value ? 1 : 0),
            );
            press.drive(
              feel?.grip ?? AetherMotionTokens.sliderBloom,
              activeDown,
            );
            final bg = !visuallyEnabled
                ? (w.value ? c.outlineVariant : c.surfaceContainer)
                : w.value
                ? ink.base
                : c.surfaceContainerHighest;
            final fill = !visuallyEnabled
                ? (w.value
                      ? (dark ? c.onSurfaceVariant : c.surfaceContainerLowest)
                      : (dark ? c.outlineVariant : c.outline))
                : w.value
                ? ink.onBase
                : dark
                ? (activeHover || activeDown ? c.onSurface : c.onSurfaceVariant)
                : c.surfaceContainerLowest;
            final border = !visuallyEnabled
                ? c.outlineVariant
                : activeHover || focus
                ? c.onSurface
                : c.outline;
            final thumbBorderWidth = (visuallyEnabled && w.value && !activeDown)
                ? 0.0
                : hairline;
            final thumbBorderColor = !visuallyEnabled
                ? c.outlineVariant
                : dark
                ? c.outlineVariant
                : c.outline;
            final trackStateColor = w.value ? ink.onBase : c.onSurface;
            final trackStateTarget = !interactive
                ? 0.0
                : activeDown
                ? .12
                : activeHover
                ? .08
                : 0.0;
            if (!_colorsPrimed) {
              _colorsPrimed = true;
              _trackColor.snapTo(bg);
              _trackBorderColor.snapTo(border);
              _thumbFill.snapTo(fill);
              _trackStateOpacity.snapTo(trackStateTarget);
            } else {
              _trackColor.animateTo(
                bg,
                duration: const Duration(milliseconds: 140),
              );
              _trackBorderColor.animateTo(
                border,
                duration: const Duration(milliseconds: 120),
              );
              _thumbFill.animateTo(
                fill,
                duration: const Duration(milliseconds: 120),
              );
              _trackStateOpacity.animateTo(
                trackStateTarget,
                duration: Duration(milliseconds: activeDown ? 60 : 120),
              );
            }
            final thumbShadows = lab == null
                ? AetherTheme.elevationOf(context).shadows(
                    !visuallyEnabled ? 0 : (activeDown ? 3 : 1),
                    color: c.shadow,
                  )
                : const <BoxShadow>[];
            final iconColor = w.value
                ? ink.base
                : dark
                ? c.surfaceContainerHighest
                : c.onSurfaceVariant;
            double amount() => lab?.handleLift(press.value) ?? press.value;
            double give() => feel == null ? 0 : flexY.value;
            double thumbWidth() =>
                base + amount() * (w.size == AetherControlSize.small ? 3 : 4);
            double center() =>
                3 +
                thumbWidth() / 2 +
                (feel == null
                        ? pos.value.clamp(0, 1)
                        : pos.value.clamp(-.5, 1.5)) *
                    (width - 6 - thumbWidth());
            final indicator = AetherFocusRing(
              focused: focus,
              borderRadius: BorderRadius.circular(h / 2),
              child: SizedBox(
                width: width,
                height: h,
                child: CustomPaint(
                  painter: _Paint(
                    [
                      pos,
                      press,
                      _trackColor,
                      _trackBorderColor,
                      _thumbFill,
                      _trackStateOpacity,
                      ?lab?.preview,
                      ?lab?.pageLight?.scroll,
                      if (feel != null) flexY,
                    ],
                    key: (
                      h,
                      width,
                      base,
                      lab,
                      w.value,
                      w.size,
                      visuallyEnabled,
                      activeDown,
                      c.scheme.brightness,
                      c.shadow,
                      trackStateColor,
                      reduced,
                      feel != null,
                      thumbBorderWidth,
                      thumbBorderColor,
                    ),
                    (canvas, s) {
                      final track = RRect.fromRectAndRadius(
                        Offset.zero & s,
                        Radius.circular(h / 2),
                      );
                      canvas.drawRRect(
                        track,
                        Paint()..color = _trackColor.value,
                      );
                      lab?.rim(
                        canvas,
                        Path()..addRRect(track),
                        inset: true,
                        anchor: context,
                      );
                      if (!w.value || !visuallyEnabled) {
                        _stroke(canvas, track, _trackBorderColor.value, 1.5);
                      }
                      final stateAlpha = _trackStateOpacity.value;
                      if (stateAlpha > .001) {
                        canvas.drawRRect(
                          track,
                          Paint()
                            ..color = trackStateColor.withValues(
                              alpha: trackStateColor.a * stateAlpha,
                            ),
                        );
                      }
                      final v = reduced
                          ? 0.0
                          : math.min(1.0, pos.velocity.abs() / 14);
                      final lift = amount() * 10;
                      final rect = Rect.fromCenter(
                        center: Offset(center(), h / 2 + give()),
                        width: (thumbWidth() + lift) * (1 + .14 * v),
                        height: (base + lift) * (1 - .08 * v),
                      );
                      final thumb = RRect.fromRectAndRadius(
                        rect,
                        Radius.circular(rect.height / 2),
                      );
                      final path = lab == null
                          ? null
                          : (Path()..addRRect(thumb));
                      if (lab != null) {
                        lab.cast(
                          canvas,
                          path!,
                          fill: _thumbFill.value,
                          anchor: context,
                          travel: amount(),
                          motion: Offset(
                            pos.velocity.clamp(-12.0, 12.0) * .32,
                            0,
                          ),
                        );
                      } else {
                        _shadow(canvas, thumb, thumbShadows);
                      }
                      canvas.drawRRect(
                        thumb,
                        Paint()..color = _thumbFill.value,
                      );
                      if (lab != null) {
                        lab.rim(
                          canvas,
                          path!,
                          travel: amount(),
                          anchor: context,
                        );
                      }
                      if (thumbBorderWidth > 0) {
                        _stroke(
                          canvas,
                          thumb,
                          thumbBorderColor,
                          thumbBorderWidth,
                        );
                      }
                    },
                  ),
                  child: icon == null && !w.loading
                      ? null
                      : MotionTransform(
                          motion: Listenable.merge([
                            pos,
                            press,
                            lab?.preview,
                            if (feel != null) flexY,
                          ]),
                          matrix: (s) {
                            final v = reduced
                                ? 0.0
                                : math.min(1.0, pos.velocity.abs() / 14);
                            final tw = thumbWidth();
                            final lift = amount() * 10;
                            final sx =
                                ((tw + lift) / math.max(12.0, tw)) *
                                (1 + .14 * v);
                            final sy =
                                ((base + lift) / math.max(12.0, base)) *
                                (1 - .08 * v);
                            return Matrix4.identity()
                              ..translateByDouble(
                                center() - width / 2 + s.width * (1 - sx) / 2,
                                give() + s.height * (1 - sy) / 2,
                                0,
                                1,
                              )
                              ..scaleByDouble(sx, sy, 1, 1);
                          },
                          child: Center(
                            child: w.loading
                                ? _Busy(math.max(8, base - 8), iconColor)
                                : Opacity(
                                    opacity: visuallyEnabled ? 1.0 : .55,
                                    child: AetherIcon(
                                      icon,
                                      size: math.max(10, base - 6),
                                      color: iconColor,
                                    ),
                                  ),
                          ),
                        ),
                ),
              ),
            );
            void release(PointerEvent e) {
              grabY = null;
              flexY.drive(follow, false);
            }

            return _labeled(
              context,
              feel == null
                  ? indicator
                  : Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: (e) {
                        if (e.kind == PointerDeviceKind.mouse &&
                            e.buttons == kPrimaryButton) {
                          grabY = e.position.dy;
                        }
                      },
                      onPointerMove: (e) {
                        if (grabY != null) {
                          flexY.drive(
                            follow,
                            true,
                            feel.stretch(e.position.dy - grabY!, 16),
                          );
                        }
                      },
                      onPointerUp: release,
                      onPointerCancel: release,
                      child: indicator,
                    ),
              w.size,
              w.label,
              w.description,
              visuallyEnabled,
            );
          },
        ),
      ),
    );
  }
}
