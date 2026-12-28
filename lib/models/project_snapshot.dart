import 'mind_map_project.dart';

/// 时间线仅读取元信息，展开差异时再加载画布。
class ProjectSnapshotMeta {
  ProjectSnapshotMeta({
    required this.id,
    required this.projectId,
    required this.projectName,
    required DateTime createdAt,
    required this.reason,
    required this.nodeCount,
    required this.contentHash,
  }) : createdAt = createdAt.toUtc();

  final String id;
  final String projectId;
  final String projectName;
  final DateTime createdAt;
  final String reason;
  final int nodeCount;
  final String contentHash;

  Map<String, dynamic> toJson() => {
    'id': id,
    'projectId': projectId,
    'projectName': projectName,
    'createdAt': createdAt.toIso8601String(),
    'reason': reason,
    'nodeCount': nodeCount,
    'contentHash': contentHash,
  };

  factory ProjectSnapshotMeta.fromJson(Map<String, dynamic> json) =>
      ProjectSnapshotMeta(
        id: json['id'] as String,
        projectId: json['projectId'] as String,
        projectName: json['projectName'] as String? ?? '未命名项目',
        createdAt: DateTime.parse(json['createdAt'] as String),
        reason: json['reason'] as String? ?? '自动快照',
        nodeCount: json['nodeCount'] as int? ?? 0,
        contentHash: json['contentHash'] as String? ?? '',
      );
}

class ProjectSnapshotRecord {
  const ProjectSnapshotRecord({required this.meta, required this.projectJson});

  final ProjectSnapshotMeta meta;
  final Map<String, dynamic> projectJson;

  Map<String, dynamic> toJson() => {
    'meta': meta.toJson(),
    'projectJson': projectJson,
  };

  factory ProjectSnapshotRecord.fromJson(Map<String, dynamic> json) =>
      ProjectSnapshotRecord(
        meta: ProjectSnapshotMeta.fromJson(
          json['meta'] as Map<String, dynamic>,
        ),
        projectJson: json['projectJson'] as Map<String, dynamic>,
      );

  /// 损坏或错放的快照不可用于覆盖项目。
  MindMapProject? toProject() {
    try {
      final project = MindMapProject.fromJson(projectJson);
      return project.id == meta.projectId && project.rootNode != null
          ? project
          : null;
    } catch (_) {
      return null;
    }
  }
}
