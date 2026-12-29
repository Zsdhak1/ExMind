part of 'controls.dart';

enum AetherButtonVariant { filled, tonal, elevated, outlined, text }

enum AetherIconButtonVariant { standard, filled, tonal, elevated, outlined }

typedef _Ink = ({Color bg, Color fg, Color? border});
_Ink _ink(
  AetherColorPalette c,
  AetherTone tone,
  AetherButtonVariant variant,
  bool enabled,
  bool hot, {
  bool expressive = false,
}) {
  final colors = tone.resolve(c);
  final tonal = tone == AetherTone.primary && !expressive
      ? AetherTone.secondary.resolve(c)
      : colors;
  final text = tone == AetherTone.neutral ? c.onSurface : colors.base;
  final (bg, fg) = switch (variant) {
    AetherButtonVariant.filled => (colors.base, colors.onBase),
    AetherButtonVariant.tonal => (tonal.container, tonal.onContainer),
    AetherButtonVariant.elevated => (c.surfaceContainerLow, text),
    _ => (Colors.transparent, text),
  };
  return (
    bg: enabled || bg == Colors.transparent ? bg : c.surfaceContainerHighest,
    fg: enabled ? fg : c.onSurfaceVariant,
    border: variant != AetherButtonVariant.outlined
        ? null
        : !enabled
        ? c.outlineVariant
        : tone == AetherTone.neutral
        ? (hot ? c.onSurfaceVariant : c.outline)
        : colors.base,
  );
}

class AetherButton extends StatelessWidget {
  const AetherButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = AetherButtonVariant.filled,
    this.tone = AetherTone.primary,
    this.size = AetherControlSize.standard,
    this.leadingIcon,
    this.iconWidget,
    this.trailingIcon,
    this.loading = false,
    this.badge,
    this.pill = true,
    this.magneticHover = true,
    this.canRequestFocus = true,
    this.focusNode,
  });
  final String label;
  final VoidCallback? onPressed;
  final AetherButtonVariant variant;
  final AetherTone tone;
  final AetherControlSize size;
  final AetherIconName? leadingIcon, trailingIcon;
  final Widget? iconWidget;
  final bool loading, pill, magneticHover, canRequestFocus;
  final Widget? badge;
  final FocusNode? focusNode;
  @override
  Widget build(BuildContext context) => _ButtonSurface(
    label: label,
    onPressed: onPressed,
    variant: variant,
    tone: tone,
    size: size,
    leading: leadingIcon,
    leadingWidget: iconWidget,
    trailing: trailingIcon,
    loading: loading,
    badge: badge,
    pill: pill,
    magnetic: magneticHover,
    canRequestFocus: canRequestFocus,
    focusNode: focusNode,
  );
}

/// Opt-in scope that switches descendant [AetherIconButton]s to a flat,
/// shadow-free concentric style suited to floating toolbars.
class AetherToolbarButtonScope extends InheritedWidget {
  const AetherToolbarButtonScope({
    super.key,
    this.flat = true,
    required super.child,
  });
  final bool flat;

