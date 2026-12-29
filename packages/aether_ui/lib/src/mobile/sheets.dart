part of 'mobile.dart';

enum AetherSheetDetent { peek, half, full }

AetherSpringSpec _mobileSpec(double k, double z) =>
    AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: k,
      dampingRatio: z,
    );

class _MobileTimedStateLayer extends StatefulWidget {
  const _MobileTimedStateLayer({
    this.hovered = false,
    this.pressed = false,
    required this.color,
    this.borderRadius = BorderRadius.zero,
    this.child,
  });
  final bool hovered, pressed;
  final Color color;
  final BorderRadius borderRadius;
  final Widget? child;
  @override
  State<_MobileTimedStateLayer> createState() => _MobileTimedStateLayerState();
}

class _MobileTimedStateLayerState extends State<_MobileTimedStateLayer>
    with SingleTickerProviderStateMixin {
  late final _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 120),
  );
  bool _primed = false;
  bool _reduce = false;
  bool _hoverSuppressed = false;

  void _sync() {
    final target = widget.pressed
        ? 0.12
        : (widget.hovered && !_hoverSuppressed)
        ? 0.08
        : 0.0;
    if (!_primed || _reduce) {
      _primed = true;
      _ctrl.value = target;
      return;
    }
    unawaited(
      _ctrl.animateTo(
        target,
        duration: Duration(milliseconds: widget.pressed ? 60 : 120),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduce = AetherTheme.motionOf(context).reduceMotion;
    _hoverSuppressed = AetherTheme.modalityOf(context).hoverSuppressed;
    _sync();
  }

  @override
  void didUpdateWidget(_MobileTimedStateLayer old) {
    super.didUpdateWidget(old);
    if (old.hovered != widget.hovered || old.pressed != widget.pressed) {
      _sync();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: _MobileTimedLayerPainter(
      _ctrl,
      widget.color,
      widget.borderRadius,
    ),
    child: widget.child,
  );
}

class _MobileTimedLayerPainter extends CustomPainter {
  _MobileTimedLayerPainter(this.opacity, this.color, this.radius)
    : super(repaint: opacity);
  final Animation<double> opacity;
  final Color color;
  final BorderRadius radius;
  @override
  void paint(Canvas canvas, Size size) {
    final a = opacity.value.clamp(0.0, 0.16);
    if (a <= 0.0005 || color.a <= 0) return;
    canvas.drawRRect(
      radius.toRRect(Offset.zero & size),
      Paint()..color = color.withValues(alpha: color.a * a),
    );
  }

  @override
  bool shouldRepaint(_MobileTimedLayerPainter old) =>
      old.color != color || old.radius != radius || old.opacity != opacity;
  @override
  bool? hitTest(Offset position) => false;
}

typedef AetherSheetDetentRatios = ({double peek, double half, double full});

/// Programmatic controller for [AetherBottomSheet], [AetherPersistentBottomSheet],
/// and [showAetherBottomSheet].
class AetherSheetController extends ChangeNotifier {
  AetherSheetController({
    AetherSheetDetent initialDetent = AetherSheetDetent.half,
  }) : _currentDetent = initialDetent;

  AetherSheetDetent _currentDetent;
  void Function(AetherSheetDetent detent, bool animate)? _onMove;
  VoidCallback? _onClose;

  AetherSheetDetent get currentDetent => _currentDetent;
  bool get isAttached => _onMove != null;

  void _attach({
    required void Function(AetherSheetDetent detent, bool animate) onMove,
    required VoidCallback onClose,
  }) {
    _onMove = onMove;
    _onClose = onClose;
  }

  void _detach() {
    _onMove = null;
    _onClose = null;
  }

  void _syncDetent(AetherSheetDetent next) {
    if (_currentDetent == next) return;
    _currentDetent = next;
    notifyListeners();
  }

  void animateTo(AetherSheetDetent detent) {
    final changed = _currentDetent != detent;
    _currentDetent = detent;
    _onMove?.call(detent, true);
    if (changed) notifyListeners();
  }

  void jumpTo(AetherSheetDetent detent) {
    final changed = _currentDetent != detent;
    _currentDetent = detent;
    _onMove?.call(detent, false);
    if (changed) notifyListeners();
  }

  void close() => _onClose?.call();
}

class AetherBottomSheet extends StatefulWidget {
  const AetherBottomSheet({
    super.key,
    required this.trigger,
    required this.child,
    this.controller,
    this.sheetController,
    this.header,
    this.footer,
    this.initialDetent = AetherSheetDetent.half,
    this.detentRatios,
    this.onDetentChanged,
    this.modal = true,
    this.dismissible = true,
    this.nestedScroll = true,
  });
  final AetherTriggerBuilder trigger;
  final Widget child;
  final Widget? header, footer;
  final AetherOverlayController? controller;
  final AetherSheetController? sheetController;
  final AetherSheetDetent initialDetent;
  final AetherSheetDetentRatios? detentRatios;
  final ValueChanged<AetherSheetDetent>? onDetentChanged;
  final bool modal, dismissible, nestedScroll;
  @override
  State<AetherBottomSheet> createState() => _AetherBottomSheetState();
}

class _AetherBottomSheetState extends State<AetherBottomSheet> {
  final _scrim = ValueNotifier<double>(1.0);
  @override
  void dispose() {
    _scrim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AetherOverlayAnchor(
    controller: widget.controller,
    modal: widget.modal,
    layer: AetherOverlayLayer.dialog,
    dismissible: widget.dismissible,
    dismissOnOutsideClick: widget.modal && widget.dismissible,
    scrimFactor: widget.modal ? _scrim : null,
    transitionDurations: const (
      enter: Duration(milliseconds: 280),
      exit: Duration(milliseconds: 200),
    ),
    transitionCurves: const (
      enter: Curves.easeOutQuint,
      exit: Curves.easeInCubic,
    ),
    builder: (context, _, size, c) => _Sheet(
      progressListenable: c.progress,
      progressValue: () => c.progress.value,
      onClose: ([_]) => c.close(),
      bottomConfig: _BottomSheetConfig(
        child: widget.child,
        header: widget.header,
        footer: widget.footer,
        sheetController: widget.sheetController,
        initialDetent: widget.initialDetent,
        detentRatios: widget.detentRatios,
        onDetentChanged: widget.onDetentChanged,
        dismissible: widget.dismissible,
        nestedScroll: widget.nestedScroll,
      ),
      scrimFactor: widget.modal ? _scrim : null,
    ),
    childBuilder: (context, handle) => widget.trigger(context, handle.open),
  );
}

/// Inline non-modal persistent bottom sheet suitable for placing inside a
/// [Stack] over a canvas without blocking background pointer interaction.
class AetherPersistentBottomSheet extends StatefulWidget {
  const AetherPersistentBottomSheet({
    super.key,
    required this.visible,
    required this.child,
    this.header,
    this.footer,
    this.controller,
    this.initialDetent = AetherSheetDetent.half,
    this.detentRatios,
    this.onDetentChanged,
    this.onDismissed,
    this.dismissible = true,
    this.nestedScroll = true,
  });

  final bool visible, dismissible, nestedScroll;
  final Widget child;
  final Widget? header, footer;
  final AetherSheetController? controller;
  final AetherSheetDetent initialDetent;
  final AetherSheetDetentRatios? detentRatios;
  final ValueChanged<AetherSheetDetent>? onDetentChanged;
  final VoidCallback? onDismissed;

  @override
  State<AetherPersistentBottomSheet> createState() =>
      _AetherPersistentBottomSheetState();
}

class _AetherPersistentBottomSheetState
    extends State<AetherPersistentBottomSheet> {
  late final AetherSpringController _open = _spring(widget.visible ? 1.0 : 0.0);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _open.reduceMotion = AetherTheme.motionOf(context).reduceMotion;
  }

  @override
  void didUpdateWidget(AetherPersistentBottomSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible != widget.visible) {
      _open.animateTo(widget.visible ? 1.0 : 0.0);
    }
  }

  @override
  void dispose() {
    _open.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _open,
    builder: (context, _) {
      if (!widget.visible && _open.value <= 0.002 && !_open.isAnimating) {
        return const SizedBox.shrink();
      }
      return IgnorePointer(
        ignoring: !widget.visible,
        child: _Sheet(
          progressListenable: _open,
          progressValue: () => _open.value,
          onClose: ([_]) {
            _open.animateTo(0.0);
            widget.onDismissed?.call();
          },
          bottomConfig: _BottomSheetConfig(
            child: widget.child,
            header: widget.header,
            footer: widget.footer,
            sheetController: widget.controller,
            initialDetent: widget.initialDetent,
            detentRatios: widget.detentRatios,
            onDetentChanged: widget.onDetentChanged,
            dismissible: widget.dismissible,
            nestedScroll: widget.nestedScroll,
          ),
        ),
      );
    },
  );
}

class AetherActionSheetItem {
  const AetherActionSheetItem(
    this.label, {
    this.value,
    this.icon,
    this.subtitle,
    this.destructive = false,
    this.disabled = false,
    this.onPressed,
  });
  final String label;
  final Object? value;
  final String? subtitle;
  final AetherIconName? icon;
  final bool destructive, disabled;
  final VoidCallback? onPressed;
}

class AetherActionSheet extends StatefulWidget {
  const AetherActionSheet({
    super.key,
    required this.trigger,
    required this.items,
    this.title,
    this.message,
    this.controller,
    this.cancelLabel = 'Cancel',
    this.onCancel,
    this.showCancel = true,
  });
  final AetherTriggerBuilder trigger;
  final List<AetherActionSheetItem> items;
  final String? title, message;
  final AetherOverlayController? controller;
  final String cancelLabel;
  final VoidCallback? onCancel;
  final bool showCancel;
  @override
  State<AetherActionSheet> createState() => _AetherActionSheetState();
}

class _AetherActionSheetState extends State<AetherActionSheet> {
  final _scrim = ValueNotifier<double>(1.0);
  @override
  void dispose() {
    _scrim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AetherOverlayAnchor(
    controller: widget.controller,
    modal: true,
    layer: AetherOverlayLayer.dialog,
    scrimFactor: _scrim,
    transitionDurations: const (
      enter: Duration(milliseconds: 240),
      exit: Duration(milliseconds: 165),
    ),
    transitionCurves: const (
      enter: Curves.easeOutQuint,
      exit: Curves.easeInCubic,
    ),
    builder: (context, _, size, c) => _Sheet(
      progressListenable: c.progress,
      progressValue: () => c.progress.value,
      onClose: ([_]) => c.close(),
      actionConfig: _ActionSheetConfig(
        title: widget.title,
        message: widget.message,
        items: widget.items,
        cancelLabel: widget.cancelLabel,
        onCancel: widget.onCancel,
        showCancel: widget.showCancel,
      ),
      scrimFactor: _scrim,
    ),
    childBuilder: (context, handle) => widget.trigger(context, handle.open),
  );
}

class _BottomSheetConfig {
  const _BottomSheetConfig({
    required this.child,
    this.header,
    this.footer,
    this.sheetController,
    required this.initialDetent,
    this.detentRatios,
    this.onDetentChanged,
    required this.dismissible,
    required this.nestedScroll,
  });
  final Widget child;
  final Widget? header, footer;
  final AetherSheetController? sheetController;
  final AetherSheetDetent initialDetent;
  final AetherSheetDetentRatios? detentRatios;
  final ValueChanged<AetherSheetDetent>? onDetentChanged;
  final bool dismissible, nestedScroll;
}

class _ActionSheetConfig {
  const _ActionSheetConfig({
    this.title,
    this.message,
    required this.items,
    required this.cancelLabel,
    this.onCancel,
    required this.showCancel,
  });
  final String? title, message;
  final List<AetherActionSheetItem> items;
  final String cancelLabel;
  final VoidCallback? onCancel;
  final bool showCancel;
}

class _AetherSheetRoute<T> extends PopupRoute<T> {
  _AetherSheetRoute({
    required this.sheetBuilder,
    required this.scrimColor,
    required this.isDark,
    required this.reduceMotion,
    required this.dismissible,
    required this.label,
    required this.enterDuration,
    required this.exitDuration,
    required this.capturedTheme,
    required this.capturedInput,
    required this.capturedLab,
    super.settings,
  });

  final Widget Function(
    BuildContext context,
    Animation<double> animation,
    ValueNotifier<double> scrimFactor,
    void Function([Object? result]) close,
  )
  sheetBuilder;
  final Color scrimColor;
  final bool isDark, reduceMotion, dismissible;
  final String label;
  final Duration enterDuration, exitDuration;
  final AetherThemeData? capturedTheme;
  final AetherInputModalityController? capturedInput;
  final AetherSurfaceLab? capturedLab;

  final _scrim = ValueNotifier<double>(1.0);
  bool _popped = false;

  void _close([Object? result]) {
    if (_popped) return;
    _popped = true;
    final typed = result is T ? result : null;
    if (isCurrent) {
      navigator?.pop<T>(typed);
    } else if (isActive) {
      navigator?.removeRoute(this);
    }
  }

  @override
  bool didPop(T? result) {
    _popped = true;
    return super.didPop(result);
  }

  @override
  void dispose() {
    _scrim.dispose();
    super.dispose();
  }

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => false;

  @override
  String? get barrierLabel => label;

  @override
  Duration get transitionDuration =>
      reduceMotion ? Duration.zero : enterDuration;

  @override
  Duration get reverseTransitionDuration =>
      reduceMotion ? Duration.zero : exitDuration;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final baseAlpha = isDark ? 0.46 : 0.32;
    Widget page = Stack(
      fit: StackFit.expand,
      children: [
        ListenableBuilder(
          listenable: Listenable.merge([animation, _scrim]),
          builder: (_, _) {
            final t = animation.value.clamp(0.0, 1.0);
            final curveT = reduceMotion
                ? t
                : animation.status == AnimationStatus.reverse
                ? 1.0 - Curves.easeInCubic.transform(1.0 - t)
                : Curves.easeOutQuint.transform(t);
            return ModalBarrier(
              color: scrimColor.withValues(
                alpha: baseAlpha * curveT * _scrim.value.clamp(0.0, 1.0),
              ),
              dismissible: dismissible,
              onDismiss: _close,
            );
          },
        ),
        sheetBuilder(context, animation, _scrim, _close),
      ],
    );
    if (!AetherOverlayHost.hasHost(context)) {
      page = AetherOverlayHost(child: page);
    }
    final lab = capturedLab;
    if (lab != null && AetherSurfaceLab.maybeOf(context) == null) {
      page = AetherSurfaceLab(
        finish: lab.finish,
        lighting: lab.lighting,
        restDistance: lab.restDistance,
        depth: lab.depth,
        tactile: lab.tactile,
        enabled: lab.enabled,
        pageLight: lab.pageLight,
        preview: lab.preview,
        child: page,
      );
    }
    final theme = capturedTheme;
    if (theme != null && AetherTheme.maybeOf(context) == null) {
      page = AetherTheme(
        data: theme,
        inputController: capturedInput,
        child: page,
      );
    }
    return page;
  }
}

/// Imperatively presents a modal [AetherBottomSheet] integrated with [Navigator]
/// so Android system back dismisses it naturally.
Future<T?> showAetherBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  Widget? header,
  Widget? footer,
  AetherSheetController? sheetController,
  AetherSheetDetent initialDetent = AetherSheetDetent.half,
  AetherSheetDetentRatios? detentRatios,
  ValueChanged<AetherSheetDetent>? onDetentChanged,
  bool isDismissible = true,
  bool nestedScroll = true,
  bool useRootNavigator = true,
  RouteSettings? routeSettings,
  String? barrierLabel,
}) {
  final theme = AetherTheme.maybeOf(context);
  final input = AetherTheme.maybeInputOf(context);
  final lab = AetherSurfaceLab.maybeOf(context);
  final scrim = theme?.colors.scrim ?? Theme.of(context).colorScheme.scrim;
  final isDark =
      (theme?.brightness ?? Theme.of(context).brightness) == Brightness.dark;
  final reduceMotion =
      (theme?.motion.reduceMotion ?? false) ||
      MediaQuery.disableAnimationsOf(context);
  final resolvedLabel =
      barrierLabel ??
      MaterialLocalizations.of(context).modalBarrierDismissLabel;
  return Navigator.of(context, rootNavigator: useRootNavigator).push<T>(
    _AetherSheetRoute<T>(
      scrimColor: scrim,
      isDark: isDark,
      reduceMotion: reduceMotion,
      dismissible: isDismissible,
      label: resolvedLabel,
      enterDuration: const Duration(milliseconds: 280),
      exitDuration: const Duration(milliseconds: 200),
      capturedTheme: theme,
      capturedInput: input,
      capturedLab: lab,
      settings: routeSettings,
      sheetBuilder: (ctx, animation, scrimFactor, close) => _Sheet(
        progressListenable: animation,
        progressValue: () {
          final t = animation.value.clamp(0.0, 1.0);
          if (reduceMotion) return t;
          return animation.status == AnimationStatus.reverse
              ? 1.0 - Curves.easeInCubic.transform(1.0 - t)
              : Curves.easeOutQuint.transform(t);
        },
        onClose: close,
        scrimFactor: scrimFactor,
        bottomConfig: _BottomSheetConfig(
          child: Builder(builder: builder),
          header: header,
          footer: footer,
          sheetController: sheetController,
          initialDetent: initialDetent,
          detentRatios: detentRatios,
          onDetentChanged: onDetentChanged,
          dismissible: isDismissible,
          nestedScroll: nestedScroll,
        ),
      ),
    ),
  );
}

