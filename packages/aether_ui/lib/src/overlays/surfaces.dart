part of 'overlays.dart';

class AetherPopover extends StatelessWidget {
  const AetherPopover({
    super.key,
    required this.trigger,
    this.title,
    this.content,
    this.controller,
    this.width = 288,
    this.maxHeight = 320,
    this.contentBuilder,
    this.onChanged,
    this.onCancel,
    this.preferredEdge = AetherPopoverEdge.auto,
    this.showArrow = true,
    this.offset = 8,
    this.morphEnabled = true,
    this.dismissible = true,
    this.elevation = 2,
  });
  final AetherTriggerBuilder trigger;
  final String? title;
  final Widget? content;
  final AetherOverlayController? controller;
  final double width;
  final double maxHeight;
  final double offset;
  final int elevation;
  final WidgetBuilder? contentBuilder;
  final ValueChanged<bool>? onChanged;
  final VoidCallback? onCancel;
  final AetherPopoverEdge preferredEdge;
  final bool showArrow, morphEnabled, dismissible;
  @override
  Widget build(BuildContext context) => AetherOverlayAnchor(
    controller: controller,
    onChanged: onChanged,
    onCancel: onCancel,
    dismissible: dismissible,
    morphEnabled: morphEnabled,
    closeTimeout: morphEnabled
        ? const Duration(milliseconds: 185)
        : Duration.zero,
    layer: AetherOverlayLayer.popover,
    kind: AetherPopupKind.popover,
    builder: (context, rect, size, c) => _placePopover(
      context,
      rect,
      size,
      c,
      SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            if (title != null)
              Text(title!, style: Theme.of(context).textTheme.titleMedium),
            ?content,
            if (contentBuilder != null) Builder(builder: contentBuilder!),
          ],
        ),
      ),
      width: width,
      height: maxHeight,
      preferredEdge: preferredEdge,
      showArrow: showArrow,
      offset: offset,
      morphEnabled: morphEnabled,
      elevation: elevation,
    ),
    childBuilder: (context, handle) => trigger(context, handle.open),
  );
}

class _Actions extends StatefulWidget {
  const _Actions(
    this.handle,
    this.destructive,
    this.loading,
    this.accept,
    this.cancel,
    this.onAccept,
    this.onCancel, {
    this.onBusyChanged,
    this.onWillAccept,
    this.onWillCancel,
  });
  final AetherOverlayController handle;
  final bool destructive, loading;
  final String accept, cancel;
  final FutureOr<void> Function()? onAccept;
  final VoidCallback? onCancel;
  final ValueChanged<bool>? onBusyChanged;
  final VoidCallback? onWillAccept, onWillCancel;
  @override
  State<_Actions> createState() => _ActionsState();
}

