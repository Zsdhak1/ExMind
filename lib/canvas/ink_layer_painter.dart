import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals, visibleForTesting;
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../models/mind_ink_stroke.dart';
import 'stylus_state.dart';
import 'tree_layout_engine.dart';

double effectivePdfStrokeWidth(double baseWidth, double rectWidth) =>
    baseWidth * (rectWidth / 420.0).clamp(0.45, 2.2);

class InkInputSmoother {
  Offset? _last;
  Duration _time = Duration.zero;
  double _initial = 0, _pressure = 0;
  bool _variable = false;

  void reset() {
    _last = null;
    _variable = false;
  }

  InkPoint sampleFromEvent(PointerEvent event, Offset pos) {
    final range = event.pressureMax - event.pressureMin;
    final hardware =
        (event.kind == PointerDeviceKind.stylus ||
            event.kind == PointerDeviceKind.invertedStylus) &&
        range > 0;
    return sample(
      pos,
      timestamp: event.timeStamp,
      rawPressure: hardware
          ? (event.pressure - event.pressureMin) / range
          : 0.5,
      hasRealPressure: hardware,
    );
  }

  InkPoint sample(
    Offset rawPos, {
    required Duration timestamp,
    required double rawPressure,
    required bool hasRealPressure,
  }) {
    final hw = rawPressure.clamp(0.0, 1.0);
    final last = _last;
    final dt = math.max(4.0, (timestamp - _time).inMicroseconds / 1000.0);
    _time = timestamp;
    if (last == null) {
      _last = rawPos;
      _pressure = _initial = hw;
      return InkPoint(rawPos.dx, rawPos.dy, p: hw);
    }
    final dist = (rawPos - last).distance;
    final alpha = (0.45 + dist / 24 * 0.41).clamp(0.45, 0.86);
    final pos = last + (rawPos - last) * alpha;
    _last = pos;
    final velocity = (0.78 - dist / dt / 2.6 * 0.54).clamp(0.24, 0.78);
    if (hasRealPressure && (hw - _initial).abs() > 0.015) _variable = true;
    final target = hasRealPressure && _variable
        ? 0.65 * hw + 0.35 * velocity
        : velocity;
    _pressure = 0.62 * _pressure + 0.38 * target;
    return InkPoint(pos.dx, pos.dy, p: _pressure);
  }
}

InkPoint _lerp(InkPoint a, InkPoint b, double t) => InkPoint(
  a.x + (b.x - a.x) * t,
  a.y + (b.y - a.y) * t,
  p: a.p + (b.p - a.p) * t,
);

@visibleForTesting
int debugInkStrokeTessellationCount = 0;

class CachedInkStrokeGeometry {
  const CachedInkStrokeGeometry.path({
    required Path this.path,
    required this.bounds,
    required this.isStroke,
    required this.strokeWidth,
  }) : dotCenter = null,
       dotRadius = 0;

  const CachedInkStrokeGeometry.dot({
    required Offset this.dotCenter,
    required this.dotRadius,
    required this.bounds,
  }) : path = null,
       isStroke = false,
       strokeWidth = 0;

  final Path? path;
  final Offset? dotCenter;
  final double dotRadius;
  final Rect bounds;
  final bool isStroke;
  final double strokeWidth;
}

double _inkRadius(InkPoint point, InkToolKind tool, double baseWidth) {
  final p = point.p.clamp(0.0, 1.0);
  return baseWidth *
      0.5 *
      (tool == InkToolKind.highlighter
          ? 1.0
          : tool == InkToolKind.pen
          ? 0.38 + p * 0.97
          : 0.84 + p * 0.24);
}

InkPoint? _predictInkTip(List<InkPoint> points) {
  if (points.length < 2) return null;
  final end = points.last.toOffset();
  final delta = end - points[points.length - 2].toOffset();
  final length = delta.distance;
  if (length <= 0 || !length.isFinite) return null;
  final tip = end + delta * math.min(0.35, 8 / length);
  return InkPoint(tip.dx, tip.dy, p: points.last.p);
}

