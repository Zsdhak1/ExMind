part of 'navigation.dart';

enum _Kind { rail, docked, floating, tabs }

class _TabSlotScope extends InheritedWidget {
  const _TabSlotScope({
    required this.selected,
    required this.hovered,
    required this.pressed,
    required this.tone,
    required this.enabled,
    required super.child,
  });

  final bool selected, hovered, pressed, enabled;
  final AetherTone tone;

  static _TabSlotScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_TabSlotScope>();

  @override
  bool updateShouldNotify(_TabSlotScope old) =>
      selected != old.selected ||
      hovered != old.hovered ||
      pressed != old.pressed ||
      tone != old.tone ||
      enabled != old.enabled;
}

Color _navAccent(AetherColorPalette c, AetherTone tone) =>
    tone == AetherTone.neutral ? c.onSurface : tone.resolve(c).base;

Color _navFocusColor(AetherColorPalette c, AetherTone tone) =>
    tone == AetherTone.neutral ? c.primary : tone.resolve(c).base;

Color _navContainer(
  AetherColorPalette c,
  AetherTone tone, {
  bool dockedPrimary = false,
}) => switch (tone) {
  AetherTone.neutral => c.surfaceContainerHighest,
  AetherTone.primary when dockedPrimary => c.secondaryContainer,
  _ => tone.resolve(c).container,
};

Color _navOnContainer(
  AetherColorPalette c,
  AetherTone tone, {
  bool dockedPrimary = false,
}) => switch (tone) {
  AetherTone.neutral => c.onSurface,
  AetherTone.primary when dockedPrimary => c.onSecondaryContainer,
  _ => tone.resolve(c).onContainer,
};

/// A fractional slot index lets both ends of a variable-width tab
/// interpolate continuously, including while the viewport is resized.
class _Strip extends StatefulWidget {
  const _Strip(
    this.kind,
    this.items,
    this.selected,
    this.change,
    this.builder, {
    this.compact = false,
    this.onDoubleTap,
    this.onReselected,
    this.enabled = true,
    this.itemEnabled,
    this.tone = AetherTone.primary,
    this.showActiveAccent = true,
    this.pillStyle = true,
    this.insetIndicator = true,
    this.dragToSwitch = true,
    this.isOverflowing = false,
    this.hapticEnabled = false,
    this.floatingRadius,
  });
  final _Kind kind;
  final List<Rect> items;
  final int selected;
  final ValueChanged<int> change;
  final ValueChanged<int>? onReselected;
  final Widget Function(int index, bool selected, bool hovered, bool pressed)
  builder;
  final bool compact,
      enabled,
      showActiveAccent,
      pillStyle,
      insetIndicator,
      dragToSwitch,
      isOverflowing,
      hapticEnabled;
  final List<bool>? itemEnabled;
  final AetherTone tone;
  final double? floatingRadius;
  final ValueChanged<int>? onDoubleTap;
  @override
  State<_Strip> createState() => _StripState();
}

