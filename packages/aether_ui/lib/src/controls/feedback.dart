part of 'controls.dart';

enum AetherFeedbackTone {
  info(AetherIcons.info),
  success(AetherIcons.checkCircle),
  warning(AetherIcons.warning),
  danger(AetherIcons.error);

  const AetherFeedbackTone(this.icon);
  final AetherIconName icon;
  AetherColorGroup resolve(AetherSemanticColors c) => switch (this) {
    info => c.info,
    success => c.success,
    warning => c.warning,
    danger => c.danger,
  };
  AetherTone get asTone => switch (this) {
    info => AetherTone.primary,
    success => AetherTone.success,
    warning => AetherTone.warning,
    danger => AetherTone.danger,
  };
}

class _ToastMotionSync {
  double swipeX = 0.0;
  double hoverY = 0.0;
  double swipeFade = 1.0;
  double swipeRotationDeg = 0.0;
  final notifier = ValueNotifier<int>(0);
  void emit() => notifier.value++;
  void dispose() => notifier.dispose();
}

class AetherInlineAlert extends StatefulWidget {
  const AetherInlineAlert({
    super.key,
    this.tone = AetherFeedbackTone.info,
    this.title,
    required this.message,
    this.action,
    this.onClose,
    this.open = true,
    this.compact = false,
  });
  final String? title;
  final String message;
  final Widget? action;
  final VoidCallback? onClose;
  final AetherFeedbackTone tone;
  final bool open, compact;
  @override
  State<AetherInlineAlert> createState() => _InlineAlertState();
}

class _InlineAlertState extends State<AetherInlineAlert>
    with _Springs<AetherInlineAlert> {
  bool _internallyClosed = false;
  bool _wasOpen = true;
  bool get _effectiveOpen => widget.open && !_internallyClosed;
  late final _collapse = spring(_effectiveOpen ? 1.0 : 0.0)
    ..updateSpec(
      AetherSpringSpec.withStiffnessAndDampingRatio(
        stiffness: 560,
        dampingRatio: 0.78,
      ),
    );
  late final _iconSpring = spring(_effectiveOpen ? 1.0 : 0.55)
    ..updateSpec(
      AetherSpringSpec.withStiffnessAndDampingRatio(
        stiffness: 820,
        dampingRatio: 0.52,
      ),
    );

  @override
  void initState() {
    super.initState();
    _wasOpen = _effectiveOpen;
  }

  @override
  void didUpdateWidget(AetherInlineAlert old) {
    super.didUpdateWidget(old);
    if (widget.open && !old.open) {
      _internallyClosed = false;
    }
    _syncOpen();
  }

  void _syncOpen() {
    final open = _effectiveOpen;
    _collapse.animateTo(open ? 1.0 : 0.0);
    if (open && !_wasOpen && !reduced) {
      _iconSpring
        ..snapTo(0.55)
        ..animateTo(1.0);
    } else if (!open) {
      _iconSpring.animateTo(0.55);
    }
    _wasOpen = open;
  }

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final ink = widget.tone.resolve(c.semantic);
    final radius = BorderRadius.circular(12);
    final lab = AetherSurfaceLab.maybeOf(context);
    _syncOpen();
    final content = Stack(
      children: [
        Positioned(
          left: 5,
          top: 8,
          bottom: 8,
          width: 3,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: ink.base.withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(1.5),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            widget.compact ? 8 : 11,
            10,
            widget.compact ? 8 : 11,
          ),
          child: Row(
            spacing: 10,
            children: [
              ListenableBuilder(
                listenable: _iconSpring,
                builder: (_, child) => Transform.scale(
                  scale: reduced ? 1.0 : math.max(0.0, _iconSpring.value),
                  child: child,
                ),
                child: AetherIcon(
                  widget.tone.icon,
                  filled: true,
                  color: ink.base,
                  size: widget.compact ? 16 : 18,
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.title != null)
                      AetherText(
                        widget.title!,
                        emphasized: true,
                        color: ink.onContainer,
                      ),
                    AetherText(
                      widget.message,
                      color: ink.onContainer,
                      role: widget.title == null
                          ? AetherTypeRole.bodyMedium
                          : AetherTypeRole.bodySmall,
                    ),
                  ],
                ),
              ),
              ?widget.action,
              if (widget.onClose != null)
                AetherIconButton(
                  icon: AetherIcons.close,
                  semanticLabel: 'Close',
                  size: AetherControlSize.small,
                  onPressed: () {
                    if (!_internallyClosed) {
                      setState(() => _internallyClosed = true);
                      _syncOpen();
                      widget.onClose?.call();
                    }
                  },
                ),
            ],
          ),
        ),
      ],
    );
    final surface = Semantics(
      liveRegion: true,
      child: AetherSurfaceBox(
        lab: lab,
        borderRadius: radius,
        fill: ink.container,
        elevation: 0,
        castShadow: false,
        height: 1.0,
        child: content,
      ),
    );
    return ListenableBuilder(
      listenable: _collapse,
      child: surface,
      builder: (_, child) {
        final v = reduced
            ? (_effectiveOpen ? 1.0 : 0.0)
            : _collapse.value.clamp(0.0, 1.0);
        if (!_effectiveOpen && v <= 0.002) {
          return const SizedBox.shrink();
        }
        return ClipRect(
          child: Align(
            heightFactor: v,
            alignment: Alignment.topCenter,
            child: IgnorePointer(
              ignoring: !_effectiveOpen,
              child: Opacity(opacity: v, child: child),
            ),
          ),
        );
      },
    );
  }
}

