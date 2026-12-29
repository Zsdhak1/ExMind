part of 'navigation.dart';

enum AetherDrawerEdge { left, right, top, bottom }

/// Wraps the trigger or workspace. The overlay anchor clips the sliding
/// panel and scrim together to the route bounds, independent of trigger size.
class AetherDrawer extends StatefulWidget {
  const AetherDrawer({
    super.key,
    required this.child,
    required this.drawer,
    this.controller,
    this.right = false,
    this.edge,
    this.width = 320,
    this.height = 320,
    this.edgeSwipe = true,
    this.swipeToClose = true,
    this.dismissOnOutsideClick = true,
    this.floating = false,
    this.resizable = false,
    this.minDrawerWidth = 260,
    this.maxDrawerWidth = 640,
    this.minDrawerHeight = 200,
    this.maxDrawerHeight = 560,
    this.title,
    this.subtitle,
    this.icon,
    this.tone = AetherTone.primary,
    this.showCloseButton = true,
    this.headerExtra,
    this.footer,
  }) : assert(width > 0),
       assert(height > 0);
  final Widget child, drawer;
  final Widget? headerExtra, footer;
  final AetherOverlayController? controller;
  final bool right,
      edgeSwipe,
      swipeToClose,
      dismissOnOutsideClick,
      floating,
      resizable,
      showCloseButton;
  final AetherDrawerEdge? edge;
  final double width,
      height,
      minDrawerWidth,
      maxDrawerWidth,
      minDrawerHeight,
      maxDrawerHeight;
  final String? title, subtitle;
  final AetherIconName? icon;
  final AetherTone tone;
  @override
  State<AetherDrawer> createState() => _DrawerState();
}