/// Imperatively presents an [AetherActionSheet] returning the selected item's
/// [AetherActionSheetItem.value] (if assignable to [T]), or `null` when
/// cancelled or dismissed.
Future<T?> showAetherActionSheet<T>({
  required BuildContext context,
  String? title,
  String? message,
  required List<AetherActionSheetItem> items,
  String cancelLabel = 'Cancel',
  bool showCancel = true,
  VoidCallback? onCancel,
  bool isDismissible = true,
  bool useRootNavigator = true,
  RouteSettings? routeSettings,
  String? barrierLabel,
}) {
  final theme = AetherTheme.maybeOf(context);
  final input = AetherTheme.maybeInputOf(context);
  final lab = AetherSurfaceLab.maybeOf(context);
  final scrim = theme?.colors.scrim ?? Theme.of(context).colorScheme.scrim;
  final isDark =
      (theme?.brightness ?? Theme.of(context).brightness) == Brightness.dark;
  final reduceMotion =
      (theme?.motion.reduceMotion ?? false) ||
      MediaQuery.disableAnimationsOf(context);
  final resolvedLabel =
      barrierLabel ??
      MaterialLocalizations.of(context).modalBarrierDismissLabel;
  return Navigator.of(context, rootNavigator: useRootNavigator).push<T>(
    _AetherSheetRoute<T>(
      scrimColor: scrim,
      isDark: isDark,
      reduceMotion: reduceMotion,
      dismissible: isDismissible,
      label: resolvedLabel,
      enterDuration: const Duration(milliseconds: 240),
      exitDuration: const Duration(milliseconds: 165),
      capturedTheme: theme,
      capturedInput: input,
      capturedLab: lab,
      settings: routeSettings,
      sheetBuilder: (ctx, animation, scrimFactor, close) => _Sheet(
        progressListenable: animation,
        progressValue: () {
          final t = animation.value.clamp(0.0, 1.0);
          if (reduceMotion) return t;
          return animation.status == AnimationStatus.reverse
              ? 1.0 - Curves.easeInCubic.transform(1.0 - t)
              : Curves.easeOutQuint.transform(t);
        },
        onClose: close,
        scrimFactor: scrimFactor,
        actionConfig: _ActionSheetConfig(
          title: title,
          message: message,
          items: items,
          cancelLabel: cancelLabel,
          onCancel: onCancel,
          showCancel: showCancel,
        ),
      ),
    ),
  );
}

