import 'dart:math' as math;
import 'dart:ui';

/// 跨分支联系线：在任意两个无父子关系的节点间绘制带文字与箭头的虚线曲线。
class MindRelationship {
  const MindRelationship({
    required this.id,
    required this.sourceNodeId,
    required this.targetNodeId,
    this.label = '',
    this.controlOffset = Offset.zero,
    this.sourceAnchor,
    this.targetAnchor,
    this.colorHex,
    this.dashed = true,
  });

  final String id;
  final String sourceNodeId;
  final String targetNodeId;
  final String label;

  /// 相对连线中点的贝塞尔控制点偏移（世界坐标），支持用户在画布直接拖拽调节弧度。
  final Offset controlOffset;

  /// 起点在源卡片边界上的自定义归一化锚点（`dx, dy ∈ [-1, 1]`，贴合卡片四边任意位置）。
  /// 为 null 时自动根据目标方位计算智能锚点。
  final Offset? sourceAnchor;

  /// 终点在目标卡片边界上的自定义归一化锚点（`dx, dy ∈ [-1, 1]`，支持任意方向接入目标卡片）。
  /// 为 null 时自动根据来源方位计算智能锚点。
  final Offset? targetAnchor;

  final String? colorHex;
  final bool dashed;

  /// 将任意世界坐标点投影到卡片外缘，返回归一化锚点（`dx, dy ∈ [-1, 1]`）。
  static Offset normalizeAnchorOnRect(Rect rect, Offset worldPoint) {
    final hw = math.max(1.0, rect.width * 0.5);
    final hh = math.max(1.0, rect.height * 0.5);
    final nx = (worldPoint.dx - rect.center.dx) / hw;
    final ny = (worldPoint.dy - rect.center.dy) / hh;
    if (nx.abs() < 0.001 && ny.abs() < 0.001) {
      return const Offset(1.0, 0.0);
    }

    // 落在卡片外部时按射线与边框交点吸附；落在卡片内部时吸附到距离最近的四条边，
    // 这样从上/下/左/右任意方向移入卡片都能精准停靠在该边。
    if (nx.abs() >= 1.0 || ny.abs() >= 1.0) {
      final scale = 1.0 / math.max(nx.abs(), ny.abs());
      return Offset(
        (nx * scale).clamp(-1.0, 1.0),
        (ny * scale).clamp(-1.0, 1.0),
      );
    }

    final distLeft = (worldPoint.dx - rect.left).abs();
    final distRight = (rect.right - worldPoint.dx).abs();
    final distTop = (worldPoint.dy - rect.top).abs();
    final distBottom = (rect.bottom - worldPoint.dy).abs();
    final minDist = math.min(
      math.min(distLeft, distRight),
      math.min(distTop, distBottom),
    );
    if (minDist == distTop) {
      return Offset(nx.clamp(-0.92, 0.92), -1.0);
    }
    if (minDist == distBottom) {
      return Offset(nx.clamp(-0.92, 0.92), 1.0);
    }
    if (minDist == distLeft) {
      return Offset(-1.0, ny.clamp(-0.88, 0.88));
    }
    return Offset(1.0, ny.clamp(-0.88, 0.88));
  }

  /// 将归一化锚点还原为卡片边框上的世界坐标点。
  static Offset resolveAnchorPoint(Rect rect, Offset normalizedAnchor) {
    final dx = normalizedAnchor.dx.clamp(-1.0, 1.0);
    final dy = normalizedAnchor.dy.clamp(-1.0, 1.0);
    return Offset(
      rect.center.dx + dx * rect.width * 0.5,
      rect.center.dy + dy * rect.height * 0.5,
    );
  }

  /// 返回归一化锚点处指向卡片外侧的单位法向量，用于驱动出/入切线方向。
  static Offset resolveAnchorNormal(Offset normalizedAnchor) {
    final ax = normalizedAnchor.dx.abs();
    final ay = normalizedAnchor.dy.abs();
    if (ax >= ay && ax >= 0.95) {
      return Offset(normalizedAnchor.dx >= 0 ? 1.0 : -1.0, 0.0);
    }
    if (ay > ax && ay >= 0.95) {
      return Offset(0.0, normalizedAnchor.dy >= 0 ? 1.0 : -1.0);
    }
    final len = normalizedAnchor.distance;
    if (len < 0.001) return const Offset(1.0, 0.0);
    return Offset(normalizedAnchor.dx / len, normalizedAnchor.dy / len);
  }

  MindRelationship copyWith({
    String? id,
    String? sourceNodeId,
    String? targetNodeId,
    String? label,
    Offset? controlOffset,
    Object? sourceAnchor = _unset,
    Object? targetAnchor = _unset,
    Object? colorHex = _unset,
    bool? dashed,
  }) {
    return MindRelationship(
      id: id ?? this.id,
      sourceNodeId: sourceNodeId ?? this.sourceNodeId,
      targetNodeId: targetNodeId ?? this.targetNodeId,
      label: label ?? this.label,
      controlOffset: controlOffset ?? this.controlOffset,
      sourceAnchor: identical(sourceAnchor, _unset)
          ? this.sourceAnchor
          : sourceAnchor as Offset?,
      targetAnchor: identical(targetAnchor, _unset)
          ? this.targetAnchor
          : targetAnchor as Offset?,
      colorHex:
          identical(colorHex, _unset) ? this.colorHex : colorHex as String?,
      dashed: dashed ?? this.dashed,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'sourceNodeId': sourceNodeId,
      'targetNodeId': targetNodeId,
      if (label.isNotEmpty) 'label': label,
      if (controlOffset != Offset.zero)
        'controlOffset': <String, double>{
          'dx': controlOffset.dx,
          'dy': controlOffset.dy,
        },
      if (sourceAnchor != null)
        'sourceAnchor': <String, double>{
          'dx': sourceAnchor!.dx,
          'dy': sourceAnchor!.dy,
        },
      if (targetAnchor != null)
        'targetAnchor': <String, double>{
          'dx': targetAnchor!.dx,
          'dy': targetAnchor!.dy,
        },
      if (colorHex != null) 'colorHex': colorHex,
      if (!dashed) 'dashed': dashed,
    };
  }

