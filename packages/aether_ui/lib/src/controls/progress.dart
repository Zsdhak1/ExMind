part of 'controls.dart';

/// Keeps elapsed time across visibility changes. Only the painter listens.
class _Loop extends StatefulWidget {
  const _Loop({
    required this.builder,
    this.running = true,
    this.spring,
    this.period = 41400,
  });
  final Widget Function(Animation<double>) builder;
  final bool running;
  final AetherSpringController? spring;
  final int period;
  @override
  State<_Loop> createState() => _LoopState();
}

class _LoopState extends State<_Loop> with SingleTickerProviderStateMixin {
  // A long common period keeps independent wave and sweep clocks in sync.
  late final clock = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.period),
  );
  bool visible = false, reduced = false;
  void sync() {
    if (visible) {
      widget.spring?.resume();
    } else {
      widget.spring?.pause();
    }
    if (visible && widget.running && !reduced) {
      if (!clock.isAnimating) unawaited(clock.repeat());
    } else {
      clock.stop();
      if (reduced) clock.value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    reduced = AetherTheme.motionOf(context).reduceMotion;
    sync();
  }

  @override
  void didUpdateWidget(_Loop old) {
    super.didUpdateWidget(old);
    if (old.period != widget.period) {
      clock.stop();
      clock.duration = Duration(milliseconds: widget.period);
    }
    sync();
  }

  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AetherViewportActivity(
    margin: 0,
    onChanged: (v) {
      visible = v;
      sync();
    },
    child: widget.builder(clock),
  );
}

class AetherProgressBar extends StatefulWidget {
  const AetherProgressBar({
    super.key,
    this.value,
    this.wavy = false,
    this.forceFallback = false,
    this.showStopIndicator = true,
    this.enabled = true,
    this.trackGap = 4.0,
    this.waveAmplitude = 3.0,
    this.waveLength = 32.0,
    this.tone,
    this.color,
    this.trackColor,
    this.height,
  }) : assert(height == null || height > 0);

  /// Null selects an indeterminate sweep.
  final double? value;
  final bool forceFallback, wavy, showStopIndicator, enabled;
  final double trackGap, waveAmplitude, waveLength;
  final AetherTone? tone;
  final Color? color, trackColor;
  final double? height;
  @override
  State<AetherProgressBar> createState() => _ProgressState();
}

class _ProgressState extends State<AetherProgressBar>
    with
        SingleTickerProviderStateMixin,
        _Springs<AetherProgressBar>,
        RuntimeShader<AetherProgressBar> {
  double get fraction => (widget.value ?? 0).clamp(0.0, 1.0);
  late final progress = spring(fraction);
  late final _waveAmpFactor = AetherTimedScalar(
    widget.wavy && widget.enabled ? 1.0 : 0.0,
  );
  late final _sheen = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );
  double _lastPos = 0.0;
  bool _init = false;

  @override
  void initState() {
    super.initState();
    _lastPos = fraction;
    _init = true;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _waveAmpFactor.reduceMotion = reduced;
    if (reduced) {
      progress.snapTo(fraction);
      _sheen
        ..stop()
        ..value = 0.0;
    }
  }

  @override
  void didUpdateWidget(AetherProgressBar old) {
    super.didUpdateWidget(old);
    final sweep = widget.value == null;
    if (_init && !sweep && !reduced && _lastPos < 0.995 && fraction >= 0.995) {
      unawaited(_sheen.forward(from: 0.0));
    }
    _lastPos = fraction;
    _waveAmpFactor.animateTo(
      widget.wavy && widget.enabled ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _waveAmpFactor.dispose();
    _sheen.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context), sweep = widget.value == null;
    final thickness = widget.height ?? 4.0;
    final paintHeight = widget.wavy
        ? math.max(
            12.0,
            thickness + math.max(0.0, widget.waveAmplitude) * 2 + 2,
          )
        : thickness;
    final shader = thickness >= 4.0
        ? shaderFor(
            'aether_linear_progress',
            forceFallback: widget.forceFallback,
          )
        : null;
    final group = widget.tone?.resolve(c);
    final ink = !widget.enabled
        ? c.onSurface.withValues(alpha: 0.38)
        : (widget.color ?? group?.base ?? c.primary);
    final track = !widget.enabled
        ? c.onSurface.withValues(alpha: 0.12)
        : (widget.trackColor ??
              (group != null
                  ? group.container
                  : widget.color != null
                  ? widget.color!.withValues(alpha: .18)
                  : c.secondaryContainer));
    final aa = .7 / View.of(context).devicePixelRatio;
    progress.drive(AetherMotionTokens.progress, true, fraction);
    _waveAmpFactor.animateTo(
      widget.wavy && widget.enabled ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
    return Semantics(
      value: sweep ? null : '${(fraction * 100).round()}%',
      child: _Loop(
        spring: progress,
        running:
            sweep ||
            (widget.wavy &&
                widget.enabled &&
                fraction > 0.005 &&
                fraction < 0.995),
        builder: (clock) => CustomPaint(
          size: Size(200, paintHeight),
          painter: AetherLinearProgressPainter(
            clock: clock,
            progress: progress,
            ink: ink,
            trackColor: track,
            wavy: widget.wavy,
            sweep: sweep,
            showStopIndicator: widget.showStopIndicator,
            strokeWidth: thickness,
            shader: shader,
            aa: aa,
            waveAmpFactor: _waveAmpFactor,
            waveAmplitude: widget.waveAmplitude,
            waveLength: widget.waveLength,
            trackGap: widget.trackGap,
            sheen: _sheen,
            reduced: reduced,
          ),
        ),
      ),
    );
  }
}