class _Sheet extends StatefulWidget {
  const _Sheet({
    required this.progressListenable,
    required this.progressValue,
    required this.onClose,
    this.bottomConfig,
    this.actionConfig,
    this.scrimFactor,
  });
  final Listenable progressListenable;
  final double Function() progressValue;
  final void Function([Object? result]) onClose;
  final _BottomSheetConfig? bottomConfig;
  final _ActionSheetConfig? actionConfig;
  final ValueNotifier<double>? scrimFactor;
  @override
  State<_Sheet> createState() => _SheetState();
}

class _SheetState extends State<_Sheet> {
  final position = _spring();
  late final _hover = AetherHoverIndicatorController(
    geometrySpec: _mobileSpec(1400, 0.86),
    opacitySpec: _mobileSpec(1400, 0.90),
  );
  final _cardKey = GlobalKey();
  final _rowsFocus = FocusNode();
  late var detent =
      widget.bottomConfig?.sheetController?.currentDetent ??
      widget.bottomConfig?.initialDetent ??
      AetherSheetDetent.peek;
  List<double> stops = [];
  double start = 0, dy = 0, _maxH = 600, _rowsWidth = 0;
  bool _handlePressed = false,
      _pressedInRows = false,
      _cancelHovered = false,
      _cancelPressed = false;
  int _activeIndex = -1;
  Stopwatch? clock;
  bool get action => widget.actionConfig != null;