  factory MindRelationship.fromJson(Map<String, dynamic> json) {
    final rawCtrl = json['controlOffset'] as Map<String, dynamic>?;
    final rawSrcAnchor = json['sourceAnchor'] as Map<String, dynamic>?;
    final rawDstAnchor = json['targetAnchor'] as Map<String, dynamic>?;
    return MindRelationship(
      id: json['id'] as String? ?? '',
      sourceNodeId: json['sourceNodeId'] as String? ?? '',
      targetNodeId: json['targetNodeId'] as String? ?? '',
      label: json['label'] as String? ?? '',
      controlOffset: rawCtrl == null
          ? Offset.zero
          : Offset(
              (rawCtrl['dx'] as num?)?.toDouble() ?? 0.0,
              (rawCtrl['dy'] as num?)?.toDouble() ?? 0.0,
            ),
      sourceAnchor: rawSrcAnchor == null
          ? null
          : Offset(
              ((rawSrcAnchor['dx'] as num?)?.toDouble() ?? 0.0).clamp(-1.0, 1.0),
              ((rawSrcAnchor['dy'] as num?)?.toDouble() ?? 0.0).clamp(-1.0, 1.0),
            ),
      targetAnchor: rawDstAnchor == null
          ? null
          : Offset(
              ((rawDstAnchor['dx'] as num?)?.toDouble() ?? 0.0).clamp(-1.0, 1.0),
              ((rawDstAnchor['dy'] as num?)?.toDouble() ?? 0.0).clamp(-1.0, 1.0),
            ),
      colorHex: json['colorHex'] as String?,
      dashed: json['dashed'] as bool? ?? true,
    );
  }
}

/// 节点外框：用一个柔和圆角虚线框包裹指定节点及其可见子分支，并附带可编辑分组标题。
class MindBoundary {
  MindBoundary({
    required this.id,
    required List<String> nodeIds,
    this.title = '外框分组',
    this.colorHex,
  }) : nodeIds = List<String>.unmodifiable(nodeIds);

  final String id;
  final List<String> nodeIds;
  final String title;
  final String? colorHex;

  MindBoundary copyWith({
    String? id,
    List<String>? nodeIds,
    String? title,
    Object? colorHex = _unset,
  }) {
    return MindBoundary(
      id: id ?? this.id,
      nodeIds: nodeIds ?? this.nodeIds,
      title: title ?? this.title,
      colorHex:
          identical(colorHex, _unset) ? this.colorHex : colorHex as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'nodeIds': nodeIds,
      'title': title,
      if (colorHex != null) 'colorHex': colorHex,
    };
  }

  factory MindBoundary.fromJson(Map<String, dynamic> json) {
    final rawIds = json['nodeIds'] as List<dynamic>? ?? const <dynamic>[];
    return MindBoundary(
      id: json['id'] as String? ?? '',
      nodeIds: rawIds.whereType<String>().toList(),
      title: json['title'] as String? ?? '外框分组',
      colorHex: json['colorHex'] as String?,
    );
  }
}

/// 节点概要：在同级节点组外侧绘制花括号汇总为一个可编辑的概要总结卡片。
class MindSummary {
  MindSummary({
    required this.id,
    required this.parentId,
    required List<String> childIds,
    this.title = '概要',
    this.colorHex,
  }) : childIds = List<String>.unmodifiable(childIds);

  final String id;
  final String parentId;
  final List<String> childIds;
  final String title;
  final String? colorHex;

  MindSummary copyWith({
    String? id,
    String? parentId,
    List<String>? childIds,
    String? title,
    Object? colorHex = _unset,
  }) {
    return MindSummary(
      id: id ?? this.id,
      parentId: parentId ?? this.parentId,
      childIds: childIds ?? this.childIds,
      title: title ?? this.title,
      colorHex:
          identical(colorHex, _unset) ? this.colorHex : colorHex as String?,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'parentId': parentId,
      'childIds': childIds,
      'title': title,
      if (colorHex != null) 'colorHex': colorHex,
    };
  }

  factory MindSummary.fromJson(Map<String, dynamic> json) {
    final rawIds = json['childIds'] as List<dynamic>? ?? const <dynamic>[];
    return MindSummary(
      id: json['id'] as String? ?? '',
      parentId: json['parentId'] as String? ?? '',
      childIds: rawIds.whereType<String>().toList(),
      title: json['title'] as String? ?? '概要',
      colorHex: json['colorHex'] as String?,
    );
  }
}

const Object _unset = Object();
