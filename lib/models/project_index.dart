/// 总目录中的单个项目摘要，启动时只需读取此文件即可秒开。
class ProjectSummary {
  const ProjectSummary({
    required this.id,
    required this.name,
    required this.updatedAt,
    required this.nodeCount,
  });

  final String id;
  final String name;
  final DateTime updatedAt;
  final int nodeCount;

  ProjectSummary copyWith({
    String? id,
    String? name,
    DateTime? updatedAt,
    int? nodeCount,
  }) {
    return ProjectSummary(
      id: id ?? this.id,
      name: name ?? this.name,
      updatedAt: updatedAt ?? this.updatedAt,
      nodeCount: nodeCount ?? this.nodeCount,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'updatedAt': updatedAt.toUtc().toIso8601String(),
      'nodeCount': nodeCount,
    };
  }

  factory ProjectSummary.fromJson(Map<String, dynamic> json) {
    return ProjectSummary(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '未命名项目',
      updatedAt:
          DateTime.tryParse(json['updatedAt'] as String? ?? '')?.toUtc() ??
              DateTime.now().toUtc(),
      nodeCount: (json['nodeCount'] as num?)?.toInt() ?? 1,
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