class AetherLinearProgressPainter extends CustomPainter {
  AetherLinearProgressPainter({
    required this.clock,
    required this.progress,
    required this.ink,
    required this.trackColor,
    required this.wavy,
    required this.sweep,
    required this.showStopIndicator,
    this.strokeWidth = 4,
    this.shader,
    this.aa = .7,
    this.waveAmpFactor,
    this.waveAmplitude = 3.0,
    this.waveLength = 32.0,
    this.trackGap = 4.0,
    this.sheen,
    this.reduced = false,
  }) : super(
         repaint: Listenable.merge([clock, progress, waveAmpFactor, sheen]),
       );
  final Animation<double> clock;
  final AetherSpringController progress;
  final Color ink, trackColor;
  final bool wavy, sweep, showStopIndicator, reduced;
  final FragmentShader? shader;
  final double aa, strokeWidth, waveAmplitude, waveLength, trackGap;
  final AetherTimedScalar? waveAmpFactor;
  final Animation<double>? sheen;

  double get _sheenPos {
    final s = sheen;
    if (s == null || s.value <= 0.0 || s.value >= 1.0) return -1.0;
    return -0.25 + 1.5 * Curves.easeOutCubic.transform(s.value);
  }

  void _drawFlatPill(
    Canvas canvas,
    double x0,
    double x1,
    double cy,
    double thickness,
    Color color,
    double totalWidth,
  ) {
    final left = math.max(0.0, x0);
    final right = math.min(totalWidth, x1);
    final w = right - left;
    if (w <= 0.25) return;
    final rad = math.min(w, thickness) * 0.5;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(left, cy - thickness * 0.5, w, thickness),
        Radius.circular(rad),
      ),
      Paint()..color = color,
    );
  }

  void _drawWavySegment(
    Canvas canvas,
    double x0,
    double x1,
    double cy,
    double thickness,
    double effAmp,
    double wl,
    double phaseCycles,
    Color color,
    double sheenPos,
    double totalWidth,
  ) {
    final left = math.max(0.0, x0);
    final right = math.min(totalWidth, x1);
    final w = right - left;
    if (w <= 0.25) return;
    final segAmp = wavy
        ? effAmp * aetherSmoothstep(thickness * 1.15, thickness * 3.0, w)
        : 0.0;
    if (segAmp <= 0.08) {
      _drawFlatPill(canvas, left, right, cy, thickness, color, totalWidth);
      if (sheenPos >= -0.25 && sheenPos <= 1.25 && w > thickness) {
        final rad = math.min(w, thickness) * 0.5;
        final rect = Rect.fromLTWH(left, cy - thickness * 0.5, w, thickness);
        final sheenW = math.max(44.0, w * 0.26);
        final sheenCenter = left + sheenPos * w;
        canvas.save();
        canvas.clipRRect(RRect.fromRectAndRadius(rect, Radius.circular(rad)));
        canvas.drawRect(
          rect,
          Paint()
            ..shader =
                LinearGradient(
                  colors: const [
                    Color(0x00FFFFFF),
                    Color(0x5CFFFFFF),
                    Color(0x00FFFFFF),
                  ],
                ).createShader(
                  Rect.fromLTWH(
                    sheenCenter - sheenW * 0.5,
                    cy - thickness * 0.5,
                    sheenW,
                    thickness,
                  ),
                ),
        );
        canvas.restore();
      }
      return;
    }
    final c0 = left + thickness * 0.5;
    final c1 = right - thickness * 0.5;
    final span = c1 - c0;
    if (span <= 0.5) {
      _drawFlatPill(canvas, left, right, cy, thickness, color, totalWidth);
      return;
    }
    final steps = math.max(12, (span / 1.5).ceil());
    const twoPi = 2.0 * math.pi;
    final path = Path();
    for (var i = 0; i <= steps; i++) {
      final x = c0 + (span * i) / steps;
      final y = cy + segAmp * math.sin(twoPi * (x / wl - phaseCycles));
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = thickness;
    canvas.drawPath(path, pen);
    if (sheenPos >= -0.25 && sheenPos <= 1.25) {
      final sheenCenter = left + sheenPos * w;
      final halfW = math.max(28.0, w * 0.14);
      final sheenPen = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = thickness
        ..shader =
            LinearGradient(
              colors: const [
                Color(0x00FFFFFF),
                Color(0x5CFFFFFF),
                Color(0x00FFFFFF),
              ],
            ).createShader(
              Rect.fromLTWH(
                sheenCenter - halfW,
                cy - segAmp - thickness,
                halfW * 2.0,
                (segAmp + thickness) * 2.0,
              ),
            );
      canvas.drawPath(path, sheenPen);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 0.5 || h <= 0.5) return;
    final ms = clock.value * 41400;
    final cy = h * 0.5;
    final t = math.max(4.0, strokeWidth);
    final r = t * 0.5;
    final gap = math.max(0.0, trackGap);
    final ampFactor = (waveAmpFactor?.value ?? (wavy ? 1.0 : 0.0)).clamp(
      0.0,
      1.0,
    );
    final maxAllowedAmp = math.max(0.0, (h - t) * 0.5 - 0.75);
    final baseAmp =
        math.min(math.max(0.0, waveAmplitude), maxAllowedAmp) * ampFactor;
    final wl = math.max(12.0, waveLength);
    final indetPhase = reduced ? 0.26 : (ms / 1800.0) % 1.0;
    final wavePhase = (ms / 1150.0) % 1.0;
    final pos = progress.value.clamp(0.0, 1.0);
    final sheenPos = _sheenPos;

    final effect = shader;
    if (effect != null && strokeWidth >= 4.0) {
      effect
        ..setFloat(0, w)
        ..setFloat(1, h)
        ..setColor(2, ink)
        ..setColor(6, trackColor)
        ..setFloat(10, pos)
        ..setFloat(11, sweep ? 1.0 : 0.0)
        ..setFloat(12, indetPhase)
        ..setFloat(13, wavy ? 1.0 : 0.0)
        ..setFloat(14, waveAmplitude)
        ..setFloat(15, ampFactor)
        ..setFloat(16, wl)
        ..setFloat(17, wavePhase)
        ..setFloat(18, t)
        ..setFloat(19, gap)
        ..setFloat(20, showStopIndicator ? 1.0 : 0.0)
        ..setFloat(21, sheenPos)
        ..setFloat(22, aa);
      canvas.drawRect(Offset.zero & size, Paint()..shader = effect);
      return;
    }

    if (!sweep) {
      final activeEnd = pos * w;
      final dotD = math.min(4.0, t);
      final dotCx = w - r;
      if (activeEnd <= 0.25) {
        _drawFlatPill(canvas, 0.0, w, cy, t, trackColor, w);
        if (showStopIndicator) {
          canvas.drawCircle(
            Offset(dotCx, cy),
            dotD * 0.5,
            Paint()..color = ink,
          );
        }
        return;
      }
      final gapScale = (activeEnd / t).clamp(0.0, 1.0);
      final effGap = gap * gapScale;
      final trackStart = activeEnd + effGap;
      if (w - trackStart > 0.5) {
        _drawFlatPill(canvas, trackStart, w, cy, t, trackColor, w);
      }
      if (showStopIndicator) {
        final clearance = (dotCx - dotD * 0.5) - activeEnd;
        final stopFactor = (clearance / math.max(1.0, gap + dotD)).clamp(
          0.0,
          1.0,
        );
        if (stopFactor > 0.01) {
          final dotRad = (dotD * 0.5) * (0.4 + 0.6 * stopFactor);
          canvas.drawCircle(
            Offset(dotCx, cy),
            dotRad,
            Paint()..color = ink.withValues(alpha: ink.a * stopFactor),
          );
        }
      }
      final edgeEnv =
          aetherSmoothstep(0.0, 0.05, pos) * aetherSmoothstep(1.0, 0.95, pos);
      final effAmp = baseAmp * edgeEnv;
      _drawWavySegment(
        canvas,
        0.0,
        activeEnd,
        cy,
        t,
        effAmp,
        wl,
        wavePhase,
        ink,
        sheenPos,
        w,
      );
      return;
    }

    // Material 3 dual-bar staggered cubic-bezier indeterminate sweep.
    const bar1HeadEnd = 750.0 / 1800.0;
    const bar1TailStart = 333.0 / 1800.0;
    const bar1TailDur = 850.0 / 1800.0;
    const bar1TailEnd = 1183.0 / 1800.0;
    const bar2HeadStart = 1000.0 / 1800.0;
    const bar2HeadDur = 567.0 / 1800.0;
    const bar2HeadEnd = 1567.0 / 1800.0;
    const bar2TailStart = 1267.0 / 1800.0;
    const bar2TailDur = 533.0 / 1800.0;

    final h1 = indetPhase <= 0.0
        ? 0.0
        : (indetPhase >= bar1HeadEnd
              ? 1.0
              : aetherCubicBezierY(indetPhase / bar1HeadEnd, 0.2, 0, 0.4, 1));
    final t1 = indetPhase <= bar1TailStart
        ? 0.0
        : (indetPhase >= bar1TailEnd
              ? 1.0
              : aetherCubicBezierY(
                  (indetPhase - bar1TailStart) / bar1TailDur,
                  0.4,
                  0,
                  0.2,
                  1,
                ));
    final h2 = indetPhase <= bar2HeadStart
        ? 0.0
        : (indetPhase >= bar2HeadEnd
              ? 1.0
              : aetherCubicBezierY(
                  (indetPhase - bar2HeadStart) / bar2HeadDur,
                  0.1,
                  0,
                  0.3,
                  1,
                ));
    final t2 = indetPhase <= bar2TailStart
        ? 0.0
        : (indetPhase >= 1.0
              ? 1.0
              : aetherCubicBezierY(
                  (indetPhase - bar2TailStart) / bar2TailDur,
                  0.4,
                  0,
                  0.2,
                  1,
                ));

    final segments = <(double, double)>[
      if (h1 * w - t1 * w > 0.5) (t1 * w, h1 * w),
      if (h2 * w - t2 * w > 0.5) (t2 * w, h2 * w),
    ]..sort((a, b) => a.$1.compareTo(b.$1));

    var cursor = 0.0;
    for (final (a, b) in segments) {
      final segLen = b - a;
      final ramp = (segLen / t).clamp(0.0, 1.0);
      final leftGap = a > 0.5 ? gap * ramp : 0.0;
      final rightGap = b < w - 0.5 ? gap * ramp : 0.0;
      final pieceEnd = a - leftGap;
      if (pieceEnd - cursor > 0.5) {
        _drawFlatPill(canvas, cursor, pieceEnd, cy, t, trackColor, w);
      }
      cursor = math.max(cursor, b + rightGap);
    }
    if (w - cursor > 0.5) {
      _drawFlatPill(canvas, cursor, w, cy, t, trackColor, w);
    }
    for (final (a, b) in segments) {
      _drawWavySegment(
        canvas,
        a,
        b,
        cy,
        t,
        baseAmp,
        wl,
        wavePhase,
        ink,
        -1.0,
        w,
      );
    }
  }

  @override
  bool shouldRepaint(AetherLinearProgressPainter old) =>
      old.clock != clock ||
      old.progress != progress ||
      old.ink != ink ||
      old.trackColor != trackColor ||
      old.wavy != wavy ||
      old.sweep != sweep ||
      old.showStopIndicator != showStopIndicator ||
      old.reduced != reduced ||
      old.shader != shader ||
      old.aa != aa ||
      old.strokeWidth != strokeWidth ||
      old.waveAmplitude != waveAmplitude ||
      old.waveLength != waveLength ||
      old.trackGap != trackGap ||
      old.waveAmpFactor != waveAmpFactor ||
      old.sheen != sheen;
}

