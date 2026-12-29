part of 'mobile.dart';

class AetherPinchZoomView extends StatefulWidget {
  const AetherPinchZoomView({
    super.key,
    required this.child,
    this.minScale = 1,
    this.maxScale = 4,
    this.doubleTapScale = 2,
    this.showControls = true,
    this.wheelZoomEnabled = true,
    this.wheelRequiresModifier = false,
    this.focusNode,
  }) : assert(minScale > 0 && maxScale >= minScale);
  final Widget child;
  final double minScale, maxScale, doubleTapScale;
  final bool showControls, wheelZoomEnabled, wheelRequiresModifier;
  final FocusNode? focusNode;
  @override
  State<AetherPinchZoomView> createState() => _Zoom();
}

class _Zoom extends State<AetherPinchZoomView> {
  late final zoom = _spring(widget.minScale);
  final x = _spring(), y = _spring();
  final local = FocusNode();
  FocusNode get focus => widget.focusNode ?? local;
  Offset get pan => Offset(x.value, y.value);
  Offset tap = Offset.zero, origin = Offset.zero;
  double base = 1;
  Size size = Size.zero;
  bool _focused = false;
  @override
  void dispose() {
    zoom.dispose();
    x.dispose();
    y.dispose();
    local.dispose();
    super.dispose();
  }

  double clamp(double v) => v.clamp(widget.minScale, widget.maxScale);
  double bounded(double v, double extent, bool elastic) {
    final edge = v.clamp(-extent, extent);
    return elastic
        ? edge + 32 * (v - edge).sign * (1 - math.exp(-(v - edge).abs() / 100))
        : edge;
  }

  void move(double z, Offset p, {bool elastic = false}) {
    final factor = math.max(0.0, z - 1) / 2;
    void apply(AetherSpringController c, double v) =>
        elastic ? c.snapTo(v) : c.animateTo(v);
    apply(zoom, z);
    apply(x, bounded(p.dx, size.width * factor, elastic));
    apply(y, bounded(p.dy, size.height * factor, elastic));
  }

  void scale(double value, [Offset at = Offset.zero]) {
    final z = clamp(value);
    move(z, at - (at - pan) * (z / zoom.value));
  }

