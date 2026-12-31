import 'dart:async';

import 'package:flutter/widgets.dart';

/// A single timestamped point in an ephemeral presentation laser trail.
class EphemeralLaserPoint {
  const EphemeralLaserPoint({
    required this.offset,
    required this.createdAt,
  });

  final Offset offset;
  final DateTime createdAt;
}

/// An ephemeral laser ink stroke that fades out automatically and is never saved.
class EphemeralLaserStroke {
  EphemeralLaserStroke({
    required List<EphemeralLaserPoint> points,
    required this.createdAt,
    required this.color,
    this.strokeWidth = 4.2,
  }) : points = List<EphemeralLaserPoint>.from(points);

  final List<EphemeralLaserPoint> points;
  DateTime createdAt;
  final Color color;
  final double strokeWidth;

  bool isCompleted = false;
  DateTime? completedAt;
}

/// Ephemeral laser pointer and auto-fading ink state for presentation mode.
/// Completely independent of persisted [MindMapProject.inkStrokes].
class PresentationLaserController extends ChangeNotifier {
  PresentationLaserController({
    this.fadeDuration = const Duration(milliseconds: 1500),
    this.reducedMotionFadeDuration = const Duration(milliseconds: 450),
    this.laserColor = const Color(0xFFEF4444),
  });

  final Duration fadeDuration;
  final Duration reducedMotionFadeDuration;
  final Color laserColor;

  final List<EphemeralLaserStroke> _strokes = <EphemeralLaserStroke>[];
  EphemeralLaserStroke? _activeStroke;
  Offset? _livePointer;
  Timer? _fadeTimer;
  bool _reducedMotion = false;
  bool _disposed = false;

  List<EphemeralLaserStroke> get strokes =>
      List<EphemeralLaserStroke>.unmodifiable(_strokes);
  Offset? get livePointer => _livePointer;
  bool get hasVisibleContent => _strokes.isNotEmpty || _livePointer != null;

  Duration get _effectiveFadeDuration =>
      _reducedMotion ? reducedMotionFadeDuration : fadeDuration;

  void setReducedMotion(bool reducedMotion) {
    _reducedMotion = reducedMotion;
  }

  void updateHover(Offset? localPosition) {
    if (_disposed || _livePointer == localPosition) return;
    _livePointer = localPosition;
    notifyListeners();
  }

  void beginStroke(Offset localPosition) {
    if (_disposed) return;
    final now = DateTime.now();
    _livePointer = localPosition;
    final stroke = EphemeralLaserStroke(
      points: <EphemeralLaserPoint>[
        EphemeralLaserPoint(offset: localPosition, createdAt: now),
      ],
      createdAt: now,
      color: laserColor,
    );
    _activeStroke = stroke;
    _strokes.add(stroke);
    _ensureFadeTimer();
    notifyListeners();
  }

  void appendPoint(Offset localPosition) {
    if (_disposed) return;
    _livePointer = localPosition;
    final active = _activeStroke;
    if (active == null) {
      beginStroke(localPosition);
      return;
    }
    if (active.points.isNotEmpty &&
        (active.points.last.offset - localPosition).distanceSquared < 2.25) {
      notifyListeners();
      return;
    }
    final now = DateTime.now();
    active.points.add(
      EphemeralLaserPoint(offset: localPosition, createdAt: now),
    );
    active.createdAt = now;
    _ensureFadeTimer();
    notifyListeners();
  }

  void endStroke() {
    if (_disposed) return;
    final active = _activeStroke;
    if (active != null) {
      active.isCompleted = true;
      active.completedAt = DateTime.now();
      _activeStroke = null;
      _ensureFadeTimer();
      notifyListeners();
    }
  }

  /// Immediately clears all ephemeral laser ink and pointer dot (e.g. on step change or exit).
  void clear() {
    if (_disposed) return;
    final hadAnything =
        _strokes.isNotEmpty || _activeStroke != null || _livePointer != null;
    _strokes.clear();
    _activeStroke = null;
    _livePointer = null;
    _fadeTimer?.cancel();
    _fadeTimer = null;
    if (hadAnything) {
      notifyListeners();
    }
  }

  double strokeOpacityAt(EphemeralLaserStroke stroke, DateTime now) {
    if (!stroke.isCompleted) return 1.0;
    final endAt = stroke.completedAt ?? stroke.createdAt;
    final elapsedMs = now.difference(endAt).inMilliseconds;
    final totalMs = _effectiveFadeDuration.inMilliseconds;
    if (totalMs <= 0) return 0.0;
    return (1.0 - elapsedMs / totalMs).clamp(0.0, 1.0);
  }

