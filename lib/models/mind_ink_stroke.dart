import 'dart:math' as math;
import 'dart:ui';

const _inkUnset = Object();

double? _finite(dynamic value) =>
    value is num && value.isFinite ? value.toDouble() : null;

class InkPoint {
  const InkPoint(this.x, this.y, {this.p = 0.5});

  final double x;
  final double y;
  final double p;

  Offset toOffset() => Offset(x, y);

  InkPoint copyWith({double? x, double? y, double? p}) =>
      InkPoint(x ?? this.x, y ?? this.y, p: p ?? this.p);

  List<double> toJson() => [
    (x * 1000).roundToDouble() / 1000,
    (y * 1000).roundToDouble() / 1000,
    (p.clamp(0.0, 1.0) * 100).roundToDouble() / 100,
  ];

  static InkPoint? _parse(dynamic json) {
    final (x, y, p) = switch (json) {
      [final x, final y] => (x, y, null),
      [final x, final y, final p] => (x, y, p),
      {'x': final x, 'y': final y} => (x, y, json['p']),
      _ => (null, null, null),
    };
    final dx = _finite(x);
    final dy = _finite(y);
    if (dx == null || dy == null) return null;
    return InkPoint(dx, dy, p: (_finite(p) ?? 0.5).clamp(0.0, 1.0));
  }

  factory InkPoint.fromJson(dynamic json) =>
      _parse(json) ?? const InkPoint(0, 0);

  @override
  bool operator ==(Object other) =>
      other is InkPoint && x == other.x && y == other.y && p == other.p;

  @override
  int get hashCode => Object.hash(x, y, p);

  @override
  String toString() => 'InkPoint($x, $y, p: $p)';
}

enum InkToolKind { ballpoint, pen, highlighter, eraser }

enum InkStrokeScope { canvas, node, pdfPage }

class MindInkStroke {
  MindInkStroke({
    required this.id,
    this.scope = InkStrokeScope.canvas,
    this.anchorNodeId,
    this.pageIndex,
    this.tool = InkToolKind.pen,
    required this.colorHex,
    required this.strokeWidth,
    this.opacity = 1.0,
    required List<InkPoint> points,
    this.createdAt,
  }) : points = List<InkPoint>.unmodifiable(points);

  final String id;
  final InkStrokeScope scope;
  final String? anchorNodeId;

  /// PDF 页码从 1 开始。
  final int? pageIndex;
  final InkToolKind tool;
  final String colorHex;
  final double strokeWidth;
  final double opacity;
  final List<InkPoint> points;
  final DateTime? createdAt;

  MindInkStroke copyWith({
    String? id,
    InkStrokeScope? scope,
    Object? anchorNodeId = _inkUnset,
    Object? pageIndex = _inkUnset,
    InkToolKind? tool,
    String? colorHex,
    double? strokeWidth,
    double? opacity,
    List<InkPoint>? points,
    Object? createdAt = _inkUnset,
  }) => MindInkStroke(
    id: id ?? this.id,
    scope: scope ?? this.scope,
    anchorNodeId: identical(anchorNodeId, _inkUnset)
        ? this.anchorNodeId
        : anchorNodeId as String?,
    pageIndex: identical(pageIndex, _inkUnset)
        ? this.pageIndex
        : pageIndex as int?,
    tool: tool ?? this.tool,
    colorHex: colorHex ?? this.colorHex,
    strokeWidth: strokeWidth ?? this.strokeWidth,
    opacity: opacity ?? this.opacity,
    points: points ?? this.points,
    createdAt: identical(createdAt, _inkUnset)
        ? this.createdAt
        : createdAt as DateTime?,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'scope': scope.name,
    if (anchorNodeId != null) 'anchorNodeId': anchorNodeId,
    if (pageIndex != null) 'pageIndex': pageIndex,
    'tool': tool.name,
    'colorHex': colorHex,
    'strokeWidth': strokeWidth,
    'opacity': opacity,
    'points': points.map((point) => point.toJson()).toList(),
    if (createdAt != null) 'createdAt': createdAt!.toUtc().toIso8601String(),
  };