  void settle() => scale(zoom.value);
  KeyEventResult key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.equal ||
          LogicalKeyboardKey.add ||
          LogicalKeyboardKey.numpadAdd:
        scale(zoom.value * 1.25);
      case LogicalKeyboardKey.minus || LogicalKeyboardKey.numpadSubtract:
        scale(zoom.value / 1.25);
      case LogicalKeyboardKey.digit0 || LogicalKeyboardKey.numpad0:
        move(widget.minScale, Offset.zero);
      case LogicalKeyboardKey.arrowLeft:
        move(zoom.value, pan + const Offset(-32, 0));
      case LogicalKeyboardKey.arrowRight:
        move(zoom.value, pan + const Offset(32, 0));
      case LogicalKeyboardKey.arrowUp:
        move(zoom.value, pan + const Offset(0, -32));
      case LogicalKeyboardKey.arrowDown:
        move(zoom.value, pan + const Offset(0, 32));
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final theme = AetherTheme.of(context);
    final colors = theme.colors;
    final dark = theme.brightness == Brightness.dark;
    final reduceTransparency = theme.accessibility.reduceTransparency;
    final hairline = AetherTheme.layoutOf(context).hairline;
    for (final c in [zoom, x, y]) {
      c.reduceMotion = theme.motion.reduceMotion;
    }
    return LayoutBuilder(
      builder: (_, limits) {
        final next = limits.biggest;
        if (size != next) {
          size = next;
          settle();
        }
        final center = size.center(Offset.zero);
        return Focus(
          focusNode: focus,
          onFocusChange: (v) => setState(() => _focused = v),
          onKeyEvent: key,
          child: AetherFocusRing(
            focused: _focused,
            borderRadius: BorderRadius.circular(theme.shapes.md),
            child: Listener(
              onPointerDown: (_) => focus.requestFocus(),
              onPointerSignal: (event) {
                if (!widget.wheelZoomEnabled || event is! PointerScrollEvent) {
                  return;
                }
                final modOk =
                    !widget.wheelRequiresModifier ||
                    HardwareKeyboard.instance.isControlPressed;
                if (!modOk) return;
                if (event.scrollDelta.dy == 0) return;
                GestureBinding.instance.pointerSignalResolver.register(
                  event,
                  (_) => scale(
                    event.scrollDelta.dy < 0
                        ? zoom.value * 1.15
                        : zoom.value / 1.15,
                    event.localPosition - center,
                  ),
                );
              },
              child: Stack(
                fit: StackFit.expand,
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onDoubleTapDown: (d) => tap = d.localPosition - center,
                    onDoubleTap: () {
                      _tick(AetherHapticStyle.selection);
                      if (zoom.value > widget.minScale + .01) {
                        move(widget.minScale, Offset.zero);
                      } else {
                        scale(widget.doubleTapScale, tap);
                      }
                    },
                    onScaleStart: (d) {
                      base = zoom.value;
                      origin = (d.localFocalPoint - center - pan) / base;
                    },
                    onScaleUpdate: (d) {
                      final raw = base * d.scale;
                      final z =
                          clamp(raw) +
                          (raw - clamp(raw)).clamp(-widget.minScale, 1.0) * .24;
                      move(
                        z,
                        d.localFocalPoint - center - origin * z,
                        elastic: true,
                      );
                    },
                    onScaleEnd: (_) => settle(),
                    child: ClipRect(
                      child: ListenableBuilder(
                        listenable: Listenable.merge([x, y, zoom]),
                        child: SizedBox.expand(child: widget.child),
                        builder: (_, child) => Transform.translate(
                          offset: pan,
                          child: Transform.scale(
                            scale: zoom.value,
                            child: child,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (widget.showControls)
                    Positioned(
                      right: 10,
                      bottom: 10,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onDoubleTap: () {},
                        child: AetherElevationShadow(
                          elevation: 2,
                          borderRadius: BorderRadius.circular(18),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color:
                                  (dark
                                          ? colors.surfaceContainerHighest
                                          : colors.surfaceContainerLow)
                                      .withValues(
                                        alpha: reduceTransparency ? 1.0 : 0.94,
                                      ),
                              borderRadius: BorderRadius.circular(18),
                              border: theme.contrastLevel >= 0.8
                                  ? Border.all(
                                      color: colors.outlineVariant,
                                      width: hairline,
                                    )
                                  : null,
                            ),
                            child: ListenableBuilder(
                              listenable: zoom,
                              builder: (_, _) {
                                final zoomed =
                                    zoom.value > widget.minScale + .01;
                                final canOut = zoomed;
                                final canIn =
                                    zoom.value < widget.maxScale - .01;
                                return Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  child: SizedBox(
                                    height: 32,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      spacing: 2,
                                      children: [
                                        AetherIconButton(
                                          icon: AetherIcons.zoomOut,
                                          size: AetherControlSize.small,
                                          semanticLabel: 'Zoom out',
                                          onPressed: canOut
                                              ? () => scale(zoom.value / 1.35)
                                              : null,
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 2,
                                          ),
                                          child: Text(
                                            '${(zoom.value * 100).round()}%',
                                            style: Theme.of(context)
                                                .textTheme
                                                .labelSmall
                                                ?.copyWith(
                                                  color: colors.onSurface,
                                                  fontFeatures: const [
                                                    FontFeature.tabularFigures(),
                                                  ],
                                                ),
                                          ),
                                        ),
                                        AetherIconButton(
                                          icon: AetherIcons.zoomIn,
                                          size: AetherControlSize.small,
                                          semanticLabel: 'Zoom in',
                                          onPressed: canIn
                                              ? () => scale(zoom.value * 1.35)
                                              : null,
                                        ),
                                        if (zoomed)
                                          AetherIconButton(
                                            icon: AetherIcons.restartAlt,
                                            size: AetherControlSize.small,
                                            semanticLabel: 'Reset zoom',
                                            onPressed: () => move(
                                              widget.minScale,
                                              Offset.zero,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
