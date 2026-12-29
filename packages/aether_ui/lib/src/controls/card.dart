part of 'controls.dart';

enum AetherCardVariant { elevated, filled, outlined }

class AetherCard extends StatefulWidget {
  const AetherCard({
    super.key,
    required this.child,
    this.onPressed,
    this.variant = AetherCardVariant.filled,
    this.selected = false,
    this.magneticHover = true,
    this.compact = false,
    this.elevateOnHover = true,
    this.showSelectedIndicator = false,
    this.borderRadius,
    this.padding,
    this.focusNode,
  });
  final Widget child;
  final VoidCallback? onPressed;
  final AetherCardVariant variant;
  final bool selected,
      magneticHover,
      compact,
      elevateOnHover,
      showSelectedIndicator;
  final BorderRadius? borderRadius;
  final EdgeInsetsGeometry? padding;
  final FocusNode? focusNode;
  @override
  State<AetherCard> createState() => _CardState();
}

class _CardState extends State<AetherCard> with _Springs<AetherCard> {
  static final AetherSpringPair _selectBadgePair = (
    enter: AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: 750,
      dampingRatio: .56,
    ),
    exit: AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: 1400,
      dampingRatio: 1,
    ),
  );

  late final scale = spring();
  late final selectBadge = spring(
    widget.showSelectedIndicator && widget.selected ? 1 : 0,
  );
  final mag = AetherMagneticController(
    maxOffsetX: 3,
    maxOffsetY: 2,
    pressedRetention: 0,
    enterSpec: AetherMotionTokens.cardMagnetic.enter,
    exitSpec: AetherMotionTokens.cardMagnetic.exit,
  );
  final _cursorPos = ValueNotifier<Offset>(Offset.zero);
  final _fillColor = AetherTimedColor(Colors.transparent);
  final _borderColor = AetherTimedColor(Colors.transparent);
  final _selectionTint = AetherTimedScalar(0);
  final _sheenOpacity = AetherTimedScalar(0);
  final _scrimOpacity = AetherTimedScalar(0);
  bool _primed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _fillColor.reduceMotion = reduced;
    _borderColor.reduceMotion = reduced;
    _selectionTint.reduceMotion = reduced;
    _sheenOpacity.reduceMotion = reduced;
    _scrimOpacity.reduceMotion = reduced;
  }

  @override
  void dispose() {
    mag.dispose();
    _cursorPos.dispose();
    _fillColor.dispose();
    _borderColor.dispose();
    _selectionTint.dispose();
    _sheenOpacity.dispose();
    _scrimOpacity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context), w = widget;
    final shapes = AetherTheme.shapesOf(context);
    final dark = c.scheme.brightness == Brightness.dark;
    final r =
        w.borderRadius ??
        BorderRadius.circular(w.compact ? shapes.sm : shapes.md);
    final pad = w.padding ?? EdgeInsets.all(w.compact ? 8 : 14);
    final line = AetherTheme.layoutOf(context).hairline;
    final elevated = w.variant == AetherCardVariant.elevated;
    final allowHoverLift = !w.compact && w.elevateOnHover;
    final decorative = AetherTheme.performanceOf(context)
        .decorativeMotionEnabled;
    final lab = AetherSurfaceLab.maybeOf(context);
    selectBadge.drive(_selectBadgePair, w.showSelectedIndicator && w.selected);

    Widget face(bool hover, bool down, bool focused) {
      final child = Padding(padding: pad, child: w.child);
      final elevation = down
          ? 0
          : (elevated ? 1 : 0) + (hover && allowHoverLift ? 1 : 0);
      final effectiveElevation = w.compact && !elevated ? 0 : elevation;
      final baseColor = switch (w.variant) {
        AetherCardVariant.elevated => c.surfaceContainerLow,
        AetherCardVariant.filled => c.surfaceContainerHighest,
        AetherCardVariant.outlined => c.surface,
      };
      final fillColor = w.compact && w.selected
          ? c.primaryContainer.withValues(alpha: dark ? .35 : .45)
          : baseColor;
      final borderColor = w.selected
          ? c.primary
          : w.variant == AetherCardVariant.outlined
          ? (hover ? c.outline : c.outlineVariant)
          : Colors.transparent;
      final borderWidth = w.selected
          ? (w.compact ? 1.5 : 2.0)
          : w.variant == AetherCardVariant.outlined
          ? line
          : 0.0;
      final selectionTarget = w.selected && !w.compact
          ? (dark ? .09 : .06)
          : 0.0;
      final sheenTarget =
          w.onPressed != null && hover && !down && !reduced && !w.compact
          ? (dark ? .14 : .09)
          : 0.0;
      final scrimTarget = w.onPressed != null && down
          ? (dark ? .14 : .06)
          : 0.0;
      if (!_primed) {
        _primed = true;
        _fillColor.snapTo(fillColor);
        _borderColor.snapTo(borderColor);
        _selectionTint.snapTo(selectionTarget);
        _sheenOpacity.snapTo(sheenTarget);
        _scrimOpacity.snapTo(scrimTarget);
      } else {
        _fillColor.animateTo(
          fillColor,
          duration: const Duration(milliseconds: 160),
        );
        _borderColor.animateTo(
          borderColor,
          duration: const Duration(milliseconds: 160),
        );
        _selectionTint.animateTo(
          selectionTarget,
          duration: const Duration(milliseconds: 180),
        );
        _sheenOpacity.animateTo(
          sheenTarget,
          duration: const Duration(milliseconds: 160),
        );
        _scrimOpacity.animateTo(
          scrimTarget,
          duration: const Duration(milliseconds: 60),
        );
      }

      final stateContent = AetherStateLayer(
        pressed: false,
        hovered: w.onPressed != null && hover,
        selected: false,
        borderRadius: r,
        child: w.onPressed == null || w.compact
            ? child
            : MotionTransform(
                motion: mag,
                matrix: (s) => centeredMatrix(s, 1, mag.offset * .32),
                child: child,
              ),
      );

      final overlays = CustomPaint(
        painter: _Paint(
          [_selectionTint, _sheenOpacity, _scrimOpacity, _cursorPos],
          key: (r, c.primary, decorative, c.scrim),
          (canvas, size) {
            final bounds = Offset.zero & size;
            final rrect = r.toRRect(bounds);
            final selAlpha = _selectionTint.value;
            if (selAlpha > .001) {
              canvas.drawRRect(
                rrect,
                Paint()
                  ..color = c.primary.withValues(alpha: c.primary.a * selAlpha),
              );
            }
            final sheenAlpha = _sheenOpacity.value;
            if (decorative && sheenAlpha > .001) {
              final inset = (r.topLeft.x * .30).ceilToDouble();
              final clipBounds = bounds.deflate(inset);
              drawAetherSpecularGlow(
                canvas,
                clipBounds,
                r,
                center: _cursorPos.value,
                radius: math.max(220.0, size.width * .72) * .5,
                opacity: sheenAlpha,
              );
            }
            final scrimAlpha = _scrimOpacity.value;
            if (scrimAlpha > .001) {
              canvas.drawRRect(
                rrect,
                Paint()
                  ..color = c.scrim.withValues(alpha: c.scrim.a * scrimAlpha),
              );
            }
          },
        ),
        child: stateContent,
      );

      final cardBody = AetherFocusRing(
        focused: focused,
        borderRadius: r,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: MotionTransform(
                motion: mag,
                matrix: (s) => centeredMatrix(
                  s,
                  1,
                  lab == null ? mag.offset * -.45 : Offset.zero,
                ),
                child: AetherElevationShadow(
                  elevation: lab == null ? effectiveElevation : 0,
                  borderRadius: r,
                ),
              ),
            ),
            ListenableBuilder(
              listenable: Listenable.merge([_fillColor, _borderColor]),
              builder: (_, child) => AetherSurfaceBox(
                lab: lab,
                borderRadius: r,
                fill: _fillColor.value,
                borderColor: borderWidth > 0 ? _borderColor.value : null,
                borderWidth: borderWidth,
                elevation: 0,
                castShadow: !w.compact || elevated,
                height: elevated ? 1.2 : 0.7,
                travel: down ? -0.8 : (hover && allowHoverLift ? 0.35 : 0.0),
                motion: mag.offset,
                child: child,
              ),
              child: overlays,
            ),
            Positioned(
              top: 10,
              right: 10,
              child: IgnorePointer(
                child: ListenableBuilder(
                  listenable: selectBadge,
                  builder: (_, child) {
                    final v = reduced
                        ? ((w.showSelectedIndicator && w.selected) ? 1.0 : 0.0)
                        : math.max(0.0, selectBadge.value);
                    if (v <= .01) return const SizedBox.shrink();
                    return Opacity(
                      opacity: (v * 1.4).clamp(0.0, 1.0),
                      child: Transform.scale(scale: .4 + .6 * v, child: child),
                    );
                  },
                  child: Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: c.primary,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: AetherIcon(
                      AetherIcons.check,
                      size: 13,
                      color: c.onPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );

      if (w.onPressed == null) return cardBody;
      return MouseRegion(
        onEnter: (e) => _cursorPos.value = e.localPosition,
        onHover: (e) => _cursorPos.value = e.localPosition,
        child: cardBody,
      );
    }

    if (w.onPressed == null) return face(false, false, false);
    return Semantics(
      button: true,
      selected: w.selected,
      child: _Action(
        activate: w.onPressed,
        focusNode: w.focusNode,
        builder: (hover, down, focused) {
          _scale(
            scale,
            down,
            hover,
            AetherMotionTokens.cardPress,
            AetherMotionTokens.cardHover,
          );
          return AetherMagneticRegion(
            controller: mag,
            enabled: w.magneticHover && !w.compact,
            suppressHoverOnReduceMotion: true,
            pressed: down,
            scale: scale,
            pressScale: w.compact ? .98 : .974,
            hoverScale: w.compact ? 1.0 : 1.012,
            pressTravel: w.compact ? 0 : 1.5,
            hoverTravel: w.compact ? 0 : -2.5,
            child: face(hover, down, focused),
          );
        },
      ),
    );
  }
}