  static bool isFlat(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<AetherToolbarButtonScope>()
          ?.flat ??
      false;

  @override
  bool updateShouldNotify(AetherToolbarButtonScope oldWidget) =>
      flat != oldWidget.flat;
}

class AetherIconButton extends StatelessWidget {
  const AetherIconButton({
    super.key,
    this.icon,
    this.iconWidget,
    required this.semanticLabel,
    this.onPressed,
    this.selectedIcon,
    this.selected,
    this.onChanged,
    this.variant = AetherIconButtonVariant.standard,
    this.tone = AetherTone.neutral,
    this.size = AetherControlSize.standard,
    this.magneticHover = true,
    this.flat,
    this.circular = true,
    this.tooltip,
    this.shortcut,
    this.badge,
    this.canRequestFocus = true,
    this.focusNode,
  }) : assert(
         icon != null || iconWidget != null,
         'Provide either icon or iconWidget',
       );
  final AetherIconName? icon;
  final Widget? iconWidget;
  final AetherIconName? selectedIcon;
  final String semanticLabel;
  final String? tooltip, shortcut;
  final bool? selected, flat;
  final bool circular, canRequestFocus;
  final ValueChanged<bool>? onChanged;
  final VoidCallback? onPressed;
  final AetherIconButtonVariant variant;
  final AetherTone tone;
  final AetherControlSize size;
  final bool magneticHover;
  final Widget? badge;
  final FocusNode? focusNode;
  @override
  Widget build(BuildContext context) {
    final useFlat = flat ?? AetherToolbarButtonScope.isFlat(context);
    final button = AetherTouchHitArea(
      child: _ButtonSurface(
        label: semanticLabel,
        onPressed: onChanged == null
            ? onPressed
            : () => onChanged!(!(selected ?? false)),
        variant: switch (variant) {
          AetherIconButtonVariant.standard => AetherButtonVariant.text,
          AetherIconButtonVariant.tonal => AetherButtonVariant.tonal,
          AetherIconButtonVariant.filled => AetherButtonVariant.filled,
          AetherIconButtonVariant.elevated => AetherButtonVariant.elevated,
          AetherIconButtonVariant.outlined => AetherButtonVariant.outlined,
        },
        tone: tone,
        size: size,
        leading: selected == true ? selectedIcon ?? icon : icon,
        leadingWidget: iconWidget,
        icon: true,
        flat: useFlat,
        pill: circular,
        selected: selected,
        badge: badge,
        magnetic: magneticHover,
        canRequestFocus: canRequestFocus,
        focusNode: focusNode,
      ),
    );
    return tooltip == null
        ? button
        : AetherTooltip(message: tooltip!, shortcut: shortcut, child: button);
  }
}

class _ButtonSurface extends StatefulWidget {
  const _ButtonSurface({
    required this.label,
    required this.onPressed,
    required this.variant,
    required this.tone,
    required this.size,
    this.leading,
    this.leadingWidget,
    this.trailing,
    this.icon = false,
    this.flat = false,
    this.selected,
    this.loading = false,
    this.badge,
    this.pill = true,
    required this.magnetic,
    this.canRequestFocus = true,
    this.focusNode,
  });
  final String label;
  final VoidCallback? onPressed;
  final AetherButtonVariant variant;
  final AetherTone tone;
  final AetherControlSize size;
  final AetherIconName? leading, trailing;
  final Widget? leadingWidget;
  final bool icon, flat, loading, pill, magnetic, canRequestFocus;
  final bool? selected;
  final Widget? badge;
  final FocusNode? focusNode;
  @override
  State<_ButtonSurface> createState() => _ButtonState();
}

Widget _buildCustomIcon(
  Widget child, {
  required double size,
  required Color color,
  required bool disabled,
}) {
  final resolvedColor = disabled && color.a < 1.0
      ? color.withValues(alpha: 1.0)
      : color;
  final disabledAlpha = color.a < 1.0 ? color.a : 0.38;
  final themed = IconTheme.merge(
    data: IconThemeData(size: size, color: resolvedColor, opacity: 1.0),
    child: SizedBox.square(
      dimension: size,
      child: Center(child: child),
    ),
  );
  return disabled ? Opacity(opacity: disabledAlpha, child: themed) : themed;
}

void _scale(
  AetherSpringController s,
  bool press,
  bool hover,
  AetherSpringPair pair, [
  AetherSpringPair? hoverPair,
]) {
  final spec = press
      ? pair.enter
      : s.target < 0
      ? pair.exit
      : hover
      ? (hoverPair ?? AetherMotionTokens.buttonHover).enter
      : pair.exit;
  s
    ..updateSpec(spec)
    ..animateTo(
      press
          ? -1
          : hover
          ? 1
          : 0,
    );
}

class _ButtonState extends State<_ButtonSurface> with _Springs<_ButtonSurface> {
  late final scale = spring(),
      radius = spring(!widget.icon && widget.selected == true ? 1 : 0);
  AetherMagneticController? _mag;
  final _borderColor = AetherTimedColor(Colors.transparent);
  final _textPillOpacity = AetherTimedScalar(0);
  final _textPillScale = AetherTimedScalar(0.90);
  final _hoverLift = AetherTimedScalar(0);
  final _specular = AetherTimedScalar(0);
  final _pressScrim = AetherTimedScalar(0);
  final _contentOpacity = AetherTimedScalar(1);
  final _contentScale = AetherTimedScalar(1);
  final _spinnerOpacity = AetherTimedScalar(0);
  final _spinnerScale = AetherTimedScalar(0.72);
  bool _borderPrimed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    for (final t in <AetherTimedScalar>[
      _textPillOpacity,
      _textPillScale,
      _hoverLift,
      _specular,
      _pressScrim,
      _contentOpacity,
      _contentScale,
      _spinnerOpacity,
      _spinnerScale,
    ]) {
      t.reduceMotion = reduced;
    }
    _borderColor.reduceMotion = reduced;
  }

  @override
  void dispose() {
    _mag?.dispose();
    _borderColor.dispose();
    _textPillOpacity.dispose();
    _textPillScale.dispose();
    _hoverLift.dispose();
    _specular.dispose();
    _pressScrim.dispose();
    _contentOpacity.dispose();
    _contentScale.dispose();
    _spinnerOpacity.dispose();
    _spinnerScale.dispose();
    super.dispose();
  }

  double _liveRadiusBase = 0, _liveRadiusCompressed = 0, _liveRadiusMax = 0;

  double _liveRadius() =>
      (_liveRadiusBase +
              (_liveRadiusCompressed - _liveRadiusBase) * radius.value)
          .clamp(0.0, _liveRadiusMax);

  BorderRadius _resolveLiveRadius() => BorderRadius.circular(_liveRadius());

