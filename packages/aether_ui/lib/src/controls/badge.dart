part of 'controls.dart';

class AetherBadge extends StatefulWidget {
  const AetherBadge({
    super.key,
    this.count = 0,
    this.maxCount = 99,
    this.label,
    this.dot = false,
    this.showZero = false,
    this.bordered = true,
    this.tone = AetherTone.danger,
    this.pulse = false,
    this.followOffset = Offset.zero,
    this.followScale = 1.0,
  }) : assert(maxCount > 0);
  final int count, maxCount;
  final String? label;
  final bool dot, showZero, bordered, pulse;
  final AetherTone tone;
  final Offset followOffset;
  final double followScale;
  bool get visible => dot || label?.isNotEmpty == true || count > 0 || showZero;
  static Widget anchor({
    required Widget child,
    required Widget badge,
    Offset offset = Offset.zero,
  }) => Stack(
    clipBehavior: Clip.none,
    children: [
      child,
      PositionedDirectional(
        top: offset.dy,
        end: -offset.dx,
        child: IgnorePointer(
          child: FractionalTranslation(
            translation: const Offset(.25, -.25),
            child: badge,
          ),
        ),
      ),
    ],
  );
  @override
  State<AetherBadge> createState() => _BadgeState();
}

class _BadgeState extends State<AetherBadge>
    with SingleTickerProviderStateMixin, _Springs<AetherBadge> {
  late final appear = spring(widget.visible ? 1 : 0), bump = spring(1);
  late final pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );
  @override
  void initState() {
    super.initState();
    appear.addListener(_finish);
  }

  void _finish() {
    if (mounted && !widget.visible && !appear.isAnimating && !reduced) {
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(AetherBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    appear.drive(AetherMotionTokens.badgeAppear, widget.visible);
    if (!reduced &&
        widget.visible &&
        oldWidget.visible &&
        (oldWidget.count != widget.count || oldWidget.label != widget.label)) {
      bump
        ..snapTo(
          oldWidget.label != widget.label
              ? 1.20
              : widget.count > oldWidget.count
              ? 1.24
              : 1.12,
        )
        ..drive(AetherMotionTokens.badgeBump, true);
    }
  }

  @override
  void dispose() {
    appear.removeListener(_finish);
    pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget,
        c = AetherTheme.colorsOf(context),
        ink = w.tone.resolve(c),
        activeViewport = TickerMode.valuesOf(context).enabled;
    final showPulse = w.dot && w.pulse && w.visible && !reduced;
    if (showPulse && activeViewport) {
      if (!pulse.isAnimating) pulse.repeat();
    } else {
      pulse.stop();
    }
    if (!w.visible && !appear.isAnimating) return const SizedBox.shrink();
    final text = w.label?.isNotEmpty == true
        ? w.label!
        : w.count > w.maxCount
        ? '${w.maxCount}+'
        : '${w.count}';
    final lab = !w.dot ? AetherSurfaceLab.maybeOf(context) : null;
    final badgeRadius = BorderRadius.circular(8);
    final inner = AnimatedSize(
      duration: reduced ? Duration.zero : const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      child: Container(
        height: w.dot ? 6 : 16,
        constraints: BoxConstraints(minWidth: w.dot ? 6 : 16),
        padding: EdgeInsets.symmetric(horizontal: w.dot ? 0 : 4),
        alignment: w.dot ? null : Alignment.center,
        child: w.dot
            ? const SizedBox.square(dimension: 6)
            : Text(
                text,
                textAlign: TextAlign.center,
                style: AetherTheme.typographyOf(context)
                    .style(
                      AetherTypeRole.labelSmall,
                      emphasized: true,
                      tabularNumbers: true,
                    )
                    .copyWith(color: ink.onBase),
              ),
      ),
    );
    final badgeBody = MotionTransform(
      motion: Listenable.merge([appear, bump]),
      matrix: (s) => centeredMatrix(
        s,
        math.max(.001, appear.value * bump.value * w.followScale),
        w.followOffset,
      ),
      child: ListenableBuilder(
        listenable: appear,
        builder: (_, child) => Opacity(
          opacity: (appear.value * 1.4).clamp(0.0, 1.0),
          child: child,
        ),
        child: AetherSurfaceBox(
          lab: lab,
          borderRadius: badgeRadius,
          fill: ink.base,
          borderColor: w.bordered ? c.surface : null,
          borderWidth: w.bordered ? 1.5 : 0,
          borderStrokeAlign: BorderSide.strokeAlignOutside,
          height: .5,
          child: inner,
        ),
      ),
    );
    if (!showPulse) return badgeBody;
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: Transform.translate(
            offset: w.followOffset,
            child: CustomPaint(
              painter: _Paint([pulse], key: ink.base, (canvas, s) {
                final t = Curves.easeOutCubic.transform(pulse.value);
                final box = Rect.fromCenter(
                  center: s.center(Offset.zero),
                  width: s.width * (1 + 1.35 * t),
                  height: s.height * (1 + 1.35 * t),
                );
                canvas.drawRRect(
                  RRect.fromRectAndRadius(box, Radius.circular(box.height / 2)),
                  Paint()..color = ink.base.withValues(alpha: .55 * (1 - t)),
                );
              }),
            ),
          ),
        ),
        badgeBody,
      ],
    );
  }
}
