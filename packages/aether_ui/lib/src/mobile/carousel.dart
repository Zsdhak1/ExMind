part of 'mobile.dart';

class _Paging extends ScrollPhysics {
  const _Paging({super.parent});
  @override
  _Paging applyTo(ScrollPhysics? ancestor) =>
      _Paging(parent: buildParent(ancestor));
  @override
  SpringDescription get spring => SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: AetherSpringSpec.sheetSmooth.stiffness,
    ratio: 1,
  );
}

double _page(PageController c) =>
    c.hasClients && c.position.hasContentDimensions
    ? c.page ?? c.initialPage.toDouble()
    : c.initialPage.toDouble();
void _go(PageController c, int i, {bool reduceMotion = false}) {
  if (!c.hasClients) return;
  if (reduceMotion) {
    c.jumpToPage(i);
    return;
  }
  unawaited(
    c.animateToPage(
      i,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    ),
  );
}

class AetherCarousel extends StatefulWidget {
  const AetherCarousel({
    super.key,
    required this.children,
    this.controller,
    this.axis = Axis.horizontal,
    this.onChanged,
    this.showArrows = true,
    this.autoPlay = false,
    this.interval = const Duration(seconds: 4),
    this.peekWidth = 0,
    this.focusNode,
  });
  final List<Widget> children;
  final PageController? controller;
  final Axis axis;
  final ValueChanged<int>? onChanged;
  final bool showArrows, autoPlay;
  final Duration interval;
  final double peekWidth;
  final FocusNode? focusNode;
  @override
  State<AetherCarousel> createState() => _Carousel();
}

class _Carousel extends State<AetherCarousel> {
  final local = PageController();
  final _localFocus = FocusNode();
  PageController get pages => widget.controller ?? local;
  FocusNode get _focus => widget.focusNode ?? _localFocus;
  Timer? timer;
  bool active = false, scrolling = false, _focused = false;
  late int _currentIndex = (widget.controller?.initialPage ?? 0).clamp(
    0,
    math.max(0, widget.children.length - 1),
  );
  int _hoveredSlide = -1, _pressedSlide = -1;
  final pointers = <int>{};

  void _goTo(int index, {bool reduceMotion = false}) {
    final cnt = widget.children.length;
    if (cnt <= 0) return;
    final clamped = index.clamp(0, cnt - 1);
    _go(pages, clamped, reduceMotion: reduceMotion);
  }

  void schedule() {
    timer?.cancel();
    if (!active ||
        scrolling ||
        pointers.isNotEmpty ||
        !widget.autoPlay ||
        widget.children.length < 2) {
      return;
    }
    timer = Timer(widget.interval, () {
      if (!mounted || !pages.hasClients) return;
      _go(
        pages,
        (_page(pages).round() + 1) % widget.children.length,
        reduceMotion: AetherTheme.motionOf(context).reduceMotion,
      );
      schedule();
    });
  }