class _StripState extends State<_Strip> {
  late final hover = AetherHoverIndicatorController(
    geometrySpec: AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: 680,
      dampingRatio: vertical ? 0.76 : 0.72,
    ),
  );
  final node = FocusNode();
  late final magnet = AetherMagneticController(
    maxOffsetX: vertical ? 1.8 : 2,
    maxOffsetY: vertical ? 1.2 : 1,
    pressedRetention: .45,
  );
  late final position = AetherSpringController(
    value: widget.selected.toDouble(),
  );
  final lift = AetherSpringController();
  bool get vertical => widget.kind == _Kind.rail;
  bool get tabs => widget.kind == _Kind.tabs;
  bool get navBar =>
      widget.kind == _Kind.docked || widget.kind == _Kind.floating;
  AetherSpringPair get follow => vertical
      ? AetherMotionTokens.railFollow
      : tabs
      ? AetherMotionTokens.tabFollow
      : AetherMotionTokens.navigationBarFollow;
  static final barLift = (
    enter: AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: 1600,
      dampingRatio: .65,
    ),
    exit: AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: 950,
      dampingRatio: .65,
    ),
  );
  AetherSpringPair get bloom =>
      vertical || tabs ? AetherMotionTokens.grabLift : barLift;
  double axis(Offset p) => vertical ? p.dy : p.dx;
  double center(int i) => axis(widget.items[i].center);
  bool _isEnabled(int i) =>
      widget.enabled &&
      i >= 0 &&
      i < widget.items.length &&
      (widget.itemEnabled == null ||
          (i < widget.itemEnabled!.length && widget.itemEnabled![i]));

  int _firstEnabled() {
    for (var i = 0; i < widget.items.length; i++) {
      if (_isEnabled(i)) return i;
    }
    return -1;
  }

  int _lastEnabled() {
    for (var i = widget.items.length - 1; i >= 0; i--) {
      if (_isEnabled(i)) return i;
    }
    return -1;
  }

  int _stepEnabled(int delta) {
    for (
      var i = widget.selected + delta;
      i >= 0 && i < widget.items.length;
      i += delta
    ) {
      if (_isEnabled(i)) return i;
    }
    return -1;
  }

  int _nearestEnabled(int idx) {
    if (widget.items.isEmpty) return -1;
    final clamped = idx.clamp(0, widget.items.length - 1);
    if (_isEnabled(clamped)) return clamped;
    for (var d = 1; d < widget.items.length; d++) {
      if (clamped - d >= 0 && _isEnabled(clamped - d)) return clamped - d;
      if (clamped + d < widget.items.length && _isEnabled(clamped + d)) {
        return clamped + d;
      }
    }
    return -1;
  }

  int? pointer;
  double origin = 0;
  int? _originIndex;
  int? preview;
  bool _dragging = false;
  bool _focused = false;
  int _hoveredIndex = -1;
  int _pressedIndex = -1;
  int? _lastTapIndex;
  Offset? _lastTapPos;
  Stopwatch? _tapClock;
  final selectedKey = GlobalKey();
  bool get _grabbedActive =>
      widget.enabled && (_dragging || _pressedIndex == widget.selected);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = AetherTheme.motionOf(context).reduceMotion;
    position.reduceMotion = reduced;
    lift.reduceMotion = reduced;
  }

  void drive(
    AetherSpringController spring,
    AetherSpringSpec spec,
    double target,
  ) {
    spring
      ..updateSpec(spec)
      ..animateTo(target);
  }

  @override
  void didUpdateWidget(_Strip old) {
    super.didUpdateWidget(old);
    if (old.items.length != widget.items.length ||
        old.selected != widget.selected) {
      reset();
      hover.pointerExit();
      magnet.exit();
      reveal();
    }
  }

  @override
  void initState() {
    super.initState();
    reveal();
  }

  void reveal() {
    if (!tabs && !vertical) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final item = selectedKey.currentContext;
      if (item == null || !mounted) return;
      final scroll = Scrollable.maybeOf(item)?.position;
      if (scroll != null && scroll.maxScrollExtent > 0) {
        scroll.ensureVisible(item.findRenderObject()!, alignment: .5);
      }
    });
  }

  @override
  void dispose() {
    node.dispose();
    magnet.dispose();
    hover.dispose();
    position.dispose();
    lift.dispose();
    super.dispose();
  }

  void _syncHoverPress() {
    final pressOnHover =
        widget.enabled &&
        !_dragging &&
        _pressedIndex >= 0 &&
        _pressedIndex == _hoveredIndex &&
        _pressedIndex != (preview ?? widget.selected) &&
        _isEnabled(_pressedIndex);
    hover.setPressed(pressOnHover);
  }

  void reset() {
    pointer = null;
    _originIndex = null;
    preview = null;
    _dragging = false;
    _pressedIndex = -1;
    hover.setDragging(false);
    hover.setPressed(false);
    drive(lift, bloom.exit, 0);
    drive(position, follow.exit, widget.selected.toDouble());
  }

  double _rubberBandEdge(double rawPos, int edge, double d, double span) {
    if (vertical || tabs) {
      final ref = vertical ? 64.0 : 80.0;
      final over = (d.abs() * span) / ref;
      final band = ref * ((over * 0.22) / (1.0 + over * 0.45));
      return edge + d.sign * (band / math.max(1.0, span));
    }
    return edge + d.sign * .26 * (1 - math.exp(-d.abs() / .45));
  }

  double fractional(double x) {
    final last = widget.items.length - 1;
    if (x < center(0) || x > center(last)) {
      final edge = x < center(0) ? 0 : last;
      final r = widget.items[edge];
      final span = vertical ? r.height : r.width;
      final d = (x - center(edge)) / span;
      return _rubberBandEdge(edge + d, edge, d, span);
    }
    for (var i = 1; i <= last; i++) {
      if (x <= center(i)) {
        return i - 1 + (x - center(i - 1)) / (center(i) - center(i - 1));
      }
    }
    return last.toDouble();
  }

  void _activate(int index) {
    if (!_isEnabled(index)) return;
    if (widget.hapticEnabled) {
      unawaited(AetherHaptics.shared.trigger(AetherHapticStyle.selection));
    }
    if (index == widget.selected) {
      widget.onReselected?.call(index);
    } else {
      widget.change(index);
    }
  }

  void move(DragUpdateDetails d) {
    if (!widget.enabled ||
        !widget.dragToSwitch ||
        widget.isOverflowing ||
        widget.items.length <= 1) {
      return;
    }
    if (pointer == null) return;
    final delta = axis(d.globalPosition) - origin;
    if (!_dragging && delta.abs() < 5) return;
    _lastTapIndex = null;
    final startIdx = _originIndex ?? widget.selected;
    final value = fractional(center(startIdx) + delta);
    final next = _nearestEnabled(value.round());
    if (!_dragging) {
      _dragging = true;
      hover.setDragging(true);
      hover.setPressed(false);
      drive(lift, bloom.enter, 1);
    }
    if (preview != next && next >= 0) setState(() => preview = next);
    drive(position, follow.enter, value);
  }

  void finish([bool cancel = false]) {
    final next = preview;
    final wasDragging = _dragging;
    setState(reset);
    if (!cancel && wasDragging && next != null && next != widget.selected) {
      _activate(next);
    }
  }

  Rect pill(int i) {
    final r = widget.items[i];
    return switch (widget.kind) {
      _Kind.rail => r.deflate(4),
      _Kind.tabs => widget.pillStyle ? r.deflate(widget.compact ? 2 : 4) : r,
      _Kind.docked => Rect.fromCenter(
        center: Offset(r.center.dx, 26),
        width: math.min(64, math.max(1, r.width - 4)),
        height: 32,
      ),
      _Kind.floating => Rect.fromCenter(
        center: r.center,
        width: math.min(84, math.max(1, r.width - 6)),
        height: r.height - 10,
      ),
    };
  }

  Rect hoverRectFor(int i) {
    final r = widget.items[i];
    if (tabs && !widget.pillStyle) {
      return Rect.fromLTWH(r.left, 2, r.width, math.max(0, r.height - 5));
    }
    return pill(i);
  }

  Widget active(
    Color color,
    Color accent,
    double radius,
    AetherSurfaceLab? lab,
  ) => ListenableBuilder(
    listenable: Listenable.merge([
      position,
      lift,
      magnet,
      ?lab?.pageLight?.scroll,
    ]),
    builder: (_, _) {
      final last = widget.items.length - 1;
      final v = position.value.clamp(0.0, last.toDouble());
      final r = Rect.lerp(pill(v.floor()), pill(v.ceil()), v - v.floor())!;
      final slot = widget.items[v.round()];
      final slotSpan = vertical ? slot.height : slot.width;
      final delta = (position.value - v) * slotSpan;
      final reduced = AetherTheme.motionOf(context).reduceMotion;
      final velPx = position.velocity.abs() * slotSpan;

      if (tabs && !widget.pillStyle) {
        final velNorm = reduced ? 0.0 : (velPx / 1800.0).clamp(0.0, 1.0);
        final sx = 1.0 + velNorm * 0.10;
        final sy = 1.0 - velNorm * 0.06;
        final inset = (widget.insetIndicator && r.width > 40) ? 10.0 : 0.0;
        final barW = math.max(12.0, r.width - inset * 2);
        final barH = _grabbedActive ? 3.5 : 3.0;
        final cx = r.center.dx + delta;
        return Positioned(
          left: cx - barW / 2,
          top: r.bottom - barH,
          width: barW,
          height: barH,
          child: Transform.scale(
            alignment: Alignment.bottomCenter,
            scaleX: sx,
            scaleY: sy,
            child: DecoratedBox(
              key: const ValueKey('aether.activePill'),
              decoration: BoxDecoration(
                color: accent,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(3),
                ),
              ),
            ),
          ),
        );
      }

      final grab = lift.value;
      final grow = tabs
          ? (widget.compact ? 4.0 : 10.0)
          : vertical
          ? 8.0
          : r.width * .045;
      final growY = tabs
          ? (widget.compact ? 4.0 : 10.0)
          : vertical
          ? 8.0
          : r.height * .045;
      final baseW = r.width + grab * grow;
      final baseH = r.height + grab * growY;
      final double sx, sy;
      if (vertical) {
        final velNorm = reduced ? 0.0 : (velPx / 1400.0).clamp(0.0, 1.0);
        sx = 1.0 - velNorm * 0.015;
        sy = 1.0 + velNorm * 0.08;
      } else {
        final velNorm = reduced ? 0.0 : (velPx / 1800.0).clamp(0.0, 1.0);
        sx = 1.0 + velNorm * 0.10;
        sy = 1.0 - velNorm * 0.06;
      }
      final w = baseW * sx;
      final h = baseH * sy;
      final centerPos =
          r.center +
          magnet.offset +
          Offset(vertical ? 0 : delta, vertical ? delta : 0);
      final rect = Rect.fromCenter(center: centerPos, width: w, height: h);
      final shadowRect = Rect.fromCenter(
        center:
            r.center +
            magnet.offset * 0.70 +
            Offset(vertical ? 0 : delta, vertical ? delta : 0),
        width: w,
        height: h,
      );
      final pillRadius = BorderRadius.circular(radius);
      final elevation = !widget.enabled
          ? 0
          : vertical
          ? (_dragging ? 3 : (_grabbedActive || grab > 0.01 ? 2 : 0))
          : tabs
          ? (_dragging ? 3 : (_grabbedActive ? 2 : 1))
          : 0;
      final showRailAccent =
          vertical && widget.showActiveAccent && widget.enabled;
      return Stack(
        clipBehavior: Clip.none,
        children: [
          if (lab == null && elevation > 0)
            Positioned.fromRect(
              rect: shadowRect,
              child: AetherElevationShadow(
                elevation: elevation,
                borderRadius: pillRadius,
              ),
            ),
          Positioned.fromRect(
            rect: rect,
            child: Opacity(
              opacity: widget.enabled ? 1.0 : 0.45,
              child: AetherSurfaceBox(
                key: const ValueKey('aether.activePill'),
                lab: lab,
                origin: rect.topLeft,
                borderRadius: pillRadius,
                fill: color,
                height: .65,
                travel: grab.clamp(0.0, 1.0),
                motion: magnet.offset,
                child: showRailAccent
                    ? Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          width: 3,
                          height: math.max(10, (h * 0.56).roundToDouble()),
                          decoration: BoxDecoration(
                            color: accent,
                            borderRadius: BorderRadius.circular(1.5),
                          ),
                        ),
                      )
                    : null,
              ),
            ),
          ),
        ],
      );
    },
  );

  void _handleTapUp(int i, TapUpDetails details) {
    if (!_isEnabled(i)) return;
    final onDouble = widget.onDoubleTap;
    if (onDouble != null &&
        _lastTapIndex == i &&
        _lastTapPos != null &&
        _tapClock != null &&
        _tapClock!.elapsed <= kDoubleTapTimeout &&
        (_lastTapPos! - details.globalPosition).distance <= kDoubleTapSlop) {
      _lastTapIndex = null;
      _lastTapPos = null;
      _tapClock = null;
      if (i != widget.selected) _activate(i);
      onDouble(i);
      return;
    }
    _lastTapIndex = i;
    _lastTapPos = details.globalPosition;
    _tapClock = GestureBinding.instance.samplingClock.stopwatch()..start();
    _activate(i);
  }

  Widget item(int i) {
    final enabled = _isEnabled(i);
    final current = i == widget.selected;
    final visual = i == (preview ?? widget.selected);
    final hovered = _hoveredIndex == i;
    final pressed = _pressedIndex == i && enabled;
    final canDrag =
        enabled &&
        widget.dragToSwitch &&
        !widget.isOverflowing &&
        widget.items.length > 1;
    final reduced = AetherTheme.motionOf(context).reduceMotion;
    final rawChild = widget.builder(i, visual, hovered, pressed);
    final Widget content;
    if (tabs) {
      content = _TabSlotScope(
        selected: visual,
        hovered: hovered,
        pressed: pressed,
        tone: widget.tone,
        enabled: enabled,
        child: rawChild,
      );
    } else {
      final unselectedPressed = enabled && !visual && pressed;
      final pressScaleTarget = unselectedPressed
          ? (vertical ? 0.965 : 0.95)
          : 1.0;
      final pressOpacityTarget = unselectedPressed
          ? (vertical ? 0.82 : 0.78)
          : 1.0;
      final animatedUnselected = AnimatedOpacity(
        opacity: enabled ? pressOpacityTarget : 0.45,
        duration: reduced
            ? Duration.zero
            : Duration(milliseconds: unselectedPressed ? 45 : 120),
        curve: Curves.easeOutCubic,
        child: AnimatedScale(
          scale: pressScaleTarget,
          duration: reduced
              ? Duration.zero
              : Duration(
                  milliseconds: unselectedPressed ? 45 : (vertical ? 140 : 120),
                ),
          curve: Curves.easeOutCubic,
          child: rawChild,
        ),
      );
      if (vertical || navBar) {
        final grabScaleFactor = vertical ? 0.035 : 0.04;
        final parallaxFactor = vertical ? 1.25 : 1.2;
        content = ListenableBuilder(
          listenable: Listenable.merge([lift, magnet]),
          child: animatedUnselected,
          builder: (_, child) {
            final shift = current
                ? magnet.offset * parallaxFactor
                : Offset.zero;
            final s = visual ? 1.0 + lift.value * grabScaleFactor : 1.0;
            return Transform.translate(
              offset: shift,
              child: Transform.scale(scale: s, child: child),
            );
          },
        );
      } else {
        content = animatedUnselected;
      }
    }

    return Semantics(
      selected: visual,
      button: true,
      enabled: enabled,
      child: MouseRegion(
        cursor: !enabled
            ? MouseCursor.defer
            : (_dragging
                  ? SystemMouseCursors.grabbing
                  : SystemMouseCursors.click),
        child: Listener(
          key: current ? selectedKey : null,
          onPointerDown: (e) {
            if (!enabled || e.buttons != kPrimaryButton) return;
            node.requestFocus();
            if (pointer == null) {
              pointer = e.pointer;
              origin = axis(e.position);
              _originIndex = i;
              setState(() => _pressedIndex = i);
              _syncHoverPress();
              if (current) drive(lift, bloom.enter, 1);
            }
          },
          onPointerCancel: (e) {
            if (e.pointer == pointer) finish(true);
          },
          onPointerUp: (e) {
            if (e.pointer == pointer && !_dragging) finish(true);
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: enabled ? (d) => _handleTapUp(i, d) : null,
            dragStartBehavior: DragStartBehavior.down,
            onHorizontalDragUpdate: canDrag && !vertical ? move : null,
            onVerticalDragUpdate: canDrag && vertical ? move : null,
            onHorizontalDragEnd: canDrag && !vertical ? (_) => finish() : null,
            onVerticalDragEnd: canDrag && vertical ? (_) => finish() : null,
            onHorizontalDragCancel: canDrag && !vertical
                ? () => finish(true)
                : null,
            onVerticalDragCancel: canDrag && vertical
                ? () => finish(true)
                : null,
            child: AetherMagneticRegion(
              controller: current && enabled ? magnet : null,
              enabled: enabled && !(tabs && !widget.pillStyle),
              maxOffsetX: vertical ? 1.8 : 2,
              maxOffsetY: vertical ? 1.2 : 1,
              pressedRetention: .45,
              child: content,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    final c = AetherTheme.colorsOf(context);
    final shapes = AetherTheme.shapesOf(context);
    final radius = tabs && widget.compact
        ? shapes.sm
        : vertical || tabs
        ? shapes.md
        : widget.kind == _Kind.floating
        ? math.max(12.0, math.min((widget.floatingRadius ?? 36) - 5, 31.0))
        : 16.0;
    final focusRadius = vertical
        ? shapes.sm
        : tabs
        ? shapes.md
        : widget.kind == _Kind.floating
        ? (widget.floatingRadius ?? 36)
        : shapes.md;
    final pillFill = _navContainer(
      c,
      widget.tone,
      dockedPrimary: widget.kind == _Kind.docked,
    );
    final accent = _navAccent(c, widget.tone);
    final focusColor = _navFocusColor(c, widget.tone);

    final lightAlpha = navBar ? 0.08 : 0.06;
    final darkAlpha = 0.08;
    final pressLightAlpha = navBar ? 0.12 : 0.10;
    final pressDarkAlpha = 0.12;
    final enterScale = vertical ? 0.96 : (tabs ? 0.94 : 1.0);
    final pressScale = vertical ? 0.975 : 0.96;
    final stretchX = tabs ? 0.06 : 0.0;
    final stretchY = vertical ? 0.05 : (tabs ? -0.04 : 0.0);
    final velDivisor = vertical ? 1400.0 : 1800.0;
    final pressDur = Duration(milliseconds: tabs ? 40 : 45);
    final showTabDividers = tabs && widget.pillStyle && widget.items.length > 1;

    return Focus(
      focusNode: node,
      onFocusChange: (v) {
        if (_focused != v) setState(() => _focused = v);
      },
      onKeyEvent: (_, e) {
        if (!widget.enabled || e is KeyUpEvent) return KeyEventResult.ignored;
        final key = e.logicalKey;
        if (key == LogicalKeyboardKey.home) {
          final first = _firstEnabled();
          if (first >= 0) _activate(first);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.end) {
          final last = _lastEnabled();
          if (last >= 0) _activate(last);
          return KeyEventResult.handled;
        }
        final step =
            key ==
                (vertical
                    ? LogicalKeyboardKey.arrowDown
                    : LogicalKeyboardKey.arrowRight)
            ? 1
            : key ==
                  (vertical
                      ? LogicalKeyboardKey.arrowUp
                      : LogicalKeyboardKey.arrowLeft)
            ? -1
            : 0;
        if (step == 0) return KeyEventResult.ignored;
        final next = _stepEnabled(step);
        if (next >= 0) _activate(next);
        return KeyEventResult.handled;
      },
      child: AetherFocusRing(
        focused: _focused,
        color: focusColor,
        borderRadius: BorderRadius.circular(focusRadius),
        gap: -shapes.focusRingWidth,
        width: shapes.focusRingWidth,
        child: _HoverSurface(
          widget.items,
          [for (var i = 0; i < widget.items.length; i++) item(i)],
          hoverRects: [
            for (var i = 0; i < widget.items.length; i++) hoverRectFor(i),
          ],
          enabledIndices: [
            for (var i = 0; i < widget.items.length; i++) _isEnabled(i),
          ],
          enabled: widget.enabled,
          selected: preview ?? widget.selected,
          controller: hover,
          radius: vertical
              ? shapes.sm
              : tabs
              ? (widget.compact ? shapes.sm : shapes.sm)
              : radius,
          lightAlpha: lightAlpha,
          darkAlpha: darkAlpha,
          pressLightAlpha: pressLightAlpha,
          pressDarkAlpha: pressDarkAlpha,
          enterScale: enterScale,
          pressScale: pressScale,
          velocityStretchX: stretchX,
          velocityStretchY: stretchY,
          velocityDivisor: velDivisor,
          scaleEnterDuration: const Duration(milliseconds: 160),
          scalePressDuration: pressDur,
          opacityEnterDuration: const Duration(milliseconds: 140),
          opacityPressDuration: pressDur,
          onHoveredChanged: (idx) {
            if (_hoveredIndex != idx) {
              setState(() => _hoveredIndex = idx);
              _syncHoverPress();
            }
          },
          background: Stack(
            clipBehavior: Clip.none,
            children: [
              if (showTabDividers)
                Positioned.fill(
                  child: _TabDividers(
                    items: widget.items,
                    pillRect: pill,
                    position: position,
                    hover: hover,
                  ),
                ),
              active(
                pillFill,
                accent,
                radius,
                AetherSurfaceLab.maybeOf(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TabDividers extends StatefulWidget {
  const _TabDividers({
    required this.items,
    required this.pillRect,
    required this.position,
    required this.hover,
  });
  final List<Rect> items;
  final Rect Function(int index) pillRect;
  final AetherSpringController position;
  final AetherHoverIndicatorController hover;

  @override
  State<_TabDividers> createState() => _TabDividersState();
}

class _TabDividersState extends State<_TabDividers> {
  late List<AetherTimedScalar> _opacities;
  bool _dark = true;
  bool _reduced = false;

  void _create() {
    _opacities = [
      for (var i = 0; i < math.max(0, widget.items.length - 1); i++)
        AetherTimedScalar(_dark ? 0.65 : 0.75),
    ];
  }

  void _sync([bool snap = false]) {
    final baseAlpha = _dark ? 0.65 : 0.75;
    final last = widget.items.length - 1;
    if (last <= 0) return;
    final v = widget.position.value.clamp(0.0, last.toDouble());
    final activeRect = Rect.lerp(
      widget.pillRect(v.floor()),
      widget.pillRect(v.ceil()),
      v - v.floor(),
    )!;
    final hoverRect = widget.hover.opacity > 0.01 ? widget.hover.rect : null;
    for (var i = 0; i < _opacities.length; i++) {
      final divX = (widget.items[i].right + widget.items[i + 1].left) * 0.5;
      final nearActive =
          divX >= activeRect.left - 6 && divX <= activeRect.right + 6;
      final nearHover =
          hoverRect != null &&
          divX >= hoverRect.left - 6 &&
          divX <= hoverRect.right + 6;
      final target = (nearActive || nearHover) ? 0.0 : baseAlpha;
      _opacities[i].reduceMotion = _reduced;
      if (snap) {
        _opacities[i].snapTo(target);
      } else {
        _opacities[i].animateTo(
          target,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOutCubic,
        );
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _create();
    widget.position.addListener(_sync);
    widget.hover.addListener(_sync);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dark = AetherTheme.colorsOf(context).scheme.brightness == Brightness.dark;
    _reduced = AetherTheme.motionOf(context).reduceMotion;
    _sync(true);
  }

  @override
  void didUpdateWidget(_TabDividers old) {
    super.didUpdateWidget(old);
    if (old.position != widget.position) {
      old.position.removeListener(_sync);
      widget.position.addListener(_sync);
    }
    if (old.hover != widget.hover) {
      old.hover.removeListener(_sync);
      widget.hover.addListener(_sync);
    }
    if (old.items.length != widget.items.length) {
      for (final o in _opacities) {
        o.dispose();
      }
      _create();
      _sync(true);
    } else {
      _sync();
    }
  }

  @override
  void dispose() {
    widget.position.removeListener(_sync);
    widget.hover.removeListener(_sync);
    for (final o in _opacities) {
      o.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final hairline = AetherTheme.layoutOf(context).hairline;
    return CustomPaint(
      painter: _TabDividersPainter(
        items: widget.items,
        opacities: _opacities,
        color: c.outlineVariant,
        hairline: hairline,
      ),
    );
  }
}

class _TabDividersPainter extends CustomPainter {
  _TabDividersPainter({
    required this.items,
    required this.opacities,
    required this.color,
    required this.hairline,
  }) : super(repaint: Listenable.merge(opacities));

  final List<Rect> items;
  final List<AetherTimedScalar> opacities;
  final Color color;
  final double hairline;

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < opacities.length && i + 1 < items.length; i++) {
      final a = opacities[i].value.clamp(0.0, 1.0);
      if (a <= 0.004) continue;
      final divX = ((items[i].right + items[i + 1].left) * 0.5).roundToDouble();
      final h = (size.height * 0.44).roundToDouble();
      final y = ((size.height - h) * 0.5).roundToDouble();
      canvas.drawRect(
        Rect.fromLTWH(divX, y, hairline, h),
        Paint()..color = color.withValues(alpha: color.a * a),
      );
    }
  }

  @override
  bool shouldRepaint(_TabDividersPainter old) =>
      old.items != items ||
      old.color != color ||
      old.hairline != hairline ||
      old.opacities != opacities;
}
