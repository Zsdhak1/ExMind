import 'dart:ui';

/// 跨分支联系线：在任意两个无父子关系的节点间绘制带文字与箭头的虚线曲线。
class MindRelationship {
  const MindRelationship({
    required this.id,
    required this.sourceNodeId,
    required this.targetNodeId,
    this.label = '',
    this.controlOffset = Offset.zero,
    this.colorHex,
    this.dashed = true,
  });

  final String id;
  final String sourceNodeId;
  final String targetNodeId;
  final String label;

  /// 相对连线中点的贝塞尔控制点偏移（世界坐标），支持用户在画布直接拖拽调节弧度。
  final Offset controlOffset;
  final String? colorHex;
  final bool dashed;

  MindRelationship copyWith({
    String? id,
    String? sourceNodeId,
    String? targetNodeId,
    String? label,
    Offset? controlOffset,
    Object? colorHex = _unset,
    bool? dashed,
  }) {
    return MindRelationship(
      id: id ?? this.id,
      sourceNodeId: sourceNodeId ?? this.sourceNodeId,
      targetNodeId: targetNodeId ?? this.targetNodeId,
      label: label ?? this.label,
      controlOffset: controlOffset ?? this.controlOffset,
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
      if (colorHex != null) 'colorHex': colorHex,
      if (!dashed) 'dashed': dashed,
    };
  }

  factory MindRelationship.fromJson(Map<String, dynamic> json) {
    final rawCtrl = json['controlOffset'] as Map<String, dynamic>?;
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