  void _ensureFadeTimer() {
    if (_fadeTimer != null || _disposed) return;
    _fadeTimer = Timer.periodic(const Duration(milliseconds: 32), (_) {
      if (_disposed) {
        _fadeTimer?.cancel();
        _fadeTimer = null;
        return;
      }
      final now = DateTime.now();
      _strokes.removeWhere((s) => s.isCompleted && strokeOpacityAt(s, now) <= 0.01);
      if (_strokes.isEmpty) {
        _fadeTimer?.cancel();
        _fadeTimer = null;
      }
      notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _fadeTimer?.cancel();
    _fadeTimer = null;
    _strokes.clear();
    _activeStroke = null;
    _livePointer = null;
    super.dispose();
  }
}

/// Paints ephemeral glowing laser ink trails and live laser pointer dot.
class PresentationLaserPainter extends CustomPainter {
  const PresentationLaserPainter({
    required this.controller,
  }) : super(repaint: controller);

  final PresentationLaserController controller;

  @override
  void paint(Canvas canvas, Size size) {
    final now = DateTime.now();
    for (final stroke in controller.strokes) {
      final opacity = controller.strokeOpacityAt(stroke, now);
      if (opacity <= 0.01 || stroke.points.isEmpty) continue;

      final glowPaint = Paint()
        ..color = stroke.color.withValues(alpha: 0.30 * opacity)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = stroke.strokeWidth * 2.8;

      final corePaint = Paint()
        ..color = stroke.color.withValues(alpha: 0.94 * opacity)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = stroke.strokeWidth;

      if (stroke.points.length == 1) {
        final center = stroke.points.first.offset;
        canvas.drawCircle(
          center,
          stroke.strokeWidth * 1.4,
          Paint()..color = stroke.color.withValues(alpha: 0.32 * opacity),
        );
        canvas.drawCircle(
          center,
          stroke.strokeWidth * 0.65,
          Paint()..color = stroke.color.withValues(alpha: 0.96 * opacity),
        );
        continue;
      }

      final path = Path()
        ..moveTo(stroke.points.first.offset.dx, stroke.points.first.offset.dy);
      for (var i = 1; i < stroke.points.length - 1; i++) {
        final p0 = stroke.points[i].offset;
        final p1 = stroke.points[i + 1].offset;
        path.quadraticBezierTo(
          p0.dx,
          p0.dy,
          (p0.dx + p1.dx) * 0.5,
          (p0.dy + p1.dy) * 0.5,
        );
      }
      path.lineTo(stroke.points.last.offset.dx, stroke.points.last.offset.dy);

      canvas.drawPath(path, glowPaint);
      canvas.drawPath(path, corePaint);
    }

    final pointer = controller.livePointer;
    if (pointer != null) {
      final color = controller.laserColor;
      canvas.drawCircle(
        pointer,
        14.0,
        Paint()..color = color.withValues(alpha: 0.20),
      );
      canvas.drawCircle(
        pointer,
        7.0,
        Paint()..color = color.withValues(alpha: 0.55),
      );
      canvas.drawCircle(
        pointer,
        4.0,
        Paint()..color = const Color(0xFFFFFFFF),
      );
    }
  }

  @override
  bool shouldRepaint(covariant PresentationLaserPainter oldDelegate) =>
      oldDelegate.controller != controller;
}

/// Interactive viewport overlay capturing pointer movement and fading laser ink
/// when the presentation laser tool is enabled.
class PresentationLaserOverlay extends StatelessWidget {
  const PresentationLaserOverlay({
    super.key,
    required this.controller,
  });

  final PresentationLaserController controller;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.none,
      onHover: (event) => controller.updateHover(event.localPosition),
      onExit: (_) => controller.updateHover(null),
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (event) => controller.beginStroke(event.localPosition),
        onPointerMove: (event) => controller.appendPoint(event.localPosition),
        onPointerUp: (_) => controller.endStroke(),
        onPointerCancel: (_) => controller.endStroke(),
        child: RepaintBoundary(
          child: CustomPaint(
            key: const ValueKey('presentation_laser_paint'),
            painter: PresentationLaserPainter(controller: controller),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}
