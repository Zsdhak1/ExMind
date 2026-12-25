const Object _summaryUnset = Object();

/// 总目录中的单个项目摘要，启动时只需读取此文件即可秒开。
class ProjectSummary {
  const ProjectSummary({
    required this.id,
    required this.name,
    required this.updatedAt,
    required this.nodeCount,
    this.isStarred = false,
    this.trashedAt,
  });

  final String id;
  final String name;
  final DateTime updatedAt;
  final int nodeCount;
  final bool isStarred;
  final DateTime? trashedAt;

  bool get isTrashed => trashedAt != null;
  bool get isActive => trashedAt == null;

  ProjectSummary copyWith({
    String? id,
    String? name,
    DateTime? updatedAt,
    int? nodeCount,
    bool? isStarred,
    Object? trashedAt = _summaryUnset,
  }) {
    return ProjectSummary(
      id: id ?? this.id,
      name: name ?? this.name,
      updatedAt: updatedAt ?? this.updatedAt,
      nodeCount: nodeCount ?? this.nodeCount,
      isStarred: isStarred ?? this.isStarred,
      trashedAt: identical(trashedAt, _summaryUnset)
          ? this.trashedAt
          : trashedAt as DateTime?,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'updatedAt': updatedAt.toUtc().toIso8601String(),
      'nodeCount': nodeCount,
      if (isStarred) 'isStarred': true,
      if (trashedAt != null) 'trashedAt': trashedAt!.toUtc().toIso8601String(),
    };
  }

  factory ProjectSummary.fromJson(Map<String, dynamic> json) {
    final rawTrashed = json['trashedAt'] as String?;
    return ProjectSummary(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '未命名项目',
      updatedAt:
          DateTime.tryParse(json['updatedAt'] as String? ?? '')?.toUtc() ??
              DateTime.now().toUtc(),
      nodeCount: (json['nodeCount'] as num?)?.toInt() ?? 1,
      isStarred: json['isStarred'] as bool? ?? false,
      trashedAt: rawTrashed == null || rawTrashed.isEmpty
          ? null
          : DateTime.tryParse(rawTrashed)?.toUtc(),
    );
  }
}

/// 项目总索引（对应 `index.json`）。
class ProjectIndex {
  ProjectIndex({
    this.schemaVersion = currentSchemaVersion,
    this.lastActiveProjectId,
    List<ProjectSummary> projects = const <ProjectSummary>[],
  }) : projects = List<ProjectSummary>.unmodifiable(projects);

  static const int currentSchemaVersion = 1;

  final int schemaVersion;
  final String? lastActiveProjectId;
  final List<ProjectSummary> projects;

  ProjectIndex copyWith({
    int? schemaVersion,
    String? lastActiveProjectId,
    List<ProjectSummary>? projects,
  }) {
    return ProjectIndex(
      schemaVersion: schemaVersion ?? this.schemaVersion,
      lastActiveProjectId: lastActiveProjectId ?? this.lastActiveProjectId,
      projects: projects ?? this.projects,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'schemaVersion': schemaVersion,
      'lastActiveProjectId': lastActiveProjectId,
      'projects': projects.map((e) => e.toJson()).toList(),
    };
  }

  factory ProjectIndex.fromJson(Map<String, dynamic> json) {
    final rawProjects =
        json['projects'] as List<dynamic>? ?? const <dynamic>[];
    return ProjectIndex(
      schemaVersion: (json['schemaVersion'] as num?)?.toInt() ?? 1,
      lastActiveProjectId: json['lastActiveProjectId'] as String?,
      projects: rawProjects
          .whereType<Map<String, dynamic>>()
          .map(ProjectSummary.fromJson)
          .where((p) => p.id.isNotEmpty)
          .toList(),
    );
  }
}