  void _attachController(AetherSheetController? controller) {
    controller?._attach(
      onMove: (next, animate) {
        final changed = next != detent;
        detent = next;
        if (stops.isNotEmpty) {
          if (animate) {
            position.animateTo(stops[next.index]);
          } else {
            position.snapTo(stops[next.index]);
          }
        }
        if (changed) widget.bottomConfig?.onDetentChanged?.call(next);
      },
      onClose: () => widget.onClose(),
    );
  }

  @override
  void initState() {
    super.initState();
    position.addListener(_syncScrim);
    widget.scrimFactor?.value = 1.0;
    _attachController(widget.bottomConfig?.sheetController);
  }

  @override
  void didUpdateWidget(_Sheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldCtrl = oldWidget.bottomConfig?.sheetController;
    final newCtrl = widget.bottomConfig?.sheetController;
    if (oldCtrl != newCtrl) {
      oldCtrl?._detach();
      _attachController(newCtrl);
    }
  }

  void _syncScrim() {
    final s = widget.scrimFactor;
    if (s == null) return;
    if (action) {
      final cardH = _cardKey.currentContext?.size?.height ?? 240.0;
      s.value = (1.0 - position.value / math.max(160.0, cardH)).clamp(0.0, 1.0);
    } else if (stops.isNotEmpty) {
      final shift = math.max(0.0, stops.first - position.value);
      final curH = math.max(stops.first, position.value);
      s.value = (1.0 - shift / math.max(120.0, curH)).clamp(0.0, 1.0);
    }
  }