class _DrawerState extends State<AetherDrawer> {
  final local = AetherOverlayController();
  final _iconPop = AetherSpringController(
    value: 1.0,
    spec: AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: 620,
      dampingRatio: 0.56,
    ),
  );
  final _pillExtent = AetherTimedScalar(36.0);
  final _pillOpacity = AetherTimedScalar(0.55);
  late double _extent = _isHorizontalEdge ? widget.height : widget.width;
  bool _resizeHover = false;
  bool _resizing = false;

  AetherOverlayController get handle => widget.controller ?? local;
  AetherDrawerEdge get _edge =>
      widget.edge ??
      (widget.right ? AetherDrawerEdge.right : AetherDrawerEdge.left);
  bool get _isHorizontalEdge =>
      _edge == AetherDrawerEdge.top || _edge == AetherDrawerEdge.bottom;
  double get _sign => switch (_edge) {
    AetherDrawerEdge.left || AetherDrawerEdge.top => 1.0,
    AetherDrawerEdge.right || AetherDrawerEdge.bottom => -1.0,
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = AetherTheme.motionOf(context).reduceMotion;
    _iconPop.reduceMotion = reduced;
    _pillExtent.reduceMotion = reduced;
    _pillOpacity.reduceMotion = reduced;
  }

  @override
  void didUpdateWidget(AetherDrawer old) {
    super.didUpdateWidget(old);
    if (old.width != widget.width && !_isHorizontalEdge) {
      _extent = widget.width;
    } else if (old.height != widget.height && _isHorizontalEdge) {
      _extent = widget.height;
    }
  }

  @override
  void dispose() {
    _iconPop.dispose();
    _pillExtent.dispose();
    _pillOpacity.dispose();
    super.dispose();
  }

  void _syncPill() {
    final len = _resizing ? 56.0 : (_resizeHover ? 44.0 : 36.0);
    final op = _resizing ? 0.95 : (_resizeHover ? 0.85 : 0.55);
    _pillExtent.animateTo(
      len,
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,
    );
    _pillOpacity.animateTo(
      op,
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,
    );
  }

  BorderRadius _drawerRadius(AetherShapeTokens shapes) {
    final r = shapes.lg;
    if (widget.floating) return BorderRadius.circular(r);
    return switch (_edge) {
      AetherDrawerEdge.left => BorderRadius.horizontal(
        right: Radius.circular(r),
      ),
      AetherDrawerEdge.right => BorderRadius.horizontal(
        left: Radius.circular(r),
      ),
      AetherDrawerEdge.top => BorderRadius.vertical(bottom: Radius.circular(r)),
      AetherDrawerEdge.bottom => BorderRadius.vertical(top: Radius.circular(r)),
    };
  }

  Widget _buildHeader(
    BuildContext context,
    AetherColorPalette c,
    AetherOverlayController control,
  ) {
    final hasTitle = widget.title?.isNotEmpty ?? false;
    final hasSubtitle = widget.subtitle?.isNotEmpty ?? false;
    final hasIcon = widget.icon != null;
    final hasExtra = widget.headerExtra != null;
    if (!hasTitle && !hasSubtitle && !hasIcon && !hasExtra) {
      return const SizedBox.shrink();
    }
    final toneGroup = widget.tone == AetherTone.neutral
        ? AetherColorGroup(
            c.outlineVariant,
            c.onSurface,
            c.surfaceContainerHighest,
            c.onSurface,
          )
        : widget.tone.resolve(c);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Row(
            spacing: 12,
            children: [
              if (hasIcon)
                ListenableBuilder(
                  listenable: _iconPop,
                  builder: (_, child) =>
                      Transform.scale(scale: _iconPop.value, child: child),
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: toneGroup.container,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: AetherIcon(
                      widget.icon,
                      size: 19,
                      color: toneGroup.onContainer,
                    ),
                  ),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (hasTitle)
                      Text(
                        widget.title!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleLarge
                            ?.copyWith(color: c.onSurface),
                      ),
                    if (hasSubtitle)
                      Text(
                        widget.subtitle!,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: c.onSurfaceVariant),
                      ),
                  ],
                ),
              ),
              ?widget.headerExtra,
              if (widget.showCloseButton)
                AetherIconButton(
                  icon: AetherIcons.close,
                  semanticLabel: 'Close drawer',
                  size: AetherControlSize.small,
                  variant: AetherIconButtonVariant.standard,
                  onPressed: control.close,
                ),
            ],
          ),
        ),
        const AetherDivider(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final shapes = AetherTheme.shapesOf(context);
    final line = AetherTheme.layoutOf(context).hairline;
    final dark = c.scheme.brightness == Brightness.dark;
    final reduced = AetherTheme.motionOf(context).reduceMotion;
    final accent = widget.tone == AetherTone.neutral
        ? c.outlineVariant
        : widget.tone.resolve(c).base;

    return AetherOverlayAnchor(
      controller: handle,
      layer: AetherOverlayLayer.drawer,
      modal: true,
      dismissOnOutsideClick: widget.dismissOnOutsideClick,
      transitionDurations: (
        enter: const Duration(milliseconds: 280),
        exit: const Duration(milliseconds: 185),
      ),
      transitionCurves: (enter: Curves.easeOutQuint, exit: Curves.easeInCubic),
      onChanged: (open) {
        if (open) {
          if (reduced) {
            _iconPop.snapTo(1.0);
          } else {
            _iconPop
              ..snapTo(0.60)
              ..animateTo(1.0);
          }
        }
      },
      builder: (context, _, size, control) {
        final maxSpan = _isHorizontalEdge
            ? math.min(
                widget.maxDrawerHeight,
                math.max(widget.minDrawerHeight, size.height - 64),
              )
            : math.min(
                widget.maxDrawerWidth,
                math.max(widget.minDrawerWidth, size.width - 64),
              );
        final span = widget.resizable
            ? _extent.clamp(
                _isHorizontalEdge
                    ? widget.minDrawerHeight
                    : widget.minDrawerWidth,
                maxSpan,
              )
            : math.min(
                _isHorizontalEdge ? size.height : size.width,
                _isHorizontalEdge ? widget.height : widget.width,
              );
        final inset = widget.floating ? 12.0 : 0.0;
        final w = _isHorizontalEdge ? size.width : span;
        final h = _isHorizontalEdge ? span : size.height;
        final p = control.progress;
        final radius = _drawerRadius(shapes);
        final canSwipeClose =
            widget.swipeToClose && !_resizeHover && !_resizing;

        void onDragUpdate(DragUpdateDetails d) {
          final delta = _isHorizontalEdge ? d.delta.dy : d.delta.dx;
          p.snapTo((p.value + _sign * delta / math.max(1, span)).clamp(0, 1));
        }

        void onDragEnd(DragEndDetails d) {
          final vel = _isHorizontalEdge
              ? d.velocity.pixelsPerSecond.dy
              : d.velocity.pixelsPerSecond.dx;
          if (p.value < .65 || _sign * vel < -800) {
            control.close();
          } else {
            p.animateTo(1);
          }
        }

        final alignment = switch (_edge) {
          AetherDrawerEdge.left => Alignment.centerLeft,
          AetherDrawerEdge.right => Alignment.centerRight,
          AetherDrawerEdge.top => Alignment.topCenter,
          AetherDrawerEdge.bottom => Alignment.bottomCenter,
        };
        final shadowOffset = widget.floating
            ? const Offset(0, -1)
            : switch (_edge) {
                AetherDrawerEdge.right => const Offset(-6, 0),
                AetherDrawerEdge.left => const Offset(6, 0),
                AetherDrawerEdge.bottom => const Offset(0, -6),
                AetherDrawerEdge.top => const Offset(0, 6),
              };
        final lab = AetherSurfaceLab.maybeOf(context);
        final borderColor = _resizing
            ? accent
            : (AetherTheme.of(context).contrastLevel >= 0.8
                  ? c.outlineVariant
                  : null);
        final innerContent = SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(context, c, control),
              Expanded(
                child: ListenableBuilder(
                  listenable: p,
                  child: widget.drawer,
                  builder: (_, child) => Opacity(
                    opacity: reduced
                        ? 1.0
                        : ((p.value - 0.15) / 0.85).clamp(0.0, 1.0),
                    child: child,
                  ),
                ),
              ),
              if (widget.footer != null)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: dark
                        ? Colors.white.withValues(alpha: 0.03)
                        : c.surfaceContainerLow,
                    borderRadius: BorderRadius.vertical(
                      bottom: Radius.circular(
                        math.max(0.0, radius.bottomLeft.x - 1),
                      ),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const AetherDivider(),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                        child: widget.footer!,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );

        final panelStack = Stack(
          fit: StackFit.expand,
          children: [
            if (lab == null)
              AetherElevationShadow(
                elevation: 2,
                borderRadius: radius,
                offset: shadowOffset,
              ),
            AetherSurfaceBox(
              lab: lab,
              borderRadius: radius,
              fill: c.surfaceContainerLow,
              borderColor: borderColor,
              borderWidth: borderColor == null ? 0 : line,
              elevation: lab == null ? 0 : 2,
              height: 1.8,
              child: ClipRRect(borderRadius: radius, child: innerContent),
            ),
            if (widget.resizable)
              Positioned(
                left: _isHorizontalEdge
                    ? 0
                    : (_edge == AetherDrawerEdge.left ? null : 0),
                right: _isHorizontalEdge
                    ? 0
                    : (_edge == AetherDrawerEdge.right ? null : 0),
                top: !_isHorizontalEdge
                    ? 0
                    : (_edge == AetherDrawerEdge.top ? null : 0),
                bottom: !_isHorizontalEdge
                    ? 0
                    : (_edge == AetherDrawerEdge.bottom ? null : 0),
                width: _isHorizontalEdge ? null : 10,
                height: _isHorizontalEdge ? 10 : null,
                child: MouseRegion(
                  cursor: _isHorizontalEdge
                      ? SystemMouseCursors.resizeRow
                      : SystemMouseCursors.resizeColumn,
                  onEnter: (_) {
                    _resizeHover = true;
                    _syncPill();
                  },
                  onExit: (_) {
                    _resizeHover = false;
                    _syncPill();
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    dragStartBehavior: DragStartBehavior.down,
                    onHorizontalDragStart: !_isHorizontalEdge
                        ? (_) {
                            setState(() => _resizing = true);
                            _syncPill();
                          }
                        : null,
                    onHorizontalDragUpdate: !_isHorizontalEdge
                        ? (d) {
                            final delta = _edge == AetherDrawerEdge.right
                                ? -d.delta.dx
                                : d.delta.dx;
                            setState(
                              () => _extent = (_extent + delta).clamp(
                                widget.minDrawerWidth,
                                maxSpan,
                              ),
                            );
                          }
                        : null,
                    onHorizontalDragEnd: !_isHorizontalEdge
                        ? (_) {
                            setState(() => _resizing = false);
                            _syncPill();
                          }
                        : null,
                    onHorizontalDragCancel: !_isHorizontalEdge
                        ? () {
                            setState(() => _resizing = false);
                            _syncPill();
                          }
                        : null,
                    onVerticalDragStart: _isHorizontalEdge
                        ? (_) {
                            setState(() => _resizing = true);
                            _syncPill();
                          }
                        : null,
                    onVerticalDragUpdate: _isHorizontalEdge
                        ? (d) {
                            final delta = _edge == AetherDrawerEdge.bottom
                                ? -d.delta.dy
                                : d.delta.dy;
                            setState(
                              () => _extent = (_extent + delta).clamp(
                                widget.minDrawerHeight,
                                maxSpan,
                              ),
                            );
                          }
                        : null,
                    onVerticalDragEnd: _isHorizontalEdge
                        ? (_) {
                            setState(() => _resizing = false);
                            _syncPill();
                          }
                        : null,
                    onVerticalDragCancel: _isHorizontalEdge
                        ? () {
                            setState(() => _resizing = false);
                            _syncPill();
                          }
                        : null,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        if (_resizing)
                          Align(
                            alignment: switch (_edge) {
                              AetherDrawerEdge.left => Alignment.centerRight,
                              AetherDrawerEdge.right => Alignment.centerLeft,
                              AetherDrawerEdge.top => Alignment.bottomCenter,
                              AetherDrawerEdge.bottom => Alignment.topCenter,
                            },
                            child: Container(
                              width: _isHorizontalEdge ? double.infinity : 2,
                              height: _isHorizontalEdge ? 2 : double.infinity,
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.75),
                                borderRadius: BorderRadius.circular(1),
                              ),
                            ),
                          ),
                        ListenableBuilder(
                          listenable: Listenable.merge([
                            _pillExtent,
                            _pillOpacity,
                          ]),
                          builder: (_, _) => Container(
                            width: _isHorizontalEdge ? _pillExtent.value : 4,
                            height: _isHorizontalEdge ? 4 : _pillExtent.value,
                            decoration: BoxDecoration(
                              color:
                                  (_resizing || _resizeHover
                                          ? accent
                                          : c.outlineVariant)
                                      .withValues(alpha: _pillOpacity.value),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );

        return Align(
          alignment: alignment,
          child: Padding(
            padding: EdgeInsets.all(inset),
            child: ListenableBuilder(
              listenable: p,
              builder: (_, child) => Transform.translate(
                offset: _isHorizontalEdge
                    ? Offset(0, _sign * (h + inset) * (p.value - 1))
                    : Offset(_sign * (w + inset) * (p.value - 1), 0),
                child: child,
              ),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                dragStartBehavior: DragStartBehavior.down,
                onHorizontalDragUpdate: canSwipeClose && !_isHorizontalEdge
                    ? onDragUpdate
                    : null,
                onHorizontalDragCancel: canSwipeClose && !_isHorizontalEdge
                    ? () => p.animateTo(1)
                    : null,
                onHorizontalDragEnd: canSwipeClose && !_isHorizontalEdge
                    ? onDragEnd
                    : null,
                onVerticalDragUpdate: canSwipeClose && _isHorizontalEdge
                    ? onDragUpdate
                    : null,
                onVerticalDragCancel: canSwipeClose && _isHorizontalEdge
                    ? () => p.animateTo(1)
                    : null,
                onVerticalDragEnd: canSwipeClose && _isHorizontalEdge
                    ? onDragEnd
                    : null,
                child: SizedBox(width: w, height: h, child: panelStack),
              ),
            ),
          ),
        );
      },
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          widget.child,
          if (widget.edgeSwipe)
            Positioned(
              left: _isHorizontalEdge
                  ? 0
                  : (_edge == AetherDrawerEdge.right ? null : 0),
              right: _isHorizontalEdge
                  ? 0
                  : (_edge == AetherDrawerEdge.right ? 0 : null),
              top: !_isHorizontalEdge
                  ? 0
                  : (_edge == AetherDrawerEdge.bottom ? null : 0),
              bottom: !_isHorizontalEdge
                  ? 0
                  : (_edge == AetherDrawerEdge.bottom ? 0 : null),
              width: _isHorizontalEdge ? null : 16,
              height: _isHorizontalEdge ? 16 : null,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                dragStartBehavior: DragStartBehavior.down,
                onHorizontalDragUpdate: !_isHorizontalEdge
                    ? (d) {
                        final delta = _sign * d.delta.dx;
                        if (!handle.isOpen && delta <= 0) return;
                        handle.open();
                        final width = math.min(
                          _extent,
                          MediaQuery.sizeOf(context).width,
                        );
                        final p = handle.progress;
                        p.snapTo((p.value + delta / width).clamp(0, 1));
                      }
                    : null,
                onHorizontalDragEnd: !_isHorizontalEdge
                    ? (d) {
                        if (!handle.isOpen) return;
                        if (handle.progress.value >= .35 ||
                            _sign * d.velocity.pixelsPerSecond.dx > 800) {
                          handle.progress.animateTo(1);
                        } else {
                          handle.close();
                        }
                      }
                    : null,
                onHorizontalDragCancel: !_isHorizontalEdge
                    ? handle.close
                    : null,
                onVerticalDragUpdate: _isHorizontalEdge
                    ? (d) {
                        final delta = _sign * d.delta.dy;
                        if (!handle.isOpen && delta <= 0) return;
                        handle.open();
                        final height = math.min(
                          _extent,
                          MediaQuery.sizeOf(context).height,
                        );
                        final p = handle.progress;
                        p.snapTo((p.value + delta / height).clamp(0, 1));
                      }
                    : null,
                onVerticalDragEnd: _isHorizontalEdge
                    ? (d) {
                        if (!handle.isOpen) return;
                        if (handle.progress.value >= .35 ||
                            _sign * d.velocity.pixelsPerSecond.dy > 800) {
                          handle.progress.animateTo(1);
                        } else {
                          handle.close();
                        }
                      }
                    : null,
                onVerticalDragCancel: _isHorizontalEdge ? handle.close : null,
              ),
            ),
        ],
      ),
    );
  }
}

