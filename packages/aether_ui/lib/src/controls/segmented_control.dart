part of 'controls.dart';

@immutable
class AetherSegment<T> {
  const AetherSegment({
    required this.value,
    required this.label,
    this.icon,
    this.enabled = true,
  });
  final T value;
  final String label;
  final bool enabled;
  final AetherIconName? icon;
}

class AetherSegmentedControl<T> extends StatefulWidget {
  const AetherSegmentedControl({
    super.key,
    required this.segments,
    required this.value,
    required this.onChanged,
    this.size = AetherControlSize.standard,
    this.focusNode,
    this.dynamicLift,
    this.expand = true,
  });
  final List<AetherSegment<T>> segments;
  final T value;
  final ValueChanged<T>? onChanged;
  final AetherControlSize size;
  final FocusNode? focusNode;

  /// Vary shadow depth and surface illumination as the selection is lifted
  /// and dragged. When null, follows [AetherPerformanceProfile.dynamicLiftEnabled].
  final bool? dynamicLift;

  /// Expand to fill available width when true; size tightly to segment
  /// contents when false.
  final bool expand;
  @override
  State<AetherSegmentedControl<T>> createState() => _SegmentState<T>();
}

class _SegmentState<T> extends State<AetherSegmentedControl<T>>
    with _Springs<AetherSegmentedControl<T>> {
  final hover = AetherHoverIndicatorController(hideOnSelected: true);
  final mag = AetherMagneticController(
    maxOffsetX: 2.2,
    maxOffsetY: 1.2,
    pressedRetention: .45,
  );
  final owned = FocusNode();
  final detent = _MovingDetent();
  int? mouseDrag;
  FocusNode get node => widget.focusNode ?? owned;
  int get selected =>
      widget.segments.indexWhere((s) => s.value == widget.value);
  bool get enabled =>
      widget.onChanged != null && widget.segments.any((s) => s.enabled);
  late final position = spring(selected.toDouble()), lift = spring();
  late final dragDepth = spring();
  final _tintOpacity = AetherTimedScalar(0);
  final _glowOpacity = AetherTimedScalar(0);
  final _topSpecularOpacity = AetherTimedScalar(.85);
  final _capsuleBorderColor = AetherTimedColor(Colors.transparent);
  final List<AetherTimedScalar> _dividerOpacities = [];
  late final flexY = spring();
  int pressed = -1, preview = -1, _hoveredSeg = -1;
  double start = 0, startY = 0;
  double _lastCellWidth = 1.0;
  Offset? pointer;
  Offset _lastGlowLocal = Offset.zero;
  bool _colorsPrimed = false;
  bool _dynamicLift = true;
  bool get dragging => hover.dragging;
  AetherDepth? feel;
  AetherSpringPair get follow =>
      feel?.follow ?? AetherMotionTokens.segmentedFollow;
  AetherSpringPair get grip => feel?.grip ?? AetherMotionTokens.grabLift;
  double get cell =>
      math.max(1.0, (context.size!.width - 6) / widget.segments.length);
  int index(double x) =>
      ((x - 3) / cell).floor().clamp(0, widget.segments.length - 1);

  void _syncDividerCount() {
    final target = math.max(0, widget.segments.length - 1);
    while (_dividerOpacities.length > target) {
      _dividerOpacities.removeLast().dispose();
    }
    while (_dividerOpacities.length < target) {
      final idx = _dividerOpacities.length;
      final hidden =
          (position.value - idx).abs() < .72 ||
          (position.value - (idx + 1)).abs() < .72;
      _dividerOpacities.add(
        AetherTimedScalar(hidden ? 0.0 : .75)..reduceMotion = reduced,
      );
    }
  }

  void _updateDividers({bool snap = false}) {
    final hoverRect = hover.rect;
    final showHover = hover.primed && !dragging && hoverRect != null;
    final hoverPos = showHover
        ? ((hoverRect.center.dx - 3) / math.max(1.0, _lastCellWidth)) - .5
        : -99.0;
    for (var i = 0; i < _dividerOpacities.length; i++) {
      final hidden =
          (position.value - i).abs() < .72 ||
          (position.value - (i + 1)).abs() < .72 ||
          (showHover &&
              ((hoverPos - i).abs() < .65 || (hoverPos - (i + 1)).abs() < .65));
      final target = hidden ? 0.0 : .75;
      if (snap) {
        _dividerOpacities[i].snapTo(target);
      } else {
        _dividerOpacities[i].animateTo(
          target,
          duration: const Duration(milliseconds: 120),
        );
      }
    }
  }

  void _setHoveredSeg(int idx) {
    if (_hoveredSeg == idx) return;
    if (mounted) {
      setState(() => _hoveredSeg = idx);
    } else {
      _hoveredSeg = idx;
    }
  }

  @override
  void initState() {
    super.initState();
    assert(selected >= 0, 'Provide at least one segment and a matching value');
    position.addListener(_updateDividers);
    hover.addListener(_updateDividers);
    _syncDividerCount();
    _updateDividers(snap: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final suppressed = AetherTheme.modalityOf(context).hoverSuppressed;
    final nextLift =
        widget.dynamicLift ??
        AetherTheme.performanceOf(context).dynamicLiftEnabled;
    if (_dynamicLift && (!enabled || !nextLift)) {
      dragDepth.snapTo(0);
    }
    _dynamicLift = nextLift;
    final depth = AetherSurfaceLab.maybeOf(context)?.feel;
    if (feel != null && (reduced || depth == null)) {
      detent.reset();
      flexY.snapTo(0);
    }
    feel = reduced ? null : depth;
    mag.configure(
      reduceMotion: reduced,
      hoverSuppressed: suppressed,
      depth: feel,
    );
    hover
      ..hoverSuppressed = suppressed
      ..reduceMotion = reduced;
    _tintOpacity.reduceMotion = reduced;
    _glowOpacity.reduceMotion = reduced;
    _topSpecularOpacity.reduceMotion = reduced;
    _capsuleBorderColor.reduceMotion = reduced;
    for (final d in _dividerOpacities) {
      d.reduceMotion = reduced;
    }
    if (suppressed) {
      pointer = null;
      _glowOpacity.snapTo(0);
      _hoveredSeg = -1;
    }
  }

  @override
  void didUpdateWidget(AetherSegmentedControl<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    assert(selected >= 0, 'Provide at least one segment and a matching value');
    if (oldWidget.segments.length != widget.segments.length) {
      _syncDividerCount();
      _updateDividers(snap: true);
      _release();
    } else if (!enabled) {
      _release();
    }
    final nextLift =
        widget.dynamicLift ??
        AetherTheme.performanceOf(context).dynamicLiftEnabled;
    if (_dynamicLift && (!enabled || !nextLift)) {
      dragDepth.snapTo(0);
    }
    _dynamicLift = nextLift;
    if (!dragging) {
      position.drive(follow, false, selected.toDouble());
    }
    if (pointer != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _highlight();
      });
    }
  }

  @override
  void dispose() {
    position.removeListener(_updateDividers);
    hover.removeListener(_updateDividers);
    for (final d in _dividerOpacities) {
      d.dispose();
    }
    _tintOpacity.dispose();
    _glowOpacity.dispose();
    _topSpecularOpacity.dispose();
    _capsuleBorderColor.dispose();
    detent.reset();
    owned.dispose();
    hover.dispose();
    mag.dispose();
    super.dispose();
  }

  void _syncVisualStates() {
    final grabbed = enabled && (dragging || pressed == selected);
    final hoveredSelected =
        enabled &&
        !dragging &&
        !hover.hoverSuppressed &&
        pointer != null &&
        _hoveredSeg == selected;
    final dark =
        AetherTheme.colorsOf(context).scheme.brightness == Brightness.dark;
    final tintTarget = !enabled
        ? 0.0
        : dark
        ? (grabbed ? .12 : (dragging || hoveredSelected ? .08 : .04))
        : 0.0;
    final glowTarget = hoveredSelected && !grabbed ? (dark ? .16 : .18) : 0.0;
    final specularTarget = grabbed ? 1.0 : .85;
    final borderTarget = !enabled
        ? AetherTheme.colorsOf(context).outlineVariant
        : dark
        ? (grabbed
              ? const Color(0x60FFFFFF)
              : (hoveredSelected
                    ? const Color(0x52FFFFFF)
                    : const Color(0x3AFFFFFF)))
        : (grabbed
              ? const Color(0x2C000000)
              : (hoveredSelected
                    ? const Color(0x24000000)
                    : const Color(0x18000000)));
    if (!_colorsPrimed) {
      _colorsPrimed = true;
      _tintOpacity.snapTo(tintTarget);
      _glowOpacity.snapTo(glowTarget);
      _topSpecularOpacity.snapTo(specularTarget);
      _capsuleBorderColor.snapTo(borderTarget);
    } else {
      _tintOpacity.animateTo(
        tintTarget,
        duration: const Duration(milliseconds: 120),
      );
      _glowOpacity.animateTo(
        glowTarget,
        duration: const Duration(milliseconds: 140),
      );
      _topSpecularOpacity.animateTo(
        specularTarget,
        duration: const Duration(milliseconds: 100),
      );
      _capsuleBorderColor.animateTo(
        borderTarget,
        duration: const Duration(milliseconds: 120),
      );
    }
  }

  void _highlight() {
    final p = pointer;
    if (p == null || !enabled || dragging || !context.size!.contains(p)) {
      hover.pointerExit();
      hover.setPressed(false);
      mag.exit();
      _setHoveredSeg(-1);
      _syncVisualStates();
      return;
    }
    final i = index(p.dx);
    final rect = Rect.fromLTWH(3 + i * cell, 3, cell, context.size!.height - 6);
    _lastCellWidth = cell;
    hover
      ..pointerEnter()
      ..hover(i, rect, selected: i == selected || !widget.segments[i].enabled)
      ..setPressed(pressed == i && i != selected && !dragging);
    _setHoveredSeg(i);
    if (i == selected) {
      _lastGlowLocal = p - rect.topLeft;
      mag.track(_lastGlowLocal, rect.size);
    } else {
      mag.exit();
    }
    _syncVisualStates();
  }

  void _hover(PointerEvent e) {
    if (!hover.hoverSuppressed) {
      pointer = e.localPosition;
      _highlight();
    }
  }

  void _commit(int i) {
    if (i < 0 ||
        i >= widget.segments.length ||
        !enabled ||
        !widget.segments[i].enabled ||
        i == selected) {
      return;
    }
    _feedback();
    widget.onChanged!(widget.segments[i].value);
  }

  void _release() {
    detent.reset();
    mouseDrag = null;
    pressed = preview = -1;
    hover.setDragging(false);
    hover.setPressed(false);
    mag.pressed = false;
    lift.drive(grip, false);
    if (feel != null) flexY.drive(follow, false);
    if (_dynamicLift) dragDepth.drive(AetherMotionTokens.grabLift, false);
    position.drive(follow, false, selected.toDouble());
    _syncVisualStates();
  }

  void _end({bool cancel = false}) {
    if (pressed < 0) return;
    final i = dragging ? preview : pressed;
    setState(_release);
    if (!cancel) _commit(i);
    _highlight();
  }

  void _down(PointerDownEvent e) {
    if (e.buttons != kPrimaryButton) return;
    detent.reset();
    mouseDrag = feel != null && e.kind == PointerDeviceKind.mouse
        ? e.pointer
        : null;
    node.requestFocus();
    start = e.localPosition.dx;
    startY = e.localPosition.dy;
    final nextPressed = index(start);
    setState(() {
      pressed = nextPressed;
      if (pressed == selected) {
        lift.drive(grip, true);
        mag.pressed = true;
      } else {
        hover.setPressed(widget.segments[pressed].enabled);
      }
    });
    _syncVisualStates();
  }

  void _drag(Offset point) {
    if (pressed < 0) return;
    final dx = point.dx - start, dy = point.dy - startY;
    if (!dragging &&
        (feel == null ? dx.abs() <= 5 : dx.abs() < 1 && dy.abs() < 1)) {
      return;
    }
    if (!dragging) {
      hover.setDragging(true);
      hover.setPressed(false);
      if (_dynamicLift) {
        dragDepth.drive(AetherMotionTokens.grabLift, true);
      }
      mag.exit();
      lift.drive(grip, true);
      _syncVisualStates();
    }
    final raw = pressed + dx / cell;
    if (feel case final tuning?) {
      // Bounded vertical give; selection and hit tests remain horizontal.
      flexY.drive(follow, true, tuning.stretch(dy, 28));
    }
    final boundary = raw.clamp(0.0, widget.segments.length - 1.0);
    final over = raw - boundary;
    final goal = boundary + .22 * over / (1 + .45 * over.abs());
    var nearest = -1;
    for (var i = 0; i < widget.segments.length; i++) {
      if (widget.segments[i].enabled &&
          (nearest < 0 || (goal - i).abs() < (goal - nearest).abs())) {
        nearest = i;
      }
    }
    var target = goal;
    if (feel case final tuning?) {
      final moving = detent.track(
        raw,
        tuning.detent,
        widget.segments.length - 1,
        (stop) => position.drive(follow, false, stop),
        enabled: (i) => widget.segments[i].enabled,
      );
      target = over == 0
          ? tuning.engage(moving)
          : boundary + tuning.stretch(over * cell, cell * .42) / cell;
    }
    position.drive(follow, true, target);
    if (nearest != preview) setState(() => preview = nearest);
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (!enabled || event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.home) {
      for (var i = 0; i < widget.segments.length; i++) {
        if (widget.segments[i].enabled) {
          _commit(i);
          break;
        }
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.end) {
      for (var i = widget.segments.length - 1; i >= 0; i--) {
        if (widget.segments[i].enabled) {
          _commit(i);
          break;
        }
      }
      return KeyEventResult.handled;
    }
    var dir = _direction(key);
    if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown) {
      dir = -dir;
    }
    if (dir == 0) return KeyEventResult.ignored;
    for (
      var i = selected + dir;
      i >= 0 && i < widget.segments.length;
      i += dir
    ) {
      if (widget.segments[i].enabled) {
        _commit(i);
        break;
      }
    }
    return KeyEventResult.handled;
  }

  double _intrinsicWidth(BuildContext context, AetherMetrics m) {
    final style = AetherTheme.typographyOf(context)
        .style(AetherTypeRole.labelLarge);
    final padH = widget.size == AetherControlSize.small ? 10.0 : 12.0;
    final iconSize = widget.size == AetherControlSize.small ? 14.0 : 16.0;
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    double maxCell = widget.size.height(m) - 6;
    for (final s in widget.segments) {
      double textWidth = 0.0;
      if (s.label.isNotEmpty) {
        final painter = TextPainter(
          text: TextSpan(text: s.label, style: style),
          textDirection: direction,
          textScaler: scaler,
          maxLines: 1,
        )..layout();
        textWidth = painter.width.ceilToDouble();
        painter.dispose();
      }
      final iconWidth = s.icon == null
          ? 0.0
          : iconSize + (s.label.isNotEmpty ? 4.0 : 0.0);
      final cellWidth = padH * 2 + iconWidth + textWidth;
      if (cellWidth > maxCell) maxCell = cellWidth;
    }
    return 6.0 + maxCell * widget.segments.length;
  }

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context), m = AetherTheme.metricsOf(context);
    final dark = c.scheme.brightness == Brightness.dark;
    final elevation = AetherTheme.elevationOf(context);
    final shadow = elevation.shadows(enabled ? 1 : 0, color: c.shadow);
    final lab = AetherSurfaceLab.maybeOf(context);
    double amount() => lab?.handleLift(lift.value) ?? lift.value;
    Offset tug() => feel == null ? Offset.zero : Offset(0, flexY.value);
    Offset labelTravel(double width) {
      if (feel == null) return Offset.zero;
      final x = position.value;
      return Offset(
        (x - x.clamp(0.0, widget.segments.length - 1.0)) * width,
        flexY.value,
      );
    }

    final decorative = AetherTheme.performanceOf(context)
        .decorativeMotionEnabled;
    final depth = _dynamicLift && enabled && lab == null;
    final raised = depth ? elevation.shadows(2, color: c.shadow) : shadow;
    final moving = depth ? elevation.shadows(3, color: c.shadow) : shadow;
    final tint =
        depth && !AetherTheme.accessibilityOf(context).reduceTransparency;
    final r = BorderRadius.circular(12);
    final active = preview >= 0 ? preview : selected;
    final line = AetherTheme.layoutOf(context).hairline;
    final high = AetherTheme.of(context).contrastLevel >= .8;
    final trackHeight = widget.size.height(m);
    _syncVisualStates();

    Widget buildTrack(double width) {
      final cellW = math.max(1.0, (width - 6) / widget.segments.length);
      _lastCellWidth = cellW;
      return AetherFocusRing(
        borderRadius: r,
        child: Focus(
          focusNode: node,
          canRequestFocus: enabled,
          onKeyEvent: _key,
          child: MouseRegion(
            cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
            onEnter: _hover,
            onHover: _hover,
            onExit: (_) {
              pointer = null;
              _highlight();
            },
            child: Listener(
              onPointerDown: enabled ? _down : null,
              onPointerUp: (e) {
                if (e.pointer == mouseDrag) _end();
              },
              onPointerCancel: (_) => _end(cancel: true),
              onPointerMove: (e) {
                if (e.kind == PointerDeviceKind.mouse) {
                  pointer = e.localPosition;
                }
                if (e.pointer == mouseDrag) _drag(e.localPosition);
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                dragStartBehavior: DragStartBehavior.down,
                onTapUp: enabled ? (_) => _end() : null,
                onHorizontalDragUpdate: enabled
                    ? (d) {
                        if (mouseDrag == null) _drag(d.localPosition);
                      }
                    : null,
                onHorizontalDragEnd: enabled ? (_) => _end() : null,
                child: Container(
                  height: trackHeight,
                  width: width,
                  decoration: BoxDecoration(
                    borderRadius: r,
                    color: !enabled
                        ? c.surfaceContainer
                        : dark
                        ? c.surfaceContainerLowest
                        : c.surfaceContainerHigh,
                    border: high
                        ? Border.all(
                            width: line,
                            color: dark
                                ? const Color(0x1CFFFFFF)
                                : c.outlineVariant,
                            strokeAlign: BorderSide.strokeAlignOutside,
                          )
                        : null,
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    clipBehavior: Clip.none,
                    children: [
                      if (lab != null && lab.beveled)
                        CustomPaint(
                          painter: _Paint(
                            [?lab.pageLight?.scroll],
                            key: (lab, r),
                            (canvas, size) {
                              lab.rim(
                                canvas,
                                Path()..addRRect(r.toRRect(Offset.zero & size)),
                                anchor: context,
                                inset: true,
                              );
                            },
                          ),
                        ),
                      AetherHoverIndicatorLayer(
                        controller: hover,
                        borderRadius: BorderRadius.circular(9),
                        alpha: dark ? .08 : .065,
                        lightAlpha: .065,
                        darkAlpha: .08,
                        pressLightAlpha: .11,
                        pressDarkAlpha: .13,
                        enterScale: .94,
                        pressScale: .96,
                        velocityStretchX: .06,
                        velocityStretchY: -.04,
                        velocityDivisor: math.max(1.0, 16.0 * cellW),
                        scaleEnterDuration: const Duration(milliseconds: 160),
                        scalePressDuration: const Duration(milliseconds: 40),
                        opacityEnterDuration: const Duration(milliseconds: 140),
                        opacityPressDuration: const Duration(milliseconds: 40),
                        colorOverride: dark ? Colors.white : c.onSurface,
                      ),
                      CustomPaint(
                        painter: _Paint(
                          [
                            position,
                            lift,
                            mag,
                            hover,
                            _tintOpacity,
                            _glowOpacity,
                            _topSpecularOpacity,
                            _capsuleBorderColor,
                            ..._dividerOpacities,
                            ?lab?.preview,
                            ?lab?.pageLight?.scroll,
                            if (feel != null) flexY,
                            if (depth) dragDepth,
                          ],
                          key: (
                            widget.segments.length,
                            dark,
                            c.outlineVariant,
                            c.surfaceContainerHigh,
                            c.surfaceContainerHighest,
                            c.surfaceContainerLowest,
                            c.shadow,
                            line,
                            reduced,
                            feel != null,
                            depth,
                            lab,
                            enabled,
                            tint,
                            high,
                            decorative,
                            _lastGlowLocal,
                          ),
                          (canvas, size) {
                            final cw =
                                (size.width - 6) / widget.segments.length;
                            final ch = size.height - 6;
                            final divColor = dark
                                ? const Color(0x28FFFFFF)
                                : c.outlineVariant;
                            for (var i = 1; i < widget.segments.length; i++) {
                              final op = i - 1 < _dividerOpacities.length
                                  ? _dividerOpacities[i - 1].value
                                  : 0.0;
                              if (op <= .005) continue;
                              canvas.drawRect(
                                Rect.fromCenter(
                                  center: Offset(3 + cw * i, size.height / 2),
                                  width: line,
                                  height: (size.height * .44).roundToDouble(),
                                ),
                                Paint()
                                  ..color = divColor.withValues(
                                    alpha: divColor.a * op,
                                  ),
                              );
                            }
                            final v = reduced
                                ? 0.0
                                : math.min(1.0, position.velocity.abs() / 14);
                            final rect = Rect.fromCenter(
                              center:
                                  Offset(
                                    3 + cw * (position.value + .5),
                                    size.height / 2,
                                  ) +
                                  mag.offset +
                                  tug(),
                              width: (cw + 8 * amount()) * (1 + .1 * v),
                              height: (ch + 8 * amount()) * (1 - .06 * v),
                            );
                            final box = RRect.fromRectAndRadius(
                              rect,
                              const Radius.circular(9),
                            );
                            final grab = amount().clamp(0.0, 1.0);
                            final drag = depth
                                ? dragDepth.value.clamp(0.0, 1.0)
                                : 0.0;
                            final path = lab == null
                                ? null
                                : (Path()..addRRect(box));
                            final fill = !enabled
                                ? c.surfaceContainerHigh
                                : dark
                                ? c.surfaceContainerHighest
                                : c.surfaceContainerLowest;
                            if (lab != null) {
                              lab.cast(
                                canvas,
                                path!,
                                fill: fill,
                                anchor: context,
                                travel: grab,
                                motion:
                                    mag.offset +
                                    tug() * .6 +
                                    Offset(
                                      position.velocity.clamp(-16.0, 16.0) *
                                          .45,
                                      0,
                                    ),
                              );
                            } else if (depth) {
                              final base = box.shift(mag.offset * -.3);
                              for (var j = 0; j < shadow.length; j++) {
                                final layer = BoxShadow.lerp(
                                  BoxShadow.lerp(shadow[j], raised[j], grab),
                                  moving[j],
                                  drag,
                                )!;
                                canvas.drawRRect(
                                  base.shift(layer.offset),
                                  layer.toPaint(),
                                );
                              }
                            } else {
                              _shadow(canvas, box, shadow);
                            }
                            canvas.drawRRect(box, Paint()..color = fill);
                            lab?.rim(
                              canvas,
                              path!,
                              travel: grab,
                              anchor: context,
                            );
                            if (tint && !high) {
                              final tintAlpha = _tintOpacity.value;
                              if (dark && tintAlpha > .001) {
                                canvas.drawRRect(
                                  box,
                                  Paint()
                                    ..color = Colors.white.withValues(
                                      alpha: tintAlpha,
                                    ),
                                );
                              }
                            }
                            final glowAlpha = _glowOpacity.value;
                            if (decorative && glowAlpha > .005) {
                              final glowSize = math.min(
                                math.max(rect.width * .72, rect.height * 1.4),
                                rect.height * 2.2,
                              );
                              final safeMarginX = math.min(
                                rect.width * .5,
                                glowSize * .34,
                              );
                              final gx =
                                  rect.left +
                                  _lastGlowLocal.dx.clamp(
                                    safeMarginX,
                                    math.max(
                                      safeMarginX,
                                      rect.width - safeMarginX,
                                    ),
                                  );
                              final gy =
                                  rect.center.dy +
                                  (_lastGlowLocal.dy - rect.height * .5) * .30;
                              drawAetherSpecularGlow(
                                canvas,
                                rect,
                                BorderRadius.circular(9),
                                center: Offset(gx, gy),
                                radius: glowSize * .5,
                                opacity: glowAlpha,
                              );
                            }
                            if (enabled) {
                              final specColor = dark
                                  ? const Color(0x48FFFFFF)
                                  : const Color(0x66FFFFFF);
                              canvas.drawRect(
                                Rect.fromLTWH(
                                  rect.left + 4.5,
                                  rect.top + 1,
                                  math.max(0.0, rect.width - 9.0),
                                  line,
                                ),
                                Paint()
                                  ..color = specColor.withValues(
                                    alpha:
                                        specColor.a * _topSpecularOpacity.value,
                                  ),
                              );
                            }
                            if (high) {
                              _stroke(
                                canvas,
                                box,
                                _capsuleBorderColor.value,
                                line,
                              );
                            }
                          },
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(3),
                        child: Row(
                          children: [
                            for (final (i, s) in widget.segments.indexed)
                              Expanded(
                                child: Semantics(
                                  container: true,
                                  button: true,
                                  selected: i == selected,
                                  enabled: enabled && s.enabled,
                                  onTap: enabled && s.enabled
                                      ? () => _commit(i)
                                      : null,
                                  child: Builder(
                                    builder: (context) {
                                      final isActive = i == active;
                                      final isHoveredSeg =
                                          enabled &&
                                          s.enabled &&
                                          !dragging &&
                                          _hoveredSeg == i;
                                      final isPressedUnselected =
                                          enabled &&
                                          s.enabled &&
                                          !dragging &&
                                          !isActive &&
                                          pressed == i;
                                      final fgTarget = !enabled || !s.enabled
                                          ? c.outline
                                          : isActive || isHoveredSeg
                                          ? c.onSurface
                                          : c.onSurfaceVariant;
                                      final content = AetherAnimatedColor(
                                        color: fgTarget,
                                        duration: const Duration(
                                          milliseconds: 140,
                                        ),
                                        reduceMotion: reduced,
                                        builder: (_, fg, _) => Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          spacing: 4,
                                          children: [
                                            if (s.icon != null)
                                              AetherIcon(
                                                s.icon,
                                                filled: isActive,
                                                size:
                                                    widget.size ==
                                                        AetherControlSize.small
                                                    ? 14
                                                    : 16,
                                                color: fg,
                                              ),
                                            if (s.label.isNotEmpty)
                                              Flexible(
                                                child: Text(
                                                  s.label,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  maxLines: 1,
                                                  style:
                                                      AetherTheme.typographyOf(
                                                            context,
                                                          )
                                                          .style(
                                                            isActive
                                                                ? AetherTypeRole
                                                                      .labelLarge
                                                                : AetherTypeRole
                                                                      .bodyMedium,
                                                          )
                                                          .copyWith(color: fg),
                                                ),
                                              ),
                                          ],
                                        ),
                                      );
                                      final pressDur = reduced
                                          ? Duration.zero
                                          : Duration(
                                              milliseconds: isPressedUnselected
                                                  ? 45
                                                  : 120,
                                            );
                                      final animated = AnimatedOpacity(
                                        opacity: isPressedUnselected
                                            ? .78
                                            : 1.0,
                                        duration: pressDur,
                                        curve: Curves.easeOutCubic,
                                        child: isActive
                                            ? content
                                            : AnimatedScale(
                                                scale: isPressedUnselected
                                                    ? .95
                                                    : 1.0,
                                                duration: pressDur,
                                                curve: Curves.easeOutCubic,
                                                child: content,
                                              ),
                                      );
                                      return MotionTransform(
                                        motion: Listenable.merge([
                                          mag,
                                          lift,
                                          lab?.preview,
                                          if (feel != null) flexY,
                                          if (feel != null) position,
                                        ]),
                                        matrix: (size) => isActive
                                            ? centeredMatrix(
                                                size,
                                                1 + .045 * amount(),
                                                mag.offset * 1.3 +
                                                    labelTravel(size.width),
                                              )
                                            : Matrix4.identity(),
                                        child: animated,
                                      );
                                    },
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (widget.expand) {
      return LayoutBuilder(
        builder: (_, constraints) =>
            buildTrack(constraints.constrainWidth(220)),
      );
    }
    final intrinsic = _intrinsicWidth(context, m);
    return LayoutBuilder(
      builder: (_, constraints) => buildTrack(
        constraints.hasBoundedWidth
            ? math.min(intrinsic, constraints.maxWidth)
            : intrinsic,
      ),
    );
  }
}
