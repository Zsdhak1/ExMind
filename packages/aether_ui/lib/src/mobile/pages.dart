part of 'mobile.dart';

class AetherPageStackController extends ChangeNotifier {
  AetherPageStackController(Widget root) : _pages = [root];
  final List<Widget> _pages;
  List<Widget> get pages => List.unmodifiable(_pages);
  int get depth => _pages.length;
  void push(Widget page) {
    _pages.add(page);
    notifyListeners();
  }

  bool pop() {
    if (depth == 1) return false;
    _pages.removeLast();
    notifyListeners();
    return true;
  }
}

/// In declarative mode the owner removes the last page in [onPop].
class AetherPageStack extends StatefulWidget {
  const AetherPageStack({
    super.key,
    this.controller,
    this.pages,
    this.onPop,
    this.backgroundColor,
    this.swipeBackEnabled = true,
    this.keyboardBackEnabled = true,
    this.edgeSwipeWidth = 28,
    this.popThreshold = 0.35,
    this.underOpacityDrop = 0.0,
  }) : assert((controller == null) != (pages == null));
  final AetherPageStackController? controller;
  final List<Widget>? pages;
  final VoidCallback? onPop;
  final Color? backgroundColor;
  final bool swipeBackEnabled, keyboardBackEnabled;
  final double edgeSwipeWidth, popThreshold, underOpacityDrop;
  @override
  State<AetherPageStack> createState() => _PageStack();
}

class _PageStack extends State<AetherPageStack> {
  List<Widget> get pages => widget.controller?.pages ?? widget.pages!;
  late final depth = _spring(pages.length - 1.0)..addListener(settled);
  late List<Widget> cache = pages.toList();
  double _dragStartX = 0;
  bool _swipeActive = false;
  Stopwatch? _dragClock;

  @override
  void initState() {
    super.initState();
    widget.controller?.addListener(update);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    depth.reduceMotion = AetherTheme.motionOf(context).reduceMotion;
  }

