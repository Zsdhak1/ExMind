import 'dart:convert';

/// GitHub 私有仓库直连同步配置（仅保存在本机 SharedPreferences，不写入项目导图 JSON）。
class GitHubSyncConfig {
  const GitHubSyncConfig({
    this.enabled = false,
    this.owner = '',
    this.repo = '',
    this.branch = 'main',
    this.basePath = 'exmind-data',
    this.token = '',
    this.autoSyncOnSave = true,
    this.lastSyncedAt,
    this.lastSyncMessage,
    this.remoteShas = const <String, String>{},
  });

  final bool enabled;
  final String owner;
  final String repo;
  final String branch;
  final String basePath;
  final String token;
  final bool autoSyncOnSave;
  final DateTime? lastSyncedAt;
  final String? lastSyncMessage;

  /// 记录每个 projectId 上次成功同步的 GitHub blob SHA，用于远端变更冲突检测。
  final Map<String, String> remoteShas;

  bool get isConfigured =>
      owner.trim().isNotEmpty &&
      repo.trim().isNotEmpty &&
      token.trim().isNotEmpty;

  String get repoFullName => '${owner.trim()}/${repo.trim()}';

  String get normalizedBasePath {
    final cleaned = basePath.trim().replaceAll('\\', '/');
    return cleaned.replaceAll(RegExp(r'^/+|/+$'), '');
  }

  GitHubSyncConfig copyWith({
    bool? enabled,
    String? owner,
    String? repo,
    String? branch,
    String? basePath,
    String? token,
    bool? autoSyncOnSave,
    DateTime? lastSyncedAt,
    Object? lastSyncMessage = _unset,
    Map<String, String>? remoteShas,
  }) {
    return GitHubSyncConfig(
      enabled: enabled ?? this.enabled,
      owner: owner ?? this.owner,
      repo: repo ?? this.repo,
      branch: branch ?? this.branch,
      basePath: basePath ?? this.basePath,
      token: token ?? this.token,
      autoSyncOnSave: autoSyncOnSave ?? this.autoSyncOnSave,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      lastSyncMessage: identical(lastSyncMessage, _unset)
          ? this.lastSyncMessage
          : lastSyncMessage as String?,
      remoteShas: remoteShas ?? this.remoteShas,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'enabled': enabled,
      'owner': owner,
      'repo': repo,
      'branch': branch,
      'basePath': basePath,
      'token': token,
      'autoSyncOnSave': autoSyncOnSave,
      if (lastSyncedAt != null)
        'lastSyncedAt': lastSyncedAt!.toUtc().toIso8601String(),
      if (lastSyncMessage != null) 'lastSyncMessage': lastSyncMessage,
      'remoteShas': remoteShas,
    };
  }

  String encodeJson() => jsonEncode(toJson());

  static GitHubSyncConfig decodeJson(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const GitHubSyncConfig();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return const GitHubSyncConfig();
      final rawShas = decoded['remoteShas'] as Map<String, dynamic>? ??
          const <String, dynamic>{};
      return GitHubSyncConfig(
        enabled: decoded['enabled'] as bool? ?? false,
        owner: decoded['owner'] as String? ?? '',
        repo: decoded['repo'] as String? ?? '',
        branch: (decoded['branch'] as String?)?.trim().isNotEmpty == true
            ? (decoded['branch'] as String).trim()
            : 'main',
        basePath: decoded['basePath'] as String? ?? 'exmind-data',
        token: decoded['token'] as String? ?? '',
        autoSyncOnSave: decoded['autoSyncOnSave'] as bool? ?? true,
        lastSyncedAt:
            DateTime.tryParse(decoded['lastSyncedAt'] as String? ?? '')?.toUtc(),
        lastSyncMessage: decoded['lastSyncMessage'] as String?,
        remoteShas: Map<String, String>.unmodifiable(
          rawShas.map((k, v) => MapEntry(k, v.toString())),
        ),
      );
    } catch (_) {
      return const GitHubSyncConfig();
    }
  }
}

const Object _unset = Object();