  factory MindInkStroke.fromJson(Map<String, dynamic> json) {
    final raw = json['points'];
    final page = _finite(json['pageIndex']);
    return MindInkStroke(
      id: json['id'] is String ? json['id'] : '',
      scope: InkStrokeScope.values.firstWhere(
        (s) => s.name == json['scope'],
        orElse: () => InkStrokeScope.canvas,
      ),
      anchorNodeId: json['anchorNodeId'] is String
          ? json['anchorNodeId']
          : null,
      pageIndex: page != null && page >= 1 && page == page.toInt()
          ? page.toInt()
          : null,
      tool: InkToolKind.values.firstWhere(
        (t) => t.name == json['tool'],
        orElse: () => InkToolKind.pen,
      ),
      colorHex: json['colorHex'] is String ? json['colorHex'] : '#000000',
      strokeWidth: (_finite(json['strokeWidth']) ?? 2.0).clamp(0.01, 256.0),
      opacity: (_finite(json['opacity']) ?? 1.0).clamp(0.0, 1.0),
      points: raw is List
          ? raw.map(InkPoint._parse).whereType<InkPoint>().toList()
          : const [],
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '')
          ?.toUtc(),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! MindInkStroke ||
        id != other.id ||
        scope != other.scope ||
        anchorNodeId != other.anchorNodeId ||
        pageIndex != other.pageIndex ||
        tool != other.tool ||
        colorHex != other.colorHex ||
        strokeWidth != other.strokeWidth ||
        opacity != other.opacity ||
        createdAt?.toUtc() != other.createdAt?.toUtc() ||
        points.length != other.points.length) {
      return false;
    }
    for (var i = 0; i < points.length; i++) {
      if (points[i] != other.points[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    id,
    scope,
    anchorNodeId,
    pageIndex,
    tool,
    colorHex,
    strokeWidth,
    opacity,
    createdAt?.toUtc(),
    Object.hashAll(points),
  );

  static double _segmentDistanceSquared(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final ap = p - a;
    if (ab.distanceSquared == 0) return ap.distanceSquared;
    final t = ((ap.dx * ab.dx + ap.dy * ab.dy) / ab.distanceSquared).clamp(
      0.0,
      1.0,
    );
    return (ap - ab * t).distanceSquared;
  }

  static List<InkPoint> simplifyRdp(
    List<InkPoint> raw, {
    double epsilon = 1.2,
  }) {
    if (raw.length <= 2 || epsilon <= 0) return List.unmodifiable(raw);
    final last = raw.length - 1;
    final keep = List<bool>.filled(raw.length, false);
    keep[0] = keep[last] = true;
    final stack = [(0, last)];
    while (stack.isNotEmpty) {
      final (start, end) = stack.removeLast();
      final a = raw[start].toOffset();
      final b = raw[end].toOffset();
      var maxDistance = epsilon * epsilon;
      var split = -1;
      for (var i = start + 1; i < end; i++) {
        final d = _segmentDistanceSquared(raw[i].toOffset(), a, b);
        if (d > maxDistance) {
          split = i;
          maxDistance = d;
        }
      }
      if (split < 0) continue;
      keep[split] = true;
      if (split > start + 1) stack.add((start, split));
      if (end > split + 1) stack.add((split, end));
    }
    return List.unmodifiable([
      for (var i = 0; i <= last; i++)
        if (keep[i]) raw[i],
    ]);
  }

  static List<InkPoint> straightenHighlighterIfHorizontal(
    List<InkPoint> raw, {
    double maxVerticalDrift = 0.025,
    double minSpan = 0.04,
  }) {
    if (raw.length < 2) return raw;
    final a = raw.first;
    final b = raw.last;
    final span = (b.x - a.x).abs();
    if (span < minSpan || (b.y - a.y).abs() > maxVerticalDrift) return raw;
    final midY = (a.y + b.y) / 2;
    var length = 0.0;
    for (var i = 1; i < raw.length; i++) {
      if ((raw[i].y - midY).abs() > maxVerticalDrift) return raw;
      length += (raw[i].toOffset() - raw[i - 1].toOffset()).distance;
      if (length > span * 1.22) return raw;
    }
    return [a.copyWith(y: midY), b.copyWith(y: midY)];
  }

  static bool hitTestPolyline(
    List<Offset> points,
    Offset query,
    double radius,
  ) {
    if (points.isEmpty || radius < 0) return false;
    if (points.length == 1) return (points.first - query).distance <= radius;
    for (var i = 1; i < points.length; i++) {
      if (_segmentDistanceSquared(query, points[i - 1], points[i]) <=
          radius * radius) {
        return true;
      }
    }
    return false;
  }

  static bool isScribbleEraseGesture(List<Offset> points) {
    if (points.length < 5) return false;
    var last = points.first;
    var bounds = Rect.fromPoints(last, last);
    var previous = Offset.zero;
    var turns = 0;
    var length = 0.0;
    for (final point in points.skip(1)) {
      final delta = point - last;
      final distance = delta.distance;
      if (distance < 4) continue;
      final direction = delta / distance;
      if (previous.dx * direction.dx + previous.dy * direction.dy < -0.35) {
        turns++;
      }
      length += distance;
      bounds = bounds.expandToInclude(Rect.fromPoints(point, point));
      previous = direction;
      last = point;
    }
    final diagonal = math.sqrt(
      bounds.width * bounds.width + bounds.height * bounds.height,
    );
    return turns >= 3 && length >= 48 && diagonal <= length * 0.72;
  }

  static bool isPointInPolygon(Offset point, List<Offset> polygon) {
    if (polygon.length < 3) return false;
    var inside = false;
    var a = polygon.last;
    for (final b in polygon) {
      if (_segmentDistanceSquared(point, a, b) <= 1e-18) return true;
      if ((a.dy > point.dy) != (b.dy > point.dy) &&
          point.dx < a.dx + (point.dy - a.dy) * (b.dx - a.dx) / (b.dy - a.dy)) {
        inside = !inside;
      }
      a = b;
    }
    return inside;
  }

  static Set<String> hitTestLassoNodes(
    List<Offset> polygon,
    Map<String, Rect> nodeRects,
  ) {
    final hits = <String>{};
    if (polygon.length < 3) return hits;
    nodeRects.forEach((id, rect) {
      if ([
        rect.center,
        rect.topLeft,
        rect.topRight,
        rect.bottomLeft,
        rect.bottomRight,
      ].any((point) => isPointInPolygon(point, polygon))) {
        hits.add(id);
      }
    });
    return hits;
  }
}