  @override
  void didUpdateWidget(AetherPageStack old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller?.removeListener(update);
      widget.controller?.addListener(update);
    }
    sync();
  }

  void update() => setState(sync);
  void sync() {
    final next = pages;
    assert(next.isNotEmpty);
    cache = [...next, ...cache.skip(next.length)];
    depth.animateTo(next.length - 1.0);
    if (!depth.isAnimating) cache = next.toList();
  }

  void settled() {
    if (!_swipeActive && !depth.isAnimating && cache.length > pages.length) {
      setState(() => cache = pages.toList());
    }
  }

  void pop() {
    if (widget.controller == null) {
      widget.onPop?.call();
    } else {
      widget.controller!.pop();
    }
  }

  @override
  void dispose() {
    widget.controller?.removeListener(update);
    depth.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = pages.length - 1;
    final colors = AetherTheme.colorsOf(context);
    final color = widget.backgroundColor ?? colors.surface;
    final hairline = AetherTheme.layoutOf(context).hairline;
    final children = cache;
    return PopScope<Object?>(
      canPop: top == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && top > 0) pop();
      },
      child: Focus(
        canRequestFocus: false,
        onKeyEvent: (_, event) {
          if (!widget.keyboardBackEnabled ||
              top <= 0 ||
              event is! KeyDownEvent) {
            return KeyEventResult.ignored;
          }
          final k = event.logicalKey;
          if (k == LogicalKeyboardKey.escape ||
              (k == LogicalKeyboardKey.arrowLeft &&
                  HardwareKeyboard.instance.isAltPressed)) {
            pop();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        // Stack checks layout overflow only. Page translations occur during paint.
        child: ClipRect(
          child: LayoutBuilder(
            builder: (context, limits) {
              final width = math.max(1.0, limits.maxWidth);
              return Stack(
                fit: StackFit.expand,
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: ListenableBuilder(
                      listenable: depth,
                      builder: (_, _) {
                        final dv = depth.value;
                        final transitioning =
                            _swipeActive ||
                            (dv - dv.roundToDouble()).abs() > 0.001;
                        return Stack(
                          fit: StackFit.expand,
                          clipBehavior: Clip.none,
                          children: [
                            for (var i = 0; i < children.length; i++)
                              Builder(
                                builder: (_) {
                                  final diff = i - dv;
                                  final isUnder = diff < 0;
                                  final t = diff.abs().clamp(0.0, 1.0);
                                  final underAlpha =
                                      isUnder && widget.underOpacityDrop > 0
                                      ? math.max(
                                          0.0,
                                          1.0 - t * widget.underOpacityDrop,
                                        )
                                      : 1.0;
                                  final scrimAlpha = isUnder && transitioning
                                      ? (0.18 * (1.0 - t)).clamp(0.0, 0.18)
                                      : 0.0;
                                  final showEdge =
                                      !isUnder &&
                                      i > 0 &&
                                      transitioning &&
                                      diff.abs() < 1.0;
                                  Widget page = ColoredBox(
                                    color: color,
                                    child: children[i],
                                  );
                                  if (underAlpha < 1.0) {
                                    page = Opacity(
                                      opacity: underAlpha,
                                      child: page,
                                    );
                                  }
                                  if (scrimAlpha > 0.001 || showEdge) {
                                    page = Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        page,
                                        if (scrimAlpha > 0.001)
                                          IgnorePointer(
                                            child: ColoredBox(
                                              color: Colors.black.withValues(
                                                alpha: scrimAlpha,
                                              ),
                                            ),
                                          ),
                                        if (showEdge)
                                          Positioned(
                                            left: 0,
                                            top: 0,
                                            bottom: 0,
                                            width: hairline,
                                            child: IgnorePointer(
                                              child: ColoredBox(
                                                color: colors.outlineVariant
                                                    .withValues(alpha: 0.7),
                                              ),
                                            ),
                                          ),
                                      ],
                                    );
                                  }
                                  return Offstage(
                                    offstage: diff.abs() >= 1,
                                    child: TickerMode(
                                      enabled: diff.abs() < 1,
                                      child: ExcludeFocus(
                                        excluding: i != top,
                                        child: IgnorePointer(
                                          ignoring: i != top,
                                          child: FractionalTranslation(
                                            translation: Offset(
                                              diff * (isUnder ? .28 : 1),
                                              0,
                                            ),
                                            child: page,
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                  if (widget.swipeBackEnabled && top > 0)
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: widget.edgeSwipeWidth,
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onHorizontalDragStart: (d) {
                          _dragStartX = d.localPosition.dx;
                          _dragClock =
                              GestureBinding.instance.samplingClock.stopwatch()
                                ..start();
                          _swipeActive = false;
                        },
                        onHorizontalDragUpdate: (d) {
                          final dx = math.max(
                            0.0,
                            d.localPosition.dx - _dragStartX,
                          );
                          if (!_swipeActive && dx <= 6.0) return;
                          _swipeActive = true;
                          final prog = (dx / width).clamp(0.0, 1.0);
                          depth.snapTo(top - prog);
                        },
                        onHorizontalDragEnd: (d) {
                          final elapsed =
                              _dragClock?.elapsedMilliseconds ?? 9999;
                          _dragClock = null;
                          if (!_swipeActive) return;
                          final prog = (top - depth.value).clamp(0.0, 1.0);
                          final dx = prog * width;
                          final commit =
                              prog >= widget.popThreshold ||
                              (dx >= 36.0 && elapsed < 260);
                          _swipeActive = false;
                          if (commit) {
                            _tick(AetherHapticStyle.light);
                            pop();
                          } else {
                            depth.animateTo(top.toDouble());
                          }
                        },
                        onHorizontalDragCancel: () {
                          _dragClock = null;
                          if (!_swipeActive) return;
                          _swipeActive = false;
                          depth.animateTo(top.toDouble());
                        },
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

class AetherListDetailPane extends StatefulWidget {
  const AetherListDetailPane({
    super.key,
    required this.list,
    required this.detail,
    required this.showDetail,
    required this.onBack,
    this.listWidth = 320,
    this.minListWidth = 220,
    this.maxListWidth = 440,
    this.paneSpacing = 16,
    this.resizable = true,
    this.backgroundColor,
  });
  final Widget list, detail;
  final bool showDetail, resizable;
  final VoidCallback onBack;
  final double listWidth, minListWidth, maxListWidth, paneSpacing;
  final Color? backgroundColor;
  @override
  State<AetherListDetailPane> createState() => _ListDetailPaneState();
}

class _ListDetailPaneState extends State<AetherListDetailPane> {
  late double _listWidth = widget.listWidth;
  double _dragStartW = 0, _dragAccum = 0;
  bool _handleHovered = false, _handlePressed = false;

  @override
  void didUpdateWidget(AetherListDetailPane old) {
    super.didUpdateWidget(old);
    if (old.listWidth != widget.listWidth) {
      _listWidth = widget.listWidth;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = AetherTheme.of(context);
    final colors = theme.colors;
    final reduce = theme.motion.reduceMotion;
    final active = _handleHovered || _handlePressed;
    return LayoutBuilder(
      builder: (context, limits) {
        final metrics = AetherLayoutMetrics(width: limits.maxWidth);
        if (metrics.sizeClass != AetherWindowSizeClass.compact) {
          final effectiveW = math.max(
            math.min(widget.minListWidth, metrics.width * 0.4),
            math.min(
              _listWidth,
              math.min(widget.maxListWidth, metrics.width * 0.48),
            ),
          );
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: effectiveW, child: widget.list),
              if (widget.resizable)
                MouseRegion(
                  cursor: SystemMouseCursors.resizeColumn,
                  onEnter: (_) => setState(() => _handleHovered = true),
                  onExit: (_) => setState(() => _handleHovered = false),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragStart: (_) {
                      _dragStartW = effectiveW;
                      _dragAccum = 0;
                      setState(() => _handlePressed = true);
                    },
                    onHorizontalDragUpdate: (d) {
                      _dragAccum += d.delta.dx;
                      final upper = math.min(
                        widget.maxListWidth,
                        math.max(widget.minListWidth, metrics.width * 0.55),
                      );
                      setState(
                        () => _listWidth = (_dragStartW + _dragAccum)
                            .roundToDouble()
                            .clamp(widget.minListWidth, upper),
                      );
                    },
                    onHorizontalDragEnd: (_) =>
                        setState(() => _handlePressed = false),
                    onHorizontalDragCancel: () =>
                        setState(() => _handlePressed = false),
                    child: SizedBox(
                      width: math.max(8.0, widget.paneSpacing),
                      child: Center(
                        child: TweenAnimationBuilder<Color?>(
                          tween: ColorTween(
                            end: active
                                ? colors.onSurfaceVariant
                                : colors.outlineVariant,
                          ),
                          duration: reduce
                              ? Duration.zero
                              : const Duration(milliseconds: 120),
                          curve: Curves.easeOutCubic,
                          builder: (_, color, _) => Opacity(
                            opacity: active ? 0.95 : 0.65,
                            child: Container(
                              width: 4,
                              height: 28,
                              decoration: BoxDecoration(
                                color: color,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              else
                const AetherDivider(axis: Axis.vertical),
              Expanded(child: widget.detail),
            ],
          );
        }
        return AetherPageStack(
          onPop: widget.onBack,
          backgroundColor: widget.backgroundColor,
          underOpacityDrop: 0.35,
          pages: [
            widget.list,
            if (widget.showDetail)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: AetherIconButton(
                      icon: AetherIcons.arrowBack,
                      semanticLabel: 'Back',
                      onPressed: widget.onBack,
                    ),
                  ),
                  Expanded(child: widget.detail),
                ],
              ),
          ],
        );
      },
    );
  }
}