double _easeTaper(double t) {
  t = t.clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

Paint _buildInkPaint({
  required InkToolKind tool,
  required Color color,
  required double opacity,
  required bool isLightSurface,
}) {
  final paint = Paint();
  if (tool == InkToolKind.highlighter) {
    paint.blendMode = isLightSurface ? BlendMode.multiply : BlendMode.srcOver;
    opacity = isLightSurface
        ? opacity.clamp(0.45, 0.65)
        : opacity.clamp(0.26, 0.38);
  }
  paint.color = color.withValues(alpha: (color.a * opacity).clamp(0, 1));
  return paint;
}

void _drawInkGeometry(
  Canvas canvas,
  CachedInkStrokeGeometry geometry,
  Paint paint,
) {
  if (geometry.dotCenter != null) {
    canvas.drawCircle(geometry.dotCenter!, geometry.dotRadius, paint);
    return;
  }
  if (geometry.isStroke) {
    canvas.drawPath(
      geometry.path!,
      paint
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.butt
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = geometry.strokeWidth,
    );
    return;
  }
  canvas.drawPath(geometry.path!, paint..style = PaintingStyle.fill);
}

CachedInkStrokeGeometry? buildInkStrokeGeometry({
  required List<InkPoint> points,
  required InkToolKind tool,
  required double baseWidth,
  bool predictTip = false,
}) {
  if (points.isEmpty || tool == InkToolKind.eraser || baseWidth <= 0) {
    return null;
  }
  assert(() {
    debugInkStrokeTessellationCount++;
    return true;
  }());
  if (predictTip) {
    final tip = _predictInkTip(points);
    if (tip != null) {
      points = [...points, tip];
    }
  }
  final marker = tool == InkToolKind.highlighter;
  final pen = tool == InkToolKind.pen;
  final first = points.first;
  if (points.every(
    (p) => (p.toOffset() - first.toOffset()).distanceSquared < 0.25,
  )) {
    final r = _inkRadius(first, tool, baseWidth);
    final center = first.toOffset();
    return CachedInkStrokeGeometry.dot(
      dotCenter: center,
      dotRadius: r,
      bounds: Rect.fromCircle(center: center, radius: r),
    );
  }
  if (marker) {
    final path = Path()..moveTo(first.x, first.y);
    for (var i = 1; i < points.length - 1; i++) {
      final control = points[i];
      final end = _lerp(control, points[i + 1], 0.5);
      path.quadraticBezierTo(control.x, control.y, end.x, end.y);
    }
    path.lineTo(points.last.x, points.last.y);
    return CachedInkStrokeGeometry.path(
      path: path,
      bounds: path.getBounds().inflate(baseWidth / 2),
      isStroke: true,
      strokeWidth: baseWidth,
    );
  }

  final curve = [first];
  final lengths = [0.0];
  void append(InkPoint point) {
    final d = (point.toOffset() - curve.last.toOffset()).distance;
    if (d < 0.5 || !d.isFinite) return;
    curve.add(point);
    lengths.add(lengths.last + d);
  }

  var start = first;
  for (var i = 1; i < points.length - 1; i++) {
    final control = points[i];
    final end = _lerp(control, points[i + 1], 0.5);
    for (var j = 1; j <= 3; j++) {
      final t = j / 3;
      append(_lerp(_lerp(start, control, t), _lerp(control, end, t), t));
    }
    start = end;
  }
  append(points.last);
  final total = lengths.last;
  if (total < 0.5) {
    final r = _inkRadius(first, tool, baseWidth);
    final center = first.toOffset();
    return CachedInkStrokeGeometry.dot(
      dotCenter: center,
      dotRadius: r,
      bounds: Rect.fromCircle(center: center, radius: r),
    );
  }

  final entry = pen ? math.min(28.0, total * 0.12) : total * 0.06;
  final exit = pen ? math.min(36.0, total * 0.18) : total * 0.06;

  final leftPts = <Offset>[], rightPts = <Offset>[];
  void outline(InkPoint point, double d, Offset tangent) {
    final scale = d < entry
        ? 1 - (pen ? 0.62 : 0.22) * _easeTaper(1 - d / entry)
        : 1 - (pen ? 0.82 : 0.22) * _easeTaper(1 - (total - d) / exit);
    final normal =
        Offset(-tangent.dy, tangent.dx) * (_inkRadius(point, tool, baseWidth) * scale);
    leftPts.add(point.toOffset() + normal);
    rightPts.add(point.toOffset() - normal);
  }

  // 抽稀后的直线可能只剩两个端点，补齐两端的渐变区。
  final stops = [
    entry / 3,
    entry * 2 / 3,
    entry,
    total - exit,
    total - exit * 2 / 3,
    total - exit / 3,
  ];
  var stop = 0;
  Offset? previous;
  for (var i = 0; i < curve.length - 1; i++) {
    final a = curve[i], b = curve[i + 1];
    final span = lengths[i + 1] - lengths[i];
    final direction = (b.toOffset() - a.toOffset()) / span;
    final sum = (previous ?? direction) + direction;
    outline(
      a,
      lengths[i],
      sum.distanceSquared < 0.0001 ? direction : sum / sum.distance,
    );
    while (stop < stops.length && stops[stop] <= lengths[i + 1]) {
      final d = stops[stop++];
      if (d > lengths[i] && d < lengths[i + 1]) {
        outline(_lerp(a, b, (d - lengths[i]) / span), d, direction);
      }
    }
    previous = direction;
  }
  outline(curve.last, total, previous!);
  final path = Path()..addPolygon(leftPts, false);
  void cap(Offset from, Offset to) {
    final r = (to - from).distance / 2;
    path.arcToPoint(to, radius: Radius.circular(r), clockwise: false);
  }

  cap(leftPts.last, rightPts.last);
  for (var i = rightPts.length - 2; i >= 0; i--) {
    path.lineTo(rightPts[i].dx, rightPts[i].dy);
  }
  cap(rightPts.first, leftPts.first);
  path.close();
  return CachedInkStrokeGeometry.path(
    path: path,
    bounds: path.getBounds(),
    isStroke: false,
    strokeWidth: 0,
  );
}

void paintInkStrokePolyline(
  Canvas canvas, {
  required List<InkPoint> points,
  required InkToolKind tool,
  required Color color,
  required double baseWidth,
  double opacity = 1,
  bool isLightSurface = true,
  bool predictTip = false,
}) {
  final geometry = buildInkStrokeGeometry(
    points: points,
    tool: tool,
    baseWidth: baseWidth,
    predictTip: predictTip,
  );
  if (geometry == null) return;
  final paint = _buildInkPaint(
    tool: tool,
    color: color,
    opacity: opacity,
    isLightSurface: isLightSurface,
  );
  _drawInkGeometry(canvas, geometry, paint);
}

class IncrementalInkStrokeTessellator implements LiveInkStrokePainter {
  IncrementalInkStrokeTessellator({
    required this.tool,
    required this.baseWidth,
  });

  final InkToolKind tool;
  final double baseWidth;

  final _points = <InkPoint>[];
  bool _hasMoved = false;

  // Highlighter incremental state.
  Path? _highlighterCommittedPath;
  InkPoint? _highlighterCommittedEnd;
  int _highlighterCommittedSegments = 0;

  // Pen & ballpoint incremental state.
  final _curve = <InkPoint>[];
  final _lengths = <double>[];
  final _directions = <Offset>[];
  final _fullNormals = <Offset>[];
  final _interiorLeft = <Offset>[];
  final _interiorRight = <Offset>[];
  InkPoint? _bezierStart;
  Path? _cachedEntryPath;
  Path? _committedBodyPath;
  int _committedStart = -1;
  int _committedEnd = -1;

  bool get isEmpty => _points.isEmpty;

  void addPoint(InkPoint point) {
    if (tool == InkToolKind.eraser || baseWidth <= 0) return;
    _points.add(point);
    final n = _points.length;
    if (n == 1) {
      if (tool == InkToolKind.highlighter) {
        _highlighterCommittedPath = Path()..moveTo(point.x, point.y);
        _highlighterCommittedEnd = point;
      } else {
        _curve.add(point);
        _lengths.add(0.0);
        _bezierStart = point;
      }
      return;
    }
    if (!_hasMoved &&
        (point.toOffset() - _points.first.toOffset()).distanceSquared >= 0.25) {
      _hasMoved = true;
    }
    if (n < 3) return;
    final control = _points[n - 2];
    final end = _lerp(control, _points[n - 1], 0.5);
    if (tool == InkToolKind.highlighter) {
      _highlighterCommittedPath!.quadraticBezierTo(
        control.x,
        control.y,
        end.x,
        end.y,
      );
      _highlighterCommittedEnd = end;
      _highlighterCommittedSegments++;
    } else {
      final start = _bezierStart!;
      for (var j = 1; j <= 3; j++) {
        final t = j / 3;
        _appendCommittedCurvePoint(
          _lerp(_lerp(start, control, t), _lerp(control, end, t), t),
        );
      }
      _bezierStart = end;
    }
  }

  void _appendCommittedCurvePoint(InkPoint point) {
    final prev = _curve.last;
    final delta = point.toOffset() - prev.toOffset();
    final d = delta.distance;
    if (d < 0.5 || !d.isFinite) return;
    _curve.add(point);
    _lengths.add(_lengths.last + d);
    final dir = delta / d;
    final segIdx = _directions.length;
    _directions.add(dir);
    final Offset tangent;
    if (segIdx == 0) {
      tangent = dir;
    } else {
      final sum = _directions[segIdx - 1] + dir;
      tangent = sum.distanceSquared < 0.0001 ? dir : sum / sum.distance;
    }
    final normal =
        Offset(-tangent.dy, tangent.dx) * _inkRadius(prev, tool, baseWidth);
    _fullNormals.add(normal);
    final prevOffset = prev.toOffset();
    _interiorLeft.add(prevOffset + normal);
    _interiorRight.add(prevOffset - normal);
  }

  @override
  void paint(
    Canvas canvas, {
    required Color color,
    required double opacity,
    required bool isLightSurface,
    bool predictTip = true,
  }) {
    if (_points.isEmpty || tool == InkToolKind.eraser || baseWidth <= 0) return;
    final paint = _buildInkPaint(
      tool: tool,
      color: color,
      opacity: opacity,
      isLightSurface: isLightSurface,
    );
    if (tool == InkToolKind.highlighter) {
      _paintHighlighter(canvas, paint, predictTip);
      return;
    }
    _paintRibbon(canvas, paint, predictTip);
  }

  void _paintHighlighter(Canvas canvas, Paint paint, bool predictTip) {
    final tip = predictTip ? _predictInkTip(_points) : null;
    final first = _points.first;
    if (!_hasMoved &&
        (tip == null ||
            (tip.toOffset() - first.toOffset()).distanceSquared < 0.25)) {
      canvas.drawCircle(
        first.toOffset(),
        _inkRadius(first, tool, baseWidth),
        paint,
      );
      return;
    }
    final strokePaint = paint
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.butt
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = baseWidth;
    if (_highlighterCommittedSegments > 0) {
      canvas.drawPath(_highlighterCommittedPath!, strokePaint);
    }
    final tailStart = _highlighterCommittedEnd!;
    final tailPath = Path()..moveTo(tailStart.x, tailStart.y);
    if (tip != null) {
      final control = _points.last;
      final end = _lerp(control, tip, 0.5);
      tailPath
        ..quadraticBezierTo(control.x, control.y, end.x, end.y)
        ..lineTo(tip.x, tip.y);
    } else {
      tailPath.lineTo(_points.last.x, _points.last.y);
    }
    canvas.drawPath(tailPath, strokePaint);
  }

  void _paintRibbon(Canvas canvas, Paint paint, bool predictTip) {
    final tip = predictTip ? _predictInkTip(_points) : null;
    final first = _points.first;
    if (!_hasMoved &&
        (tip == null ||
            (tip.toOffset() - first.toOffset()).distanceSquared < 0.25)) {
      canvas.drawCircle(
        first.toOffset(),
        _inkRadius(first, tool, baseWidth),
        paint,
      );
      return;
    }
    final tailCurve = <InkPoint>[];
    final tailLengths = <double>[];
    var lastPt = _curve.last;
    var lastLen = _lengths.last;
    void appendTail(InkPoint point) {
      final d = (point.toOffset() - lastPt.toOffset()).distance;
      if (d < 0.5 || !d.isFinite) return;
      lastPt = point;
      lastLen += d;
      tailCurve.add(point);
      tailLengths.add(lastLen);
    }

    if (tip != null) {
      final start = _bezierStart!;
      final control = _points.last;
      final end = _lerp(control, tip, 0.5);
      for (var j = 1; j <= 3; j++) {
        final t = j / 3;
        appendTail(
          _lerp(_lerp(start, control, t), _lerp(control, end, t), t),
        );
      }
      appendTail(tip);
    } else {
      appendTail(_points.last);
    }
    final total = lastLen;
    if (total < 0.5) {
      canvas.drawCircle(
        first.toOffset(),
        _inkRadius(first, tool, baseWidth),
        paint,
      );
      return;
    }

    final pen = tool == InkToolKind.pen;
    final entry = pen ? math.min(28.0, total * 0.12) : total * 0.06;
    final exit = pen ? math.min(36.0, total * 0.18) : total * 0.06;
    final committedTotal = _lengths.last;
    final committedExitStart =
        committedTotal -
        (pen ? math.min(36.0, committedTotal * 0.18) : committedTotal * 0.06);

    if (paint.color.a >= 0.999) {
      if (pen) {
        if (_committedStart < 0 && committedTotal >= 28.0 / 0.12) {
          final startIdx = _findFirstIndexAtOrAfter(28.0);
          if (startIdx >= 1 && _lengths[startIdx] <= committedExitStart) {
            _committedStart = startIdx;
            _committedEnd = startIdx;
            _committedBodyPath = Path();
            _cachedEntryPath = _buildEntryPath(startIdx, 28.0, true);
          }
        }
      } else {
        if (_committedStart < 0 || entry > _lengths[_committedStart]) {
          final startIdx = _findFirstIndexAtOrAfter(
            math.max(entry * 2.0, 24.0),
          );
          if (startIdx >= 1 && _lengths[startIdx] <= committedExitStart) {
            _committedStart = startIdx;
            _committedEnd = startIdx;
            _committedBodyPath = Path();
          } else {
            _committedStart = -1;
            _committedEnd = -1;
            _committedBodyPath = null;
          }
        }
      }

      if (_committedBodyPath != null && _committedStart >= 1) {
        var nextEnd = _committedEnd;
        while (nextEnd + 1 < _fullNormals.length &&
            _lengths[nextEnd + 1] <= committedExitStart) {
          nextEnd++;
        }
        if (nextEnd > _committedEnd) {
          final body = _committedBodyPath!;
          final firstL = _interiorLeft[_committedEnd];
          body.moveTo(firstL.dx, firstL.dy);
          for (var i = _committedEnd + 1; i <= nextEnd; i++) {
            final l = _interiorLeft[i];
            body.lineTo(l.dx, l.dy);
          }
          for (var i = nextEnd; i >= _committedEnd; i--) {
            final r = _interiorRight[i];
            body.lineTo(r.dx, r.dy);
          }
          body.close();
          _committedEnd = nextEnd;
        }
        if (_committedEnd > _committedStart) {
          final fillPaint = paint..style = PaintingStyle.fill;
          final entryPath =
              _cachedEntryPath ?? _buildEntryPath(_committedStart, entry, pen);
          canvas.drawPath(entryPath, fillPaint);
          canvas.drawPath(_committedBodyPath!, fillPaint);
          canvas.drawPath(
            _buildExitPath(
              _committedEnd,
              tailCurve,
              tailLengths,
              total,
              exit,
              pen,
            ),
            fillPaint,
          );
          return;
        }
      }
    }

    canvas.drawPath(
      _buildUnifiedRibbonPath(tailCurve, tailLengths, total, entry, exit, pen),
      paint..style = PaintingStyle.fill,
    );
  }

  int _findFirstIndexAtOrAfter(double targetLength) {
    final limit = _fullNormals.length;
    for (var i = 1; i < limit; i++) {
      if (_lengths[i] >= targetLength) return i;
    }
    return -1;
  }

  Path _buildEntryPath(int endIdx, double entry, bool pen) {
    final leftPts = <Offset>[], rightPts = <Offset>[];
    final stops = [entry / 3, entry * 2 / 3, entry];
    var stop = 0;
    for (var i = 0; i < endIdx; i++) {
      final a = _curve[i];
      final b = _curve[i + 1];
      final lenA = _lengths[i];
      final lenB = _lengths[i + 1];
      final scale = lenA < entry
          ? 1 - (pen ? 0.62 : 0.22) * _easeTaper(1 - lenA / entry)
          : 1.0;
      final normal = _fullNormals[i] * scale;
      final aOffset = a.toOffset();
      leftPts.add(aOffset + normal);
      rightPts.add(aOffset - normal);
      final span = lenB - lenA;
      final direction = _directions[i];
      while (stop < stops.length && stops[stop] <= lenB) {
        final d = stops[stop++];
        if (d > lenA && d < lenB) {
          final pt = _lerp(a, b, (d - lenA) / span);
          final stopScale = d < entry
              ? 1 - (pen ? 0.62 : 0.22) * _easeTaper(1 - d / entry)
              : 1.0;
          final stopNormal =
              Offset(-direction.dy, direction.dx) *
              (_inkRadius(pt, tool, baseWidth) * stopScale);
          final ptOffset = pt.toOffset();
          leftPts.add(ptOffset + stopNormal);
          rightPts.add(ptOffset - stopNormal);
        }
      }
    }
    leftPts.add(_interiorLeft[endIdx]);
    rightPts.add(_interiorRight[endIdx]);
    final path = Path()..addPolygon(leftPts, false);
    for (var i = rightPts.length - 1; i >= 0; i--) {
      path.lineTo(rightPts[i].dx, rightPts[i].dy);
    }
    final r = (leftPts.first - rightPts.first).distance / 2;
    path.arcToPoint(leftPts.first, radius: Radius.circular(r), clockwise: false);
    return path..close();
  }

  Path _buildExitPath(
    int startIdx,
    List<InkPoint> tailCurve,
    List<double> tailLengths,
    double total,
    double exit,
    bool pen,
  ) {
    final leftPts = <Offset>[], rightPts = <Offset>[];
    final stops = [total - exit, total - exit * 2 / 3, total - exit / 3];
    var stop = 0;
    final committedLen = _curve.length;
    final totalCount = committedLen + tailCurve.length;
    InkPoint ptAt(int idx) =>
        idx < committedLen ? _curve[idx] : tailCurve[idx - committedLen];
    double lenAt(int idx) =>
        idx < committedLen ? _lengths[idx] : tailLengths[idx - committedLen];
    Offset? previous = startIdx > 0 ? _directions[startIdx - 1] : null;
    for (var i = startIdx; i < totalCount - 1; i++) {
      final a = ptAt(i);
      final b = ptAt(i + 1);
      final lenA = lenAt(i);
      final lenB = lenAt(i + 1);
      final span = lenB - lenA;
      final direction = i < _directions.length
          ? _directions[i]
          : (b.toOffset() - a.toOffset()) / span;
      final scale = 1 - (pen ? 0.82 : 0.22) * _easeTaper(1 - (total - lenA) / exit);
      final Offset normal;
      if (i < _fullNormals.length) {
        normal = _fullNormals[i] * scale;
      } else {
        final sum = (previous ?? direction) + direction;
        final tangent =
            sum.distanceSquared < 0.0001 ? direction : sum / sum.distance;
        normal =
            Offset(-tangent.dy, tangent.dx) *
            (_inkRadius(a, tool, baseWidth) * scale);
      }
      final aOffset = a.toOffset();
      leftPts.add(aOffset + normal);
      rightPts.add(aOffset - normal);
      while (stop < stops.length && stops[stop] <= lenB) {
        final d = stops[stop++];
        if (d > lenA && d < lenB) {
          final pt = _lerp(a, b, (d - lenA) / span);
          final stopScale =
              1 - (pen ? 0.82 : 0.22) * _easeTaper(1 - (total - d) / exit);
          final stopNormal =
              Offset(-direction.dy, direction.dx) *
              (_inkRadius(pt, tool, baseWidth) * stopScale);
          final ptOffset = pt.toOffset();
          leftPts.add(ptOffset + stopNormal);
          rightPts.add(ptOffset - stopNormal);
        }
      }
      previous = direction;
    }
    final lastPt = ptAt(totalCount - 1);
    final endScale = 1 - (pen ? 0.82 : 0.22) * _easeTaper(1.0);
    final endDir = previous!;
    final endNormal =
        Offset(-endDir.dy, endDir.dx) *
        (_inkRadius(lastPt, tool, baseWidth) * endScale);
    final lastOffset = lastPt.toOffset();
    leftPts.add(lastOffset + endNormal);
    rightPts.add(lastOffset - endNormal);

    final path = Path()..addPolygon(leftPts, false);
    final r = (rightPts.last - leftPts.last).distance / 2;
    path.arcToPoint(rightPts.last, radius: Radius.circular(r), clockwise: false);
    for (var i = rightPts.length - 2; i >= 0; i--) {
      path.lineTo(rightPts[i].dx, rightPts[i].dy);
    }
    return path..close();
  }

  Path _buildUnifiedRibbonPath(
    List<InkPoint> tailCurve,
    List<double> tailLengths,
    double total,
    double entry,
    double exit,
    bool pen,
  ) {
    final leftPts = <Offset>[], rightPts = <Offset>[];
    final stops = [
      entry / 3,
      entry * 2 / 3,
      entry,
      total - exit,
      total - exit * 2 / 3,
      total - exit / 3,
    ];
    var stop = 0;
    final committedLen = _curve.length;
    final totalCount = committedLen + tailCurve.length;
    InkPoint ptAt(int idx) =>
        idx < committedLen ? _curve[idx] : tailCurve[idx - committedLen];
    double lenAt(int idx) =>
        idx < committedLen ? _lengths[idx] : tailLengths[idx - committedLen];

    void addInterpolatedOutline(InkPoint point, double d, Offset tangent) {
      final scale = d < entry
          ? 1 - (pen ? 0.62 : 0.22) * _easeTaper(1 - d / entry)
          : 1 - (pen ? 0.82 : 0.22) * _easeTaper(1 - (total - d) / exit);
      final normal =
          Offset(-tangent.dy, tangent.dx) *
          (_inkRadius(point, tool, baseWidth) * scale);
      final offset = point.toOffset();
      leftPts.add(offset + normal);
      rightPts.add(offset - normal);
    }

    Offset? previous;
    for (var i = 0; i < totalCount - 1; i++) {
      final a = ptAt(i);
      final b = ptAt(i + 1);
      final lenA = lenAt(i);
      final lenB = lenAt(i + 1);
      final span = lenB - lenA;
      final direction = i < _directions.length
          ? _directions[i]
          : (b.toOffset() - a.toOffset()) / span;
      if (i < _fullNormals.length) {
        final scale = lenA < entry
            ? 1 - (pen ? 0.62 : 0.22) * _easeTaper(1 - lenA / entry)
            : 1 - (pen ? 0.82 : 0.22) * _easeTaper(1 - (total - lenA) / exit);
        final normal = _fullNormals[i] * scale;
        final offset = a.toOffset();
        leftPts.add(offset + normal);
        rightPts.add(offset - normal);
      } else {
        final sum = (previous ?? direction) + direction;
        addInterpolatedOutline(
          a,
          lenA,
          sum.distanceSquared < 0.0001 ? direction : sum / sum.distance,
        );
      }
      while (stop < stops.length && stops[stop] <= lenB) {
        final d = stops[stop++];
        if (d > lenA && d < lenB) {
          addInterpolatedOutline(_lerp(a, b, (d - lenA) / span), d, direction);
        }
      }
      previous = direction;
    }
    addInterpolatedOutline(ptAt(totalCount - 1), total, previous!);

    final path = Path()..addPolygon(leftPts, false);
    void cap(Offset from, Offset to) {
      final r = (to - from).distance / 2;
      path.arcToPoint(to, radius: Radius.circular(r), clockwise: false);
    }

    cap(leftPts.last, rightPts.last);
    for (var i = rightPts.length - 2; i >= 0; i--) {
      path.lineTo(rightPts[i].dx, rightPts[i].dy);
    }
    cap(rightPts.first, leftPts.first);
    return path..close();
  }
}

final _savedStrokeGeometryCache = Expando<CachedInkStrokeGeometry>();

CachedInkStrokeGeometry? _cachedSavedGeometry(MindInkStroke s) {
  if (s.points.isEmpty || s.tool == InkToolKind.eraser || s.strokeWidth <= 0) {
    return null;
  }
  final cached = _savedStrokeGeometryCache[s];
  if (cached != null) return cached;
  final built = buildInkStrokeGeometry(
    points: s.points,
    tool: s.tool,
    baseWidth: s.strokeWidth,
  );
  if (built != null) {
    _savedStrokeGeometryCache[s] = built;
  }
  return built;
}

void _paintCachedSaved(
  Canvas canvas,
  MindInkStroke s,
  CachedInkStrokeGeometry geometry,
  bool dark,
) {
  final paint = _buildInkPaint(
    tool: s.tool,
    color: StylusController.resolveDisplayColor(
      s.colorHex,
      isDark: dark,
      tool: s.tool,
    ),
    opacity: s.opacity,
    isLightSurface: !dark,
  );
  _drawInkGeometry(canvas, geometry, paint);
}

class MindInkLayerPainter extends CustomPainter {
  const MindInkLayerPainter({
    required this.strokes,
    required this.layout,
    required this.worldOrigin,
    required this.rootNodeId,
    required this.isDark,
    required this.visible,
  });
  final List<MindInkStroke> strokes;
  final LayoutResult layout;
  final Offset worldOrigin;
  final String rootNodeId;
  final bool isDark, visible;
  @override
  void paint(Canvas canvas, Size size) {
    if (!visible || strokes.isEmpty) return;
    final clipBounds = canvas.getLocalClipBounds();
    final root = layout.nodeRects[rootNodeId]?.center ?? Offset.zero;
    for (final s in strokes) {
      if (s.scope == InkStrokeScope.pdfPage) continue;
      final origin = s.scope == InkStrokeScope.canvas
          ? root
          : layout.nodeRects[s.anchorNodeId]?.topLeft;
      if (origin == null) continue;
      final geometry = _cachedSavedGeometry(s);
      if (geometry == null) continue;
      final offset = origin - worldOrigin;
      if (!geometry.bounds.shift(offset).overlaps(clipBounds)) continue;
      canvas.save();
      canvas.translate(offset.dx, offset.dy);
      _paintCachedSaved(canvas, s, geometry, isDark);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(MindInkLayerPainter old) =>
      visible != old.visible ||
      visible &&
          (strokes != old.strokes ||
              layout.nodeRects != old.layout.nodeRects ||
              rootNodeId != old.rootNodeId ||
              worldOrigin != old.worldOrigin ||
              isDark != old.isDark);
}

Paint _line(Color color, [double width = 1.5]) => Paint()
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round
  ..color = color;
void _dashed(Canvas canvas, Path path, Paint paint, [double dash = 5]) {
  final segments = Path();
  for (final metric in path.computeMetrics()) {
    for (double d = 0; d < metric.length; d += dash * 1.8) {
      segments.addPath(metric.extractPath(d, d + dash), Offset.zero);
    }
  }
  canvas.drawPath(segments, paint);
}

class ActiveStylusOverlayPainter extends CustomPainter {
  const ActiveStylusOverlayPainter({
    required this.overlay,
    required this.isDark,
    required this.accentColor,
    required this.cameraPan,
    required this.cameraScale,
    required this.rootCenterWorld,
    required this.nodeRects,
  });
  final ActiveStylusOverlay overlay;
  final bool isDark;
  final Color accentColor;
  final Offset cameraPan, rootCenterWorld;
  final double cameraScale;
  final Map<String, Rect> nodeRects;
  @override
  void paint(Canvas canvas, Size size) {
    final stroke = overlay.activeStroke;
    if (stroke != null && stroke.scope != InkStrokeScope.pdfPage) {
      final anchor = stroke.scope == InkStrokeScope.canvas
          ? rootCenterWorld
          : nodeRects[stroke.anchorNodeId]?.topLeft;
      if (anchor != null) {
        final start = cameraPan + anchor * cameraScale;
        canvas.save();
        canvas.translate(start.dx, start.dy);
        canvas.scale(cameraScale);
        if (stroke.tessellator case final tessellator?) {
          tessellator.paint(
            canvas,
            color: stroke.color,
            opacity: stroke.opacity,
            isLightSurface: !isDark,
            predictTip: true,
          );
        } else {
          paintInkStrokePolyline(
            canvas,
            points: stroke.points,
            tool: stroke.tool,
            color: stroke.color,
            baseWidth: stroke.strokeWidth,
            opacity: stroke.opacity,
            predictTip: true,
            isLightSurface: !isDark,
          );
        }
        canvas.restore();
      }
    }
    final lasso = overlay.lassoPoints;
    if (lasso != null && lasso.length >= 2) {
      final path = Path()..addPolygon(lasso, true);
      canvas.drawPath(
        path,
        Paint()..color = accentColor.withValues(alpha: 0.1),
      );
      _dashed(canvas, path, _line(accentColor));
    }
    if (overlay.branchPull case final pull?) _pull(canvas, size, pull);
    if (overlay.relationshipPull case final link?) _pull(canvas, size, link);
    final trail = overlay.eraserPath;
    if (trail != null && trail.length >= 2) {
      canvas.drawPath(
        Path()..addPolygon(trail, false),
        _line(accentColor.withValues(alpha: 0.32), 2),
      );
    }
    if (overlay.hover case final h?) {
      final p = h.viewportPos, r = math.max(h.radius, 3.0);
      if (h.isEraser || h.inkTool == InkToolKind.eraser) {
        _dashed(
          canvas,
          Path()..addOval(Rect.fromCircle(center: p, radius: r)),
          _line(const Color(0xffb76b70)),
          3,
        );
      } else if (h.inkTool == InkToolKind.highlighter) {
        canvas.drawOval(
          Rect.fromCenter(center: p, width: r * 2, height: r),
          _line(h.color),
        );
      } else if (h.inkTool == null) {
        final paint = _line(accentColor, 1.2);
        canvas.drawCircle(p, 5, paint);
        for (final d in const [Offset(1, 0), Offset(0, 1)]) {
          canvas.drawLine(p - d * 8, p + d * 8, paint);
        }
      } else {
        canvas.drawCircle(p, r, _line(h.color, 1.25));
      }
    }
  }

  void _pull(Canvas canvas, Size size, ActiveBranchPullPreview pull) {
    final a = pull.startViewport, b = pull.endViewport, c = pull.accentColor;
    final bend = Offset((b.dx - a.dx) * 0.48, 0);
    final control = b - bend;
    final path = Path()
      ..moveTo(a.dx, a.dy)
      ..cubicTo(a.dx + bend.dx, a.dy, control.dx, control.dy, b.dx, b.dy);
    if (pull is ActiveRelationshipPullPreview) {
      _dashed(
        canvas,
        path,
        _line(c, pull.hoverTargetNodeId == null ? 1.5 : 2.5),
      );
      final delta = bend.distance < 1 ? b - a : bend;
      final angle = math.atan2(delta.dy, delta.dx);
      for (final t in [-0.52, 0.52]) {
        canvas.drawLine(b, b - Offset.fromDirection(angle + t, 9), _line(c, 2));
      }
      return;
    }
    canvas.drawPath(path, _line(c, 2));
    canvas.drawCircle(b, 4, Paint()..color = c);
    final label = TextPainter(
      text: TextSpan(
        text: '松手新建子节点',
        style: TextStyle(
          fontSize: 12,
          color: isDark ? const Color(0xfff3f4f6) : const Color(0xff1f2937),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final w = label.width + 16, h = label.height + 8;
    final rect = Rect.fromLTWH(
      (b.dx + 8).clamp(0.0, math.max(0.0, size.width - w)),
      (b.dy - h - 8).clamp(0.0, math.max(0.0, size.height - h)),
      w,
      h,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(8)),
      Paint()
        ..color = isDark ? const Color(0xff303136) : const Color(0xfffafafa),
    );
    label.paint(canvas, rect.topLeft + const Offset(8, 4));
    label.dispose();
  }

  @override
  bool shouldRepaint(ActiveStylusOverlayPainter old) =>
      overlay != old.overlay ||
      isDark != old.isDark ||
      accentColor != old.accentColor ||
      cameraPan != old.cameraPan ||
      cameraScale != old.cameraScale ||
      rootCenterWorld != old.rootCenterWorld ||
      nodeRects != old.nodeRects;
}

class PdfPageInkOverlay extends StatefulWidget {
  const PdfPageInkOverlay({
    super.key,
    required this.nodeId,
    required this.pageIndex,
    required this.strokes,
    this.imageNaturalSize,
    this.imageBytes,
    this.stylusController,
    this.isDark = false,
    this.onFlipPage,
    this.onAddStroke,
    this.onEraseStrokes,
    this.onTapFallback,
  });
  final String nodeId;
  final int pageIndex;
  final List<MindInkStroke> strokes;
  final Size? imageNaturalSize;
  final Uint8List? imageBytes;
  final StylusController? stylusController;
  final bool isDark;
  final ValueChanged<int>? onFlipPage;
  final ValueChanged<MindInkStroke>? onAddStroke;
  final ValueChanged<List<String>>? onEraseStrokes;
  final VoidCallback? onTapFallback;

  static Rect computeContainedImageRect(Size boxSize, Size? imageSize) {
    final box = Offset.zero & boxSize;
    if (imageSize == null ||
        imageSize.isEmpty ||
        !imageSize.isFinite ||
        boxSize.isEmpty) {
      return box;
    }
    return Alignment.center.inscribe(
      applyBoxFit(BoxFit.contain, imageSize, boxSize).destination,
      box,
    );
  }

  @override
  State<PdfPageInkOverlay> createState() => _PdfPageInkOverlayState();
}

class _PdfPageInkOverlayState extends State<PdfPageInkOverlay> {
  static int _seq = 0;
  final _preview = ValueNotifier<List<InkPoint>>(const []);
  final _smoother = InkInputSmoother();
  final _points = <InkPoint>[];
  final _hits = <String>{};
  final _paths = Map<MindInkStroke, List<Offset>>.identity();
  final _pdfGeometryCache = _PdfStrokeGeometryCache();
  IncrementalInkStrokeTessellator? _liveTessellator;
  Timer? _palmGuard;
  Size? _decoded;
  int? _pointer;
  bool _pen = false, _navigating = false;
  Offset _start = Offset.zero;
  double _travel = 0;
  Rect _rect = Rect.zero;
  InkToolKind _tool = InkToolKind.pen;
  String _hex = '#2563EB';
  double _width = 3, _opacity = 1;
  StylusController? get _controller => widget.stylusController;
  Iterable<MindInkStroke> get _strokes => widget.strokes.where(
    (s) =>
        s.scope == InkStrokeScope.pdfPage &&
        s.pageIndex == widget.pageIndex &&
        s.anchorNodeId == widget.nodeId,
  );
  @override
  void initState() {
    super.initState();
    _probe();
  }

  @override
  void didUpdateWidget(PdfPageInkOverlay old) {
    super.didUpdateWidget(old);
    final imageChanged =
        old.imageBytes != widget.imageBytes ||
        old.imageNaturalSize != widget.imageNaturalSize;
    if (imageChanged ||
        old.pageIndex != widget.pageIndex ||
        old.nodeId != widget.nodeId ||
        old.stylusController != _controller) {
      _resetDuringBuild(old.stylusController);
    }
    if (imageChanged) _probe();
  }

  Future<void> _probe() async {
    _decoded = null;
    final bytes = widget.imageBytes;
    if (widget.imageNaturalSize != null || bytes == null || bytes.isEmpty) {
      return;
    }
    try {
      final image = await decodeImageFromList(bytes);
      final natural = Size(image.width.toDouble(), image.height.toDouble());
      image.dispose();
      if (mounted &&
          widget.imageBytes == bytes &&
          widget.imageNaturalSize == null) {
        _resetDuringBuild(_controller);
        setState(() => _decoded = natural);
      }
    } catch (_) {
      /* 无法探测时保留容器比例。 */
    }
  }

  void _resetDuringBuild(StylusController? owner) {
    if (_pointer == null) return;
    final drawing = !_navigating;
    _clear();
    if (drawing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        owner?.setActivelyDrawing(false);
      });
    }
  }

  @override
  void dispose() {
    _resetDuringBuild(_controller);
    _palmGuard?.cancel();
    _pdfGeometryCache.clear();
    _preview.dispose();
    super.dispose();
  }

  void _clear() {
    if (_pen) {
      _palmGuard?.cancel();
      _palmGuard = Timer(const Duration(milliseconds: 220), () {
        _palmGuard = null;
      });
    }
    _pointer = null;
    _pen = false;
    _navigating = false;
    _points.clear();
    _paths.clear();
    _hits.clear();
    _liveTessellator = null;
    _preview.value = const [];
  }

  void _finish() {
    final drawing = !_navigating;
    _clear();
    if (drawing) _controller?.setActivelyDrawing(false);
  }

  bool _eraser(PointerEvent e) =>
      e.kind == PointerDeviceKind.invertedStylus ||
      e.buttons & (kPrimaryStylusButton | kSecondaryStylusButton) != 0;
  void _down(PointerDownEvent e, Rect rect) {
    final pen =
        e.kind == PointerDeviceKind.stylus ||
        e.kind == PointerDeviceKind.invertedStylus;
    final touch = e.kind == PointerDeviceKind.touch;
    final c = _controller;
    if (touch && (_pen || c?.isActivelyDrawing == true || _palmGuard != null)) {
      return;
    }
    if (_pointer != null) {
      if (!pen || _pen) return;
      _finish();
    }
    final finger =
        touch &&
        c?.mode == StylusInteractionMode.ink &&
        c?.stylusOnlyDrawing == false;
    final mouse =
        c?.mode == StylusInteractionMode.ink &&
        e.kind == PointerDeviceKind.mouse &&
        e.buttons == kPrimaryMouseButton;
    if (e.kind == PointerDeviceKind.mouse && e.buttons != kPrimaryMouseButton) {
      return;
    }
    _navigating = !pen && !finger && !mouse;
    _pen = pen;
    _pointer = e.pointer;
    _start = e.localPosition;
    _travel = 0;
    if (_navigating) return;
    _smoother.reset();
    _rect = rect;
    _tool = _eraser(e) ? InkToolKind.eraser : c?.activeTool ?? InkToolKind.pen;
    _hex = c?.activeStrokeColorHex ?? '#2563EB';
    _width = c?.activeStrokeWidth ?? 3;
    _opacity = c?.activeStrokeOpacity ?? 1;
    _liveTessellator = _tool == InkToolKind.eraser
        ? null
        : IncrementalInkStrokeTessellator(
            tool: _tool,
            baseWidth: effectivePdfStrokeWidth(_width, rect.width),
          );
    c?.setActivelyDrawing(true);
    _sample(e);
  }

  void _sample(PointerEvent e) {
    if (e.pointer != _pointer) return;
    final pos = e.localPosition;
    if (_navigating) {
      _travel = math.max(_travel, (pos - _start).distance);
      return;
    }
    if (_pen && _eraser(e) && _tool != InkToolKind.eraser) {
      _points.clear();
      _liveTessellator = null;
      _tool = InkToolKind.eraser;
    }
    if (_rect.isEmpty) return;
    if (_points.isEmpty && !_rect.contains(pos)) return;
    final at = Offset(
      pos.dx.clamp(_rect.left, _rect.right),
      pos.dy.clamp(_rect.top, _rect.bottom),
    );
    final prev = _points.lastOrNull?.toOffset();
    if (prev == at) return;
    // 抬笔回到实际终点，不采纳离屏时归零的硬件压感。
    final point = e is PointerUpEvent || _tool == InkToolKind.eraser
        ? InkPoint(at.dx, at.dy, p: _points.lastOrNull?.p ?? 0.5)
        : _smoother.sampleFromEvent(e, at);
    _points.add(point);
    if (_tool == InkToolKind.eraser) {
      _collect(prev ?? at, at);
    } else {
      _liveTessellator?.addPoint(point);
    }
    // 只换只读视图，避免每次采样复制整条轨迹。
    _preview.value = UnmodifiableListView(_points);
  }

  void _collect(Offset from, Offset to) {
    if (_controller?.inkVisible == false) return;
    final steps = math.max(1, ((to - from).distance / 6).ceil());
    for (final s in _strokes) {
      if (_hits.contains(s.id)) continue;
      final path = _paths.putIfAbsent(
        s,
        () => [for (final p in s.points) _pixel(p, _rect).toOffset()],
      );
      for (int i = 0; i <= steps; i++) {
        if (MindInkStroke.hitTestPolyline(
          path,
          Offset.lerp(from, to, i / steps)!,
          8 + effectivePdfStrokeWidth(s.strokeWidth, _rect.width) / 2,
        )) {
          _hits.add(s.id);
          break;
        }
      }
    }
  }

  void _up(PointerUpEvent e) {
    if (e.pointer != _pointer) return;
    _sample(e);
    try {
      if (_navigating) {
        final d = e.localPosition - _start;
        final delta = d.dx.abs() > d.dy.abs() ? d.dx : d.dy;
        if (e.kind == PointerDeviceKind.touch && delta.abs() > 36) {
          widget.onFlipPage?.call(delta < 0 ? 1 : -1);
        } else if (_travel < 10) {
          widget.onTapFallback?.call();
        }
        return;
      }
      if (_points.isEmpty) return;
      if ((_tool == InkToolKind.pen || _tool == InkToolKind.ballpoint) &&
          (_controller?.scribbleEraseEnabled ?? true) &&
          widget.onEraseStrokes != null) {
        final path = [for (final p in _points) p.toOffset()];
        if (MindInkStroke.isScribbleEraseGesture(path)) {
          for (int i = 1; i < path.length; i++) {
            _collect(path[i - 1], path[i]);
          }
        }
      }
      if (_hits.isNotEmpty) {
        widget.onEraseStrokes?.call(_hits.toList());
        return;
      }
      if (_tool == InkToolKind.eraser) return;
      var normalized = MindInkStroke.simplifyRdp([
        for (final p in _points)
          InkPoint(
            ((p.x - _rect.left) / _rect.width).clamp(0, 1),
            ((p.y - _rect.top) / _rect.height).clamp(0, 1),
            p: p.p,
          ),
      ], epsilon: 0.0025);
      if (_tool == InkToolKind.highlighter) {
        normalized = MindInkStroke.straightenHighlighterIfHorizontal(
          normalized,
        );
      }
      final now = DateTime.now();
      widget.onAddStroke?.call(
        MindInkStroke(
          id: 'ink_pdf_${now.microsecondsSinceEpoch}_${_seq++}',
          scope: InkStrokeScope.pdfPage,
          anchorNodeId: widget.nodeId,
          pageIndex: widget.pageIndex,
          tool: _tool,
          colorHex: _hex,
          strokeWidth: _width,
          opacity: _opacity,
          points: normalized,
          createdAt: now,
        ),
      );
    } finally {
      _finish();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_controller]),
    builder: (context, _) => LayoutBuilder(
      builder: (context, constraints) {
        final rect = PdfPageInkOverlay.computeContainedImageRect(
          constraints.biggest,
          widget.imageNaturalSize ?? _decoded,
        );
        final pageStrokes = _strokes.toList();
        _pdfGeometryCache.sync(rect, pageStrokes);
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) => _down(e, rect),
          onPointerMove: _sample,
          onPointerUp: _up,
          onPointerCancel: (e) {
            if (e.pointer == _pointer) _finish();
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_controller?.inkVisible != false) ...[
                RepaintBoundary(
                  child: CustomPaint(
                    painter: _PagePainter(rect, pageStrokes, _pdfGeometryCache),
                  ),
                ),
                RepaintBoundary(
                  child: ValueListenableBuilder<List<InkPoint>>(
                    valueListenable: _preview,
                    builder: (context, points, _) => CustomPaint(
                      painter: _PreviewPainter(
                        rect,
                        points,
                        _tool,
                        StylusController.resolveDisplayColor(
                          _hex,
                          isDark: false,
                          tool: _tool,
                        ),
                        _width,
                        _opacity,
                        _liveTessellator,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    ),
  );
}

InkPoint _pixel(InkPoint p, Rect r) =>
    InkPoint(r.left + p.x * r.width, r.top + p.y * r.height, p: p.p);

class _PdfStrokeGeometryCache {
  Rect _rect = Rect.zero;
  final _entries = Map<MindInkStroke, CachedInkStrokeGeometry?>.identity();

  void sync(Rect rect, List<MindInkStroke> strokes) {
    if (_rect != rect) {
      _rect = rect;
      _entries.clear();
      return;
    }
    if (_entries.isEmpty) return;
    final active = Set<MindInkStroke>.identity()..addAll(strokes);
    _entries.removeWhere((stroke, _) => !active.contains(stroke));
  }

  CachedInkStrokeGeometry? resolve(MindInkStroke stroke, Rect rect) {
    if (_rect != rect) {
      _rect = rect;
      _entries.clear();
    }
    if (_entries.containsKey(stroke)) return _entries[stroke];
    final pixelPoints = [for (final p in stroke.points) _pixel(p, rect)];
    final geometry = buildInkStrokeGeometry(
      points: pixelPoints,
      tool: stroke.tool,
      baseWidth: effectivePdfStrokeWidth(stroke.strokeWidth, rect.width),
    );
    _entries[stroke] = geometry;
    return geometry;
  }

  void clear() {
    _rect = Rect.zero;
    _entries.clear();
  }
}

class _PagePainter extends CustomPainter {
  const _PagePainter(this.rect, this.strokes, this.cache);
  final Rect rect;
  final List<MindInkStroke> strokes;
  final _PdfStrokeGeometryCache cache;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(rect);
    for (final s in strokes) {
      final geometry = cache.resolve(s, rect);
      if (geometry == null) continue;
      _paintCachedSaved(canvas, s, geometry, false);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PagePainter old) =>
      rect != old.rect || !listEquals(strokes, old.strokes);
}

class _PreviewPainter extends CustomPainter {
  const _PreviewPainter(
    this.rect,
    this.points,
    this.tool,
    this.color,
    this.width,
    this.opacity,
    this.tessellator,
  );
  final Rect rect;
  final List<InkPoint> points;
  final InkToolKind tool;
  final Color color;
  final double width, opacity;
  final IncrementalInkStrokeTessellator? tessellator;
  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    canvas.save();
    canvas.clipRect(rect);
    if (tool == InkToolKind.eraser) {
      canvas.drawCircle(
        points.last.toOffset(),
        8,
        _line(const Color(0xffb76b70)),
      );
    } else {
      final effectiveWidth = effectivePdfStrokeWidth(width, rect.width);
      final live = tessellator;
      if (live != null &&
          live.tool == tool &&
          live.baseWidth == effectiveWidth &&
          !live.isEmpty) {
        live.paint(
          canvas,
          color: color,
          opacity: opacity,
          isLightSurface: true,
          predictTip: true,
        );
      } else {
        paintInkStrokePolyline(
          canvas,
          points: points,
          tool: tool,
          color: color,
          baseWidth: effectiveWidth,
          isLightSurface: true,
          predictTip: true,
          opacity: opacity,
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PreviewPainter old) =>
      points != old.points ||
      rect != old.rect ||
      color != old.color ||
      width != old.width ||
      opacity != old.opacity ||
      tool != old.tool;
}