enum AetherSidePanelEdge { left, right }

/// Exposes live spring progress (`0..1`) and current width of an
/// [AetherSidePanel] so adjacent canvases can translate on the GPU without
/// triggering layout during open/close animations.
class AetherSidePanelController extends ChangeNotifier
    implements ValueListenable<double> {
  AetherSidePanelController({
    double initialValue = 0,
    double initialWidth = 300,
  }) : _value = initialValue,
       _width = initialWidth;

  double _value;
  double _width;
  bool _animating = false;
  bool _disposed = false;
  bool _notifyQueued = false;

  @override
  double get value => _value;
  double get width => _width;
  bool get isAnimating => _animating;

  void _sync(
    double value,
    double width,
    bool animating, {
    bool deferNotify = false,
  }) {
    if (_disposed) return;
    if (_value == value && _width == width && _animating == animating) return;
    _value = value;
    _width = width;
    _animating = animating;
    if (!deferNotify) {
      notifyListeners();
    } else if (!_notifyQueued) {
      _notifyQueued = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _notifyQueued = false;
        if (!_disposed) notifyListeners();
      });
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Non-modal inspector / side panel that slides in and out with
/// [AetherMotionTokens.sheetSmooth] without dimming or blocking the canvas.
class AetherSidePanel extends StatefulWidget {
  const AetherSidePanel({
    super.key,
    required this.open,
    required this.child,
    this.width = 300,
    this.edge = AetherSidePanelEdge.right,
    this.floating = false,
    this.margin = const EdgeInsets.all(12),
    this.elevation = 2,
    this.maintainState = false,
    this.surfaceColor,
    this.controller,
    this.resizable = false,
    this.minWidth = 220,
    this.maxWidth = 480,
    this.onWidthChanged,
    this.minContentHeight = 60,
    this.slideOnly = false,
  }) : assert(width > 0 && minWidth > 0 && maxWidth >= minWidth),
       assert(minContentHeight >= 0);
  final bool open, floating, maintainState, resizable, slideOnly;
  final Widget child;
  final double width, minWidth, maxWidth, minContentHeight;
  final AetherSidePanelEdge edge;
  final EdgeInsetsGeometry margin;
  final int elevation;
  final Color? surfaceColor;
  final AetherSidePanelController? controller;
  final ValueChanged<double>? onWidthChanged;

  @override
  State<AetherSidePanel> createState() => _SidePanelState();
}

class _SidePanelState extends State<AetherSidePanel> {
  late final _spring = AetherSpringController(
    value: widget.open ? 1.0 : 0.0,
    spec: AetherMotionTokens.sheetSmooth,
  );
  late double _currentWidth = widget.resizable
      ? widget.width.clamp(widget.minWidth, widget.maxWidth)
      : widget.width;
  bool _resizeHover = false;
  bool _resizing = false;
  bool _deferSync = false;

  void _syncController({bool deferNotify = false}) {
    widget.controller?._sync(
      _spring.value,
      _currentWidth,
      _spring.isAnimating,
      deferNotify: deferNotify || _deferSync,
    );
  }

  @override
  void initState() {
    super.initState();
    _deferSync = true;
    try {
      _spring.addListener(_onTick);
      _syncController(deferNotify: true);
    } finally {
      _deferSync = false;
    }
  }

  void _onTick() {
    _syncController();
    if (!_deferSync && !_spring.isAnimating && mounted) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _deferSync = true;
    try {
      _spring.reduceMotion = AetherTheme.motionOf(context).reduceMotion;
    } finally {
      _deferSync = false;
    }
  }

  @override
  void didUpdateWidget(AetherSidePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    _deferSync = true;
    try {
      if (widget.width != oldWidget.width ||
          widget.resizable != oldWidget.resizable ||
          widget.minWidth != oldWidget.minWidth ||
          widget.maxWidth != oldWidget.maxWidth) {
        _currentWidth = widget.resizable
            ? widget.width.clamp(widget.minWidth, widget.maxWidth)
            : widget.width;
        _syncController(deferNotify: true);
      }
      if (widget.controller != oldWidget.controller) {
        _syncController(deferNotify: true);
      }
      if (widget.open != oldWidget.open) {
        _spring.animateTo(widget.open ? 1.0 : 0.0);
      }
    } finally {
      _deferSync = false;
    }
  }

  @override
  void dispose() {
    _spring
      ..removeListener(_onTick)
      ..dispose();
    super.dispose();
  }

  Widget _withResizeHandle(
    BuildContext context,
    Widget content,
    bool right,
    AetherColorPalette c,
  ) {
    if (!widget.resizable || !widget.open) return content;
    final sign = right ? -1.0 : 1.0;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        content,
        Positioned(
          left: right ? 0 : null,
          right: right ? null : 0,
          top: 0,
          bottom: 0,
          width: 8,
          child: MouseRegion(
            cursor: SystemMouseCursors.resizeColumn,
            onEnter: (_) => setState(() => _resizeHover = true),
            onExit: (_) => setState(() => _resizeHover = false),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              dragStartBehavior: DragStartBehavior.down,
              onDoubleTap: () {
                final reset = widget.width.clamp(
                  widget.minWidth,
                  widget.maxWidth,
                );
                if (reset != _currentWidth) {
                  setState(() => _currentWidth = reset);
                  _syncController();
                  widget.onWidthChanged?.call(reset);
                }
              },
              onHorizontalDragStart: (_) => setState(() => _resizing = true),
              onHorizontalDragEnd: (_) => setState(() => _resizing = false),
              onHorizontalDragCancel: () => setState(() => _resizing = false),
              onHorizontalDragUpdate: (d) {
                final next = (_currentWidth + sign * d.delta.dx).clamp(
                  widget.minWidth,
                  widget.maxWidth,
                );
                if (next != _currentWidth) {
                  setState(() => _currentWidth = next);
                  _syncController();
                  widget.onWidthChanged?.call(next);
                }
              },
              child: Align(
                alignment: right ? Alignment.centerLeft : Alignment.centerRight,
                child: AnimatedContainer(
                  duration: AetherTheme.motionOf(context).reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 120),
                  width: 2,
                  color: _resizeHover || _resizing
                      ? c.primary
                      : Colors.transparent,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final shapes = AetherTheme.shapesOf(context);
    final line = AetherTheme.layoutOf(context).hairline;
    final dark = c.scheme.brightness == Brightness.dark;
    final right = widget.edge == AetherSidePanelEdge.right;
    final lab = AetherSurfaceLab.maybeOf(context);
    final settledClosed =
        !widget.open && !_spring.isAnimating && _spring.value <= 0.001;
    final guardedChild = LayoutBuilder(
      builder: (_, box) => box.maxHeight < widget.minContentHeight
          ? const SizedBox.shrink()
          : widget.child,
    );
    if (settledClosed) {
      if (!widget.maintainState) return const SizedBox.shrink();
      return Offstage(
        offstage: true,
        child: ExcludeFocus(
          child: ExcludeSemantics(
            child: SizedBox(width: _currentWidth, child: guardedChild),
          ),
        ),
      );
    }

    final sign = right ? 1.0 : -1.0;

    if (widget.floating) {
      final radius = BorderRadius.circular(shapes.lg);
      final fill =
          widget.surfaceColor ??
          (dark ? c.surfaceContainerHigh : c.surfaceContainerLowest);
      final margin = widget.margin.resolve(Directionality.of(context));
      final slideDistance =
          _currentWidth + (right ? margin.right : margin.left);
      final panelBody = SizedBox(
        width: _currentWidth,
        child: RepaintBoundary(
          child: AetherSurfaceBox(
            lab: lab,
            borderRadius: radius,
            fill: fill,
            borderColor: c.outlineVariant,
            borderWidth: line,
            elevation: widget.elevation,
            height: 1.5,
            child: ClipRRect(
              borderRadius: radius,
              child: _withResizeHandle(context, guardedChild, right, c),
            ),
          ),
        ),
      );
      final interactive = !widget.open
          ? IgnorePointer(
              child: ExcludeFocus(child: ExcludeSemantics(child: panelBody)),
            )
          : panelBody;
      return Padding(
        padding: margin,
        child: ListenableBuilder(
          listenable: _spring,
          child: interactive,
          builder: (_, child) => Opacity(
            opacity: (_spring.value / 0.25).clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(sign * slideDistance * (1 - _spring.value), 0),
              child: child,
            ),
          ),
        ),
      );
    }

    final fill = widget.surfaceColor ?? c.surfaceContainerLow;
    final dockedBody = RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: fill,
          border: Border(
            left: right
                ? BorderSide(color: c.outlineVariant, width: line)
                : BorderSide.none,
            right: right
                ? BorderSide.none
                : BorderSide(color: c.outlineVariant, width: line),
          ),
        ),
        child: _withResizeHandle(context, guardedChild, right, c),
      ),
    );
    final gated = !widget.open
        ? IgnorePointer(
            child: ExcludeFocus(child: ExcludeSemantics(child: dockedBody)),
          )
        : dockedBody;
    if (widget.slideOnly) {
      return SizedBox(
        width: _currentWidth,
        child: ClipRect(
          child: ListenableBuilder(
            listenable: _spring,
            child: gated,
            builder: (_, child) => Transform.translate(
              offset: Offset(sign * _currentWidth * (1 - _spring.value), 0),
              child: child,
            ),
          ),
        ),
      );
    }
    return ListenableBuilder(
      listenable: _spring,
      child: gated,
      builder: (_, child) {
        final t = _spring.value.clamp(0.0, 1.0);
        return SizedBox(
          width: _currentWidth * t,
          child: ClipRect(
            child: OverflowBox(
              alignment: right ? Alignment.centerLeft : Alignment.centerRight,
              minWidth: _currentWidth,
              maxWidth: _currentWidth,
              child: child,
            ),
          ),
        );
      },
    );
  }
}

