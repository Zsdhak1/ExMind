part of 'mobile.dart';

class AetherSwipeListItem extends StatefulWidget {
  const AetherSwipeListItem({
    super.key,
    required this.child,
    this.leadingActions = const [],
    this.trailingActions = const [],
    this.onFullLeading,
    this.onFullTrailing,
    this.actionWidth = 74,
    this.fullSwipeEnabled = true,
  }) : assert(actionWidth > 0);
  final Widget child;
  final List<Widget> leadingActions, trailingActions;
  final VoidCallback? onFullLeading, onFullTrailing;
  final double actionWidth;
  final bool fullSwipeEnabled;
  @override
  State<AetherSwipeListItem> createState() => _Swipe();
}

class _Swipe extends State<AetherSwipeListItem> {
  final x = _spring();
  double raw = 0, _restOffset = 0;
  bool armed = false,
      _fullArmed = false,
      _dragging = false,
      _hovered = false,
      _pressed = false;
  double width(double sign) =>
      (sign > 0 ? widget.leadingActions : widget.trailingActions).length *
      widget.actionWidth;
  VoidCallback? get full =>
      raw > 0 ? widget.onFullLeading : widget.onFullTrailing;

  double _fullThreshold(double w, double itemWidth) => w > 0
      ? math.min(math.max(w + 44, itemWidth * 0.48), itemWidth * 0.62)
      : 9999.0;

  void _settleTo(double target) {
    _restOffset = target;
    x.animateTo(target);
  }

  void move(double dx) {
    raw += dx;
    final w = width(raw);
    final itemW = context.size?.width ?? 320.0;
    final d = raw.abs();
    double visual;
    if (w <= 0) {
      visual = raw.sign * math.min(18.0, d * 0.22);
      armed = false;
      _fullArmed = false;
    } else if (d <= w) {
      visual = raw;
      final crossed = d >= w * 0.5;
      if (crossed && !armed) _tick();
      armed = crossed;
      _fullArmed = false;
    } else if (widget.fullSwipeEnabled && full != null) {
      visual = raw.sign * math.min(itemW * 0.72, w + (d - w) * 0.68);
      armed = true;
      final nowFull = visual.abs() >= _fullThreshold(w, itemW);
      if (nowFull && !_fullArmed) _tick(AetherHapticStyle.light);
      _fullArmed = nowFull;
    } else {
      visual = raw.sign * (w + 48 * (1 - math.exp(-(d - w) / 96)));
      armed = true;
      _fullArmed = false;
    }
    x.snapTo(visual);
  }

  void end(DragEndDetails details) {
    _dragging = false;
    final w = width(raw);
    final itemW = context.size?.width ?? 320.0;
    final fullThresh = _fullThreshold(w, itemW);
    if (widget.fullSwipeEnabled &&
        w > 0 &&
        full != null &&
        x.value.abs() >= fullThresh) {
      _fullArmed = false;
      _tick(AetherHapticStyle.impact);
      _settleTo(0);
      full!();
      return;
    }
    _fullArmed = false;
    final speed = details.velocity.pixelsPerSecond.dx * raw.sign;
    _settleTo(
      (armed && speed > -400 || speed > 400) && w > 0 ? raw.sign * w : 0,
    );
  }

