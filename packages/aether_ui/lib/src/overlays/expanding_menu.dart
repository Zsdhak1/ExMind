part of 'overlays.dart';

/// A menu whose trigger becomes the heading of the revealed surface.
/// Keep the trigger width stable when the selected command changes its label.
class AetherExpandingMenu extends StatefulWidget {
  const AetherExpandingMenu({
    super.key,
    required this.label,
    required this.icon,
    required this.items,
    this.controller,
    this.onChanged,
    this.enabled = true,
    this.triggerWidth = 176,
    this.width = 246,
    this.connected = true,
    this.slowMotion = false,
    this.preferAbove = false,
  }) : assert(triggerWidth > 0 && width >= triggerWidth);
  final String label;
  final AetherIconName icon;
  final List<AetherMenuEntry> items;
  final AetherOverlayController? controller;
  final ValueChanged<bool>? onChanged;
  final double triggerWidth, width;
  final bool enabled, connected, slowMotion, preferAbove;

  @override
  State<AetherExpandingMenu> createState() => _ExpandingMenuState();
}

class _ExpandingMenuState extends State<AetherExpandingMenu> {
  final local = AetherOverlayController();
  final focus = FocusNode();
  bool expanded = false;
  bool _focused = false;
  bool _triggerHovered = false;
  bool _triggerPressed = false;
  bool? _lastAbove;
  AetherOverlayController get controller => widget.controller ?? local;