class AetherEmptyState extends StatefulWidget {
  const AetherEmptyState({
    super.key,
    required this.title,
    required this.description,
    this.illustration,
    this.primaryAction,
    this.secondaryAction,
    this.visible = true,
  });
  final String title, description;
  final Widget? illustration, primaryAction, secondaryAction;
  final bool visible;
  @override
  State<AetherEmptyState> createState() => _EmptyStateState();
}

class _EmptyStateState extends State<AetherEmptyState>
    with _Springs<AetherEmptyState> {
  late final _entrance = spring(0.0)
    ..updateSpec(
      AetherSpringSpec.withStiffnessAndDampingRatio(
        stiffness: 520,
        dampingRatio: 0.72,
      ),
    );
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      if (!widget.visible) {
        _entrance.snapTo(0.0);
      } else if (reduced) {
        _entrance.snapTo(1.0);
      } else {
        _entrance
          ..snapTo(0.0)
          ..animateTo(1.0);
      }
    } else if (reduced) {
      _entrance.snapTo(widget.visible ? 1.0 : 0.0);
    }
  }

  @override
  void didUpdateWidget(AetherEmptyState old) {
    super.didUpdateWidget(old);
    if (widget.visible != old.visible) {
      if (widget.visible) {
        if (reduced) {
          _entrance.snapTo(1.0);
        } else {
          _entrance
            ..snapTo(0.0)
            ..animateTo(1.0);
        }
      } else {
        _entrance.snapTo(0.0);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        widget.illustration ??
            AetherIcon(AetherIcons.folderOpen, size: 44, color: c.primary),
        AetherText(
          widget.title,
          role: AetherTypeRole.titleMedium,
          textAlign: TextAlign.center,
        ),
        AetherText(
          widget.description,
          textAlign: TextAlign.center,
          color: c.onSurfaceVariant,
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [?widget.secondaryAction, ?widget.primaryAction],
        ),
      ],
    );
    return ClipRect(
      child: ListenableBuilder(
        listenable: _entrance,
        child: content,
        builder: (_, child) {
          final raw = reduced ? (widget.visible ? 1.0 : 0.0) : _entrance.value;
          final clamped = raw.clamp(0.0, 1.0);
          final overshot = raw.clamp(0.0, 1.05);
          return Opacity(
            opacity: clamped,
            child: Transform.translate(
              offset: Offset(0, (1.0 - overshot) * 10.0),
              child: Transform.scale(
                scale: 0.94 + 0.06 * overshot,
                child: child,
              ),
            ),
          );
        },
      ),
    );
  }
}

class AetherToastBanner extends StatefulWidget {
  const AetherToastBanner({
    super.key,
    required this.message,
    this.title,
    this.tone = AetherFeedbackTone.info,
    this.action,
    this.onClose,
    this.onDismissed,
    this.open = true,
    this.enterDirection = -1,
    this.duration = Duration.zero,
    this.pauseOnHover = true,
    this.showProgressBar = true,
    this.swipeToDismiss = true,
    this.elevated = true,
    this.compact = false,
  }) : _managedByQueue = false,
       _motionSync = null,
       _resetToken = 0,
       _onSwipeDismiss = null;

  const AetherToastBanner._queued({
    required this.message,
    this.title,
    this.tone = AetherFeedbackTone.info,
    this.action,
    this.onClose,
    this.enterDirection = 1,
    this.duration = Duration.zero,
    required _ToastMotionSync this._motionSync,
    required this._resetToken,
    required VoidCallback this._onSwipeDismiss,
  }) : open = true,
       pauseOnHover = true,
       showProgressBar = true,
       swipeToDismiss = true,
       elevated = true,
       compact = false,
       onDismissed = null,
       _managedByQueue = true;

  final String message;
  final String? title;
  final AetherFeedbackTone tone;
  final Widget? action;
  final VoidCallback? onClose, onDismissed, _onSwipeDismiss;
  final bool open,
      pauseOnHover,
      showProgressBar,
      swipeToDismiss,
      elevated,
      compact,
      _managedByQueue;
  final int enterDirection, _resetToken;
  final Duration duration;
  final _ToastMotionSync? _motionSync;

  @override
  State<AetherToastBanner> createState() => _ToastBannerState();
}