  @override
  void dispose() {
    x.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    x.reduceMotion = AetherTheme.motionOf(context).reduceMotion;
    return ClipRect(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onHorizontalDragStart: (_) {
          raw = x.value;
          _dragging = true;
          final w = width(raw);
          armed = w > 0 && raw.abs() >= w * .5 && raw != 0;
          _fullArmed = false;
        },
        onHorizontalDragUpdate: (d) => move(d.delta.dx),
        onHorizontalDragEnd: end,
        onHorizontalDragCancel: () {
          _dragging = false;
          _fullArmed = false;
          _settleTo(_restOffset);
        },
        child: ListenableBuilder(
          listenable: x,
          child: widget.child,
          builder: (_, child) {
            final leading = x.value > 0;
            final trayW = width(x.value);
            return Stack(
              children: [
                if (x.value != 0 && trayW > 0)
                  Positioned(
                    top: 0,
                    bottom: 0,
                    left: leading ? 0 : null,
                    right: leading ? null : 0,
                    width: x.value.abs(),
                    child: ClipRect(
                      child: OverflowBox(
                        alignment: leading
                            ? Alignment.centerLeft
                            : Alignment.centerRight,
                        minWidth: trayW,
                        maxWidth: math.max(trayW, x.value.abs()),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final a
                                in leading
                                    ? widget.leadingActions
                                    : widget.trailingActions)
                              Expanded(
                                child: _SwipeActionSlot(
                                  onTriggered: () {
                                    _tick(AetherHapticStyle.selection);
                                    _settleTo(0);
                                  },
                                  child: a,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                Transform.translate(
                  offset: Offset(x.value, 0),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    onEnter: (_) => setState(() => _hovered = true),
                    onExit: (_) => setState(() {
                      _hovered = false;
                      _pressed = false;
                    }),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (_) => setState(() => _pressed = true),
                      onTapUp: (_) => setState(() => _pressed = false),
                      onTapCancel: () => setState(() => _pressed = false),
                      onTap: x.value == 0 ? null : () => _settleTo(0),
                      child: _MobileTimedStateLayer(
                        hovered: _hovered && !_dragging,
                        pressed: _pressed && !_dragging,
                        color: colors.onSurface,
                        child: IgnorePointer(
                          ignoring: x.value != 0,
                          child: child,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SwipeActionSlot extends StatefulWidget {
  const _SwipeActionSlot({required this.child, required this.onTriggered});
  final Widget child;
  final VoidCallback onTriggered;
  @override
  State<_SwipeActionSlot> createState() => _SwipeActionSlotState();
}

class _SwipeActionSlotState extends State<_SwipeActionSlot> {
  bool _hovered = false, _pressed = false;
  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: Listener(
        onPointerDown: (_) => setState(() => _pressed = true),
        onPointerUp: (_) {
          setState(() => _pressed = false);
          widget.onTriggered();
        },
        onPointerCancel: (_) => setState(() => _pressed = false),
        child: _MobileTimedStateLayer(
          hovered: _hovered,
          pressed: _pressed,
          color: colors.onPrimary,
          child: widget.child,
        ),
      ),
    );
  }
}

class AetherPullToRefresh extends StatefulWidget {
  const AetherPullToRefresh({
    super.key,
    required this.child,
    required this.onRefresh,
    this.threshold = 64,
    this.maxPull = 112,
    this.topMargin = 10,
  }) : assert(threshold > 0);
  final Widget child;
  final Future<void> Function() onRefresh;
  final double threshold, maxPull, topMargin;
  @override
  State<AetherPullToRefresh> createState() => _Refresh();
}

class _Refresh extends State<AetherPullToRefresh> {
  final y = _spring();
  late final _pillY = AetherSpringController(
    value: -44.0,
    spec: _mobileSpec(520, 0.78),
  );
  late final _pillScale = AetherSpringController(
    value: 0.65,
    spec: AetherSpringSpec.popoverSnappy,
  );
  bool refreshing = false,
      active = false,
      _armed = false,
      _manualDragging = false;
  double raw = 0, _dragDy = 0;

  double get _pullProgress => (raw / widget.threshold).clamp(0.0, 1.0);
  double get _contentShiftTarget => refreshing
      ? 48.0
      : (raw > 0.5 ? math.min(widget.maxPull * 0.55, raw * 0.55) : 0.0);
  double get _pillYTarget => refreshing
      ? widget.topMargin + 4.0
      : (raw > 2.0
            ? widget.topMargin +
                  math.min(widget.maxPull * 0.52, raw * 0.62) -
                  (1.0 - _pullProgress) * 14.0
            : -44.0);

  void _syncPill({bool snap = false}) {
    _pillY.updateSpec(
      _manualDragging ? _mobileSpec(1400, 0.90) : _mobileSpec(520, 0.78),
    );
    if (snap) {
      _pillY.snapTo(_pillYTarget);
    } else {
      _pillY.animateTo(_pillYTarget);
    }
    _pillScale.animateTo((refreshing || raw > 6.0) ? 1.0 : 0.65);
  }

  void pull(double delta) {
    if (refreshing) return;
    _manualDragging = true;
    _dragDy = math.max(0.0, _dragDy + delta);
    raw = widget.maxPull * (1.0 - math.exp(-_dragDy / 120.0));
    if (raw >= widget.threshold && !_armed) {
      _armed = true;
      _tick(AetherHapticStyle.light);
    } else if (raw < widget.threshold * 0.75) {
      _armed = false;
    }
    y.snapTo(_contentShiftTarget);
    _syncPill();
  }

  void cancel() {
    _manualDragging = false;
    _armed = false;
    raw = 0;
    _dragDy = 0;
    if (!refreshing) {
      y.animateTo(0);
      _syncPill();
    }
  }

  Future<void> release() async {
    if (refreshing || (raw == 0 && _dragDy == 0)) return;
    final shouldRefresh = _armed;
    _manualDragging = false;
    _armed = false;
    _dragDy = 0;
    if (!shouldRefresh) {
      raw = 0;
      y.animateTo(0);
      _syncPill();
      return;
    }
    raw = 0;
    _tick(AetherHapticStyle.impact);
    setState(() => refreshing = true);
    y.animateTo(48);
    _syncPill();
    try {
      await widget.onRefresh();
    } finally {
      if (mounted) {
        setState(() => refreshing = false);
        y.animateTo(0);
        _syncPill();
      }
    }
  }

  @override
  void dispose() {
    y.dispose();
    _pillY.dispose();
    _pillScale.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = AetherTheme.of(context);
    final colors = theme.colors;
    final reduce = theme.motion.reduceMotion;
    final hairline = AetherTheme.layoutOf(context).hairline;
    y.reduceMotion = reduce;
    _pillY.reduceMotion = reduce;
    _pillScale.reduceMotion = reduce;
    return AetherViewportActivity(
      margin: 0,
      onChanged: (v) {
        if (mounted) setState(() => active = v);
      },
      child: _TopPull(
        pull: pull,
        end: () => unawaited(release()),
        cancel: cancel,
        child: ClipRect(
          child: ListenableBuilder(
            listenable: Listenable.merge([y, _pillY, _pillScale]),
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(
                dragDevices: PointerDeviceKind.values.toSet(),
                physics: const AlwaysScrollableScrollPhysics(
                  parent: ClampingScrollPhysics(),
                ),
                overscroll: false,
              ),
              child: widget.child,
            ),
            builder: (_, child) {
              final progress = refreshing ? 1.0 : _pullProgress;
              final pillOpacity = (refreshing || raw > 2.0)
                  ? 1.0
                  : ((_pillY.value + 38.0) / 38.0).clamp(0.0, 1.0);
              return Stack(
                fit: StackFit.expand,
                children: [
                  Transform.translate(offset: Offset(0, y.value), child: child),
                  if (pillOpacity > 0.01)
                    Positioned(
                      top: _pillY.value,
                      left: 0,
                      right: 0,
                      child: IgnorePointer(
                        child: Center(
                          child: Opacity(
                            opacity: pillOpacity,
                            child: Transform.scale(
                              scale: _pillScale.value,
                              child: AetherElevationShadow(
                                elevation: 3,
                                borderRadius: BorderRadius.circular(19),
                                child: Container(
                                  width: 38,
                                  height: 38,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: colors.surfaceContainerHigh,
                                    border: theme.contrastLevel >= 0.8
                                        ? Border.all(
                                            color: (_armed || refreshing)
                                                ? colors.primary
                                                : colors.outlineVariant,
                                            width: hairline,
                                          )
                                        : null,
                                  ),
                                  child: Center(
                                    child: refreshing
                                        ? AetherBusyIndicator(
                                            size: 20,
                                            running: refreshing && active,
                                          )
                                        : Transform.rotate(
                                            angle:
                                                progress * 300 * math.pi / 180,
                                            child: AetherIcon(
                                              AetherIcons.refresh,
                                              size: 19,
                                              color: _armed
                                                  ? colors.primary
                                                  : colors.onSurfaceVariant,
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
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class AetherWheelPicker extends StatefulWidget {
  const AetherWheelPicker({
    super.key,
    required this.items,
    this.initialIndex = 0,
    this.onChanged,
    this.rowHeight = 38,
    this.visibleRows = 5,
    this.focusNode,
  }) : assert(rowHeight > 0 && visibleRows > 0);
  final List<String> items;
  final int initialIndex, visibleRows;
  final double rowHeight;
  final ValueChanged<int>? onChanged;
  final FocusNode? focusNode;
  @override
  State<AetherWheelPicker> createState() => _Wheel();
}

class _Wheel extends State<AetherWheelPicker> {
  late final controller = FixedExtentScrollController(
    initialItem: widget.initialIndex,
  );
  final _localFocus = FocusNode();
  FocusNode get _focus => widget.focusNode ?? _localFocus;
  late int _currentIndex = widget.initialIndex;
  bool _focused = false;
  int _hoveredRow = -1, _pressedRow = -1;

  void _selectIndex(int idx) {
    if (widget.items.isEmpty) return;
    final clamped = idx.clamp(0, widget.items.length - 1);
    final reduce = AetherTheme.motionOf(context).reduceMotion;
    if (controller.hasClients) {
      if (reduce) {
        controller.jumpToItem(clamped);
      } else {
        unawaited(
          controller.animateToItem(
            clamped,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    controller.dispose();
    _localFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = AetherTheme.of(context);
    final c = theme.colors;
    final dark = theme.brightness == Brightness.dark;
    final hairline = AetherTheme.layoutOf(context).hairline;
    final radius = theme.shapes.md;
    final frameBg = dark ? c.surfaceContainerHigh : c.surfaceContainerLowest;
    final frameH = widget.rowHeight * widget.visibleRows;
    final fadeH = math.min(frameH * 0.34, widget.rowHeight * 1.15);
    return Focus(
      focusNode: _focus,
      onFocusChange: (v) => setState(() => _focused = v),
      onKeyEvent: (_, event) {
        if (event is KeyUpEvent) return KeyEventResult.ignored;
        if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
          _selectIndex(_currentIndex - 1);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
          _selectIndex(_currentIndex + 1);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Listener(
        onPointerSignal: (event) {
          if (event is PointerScrollEvent && event.scrollDelta.dy != 0) {
            GestureBinding.instance.pointerSignalResolver.register(event, (_) {
              final step = event.scrollDelta.dy > 0 ? 1 : -1;
              _selectIndex(_currentIndex + step);
            });
          }
        },
        child: AetherFocusRing(
          focused: _focused,
          borderRadius: BorderRadius.circular(radius),
          child: Container(
            height: frameH,
            decoration: BoxDecoration(
              color: frameBg,
              borderRadius: BorderRadius.circular(radius),
              border: (_focused || theme.contrastLevel >= 0.8)
                  ? Border.all(
                      color: _focused ? c.primary : c.outlineVariant,
                      width: hairline,
                    )
                  : null,
            ),
            clipBehavior: Clip.hardEdge,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  height: math.max(24, widget.rowHeight - 4),
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: c.primaryContainer.withValues(
                      alpha: dark ? 0.45 : 0.72,
                    ),
                    borderRadius: BorderRadius.circular(
                      math.max(6, radius - 3),
                    ),
                  ),
                ),
                ScrollConfiguration(
                  behavior: ScrollConfiguration.of(context)
                      .copyWith(dragDevices: PointerDeviceKind.values.toSet()),
                  child: ListWheelScrollView.useDelegate(
                    controller: controller,
                    itemExtent: widget.rowHeight,
                    physics: const FixedExtentScrollPhysics(),
                    diameterRatio: 3,
                    onSelectedItemChanged: (i) {
                      _currentIndex = i;
                      _tick();
                      widget.onChanged?.call(i);
                    },
                    childDelegate: ListWheelChildBuilderDelegate(
                      childCount: widget.items.length,
                      builder: (context, i) => ListenableBuilder(
                        listenable: controller,
                        builder: (_, _) {
                          final distance =
                              (i -
                                      (controller.hasClients
                                          ? controller.offset / widget.rowHeight
                                          : widget.initialIndex))
                                  .abs();
                          return MouseRegion(
                            cursor: SystemMouseCursors.click,
                            onEnter: (_) => setState(() => _hoveredRow = i),
                            onExit: (_) {
                              if (_hoveredRow == i) {
                                setState(() {
                                  _hoveredRow = -1;
                                  if (_pressedRow == i) _pressedRow = -1;
                                });
                              }
                            },
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTapDown: (_) => setState(() => _pressedRow = i),
                              onTapUp: (_) => setState(() => _pressedRow = -1),
                              onTapCancel: () =>
                                  setState(() => _pressedRow = -1),
                              onTap: () {
                                _focus.requestFocus();
                                _selectIndex(i);
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                child: _MobileTimedStateLayer(
                                  hovered: _hoveredRow == i,
                                  pressed: _pressedRow == i,
                                  color: c.primary,
                                  borderRadius: BorderRadius.circular(
                                    math.max(6, radius - 3),
                                  ),
                                  child: Opacity(
                                    opacity: math.max(.28, 1 - .34 * distance),
                                    child: Transform.scale(
                                      scale: math.max(.84, 1 - .08 * distance),
                                      child: Center(
                                        child: Text(
                                          widget.items[i],
                                          style: TextStyle(
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                            color: distance < .5
                                                ? c.onPrimaryContainer
                                                : c.onSurface,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: fadeH,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            frameBg.withValues(alpha: 0.94),
                            frameBg.withValues(alpha: 0.0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  height: fadeH,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            frameBg.withValues(alpha: 0.0),
                            frameBg.withValues(alpha: 0.94),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
