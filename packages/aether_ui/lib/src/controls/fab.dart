part of 'controls.dart';

class AetherSplitButton extends StatefulWidget {
  const AetherSplitButton({
    super.key,
    required this.label,
    required this.onPressed,
    required this.items,
    this.variant = AetherButtonVariant.filled,
    this.tone = AetherTone.primary,
    this.size = AetherControlSize.standard,
    this.leadingIcon,
    this.loading = false,
    this.pill = true,
  });
  final String label;
  final VoidCallback? onPressed;
  final List<AetherMenuEntry> items;
  final AetherButtonVariant variant;
  final AetherTone tone;
  final AetherControlSize size;
  final AetherIconName? leadingIcon;
  final bool loading, pill;
  @override
  State<AetherSplitButton> createState() => _SplitState();
}

class _SplitState extends State<AetherSplitButton>
    with _Springs<AetherSplitButton> {
  final handle = AetherOverlayController();
  late final scale = spring(1), press = spring(0), angle = spring();
  final pressed = <int>{}, hot = <int>{};
  bool _menuOpen = false;
  int _focusedSeg = -1;
  double _restOuter = 0, _pressedOuter = 0;

  double _outerR() {
    final p = press.value.clamp(0.0, 1.2);
    return math.max(2.0, _restOuter + (_pressedOuter - _restOuter) * p);
  }

  BorderRadius _resolveOuterRadius() => BorderRadius.circular(_outerR());

  void _syncSprings() {
    final anyPressed = pressed.isNotEmpty;
    final anyHovered = hot.isNotEmpty;
    press.drive(AetherMotionTokens.buttonRadius, anyPressed);
    scale.drive(
      anyPressed
          ? AetherMotionTokens.buttonPress
          : AetherMotionTokens.buttonHover,
      anyPressed || anyHovered,
      anyPressed
          ? .96
          : anyHovered
          ? 1.015
          : 1,
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final c = AetherTheme.colorsOf(context);
    final m = AetherTheme.metricsOf(context);
    final line = AetherTheme.layoutOf(context).hairline;
    final h = w.size.height(m);
    final glyph = w.size.icon(m);
    final pad = switch (w.size) {
      AetherControlSize.small => 12.0,
      AetherControlSize.standard => 16.0,
      AetherControlSize.large => 20.0,
    };
    final enabled = w.onPressed != null;
    final interactive = enabled && !w.loading;
    final filled = w.variant == AetherButtonVariant.filled;
    final elevated = w.variant == AetherButtonVariant.elevated;
    final outlined = w.variant == AetherButtonVariant.outlined;
    final text = w.variant == AetherButtonVariant.text;
    final restOuter = math.min(
      w.pill ? h / 2 : AetherTheme.shapesOf(context).sm,
      h / 2,
    );
    final pressedOuter = math.max(
      4.0,
      math.min(restOuter - 3.0, restOuter * .65),
    );
    final restInner = 4.0;
    final pressedInner = 2.0;

    final anyPressed = enabled && pressed.isNotEmpty;
    final anyHovered = enabled && hot.isNotEmpty;
    final ink = _ink(c, w.tone, w.variant, enabled, anyHovered || anyPressed);
    final dividerColor = !enabled
        ? c.outlineVariant
        : filled
        ? ink.fg.withValues(alpha: .24)
        : outlined
        ? (ink.border ?? c.outline)
        : ink.fg.withValues(alpha: .22);
    final lab = enabled && !text && !outlined
        ? AetherSurfaceLab.maybeOf(context)
        : null;
    final level = !enabled
        ? 0
        : elevated
        ? (anyPressed ? 0 : (anyHovered ? 2 : 1))
        : filled && anyHovered && !anyPressed
        ? 1
        : 0;

    _restOuter = restOuter;
    _pressedOuter = pressedOuter;

    double innerR() {
      final p = press.value.clamp(0.0, 1.2);
      return math.max(1.5, restInner + (pressedInner - restInner) * p);
    }

    Widget segment(int i, VoidCallback? action, Widget child) => _Action(
      activate: interactive ? action : null,
      builder: (hover, down, focus) {
        final wasP = pressed.contains(i), wasH = hot.contains(i);
        if (enabled && down) {
          pressed.add(i);
        } else {
          pressed.remove(i);
        }
        if (enabled && hover) {
          hot.add(i);
        } else {
          hot.remove(i);
        }
        if (focus) {
          _focusedSeg = i;
        } else if (_focusedSeg == i) {
          _focusedSeg = -1;
        }
        if (wasP != pressed.contains(i) || wasH != hot.contains(i)) {
          _syncSprings();
        }
        final activeHover = interactive && (hover || (i == 1 && _menuOpen));
        final segRadius = BorderRadius.only(
          topLeft: Radius.circular(i == 0 ? _outerR() : (down ? innerR() : 0)),
          bottomLeft: Radius.circular(
            i == 0 ? _outerR() : (down ? innerR() : 0),
          ),
          topRight: Radius.circular(i == 1 ? _outerR() : (down ? innerR() : 0)),
          bottomRight: Radius.circular(
            i == 1 ? _outerR() : (down ? innerR() : 0),
          ),
        );
        final hoverAlpha = down || !interactive || !activeHover
            ? 0.0
            : filled
            ? .10
            : .08;
        final scrimAlpha = !interactive || !down
            ? 0.0
            : ((outlined || text) ? .12 : .18);
        return CustomPaint(
          painter: _Paint(
            [press],
            key: (segRadius, hoverAlpha, scrimAlpha, ink.fg, c.scrim),
            (canvas, size) {
              final rect = Offset.zero & size;
              final rr = segRadius.toRRect(rect);
              if (hoverAlpha > 0) {
                canvas.drawRRect(
                  rr,
                  Paint()
                    ..color = ink.fg.withValues(alpha: ink.fg.a * hoverAlpha),
                );
              }
              if (scrimAlpha > 0) {
                canvas.drawRRect(
                  rr,
                  Paint()
                    ..color = c.scrim.withValues(alpha: c.scrim.a * scrimAlpha),
                );
              }
            },
          ),
          child: Container(
            height: h,
            padding: EdgeInsets.symmetric(horizontal: i == 0 ? pad : 9),
            alignment: Alignment.center,
            child: child,
          ),
        );
      },
    );

    return AetherMenu(
      controller: handle,
      items: w.items,
      onChanged: (v) {
        if (mounted) setState(() => _menuOpen = v);
        angle.drive(AetherMotionTokens.splitChevron, v);
      },
      trigger: (_, open) {
        final primaryContent = Stack(
          alignment: Alignment.center,
          children: [
            Opacity(
              opacity: w.loading ? 0 : (pressed.contains(0) ? .82 : 1),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  if (w.leadingIcon != null)
                    AetherIcon(w.leadingIcon, size: glyph, color: ink.fg),
                  AetherText(
                    w.label,
                    color: ink.fg,
                    role: w.size == AetherControlSize.small
                        ? AetherTypeRole.labelMedium
                        : AetherTypeRole.labelLarge,
                  ),
                ],
              ),
            ),
            if (w.loading) _Busy(glyph, ink.fg),
          ],
        );
        final rowContent = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            segment(0, w.onPressed, primaryContent),
            Container(
              width: line,
              height: outlined ? h : (h * .54).roundToDouble(),
              color: dividerColor,
            ),
            segment(
              1,
              open,
              Semantics(
                label: 'More options',
                child: ListenableBuilder(
                  listenable: angle,
                  builder: (_, _) => Opacity(
                    opacity: w.loading ? .45 : (pressed.contains(1) ? .80 : 1),
                    child: Transform.rotate(
                      angle: math.pi * angle.value,
                      child: AetherIcon(
                        AetherIcons.expandMore,
                        color: ink.fg,
                        size: glyph,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
        return MotionTransform(
          motion: scale,
          matrix: (s) => centeredMatrix(s, scale.value),
          child: AetherFocusRing(
            focused: _focusedSeg >= 0,
            invalid: w.tone == AetherTone.danger,
            borderRadius: BorderRadius.circular(restOuter),
            radiusListenable: press,
            radiusResolver: _resolveOuterRadius,
            child: ListenableBuilder(
              listenable: press,
              builder: (_, child) {
                final curBorder = BorderRadius.circular(_outerR());
                return AetherSurfaceBox(
                  lab: lab,
                  borderRadius: curBorder,
                  fill: ink.bg,
                  borderColor: ink.border,
                  borderWidth: outlined ? line : 0,
                  elevation: lab == null ? level : 0,
                  travel: anyPressed ? -0.8 : 0.0,
                  child: ClipRRect(borderRadius: curBorder, child: child),
                );
              },
              child: rowContent,
            ),
          ),
        );
      },
    );
  }
}

class AetherFab extends StatelessWidget {
  const AetherFab({
    super.key,
    required this.icon,
    required this.onPressed,
    this.size = AetherControlSize.standard,
    this.variant = AetherButtonVariant.tonal,
    this.tone = AetherTone.primary,
    this.semanticLabel,
    this.rotation = 0,
  });
  final AetherIconName icon;
  final AetherControlSize size;
  final AetherButtonVariant variant;
  final AetherTone tone;
  final VoidCallback? onPressed;
  final String? semanticLabel;
  final double rotation;
  @override
  Widget build(BuildContext context) => _FabBody(
    icon: icon,
    size: size,
    variant: variant,
    tone: tone,
    onPressed: onPressed,
    semanticLabel: semanticLabel,
    rotation: rotation,
  );
}

class AetherExtendedFab extends StatelessWidget {
  const AetherExtendedFab({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.variant = AetherButtonVariant.tonal,
    this.tone = AetherTone.primary,
    this.expanded = true,
    this.pill = false,
  });
  final AetherIconName icon;
  final String label;
  final AetherButtonVariant variant;
  final AetherTone tone;
  final VoidCallback? onPressed;
  final bool expanded, pill;
  @override
  Widget build(BuildContext context) => _FabBody(
    icon: icon,
    onPressed: onPressed,
    variant: variant,
    tone: tone,
    label: label,
    expanded: expanded,
    pill: pill,
  );
}

class _FabBody extends StatefulWidget {
  const _FabBody({
    required this.icon,
    required this.onPressed,
    this.size = AetherControlSize.standard,
    this.variant = AetherButtonVariant.tonal,
    this.tone = AetherTone.primary,
    this.label,
    this.semanticLabel,
    this.expanded = false,
    this.pill = false,
    this.rotation = 0,
  });
  final AetherIconName icon;
  final AetherControlSize size;
  final AetherButtonVariant variant;
  final AetherTone tone;
  final VoidCallback? onPressed;
  final String? label, semanticLabel;
  final bool expanded, pill;
  final double rotation;
  @override
  State<_FabBody> createState() => _FabState();
}

class _FabState extends State<_FabBody> with _Springs<_FabBody> {
  late final scale = spring(1),
      width = spring(
        widget.expanded && (widget.label?.isNotEmpty ?? false) ? 1 : 0,
      );
  final _bg = AetherTimedColor(Colors.transparent);
  final _radius = AetherTimedScalar(0);
  bool _primed = false;

  BorderRadius _resolveRadius() => BorderRadius.circular(_radius.value);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bg.reduceMotion = reduced;
    _radius.reduceMotion = reduced;
  }

  @override
  void dispose() {
    _bg.dispose();
    _radius.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget,
        c = AetherTheme.colorsOf(context),
        s = AetherTheme.shapesOf(context),
        extended = w.label != null,
        enabled = w.onPressed != null,
        i = w.size.index,
        d = [40.0, 56.0, 96.0][i],
        cornerR = extended && w.pill ? 28.0 : [s.md, s.lg, s.xl][i],
        pressedR = extended ? cornerR : math.max(8.0, cornerR * .74);
    final toneColors = w.tone.resolve(c);
    final targetBg = !enabled
        ? c.surfaceContainerHighest
        : w.variant == AetherButtonVariant.tonal
        ? toneColors.container
        : w.variant == AetherButtonVariant.elevated
        ? c.surfaceContainerHigh
        : toneColors.base;
    final fg = !enabled
        ? c.onSurfaceVariant
        : w.variant == AetherButtonVariant.tonal
        ? toneColors.onContainer
        : w.variant == AetherButtonVariant.elevated
        ? (w.tone == AetherTone.neutral ? c.onSurface : toneColors.base)
        : toneColors.onBase;
    if (!_primed) {
      _primed = true;
      _bg.snapTo(targetBg);
      _radius.snapTo(cornerR);
    } else {
      _bg.animateTo(targetBg, duration: const Duration(milliseconds: 120));
    }
    width.drive(
      AetherMotionTokens.fabExpand,
      w.expanded && (w.label?.isNotEmpty ?? false),
    );
    return Semantics(
      button: true,
      enabled: enabled,
      label: w.semanticLabel ?? w.label,
      excludeSemantics: false,
      child: _Action(
        activate: w.onPressed,
        builder: (hover, down, focus) {
          scale.drive(
            down
                ? AetherMotionTokens.buttonPress
                : AetherMotionTokens.buttonHover,
            down || hover,
            down
                ? (extended ? .94 : .91)
                : hover
                ? (extended ? 1.025 : 1.04)
                : 1,
          );
          _radius.animateTo(
            down ? pressedR : cornerR,
            duration: const Duration(milliseconds: 110),
          );
          final lab = enabled ? AetherSurfaceLab.maybeOf(context) : null;
          final level = !enabled
              ? 0
              : down
              ? 2
              : hover
              ? 4
              : 3;
          final bodyRow = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: d,
                child: Center(
                  child: Transform.rotate(
                    angle: w.rotation,
                    child: AetherIcon(
                      w.icon,
                      size: i == 2 ? 36 : 24,
                      color: fg,
                    ),
                  ),
                ),
              ),
              if (extended)
                ListenableBuilder(
                  listenable: width,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 20),
                    child: AetherText(
                      w.label!,
                      role: AetherTypeRole.labelLarge,
                      color: fg,
                    ),
                  ),
                  builder: (_, child) => ClipRect(
                    child: Align(
                      widthFactor: width.value.clamp(0, 1),
                      alignment: Alignment.centerLeft,
                      child: Opacity(
                        opacity: ((width.value - .25) / .55).clamp(0, 1),
                        child: child,
                      ),
                    ),
                  ),
                ),
            ],
          );
          return MotionTransform(
            motion: scale,
            matrix: (size) => centeredMatrix(size, scale.value),
            child: AetherFocusRing(
              focused: focus,
              borderRadius: BorderRadius.circular(cornerR),
              radiusListenable: _radius,
              radiusResolver: _resolveRadius,
              child: ListenableBuilder(
                listenable: Listenable.merge([_bg, _radius]),
                child: bodyRow,
                builder: (_, child) {
                  final r = BorderRadius.circular(_radius.value);
                  return AetherSurfaceBox(
                    lab: lab,
                    borderRadius: r,
                    fill: _bg.value,
                    elevation: level,
                    height: 1.6,
                    travel: down ? -0.8 : (hover ? 0.35 : 0.0),
                    child: AetherStateLayer(
                      pressed: down,
                      hovered: hover,
                      color: fg,
                      borderRadius: r,
                      child: child!,
                    ),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }
}

class AetherFabMenuItem {
  const AetherFabMenuItem(
    this.label, {
    required this.icon,
    required this.onPressed,
    this.tone = AetherTone.primary,
  });
  final String label;
  final AetherIconName icon;
  final VoidCallback onPressed;
  final AetherTone tone;
}

class AetherFabMenu extends StatefulWidget {
  const AetherFabMenu({
    super.key,
    required this.items,
    this.icon = AetherIcons.add,
    this.closeIcon = AetherIcons.close,
    this.variant = AetherButtonVariant.tonal,
    this.tone = AetherTone.primary,
  }) : assert(items.length > 0);
  final List<AetherFabMenuItem> items;
  final AetherIconName icon, closeIcon;
  final AetherButtonVariant variant;
  final AetherTone tone;
  @override
  State<AetherFabMenu> createState() => _DialState();
}

class _DialState extends State<AetherFabMenu> with _Springs<AetherFabMenu> {
  final _overlay = OverlayPortalController();
  final _link = LayerLink();
  late final _open = spring(0);
  final _rotation = AetherTimedScalar(0);
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    _open.addListener(_syncOverlay);
  }

  void _syncOverlay() {
    if (!_expanded && !_open.isAnimating && _open.value <= .005) {
      if (_overlay.isShowing) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_expanded && _overlay.isShowing) _overlay.hide();
        });
      }
    }
  }

  void _setExpanded(bool value) {
    if (_expanded == value) return;
    setState(() => _expanded = value);
    if (value && !_overlay.isShowing) _overlay.show();
    _open.drive(AetherMotionTokens.fabMenu, value);
    _rotation.animateTo(
      value && widget.icon == AetherIcons.add ? math.pi / 4 : 0,
      duration: const Duration(milliseconds: 160),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _rotation.reduceMotion = reduced;
  }

  @override
  void dispose() {
    _open.removeListener(_syncOverlay);
    _rotation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final w = widget;
    final activeIcon = _expanded && w.icon != AetherIcons.add
        ? w.closeIcon
        : w.icon;
    return OverlayPortal(
      controller: _overlay,
      overlayChildBuilder: (_) => Stack(
        children: [
          CompositedTransformFollower(
            link: _link,
            showWhenUnlinked: false,
            targetAnchor: Alignment.topRight,
            followerAnchor: Alignment.bottomRight,
            offset: const Offset(0, -10),
            child: ListenableBuilder(
              listenable: _open,
              builder: (_, _) {
                final t = _open.value.clamp(0.0, 1.15);
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: 8,
                  children: [
                    for (var i = 0; i < w.items.length; i++)
                      _FabMenuPill(
                        item: w.items[i],
                        progress:
                            ((t -
                                        math.min(
                                          .85,
                                          (w.items.length - 1 - i) * .10,
                                        )) /
                                    math.max(
                                      .15,
                                      1 - (w.items.length - 1 - i) * .10,
                                    ))
                                .clamp(0.0, 1.0),
                        colors: c,
                        onActivate: () {
                          _feedback(AetherHapticStyle.selection);
                          _setExpanded(false);
                          w.items[i].onPressed();
                        },
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
      child: CompositedTransformTarget(
        link: _link,
        child: ListenableBuilder(
          listenable: _rotation,
          builder: (_, child) =>
              Transform.rotate(angle: _rotation.value, child: child),
          child: AetherFab(
            icon: activeIcon,
            variant: w.variant,
            tone: w.tone,
            onPressed: () => _setExpanded(!_expanded),
            semanticLabel: _expanded ? 'Close actions' : 'Open actions',
          ),
        ),
      ),
    );
  }
}

class _FabMenuPill extends StatefulWidget {
  const _FabMenuPill({
    required this.item,
    required this.progress,
    required this.colors,
    required this.onActivate,
  });
  final AetherFabMenuItem item;
  final double progress;
  final AetherColorPalette colors;
  final VoidCallback onActivate;
  @override
  State<_FabMenuPill> createState() => _FabMenuPillState();
}

class _FabMenuPillState extends State<_FabMenuPill> {
  bool _hover = false, _down = false;
  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final p = widget.progress;
    final danger = widget.item.tone == AetherTone.danger;
    final bg = danger ? c.dangerContainer : c.primaryContainer;
    final fg = danger ? c.onDangerContainer : c.onPrimaryContainer;
    const r = BorderRadius.all(Radius.circular(22));
    return IgnorePointer(
      ignoring: p < .1,
      child: Opacity(
        opacity: p.clamp(0.0, 1.0),
        child: Transform.scale(
          scale: .78 + .22 * p,
          alignment: Alignment.bottomRight,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _hover = true),
            onExit: (_) => setState(() {
              _hover = false;
              _down = false;
            }),
            child: GestureDetector(
              onTapDown: (_) => setState(() => _down = true),
              onTapUp: (_) => setState(() => _down = false),
              onTapCancel: () => setState(() => _down = false),
              onTap: widget.onActivate,
              child: AetherElevationShadow(
                elevation: 2,
                borderRadius: r,
                child: ClipRRect(
                  borderRadius: r,
                  child: ColoredBox(
                    color: bg,
                    child: AetherStateLayer(
                      hovered: _hover,
                      pressed: _down,
                      color: fg,
                      borderRadius: r,
                      child: SizedBox(
                        height: 44,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 8,
                            children: [
                              AetherIcon(widget.item.icon, size: 18, color: fg),
                              AetherText(
                                widget.item.label,
                                role: AetherTypeRole.labelLarge,
                                color: fg,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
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