class _ToastBannerState extends State<AetherToastBanner>
    with SingleTickerProviderStateMixin, _Springs<AetherToastBanner> {
  late final _openSpring = spring(widget._managedByQueue ? 1.0 : 0.0)
    ..addListener(_checkDismissed);
  late final _iconSpring = spring(0.55)
    ..updateSpec(
      AetherSpringSpec.withStiffnessAndDampingRatio(
        stiffness: 680,
        dampingRatio: 0.54,
      ),
    );
  late final _swipeSpring = spring(0.0)
    ..updateSpec(
      AetherSpringSpec.withStiffnessAndDampingRatio(
        stiffness: 700,
        dampingRatio: 0.68,
      ),
    )
    ..addListener(_emitSync);
  late final _hoverY = AetherTimedScalar(0.0)..addListener(_emitSync);
  late final _sheenOpacity = AetherTimedScalar(0.0);
  late final _borderOpacity = AetherTimedScalar(0.34);
  late final _countdownOpacity = AetherTimedScalar(0.72);
  late final _countdownTicker = createTicker(_onCountdownTick);
  final _progress = ValueNotifier<double>(1.0);

  bool _internallyDismissed = false;
  bool _dismissedEmitted = false;
  bool _hovered = false;
  bool _dragging = false;
  bool _swipeDismissing = false;
  bool _init = false;
  double _dragRawX = 0.0;
  double _swipeVelX = 0.0;
  double _lastDragX = 0.0;
  DateTime? _lastDragTime;
  final _pointerNotifier = ValueNotifier<Offset>(Offset.zero);
  double _width = 320.0;
  double _elapsedMs = 0.0;
  Duration? _lastTickElapsed;

  bool get _effectiveOpen => widget.open && !_internallyDismissed;
  bool get _timerPaused => (widget.pauseOnHover && _hovered) || _dragging;
  double get _dragMappedX =>
      _dragRawX >= 0.0 ? _dragRawX : -26.0 * (1.0 - math.exp(_dragRawX / 55.0));

  double get _swipeX => _dragging
      ? _dragMappedX
      : (reduced ? (_swipeDismissing ? 120.0 : 0.0) : _swipeSpring.value);

  double get _swipeFade {
    final sx = _swipeX;
    if (sx <= 0.0) return 1.0;
    return math.max(0.15, 1.0 - (sx / math.max(180.0, _width * 0.55)) * 0.85);
  }

  double get _swipeRotationDeg {
    final sx = _swipeX;
    return sx > 0.0 ? math.min(2.6, sx * 0.011) : math.max(-0.8, sx * 0.015);
  }

  @override
  void initState() {
    super.initState();
  }

  void _emitSync() {
    final sync = widget._motionSync;
    if (sync == null) return;
    sync
      ..swipeX = _swipeX
      ..hoverY = _hoverY.value
      ..swipeFade = _swipeFade
      ..swipeRotationDeg = _swipeRotationDeg
      ..emit();
  }

  void _onCountdownTick(Duration elapsed) {
    final totalMs = widget.duration.inMicroseconds / 1000.0;
    if (totalMs <= 0 || _timerPaused || !_effectiveOpen) {
      _lastTickElapsed = null;
      return;
    }
    if (_lastTickElapsed != null) {
      _elapsedMs += (elapsed - _lastTickElapsed!).inMicroseconds / 1000.0;
    }
    _lastTickElapsed = elapsed;
    final rem = (1.0 - _elapsedMs / totalMs).clamp(0.0, 1.0);
    _progress.value = rem;
    if (_elapsedMs >= totalMs) {
      _countdownTicker.stop();
      _lastTickElapsed = null;
      _dismiss();
    }
  }

  void _syncCountdownTicker() {
    final active =
        widget.duration > Duration.zero && _effectiveOpen && !_timerPaused;
    if (active) {
      if (!_countdownTicker.isActive) {
        _lastTickElapsed = null;
        unawaited(_countdownTicker.start());
      }
    } else {
      _countdownTicker.stop();
      _lastTickElapsed = null;
    }
    _countdownOpacity.animateTo(
      _timerPaused ? 0.95 : 0.72,
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,
    );
  }

  void _dismiss() {
    if (_internallyDismissed) return;
    if (widget._managedByQueue) {
      _internallyDismissed = true;
      _syncCountdownTicker();
      widget.onClose?.call();
      return;
    }
    setState(() => _internallyDismissed = true);
    _syncOpen();
    _syncCountdownTicker();
    widget.onClose?.call();
  }

  void _checkDismissed() {
    if (!widget._managedByQueue &&
        !_effectiveOpen &&
        !_dismissedEmitted &&
        _openSpring.value <= 0.008) {
      _dismissedEmitted = true;
      widget.onDismissed?.call();
    }
  }

  void _syncOpen() {
    if (widget._managedByQueue) return;
    final open = _effectiveOpen;
    _openSpring.drive(AetherMotionTokens.toast, open);
    if (!open && reduced && !_dismissedEmitted) {
      _dismissedEmitted = true;
      widget.onDismissed?.call();
    }
  }

  void _syncHoverVisuals(bool dark) {
    final targetHoverY = (_hovered && !_dragging && _effectiveOpen)
        ? (widget.elevated ? -1.5 : -0.5)
        : 0.0;
    _hoverY.animateTo(
      targetHoverY,
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOutCubic,
    );
    final targetSheen = (_hovered && !reduced)
        ? (dark
              ? (widget.elevated ? 0.14 : 0.09)
              : (widget.elevated ? 0.10 : 0.06))
        : 0.0;
    _sheenOpacity.animateTo(
      targetSheen,
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
    );
    _borderOpacity.animateTo(
      _hovered ? 0.56 : 0.34,
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _hoverY.reduceMotion = reduced;
    _sheenOpacity.reduceMotion = reduced;
    _borderOpacity.reduceMotion = reduced;
    _countdownOpacity.reduceMotion = reduced;
    if (reduced) {
      _iconSpring.snapTo(_effectiveOpen ? 1.0 : 0.55);
      _swipeSpring.snapTo(0.0);
    }
    if (!_init) {
      _init = true;
      if (!widget._managedByQueue) {
        if (widget.open) {
          _openSpring.drive(AetherMotionTokens.toast, true);
        } else {
          _openSpring.snapTo(0.0);
        }
      }
      if (!reduced && _effectiveOpen) {
        _iconSpring
          ..snapTo(0.55)
          ..animateTo(1.0);
      } else {
        _iconSpring.snapTo(_effectiveOpen ? 1.0 : 0.55);
      }
    }
    _syncCountdownTicker();
  }

  @override
  void didUpdateWidget(AetherToastBanner old) {
    super.didUpdateWidget(old);
    if (widget._resetToken != old._resetToken) {
      _elapsedMs = 0.0;
      _lastTickElapsed = null;
      _progress.value = 1.0;
      if (!reduced) {
        _iconSpring
          ..snapTo(0.55)
          ..animateTo(1.0);
      }
    }
    if (widget.open && !old.open) {
      _internallyDismissed = false;
      _dismissedEmitted = false;
      _swipeDismissing = false;
      _dragging = false;
      _dragRawX = 0.0;
      _elapsedMs = 0.0;
      _lastTickElapsed = null;
      _progress.value = 1.0;
      _swipeSpring.snapTo(0.0);
      if (!reduced) {
        _iconSpring
          ..snapTo(0.55)
          ..animateTo(1.0);
      }
    }
    _syncOpen();
    _syncCountdownTicker();
  }

  @override
  void dispose() {
    _countdownTicker.dispose();
    _progress.dispose();
    _pointerNotifier.dispose();
    _hoverY.dispose();
    _sheenOpacity.dispose();
    _borderOpacity.dispose();
    _countdownOpacity.dispose();
    super.dispose();
  }

  void _onDragStart(DragStartDetails d) {
    if (!_effectiveOpen || !widget.swipeToDismiss) return;
    _dragRawX = 0.0;
    _lastDragX = d.localPosition.dx;
    _lastDragTime = DateTime.now();
    _swipeVelX = 0.0;
    setState(() => _dragging = true);
    _syncCountdownTicker();
    _emitSync();
  }

  void _onDragUpdate(DragUpdateDetails d) {
    if (!_dragging) return;
    final now = DateTime.now();
    final dt = math.max(1, now.difference(_lastDragTime ?? now).inMilliseconds);
    final vx = (d.localPosition.dx - _lastDragX) * 1000.0 / dt;
    _swipeVelX = _swipeVelX * 0.4 + vx * 0.6;
    _lastDragX = d.localPosition.dx;
    _lastDragTime = now;
    _dragRawX += d.delta.dx;
    _swipeSpring.snapTo(_dragMappedX);
    _emitSync();
  }

  void _onDragEnd([Object? _]) {
    if (!_dragging) return;
    final rawDx = _dragRawX;
    final vx = _swipeVelX;
    final threshold = math.min(100.0, _width * 0.28);
    final dismiss = rawDx > threshold || (rawDx > 36.0 && vx > 450.0);
    setState(() {
      _dragging = false;
      if (dismiss) {
        _swipeDismissing = true;
      } else {
        _dragRawX = 0.0;
      }
    });
    if (dismiss) {
      _swipeSpring.animateTo(math.max(240.0, _width * 0.55));
      if (widget._managedByQueue) {
        widget._onSwipeDismiss?.call();
      } else {
        _dismiss();
      }
    } else {
      _swipeSpring.animateTo(0.0);
    }
    _syncCountdownTicker();
    _emitSync();
  }

  void _onDragCancel() {
    if (!_dragging) return;
    setState(() {
      _dragging = false;
      _dragRawX = 0.0;
    });
    _swipeSpring.animateTo(0.0);
    _syncCountdownTicker();
    _emitSync();
  }

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final dark = c.scheme.brightness == Brightness.dark;
    final ink = widget.tone.resolve(c.semantic);
    final line = AetherTheme.layoutOf(context).hairline;
    final radius = BorderRadius.circular(12);
    final lab = AetherSurfaceLab.maybeOf(context);
    final decorative = AetherTheme.performanceOf(context)
        .decorativeMotionEnabled;
    _syncHoverVisuals(dark);
    final elevation = widget.elevated ? (_hovered ? 3 : 2) : (_hovered ? 1 : 0);
    final wellSize = widget.compact ? 26.0 : 32.0;

    final card = LayoutBuilder(
      builder: (ctx, constraints) {
        if (constraints.hasBoundedWidth) {
          _width = constraints.maxWidth;
        }
        return Semantics(
          liveRegion: true,
          child: AetherSurfaceBox(
            lab: lab,
            borderRadius: radius,
            fill: ink.container,
            elevation: elevation,
            castShadow: widget.elevated || _hovered,
            height: widget.elevated ? 1.5 : 1.0,
            child: CustomPaint(
              foregroundPainter: _ToastOverlayPainter(
                listenable: Listenable.merge([
                  _sheenOpacity,
                  _borderOpacity,
                  _countdownOpacity,
                  _progress,
                  _pointerNotifier,
                ]),
                borderRadius: radius,
                accentColor: ink.base,
                lineWidth: line,
                pointerPos: _pointerNotifier,
                sheenOpacity: _sheenOpacity,
                borderOpacity: _borderOpacity,
                showCountdown:
                    widget.duration > Duration.zero && widget.showProgressBar,
                countdownFraction: _progress,
                countdownOpacity: _countdownOpacity,
                decorative: decorative,
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  widget.compact ? 8 : 11,
                  10,
                  widget.compact ? 8 : 11,
                ),
                child: Row(
                  spacing: 11,
                  children: [
                    ListenableBuilder(
                      listenable: _iconSpring,
                      builder: (_, child) => Transform.scale(
                        scale: reduced ? 1.0 : _iconSpring.value,
                        child: child,
                      ),
                      child: Container(
                        width: wellSize,
                        height: wellSize,
                        decoration: BoxDecoration(
                          color: ink.base.withValues(alpha: dark ? 0.18 : 0.14),
                          borderRadius: BorderRadius.circular(
                            widget.compact ? 8 : 10,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: AetherIcon(
                          widget.tone.icon,
                          filled: true,
                          color: ink.base,
                          size: widget.compact ? 16 : 18,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        spacing: 2,
                        children: [
                          if (widget.title != null && widget.title!.isNotEmpty)
                            AetherText(
                              widget.title!,
                              emphasized: true,
                              color: ink.onContainer,
                            ),
                          AetherText(
                            widget.message,
                            color: ink.onContainer,
                            role: widget.title == null
                                ? AetherTypeRole.bodyMedium
                                : AetherTypeRole.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    ?widget.action,
                    if (widget.onClose != null)
                      AetherIconButton(
                        icon: AetherIcons.close,
                        semanticLabel: 'Close',
                        size: AetherControlSize.small,
                        onPressed: _dismiss,
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );

    final interactive = MouseRegion(
      cursor: _dragging ? SystemMouseCursors.grabbing : MouseCursor.defer,
      onEnter: (e) {
        _pointerNotifier.value = e.localPosition;
        setState(() => _hovered = true);
        _syncHoverVisuals(dark);
        _syncCountdownTicker();
      },
      onHover: (e) {
        _pointerNotifier.value = e.localPosition;
        if (!_hovered) {
          setState(() => _hovered = true);
          _syncHoverVisuals(dark);
          _syncCountdownTicker();
        }
      },
      onExit: (_) {
        setState(() => _hovered = false);
        _syncHoverVisuals(dark);
        _syncCountdownTicker();
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: widget.swipeToDismiss && _effectiveOpen
            ? _onDragStart
            : null,
        onHorizontalDragUpdate: widget.swipeToDismiss && _effectiveOpen
            ? _onDragUpdate
            : null,
        onHorizontalDragEnd: widget.swipeToDismiss && _effectiveOpen
            ? _onDragEnd
            : null,
        onHorizontalDragCancel: widget.swipeToDismiss && _effectiveOpen
            ? _onDragCancel
            : null,
        child: card,
      ),
    );

    final channels = widget._managedByQueue
        ? Listenable.merge([_swipeSpring, _hoverY])
        : Listenable.merge([_openSpring, _swipeSpring, _hoverY]);

    return ListenableBuilder(
      listenable: channels,
      child: interactive,
      builder: (_, child) {
        final openVal = widget._managedByQueue
            ? 1.0
            : (reduced ? (_effectiveOpen ? 1.0 : 0.0) : _openSpring.value);
        final openClamped = openVal.clamp(0.0, 1.0);
        if (!widget._managedByQueue &&
            !_effectiveOpen &&
            openClamped <= 0.005) {
          return const SizedBox.shrink();
        }
        final baseOpacity = widget._managedByQueue
            ? 1.0
            : (_effectiveOpen
                  ? math.min(1.0, openClamped * 1.25)
                  : math.pow(openClamped, 1.6).toDouble());
        final opacity = (baseOpacity * _swipeFade).clamp(0.0, 1.0);
        final enterY = widget._managedByQueue
            ? 0.0
            : (1.0 - openVal) * (widget.enterDirection * 14.0);
        final scale = widget._managedByQueue ? 1.0 : (0.94 + 0.06 * openVal);
        final angleRad = _swipeRotationDeg * math.pi / 180.0;
        return IgnorePointer(
          ignoring: !_effectiveOpen,
          child: Opacity(
            opacity: opacity,
            child: Transform.translate(
              offset: Offset(_swipeX, enterY + _hoverY.value),
              child: Transform.rotate(
                angle: angleRad,
                child: Transform.scale(scale: scale, child: child),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ToastOverlayPainter extends CustomPainter {
  _ToastOverlayPainter({
    required Listenable listenable,
    required this.borderRadius,
    required this.accentColor,
    required this.lineWidth,
    required this.pointerPos,
    required this.sheenOpacity,
    required this.borderOpacity,
    required this.showCountdown,
    required this.countdownFraction,
    required this.countdownOpacity,
    required this.decorative,
  }) : super(repaint: listenable);

  final BorderRadius borderRadius;
  final Color accentColor;
  final double lineWidth;
  final ValueListenable<Offset> pointerPos;
  final AetherTimedScalar sheenOpacity, borderOpacity, countdownOpacity;
  final bool showCountdown, decorative;
  final ValueNotifier<double> countdownFraction;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    // Cursor-following specular sheen (exact Qt specular_glow.png profile).
    final sheen = sheenOpacity.value;
    if (decorative && sheen > 0.002) {
      drawAetherSpecularGlow(
        canvas,
        rect,
        borderRadius,
        center: pointerPos.value,
        radius: math.max(110.0, size.width * 0.325),
        opacity: sheen,
      );
    }
    // Countdown bar at bottom edge.
    if (showCountdown) {
      final frac = countdownFraction.value.clamp(0.0, 1.0);
      final barW = math.max(0.0, (size.width - 16.0) * frac);
      if (barW > 0.5) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(8.0, size.height - 5.0, barW, 2.5),
            const Radius.circular(1.25),
          ),
          Paint()
            ..color = accentColor.withValues(
              alpha: accentColor.a * countdownOpacity.value,
            ),
        );
      }
    }
    // Subtle hover-brightened border overlay.
    final bAlpha = borderOpacity.value;
    if (bAlpha > 0.002) {
      final rrect = borderRadius.toRRect(rect).deflate(lineWidth / 2);
      canvas.drawRRect(
        rrect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = lineWidth
          ..color = accentColor.withValues(alpha: accentColor.a * bAlpha),
      );
    }
  }

  @override
  bool shouldRepaint(_ToastOverlayPainter old) =>
      old.borderRadius != borderRadius ||
      old.accentColor != accentColor ||
      old.lineWidth != lineWidth ||
      old.pointerPos != pointerPos ||
      old.sheenOpacity != sheenOpacity ||
      old.borderOpacity != borderOpacity ||
      old.showCountdown != showCountdown ||
      old.countdownFraction != countdownFraction ||
      old.countdownOpacity != countdownOpacity ||
      old.decorative != decorative;
}

class _Notice {
  _Notice(
    this.message,
    this.title,
    this.tone,
    this.duration,
    this.actionLabel,
    this.onAction,
    this.dedupeKey,
  );
  String message;
  String? title;
  AetherFeedbackTone tone;
  Duration duration;
  String? actionLabel;
  VoidCallback? onAction;
  final String? dedupeKey;
  int repeatCount = 1;
  int revision = 0;
  bool closing = false;
}

/// FIFO. Waiting notices start their timeout only when mounted.
class AetherToastQueue extends ChangeNotifier {
  AetherToastQueue({this.maxVisible = 4}) : assert(maxVisible > 0);
  final int maxVisible;
  final _items = <_Notice>[];
  int get length => _items.length;
  int get visibleCount => math.min(maxVisible, length);
  VoidCallback show(
    String message, {
    String? title,
    AetherFeedbackTone tone = AetherFeedbackTone.info,
    Duration duration = const Duration(seconds: 4),
    String? actionLabel,
    VoidCallback? onAction,
    String? dedupeKey,
  }) {
    if (dedupeKey != null && dedupeKey.isNotEmpty) {
      for (final existing in _items) {
        if (!existing.closing && existing.dedupeKey == dedupeKey) {
          existing
            ..message = message
            ..title = title
            ..tone = tone
            ..duration = duration
            ..actionLabel = actionLabel
            ..onAction = onAction
            ..repeatCount += 1
            ..revision += 1;
          notifyListeners();
          return () => _dismiss(existing);
        }
      }
    }
    final item = _Notice(
      message,
      title,
      tone,
      duration,
      actionLabel,
      onAction,
      dedupeKey,
    );
    _items.add(item);
    notifyListeners();
    return () => _dismiss(item);
  }

  void _dismiss(_Notice item) {
    final i = _items.indexOf(item);
    if (i < 0 || item.closing) return;
    if (i >= maxVisible) {
      _items.removeAt(i);
    } else {
      item.closing = true;
    }
    notifyListeners();
  }

  void dismissAll() {
    if (length > maxVisible) _items.removeRange(maxVisible, length);
    for (final item in _items) {
      item.closing = true;
    }
    notifyListeners();
  }

  void _remove(_Notice item) {
    if (_items.remove(item)) notifyListeners();
  }

  @override
  void dispose() {
    _items.clear();
    super.dispose();
  }
}

/// Installed automatically by AetherOverlayHost.
class AetherToastManager extends StatefulWidget {
  const AetherToastManager({
    super.key,
    required this.child,
    this.queue,
    this.alignTop = false,
    this.alignRight = true,
    this.alignCenter = false,
    this.adaptToMobile = false,
    this.extraMargin,
    this.stackSpacing = 10.0,
    this.maxWidth = 380.0,
    this.margin = 16.0,
  });
  final Widget child;
  final AetherToastQueue? queue;
  final bool alignTop, alignRight, alignCenter, adaptToMobile;
  final EdgeInsetsGeometry? extraMargin;
  final double stackSpacing, maxWidth, margin;
  static AetherToastQueue of(BuildContext context) =>
      context.findAncestorStateOfType<_ManagerState>()!.queue;
  @override
  State<AetherToastManager> createState() => _ManagerState();
}

class _ManagerState extends State<AetherToastManager> {
  final local = AetherToastQueue();
  AetherToastQueue get queue => widget.queue ?? local;
  final handle = AetherOverlayController();
  final _heights = <_Notice, double>{};
  int _layoutRev = 0;

  @override
  void initState() {
    super.initState();
    queue.addListener(sync);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) sync();
    });
  }

  @override
  void didUpdateWidget(AetherToastManager old) {
    super.didUpdateWidget(old);
    if (old.queue != widget.queue) {
      (old.queue ?? local).removeListener(sync);
      queue.addListener(sync);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) sync();
      });
    }
    if (old.alignTop != widget.alignTop ||
        old.alignRight != widget.alignRight ||
        old.alignCenter != widget.alignCenter ||
        old.adaptToMobile != widget.adaptToMobile ||
        old.extraMargin != widget.extraMargin ||
        old.stackSpacing != widget.stackSpacing) {
      _layoutRev++;
    }
  }

  void sync() {
    if (queue.length > 0) {
      handle.open();
    } else {
      handle.close();
    }
    _heights.removeWhere((k, _) => !queue._items.contains(k));
  }

  void _reportHeight(_Notice item, double h) {
    final prev = _heights[item];
    if (prev != null && (prev - h).abs() < 0.5) return;
    _heights[item] = h;
    if (mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _layoutRev++);
      });
    }
  }

  double _targetYFor(
    int index,
    List<_Notice> visible,
    double areaHeight,
    bool alignTop,
  ) {
    var offset = 0.0;
    if (alignTop) {
      for (var i = 0; i < index; i++) {
        if (!visible[i].closing) {
          offset += (_heights[visible[i]] ?? 56.0) + widget.stackSpacing;
        }
      }
      return offset;
    }
    // Bottom-aligned: older items sit higher so closing a newer item shifts them down.
    for (var i = visible.length - 1; i > index; i--) {
      if (!visible[i].closing) {
        offset += (_heights[visible[i]] ?? 56.0) + widget.stackSpacing;
      }
    }
    final selfH = _heights[visible[index]] ?? 56.0;
    return math.max(0.0, areaHeight - offset - selfH);
  }

  @override
  void dispose() {
    queue.removeListener(sync);
    local.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final compact =
        AetherTheme.layoutOf(context).sizeClass ==
        AetherWindowSizeClass.compact;
    final effectiveTop = widget.alignTop || (widget.adaptToMobile && compact);
    final effectiveCenter =
        widget.alignCenter || (widget.adaptToMobile && compact);
    final align = effectiveTop
        ? (effectiveCenter
              ? Alignment.topCenter
              : (widget.alignRight ? Alignment.topRight : Alignment.topLeft))
        : (effectiveCenter
              ? Alignment.bottomCenter
              : (widget.alignRight
                    ? Alignment.bottomRight
                    : Alignment.bottomLeft));
    return AetherOverlayAnchor(
      layer: AetherOverlayLayer.toast,
      passive: true,
      controller: handle,
      builder: (ctx, _, _, _) {
        final extra =
            widget.extraMargin?.resolve(Directionality.of(ctx)) ??
            EdgeInsets.zero;
        return Padding(
          padding: MediaQuery.viewInsetsOf(ctx),
          child: SafeArea(
            child: Padding(
              padding: EdgeInsets.all(widget.margin) + extra,
              child: Align(
                alignment: align,
                child: Material(
                  type: MaterialType.transparency,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: widget.maxWidth),
                    child: LayoutBuilder(
                      builder: (_, constraints) {
                        final areaH = constraints.hasBoundedHeight
                            ? constraints.maxHeight
                            : 600.0;
                        return ListenableBuilder(
                          listenable: queue,
                          builder: (_, _) {
                            final visible = queue._items
                                .take(queue.maxVisible)
                                .toList();
                            if (visible.isEmpty) return const SizedBox.shrink();
                            return Stack(
                              clipBehavior: Clip.none,
                              children: [
                                for (final (i, item) in visible.indexed)
                                  _ToastSlot(
                                    key: ObjectKey(item),
                                    item: item,
                                    queue: queue,
                                    targetY: _targetYFor(
                                      i,
                                      visible,
                                      areaH,
                                      effectiveTop,
                                    ),
                                    enterDirection: effectiveTop ? -1 : 1,
                                    layoutRev: _layoutRev,
                                    onHeight: (h) => _reportHeight(item, h),
                                  ),
                              ],
                            );
                          },
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}

class _ToastSlot extends StatefulWidget {
  const _ToastSlot({
    super.key,
    required this.item,
    required this.queue,
    required this.targetY,
    required this.enterDirection,
    required this.layoutRev,
    required this.onHeight,
  });
  final _Notice item;
  final AetherToastQueue queue;
  final double targetY;
  final int enterDirection, layoutRev;
  final ValueChanged<double> onHeight;
  @override
  State<_ToastSlot> createState() => _ToastState();
}

class _ToastState extends State<_ToastSlot> with _Springs<_ToastSlot> {
  late final slide = spring(0.0);
  late final _ySpring = spring(widget.targetY)
    ..updateSpec(
      AetherSpringSpec.withStiffnessAndDampingRatio(
        stiffness: 520,
        dampingRatio: 0.78,
      ),
    );
  final _motionSync = _ToastMotionSync();
  final _measureKey = GlobalKey();
  bool queued = false;
  bool _yInit = false;

  void close() => widget.queue._dismiss(widget.item);

  void finish() {
    if (!widget.item.closing ||
        slide.target != 0 ||
        slide.isAnimating ||
        queued) {
      return;
    }
    queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.queue._remove(widget.item);
    });
  }

  void _measure() {
    final box = _measureKey.currentContext?.findRenderObject();
    if (box is RenderBox && box.hasSize) {
      widget.onHeight(box.size.height);
    }
  }

  @override
  void initState() {
    super.initState();
    slide.addListener(finish);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _measure();
    });
  }

  @override
  void didUpdateWidget(_ToastSlot old) {
    super.didUpdateWidget(old);
    if (old.item.revision != widget.item.revision ||
        old.layoutRev != widget.layoutRev) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _measure();
      });
    }
  }

  @override
  void dispose() {
    _motionSync.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.item;
    slide.drive(AetherMotionTokens.toast, !n.closing);
    if (!_yInit) {
      _yInit = true;
      _ySpring.snapTo(widget.targetY);
    } else if (reduced) {
      _ySpring.snapTo(widget.targetY);
    } else {
      _ySpring.animateTo(widget.targetY);
    }
    finish();

    final banner = KeyedSubtree(
      key: _measureKey,
      child: AetherToastBanner._queued(
        message: n.message,
        title: n.title,
        tone: n.tone,
        duration: n.duration,
        enterDirection: widget.enterDirection,
        motionSync: _motionSync,
        resetToken: n.revision,
        onClose: close,
        onSwipeDismiss: close,
        action: n.actionLabel == null
            ? null
            : AetherButton(
                label: n.actionLabel!,
                size: AetherControlSize.small,
                onPressed: () {
                  close();
                  n.onAction?.call();
                },
              ),
      ),
    );

    return ListenableBuilder(
      listenable: Listenable.merge([slide, _ySpring]),
      child: banner,
      builder: (_, child) {
        final openVal = reduced ? (n.closing ? 0.0 : 1.0) : slide.value;
        final openClamped = openVal.clamp(0.0, 1.0);
        final visualY = (1.0 - openVal) * (widget.enterDirection * 14.0);
        final visualScale = 0.94 + 0.06 * openVal;
        final opacity =
            (n.closing
                    ? math.pow(openClamped, 1.6).toDouble()
                    : math.min(1.0, openClamped * 1.25))
                .clamp(0.0, 1.0);
        final y = reduced ? widget.targetY : _ySpring.value;
        return Positioned(
          left: 0,
          right: 0,
          top: y,
          child: IgnorePointer(
            ignoring: n.closing,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Opacity(
                  opacity: opacity,
                  child: Transform.translate(
                    offset: Offset(0, visualY),
                    child: Transform.scale(scale: visualScale, child: child),
                  ),
                ),
                if (n.repeatCount > 1)
                  Positioned(
                    top: -6,
                    right: -4,
                    child: IgnorePointer(
                      child: ListenableBuilder(
                        listenable: _motionSync.notifier,
                        builder: (_, badge) => Opacity(
                          opacity: opacity,
                          child: Transform.translate(
                            offset: Offset(
                              _motionSync.swipeX,
                              visualY + _motionSync.hoverY,
                            ),
                            child: Transform.scale(
                              scale: visualScale,
                              child: badge,
                            ),
                          ),
                        ),
                        child: AetherBadge(
                          count: n.repeatCount,
                          tone: n.tone.asTone,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