class _ActionsState extends State<_Actions> {
  bool waiting = false;
  Future<void> submit() async {
    if (waiting || widget.loading) return;
    widget.onWillAccept?.call();
    setState(() => waiting = true);
    widget.onBusyChanged?.call(true);
    try {
      await widget.onAccept?.call();
      if (mounted) widget.handle.close();
    } finally {
      if (mounted) {
        setState(() => waiting = false);
        widget.onBusyChanged?.call(false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = waiting || widget.loading;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: WrapAlignment.end,
      children: [
        AetherButton(
          label: widget.cancel,
          variant: AetherButtonVariant.text,
          tone: AetherTone.neutral,
          onPressed: busy
              ? null
              : () {
                  widget.onWillCancel?.call();
                  widget.handle.close();
                  widget.onCancel?.call();
                },
        ),
        AetherButton(
          label: widget.accept,
          tone: widget.destructive ? AetherTone.danger : AetherTone.primary,
          loading: busy,
          onPressed: busy ? null : submit,
        ),
      ],
    );
  }
}

class AetherPopconfirm extends StatefulWidget {
  const AetherPopconfirm({
    super.key,
    required this.trigger,
    required this.title,
    this.description,
    this.icon = AetherIcons.warning,
    this.destructive = false,
    this.confirmLoading = false,
    this.onConfirm,
    this.onCancel,
    this.confirmText = 'Confirm',
    this.cancelText = 'Cancel',
    this.controller,
    this.preferredEdge = AetherPopoverEdge.auto,
    this.showArrow = true,
    this.offset = 8,
    this.morphEnabled = true,
  });
  final AetherTriggerBuilder trigger;
  final String title, confirmText, cancelText;
  final String? description;
  final AetherIconName icon;
  final bool destructive, confirmLoading, showArrow, morphEnabled;
  final FutureOr<void> Function()? onConfirm;
  final VoidCallback? onCancel;
  final AetherOverlayController? controller;
  final AetherPopoverEdge preferredEdge;
  final double offset;

  @override
  State<AetherPopconfirm> createState() => _PopconfirmState();
}

class _PopconfirmState extends State<AetherPopconfirm> {
  final _local = AetherOverlayController();
  bool _waiting = false;
  bool _actionHandled = false;

  void _handleDismissCancel() {
    if (_actionHandled) return;
    _actionHandled = true;
    widget.onCancel?.call();
  }

  @override
  Widget build(BuildContext context) {
    final handle = widget.controller ?? _local;
    final c = AetherTheme.colorsOf(context);
    final busy = widget.confirmLoading || _waiting;
    return AetherPopover(
      trigger: widget.trigger,
      controller: handle,
      preferredEdge: widget.preferredEdge,
      showArrow: widget.showArrow,
      offset: widget.offset,
      morphEnabled: widget.morphEnabled,
      dismissible: !busy,
      onChanged: (open) {
        if (open) _actionHandled = false;
      },
      onCancel: _handleDismissCancel,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Row(
            spacing: 8,
            children: [
              AetherIcon(
                widget.icon,
                color: widget.destructive ? c.danger : c.semantic.warning.base,
              ),
              Expanded(
                child: Text(
                  widget.title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),
          if (widget.description != null)
            Text(
              widget.description!,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          _Actions(
            handle,
            widget.destructive,
            widget.confirmLoading,
            widget.confirmText,
            widget.cancelText,
            widget.onConfirm,
            widget.onCancel,
            onBusyChanged: (value) {
              if (mounted && _waiting != value) {
                setState(() => _waiting = value);
              }
            },
            onWillAccept: () => _actionHandled = true,
            onWillCancel: () => _actionHandled = true,
          ),
        ],
      ),
    );
  }
}

class _DialogIconBadge extends StatefulWidget {
  const _DialogIconBadge({required this.icon, required this.tone});

  final AetherIconName icon;
  final AetherTone tone;

  @override
  State<_DialogIconBadge> createState() => _DialogIconBadgeState();
}

class _DialogIconBadgeState extends State<_DialogIconBadge> {
  final _scale = AetherSpringController(value: 0.58, spec: _spec(650, .52));
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = AetherTheme.motionOf(context).reduceMotion;
    _scale.reduceMotion = reduce;
    if (!_started) {
      _started = true;
      if (reduce) {
        _scale.snapTo(1.0);
      } else {
        _scale.animateTo(1.0);
      }
    }
  }

  @override
  void dispose() {
    _scale.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final shapes = AetherTheme.shapesOf(context);
    final ink = widget.tone.resolve(colors);
    return ListenableBuilder(
      listenable: _scale,
      builder: (_, child) =>
          Transform.scale(scale: math.max(0.0, _scale.value), child: child),
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: ink.container,
          borderRadius: BorderRadius.circular(shapes.md),
        ),
        alignment: Alignment.center,
        child: AetherIcon(widget.icon, size: 18, color: ink.onContainer),
      ),
    );
  }
}

Widget _buildDialogSurface({
  required BuildContext context,
  required double width,
  required double progress,
  required double travel,
  required Widget body,
  Widget? header,
  Widget? footer,
  bool destructive = false,
  EdgeInsetsGeometry padding = const EdgeInsets.all(24),
  BorderRadius? borderRadius,
  bool showDragHandle = false,
  bool bottomSafeArea = false,
  double? maxHeight,
}) {
  final theme = AetherTheme.of(context);
  final dark = theme.brightness == Brightness.dark;
  final lab = AetherSurfaceLab.maybeOf(context);
  final radius =
      borderRadius ?? BorderRadius.circular(theme.shapes.lgIncreased);
  final scroll = SingleChildScrollView(
    padding: padding,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        if (header != null)
          DefaultTextStyle(
            style: Theme.of(context).textTheme.titleLarge!,
            child: header,
          ),
        body,
        ?footer,
      ],
    ),
  );
  final content = Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (showDragHandle)
        SizedBox(
          height: 18,
          width: double.infinity,
          child: Center(
            child: Container(
              margin: const EdgeInsets.only(top: 6),
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: theme.colors.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ),
      Flexible(
        child: bottomSafeArea ? SafeArea(top: false, child: scroll) : scroll,
      ),
    ],
  );
  final inner = destructive
      ? Stack(
          children: [
            Positioned(
              top: 1,
              left: 3,
              right: 3,
              height: 54,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        theme.colors.danger.withValues(
                          alpha: dark ? 0.14 : 0.08,
                        ),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 0,
              left: (theme.shapes.lgIncreased * 0.55).roundToDouble(),
              right: (theme.shapes.lgIncreased * 0.55).roundToDouble(),
              height: 2,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.colors.danger.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(1),
                  ),
                ),
              ),
            ),
            content,
          ],
        )
      : content;
  final box = SizedBox(
    width: width,
    child: AetherSurfaceBox(
      lab: lab,
      borderRadius: radius,
      fill: theme.colors.surfaceContainerHigh,
      borderColor: destructive
          ? theme.colors.danger.withValues(alpha: dark ? 0.45 : 0.35)
          : null,
      borderWidth: destructive ? theme.layout.hairline : 0,
      elevation: 4,
      height: 2.0,
      travel: travel,
      child: inner,
    ),
  );
  return maxHeight == null
      ? box
      : ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: box,
        );
}