class AetherBusyIndicator extends StatefulWidget {
  const AetherBusyIndicator({
    super.key,
    this.size = 18,
    this.morphing = true,
    this.forceFallback = false,
    this.running = true,
    this.contained = false,
    this.wavy = false,
    this.waveAmplitude = 2.0,
    this.waveLength = 16.0,
    this.trackGap = 4.0,
    this.strokeWidth,
    this.showTrack,
    this.value,
    this.enabled = true,
    this.color,
    this.trackColor,
  });
  final double size, waveAmplitude, waveLength, trackGap;
  final double? value, strokeWidth;
  final bool morphing, forceFallback, running, contained, wavy, enabled;
  final bool? showTrack;
  final Color? color, trackColor;
  @override
  State<AetherBusyIndicator> createState() => _BusyState();
}

class _BusyState extends State<AetherBusyIndicator>
    with
        SingleTickerProviderStateMixin,
        _Springs<AetherBusyIndicator>,
        RuntimeShader<AetherBusyIndicator> {
  double get _fraction => (widget.value ?? 0.0).clamp(0.0, 1.0);
  bool get _indeterminate => widget.value == null;
  bool get _shouldShow =>
      (_indeterminate || widget.morphing) ? widget.running : true;
  late final _progress = spring(_fraction);
  late final _showFactor = AetherTimedScalar(_shouldShow ? 1.0 : 0.0);
  late final _waveAmpFactor = AetherTimedScalar(
    widget.wavy && widget.enabled ? 1.0 : 0.0,
  );
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 480),
  );
  double _lastPos = 0.0;
  bool _init = false;

  @override
  void initState() {
    super.initState();
    _lastPos = _fraction;
    _init = true;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _showFactor.reduceMotion = reduced;
    _waveAmpFactor.reduceMotion = reduced;
    if (reduced) {
      _progress.snapTo(_fraction);
      _pulse
        ..stop()
        ..value = 0.0;
    }
  }

  @override
  void didUpdateWidget(AetherBusyIndicator old) {
    super.didUpdateWidget(old);
    if (_init &&
        !_indeterminate &&
        !widget.morphing &&
        !reduced &&
        _lastPos < 0.995 &&
        _fraction >= 0.995) {
      unawaited(_pulse.forward(from: 0.0));
    }
    _lastPos = _fraction;
    _showFactor.animateTo(
      _shouldShow ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
    );
    _waveAmpFactor.animateTo(
      widget.wavy && widget.enabled ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _showFactor.dispose();
    _waveAmpFactor.dispose();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final morphing = widget.morphing;
    final indeterminate = _indeterminate;
    final shader = shaderFor(
      'aether_circular_progress',
      forceFallback: widget.forceFallback,
    );
    final aa = .7 / View.of(context).devicePixelRatio;
    final ink = widget.color ?? c.primary;
    final track = !widget.enabled
        ? c.onSurface.withValues(alpha: 0.12)
        : (widget.trackColor ?? c.secondaryContainer);
    final showTrack = widget.showTrack ?? !indeterminate;
    final effStroke =
        widget.strokeWidth ??
        ((widget.size * 0.23).round() / 2.0).clamp(2.0, 4.5);
    _progress.drive(AetherMotionTokens.progress, true, _fraction);
    _showFactor.animateTo(
      _shouldShow ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
    );
    _waveAmpFactor.animateTo(
      widget.wavy && widget.enabled ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
    final loopRunning =
        (widget.running && (indeterminate || morphing)) ||
        (widget.wavy &&
            !morphing &&
            widget.enabled &&
            (indeterminate
                ? widget.running
                : _fraction > 0.005 && _fraction < 0.995));
    final period = widget.wavy && !morphing
        ? 5332 * 1350
        : (morphing ? 3250 : 5332);
    return Semantics(
      label: indeterminate ? 'Loading' : null,
      value: indeterminate ? null : '${(_fraction * 100).round()}%',
      child: ListenableBuilder(
        listenable: _showFactor,
        builder: (_, child) {
          final v = _showFactor.value.clamp(0.0, 1.0);
          if (v <= 0.001) return SizedBox.square(dimension: widget.size);
          return Opacity(
            opacity: v,
            child: Transform.scale(scale: 0.84 + 0.16 * v, child: child),
          );
        },
        child: SizedBox.square(
          dimension: widget.size,
          child: _Loop(
            spring: _progress,
            running: loopRunning,
            period: period,
            builder: (clock) => CustomPaint(
              painter: AetherCircularProgressPainter(
                clock: clock,
                ink: ink,
                trackColor: track,
                shader: shader,
                aa: aa,
                progress: _progress,
                indeterminate: indeterminate,
                morphing: morphing,
                contained: widget.contained,
                wavy: widget.wavy,
                waveAmplitude: widget.waveAmplitude,
                waveAmpFactor: _waveAmpFactor,
                waveLength: widget.waveLength,
                strokeWidth: effStroke,
                trackGap: widget.trackGap,
                showTrack: showTrack,
                completionPulse: _pulse,
                periodMs: period,
                reduced: reduced,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AetherCircularProgressPainter extends CustomPainter {
  AetherCircularProgressPainter({
    required this.clock,
    required this.ink,
    this.trackColor = const Color(0x00000000),
    this.shader,
    this.aa = .7,
    this.progress,
    this.indeterminate = true,
    this.morphing = false,
    this.contained = false,
    this.wavy = false,
    this.waveAmplitude = 2.0,
    this.waveAmpFactor,
    this.waveLength = 16.0,
    this.strokeWidth,
    this.trackGap = 4.0,
    this.showTrack = false,
    this.completionPulse,
    this.periodMs = 5332,
    this.reduced = false,
  }) : super(
         repaint: Listenable.merge([
           clock,
           progress,
           waveAmpFactor,
           completionPulse,
         ]),
       );
  final Animation<double> clock;
  final Animation<double>? completionPulse;
  final AetherSpringController? progress;
  final AetherTimedScalar? waveAmpFactor;
  final Color ink, trackColor;
  final FragmentShader? shader;
  final double aa, waveAmplitude, waveLength, trackGap;
  final double? strokeWidth;
  final bool indeterminate, morphing, contained, wavy, showTrack, reduced;
  final int periodMs;

  static double _shapeRadiusFactor(int idx, double theta) => switch (idx) {
    0 => 0.87 + 0.13 * math.cos(8.0 * theta),
    1 => 0.78 + 0.22 * math.cos(4.0 * theta),
    2 => 0.88 + 0.12 * math.cos(5.0 * theta),
    3 => 0.76 + 0.24 * math.cos(2.0 * theta),
    _ => 0.83 + 0.17 * math.cos(6.0 * theta),
  };

  double get _pulseVal {
    final p = completionPulse;
    if (p == null || p.value <= 0.0 || p.value >= 1.0) return 0.0;
    return Curves.easeOutCubic.transform(p.value);
  }

  void _drawFlatArc(
    Canvas canvas,
    double cx,
    double cy,
    double r,
    double startRad,
    double sweepRad,
    double stroke,
    Color color,
  ) {
    if (sweepRad <= 0.004) return;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = stroke;
    if (sweepRad >= 2.0 * math.pi - 0.004) {
      canvas.drawCircle(Offset(cx, cy), r, paint);
      return;
    }
    canvas.drawArc(
      Rect.fromCircle(center: Offset(cx, cy), radius: r),
      -math.pi * 0.5 + startRad,
      sweepRad,
      false,
      paint,
    );
  }

  @override
  void paint(Canvas canvas, Size s) {
    final side = s.shortestSide;
    if (side <= 2.0) return;
    final ms = clock.value * periodMs;
    final stroke = strokeWidth ?? ((side * 0.23).round() / 2.0).clamp(2.0, 4.5);
    final indetPhase = reduced ? 0.12 : (ms / 5332.0) % 1.0;
    final morphPhase = reduced ? 0.0 : (ms / 3250.0) % 1.0;
    final wavePhase = (ms / 1350.0) % 1.0;
    final pos = (progress?.value ?? 0.0).clamp(0.0, 1.0);
    final ampFactor = (waveAmpFactor?.value ?? (wavy ? 1.0 : 0.0)).clamp(
      0.0,
      1.0,
    );
    final pulse = _pulseVal;

    final effect = shader;
    if (effect != null) {
      effect
        ..setFloat(0, s.width)
        ..setFloat(1, s.height)
        ..setColor(2, ink)
        ..setColor(6, trackColor)
        ..setFloat(10, pos)
        ..setFloat(11, indeterminate ? 1.0 : 0.0)
        ..setFloat(12, indetPhase)
        ..setFloat(13, wavy ? 1.0 : 0.0)
        ..setFloat(14, waveAmplitude)
        ..setFloat(15, ampFactor)
        ..setFloat(16, waveLength)
        ..setFloat(17, wavePhase)
        ..setFloat(18, morphing ? 1.0 : 0.0)
        ..setFloat(19, contained ? 1.0 : 0.0)
        ..setFloat(20, morphPhase)
        ..setFloat(21, stroke)
        ..setFloat(22, trackGap)
        ..setFloat(23, showTrack ? 1.0 : 0.0)
        ..setFloat(24, pulse)
        ..setFloat(25, aa);
      canvas.drawRect(Offset.zero & s, Paint()..shader = effect);
      return;
    }

    final cx = s.width * 0.5;
    final cy = s.height * 0.5;
    const twoPi = 2.0 * math.pi;

    if (morphing) {
      if (contained) {
        final bgR = math.max(1.0, side * 0.5 - 0.75);
        canvas.drawCircle(Offset(cx, cy), bgR, Paint()..color = trackColor);
      }
      final shapeR = contained ? side * 0.34 : side * 0.45;
      final scaled = morphPhase * 5.0;
      final idx0 = scaled.floor() % 5;
      final idx1 = (idx0 + 1) % 5;
      final u = scaled - scaled.floor();
      final v = (u / 0.78).clamp(0.0, 1.0);
      final raw =
          1.0 -
          math.exp(-5.2 * v) *
              (math.cos(8.2 * v) + (5.2 / 8.2) * math.sin(8.2 * v));
      final raw1 =
          1.0 - math.exp(-5.2) * (math.cos(8.2) + (5.2 / 8.2) * math.sin(8.2));
      final eased = v <= 0.0 ? 0.0 : (v >= 1.0 ? 1.0 : raw / raw1);
      final rotRad = (idx0 + eased) * (math.pi * 0.5) + morphPhase * twoPi;
      const samples = 96;
      final path = Path();
      for (var i = 0; i < samples; i++) {
        final theta = (twoPi * i) / samples;
        final rf0 = _shapeRadiusFactor(idx0, theta);
        final rf1 = _shapeRadiusFactor(idx1, theta);
        final r = shapeR * (rf0 + (rf1 - rf0) * eased);
        final ang = theta + rotRad;
        final x = cx + r * math.cos(ang);
        final y = cy + r * math.sin(ang);
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      path.close();
      canvas.drawPath(path, Paint()..color = ink);
      return;
    }

    final t = stroke.clamp(1.5, side * 0.25);
    final maxSafeAmp = math.max(0.0, math.min(3.5, side * 0.09));
    final ampSetting = math.min(math.max(0.0, waveAmplitude), maxSafeAmp);
    final baseAmp = ampSetting * ampFactor;
    final radiusMargin = t * 0.5 + (wavy ? ampSetting : 0.0) + 0.75;
    final r = math.max(3.0, side * 0.5 - radiusMargin);
    final gapPx = math.min(math.max(0.0, trackGap), r * 0.65);
    final gapAngleRad = math.min(0.95, (gapPx + t) / r);

    double startRad;
    double sweepRad;
    double effAmp;
    if (indeterminate) {
      final beatF = indetPhase * 4.0;
      final beat = beatF.floor();
      final u = beatF - beat;
      final headAdd = u < 0.5
          ? aetherCubicBezierY(u * 2.0, 0.4, 0, 0.2, 1) * 270.0
          : 270.0;
      final tailAdd = u < 0.5
          ? 0.0
          : aetherCubicBezierY((u - 0.5) * 2.0, 0.4, 0, 0.2, 1) * 270.0;
      final baseDeg = indetPhase * 720.0 + beat * 270.0;
      startRad = (baseDeg + tailAdd) * (math.pi / 180.0);
      sweepRad = (18.0 + (headAdd - tailAdd)) * (math.pi / 180.0);
      effAmp = wavy ? baseAmp : 0.0;
    } else {
      startRad = 0.0;
      sweepRad = pos * twoPi;
      final edgeEnv =
          aetherSmoothstep(0.0, 0.05, pos) * aetherSmoothstep(1.0, 0.95, pos);
      effAmp = wavy ? baseAmp * edgeEnv : 0.0;
    }

    if (showTrack) {
      if (sweepRad <= 0.004) {
        _drawFlatArc(canvas, cx, cy, r, 0.0, twoPi, t, trackColor);
      } else if (sweepRad < twoPi - 0.004) {
        final gapRamp = (sweepRad / math.max(0.05, t / r)).clamp(0.0, 1.0);
        final effGapRad = gapAngleRad * gapRamp;
        final trackStart = startRad + sweepRad + effGapRad;
        final trackSweep = (twoPi - sweepRad) - 2.0 * effGapRad;
        if (trackSweep > 0.01) {
          _drawFlatArc(
            canvas,
            cx,
            cy,
            r,
            trackStart,
            trackSweep,
            t,
            trackColor,
          );
        }
      }
    }

    if (sweepRad > 0.004) {
      final arcLen = r * sweepRad;
      final segAmp = effAmp * aetherSmoothstep(t * 1.15, t * 2.8, arcLen);
      if (segAmp <= 0.08) {
        _drawFlatArc(canvas, cx, cy, r, startRad, sweepRad, t, ink);
      } else {
        final waveCount = math.max(
          6,
          ((twoPi * r) / math.max(8.0, waveLength)).round(),
        );
        final steps = math.max(24, (arcLen / 1.2).ceil());
        final path = Path();
        for (var i = 0; i <= steps; i++) {
          final theta = startRad + (sweepRad * i) / steps;
          final rr =
              r + segAmp * math.sin(waveCount * theta - twoPi * wavePhase);
          final ang = -math.pi * 0.5 + theta;
          final x = cx + rr * math.cos(ang);
          final y = cy + rr * math.sin(ang);
          if (i == 0) {
            path.moveTo(x, y);
          } else {
            path.lineTo(x, y);
          }
        }
        canvas.drawPath(
          path,
          Paint()
            ..color = ink
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = t,
        );
      }
    }

    if (!indeterminate && pulse > 0.001 && pulse < 0.999) {
      final pulseR = math.min(side * 0.5 - 1.0, r + pulse * 3.5);
      canvas.drawCircle(
        Offset(cx, cy),
        pulseR,
        Paint()
          ..color = ink.withValues(alpha: ink.a * 0.35 * (1.0 - pulse))
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.2, t * 0.45),
      );
    }
  }

  @override
  bool shouldRepaint(AetherCircularProgressPainter old) =>
      old.clock != clock ||
      old.completionPulse != completionPulse ||
      old.progress != progress ||
      old.waveAmpFactor != waveAmpFactor ||
      old.ink != ink ||
      old.trackColor != trackColor ||
      old.shader != shader ||
      old.aa != aa ||
      old.waveAmplitude != waveAmplitude ||
      old.waveLength != waveLength ||
      old.trackGap != trackGap ||
      old.strokeWidth != strokeWidth ||
      old.indeterminate != indeterminate ||
      old.morphing != morphing ||
      old.contained != contained ||
      old.wavy != wavy ||
      old.showTrack != showTrack ||
      old.reduced != reduced ||
      old.periodMs != periodMs;
}

enum AetherSkeletonShape { rect, circle, text }

class AetherSkeleton extends StatelessWidget {
  const AetherSkeleton({
    super.key,
    this.width = 120,
    this.height = 16,
    this.shape = AetherSkeletonShape.rect,
    this.active = true,
  });
  final double width, height;
  final AetherSkeletonShape shape;
  final bool active;
  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final shapeTokens = AetherTheme.shapesOf(context);
    final dark = c.scheme.brightness == Brightness.dark;
    final reduced = AetherTheme.motionOf(context).reduceMotion;
    final animating = active && !reduced;
    final base = dark ? c.surfaceContainerHigh : c.surfaceContainerHighest;
    final highlight = dark ? c.surfaceContainerHighest : c.surfaceContainerLow;
    return _Loop(
      period: 1440,
      running: active,
      builder: (clock) => CustomPaint(
        size: Size(
          shape == AetherSkeletonShape.circle ? height : width,
          height,
        ),
        painter: _Paint(
          [clock],
          key: (animating, shape, base, highlight, shapeTokens.sm),
          (canvas, s) {
            final box = Offset.zero & s;
            final raw = clock.value < 0.5
                ? clock.value * 2.0
                : (1.0 - clock.value) * 2.0;
            final pulse = animating ? Curves.easeInOutSine.transform(raw) : 0.0;
            if (shape == AetherSkeletonShape.circle) {
              final radius = s.shortestSide / 2;
              canvas.drawCircle(box.center, radius, Paint()..color = base);
              if (pulse > 0.005) {
                canvas.drawCircle(
                  box.center,
                  radius,
                  Paint()
                    ..color = highlight.withValues(alpha: highlight.a * pulse),
                );
              }
            } else {
              final r = shape == AetherSkeletonShape.text
                  ? math.min(shapeTokens.sm, s.height / 2)
                  : shapeTokens.sm;
              final rrect = RRect.fromRectAndRadius(box, Radius.circular(r));
              canvas.drawRRect(rrect, Paint()..color = base);
              if (pulse > 0.005) {
                canvas.drawRRect(
                  rrect,
                  Paint()
                    ..color = highlight.withValues(alpha: highlight.a * pulse),
                );
              }
            }
          },
        ),
      ),
    );
  }
}