  @override
  void dispose() {
    widget.bottomConfig?.sheetController?._detach();
    position.removeListener(_syncScrim);
    position.dispose();
    _hover.dispose();
    _rowsFocus.dispose();
    widget.scrimFactor?.value = 1.0;
    super.dispose();
  }

  void resize(double h) {
    final safeH = math.max(0.0, h);
    _maxH = safeH;
    final ratios = widget.bottomConfig?.detentRatios;
    final List<double> next;
    if (ratios == null) {
      final peek = math.min(safeH, math.max(160.0, safeH * .32));
      final half = math.min(safeH, math.max(peek + 40, safeH * .56));
      final full = math.min(safeH, math.max(half + 40, safeH * .9));
      next = [peek, half, full];
    } else {
      final minStop = math.min(72.0, safeH);
      final peekUpper = math.max(minStop, safeH - 80.0);
      final peek = (safeH * ratios.peek).clamp(minStop, peekUpper).toDouble();
      final halfRaw = (safeH * ratios.half).clamp(minStop, safeH).toDouble();
      final half = math.min(safeH, math.max(peek + 24.0, halfRaw));
      final fullRaw = (safeH * ratios.full).clamp(minStop, safeH).toDouble();
      final full = math.min(safeH, math.max(half + 24.0, fullRaw));
      next = [peek, half, full];
    }
    final changed =
        stops.length != 3 ||
        (stops[0] - next[0]).abs() > 1e-6 ||
        (stops[1] - next[1]).abs() > 1e-6 ||
        (stops[2] - next[2]).abs() > 1e-6;
    if (changed) {
      stops = next;
      position.snapTo(stops[detent.index]);
    }
  }

  void begin() {
    clock = GestureBinding.instance.samplingClock.stopwatch()..start();
    start = position.value;
    dy = 0;
  }

  void drag(double delta) {
    if (clock == null) begin();
    dy += delta;
    if (action) {
      final y = start + dy;
      position.snapTo(y < 0 ? -32 * (1 - math.exp(y / 140)) : y);
      return;
    }
    final h = start - dy;
    final excess = h - stops.last;
    position.snapTo(
      excess > 0
          ? math.min(
              math.max(stops.last, _maxH - 12),
              stops.last + 28 * (1 - math.exp(-excess / 140)),
            )
          : h < stops.first && !widget.bottomConfig!.dismissible
          ? stops.first - math.min(40, (stops.first - h) * .25)
          : h,
    );
  }

  void nested(double delta) {
    if (delta < 0 && clock == null) return;
    if (clock == null) begin();
    drag(math.max(-dy, delta));
  }

  void release({bool cancel = false}) {
    if (_handlePressed) setState(() => _handlePressed = false);
    if (clock == null) return;
    final ms = clock!.elapsedMilliseconds;
    clock = null;
    final value = position.value;
    final down = action ? value : stops.first - value;
    final dismiss = action
        ? down >= 64 || down >= 24 && ms <= 220
        : widget.bottomConfig!.dismissible &&
              (down >= 72 ||
                  down >= 28 && ms <= 260 ||
                  dy >= 24 && down >= -12 && ms <= 240);
    if (!cancel && dismiss) {
      _tick(AetherHapticStyle.light);
      widget.onClose();
      return;
    }
    if (action) {
      position.animateTo(0);
      return;
    }
    if (!cancel) {
      final nearest = AetherSheetDetent.values.reduce(
        (a, b) =>
            (value - stops[a.index]).abs() <= (value - stops[b.index]).abs()
            ? a
            : b,
      );
      if (nearest != detent) {
        detent = nearest;
        _tick();
        widget.bottomConfig!.sheetController?._syncDetent(detent);
        widget.bottomConfig!.onDetentChanged?.call(detent);
      }
    }
    position.animateTo(stops[detent.index]);
  }

  double _rowHeightAt(_ActionSheetConfig a, int i) =>
      a.items[i].subtitle != null ? 58.0 : 50.0;

  double _rowYAt(_ActionSheetConfig a, int i) {
    var sum = 0.0;
    for (var j = 0; j < i && j < a.items.length; j++) {
      sum += _rowHeightAt(a, j);
    }
    return sum;
  }

  int _indexAtY(_ActionSheetConfig a, double py) {
    if (py < 0) return -1;
    var sum = 0.0;
    for (var i = 0; i < a.items.length; i++) {
      final h = _rowHeightAt(a, i);
      if (py >= sum && py < sum + h) {
        return a.items[i].disabled ? -1 : i;
      }
      sum += h;
    }
    return -1;
  }