/// Zero-relayout GPU-composited workbench split that slides [panel] over
/// [canvas] using [Transform.translate] so complex canvases never relayout
/// during panel open/close spring animations.
class AetherWorkspaceSplit extends StatefulWidget {
  const AetherWorkspaceSplit({
    super.key,
    required this.canvas,
    required this.panel,
    required this.panelOpen,
    this.panelWidth = 300,
    this.edge = AetherSidePanelEdge.right,
    this.floating = false,
    this.resizable = false,
    this.minPanelWidth = 220,
    this.maxPanelWidth = 480,
    this.onPanelWidthChanged,
    this.controller,
    this.canvasShiftFactor = 0.0,
    this.margin = const EdgeInsets.all(12),
    this.elevation = 2,
    this.maintainState = false,
    this.minContentHeight = 60,
    this.surfaceColor,
  }) : assert(canvasShiftFactor >= 0 && canvasShiftFactor <= 1);

  final Widget canvas, panel;
  final bool panelOpen, floating, resizable, maintainState;
  final double panelWidth,
      minPanelWidth,
      maxPanelWidth,
      canvasShiftFactor,
      minContentHeight;
  final AetherSidePanelEdge edge;
  final ValueChanged<double>? onPanelWidthChanged;
  final AetherSidePanelController? controller;
  final EdgeInsetsGeometry margin;
  final int elevation;
  final Color? surfaceColor;

  @override
  State<AetherWorkspaceSplit> createState() => _WorkspaceSplitState();
}

class _WorkspaceSplitState extends State<AetherWorkspaceSplit> {
  late final _local = AetherSidePanelController(
    initialValue: widget.panelOpen ? 1.0 : 0.0,
    initialWidth: widget.resizable
        ? widget.panelWidth.clamp(widget.minPanelWidth, widget.maxPanelWidth)
        : widget.panelWidth,
  );
  AetherSidePanelController get _ctrl => widget.controller ?? _local;

