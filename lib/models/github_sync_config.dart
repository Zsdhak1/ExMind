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
    this.oauthClientId = defaultOAuthClientId,
    this.accountLogin,
    this.accountName,
    this.accountAvatarUrl,
    this.authMethod = 'none',
    this.autoPushOnSave = true,
    this.autoPullOnLaunch = true,
    this.lastSyncedAt,
    this.lastSyncMessage,
    this.remoteShas = const <String, String>{},
    this.syncedContentHashes = const <String, String>{},
  });

  /// 编译时可选注入的 GitHub OAuth App Client ID（Device Flow 无需 Client Secret）。
  static const String defaultOAuthClientId =
      String.fromEnvironment('EXMIND_GITHUB_CLIENT_ID', defaultValue: '');

  /// 自动创建私有同步仓库时的默认仓库名。
  static const String defaultRepoName = 'exmind-vault';

  final bool enabled;
  final String owner;
  final String repo;
  final String branch;
  final String basePath;
  final String token;
  final String oauthClientId;
  final String? accountLogin;
  final String? accountName;
  final String? accountAvatarUrl;

  /// 鉴权方式：`'none' | 'oauth' | 'gh_cli' | 'pat'`
  final String authMethod;
  final bool autoPushOnSave;
  final bool autoPullOnLaunch;
  final DateTime? lastSyncedAt;
  final String? lastSyncMessage;

  /// 记录每个 projectId 上次成功同步的 GitHub blob SHA，用于远端变更冲突检测。
  final Map<String, String> remoteShas;

  /// 记录每个 projectId 上次成功同步时的语义内容哈希，用于判断本地是否干净与校准假冲突。
  final Map<String, String> syncedContentHashes;

  bool get isConfigured =>
      owner.trim().isNotEmpty &&
      repo.trim().isNotEmpty &&
      token.trim().isNotEmpty;

  bool get hasAccount =>
      token.trim().isNotEmpty && (accountLogin ?? owner).trim().isNotEmpty;

  String get displayAccountLogin => (accountLogin ?? owner).trim();

  String get effectiveOAuthClientId =>
      oauthClientId.trim().isNotEmpty ? oauthClientId.trim() : defaultOAuthClientId;

  String get repoFullName => '${owner.trim()}/${repo.trim()}';

  Uri? get repoWebUri {
    final o = owner.trim();
    final r = repo.trim();
    if (o.isEmpty || r.isEmpty) return null;
    return Uri.parse('https://github.com/$o/$r');
  }

  String get normalizedBasePath {
    final cleaned = basePath.trim().replaceAll('\\', '/');
    return cleaned.replaceAll(RegExp(r'^/+|/+$'), '');
  }

  GitHubSyncConfig signOut() {
    return GitHubSyncConfig(
      enabled: false,
      owner: '',
      repo: '',
      branch: 'main',
      basePath: basePath,
      token: '',
      oauthClientId: oauthClientId,
      accountLogin: null,
      accountName: null,
      accountAvatarUrl: null,
      authMethod: 'none',
      autoPushOnSave: autoPushOnSave,
      autoPullOnLaunch: autoPullOnLaunch,
      lastSyncedAt: null,
      lastSyncMessage: '已退出 GitHub 账号',
      remoteShas: const <String, String>{},
      syncedContentHashes: const <String, String>{},
    );
  }

  GitHubSyncConfig copyWith({
    bool? enabled,
    String? owner,
    String? repo,
    String? branch,
    String? basePath,
    String? token,
    String? oauthClientId,
    Object? accountLogin = _unset,
    Object? accountName = _unset,
    Object? accountAvatarUrl = _unset,
    String? authMethod,
    bool? autoPushOnSave,
    bool? autoPullOnLaunch,
    Object? lastSyncedAt = _unset,
    Object? lastSyncMessage = _unset,
    Map<String, String>? remoteShas,
    Map<String, String>? syncedContentHashes,
  }) {
    return GitHubSyncConfig(
      enabled: enabled ?? this.enabled,
      owner: owner ?? this.owner,
      repo: repo ?? this.repo,
      branch: branch ?? this.branch,
      basePath: basePath ?? this.basePath,
      token: token ?? this.token,
      oauthClientId: oauthClientId ?? this.oauthClientId,
      accountLogin: identical(accountLogin, _unset)
          ? this.accountLogin
          : accountLogin as String?,
      accountName: identical(accountName, _unset)
          ? this.accountName
          : accountName as String?,
      accountAvatarUrl: identical(accountAvatarUrl, _unset)
          ? this.accountAvatarUrl
          : accountAvatarUrl as String?,
      authMethod: authMethod ?? this.authMethod,
      autoPushOnSave: autoPushOnSave ?? this.autoPushOnSave,
      autoPullOnLaunch: autoPullOnLaunch ?? this.autoPullOnLaunch,
      lastSyncedAt: identical(lastSyncedAt, _unset)
          ? this.lastSyncedAt
          : lastSyncedAt as DateTime?,
      lastSyncMessage: identical(lastSyncMessage, _unset)
          ? this.lastSyncMessage
          : lastSyncMessage as String?,
      remoteShas: remoteShas ?? this.remoteShas,
      syncedContentHashes: syncedContentHashes ?? this.syncedContentHashes,
    );
  }

  Map<String, dynamic> toJson({bool includeSecrets = false}) {
    return <String, dynamic>{
      'enabled': enabled,
      'owner': owner,
      'repo': repo,
      'branch': branch,
      'basePath': basePath,
      if (includeSecrets) 'token': token,
      if (oauthClientId.trim().isNotEmpty) 'oauthClientId': oauthClientId.trim(),
      if (accountLogin != null) 'accountLogin': accountLogin,
      if (accountName != null) 'accountName': accountName,
      if (accountAvatarUrl != null) 'accountAvatarUrl': accountAvatarUrl,
      'authMethod': authMethod,
      'autoPushOnSave': autoPushOnSave,
      'autoPullOnLaunch': autoPullOnLaunch,
      if (lastSyncedAt != null)
        'lastSyncedAt': lastSyncedAt!.toUtc().toIso8601String(),
      if (lastSyncMessage != null) 'lastSyncMessage': lastSyncMessage,
      'remoteShas': remoteShas,
      if (syncedContentHashes.isNotEmpty)
        'syncedContentHashes': syncedContentHashes,
    };
  }

  String encodeJson({bool includeSecrets = false}) =>
      jsonEncode(toJson(includeSecrets: includeSecrets));

  static GitHubSyncConfig decodeJson(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const GitHubSyncConfig();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return const GitHubSyncConfig();
      final rawShas = decoded['remoteShas'] as Map<String, dynamic>? ??
          const <String, dynamic>{};
      final rawHashes =
          decoded['syncedContentHashes'] as Map<String, dynamic>? ??
              const <String, dynamic>{};
      final storedClientId = (decoded['oauthClientId'] as String?)?.trim() ?? '';
      final legacyAutoSync = decoded['autoSyncOnSave'] as bool?;
      return GitHubSyncConfig(
        enabled: decoded['enabled'] as bool? ?? false,
        owner: decoded['owner'] as String? ?? '',
        repo: decoded['repo'] as String? ?? '',
        branch: (decoded['branch'] as String?)?.trim().isNotEmpty == true
            ? (decoded['branch'] as String).trim()
            : 'main',
        basePath: decoded['basePath'] as String? ?? 'exmind-data',
        token: decoded['token'] as String? ?? '',
        oauthClientId: storedClientId.isNotEmpty
            ? storedClientId
            : defaultOAuthClientId,
        accountLogin: decoded['accountLogin'] as String?,
        accountName: decoded['accountName'] as String?,
        accountAvatarUrl: decoded['accountAvatarUrl'] as String?,
        authMethod: decoded['authMethod'] as String? ??
            ((decoded['token'] as String?)?.trim().isNotEmpty == true
                ? 'pat'
                : 'none'),
        autoPushOnSave:
            decoded['autoPushOnSave'] as bool? ?? legacyAutoSync ?? true,
        autoPullOnLaunch:
            decoded['autoPullOnLaunch'] as bool? ?? legacyAutoSync ?? true,
        lastSyncedAt:
            DateTime.tryParse(decoded['lastSyncedAt'] as String? ?? '')?.toUtc(),
        lastSyncMessage: decoded['lastSyncMessage'] as String?,
        remoteShas: Map<String, String>.unmodifiable(
          rawShas.map((k, v) => MapEntry(k, v.toString())),
        ),
        syncedContentHashes: Map<String, String>.unmodifiable(
          rawHashes.map((k, v) => MapEntry(k, v.toString())),
        ),
      );
    } catch (_) {
      return const GitHubSyncConfig();
    }
  }
}

const Object _unset = Object();