  Rect _pillRect(_ActionSheetConfig a, int i) => Rect.fromLTWH(
    6,
    _rowYAt(a, i) + 3,
    math.max(0.0, _rowsWidth - 12),
    math.max(36.0, _rowHeightAt(a, i) - 6),
  );

  void _triggerActionItem(_ActionSheetConfig a, int i) {
    if (i < 0 || i >= a.items.length || a.items[i].disabled) return;
    final item = a.items[i];
    _tick(
      item.destructive
          ? AetherHapticStyle.warning
          : AetherHapticStyle.selection,
    );
    widget.onClose(item.value);
    item.onPressed?.call();
  }

  void _syncActiveIndex(
    _ActionSheetConfig a,
    int hit, {
    bool keyboard = false,
    bool scrubHaptic = false,
  }) {
    if (hit == _activeIndex) return;
    _activeIndex = hit;
    if (hit < 0) {
      if (keyboard) {
        _hover.clearKeyboardHighlight();
      } else {
        _hover.emptySpace();
      }
      return;
    }
    final item = a.items[hit];
    final tone = item.destructive
        ? AetherHoverTone.destructive
        : AetherHoverTone.standard;
    final rect = _pillRect(a, hit);
    if (keyboard) {
      _hover.setKeyboardHighlight(
        hit,
        rect,
        radius: BorderRadius.circular(12),
        tone: tone,
      );
    } else {
      _hover.pointerEnter();
      _hover.hover(hit, rect, radius: BorderRadius.circular(12), tone: tone);
    }
    if (scrubHaptic) _tick(AetherHapticStyle.light);
  }

  int _stepEnabled(_ActionSheetConfig a, int delta) {
    final cnt = a.items.length;
    if (cnt <= 0) return -1;
    var idx = _activeIndex;
    if (idx < 0 || idx >= cnt) idx = delta > 0 ? -1 : cnt;
    for (var step = 0; step < cnt; step++) {
      idx = (idx + delta + cnt) % cnt;
      if (!a.items[idx].disabled) return idx;
    }
    return -1;
  }