  @override
  void dispose() {
    _local.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final right = widget.edge == AetherSidePanelEdge.right;
    final canvasBoundary = RepaintBoundary(child: widget.canvas);
    return Stack(
      fit: StackFit.expand,
      children: [
        if (widget.canvasShiftFactor > 0)
          ListenableBuilder(
            listenable: _ctrl,
            child: canvasBoundary,
            builder: (_, child) => Transform.translate(
              offset: Offset(
                (right ? -1 : 1) *
                    _ctrl.width *
                    _ctrl.value *
                    widget.canvasShiftFactor,
                0,
              ),
              child: child,
            ),
          )
        else
          canvasBoundary,
        Align(
          alignment: right ? Alignment.centerRight : Alignment.centerLeft,
          child: AetherSidePanel(
            open: widget.panelOpen,
            width: widget.panelWidth,
            edge: widget.edge,
            floating: widget.floating,
            slideOnly: !widget.floating,
            resizable: widget.resizable,
            minWidth: widget.minPanelWidth,
            maxWidth: widget.maxPanelWidth,
            onWidthChanged: widget.onPanelWidthChanged,
            controller: _ctrl,
            margin: widget.margin,
            elevation: widget.elevation,
            maintainState: widget.maintainState,
            minContentHeight: widget.minContentHeight,
            surfaceColor: widget.surfaceColor,
            child: widget.panel,
          ),
        ),
      ],
    );
  }
}

class AetherSplitPane {
  const AetherSplitPane({
    required this.child,
    this.ratio = 1,
    this.minExtent = 0,
    this.maxExtent = double.infinity,
    this.visible = true,
  }) : assert(ratio > 0),
       assert(minExtent >= 0 && maxExtent >= minExtent);
  final Widget child;
  final double ratio, minExtent, maxExtent;
  final bool visible;
}

class AetherSplitView extends StatefulWidget {
  const AetherSplitView({
    super.key,
    required this.panes,
    this.axis = Axis.horizontal,
    this.handleSize = 12.0,
    this.touchHandleSize = 24.0,
    this.showGripPill = true,
    this.showHairline = true,
    this.tone = AetherTone.primary,
    this.onHandleDoubleTap,
  }) : assert(panes.length > 0),
       assert(handleSize > 0 && touchHandleSize > 0);
  final List<AetherSplitPane> panes;
  final Axis axis;
  final double handleSize, touchHandleSize;
  final bool showGripPill, showHairline;
  final AetherTone tone;
  final VoidCallback? onHandleDoubleTap;
  @override
  State<AetherSplitView> createState() => _SplitState();
}

class _SplitState extends State<AetherSplitView> {
  List<double>? ratios;
  late List<AetherSpringController> _visibility;

  List<AetherSpringController> _createVisibility() => [
    for (final p in widget.panes)
      AetherSpringController(
        value: p.visible ? 1.0 : 0.0,
        spec: AetherMotionTokens.sheetSmooth,
      ),
  ];

  @override
  void initState() {
    super.initState();
    _visibility = _createVisibility();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = AetherTheme.motionOf(context).reduceMotion;
    for (final c in _visibility) {
      c.reduceMotion = reduced;
    }
  }

  @override
  void didUpdateWidget(AetherSplitView old) {
    super.didUpdateWidget(old);
    if (widget.axis != old.axis || widget.panes.length != old.panes.length) {
      for (final c in _visibility) {
        c.dispose();
      }
      _visibility = _createVisibility();
      final reduced = AetherTheme.motionOf(context).reduceMotion;
      for (final c in _visibility) {
        c.reduceMotion = reduced;
      }
      ratios = null;
    } else {
      for (var i = 0; i < widget.panes.length; i++) {
        if (widget.panes[i].visible != old.panes[i].visible) {
          _visibility[i].animateTo(widget.panes[i].visible ? 1.0 : 0.0);
        }
      }
    }
  }

  @override
  void dispose() {
    for (final c in _visibility) {
      c.dispose();
    }
    super.dispose();
  }