  @override
  void didUpdateWidget(AetherCarousel old) {
    super.didUpdateWidget(old);
    if (old.autoPlay != widget.autoPlay ||
        old.interval != widget.interval ||
        old.children.length != widget.children.length ||
        old.controller != widget.controller) {
      schedule();
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    local.dispose();
    _localFocus.dispose();
    super.dispose();
  }

  void up(PointerEvent e) {
    pointers.remove(e.pointer);
    schedule();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final reduce = AetherTheme.motionOf(context).reduceMotion;
    final horizontal = widget.axis == Axis.horizontal;
    final arrows =
        widget.showArrows &&
        !AetherTheme.modalityOf(context).hoverSuppressed &&
        widget.children.length > 1;
    final count = widget.children.length;
    return Focus(
      focusNode: _focus,
      onFocusChange: (v) => setState(() => _focused = v),
      onKeyEvent: (_, event) {
        if (event is KeyUpEvent || count <= 1) return KeyEventResult.ignored;
        final k = event.logicalKey;
        if (horizontal) {
          if (k == LogicalKeyboardKey.arrowLeft) {
            _goTo(_currentIndex - 1, reduceMotion: reduce);
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.arrowRight) {
            _goTo(_currentIndex + 1, reduceMotion: reduce);
            return KeyEventResult.handled;
          }
        } else {
          if (k == LogicalKeyboardKey.arrowUp) {
            _goTo(_currentIndex - 1, reduceMotion: reduce);
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.arrowDown) {
            _goTo(_currentIndex + 1, reduceMotion: reduce);
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: AetherFocusRing(
        focused: _focused,
        borderRadius: BorderRadius.circular(AetherTheme.of(context).shapes.md),
        child: AetherViewportActivity(
          margin: 0,
          onChanged: (v) {
            active = v;
            schedule();
          },
          child: Listener(
            onPointerDown: (e) {
              pointers.add(e.pointer);
              schedule();
            },
            onPointerUp: up,
            onPointerCancel: up,
            child: NotificationListener<ScrollNotification>(
              onNotification: (n) {
                if (n.depth == 0 &&
                    (n is ScrollStartNotification ||
                        n is ScrollEndNotification)) {
                  scrolling = n is ScrollStartNotification;
                  schedule();
                }
                return false;
              },
              child: Stack(
                fit: StackFit.expand,
                children: [
                  PageView.builder(
                    scrollBehavior: ScrollConfiguration.of(
                      context,
                    ).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
                    controller: pages,
                    scrollDirection: widget.axis,
                    physics: const _Paging(),
                    onPageChanged: (i) {
                      if (i != _currentIndex) {
                        setState(() => _currentIndex = i);
                        _tick(AetherHapticStyle.light);
                      }
                      widget.onChanged?.call(i);
                    },
                    itemCount: count,
                    itemBuilder: (_, i) => ListenableBuilder(
                      listenable: pages,
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: horizontal ? widget.peekWidth : 0,
                          vertical: horizontal ? 0 : widget.peekWidth,
                        ),
                        child: MouseRegion(
                          cursor: i != _currentIndex
                              ? SystemMouseCursors.click
                              : SystemMouseCursors.basic,
                          onEnter: (_) => setState(() => _hoveredSlide = i),
                          onExit: (_) {
                            if (_hoveredSlide == i) {
                              setState(() {
                                _hoveredSlide = -1;
                                if (_pressedSlide == i) _pressedSlide = -1;
                              });
                            }
                          },
                          child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onTapDown: i != _currentIndex
                                ? (_) => setState(() => _pressedSlide = i)
                                : null,
                            onTapUp: i != _currentIndex
                                ? (_) => setState(() => _pressedSlide = -1)
                                : null,
                            onTapCancel: i != _currentIndex
                                ? () => setState(() => _pressedSlide = -1)
                                : null,
                            onTap: i != _currentIndex
                                ? () => _goTo(i, reduceMotion: reduce)
                                : null,
                            child: _MobileTimedStateLayer(
                              hovered: _hoveredSlide == i && i != _currentIndex,
                              pressed: _pressedSlide == i && i != _currentIndex,
                              color: colors.onSurface,
                              borderRadius: BorderRadius.circular(18),
                              child: widget.children[i],
                            ),
                          ),
                        ),
                      ),
                      builder: (_, child) {
                        final d = (_page(pages) - i).abs().clamp(0.0, 1.0);
                        return Opacity(
                          opacity: 1 - .26 * d,
                          child: Transform.scale(
                            scale: 1 - .06 * d,
                            child: child,
                          ),
                        );
                      },
                    ),
                  ),
                  if (arrows)
                    for (final next in [false, true])
                      Align(
                        alignment: horizontal
                            ? (next
                                  ? Alignment.centerRight
                                  : Alignment.centerLeft)
                            : (next
                                  ? Alignment.bottomCenter
                                  : Alignment.topCenter),
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: AetherIconButton(
                            variant: AetherIconButtonVariant.tonal,
                            icon: horizontal
                                ? (next
                                      ? AetherIcons.chevronRight
                                      : AetherIcons.chevronLeft)
                                : (next
                                      ? AetherIcons.arrowDownward
                                      : AetherIcons.arrowUpward),
                            semanticLabel: next ? 'Next' : 'Previous',
                            onPressed:
                                (next
                                    ? _currentIndex + 1 < count
                                    : _currentIndex > 0)
                                ? () => _goTo(
                                    _currentIndex + (next ? 1 : -1),
                                    reduceMotion: reduce,
                                  )
                                : null,
                          ),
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

class AetherPageIndicator extends StatelessWidget {
  const AetherPageIndicator({
    super.key,
    required this.count,
    this.controller,
    this.index = 0,
    this.onChanged,
    this.axis = Axis.horizontal,
    this.interactive = true,
    this.showBackgroundPill = false,
    this.dotSize = 7,
    this.activeDotWidth = 22,
    this.spacing = 6,
  });
  final int count, index;
  final PageController? controller;
  final ValueChanged<int>? onChanged;
  final Axis axis;
  final bool interactive, showBackgroundPill;
  final double dotSize, activeDotWidth, spacing;
  @override
  Widget build(BuildContext context) {
    final c = controller;
    final theme = AetherTheme.of(context);
    final colors = theme.colors;
    final reduce = theme.motion.reduceMotion;
    final reduceTransparency = theme.accessibility.reduceTransparency;
    final hairline = AetherTheme.layoutOf(context).hairline;
    Widget dots(int selected) {
      final flex = Flex(
        direction: axis,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < count; i++)
            Semantics(
              button: interactive,
              selected: selected == i,
              label: 'Page ${i + 1} of $count',
              child: _Dot(
                selected: i == selected,
                axis: axis,
                interactive: interactive,
                dotSize: dotSize,
                activeDotWidth: activeDotWidth,
                spacing: spacing,
                onTap: interactive
                    ? () {
                        if (c != null) _go(c, i, reduceMotion: reduce);
                        onChanged?.call(i);
                      }
                    : null,
              ),
            ),
        ],
      );
      if (!showBackgroundPill || count <= 0) return flex;
      return DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surfaceContainerHigh.withValues(
            alpha: reduceTransparency ? 1.0 : 0.88,
          ),
          borderRadius: BorderRadius.circular(18),
          border: theme.contrastLevel >= 0.8
              ? Border.all(color: colors.outlineVariant, width: hairline)
              : null,
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: axis == Axis.horizontal ? 8 : 0,
            vertical: axis == Axis.horizontal ? 0 : 8,
          ),
          child: flex,
        ),
      );
    }

    return c == null
        ? dots(index)
        : ListenableBuilder(
            listenable: c,
            builder: (_, _) => dots(_page(c).round()),
          );
  }
}

class _Dot extends StatefulWidget {
  const _Dot({
    required this.selected,
    required this.axis,
    required this.interactive,
    required this.dotSize,
    required this.activeDotWidth,
    required this.spacing,
    this.onTap,
  });
  final bool selected, interactive;
  final Axis axis;
  final double dotSize, activeDotWidth, spacing;
  final VoidCallback? onTap;
  @override
  State<_Dot> createState() => _DotState();
}

class _DotState extends State<_Dot> with SingleTickerProviderStateMixin {
  late final _size = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
    value: widget.selected ? 1.0 : 0.0,
  );
  bool _hovered = false, _pressed = false;

  @override
  void didUpdateWidget(_Dot old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) {
      final reduce = AetherTheme.motionOf(context).reduceMotion;
      if (reduce) {
        _size.value = widget.selected ? 1.0 : 0.0;
      } else {
        unawaited(
          _size.animateTo(
            widget.selected ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _size.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final reduce = AetherTheme.motionOf(context).reduceMotion;
    final horizontal = widget.axis == Axis.horizontal;
    final targetColor = widget.selected ? c.primary : c.outlineVariant;
    return MouseRegion(
      cursor: widget.interactive
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.interactive
            ? (_) => setState(() => _pressed = true)
            : null,
        onTapUp: widget.interactive
            ? (_) => setState(() => _pressed = false)
            : null,
        onTapCancel: widget.interactive
            ? () => setState(() => _pressed = false)
            : null,
        onTap: widget.onTap,
        child: SizedBox.square(
          dimension: 36,
          child: Center(
            child: _MobileTimedStateLayer(
              hovered: widget.interactive && _hovered,
              pressed: widget.interactive && _pressed,
              color: c.primary,
              borderRadius: BorderRadius.circular(18),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: AnimatedBuilder(
                  animation: _size,
                  builder: (_, _) {
                    final dim =
                        widget.dotSize +
                        (widget.activeDotWidth - widget.dotSize) * _size.value;
                    return TweenAnimationBuilder<Color?>(
                      tween: ColorTween(end: targetColor),
                      duration: reduce
                          ? Duration.zero
                          : const Duration(milliseconds: 160),
                      curve: Curves.easeOutCubic,
                      builder: (_, color, _) => Container(
                        width: horizontal ? dim : widget.dotSize,
                        height: horizontal ? widget.dotSize : dim,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(
                            widget.dotSize * 0.5,
                          ),
                          color: color,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