  Widget _buildActionRows(_ActionSheetConfig a, AetherColorPalette colors) {
    final anyIcon = a.items.any((e) => e.icon != null);
    final hairline = AetherTheme.layoutOf(context).hairline;
    return LayoutBuilder(
      builder: (context, constraints) {
        _rowsWidth = constraints.maxWidth;
        return RawGestureDetector(
          gestures: {
            EagerGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                  EagerGestureRecognizer.new,
                  (_) {},
                ),
          },
          child: MouseRegion(
            cursor: _activeIndex >= 0
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            onEnter: (e) {
              final input = AetherTheme.inputOf(context);
              input.handlePointer(e);
              _hover.hoverSuppressed = input.hoverSuppressed;
              _hover.pointerEnter();
            },
            onHover: (e) {
              final input = AetherTheme.inputOf(context);
              input.handlePointer(e);
              _hover.hoverSuppressed = input.hoverSuppressed;
              if (!_pressedInRows) {
                final hit = _indexAtY(a, e.localPosition.dy);
                _syncActiveIndex(a, hit);
                setState(() {});
              }
            },
            onExit: (_) {
              if (!_pressedInRows) {
                _activeIndex = -1;
                _hover.pointerExit();
                setState(() {});
              }
            },
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) {
                _pressedInRows = true;
                _hover.setPressed(true);
                final hit = _indexAtY(a, e.localPosition.dy);
                _syncActiveIndex(a, hit);
                setState(() {});
              },
              onPointerMove: (e) {
                if (!_pressedInRows) return;
                final hit = _indexAtY(a, e.localPosition.dy);
                _syncActiveIndex(a, hit, scrubHaptic: true);
                setState(() {});
              },
              onPointerUp: (e) {
                final hit = _indexAtY(a, e.localPosition.dy);
                _pressedInRows = false;
                _hover.setPressed(false);
                _activeIndex = -1;
                _hover.emptySpace();
                setState(() {});
                if (hit >= 0) _triggerActionItem(a, hit);
              },
              onPointerCancel: (_) {
                _pressedInRows = false;
                _hover.setPressed(false);
                _activeIndex = -1;
                _hover.emptySpace();
                setState(() {});
              },
              child: Stack(
                children: [
                  Positioned.fill(
                    child: AetherHoverIndicatorLayer(
                      controller: _hover,
                      borderRadius: BorderRadius.circular(12),
                      lightAlpha: 0.048,
                      darkAlpha: 0.064,
                      pressLightAlpha: 0.09,
                      pressDarkAlpha: 0.12,
                      dangerAlpha: 0.11,
                      opacityPressDuration: const Duration(milliseconds: 110),
                      opacityEnterDuration: const Duration(milliseconds: 110),
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < a.items.length; i++)
                        Builder(
                          builder: (_) {
                            final item = a.items[i];
                            final fg = item.disabled
                                ? colors.onSurfaceVariant
                                : item.destructive
                                ? colors.danger
                                : colors.onSurface;
                            return Semantics(
                              button: true,
                              enabled: !item.disabled,
                              child: SizedBox(
                                height: _rowHeightAt(a, i),
                                child: Opacity(
                                  opacity: item.disabled ? .45 : 1,
                                  child: Stack(
                                    children: [
                                      Padding(
                                        padding: EdgeInsets.only(
                                          left: anyIcon ? 14 : 18,
                                          right: 16,
                                        ),
                                        child: Row(
                                          spacing: 12,
                                          children: [
                                            if (item.icon != null)
                                              Container(
                                                width: 32,
                                                height: 32,
                                                decoration: BoxDecoration(
                                                  color: item.destructive
                                                      ? colors.dangerContainer
                                                      : colors
                                                            .surfaceContainerHighest,
                                                  borderRadius:
                                                      BorderRadius.circular(10),
                                                ),
                                                child: Center(
                                                  child: AetherIcon(
                                                    item.icon!,
                                                    size: 18,
                                                    color: item.destructive
                                                        ? colors
                                                              .onDangerContainer
                                                        : colors.onSurface,
                                                  ),
                                                ),
                                              )
                                            else if (anyIcon)
                                              const SizedBox(
                                                width: 32,
                                                height: 32,
                                              ),
                                            Expanded(
                                              child: Column(
                                                mainAxisAlignment:
                                                    MainAxisAlignment.center,
                                                crossAxisAlignment: anyIcon
                                                    ? CrossAxisAlignment.start
                                                    : CrossAxisAlignment.center,
                                                spacing: 1,
                                                children: [
                                                  Text(
                                                    item.label,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: Theme.of(context)
                                                        .textTheme
                                                        .titleSmall
                                                        ?.copyWith(color: fg),
                                                  ),
                                                  if (item.subtitle != null)
                                                    Text(
                                                      item.subtitle!,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: Theme.of(context)
                                                          .textTheme
                                                          .labelSmall
                                                          ?.copyWith(
                                                            color: colors
                                                                .onSurfaceVariant,
                                                          ),
                                                    ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (i < a.items.length - 1)
                                        Positioned(
                                          left: anyIcon ? 58 : 16,
                                          right: 16,
                                          bottom: 0,
                                          height: hairline,
                                          child: ColoredBox(
                                            color: colors.outlineVariant,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildActionSheet(
    BuildContext context,
    _ActionSheetConfig a,
    AetherColorPalette colors,
  ) {
    final theme = AetherTheme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final reduce = theme.motion.reduceMotion;
    final reduceTransparency = theme.accessibility.reduceTransparency;
    final hairline = AetherTheme.layoutOf(context).hairline;
    final cardRadius = BorderRadius.circular(theme.shapes.lgIncreased);
    final cardFill = colors.surfaceContainerHigh.withValues(
      alpha: reduceTransparency ? 1.0 : (dark ? 0.96 : 0.98),
    );
    final cardBorder = theme.contrastLevel >= 0.8
        ? Border.all(color: colors.outlineVariant, width: hairline)
        : null;
    final progress = widget.progressListenable;
    return Focus(
      focusNode: _rowsFocus,
      autofocus: true,
      onFocusChange: (_) => setState(() {}),
      onKeyEvent: (_, event) {
        if (event is KeyUpEvent) return KeyEventResult.ignored;
        final k = event.logicalKey;
        if (k == LogicalKeyboardKey.arrowUp) {
          final next = _stepEnabled(a, -1);
          if (next >= 0) _syncActiveIndex(a, next, keyboard: true);
          return KeyEventResult.handled;
        }
        if (k == LogicalKeyboardKey.arrowDown) {
          final next = _stepEnabled(a, 1);
          if (next >= 0) _syncActiveIndex(a, next, keyboard: true);
          return KeyEventResult.handled;
        }
        if ((k == LogicalKeyboardKey.enter ||
                k == LogicalKeyboardKey.numpadEnter ||
                k == LogicalKeyboardKey.space) &&
            _activeIndex >= 0) {
          _triggerActionItem(a, _activeIndex);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onVerticalDragDown: (_) => begin(),
        onVerticalDragUpdate: (d) => drag(d.delta.dy),
        onVerticalDragEnd: (_) => release(),
        onVerticalDragCancel: () {
          if (dy != 0) {
            release(cancel: true);
          } else {
            clock = null;
          }
        },
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: ListenableBuilder(
              listenable: Listenable.merge([progress, position]),
              builder: (_, child) {
                final p = widget.progressValue().clamp(0.0, 1.0);
                final revealOpacity = math.min(1.0, p * 2.2);
                return Opacity(
                  opacity: revealOpacity,
                  child: FractionalTranslation(
                    translation: Offset(0, 1 - p),
                    child: Transform.translate(
                      offset: Offset(0, position.value),
                      child: Transform.scale(
                        alignment: Alignment.bottomCenter,
                        scale: 0.965 + 0.035 * p,
                        child: child,
                      ),
                    ),
                  ),
                );
              },
              child: Column(
                key: _cardKey,
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  Flexible(
                    child: AetherFocusRing(
                      focused: _rowsFocus.hasFocus,
                      borderRadius: cardRadius,
                      child: AetherElevationShadow(
                        elevation: 2,
                        borderRadius: cardRadius,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: cardFill,
                            borderRadius: cardRadius,
                            border: cardBorder,
                          ),
                          child: ClipRRect(
                            borderRadius: cardRadius,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                MouseRegion(
                                  cursor: SystemMouseCursors.resizeUpDown,
                                  child: SizedBox(
                                    height: 18,
                                    width: double.infinity,
                                    child: Align(
                                      alignment: Alignment.topCenter,
                                      child: Container(
                                        margin: const EdgeInsets.only(top: 8),
                                        width: 34,
                                        height: 4,
                                        decoration: BoxDecoration(
                                          color: colors.outlineVariant,
                                          borderRadius: BorderRadius.circular(
                                            2,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                if (a.title != null || a.message != null) ...[
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      16,
                                      4,
                                      16,
                                      10,
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      spacing: 4,
                                      children: [
                                        if (a.title != null)
                                          Text(
                                            a.title!,
                                            textAlign: TextAlign.center,
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleSmall
                                                ?.copyWith(
                                                  color: colors.onSurface,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                          ),
                                        if (a.message != null)
                                          Text(
                                            a.message!,
                                            textAlign: TextAlign.center,
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall
                                                ?.copyWith(
                                                  color:
                                                      colors.onSurfaceVariant,
                                                ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  const AetherDivider(),
                                ],
                                Flexible(
                                  child: SingleChildScrollView(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 4,
                                    ),
                                    physics: const ClampingScrollPhysics(),
                                    child: _buildActionRows(a, colors),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (a.showCancel)
                    AnimatedScale(
                      scale: _cancelPressed ? 0.985 : 1.0,
                      duration: reduce
                          ? Duration.zero
                          : const Duration(milliseconds: 75),
                      curve: Curves.easeOutCubic,
                      child: AetherElevationShadow(
                        elevation: 2,
                        borderRadius: cardRadius,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: cardFill,
                            borderRadius: cardRadius,
                            border: cardBorder,
                          ),
                          child: MouseRegion(
                            cursor: SystemMouseCursors.click,
                            onEnter: (_) =>
                                setState(() => _cancelHovered = true),
                            onExit: (_) => setState(() {
                              _cancelHovered = false;
                              _cancelPressed = false;
                            }),
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTapDown: (_) =>
                                  setState(() => _cancelPressed = true),
                              onTapUp: (_) =>
                                  setState(() => _cancelPressed = false),
                              onTapCancel: () =>
                                  setState(() => _cancelPressed = false),
                              onTap: () {
                                _tick(AetherHapticStyle.light);
                                widget.onClose();
                                a.onCancel?.call();
                              },
                              child: _MobileTimedStateLayer(
                                hovered: _cancelHovered,
                                pressed: _cancelPressed,
                                color: colors.primary,
                                borderRadius: cardRadius,
                                child: SizedBox(
                                  height: 50,
                                  width: double.infinity,
                                  child: Center(
                                    child: Text(
                                      a.cancelLabel,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleSmall
                                          ?.copyWith(
                                            color: colors.primary,
                                            fontWeight: FontWeight.w600,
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
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context), b = widget.bottomConfig;
    final radius = Radius.circular(AetherTheme.shapesOf(context).lgIncreased);
    final reduce = AetherTheme.motionOf(context).reduceMotion;
    position.reduceMotion = reduce;
    _hover.reduceMotion = reduce;
    final progress = widget.progressListenable;
    return Padding(
      padding: MediaQuery.viewInsetsOf(context),
      child: LayoutBuilder(
        builder: (context, limits) {
          if (action) {
            return Align(
              alignment: Alignment.bottomCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: _buildActionSheet(context, widget.actionConfig!, colors),
              ),
            );
          }
          resize(limits.maxHeight);
          if (limits.maxHeight <= 0 || stops.last <= 0) {
            return const SizedBox.shrink();
          }
          Widget content = Column(
            children: [
              ?b!.header,
              Expanded(child: b.child),
              ?b.footer,
            ],
          );
          if (b.nestedScroll) {
            content = _TopPull(
              pull: nested,
              end: () => release(),
              cancel: () => release(cancel: true),
              child: content,
            );
          }
          final body = GestureDetector(
            behavior: HitTestBehavior.opaque,
            dragStartBehavior: DragStartBehavior.down,
            onVerticalDragDown: (_) => begin(),
            onVerticalDragUpdate: (d) => drag(d.delta.dy),
            onVerticalDragEnd: (_) => release(),
            onVerticalDragCancel: () {
              if (dy != 0) {
                release(cancel: true);
              } else {
                clock = null;
              }
            },
            child: Builder(
              builder: (ctx) {
                final lab = AetherSurfaceLab.maybeOf(ctx);
                final sheetRadius = BorderRadius.vertical(top: radius);
                final inner = SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      MouseRegion(
                        cursor: SystemMouseCursors.resizeUpDown,
                        child: GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onTapDown: (_) =>
                              setState(() => _handlePressed = true),
                          onTapUp: (_) =>
                              setState(() => _handlePressed = false),
                          onTapCancel: () =>
                              setState(() => _handlePressed = false),
                          child: SizedBox(
                            height: 28,
                            width: double.infinity,
                            child: Center(
                              child: Container(
                                width: 38,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: _handlePressed
                                      ? colors.onSurfaceVariant
                                      : colors.outlineVariant,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Expanded(child: content),
                    ],
                  ),
                );
                return AetherSurfaceBox(
                  lab: lab,
                  borderRadius: sheetRadius,
                  fill: colors.surfaceContainerHigh,
                  elevation: 2,
                  height: 1.8,
                  child: ClipRRect(
                    borderRadius: sheetRadius,
                    child: Material(
                      type: MaterialType.transparency,
                      child: LayoutBuilder(
                        builder: (_, box) => box.maxHeight < 72
                            ? OverflowBox(
                                alignment: Alignment.topCenter,
                                minHeight: 72,
                                maxHeight: 72,
                                child: inner,
                              )
                            : inner,
                      ),
                    ),
                  ),
                );
              },
            ),
          );
          return Align(
            alignment: Alignment.bottomCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListenableBuilder(
                listenable: Listenable.merge([progress, position]),
                child: body,
                builder: (_, child) {
                  final p = widget.progressValue().clamp(0.0, 1.0);
                  final shift = math.max(0.0, stops.first - position.value);
                  return FractionalTranslation(
                    translation: Offset(0, 1 - p),
                    child: Transform.translate(
                      offset: Offset(0, shift),
                      child: SizedBox(
                        height: math.max(stops.first, position.value),
                        child: child,
                      ),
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