class AetherDialog extends StatefulWidget {
  const AetherDialog({
    super.key,
    required this.trigger,
    required this.body,
    this.header,
    this.footer,
    this.controller,
    this.width = 420,
    this.acceptText = 'OK',
    this.cancelText = 'Cancel',
    this.acceptLoading = false,
    this.destructive = false,
    this.dismissOnOutsideClick,
    this.onAccept,
    this.onCancel,
    this.icon,
    this.subtitle,
    this.tone = AetherTone.primary,
    this.showCloseButton = false,
  });
  final AetherTriggerBuilder trigger;
  final Widget body;
  final Widget? header, footer;
  final double width;
  final String acceptText, cancelText;
  final String? subtitle;
  final AetherIconName? icon;
  final AetherTone tone;
  final bool destructive, acceptLoading, showCloseButton;
  final bool? dismissOnOutsideClick;
  final FutureOr<void> Function()? onAccept;
  final VoidCallback? onCancel;
  final AetherOverlayController? controller;

  @override
  State<AetherDialog> createState() => _AetherDialogState();
}

class _AetherDialogState extends State<AetherDialog> {
  final _local = AetherOverlayController();
  static const _enterScaleCurve = AetherOutBackCurve(1.08);

  @override
  Widget build(BuildContext context) {
    final handle = widget.controller ?? _local;
    final effectiveTone = widget.destructive ? AetherTone.danger : widget.tone;
    return AetherOverlayAnchor(
      controller: handle,
      modal: true,
      layer: AetherOverlayLayer.dialog,
      dismissOnOutsideClick:
          widget.dismissOnOutsideClick ?? !widget.destructive,
      onDismissBlocked: handle.shake,
      shakeStyle: AetherShakeStyle.dialog,
      transitionDurations: const (
        enter: Duration(milliseconds: 240),
        exit: Duration(milliseconds: 120),
      ),
      transitionCurves: const (enter: Curves.linear, exit: Curves.linear),
      childBuilder: (context, h) => widget.trigger(context, h.open),
      builder: (context, rect, size, c) {
        final owner = c._owner!;
        Widget? resolvedHeader = widget.header;
        if (widget.icon != null ||
            widget.subtitle != null ||
            widget.showCloseButton) {
          resolvedHeader = Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            spacing: 12,
            children: [
              if (widget.icon != null)
                _DialogIconBadge(icon: widget.icon!, tone: effectiveTone),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    ?widget.header,
                    if (widget.subtitle != null)
                      Text(
                        widget.subtitle!,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AetherTheme.colorsOf(context).onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              if (widget.showCloseButton)
                AetherIconButton(
                  icon: AetherIcons.close,
                  semanticLabel: 'Close',
                  size: AetherControlSize.small,
                  variant: AetherIconButtonVariant.standard,
                  onPressed: c.close,
                ),
            ],
          );
        }
        return SafeArea(
          minimum: const EdgeInsets.all(16),
          child: Padding(
            padding: MediaQuery.viewInsetsOf(context),
            child: Center(
              child: ListenableBuilder(
                listenable: Listenable.merge([
                  owner.width,
                  owner.shakeListenable,
                ]),
                builder: (_, child) {
                  final raw = owner.width.value.clamp(0.0, 1.0);
                  final closing = owner.isClosing;
                  final double opacity, scale, riseY;
                  if (owner.width.reduceMotion) {
                    opacity = closing ? 0.0 : 1.0;
                    scale = 1.0;
                    riseY = 0.0;
                  } else if (closing) {
                    final e = 1.0 - Curves.easeInCubic.transform(1.0 - raw);
                    opacity = e;
                    scale = 0.94 + 0.06 * e;
                    riseY = 0.0;
                  } else {
                    opacity = Curves.easeOutCubic.transform(
                      (raw * 240.0 / 150.0).clamp(0.0, 1.0),
                    );
                    scale = 0.90 + 0.10 * _enterScaleCurve.transform(raw);
                    riseY =
                        12.0 *
                        (1.0 -
                            Curves.easeOutCubic.transform(
                              (raw * 240.0 / 220.0).clamp(0.0, 1.0),
                            ));
                  }
                  return Transform.translate(
                    offset: Offset(owner.shakeOffset, riseY),
                    child: Opacity(
                      opacity: opacity.clamp(0.0, 1.0),
                      child: Transform.scale(scale: scale, child: child),
                    ),
                  );
                },
                child: Semantics(
                  scopesRoute: true,
                  explicitChildNodes: true,
                  child: ListenableBuilder(
                    listenable: owner.width,
                    builder: (ctx, _) => _buildDialogSurface(
                      context: ctx,
                      width: widget.width,
                      progress: owner.width.value,
                      travel: owner.width.value - 1,
                      header: resolvedHeader,
                      body: widget.body,
                      destructive: widget.destructive,
                      footer:
                          widget.footer ??
                          _Actions(
                            c,
                            widget.destructive,
                            widget.acceptLoading,
                            widget.acceptText,
                            widget.cancelText,
                            widget.onAccept,
                            widget.onCancel,
                          ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _AetherDialogRoute<T> extends PopupRoute<T> {
  _AetherDialogRoute({
    required this.contentBuilder,
    required this.width,
    required this.padding,
    required this.adaptToBottomSheet,
    required this.header,
    required this.footer,
    required this.scrimColor,
    required this.isDark,
    required this.reduceMotion,
    required this.dismissible,
    required this.label,
    required this.capturedTheme,
    required this.capturedInput,
    required this.capturedLab,
    super.settings,
  });

  final WidgetBuilder contentBuilder;
  final double width;
  final EdgeInsetsGeometry? padding;
  final bool adaptToBottomSheet;
  final Widget? header, footer;
  final Color scrimColor;
  final bool isDark, reduceMotion, dismissible;
  final String label;
  final AetherThemeData? capturedTheme;
  final AetherInputModalityController? capturedInput;
  final AetherSurfaceLab? capturedLab;

  static const _enterScaleCurve = AetherOutBackCurve(1.08);

  @override
  Color? get barrierColor => scrimColor.withValues(alpha: isDark ? .46 : .32);

  @override
  bool get barrierDismissible => dismissible;

  @override
  String? get barrierLabel => label;

  @override
  Duration get transitionDuration =>
      reduceMotion ? Duration.zero : const Duration(milliseconds: 240);

  @override
  Duration get reverseTransitionDuration =>
      reduceMotion ? Duration.zero : const Duration(milliseconds: 120);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final content = Builder(builder: contentBuilder);
    Widget dialog = AnimatedBuilder(
      animation: animation,
      child: content,
      builder: (ctx, child) {
        final t = animation.value.clamp(0.0, 1.0);
        final reverse = animation.status == AnimationStatus.reverse;
        final screen = MediaQuery.sizeOf(ctx);
        final isCompact = screen.width < 600;
        final viewInsets = MediaQuery.viewInsetsOf(ctx);
        final effectivePadding = padding ?? EdgeInsets.all(isCompact ? 16 : 24);
        if (adaptToBottomSheet && isCompact) {
          final sheetTheme = AetherTheme.maybeOf(ctx) ?? capturedTheme;
          final corner = sheetTheme?.shapes.lgIncreased ?? 20.0;
          final slideP = reduceMotion
              ? (reverse ? 0.0 : 1.0)
              : reverse
              ? 1.0 - Curves.easeInCubic.transform(1.0 - t)
              : Curves.easeOutQuint.transform(t);
          final maxH = math.max(
            120.0,
            screen.height -
                MediaQuery.paddingOf(ctx).top -
                viewInsets.bottom -
                24,
          );
          return Padding(
            padding: EdgeInsets.only(bottom: viewInsets.bottom),
            child: Align(
              alignment: Alignment.bottomCenter,
              child: FractionalTranslation(
                translation: Offset(0, 1 - slideP),
                child: Opacity(
                  opacity: math.min(1.0, slideP * 2.2).clamp(0.0, 1.0),
                  child: Semantics(
                    scopesRoute: true,
                    explicitChildNodes: true,
                    child: Material(
                      type: MaterialType.transparency,
                      child: _buildDialogSurface(
                        context: ctx,
                        width: screen.width,
                        progress: slideP,
                        travel: slideP - 1,
                        padding: effectivePadding,
                        borderRadius: BorderRadius.vertical(
                          top: Radius.circular(corner),
                        ),
                        showDragHandle: true,
                        bottomSafeArea: true,
                        maxHeight: maxH,
                        header: header,
                        body: child!,
                        footer: footer,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }
        final double opacity, scale, riseY, surfaceP;
        if (reduceMotion) {
          opacity = reverse ? 0.0 : 1.0;
          scale = 1.0;
          riseY = 0.0;
          surfaceP = opacity;
        } else if (reverse) {
          final e = 1.0 - Curves.easeInCubic.transform(1.0 - t);
          opacity = e;
          scale = 0.94 + 0.06 * e;
          riseY = 0.0;
          surfaceP = e;
        } else {
          opacity = Curves.easeOutCubic.transform(
            (t * 240.0 / 150.0).clamp(0.0, 1.0),
          );
          scale = 0.90 + 0.10 * _enterScaleCurve.transform(t);
          riseY =
              12.0 *
              (1.0 -
                  Curves.easeOutCubic.transform(
                    (t * 240.0 / 220.0).clamp(0.0, 1.0),
                  ));
          surfaceP = t;
        }
        final outerMargin = isCompact ? 12.0 : 16.0;
        final effectiveWidth = math.min(
          width,
          math.max(0.0, screen.width - outerMargin * 2),
        );
        return SafeArea(
          minimum: EdgeInsets.all(outerMargin),
          child: Padding(
            padding: viewInsets,
            child: Center(
              child: Transform.translate(
                offset: Offset(0, riseY),
                child: Opacity(
                  opacity: opacity.clamp(0.0, 1.0),
                  child: Transform.scale(
                    scale: scale,
                    child: Semantics(
                      scopesRoute: true,
                      explicitChildNodes: true,
                      child: Material(
                        type: MaterialType.transparency,
                        child: _buildDialogSurface(
                          context: ctx,
                          width: effectiveWidth,
                          progress: surfaceP,
                          travel: surfaceP - 1,
                          padding: effectivePadding,
                          header: header,
                          body: child!,
                          footer: footer,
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
    );
    if (context.findAncestorStateOfType<_Host>() == null) {
      dialog = AetherOverlayHost(child: dialog);
    }
    final lab = capturedLab;
    if (lab != null && AetherSurfaceLab.maybeOf(context) == null) {
      dialog = AetherSurfaceLab(
        finish: lab.finish,
        lighting: lab.lighting,
        restDistance: lab.restDistance,
        depth: lab.depth,
        tactile: lab.tactile,
        enabled: lab.enabled,
        pageLight: lab.pageLight,
        preview: lab.preview,
        child: dialog,
      );
    }
    final theme = capturedTheme;
    if (theme != null && AetherTheme.maybeOf(context) == null) {
      dialog = AetherTheme(
        data: theme,
        inputController: capturedInput,
        child: dialog,
      );
    }
    return dialog;
  }
}

/// Imperatively presents a modal dialog sharing [AetherDialog]'s surface,
/// [AetherSurfaceLab] lighting, scrim, and spring transition.
Future<T?> showAetherDialog<T>({
  required BuildContext context,
  WidgetBuilder? builder,
  Widget? header,
  Widget? body,
  Widget? footer,
  double width = 420,
  EdgeInsetsGeometry? padding,
  bool adaptToBottomSheet = false,
  bool barrierDismissible = true,
  bool useRootNavigator = true,
  RouteSettings? routeSettings,
  String? barrierLabel,
}) {
  assert((builder == null) != (body == null), 'Provide either builder or body');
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
    _AetherDialogRoute<T>(
      contentBuilder: builder ?? (_) => body!,
      width: width,
      padding: padding,
      adaptToBottomSheet: adaptToBottomSheet,
      header: header,
      footer: footer,
      scrimColor: scrim,
      isDark: isDark,
      reduceMotion: reduceMotion,
      dismissible: barrierDismissible,
      label: resolvedLabel,
      capturedTheme: theme,
      capturedInput: input,
      capturedLab: lab,
      settings: routeSettings,
    ),
  );
}

/// Imperative confirmation dialog returning `true` when confirmed, `false`
/// when cancelled, or `null` when dismissed via barrier/Escape.
Future<bool?> showAetherConfirmDialog({
  required BuildContext context,
  required String title,
  String? message,
  Widget? body,
  String confirmText = 'Confirm',
  String cancelText = 'Cancel',
  bool destructive = false,
  bool adaptToBottomSheet = false,
  bool? barrierDismissible,
  double width = 420,
  FutureOr<void> Function()? onConfirm,
  bool useRootNavigator = true,
  RouteSettings? routeSettings,
}) {
  assert(message != null || body != null, 'Provide message or body');
  return showAetherDialog<bool>(
    context: context,
    width: width,
    adaptToBottomSheet: adaptToBottomSheet,
    header: Text(title),
    barrierDismissible: barrierDismissible ?? !destructive,
    useRootNavigator: useRootNavigator,
    routeSettings: routeSettings,
    builder: (ctx) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        if (message != null)
          Text(message, style: Theme.of(ctx).textTheme.bodyMedium),
        ?body,
        _ConfirmDialogActions(
          confirmText: confirmText,
          cancelText: cancelText,
          destructive: destructive,
          onConfirm: onConfirm,
        ),
      ],
    ),
  );
}

class _ConfirmDialogActions extends StatefulWidget {
  const _ConfirmDialogActions({
    required this.confirmText,
    required this.cancelText,
    required this.destructive,
    this.onConfirm,
  });

  final String confirmText, cancelText;
  final bool destructive;
  final FutureOr<void> Function()? onConfirm;

  @override
  State<_ConfirmDialogActions> createState() => _ConfirmDialogActionsState();
}

class _ConfirmDialogActionsState extends State<_ConfirmDialogActions> {
  bool _waiting = false;

  Future<void> _submit() async {
    if (_waiting) return;
    setState(() => _waiting = true);
    try {
      await widget.onConfirm?.call();
      if (mounted) Navigator.of(context).pop(true);
    } finally {
      if (mounted) setState(() => _waiting = false);
    }
  }

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    alignment: WrapAlignment.end,
    children: [
      AetherButton(
        label: widget.cancelText,
        variant: AetherButtonVariant.text,
        tone: AetherTone.neutral,
        onPressed: _waiting ? null : () => Navigator.of(context).pop(false),
      ),
      AetherButton(
        label: widget.confirmText,
        tone: widget.destructive ? AetherTone.danger : AetherTone.primary,
        loading: _waiting,
        onPressed: _waiting ? null : _submit,
      ),
    ],
  );
}

enum AetherTooltipPlacement { top, bottom, start, end }

class AetherTooltipController {
  _TooltipState? _state;

  void showTemporarily([
    Duration duration = const Duration(milliseconds: 2000),
  ]) {
    _state?.showTemporarily(duration);
  }

  void hide() {
    _state?._hideNow();
  }
}

class AetherTooltip extends StatefulWidget {
  const AetherTooltip({
    super.key,
    required this.child,
    this.message,
    this.richMessage,
    this.content,
    this.shortcut,
    this.preferAbove = true,
    this.placement,
    this.maxWidth = 280,
    this.maxLines = 2,
    this.delay = const Duration(milliseconds: 280),
    this.timeout,
    this.showArrow = true,
    this.controller,
  }) : assert(
         message != null || richMessage != null || content != null,
         'Provide message, richMessage, or content',
       ),
       assert(maxWidth > 0),
       assert(maxLines == null || maxLines > 0);
  final Widget child;
  final String? message;
  final InlineSpan? richMessage;
  final Widget? content;
  final String? shortcut;
  final bool preferAbove, showArrow;
  final AetherTooltipPlacement? placement;
  final double maxWidth;
  final int? maxLines;
  final Duration delay;
  final Duration? timeout;
  final AetherTooltipController? controller;
  @override
  State<AetherTooltip> createState() => _TooltipState();
}

class _TooltipState extends State<AetherTooltip> {
  static const _hoverExitGrace = Duration(milliseconds: 120);

  final handle = AetherOverlayController();
  final _caretState = _TooltipCaretState();
  ValueListenable<bool>? _keyboard;
  Timer? timer;
  Timer? _timeoutTimer;
  Timer? _exitTimer;
  bool hovered = false,
      popupHovered = false,
      focused = false,
      suppressed = false,
      _dismissedByPress = false,
      _dismissedByEscape = false,
      _focusFromPointer = false,
      _tempVisible = false,
      _listeningEscape = false;

  static const _enterScaleCurve = AetherOutBackCurve(1.1);

  bool get _shouldShow {
    if (_tempVisible) return true;
    if (suppressed || _dismissedByEscape) return false;
    final pointerHovered = (hovered || popupHovered) && !_dismissedByPress;
    final keyboardFocused =
        focused &&
        (_keyboard?.value ?? false) &&
        !_focusFromPointer &&
        !_dismissedByPress;
    return pointerHovered || keyboardFocused;
  }

  void _attachEscapeListener() {
    if (_listeningEscape) return;
    _listeningEscape = true;
    HardwareKeyboard.instance.addHandler(_onHardwareKeyEvent);
  }

  void _detachEscapeListener() {
    if (!_listeningEscape) return;
    _listeningEscape = false;
    HardwareKeyboard.instance.removeHandler(_onHardwareKeyEvent);
  }

  bool _onHardwareKeyEvent(KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      _dismissByEscape();
    }
    return false;
  }

  void _maybeClearEscapeDismissal() {
    if (!hovered && !popupHovered && !focused) {
      _dismissedByEscape = false;
    }
  }

  void _dismissByEscape() {
    _exitTimer?.cancel();
    _exitTimer = null;
    timer?.cancel();
    _timeoutTimer?.cancel();
    _tempVisible = false;
    popupHovered = false;
    _dismissedByEscape = true;
    _detachEscapeListener();
    handle.close();
    _maybeClearEscapeDismissal();
  }

  void _handleOverlayChanged(bool open) {
    if (open) {
      _attachEscapeListener();
      return;
    }
    _detachEscapeListener();
    if (popupHovered) {
      popupHovered = false;
      _maybeClearEscapeDismissal();
    }
  }

  void _scheduleHoverExit() {
    if (!handle.isOpen || handle._owner?.isClosing == true) {
      _exitTimer?.cancel();
      _exitTimer = null;
      update();
      return;
    }
    if (_shouldShow) return;
    _exitTimer?.cancel();
    _exitTimer = Timer(_hoverExitGrace, () {
      _exitTimer = null;
      if (!mounted) return;
      update();
    });
  }

  void _onPopupEnter() {
    _exitTimer?.cancel();
    _exitTimer = null;
    popupHovered = true;
    update();
  }

  void _onPopupExit() {
    popupHovered = false;
    _maybeClearEscapeDismissal();
    _scheduleHoverExit();
  }

  void _openWithTimeout() {
    handle.open();
    _attachEscapeListener();
    _timeoutTimer?.cancel();
    final t = widget.timeout;
    if (t != null && t > Duration.zero) {
      _timeoutTimer = Timer(t, () {
        if (!mounted) return;
        _tempVisible = false;
        _detachEscapeListener();
        handle.close();
      });
    }
  }

  void showTemporarily(Duration duration) {
    final ms = math.max(400, duration.inMilliseconds);
    _exitTimer?.cancel();
    _exitTimer = null;
    timer?.cancel();
    _timeoutTimer?.cancel();
    _tempVisible = true;
    handle.open();
    _attachEscapeListener();
    _timeoutTimer = Timer(Duration(milliseconds: ms), () {
      if (!mounted) return;
      _tempVisible = false;
      update();
    });
  }

  void _hideNow() {
    _exitTimer?.cancel();
    _exitTimer = null;
    timer?.cancel();
    _timeoutTimer?.cancel();
    _tempVisible = false;
    popupHovered = false;
    _detachEscapeListener();
    handle.close();
    _maybeClearEscapeDismissal();
  }

  void update() {
    timer?.cancel();
    if (!_shouldShow) {
      _exitTimer?.cancel();
      _exitTimer = null;
      _timeoutTimer?.cancel();
      _detachEscapeListener();
      handle.close();
      return;
    }
    _exitTimer?.cancel();
    _exitTimer = null;
    if (handle.isOpen && handle._owner?.isClosing != true) return;
    timer = Timer(widget.delay, _openWithTimeout);
  }

  @override
  void initState() {
    super.initState();
    widget.controller?._state = this;
  }

  @override
  void didUpdateWidget(AetherTooltip old) {
    super.didUpdateWidget(old);
    if (widget.controller != old.controller) {
      if (old.controller?._state == this) old.controller?._state = null;
      widget.controller?._state = this;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextKeyboard = AetherTheme.inputOf(context).keyboardHighlight;
    if (_keyboard != nextKeyboard) {
      _keyboard?.removeListener(update);
      _keyboard = nextKeyboard..addListener(update);
    }
    final next = AetherTheme.modalityOf(context).hoverSuppressed;
    if (next != suppressed) {
      suppressed = next;
      update();
    }
  }

  @override
  void dispose() {
    if (widget.controller?._state == this) widget.controller?._state = null;
    _detachEscapeListener();
    _keyboard?.removeListener(update);
    _exitTimer?.cancel();
    timer?.cancel();
    _timeoutTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final semanticTip = widget.message ?? widget.richMessage?.toPlainText();
    final resolvedPlacement =
        widget.placement ??
        (widget.preferAbove
            ? AetherTooltipPlacement.top
            : AetherTooltipPlacement.bottom);
    return AetherOverlayAnchor(
      controller: handle,
      passive: true,
      layer: AetherOverlayLayer.tooltip,
      onChanged: _handleOverlayChanged,
      transitionDurations: const (
        enter: Duration(milliseconds: 165),
        exit: Duration(milliseconds: 85),
      ),
      transitionCurves: const (enter: Curves.linear, exit: Curves.linear),
      builder: (context, rect, size, c) {
        final owner = c._owner!;
        final colors = AetherTheme.colorsOf(context);
        final style = Theme.of(context).textTheme.labelMedium!
            .copyWith(color: colors.inverseOnSurface);
        final padding = MediaQuery.paddingOf(context);
        final safe = padding.copyWith(
          bottom: padding.bottom + MediaQuery.viewInsetsOf(context).bottom,
        );
        final overflow = widget.maxLines == null
            ? TextOverflow.visible
            : TextOverflow.ellipsis;
        final Widget body = widget.content != null
            ? DefaultTextStyle(style: style, child: widget.content!)
            : widget.richMessage != null
            ? Text.rich(
                widget.richMessage!,
                style: style,
                maxLines: widget.maxLines,
                overflow: overflow,
              )
            : Text(
                widget.message!,
                style: style,
                maxLines: widget.maxLines,
                overflow: overflow,
              );
        final tipCard = MouseRegion(
          hitTestBehavior: HitTestBehavior.translucent,
          onEnter: (_) => _onPopupEnter(),
          onExit: (_) => _onPopupExit(),
          child: Builder(
            builder: (ctx) {
              final lab = AetherSurfaceLab.maybeOf(ctx);
              final mono = AetherTheme.typographyOf(ctx).monoBody;
              final tipRadius = BorderRadius.circular(
                AetherTheme.shapesOf(ctx).sm,
              );
              final row = Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    Flexible(child: body),
                    if (widget.shortcut != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colors.inverseOnSurface.withValues(alpha: .16),
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(
                            color: colors.inverseOnSurface.withValues(
                              alpha: .24,
                            ),
                            width: 1,
                          ),
                        ),
                        child: Text(
                          widget.shortcut!,
                          style: style.copyWith(
                            fontFamily: mono.fontFamily,
                            fontFamilyFallback: mono.fontFamilyFallback,
                            fontSize: 11,
                            color: colors.inverseOnSurface,
                          ),
                        ),
                      ),
                  ],
                ),
              );
              final surface = AetherSurfaceBox(
                lab: lab,
                borderRadius: tipRadius,
                fill: colors.inverseSurface,
                height: 1.1,
                child: row,
              );
              if (!widget.showArrow) return surface;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _TooltipCaretPainter(
                        state: _caretState,
                        color: colors.inverseSurface,
                      ),
                    ),
                  ),
                  surface,
                ],
              );
            },
          ),
        );
        return ListenableBuilder(
          listenable: owner.width,
          child: tipCard,
          builder: (_, child) {
            final raw = owner.width.value.clamp(0.0, 1.0);
            final closing = owner.isClosing;
            final double opacity, scale, travel;
            if (owner.width.reduceMotion) {
              opacity = closing ? 0.0 : 1.0;
              scale = 1.0;
              travel = 0.0;
            } else if (closing) {
              final e = 1.0 - Curves.easeInCubic.transform(1.0 - raw);
              opacity = e;
              scale = 0.95 + 0.05 * e;
              travel = 0.0;
            } else {
              opacity = Curves.easeOutCubic.transform(
                (raw * 165.0 / 120.0).clamp(0.0, 1.0),
              );
              scale = 0.92 + 0.08 * _enterScaleCurve.transform(raw);
              travel = 5.0 * (1.0 - Curves.easeOutCubic.transform(raw));
            }
            return CustomSingleChildLayout(
              delegate: _TooltipPositionDelegate(
                anchor: rect,
                safe: safe,
                maxWidth: widget.maxWidth,
                placement: resolvedPlacement,
                textDirection: Directionality.of(context),
                travel: travel,
                caretState: _caretState,
              ),
              child: Opacity(
                opacity: opacity.clamp(0.0, 1.0),
                child: Transform.scale(scale: scale, child: child),
              ),
            );
          },
        );
      },
      child: Semantics(
        tooltip: semanticTip,
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) {
            _dismissedByPress = true;
            _focusFromPointer = true;
            _tempVisible = false;
            update();
          },
          child: Focus(
            canRequestFocus: false,
            onKeyEvent: (_, event) {
              if (event is KeyDownEvent &&
                  event.logicalKey == LogicalKeyboardKey.escape &&
                  (handle.isOpen || timer != null)) {
                _dismissByEscape();
              }
              return KeyEventResult.ignored;
            },
            onFocusChange: (v) {
              focused = v;
              if (!v) {
                _focusFromPointer = false;
                _maybeClearEscapeDismissal();
              }
              update();
            },
            child: MouseRegion(
              onEnter: (_) {
                _exitTimer?.cancel();
                _exitTimer = null;
                hovered = true;
                update();
              },
              onExit: (_) {
                hovered = false;
                _dismissedByPress = false;
                _maybeClearEscapeDismissal();
                _scheduleHoverExit();
              },
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

class _TooltipCaretPainter extends CustomPainter {
  const _TooltipCaretPainter({required this.state, required this.color});
  final _TooltipCaretState state;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 20 || size.height < 18) return;
    final (double x, double y) = switch (state.edge) {
      AetherTooltipPlacement.end => (
        -3.5,
        (size.height * 0.5 + state.offset - 4.0).roundToDouble(),
      ),
      AetherTooltipPlacement.start => (
        size.width - 4.5,
        (size.height * 0.5 + state.offset - 4.0).roundToDouble(),
      ),
      AetherTooltipPlacement.bottom => (
        (size.width * 0.5 + state.offset - 4.0).roundToDouble(),
        -3.5,
      ),
      AetherTooltipPlacement.top => (
        (size.width * 0.5 + state.offset - 4.0).roundToDouble(),
        size.height - 4.5,
      ),
    };
    canvas.save();
    canvas.translate(x + 4.0, y + 4.0);
    canvas.rotate(math.pi / 4);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-4, -4, 8, 8),
        const Radius.circular(1.5),
      ),
      Paint()..color = color,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TooltipCaretPainter old) =>
      color != old.color || state.version != old.state.version;
}