  @override
  Widget build(BuildContext context) {
    final w = widget,
        m = AetherTheme.metricsOf(context),
        c = AetherTheme.colorsOf(context);
    final h = w.size.height(m),
        glyph = w.size.icon(m),
        pad = switch (w.size) {
          AetherControlSize.small => math.max(
            8.0,
            (m.formPaddingH * .85).roundToDouble(),
          ),
          AetherControlSize.standard => m.formPaddingH + 2,
          AetherControlSize.large => m.formPaddingH + 6,
        };
    final flatToolbar = w.flat && w.icon;
    final dark = c.scheme.brightness == Brightness.dark;
    final base = flatToolbar
        ? 8.0
        : w.pill
        ? h / 2
        : AetherTheme.shapesOf(context).sm;
    final compressed = flatToolbar
        ? 8.0
        : w.icon
        ? (w.pill
              ? math.max(5.0, h * .24)
              : math.max(2.5, math.min(base - 3.5, base * .62)))
        : math.max(3.0, math.min(base - 3.5, base * .62));
    final text = w.variant == AetherButtonVariant.text;
    final elevated = w.variant == AetherButtonVariant.elevated;
    final filled = w.variant == AetherButtonVariant.filled;
    final outlined = w.variant == AetherButtonVariant.outlined;
    final bold = elevated || filled;
    final magSpec = w.icon
        ? AetherMotionTokens.iconMagnetic
        : AetherMotionTokens.magnetic;
    final mag = _mag ??= AetherMagneticController(
      maxOffsetX: w.icon ? (text ? 2.4 : 3.2) : (text ? 2.6 : 4),
      maxOffsetY: w.icon ? (text ? 2.4 : 3.2) : (text ? 1.8 : 2.8),
      pressedRetention: w.icon ? .45 : .5,
      enterSpec: magSpec.enter,
      exitSpec: magSpec.exit,
    );
    final line = AetherTheme.layoutOf(context).hairline;
    final decorative = AetherTheme.performanceOf(context)
        .decorativeMotionEnabled;
    final enabled = w.onPressed != null && !w.loading;
    final lab = !flatToolbar && enabled && !text && !outlined
        ? AetherSurfaceLab.maybeOf(context)
        : null;
    final paintChannels = <Listenable>[
      radius,
      scale,
      mag,
      _borderColor,
      _textPillOpacity,
      _textPillScale,
      _hoverLift,
      _specular,
      _pressScrim,
      ?lab?.pageLight?.scroll,
    ];
    final contentChannels = Listenable.merge([_contentOpacity, _contentScale]);
    final spinnerChannels = Listenable.merge([_spinnerOpacity, _spinnerScale]);
    return Semantics(
      button: true,
      enabled: enabled,
      selected: w.selected,
      label: w.icon ? w.label : null,
      value: w.loading ? 'Loading' : null,
      child: _Action(
        activate: enabled ? w.onPressed : null,
        canRequestFocus: w.canRequestFocus,
        focusNode: w.focusNode,
        builder: (hover, down, focused) {
          _scale(
            scale,
            down,
            hover,
            w.icon
                ? AetherMotionTokens.iconButtonPress
                : AetherMotionTokens.buttonPress,
          );
          radius.drive(
            w.icon
                ? AetherMotionTokens.iconRadius
                : AetherMotionTokens.buttonRadius,
            flatToolbar
                ? false
                : (w.icon ? down : (down || w.selected == true)),
          );
          final rawInk = _ink(
            c,
            w.tone,
            w.variant,
            w.onPressed != null || w.loading,
            hover || down,
          );
          final disabled = w.onPressed == null && !w.loading;
          final _Ink ink;
          if (flatToolbar) {
            final effectiveTone = w.tone == AetherTone.neutral
                ? AetherTone.primary
                : w.tone;
            final toneColors = effectiveTone.resolve(c);
            final disabledFg = c.onSurfaceVariant.withValues(alpha: .38);
            ink = w.selected == true
                ? (
                    bg: enabled
                        ? toneColors.base.withValues(alpha: dark ? .22 : .14)
                        : c.surfaceContainerHighest.withValues(alpha: .5),
                    fg: enabled ? toneColors.base : disabledFg,
                    border: null,
                  )
                : (
                    bg: Colors.transparent,
                    fg: enabled
                        ? (w.tone == AetherTone.neutral
                              ? c.onSurfaceVariant
                              : toneColors.base)
                        : disabledFg,
                    border: outlined ? c.outlineVariant : null,
                  );
          } else {
            ink = rawInk;
          }
          final targetBorder = ink.border ?? Colors.transparent;
          if (!_borderPrimed) {
            _borderPrimed = true;
            _borderColor.snapTo(targetBorder);
          } else {
            _borderColor.animateTo(
              targetBorder,
              duration: const Duration(milliseconds: 120),
            );
          }
          final checked = w.selected == true;
          if (!flatToolbar) {
            _textPillOpacity.animateTo(
              text && enabled
                  ? (down
                        ? (w.icon ? .14 : .13)
                        : hover
                        ? (w.icon ? .09 : .08)
                        : checked
                        ? .08
                        : 0)
                  : 0,
              duration: Duration(milliseconds: down ? (w.icon ? 45 : 50) : 140),
            );
            _textPillScale.animateTo(
              hover || down || checked ? 1.0 : (w.icon ? .84 : .90),
              duration: Duration(
                milliseconds: down ? (w.icon ? 55 : 60) : (w.icon ? 150 : 160),
              ),
            );
            _hoverLift.animateTo(
              !text && enabled
                  ? ((hover && !down)
                        ? (filled ? .10 : .08)
                        : (checked && !down ? .08 : 0))
                  : 0,
              duration: const Duration(milliseconds: 120),
            );
            _specular.animateTo(
              (hover && !down && enabled)
                  ? (w.icon
                        ? (filled ? .22 : .14)
                        : (filled ? .24 : (dark ? .16 : .14)))
                  : 0,
              duration: Duration(milliseconds: w.icon ? 140 : 150),
            );
            _pressScrim.animateTo(
              down && enabled
                  ? ((outlined || text) ? .12 : (dark ? .24 : .18))
                  : 0,
              duration: Duration(milliseconds: down ? 30 : 130),
            );
          }
          _contentOpacity.animateTo(
            w.loading
                ? 0
                : down
                ? .80
                : 1,
            duration: Duration(
              milliseconds: w.loading
                  ? 130
                  : down
                  ? 30
                  : 130,
            ),
          );
          _contentScale.animateTo(
            !w.icon && w.loading ? .90 : 1,
            duration: const Duration(milliseconds: 150),
          );
          _spinnerOpacity.animateTo(
            w.loading ? 1 : 0,
            duration: const Duration(milliseconds: 150),
          );
          _spinnerScale.animateTo(
            w.loading ? 1 : .72,
            duration: const Duration(milliseconds: 150),
          );
          _liveRadiusBase = base;
          _liveRadiusCompressed = compressed;
          _liveRadiusMax = h / 2;
          final r = BorderRadius.circular(
            flatToolbar
                ? 8.0
                : (w.icon
                      ? (down ? compressed : base)
                      : (down || checked ? compressed : base)),
          );
          final level = flatToolbar || !enabled || down
              ? 0
              : elevated
              ? (hover ? 2 : 1)
              : bold && hover
              ? 1
              : 0;
          final content = w.icon
              ? (w.leadingWidget != null
                    ? _buildCustomIcon(
                        w.leadingWidget!,
                        size: glyph,
                        color: ink.fg,
                        disabled: disabled,
                      )
                    : AetherIcon(
                        w.leading!,
                        size: glyph,
                        color: ink.fg,
                        filled: checked,
                      ))
              : Padding(
                  padding: EdgeInsets.symmetric(horizontal: pad),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 6,
                    children: [
                      if (w.leadingWidget != null)
                        _buildCustomIcon(
                          w.leadingWidget!,
                          size: glyph,
                          color: ink.fg,
                          disabled: disabled,
                        )
                      else if (w.leading != null)
                        AetherIcon(w.leading, size: glyph, color: ink.fg),
                      Flexible(
                        child: Text(
                          w.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AetherTheme.typographyOf(context)
                              .style(
                                w.size == AetherControlSize.small
                                    ? AetherTypeRole.labelMedium
                                    : AetherTypeRole.labelLarge,
                              )
                              .copyWith(color: ink.fg),
                        ),
                      ),
                      if (w.trailing != null)
                        AetherIcon(w.trailing, size: glyph, color: ink.fg),
                    ],
                  ),
                );
          final innerContent = Container(
            height: h,
            width: w.icon ? h : null,
            constraints: BoxConstraints(minWidth: h),
            child: Stack(
              alignment: Alignment.center,
              children: [
                AnimatedBuilder(
                  animation: contentChannels,
                  child: content,
                  builder: (_, child) => Transform.scale(
                    scale: _contentScale.value,
                    child: Opacity(
                      opacity: _contentOpacity.value.clamp(0.0, 1.0),
                      alwaysIncludeSemantics: true,
                      child: child,
                    ),
                  ),
                ),
                AnimatedBuilder(
                  animation: spinnerChannels,
                  builder: (_, _) {
                    final op = _spinnerOpacity.value.clamp(0.0, 1.0);
                    if (!w.loading && op <= .01) return const SizedBox.shrink();
                    return Positioned.fill(
                      child: Center(
                        child: Opacity(
                          opacity: op,
                          child: Transform.scale(
                            scale: _spinnerScale.value,
                            child: _Busy(glyph, ink.fg),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          );
          final face = AetherFocusRing(
            focused: focused,
            invalid: w.tone == AetherTone.danger,
            borderRadius: r,
            radiusListenable: radius,
            radiusResolver: _resolveLiveRadius,
            child: CustomPaint(
              painter: _Paint(
                paintChannels,
                key: (
                  base,
                  compressed,
                  h,
                  lab,
                  level,
                  c.scheme.brightness,
                  ink.bg,
                  ink.fg,
                  flatToolbar,
                  text,
                  decorative,
                  w.icon,
                  c.scrim,
                  line,
                ),
                (canvas, size) {
                  final curR = _liveRadius();
                  final curBorderRadius = BorderRadius.circular(curR);
                  final rect = Offset.zero & size;
                  final box = RRect.fromRectAndRadius(
                    rect,
                    Radius.circular(curR),
                  );
                  if (lab == null && level > 0) {
                    // Parent region translates by 1.0x; shifting by -0.30x yields 0.70x.
                    _shadow(
                      canvas,
                      box.shift(mag.offset * -0.30),
                      AetherElevationTokens(c.scheme.brightness).shadows(level),
                    );
                  }
                  final path = lab == null ? null : (Path()..addRRect(box));
                  final travel = scale.value < 0
                      ? scale.value
                      : scale.value * .45;
                  lab?.cast(
                    canvas,
                    path!,
                    fill: ink.bg,
                    anchor: context,
                    travel: lab.depth == null ? travel : math.min(0.0, travel),
                    motion: Offset(0, -scale.value * 1.5),
                  );
                  canvas.drawRRect(box, Paint()..color = ink.bg);
                  lab?.rim(canvas, path!, travel: travel, anchor: context);
                  if (!flatToolbar && text && _textPillOpacity.value > .002) {
                    final sc = _textPillScale.value;
                    final pillRect = Rect.fromCenter(
                      center: rect.center,
                      width: rect.width * sc,
                      height: rect.height * sc,
                    );
                    canvas.drawRRect(
                      RRect.fromRectAndRadius(
                        pillRect,
                        Radius.circular(curR * sc),
                      ),
                      Paint()
                        ..color = ink.fg.withValues(
                          alpha: ink.fg.a * _textPillOpacity.value.clamp(0, 1),
                        ),
                    );
                  }
                  if (!flatToolbar && !text && _hoverLift.value > .002) {
                    canvas.drawRRect(
                      box,
                      Paint()
                        ..color = ink.fg.withValues(
                          alpha: ink.fg.a * _hoverLift.value.clamp(0, 1),
                        ),
                    );
                  }
                  if (decorative && !flatToolbar && _specular.value > .005) {
                    final ptr = mag.localPosition;
                    final Offset glowCenter;
                    final double glowSize;
                    if (w.icon) {
                      final diam = math.min(size.width, size.height);
                      glowSize = diam * .84;
                      final maxD = diam * .06;
                      glowCenter = Offset(
                        size.width * .5 +
                            ((ptr.dx - size.width * .5) * .20).clamp(
                              -maxD,
                              maxD,
                            ),
                        size.height * .5 +
                            ((ptr.dy - size.height * .5) * .20).clamp(
                              -maxD,
                              maxD,
                            ),
                      );
                    } else {
                      glowSize = math.min(size.height * .90, size.width * .88);
                      final safeX = math.min(
                        size.width * .5,
                        math.max(curR, glowSize * .5),
                      );
                      final clampedDy = ((ptr.dy - size.height * .5) * .12)
                          .clamp(-size.height * .04, size.height * .04);
                      glowCenter = Offset(
                        ptr.dx.clamp(
                          safeX,
                          math.max(safeX, size.width - safeX),
                        ),
                        size.height * .5 + clampedDy,
                      );
                    }
                    drawAetherSpecularGlow(
                      canvas,
                      rect,
                      curBorderRadius,
                      center: glowCenter,
                      radius: glowSize * .5,
                      opacity: _specular.value.clamp(0, 1),
                    );
                  }
                  if (!flatToolbar && _pressScrim.value > .002) {
                    canvas.drawRRect(
                      box,
                      Paint()
                        ..color = c.scrim.withValues(
                          alpha: c.scrim.a * _pressScrim.value.clamp(0, 1),
                        ),
                    );
                  }
                  if (_borderColor.value.a > .002) {
                    _stroke(canvas, box, _borderColor.value, line);
                  }
                },
              ),
              child: flatToolbar
                  ? AetherStateLayer(
                      hovered: hover,
                      pressed: down,
                      selected: checked,
                      color: ink.fg,
                      borderRadius: r,
                      child: innerContent,
                    )
                  : MotionTransform(
                      motion: mag,
                      matrix: (s) => centeredMatrix(s, 1, mag.offset * .35),
                      child: innerContent,
                    ),
            ),
          );
          final badged = w.badge == null
              ? face
              : Stack(
                  clipBehavior: Clip.none,
                  children: [
                    face,
                    PositionedDirectional(
                      top: 0,
                      end: 0,
                      child: IgnorePointer(
                        child: MotionTransform(
                          motion: mag,
                          matrix: (s) => centeredMatrix(
                            s,
                            1,
                            flatToolbar
                                ? Offset.zero
                                : mag.offset * (w.icon ? .48 : .45),
                          ),
                          child: FractionalTranslation(
                            translation: const Offset(.25, -.25),
                            child: w.badge!,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
          return AetherMagneticRegion(
            controller: mag,
            enabled: enabled && w.magnetic && !flatToolbar,
            pressed: down,
            scale: scale,
            limitWidePress: !w.icon,
            pressScale: flatToolbar
                ? .94
                : w.icon
                ? .86
                : [.920, .935, .945][w.size.index],
            hoverScale: flatToolbar
                ? 1.0
                : w.icon
                ? (bold ? 1.07 : 1.05)
                : bold
                ? 1.028
                : text
                ? 1.015
                : 1.018,
            pressTravel: flatToolbar
                ? 0
                : text
                ? 1
                : w.icon
                ? 2
                : bold
                ? 2.25
                : 1.75,
            hoverTravel: flatToolbar
                ? 0
                : w.icon
                ? (bold ? -1.25 : -.75)
                : bold
                ? -1.5
                : text
                ? -.5
                : -1,
            child: badged,
          );
        },
      ),
    );
  }
}

class AetherExpressiveButton extends StatefulWidget {
  const AetherExpressiveButton({
    super.key,
    required this.onPressed,
    this.semanticLabel,
    this.restShape = AetherShapeType.circle,
    this.activeShape = AetherShapeType.cookie9,
    this.pressedShape,
    this.running = false,
    this.checked = false,
    this.pulse = false,
    this.spinWhenActive = true,
    this.illuminated = true,
    this.loading = false,
    this.icon = AetherIcons.playArrow,
    this.activeIcon = AetherIcons.pause,
    this.size = AetherControlSize.large,
    this.heroSize,
    this.tone = AetherTone.primary,
    this.variant = AetherButtonVariant.filled,
    this.magneticHover = true,
    this.badge,
    this.focusNode,
  });
  final VoidCallback? onPressed;
  final String? semanticLabel;
  final AetherShapeType restShape, activeShape;
  final AetherShapeType? pressedShape;
  final bool running, checked, pulse, spinWhenActive, loading, magneticHover;

  /// Opt into the original highlight and glow. Motion is independent of lighting.
  final bool illuminated;
  final AetherIconName icon, activeIcon;
  final AetherControlSize size;
  final double? heroSize;
  final AetherTone tone;
  final AetherButtonVariant variant;
  final Widget? badge;
  final FocusNode? focusNode;
  bool get active => running || checked;
  @override
  State<AetherExpressiveButton> createState() => _ExpressiveState();
}

class _ExpressiveState extends State<AetherExpressiveButton>
    with SingleTickerProviderStateMixin, _Springs<AetherExpressiveButton> {
  late final scale = spring(), pop = spring(1);
  final _shapeKey = GlobalKey<AetherExpressiveShapeState>();
  final _mag = AetherMagneticController(
    maxOffsetX: 4.2,
    maxOffsetY: 4.2,
    pressedRetention: .45,
  );
  final _pulsePhase = ValueNotifier<double>(0);
  late final _pulseTicker = createTicker(_onPulseTick);
  Duration _lastPulse = Duration.zero;
  final _iconOpacity = AetherTimedScalar(1);
  final _spinnerOpacity = AetherTimedScalar(0);
  final _spinnerScale = AetherTimedScalar(0.72);
  final _focusOpacity = AetherTimedScalar(0);
  ValueListenable<bool>? _keyboard;
  bool _focused = false;
  bool _visible = false;
  AetherIconName _icon(AetherExpressiveButton w) =>
      w.active ? w.activeIcon : w.icon;

  void _onPulseTick(Duration elapsed) {
    final dt = math.min(.05, (elapsed - _lastPulse).inMicroseconds / 1e6);
    _lastPulse = elapsed;
    _pulsePhase.value = (_pulsePhase.value + dt * 2.4) % (math.pi * 2);
  }

  void _syncPulse() {
    final enabled = widget.onPressed != null && !widget.loading;
    final run =
        widget.pulse && widget.active && enabled && !reduced && _visible;
    if (run == _pulseTicker.isActive) return;
    if (run) {
      _lastPulse = Duration.zero;
      _pulseTicker.start();
    } else {
      _pulseTicker.stop();
    }
  }

  void _syncFocus() {
    final show = _focused && (_keyboard?.value ?? false);
    _focusOpacity.animateTo(
      show ? 1 : 0,
      duration: const Duration(milliseconds: 120),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _keyboard?.removeListener(_syncFocus);
    _keyboard = AetherTheme.inputOf(context).keyboardHighlight
      ..addListener(_syncFocus);
    _iconOpacity.reduceMotion = reduced;
    _spinnerOpacity.reduceMotion = reduced;
    _spinnerScale.reduceMotion = reduced;
    _focusOpacity.reduceMotion = reduced;
    _syncPulse();
    _syncFocus();
  }

  @override
  void didUpdateWidget(AetherExpressiveButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_icon(oldWidget) != _icon(widget) && !reduced) {
      pop
        ..snapTo(.72)
        ..drive(AetherMotionTokens.expressiveIconPop, true);
    }
    _syncPulse();
  }

  @override
  void dispose() {
    _keyboard?.removeListener(_syncFocus);
    _pulseTicker.dispose();
    _pulsePhase.dispose();
    _mag.dispose();
    _iconOpacity.dispose();
    _spinnerOpacity.dispose();
    _spinnerScale.dispose();
    _focusOpacity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget,
        c = AetherTheme.colorsOf(context),
        m = AetherTheme.metricsOf(context),
        shapes = AetherTheme.shapesOf(context);
    final dark = c.scheme.brightness == Brightness.dark;
    final enabled = w.onPressed != null && !w.loading;
    final h =
        w.heroSize ??
        ([44, 56, 72][w.size.index] * m.controlHeight / 34).roundToDouble();
    final glyph = math.max(16.0, (h * .4).roundToDouble());
    final magRange = w.variant == AetherButtonVariant.text ? 2.4 : 4.2;
    final filled = w.variant == AetherButtonVariant.filled;
    final showIllumination =
        enabled &&
        w.illuminated &&
        w.variant != AetherButtonVariant.text &&
        w.variant != AetherButtonVariant.outlined;
    final ringWidth = shapes.focusRingWidth;
    final ringPad = shapes.focusRingGap + ringWidth;
    return AetherViewportActivity(
      onChanged: (active) {
        _visible = active;
        _syncPulse();
      },
      child: Semantics(
        button: true,
        enabled: enabled,
        toggled: w.active,
        label: w.semanticLabel ?? _icon(w).name,
        child: _Action(
          activate: enabled ? w.onPressed : null,
          focusNode: w.focusNode,
          shapeHit: true,
          builder: (hover, down, focused) {
            if (_focused != focused) {
              _focused = focused;
              _syncFocus();
            }
            _scale(scale, down, hover, AetherMotionTokens.buttonPress);
            _iconOpacity.animateTo(
              w.loading
                  ? 0
                  : down
                  ? .82
                  : 1,
              duration: Duration(milliseconds: down ? 30 : 130),
            );
            _spinnerOpacity.animateTo(
              w.loading ? 1 : 0,
              duration: const Duration(milliseconds: 150),
            );
            _spinnerScale.animateTo(
              w.loading ? 1 : .72,
              duration: const Duration(milliseconds: 150),
            );
            final ink = _ink(
              c,
              w.tone,
              w.variant,
              enabled || w.loading,
              hover || down,
              expressive: true,
            );
            final glowBase = dark
                ? (w.active ? .5 : .3)
                : (w.active ? .36 : .22);
            final overlayTint = down
                ? Colors.black
                : (filled ? Colors.white : ink.fg);
            final overlayStrength = !enabled
                ? 0.0
                : down
                ? (filled ? .20 : .12)
                : hover
                ? (filled ? .12 : .08)
                : (w.variant == AetherButtonVariant.text && w.active
                      ? .08
                      : 0.0);
            final currentShape = down && w.pressedShape != null
                ? w.pressedShape!
                : w.active
                ? w.activeShape
                : w.restShape;
            final showTopHighlight =
                enabled &&
                w.illuminated &&
                (filled ||
                    w.variant == AetherButtonVariant.tonal ||
                    w.variant == AetherButtonVariant.elevated);
            final shape = ValueListenableBuilder<double>(
              valueListenable: _pulsePhase,
              builder: (_, phase, child) {
                final pulseWave = (w.pulse && w.active && enabled && !reduced)
                    ? (.88 + .16 * math.sin(phase))
                    : 1.0;
                final effGlow =
                    (glowBase *
                            (down
                                ? .72
                                : hover
                                ? 1.15
                                : 1.0) *
                            pulseWave)
                        .clamp(0.0, 1.0);
                return AetherExpressiveShape(
                  key: _shapeKey,
                  shape: currentShape,
                  size: h,
                  amplitude: down && w.pressedShape == null ? .78 : 1,
                  spinning: enabled && w.active && w.spinWhenActive,
                  pulse: false,
                  color: ink.bg,
                  overlayColor: overlayTint,
                  overlayOpacity: overlayStrength,
                  strokeColor: ink.border ?? Colors.transparent,
                  strokeWidth: ink.border == null ? 0 : ringWidth * .5,
                  glowRadius: showIllumination
                      ? math.max(12.0, (h * .24).roundToDouble())
                      : 0,
                  glowColor: w.tone.resolve(c).base,
                  glowOpacity: effGlow,
                  highlight: !showTopHighlight
                      ? 0
                      : down
                      ? .08
                      : hover
                      ? .95
                      : .65,
                  child: child,
                );
              },
              child: MotionTransform(
                motion: _mag,
                matrix: (size) => centeredMatrix(size, 1, _mag.offset * .35),
                child: Center(
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      AnimatedBuilder(
                        animation: Listenable.merge([pop, _iconOpacity]),
                        builder: (_, _) => Opacity(
                          opacity: _iconOpacity.value.clamp(0.0, 1.0),
                          child: Transform.scale(
                            scale: pop.value,
                            child: AetherIcon(
                              _icon(w),
                              filled: true,
                              color: ink.fg,
                              size: glyph,
                            ),
                          ),
                        ),
                      ),
                      AnimatedBuilder(
                        animation: Listenable.merge([
                          _spinnerOpacity,
                          _spinnerScale,
                        ]),
                        builder: (_, _) {
                          final op = _spinnerOpacity.value.clamp(0.0, 1.0);
                          if (!w.loading && op <= .01) {
                            return const SizedBox.shrink();
                          }
                          return Opacity(
                            opacity: op,
                            child: Transform.scale(
                              scale: _spinnerScale.value,
                              child: _Busy(glyph * .85, ink.fg),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            );
            final withFocus = Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                shape,
                Positioned(
                  left: -ringPad,
                  top: -ringPad,
                  child: IgnorePointer(
                    child: AnimatedBuilder(
                      animation: _focusOpacity,
                      builder: (_, _) {
                        final op = _focusOpacity.value.clamp(0.0, 1.0);
                        if (op <= .005) return const SizedBox.shrink();
                        return Opacity(
                          opacity: op,
                          child: AetherExpressiveShape(
                            shape: currentShape,
                            size: h + ringPad * 2,
                            color: Colors.transparent,
                            strokeColor: w.tone == AetherTone.danger
                                ? c.danger
                                : c.primary,
                            strokeWidth: ringWidth,
                            glowRadius: 0,
                            morphEnabled: true,
                            rotationListenable:
                                _shapeKey.currentState?.rotationNotifier,
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            );
            final withBadge = w.badge == null
                ? withFocus
                : Stack(
                    clipBehavior: Clip.none,
                    children: [
                      withFocus,
                      PositionedDirectional(
                        top: 0,
                        end: 0,
                        child: IgnorePointer(
                          child: MotionTransform(
                            motion: _mag,
                            matrix: (s) =>
                                centeredMatrix(s, 1, _mag.offset * .45),
                            child: FractionalTranslation(
                              translation: const Offset(.25, -.25),
                              child: w.badge!,
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
            return AetherMagneticRegion(
              controller: _mag,
              enabled: enabled && w.magneticHover,
              pressed: down,
              scale: scale,
              pressScale: .9,
              hoverScale: 1.055,
              pressTravel: 2,
              hoverTravel: -1.5,
              deferToChild: true,
              maxOffsetX: magRange,
              maxOffsetY: magRange,
              pressedRetention: .45,
              child: withBadge,
            );
          },
        ),
      ),
    );
  }
}

/// Item descriptor for [AetherToggleGroup].
@immutable
class AetherToggleItem {
  const AetherToggleItem({
    required this.icon,
    required this.semanticLabel,
    required this.selected,
    required this.onChanged,
    this.label,
    this.tooltip,
    this.enabled = true,
  });
  final AetherIconName icon;
  final String semanticLabel;
  final String? label, tooltip;
  final bool selected, enabled;
  final ValueChanged<bool>? onChanged;
}

/// Compact multi-toggle format/style button group with shared hover tracking,
/// hairline chrome and zero drop shadow — built for dense inspector panels
/// and floating toolbars.
class AetherToggleGroup extends StatefulWidget {
  const AetherToggleGroup({
    super.key,
    required this.items,
    this.size = AetherControlSize.small,
    this.expand = false,
  }) : assert(items.length > 0);
  final List<AetherToggleItem> items;
  final AetherControlSize size;
  final bool expand;

  @override
  State<AetherToggleGroup> createState() => _ToggleGroupState();
}

class _ToggleGroupState extends State<AetherToggleGroup> {
  final _hover = AetherHoverIndicatorController(hideOnSelected: true);
  final _keys = <int, GlobalKey>{};
  final _trackKey = GlobalKey();
  int _hoveredIndex = -1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _hover
      ..hoverSuppressed = AetherTheme.modalityOf(context).hoverSuppressed
      ..reduceMotion = AetherTheme.motionOf(context).reduceMotion;
  }

  @override
  void dispose() {
    _hover.dispose();
    super.dispose();
  }

  void _updateHover(int index, bool enter) {
    if (!enter) {
      if (_hoveredIndex == index) {
        _hoveredIndex = -1;
        _hover.pointerExit();
      }
      return;
    }
    final track = _trackKey.currentContext?.findRenderObject();
    final cell = _keys[index]?.currentContext?.findRenderObject();
    if (track is! RenderBox ||
        cell is! RenderBox ||
        !track.hasSize ||
        !cell.hasSize) {
      return;
    }
    _hoveredIndex = index;
    final offset = cell.localToGlobal(Offset.zero, ancestor: track);
    _hover
      ..pointerEnter()
      ..hover(
        index,
        offset & cell.size,
        selected: widget.items[index].selected,
      );
  }

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final m = AetherTheme.metricsOf(context);
    final line = AetherTheme.layoutOf(context).hairline;
    final dark = c.scheme.brightness == Brightness.dark;
    final h = widget.size.height(m);
    final innerH = math.max(18.0, h - 4);
    final trackRadius = BorderRadius.circular(8);
    final itemRadius = BorderRadius.circular(6);
    final iconSize = widget.size.icon(m);
    final bg = dark ? c.surfaceContainerLowest : c.surfaceContainerHigh;
    final lab = AetherSurfaceLab.maybeOf(context);

    final children = <Widget>[
      for (final (i, item) in widget.items.indexed)
        _buildCell(i, item, innerH, iconSize, itemRadius, c, widget.expand),
    ];

    final trackBody = Stack(
      fit: widget.expand ? StackFit.expand : StackFit.passthrough,
      children: [
        Positioned.fill(
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: AetherHoverIndicatorLayer(
              controller: _hover,
              borderRadius: itemRadius,
              alpha: dark ? .08 : .065,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(2),
          child: Row(
            mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
            spacing: 2,
            children: children,
          ),
        ),
      ],
    );

    return SizedBox(
      key: _trackKey,
      height: h,
      child: AetherSurfaceBox(
        lab: lab,
        borderRadius: trackRadius,
        fill: bg,
        borderColor: c.outlineVariant,
        borderWidth: line,
        inset: true,
        castShadow: false,
        child: trackBody,
      ),
    );
  }

  Widget _buildCell(
    int index,
    AetherToggleItem item,
    double innerH,
    double iconSize,
    BorderRadius itemRadius,
    AetherColorPalette c,
    bool expand,
  ) {
    final cellKey = _keys.putIfAbsent(index, GlobalKey.new);
    final enabled = item.enabled && item.onChanged != null;
    final fg = !enabled
        ? c.outline
        : item.selected
        ? c.onPrimaryContainer
        : c.onSurfaceVariant;
    final tile = _ToggleCell(
      key: cellKey,
      item: item,
      height: innerH,
      iconSize: iconSize,
      radius: itemRadius,
      fg: fg,
      selectedBg: c.primaryContainer,
      enabled: enabled,
      onHoverChanged: (hover) => _updateHover(index, hover),
    );
    final wrapped = item.tooltip == null
        ? tile
        : AetherTooltip(message: item.tooltip!, child: tile);
    return expand ? Expanded(child: wrapped) : wrapped;
  }
}

class _ToggleCell extends StatefulWidget {
  const _ToggleCell({
    super.key,
    required this.item,
    required this.height,
    required this.iconSize,
    required this.radius,
    required this.fg,
    required this.selectedBg,
    required this.enabled,
    required this.onHoverChanged,
  });
  final AetherToggleItem item;
  final double height, iconSize;
  final BorderRadius radius;
  final Color fg, selectedBg;
  final bool enabled;
  final ValueChanged<bool> onHoverChanged;

  @override
  State<_ToggleCell> createState() => _ToggleCellState();
}

class _ToggleCellState extends State<_ToggleCell> with _Springs<_ToggleCell> {
  late final press = spring();
  bool _lastHover = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final hasLabel = item.label != null && item.label!.isNotEmpty;
    return Semantics(
      button: true,
      toggled: item.selected,
      enabled: widget.enabled,
      label: item.semanticLabel,
      child: _Action(
        excludeFromSemantics: true,
        activate: widget.enabled ? () => item.onChanged!(!item.selected) : null,
        haptic: AetherHapticStyle.selection,
        builder: (hover, down, focused) {
          if (hover != _lastHover) {
            _lastHover = hover;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) widget.onHoverChanged(hover);
            });
          }
          press.drive(AetherMotionTokens.tagPress, down);
          final lab = widget.enabled ? AetherSurfaceLab.maybeOf(context) : null;
          final cellBody = AetherStateLayer(
            pressed: down,
            hovered: false,
            color: widget.fg,
            borderRadius: widget.radius,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: widget.height,
                minHeight: widget.height,
              ),
              child: SizedBox(
                height: widget.height,
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: hasLabel ? 8 : 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 4,
                    children: [
                      AetherIcon(
                        item.icon,
                        filled: item.selected,
                        size: widget.iconSize,
                        color: widget.fg,
                      ),
                      if (hasLabel)
                        Flexible(
                          child: AetherText(
                            item.label!,
                            role: AetherTypeRole.labelMedium,
                            color: widget.fg,
                            maxLines: 1,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
          return MotionTransform(
            motion: press,
            matrix: (s) => centeredMatrix(s, 1 - .04 * press.value),
            child: AetherFocusRing(
              focused: focused,
              borderRadius: widget.radius,
              child: AetherSurfaceBox(
                lab: item.selected ? lab : null,
                borderRadius: widget.radius,
                fill: item.selected ? widget.selectedBg : Colors.transparent,
                paintFill: item.selected,
                height: .65,
                travel: -press.value,
                child: cellBody,
              ),
            ),
          );
        },
      ),
    );
  }
}