  // Redistribute residual space among panes that have not reached a limit.
  Map<int, double> _solveSubset(
    List<int> indices,
    double space,
    List<double> weights,
  ) {
    if (indices.isEmpty) return const {};
    final panes = widget.panes;
    final out = <int, double>{for (final i in indices) i: panes[i].minExtent};
    final minimum = indices.fold(0.0, (s, i) => s + panes[i].minExtent);
    if (minimum >= space) {
      return {
        for (final i in indices)
          i: minimum == 0 ? 0.0 : panes[i].minExtent * space / minimum,
      };
    }
    final total = indices.fold(0.0, (s, i) => s + weights[i]);
    for (final i in indices) {
      final share = total == 0 ? 1 / indices.length : weights[i] / total;
      out[i] = (space * share).clamp(panes[i].minExtent, panes[i].maxExtent);
    }
    for (var pass = 0; pass < indices.length; pass++) {
      final used = indices.fold(0.0, (s, i) => s + out[i]!);
      final left = space - used;
      if (left.abs() < .0001) break;
      final free = [
        for (final i in indices)
          if (left > 0
              ? out[i]! < panes[i].maxExtent
              : out[i]! > panes[i].minExtent)
            i,
      ];
      if (free.isEmpty) break;
      final sum = free.fold(0.0, (s, i) => s + weights[i]);
      for (final i in free) {
        final share = sum == 0 ? 1 / free.length : weights[i] / sum;
        out[i] = (out[i]! + left * share).clamp(
          panes[i].minExtent,
          panes[i].maxExtent,
        );
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final horizontal = widget.axis == Axis.horizontal;
    final panes = widget.panes;
    final touch = AetherTheme.metricsOf(context).density == AetherDensity.touch;
    return LayoutBuilder(
      builder: (_, box) {
        final extent = horizontal ? box.maxWidth : box.maxHeight;
        final handle = math.min(
          touch
              ? math.max(widget.handleSize, widget.touchHandleSize)
              : widget.handleSize,
          extent / panes.length,
        );
        return ListenableBuilder(
          listenable: Listenable.merge(_visibility),
          builder: (_, _) {
            final weights = ratios ?? [for (final p in panes) p.ratio];
            final p = [for (final v in _visibility) v.value.clamp(0.0, 1.0)];
            final active = [
              for (var i = 0; i < panes.length; i++)
                if (p[i] > 0.001 || panes[i].visible) i,
            ];
            if (active.isEmpty) return const SizedBox.shrink();

            final divFactor = List<double>.filled(
              math.max(0, panes.length - 1),
              0.0,
            );
            double totalHandle = 0.0;
            for (var i = 0; i < panes.length - 1; i++) {
              double maxRight = 0.0;
              for (var k = i + 1; k < panes.length; k++) {
                if (p[k] > maxRight) maxRight = p[k];
              }
              divFactor[i] = math.min(p[i], maxRight);
              totalHandle += handle * divFactor[i];
            }
            final usableSpan = math.max(0.0, extent - totalHandle);
            final fullHandleSpan = math.max(
              0.0,
              extent - handle * math.max(0, active.length - 1),
            );
            final targets = _solveSubset(active, fullHandleSpan, weights);
            final steady = [
              for (final i in active)
                if (p[i] >= 0.999) i,
            ];
            final animating = [
              for (final i in active)
                if (p[i] < 0.999) i,
            ];
            final actual = List<double>.filled(panes.length, 0.0);
            double animatedSum = 0.0;
            for (final i in animating) {
              actual[i] = (targets[i] ?? 0.0) * p[i];
              animatedSum += actual[i];
            }
            if (steady.isNotEmpty) {
              final steadySpan = math.max(0.0, usableSpan - animatedSum);
              final steadyWidths = _solveSubset(steady, steadySpan, weights);
              for (final i in steady) {
                actual[i] = steadyWidths[i] ?? 0.0;
              }
            } else if (animatedSum > usableSpan && animatedSum > 0) {
              final scale = usableSpan / animatedSum;
              for (final i in animating) {
                actual[i] *= scale;
              }
            }

            void resize(int leftIdx, int rightIdx, DragUpdateDetails d) {
              if (p[leftIdx] < 0.999 || p[rightIdx] < 0.999) return;
              final a = panes[leftIdx], b = panes[rightIdx];
              final min = math.max(
                a.minExtent - actual[leftIdx],
                actual[rightIdx] - b.maxExtent,
              );
              final max = math.min(
                a.maxExtent - actual[leftIdx],
                actual[rightIdx] - b.minExtent,
              );
              if (min > max || usableSpan <= 0) return;
              final delta = (horizontal ? d.delta.dx : d.delta.dy).clamp(
                min,
                max,
              );
              final next = List<double>.from(weights);
              final baseSum = active.fold(0.0, (s, i) => s + weights[i]);
              final nextTotal = usableSpan > 0 && baseSum > 0
                  ? usableSpan
                  : 1.0;
              for (final i in active) {
                next[i] = actual[i];
              }
              next[leftIdx] = actual[leftIdx] + delta;
              next[rightIdx] = actual[rightIdx] - delta;
              final activeWeightSum = active.fold(
                0.0,
                (s, i) => s + weights[i],
              );
              final scale = activeWeightSum > 0
                  ? activeWeightSum / nextTotal
                  : 1.0;
              for (var i = 0; i < panes.length; i++) {
                if (!active.contains(i)) {
                  next[i] = weights[i] / scale;
                }
              }
              setState(() => ratios = next);
            }

            final children = <Widget>[];
            for (var i = 0; i < panes.length; i++) {
              if (p[i] > 0.001 || panes[i].visible) {
                if (p[i] < 0.999) {
                  final targetExtent = targets[i] ?? 0.0;
                  final align = horizontal
                      ? (i == 0 ? Alignment.centerRight : Alignment.centerLeft)
                      : (i == 0 ? Alignment.bottomCenter : Alignment.topCenter);
                  final inner = IgnorePointer(
                    ignoring: !panes[i].visible,
                    child: ExcludeFocus(
                      excluding: !panes[i].visible,
                      child: panes[i].child,
                    ),
                  );
                  children.add(
                    SizedBox(
                      width: horizontal ? actual[i] : null,
                      height: horizontal ? null : actual[i],
                      child: ClipRect(
                        child: OverflowBox(
                          alignment: align,
                          minWidth: horizontal ? targetExtent : null,
                          maxWidth: horizontal ? targetExtent : null,
                          minHeight: horizontal ? null : targetExtent,
                          maxHeight: horizontal ? null : targetExtent,
                          child: inner,
                        ),
                      ),
                    ),
                  );
                } else {
                  children.add(
                    SizedBox(
                      width: horizontal ? actual[i] : null,
                      height: horizontal ? null : actual[i],
                      child: ClipRect(child: panes[i].child),
                    ),
                  );
                }
              }
              if (i < panes.length - 1 && divFactor[i] > 0.001) {
                var leftIdx = -1;
                for (var k = i; k >= 0; k--) {
                  if (p[k] > 0.001) {
                    leftIdx = k;
                    break;
                  }
                }
                var rightIdx = -1;
                for (var k = i + 1; k < panes.length; k++) {
                  if (p[k] > 0.001) {
                    rightIdx = k;
                    break;
                  }
                }
                final slotExtent = handle * divFactor[i];
                final canDrag =
                    leftIdx >= 0 &&
                    rightIdx >= 0 &&
                    p[leftIdx] >= 0.999 &&
                    p[rightIdx] >= 0.999;
                children.add(
                  _SplitHandle(
                    horizontal: horizontal,
                    slotExtent: slotExtent,
                    handleSize: widget.handleSize,
                    opacityFactor: divFactor[i],
                    canDrag: canDrag,
                    showGripPill: widget.showGripPill,
                    showHairline: widget.showHairline,
                    tone: widget.tone,
                    onDoubleTap: () {
                      if (widget.onHandleDoubleTap != null) {
                        widget.onHandleDoubleTap!();
                      } else {
                        setState(() => ratios = null);
                      }
                    },
                    onDragUpdate: canDrag
                        ? (d) => resize(leftIdx, rightIdx, d)
                        : null,
                  ),
                );
              }
            }

            return Flex(
              direction: widget.axis,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            );
          },
        );
      },
    );
  }
}

class _SplitHandle extends StatefulWidget {
  const _SplitHandle({
    required this.horizontal,
    required this.slotExtent,
    required this.handleSize,
    required this.opacityFactor,
    required this.canDrag,
    required this.showGripPill,
    required this.showHairline,
    required this.tone,
    required this.onDoubleTap,
    required this.onDragUpdate,
  });
  final bool horizontal, canDrag, showGripPill, showHairline;
  final double slotExtent, handleSize, opacityFactor;
  final AetherTone tone;
  final VoidCallback onDoubleTap;
  final GestureDragUpdateCallback? onDragUpdate;

  @override
  State<_SplitHandle> createState() => _SplitHandleState();
}

class _SplitHandleState extends State<_SplitHandle> {
  final _railThickness = AetherTimedScalar(1.0);
  final _railOpacity = AetherTimedScalar(0.80);
  final _railColor = AetherTimedColor(Colors.transparent);
  final _haloOpacity = AetherTimedScalar(0.0);
  final _gripLength = AetherTimedScalar(28.0);
  final _gripThickness = AetherTimedScalar(4.0);
  final _gripOpacity = AetherTimedScalar(0.70);
  final _gripColor = AetherTimedColor(Colors.transparent);
  bool _hovered = false;
  bool _pressed = false;
  bool _primed = false;

  void _sync(BuildContext context, {bool snap = false}) {
    final c = AetherTheme.colorsOf(context);
    final hairline = AetherTheme.layoutOf(context).hairline;
    final accent = widget.tone == AetherTone.neutral
        ? c.onSurface
        : widget.tone.resolve(c).base;
    final active = _hovered || _pressed;

    final rThick = active ? 2.0 : hairline;
    final rOp = _pressed ? 0.92 : (_hovered ? 0.50 : 0.80);
    final rCol = active ? accent : c.outlineVariant;
    final hOp = _pressed ? 0.22 : (_hovered ? 0.12 : 0.0);
    final gLen = _pressed ? 52.0 : (_hovered ? 40.0 : 28.0);
    final gThick = _pressed ? 5.0 : 4.0;
    final gOp = _pressed ? 1.0 : (_hovered ? 0.95 : 0.70);
    final gCol = active ? accent : c.outline;

    if (snap || !_primed) {
      _primed = true;
      _railThickness.snapTo(rThick);
      _railOpacity.snapTo(rOp);
      _railColor.snapTo(rCol);
      _haloOpacity.snapTo(hOp);
      _gripLength.snapTo(gLen);
      _gripThickness.snapTo(gThick);
      _gripOpacity.snapTo(gOp);
      _gripColor.snapTo(gCol);
      return;
    }
    _railThickness.animateTo(
      rThick,
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,
    );
    _railOpacity.animateTo(
      rOp,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOutCubic,
    );
    _railColor.animateTo(
      rCol,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOutCubic,
    );
    _haloOpacity.animateTo(
      hOp,
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,
    );
    _gripLength.animateTo(
      gLen,
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
    );
    _gripThickness.animateTo(
      gThick,
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
    );
    _gripOpacity.animateTo(
      gOp,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOutCubic,
    );
    _gripColor.animateTo(
      gCol,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = AetherTheme.motionOf(context).reduceMotion;
    for (final s in [
      _railThickness,
      _railOpacity,
      _haloOpacity,
      _gripLength,
      _gripThickness,
      _gripOpacity,
    ]) {
      s.reduceMotion = reduced;
    }
    _railColor.reduceMotion = reduced;
    _gripColor.reduceMotion = reduced;
    _sync(context, snap: !_primed);
  }

  @override
  void didUpdateWidget(_SplitHandle old) {
    super.didUpdateWidget(old);
    if (old.tone != widget.tone) _sync(context);
  }

  @override
  void dispose() {
    _railThickness.dispose();
    _railOpacity.dispose();
    _railColor.dispose();
    _haloOpacity.dispose();
    _gripLength.dispose();
    _gripThickness.dispose();
    _gripOpacity.dispose();
    _gripColor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final accent = widget.tone == AetherTone.neutral
        ? c.onSurface
        : widget.tone.resolve(c).base;
    final horizontal = widget.horizontal;
    final merged = Listenable.merge([
      _railThickness,
      _railOpacity,
      _railColor,
      _haloOpacity,
      _gripLength,
      _gripThickness,
      _gripOpacity,
      _gripColor,
    ]);
    return MouseRegion(
      cursor: widget.canDrag
          ? (horizontal
                ? SystemMouseCursors.resizeColumn
                : SystemMouseCursors.resizeRow)
          : MouseCursor.defer,
      onEnter: (_) {
        _hovered = true;
        _sync(context);
      },
      onExit: (_) {
        _hovered = false;
        _sync(context);
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onDoubleTap: widget.onDoubleTap,
        onHorizontalDragStart: horizontal && widget.canDrag
            ? (_) {
                _pressed = true;
                _sync(context);
              }
            : null,
        onHorizontalDragEnd: horizontal && widget.canDrag
            ? (_) {
                _pressed = false;
                _sync(context);
              }
            : null,
        onHorizontalDragCancel: horizontal && widget.canDrag
            ? () {
                _pressed = false;
                _sync(context);
              }
            : null,
        onHorizontalDragUpdate: horizontal ? widget.onDragUpdate : null,
        onVerticalDragStart: !horizontal && widget.canDrag
            ? (_) {
                _pressed = true;
                _sync(context);
              }
            : null,
        onVerticalDragEnd: !horizontal && widget.canDrag
            ? (_) {
                _pressed = false;
                _sync(context);
              }
            : null,
        onVerticalDragCancel: !horizontal && widget.canDrag
            ? () {
                _pressed = false;
                _sync(context);
              }
            : null,
        onVerticalDragUpdate: !horizontal ? widget.onDragUpdate : null,
        child: SizedBox(
          width: horizontal ? widget.slotExtent : null,
          height: horizontal ? null : widget.slotExtent,
          child: Opacity(
            opacity: widget.opacityFactor,
            child: LayoutBuilder(
              builder: (_, box) {
                final cross = horizontal ? box.maxHeight : box.maxWidth;
                final showHalo = widget.showGripPill && cross >= 40;
                final showGrip = widget.showGripPill && cross >= 36;
                final haloThick = math.max(8.0, widget.handleSize - 2.0);
                return ListenableBuilder(
                  listenable: merged,
                  builder: (_, _) => Stack(
                    alignment: Alignment.center,
                    children: [
                      if (widget.showHairline || _hovered || _pressed)
                        Container(
                          width: horizontal
                              ? _railThickness.value
                              : double.infinity,
                          height: horizontal
                              ? double.infinity
                              : _railThickness.value,
                          decoration: BoxDecoration(
                            color: _railColor.value.withValues(
                              alpha: _railColor.value.a * _railOpacity.value,
                            ),
                            borderRadius: BorderRadius.circular(1),
                          ),
                        ),
                      if (showHalo && _haloOpacity.value > 0.004)
                        Container(
                          width: horizontal ? haloThick : 48,
                          height: horizontal ? 48 : haloThick,
                          decoration: BoxDecoration(
                            color: accent.withValues(
                              alpha: accent.a * _haloOpacity.value,
                            ),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      if (showGrip)
                        Container(
                          width: horizontal
                              ? _gripThickness.value
                              : _gripLength.value,
                          height: horizontal
                              ? _gripLength.value
                              : _gripThickness.value,
                          decoration: BoxDecoration(
                            color: _gripColor.value.withValues(
                              alpha: _gripColor.value.a * _gripOpacity.value,
                            ),
                            borderRadius: BorderRadius.circular(2.5),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class AetherResponsiveGrid extends StatelessWidget {
  const AetherResponsiveGrid({
    super.key,
    required this.children,
    this.maxContentWidth,
    this.gutter,
    this.columns,
  }) : assert(columns == null || columns > 0),
       assert(gutter == null || gutter >= 0);
  final List<Widget> children;
  final double? maxContentWidth, gutter;
  final int? columns;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final layout = AetherLayoutMetrics(width: box.maxWidth);
      final width = math.min(
        box.maxWidth,
        maxContentWidth ?? layout.maxContentWidth,
      );
      final n = columns ?? layout.contentColumns;
      final spacing =
          gutter ??
          layout.gutter *
              [.75, 1.0, 1.25][AetherTheme.metricsOf(context).density.index];
      return Align(
        alignment: Alignment.topCenter,
        heightFactor: 1,
        child: SizedBox(
          width: width,
          child: Wrap(
            spacing: spacing,
            runSpacing: spacing,
            children: [
              for (final child in children)
                SizedBox(
                  width: math.max(0, (width - spacing * (n - 1)) / n),
                  child: child,
                ),
            ],
          ),
        ),
      );
    },
  );
}

class AetherAppShell extends StatefulWidget {
  const AetherAppShell({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onChanged,
    required this.body,
    this.topBar,
    this.statusBar,
    this.drawer,
    this.drawerController,
    this.inspector,
    this.inspectorWidth = 280,
    this.minInspectorWidth = 180,
    this.maxInspectorWidth = 420,
    this.inspectorVisible,
    this.onInspectorVisibleChanged,
    this.showInspectorToggle = false,
    this.inspectorTitle,
    this.inspectorSubtitle,
    this.inspectorClosable = true,
    this.railExpanded = false,
    this.onRailExpandedChanged,
    this.autoCollapseRailOnMedium = false,
    this.railCollapsible = false,
    this.railTitle,
    this.railSubtitle,
    this.railBrandIcon,
    this.railHeader,
    this.railFooter,
    this.tone = AetherTone.primary,
    this.barVariant = AetherNavigationBarVariant.docked,
  });
  final List<AetherNavigationItem> items;
  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final ValueChanged<bool>? onRailExpandedChanged, onInspectorVisibleChanged;
  final Widget body;
  final Widget? topBar, statusBar, drawer, inspector, railHeader, railFooter;
  final AetherOverlayController? drawerController;
  final double inspectorWidth, minInspectorWidth, maxInspectorWidth;
  final bool? inspectorVisible;
  final bool railExpanded,
      autoCollapseRailOnMedium,
      railCollapsible,
      showInspectorToggle,
      inspectorClosable;
  final String? inspectorTitle, inspectorSubtitle, railTitle, railSubtitle;
  final AetherIconName? railBrandIcon;
  final AetherTone tone;
  final AetherNavigationBarVariant barVariant;

  @override
  State<AetherAppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AetherAppShell> {
  late bool _localRailExpanded = widget.railExpanded;
  late bool _localInspectorVisible =
      widget.inspectorVisible ?? widget.inspector != null;
  AetherWindowSizeClass? _lastSizeClass;
  final _inspectorOverlay = AetherOverlayController();
  bool _inspectorOverlaySyncScheduled = false;
  bool _targetInspectorOverlayOpen = false;

  bool get _effectiveInspectorVisible =>
      widget.inspector != null &&
      (widget.inspectorVisible ?? _localInspectorVisible);

  void _scheduleInspectorOverlaySync(bool shouldOpen) {
    _targetInspectorOverlayOpen = shouldOpen;
    if (_inspectorOverlay.isOpen == shouldOpen ||
        _inspectorOverlaySyncScheduled) {
      return;
    }
    _inspectorOverlaySyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _inspectorOverlaySyncScheduled = false;
      if (!mounted) return;
      if (_targetInspectorOverlayOpen && !_inspectorOverlay.isOpen) {
        _inspectorOverlay.open();
      } else if (!_targetInspectorOverlayOpen && _inspectorOverlay.isOpen) {
        _inspectorOverlay.close();
      }
    });
  }

  void _setInspectorVisible(bool next) {
    setState(() => _localInspectorVisible = next);
    widget.onInspectorVisibleChanged?.call(next);
  }

  void _setRailExpanded(bool next) {
    setState(() => _localRailExpanded = next);
    widget.onRailExpandedChanged?.call(next);
  }

  @override
  void didUpdateWidget(AetherAppShell old) {
    super.didUpdateWidget(old);
    if (old.railExpanded != widget.railExpanded) {
      _localRailExpanded = widget.railExpanded;
    }
    if (old.inspectorVisible != widget.inspectorVisible &&
        widget.inspectorVisible != null) {
      _localInspectorVisible = widget.inspectorVisible!;
    } else if (old.inspector == null &&
        widget.inspector != null &&
        widget.inspectorVisible == null) {
      _localInspectorVisible = true;
    }
  }

  Widget _buildInspectorPane(BuildContext context, AetherColorPalette c) {
    final hasHeader =
        (widget.inspectorTitle?.isNotEmpty ?? false) ||
        (widget.inspectorSubtitle?.isNotEmpty ?? false);
    if (!hasHeader && !widget.showInspectorToggle) {
      return widget.inspector!;
    }
    return ColoredBox(
      color: c.surfaceContainerLow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hasHeader || widget.inspectorClosable) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              child: Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (widget.inspectorTitle?.isNotEmpty ?? false)
                          Text(
                            widget.inspectorTitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(color: c.onSurface),
                          ),
                        if (widget.inspectorSubtitle?.isNotEmpty ?? false)
                          Text(
                            widget.inspectorSubtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(color: c.onSurfaceVariant),
                          ),
                      ],
                    ),
                  ),
                  if (widget.inspectorClosable)
                    AetherIconButton(
                      icon: AetherIcons.close,
                      semanticLabel: 'Close inspector',
                      size: AetherControlSize.small,
                      variant: AetherIconButtonVariant.standard,
                      onPressed: () => _setInspectorVisible(false),
                    ),
                ],
              ),
            ),
            const AetherDivider(),
          ],
          Expanded(child: widget.inspector!),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        final layout = AetherLayoutMetrics(width: box.maxWidth);
        final sizeClass = layout.sizeClass;
        if (_lastSizeClass != sizeClass) {
          final prev = _lastSizeClass;
          _lastSizeClass = sizeClass;
          if (widget.autoCollapseRailOnMedium &&
              sizeClass == AetherWindowSizeClass.medium &&
              prev != null &&
              _localRailExpanded) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _localRailExpanded) _setRailExpanded(false);
            });
          }
        }
        final compact = sizeClass == AetherWindowSizeClass.compact;
        final showInspector = _effectiveInspectorVisible;
        final railWidth = _localRailExpanded
            ? AetherTheme.metricsOf(context).railExpandedWidth
            : AetherTheme.metricsOf(context).railCollapsedWidth;
        final availBodyW = math.max(
          240.0,
          box.maxWidth - (compact ? 0.0 : railWidth),
        );
        final maxInspAllowed = math.max(
          widget.minInspectorWidth,
          math.min(widget.maxInspectorWidth, box.maxWidth * 0.45),
        );
        final initialInspW = widget.inspectorWidth
            .clamp(widget.minInspectorWidth, maxInspAllowed)
            .toDouble();
        final inspectorPane = widget.inspector == null
            ? null
            : _buildInspectorPane(context, c);

        final toggleButton = widget.showInspectorToggle
            ? AetherTooltip(
                message: showInspector ? 'Hide inspector' : 'Show inspector',
                placement: AetherTooltipPlacement.bottom,
                child: AetherIconButton(
                  icon: AetherIcons.viewSidebar,
                  semanticLabel: showInspector
                      ? 'Hide inspector'
                      : 'Show inspector',
                  size: AetherControlSize.small,
                  variant: showInspector
                      ? AetherIconButtonVariant.tonal
                      : AetherIconButtonVariant.standard,
                  onPressed: () => _setInspectorVisible(!showInspector),
                ),
              )
            : null;

        final topArea = widget.topBar == null && toggleButton == null
            ? null
            : Row(
                children: [
                  if (widget.topBar != null) Expanded(child: widget.topBar!),
                  if (toggleButton != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: toggleButton,
                    ),
                ],
              );

        final overlayInspector =
            layout.sizeClass.index < AetherWindowSizeClass.expanded.index;
        final upperInspW = math.min(widget.maxInspectorWidth, box.maxWidth);
        final lowerInspW = math.min(
          upperInspW,
          math.min(200.0, math.max(120.0, box.maxWidth - 48)),
        );
        final shouldOpenInspectorOverlay =
            overlayInspector && showInspector && inspectorPane != null;
        _scheduleInspectorOverlaySync(shouldOpenInspectorOverlay);
        final inspectorOverlayWidth = math
            .max(lowerInspW, box.maxWidth * 0.85)
            .clamp(lowerInspW, upperInspW)
            .toDouble();
        final innerBody = overlayInspector
            ? widget.body
            : (inspectorPane == null
                  ? widget.body
                  : AetherSplitView(
                      tone: widget.tone,
                      panes: [
                        AetherSplitPane(
                          ratio: math.max(1.0, availBodyW - initialInspW),
                          minExtent: 240,
                          child: widget.body,
                        ),
                        AetherSplitPane(
                          ratio: initialInspW,
                          minExtent: widget.minInspectorWidth,
                          maxExtent: widget.maxInspectorWidth,
                          visible: showInspector,
                          child: inspectorPane,
                        ),
                      ],
                    ));
        final bodyArea = AetherOverlayAnchor(
          controller: _inspectorOverlay,
          layer: AetherOverlayLayer.drawer,
          modal: true,
          dismissible: true,
          dismissOnOutsideClick: true,
          morphEnabled: false,
          onCancel: () {
            if (_effectiveInspectorVisible) {
              _setInspectorVisible(false);
            }
          },
          builder: (context, anchor, viewport, controller) {
            if (!overlayInspector || inspectorPane == null) {
              return const SizedBox.shrink();
            }
            return Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fromRect(
                  rect: anchor,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: SizedBox(
                      width: inspectorOverlayWidth,
                      child: inspectorPane,
                    ),
                  ),
                ),
              ],
            );
          },
          child: innerBody,
        );

        final content = Column(
          children: [
            ?topArea,
            Expanded(
              key: const ValueKey('aether_app_shell_main_row'),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!compact)
                    AetherNavigationRail(
                      items: widget.items,
                      selectedIndex: widget.selectedIndex,
                      onChanged: widget.onChanged,
                      expanded: _localRailExpanded,
                      collapsible: widget.railCollapsible,
                      onExpandedChanged: _setRailExpanded,
                      title: widget.railTitle,
                      subtitle: widget.railSubtitle,
                      brandIcon: widget.railBrandIcon,
                      tone: widget.tone,
                      header: widget.railHeader,
                      footer: widget.railFooter,
                    ),
                  Expanded(
                    key: const ValueKey('aether_app_shell_body_slot'),
                    child: bodyArea,
                  ),
                ],
              ),
            ),
            ?widget.statusBar,
            if (compact)
              AetherNavigationBar(
                items: widget.items,
                selectedIndex: widget.selectedIndex,
                onChanged: widget.onChanged,
                tone: widget.tone,
                variant: widget.barVariant,
              ),
          ],
        );
        return widget.drawer == null
            ? content
            : AetherDrawer(
                controller: widget.drawerController,
                drawer: widget.drawer!,
                child: content,
              );
      },
    );
  }
}