  @override
  void didUpdateWidget(AetherExpandingMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && oldWidget.enabled) {
      _triggerHovered = false;
      _triggerPressed = false;
    }
  }

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  Widget face(
    BuildContext context,
    double turn, {
    required bool above,
    bool enabled = true,
  }) {
    final c = AetherTheme.colorsOf(context);
    final instant = AetherTheme.motionOf(context).reduceMotion;
    final fg = enabled ? c.onPrimaryContainer : c.onSurfaceVariant;
    final currentKey = ValueKey((widget.label, widget.icon));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        spacing: 9,
        children: [
          Expanded(
            child: ClipRect(
              child: AnimatedSwitcher(
                duration: instant
                    ? Duration.zero
                    : Duration(milliseconds: widget.slowMotion ? 420 : 140),
                switchInCurve: const Interval(
                  .38,
                  1,
                  curve: Curves.easeOutCubic,
                ),
                switchOutCurve: const Interval(
                  .62,
                  1,
                  curve: Curves.easeInCubic,
                ),
                transitionBuilder: (child, progress) {
                  final incoming = child.key == currentKey;
                  final dy = incoming
                      ? (above ? -.55 : .55)
                      : (above ? .55 : -.55);
                  return FadeTransition(
                    opacity: progress,
                    child: SlideTransition(
                      position: Tween(
                        begin: Offset(0, dy),
                        end: Offset.zero,
                      ).animate(progress),
                      child: child,
                    ),
                  );
                },
                child: Row(
                  key: currentKey,
                  spacing: 9,
                  children: [
                    AetherIcon(widget.icon, size: 18, color: fg),
                    Expanded(
                      child: AetherText(
                        widget.label,
                        role: AetherTypeRole.labelLarge,
                        emphasized: true,
                        color: fg,
                        maxLines: 1,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Transform.rotate(
            angle: math.pi * (widget.preferAbove ? 1 - turn : turn),
            child: AetherIcon(AetherIcons.expandMore, size: 18, color: fg),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final h = AetherTheme.metricsOf(context).largeControlHeight;
    final pillRadius = BorderRadius.circular(h / 2);
    final lab = widget.enabled ? AetherSurfaceLab.maybeOf(context) : null;
    void open() {
      if (!widget.enabled) return;
      focus.requestFocus();
      controller.open();
    }

    return AetherOverlayAnchor(
      controller: controller,
      enabled: widget.enabled,
      kind: widget.connected
          ? AetherPopupKind.expandingMenu
          : AetherPopupKind.menu,
      layer: AetherOverlayLayer.menu,
      springTimeScale: widget.slowMotion ? 3 : 1,
      onChanged: (v) {
        setState(() => expanded = v);
        widget.onChanged?.call(v);
      },
      builder: (context, anchor, viewport, control) {
        if (!widget.connected) {
          return _menu(
            context,
            anchor,
            viewport,
            control,
            widget.items,
            widget.width,
            control.close,
            preferAbove: widget.preferAbove,
          );
        }
        return _expand(context, anchor, viewport, control);
      },
      child: Semantics(
        button: true,
        enabled: widget.enabled,
        expanded: expanded,
        excludeSemantics: expanded && widget.connected,
        child: CallbackShortcuts(
          bindings: widget.enabled
              ? {
                  const SingleActivator(LogicalKeyboardKey.arrowDown): open,
                  const SingleActivator(LogicalKeyboardKey.arrowUp): open,
                  const SingleActivator(LogicalKeyboardKey.enter): open,
                  const SingleActivator(LogicalKeyboardKey.numpadEnter): open,
                  const SingleActivator(LogicalKeyboardKey.space): open,
                }
              : const {},
          child: SizedBox(
            width: widget.triggerWidth,
            height: h,
            child: AetherFocusRing(
              focused:
                  _focused && widget.enabled && !(expanded && widget.connected),
              borderRadius: pillRadius,
              child: Focus(
                focusNode: focus,
                canRequestFocus: widget.enabled,
                onFocusChange: (value) => setState(() => _focused = value),
                child: MouseRegion(
                  cursor: widget.enabled
                      ? SystemMouseCursors.click
                      : SystemMouseCursors.basic,
                  onEnter: (_) {
                    if (widget.enabled) setState(() => _triggerHovered = true);
                  },
                  onExit: (_) {
                    if (_triggerHovered) {
                      setState(() => _triggerHovered = false);
                    }
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: widget.enabled
                        ? (_) => setState(() => _triggerPressed = true)
                        : null,
                    onTapUp: widget.enabled
                        ? (_) => setState(() => _triggerPressed = false)
                        : null,
                    onTapCancel: () {
                      if (_triggerPressed) {
                        setState(() => _triggerPressed = false);
                      }
                    },
                    onTap: widget.enabled ? open : null,
                    child: AetherSurfaceBox(
                      lab: lab,
                      borderRadius: pillRadius,
                      fill: widget.enabled
                          ? c.primaryContainer
                          : c.surfaceContainerHighest,
                      travel: _triggerPressed ? -0.8 : 0.0,
                      child: AetherStateLayer(
                        hovered: _triggerHovered && !expanded && widget.enabled,
                        pressed: _triggerPressed && !expanded && widget.enabled,
                        color: c.onPrimaryContainer,
                        borderRadius: pillRadius,
                        child: face(
                          context,
                          0,
                          above: _lastAbove ?? widget.preferAbove,
                          enabled: widget.enabled,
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

  Widget _expand(
    BuildContext context,
    Rect anchor,
    Size viewport,
    AetherOverlayController control,
  ) {
    final owner = control._owner!;
    final c = AetherTheme.colorsOf(context);
    final metrics = AetherTheme.metricsOf(context);
    final shapes = AetherTheme.shapesOf(context);
    final safe = MediaQuery.paddingOf(context);
    final top = safe.top + 8,
        bottom =
            viewport.height -
            safe.bottom -
            MediaQuery.viewInsetsOf(context).bottom -
            8;
    final left = safe.left + 8, right = viewport.width - safe.right - 8;
    final wanted = math.min(
      440.0,
      12 +
          widget.items.fold<double>(0, (v, item) => v + _stride(item, metrics)),
    );
    final before = anchor.top - top, after = bottom - anchor.bottom;
    final above = widget.preferAbove
        ? before >= wanted || before > after
        : after < wanted && before > after;
    _lastAbove = above;
    final extent = math.max(0.0, math.min(wanted, above ? before : after));
    final fullWidth = math.min(widget.width, math.max(0.0, right - left));
    final x = anchor.left.clamp(left, math.max(left, right - fullWidth));
    final resting = anchor.height / 2;
    final shadows = AetherTheme.elevationOf(context)
        .shadows(3, color: c.shadow);
    // The list retains its final constraints. Reveal with a moving clip, so
    // labels never squeeze, wrap or slide under the pointer during animation.
    final lab = AetherSurfaceLab.maybeOf(context);
    final bodyBg = c.scheme.brightness == Brightness.dark
        ? c.surfaceContainerHigh
        : c.surfaceContainerLowest;
    return ListenableBuilder(
      listenable: Listenable.merge([
        owner.width,
        owner.height,
        ?lab?.pageLight?.scroll,
      ]),
      child: RepaintBoundary(
        child: _Rows(widget.items, control, control.close),
      ),
      builder: (_, rows) {
        final w = owner.width.value.clamp(0.0, 1.0);
        final h = owner.height.value.clamp(0.0, 1.04);
        final t = h.clamp(0.0, 1.0);
        final revealOpacity = ((t * .65 + w * .35 - .12) / .38).clamp(0.0, 1.0);
        final dx = anchor.left + (x - anchor.left) * w;
        final width = anchor.width + (fullWidth - anchor.width) * w;
        final revealed = math.min(
          extent * h,
          math.max(0.0, above ? before : after),
        );
        final height = anchor.height + revealed;
        final radius = BorderRadius.circular(
          resting + (shapes.lg - resting) * w,
        );
        final top = above ? anchor.top - revealed : anchor.top;
        final surface = DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(
              color: c.outlineVariant.withValues(alpha: c.outlineVariant.a * t),
            ),
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: Listener(
              behavior: HitTestBehavior.opaque,
              child: ColoredBox(
                color: bodyBg,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: x - dx,
                      width: fullWidth,
                      top: above ? null : anchor.height,
                      bottom: above ? anchor.height : null,
                      height: extent,
                      child: Opacity(opacity: revealOpacity, child: rows),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      top: above ? null : anchor.height,
                      bottom: above ? anchor.height : null,
                      height: 1,
                      child: IgnorePointer(
                        child: ColoredBox(
                          color: c.outlineVariant.withValues(
                            alpha: c.outlineVariant.a * .45 * t,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      top: above ? null : 0,
                      bottom: above ? 0 : null,
                      height: anchor.height,
                      child: _ExpandedHeading(
                        color: c.primaryContainer,
                        stateColor: c.onPrimaryContainer,
                        onTap: control.close,
                        child: face(context, above ? -t : t, above: above),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: dx,
              top: top,
              width: width,
              height: height,
              child: AetherSurfaceBox(
                lab: lab,
                origin: Offset(dx, top),
                borderRadius: radius,
                fill: bodyBg,
                height: 1.6,
                travel: t - 1,
                boxShadow: lab != null
                    ? null
                    : [
                        for (final s in shadows)
                          BoxShadow.lerp(null, s, t * .78)!,
                      ],
                child: surface,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ExpandedHeading extends StatefulWidget {
  const _ExpandedHeading({
    required this.color,
    required this.stateColor,
    required this.onTap,
    required this.child,
  });
  final Color color, stateColor;
  final VoidCallback onTap;
  final Widget child;

  @override
  State<_ExpandedHeading> createState() => _ExpandedHeadingState();
}

class _ExpandedHeadingState extends State<_ExpandedHeading> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) => Semantics(
    key: const ValueKey('expanded-heading'),
    button: true,
    expanded: true,
    onTap: widget.onTap,
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: ColoredBox(
          color: widget.color,
          child: AetherStateLayer(
            hovered: _hovered,
            pressed: _pressed,
            color: widget.stateColor,
            child: widget.child,
          ),
        ),
      ),
    ),
  );
}
