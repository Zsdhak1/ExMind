import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/github_sync_config.dart';
import '../models/mind_map_project.dart';
import '../models/mind_node.dart';
import '../models/sync_conflict_diff.dart';
import 'file_path_security.dart';

enum GitHubPushOutcome {
  synced,
  conflict,
  failed,
}

class GitHubPushResult {
  const GitHubPushResult({
    required this.outcome,
    required this.message,
    this.projectId,
    this.remoteSha,
    this.knownRemoteSha,
    this.remoteProject,
    this.conflictCause,
    this.shaReconciled = false,
  });

  final GitHubPushOutcome outcome;
  final String message;
  final String? projectId;
  final String? remoteSha;
  final String? knownRemoteSha;
  final MindMapProject? remoteProject;
  final String? conflictCause;
  final bool shaReconciled;
}

class GitHubPulledProject {
  const GitHubPulledProject({
    required this.project,
    required this.remoteSha,
  });

  final MindMapProject project;
  final String remoteSha;
}

/// 已认证的 GitHub 用户身份信息。
class GitHubAccountInfo {
  const GitHubAccountInfo({
    required this.login,
    this.name,
    this.avatarUrl,
  });

  final String login;
  final String? name;
  final String? avatarUrl;
}

/// 自动检查或创建私有同步仓库的结果。
class GitHubRepoSetupResult {
  const GitHubRepoSetupResult({
    required this.owner,
    required this.repo,
    required this.branch,
    required this.isPrivate,
    required this.created,
  });

  final String owner;
  final String repo;
  final String branch;
  final bool isPrivate;
  final bool created;

  String get fullName => '$owner/$repo';
}

/// GitHub OAuth Device Flow 返回的一次性设备授权码。
class GitHubDeviceCode {
  const GitHubDeviceCode({
    required this.deviceCode,
    required this.userCode,
    required this.verificationUri,
    required this.expiresIn,
    required this.interval,
  });

  final String deviceCode;
  final String userCode;
  final String verificationUri;
  final int expiresIn;
  final int interval;
}

enum GitHubDevicePollStatus {
  pending,
  slowDown,
  authorized,
  expired,
  accessDenied,
  failed,
}

class GitHubDevicePollResult {
  const GitHubDevicePollResult({
    required this.status,
    this.accessToken,
    this.interval,
    this.message,
  });

  final GitHubDevicePollStatus status;
  final String? accessToken;
  final int? interval;
  final String? message;
}

/// 上传二进制资产到 GitHub 同步仓库后的返回值。
class GitHubUploadedFile {
  const GitHubUploadedFile({
    required this.remotePath,
    required this.sha,
    required this.htmlUrl,
    required this.downloadUrl,
    required this.sizeBytes,
  });

  final String remotePath;
  final String sha;
  final String htmlUrl;
  final String downloadUrl;
  final int sizeBytes;
}

/// 基于 GitHub REST API + OAuth Device Flow 的纯 Dart 私有库同步服务（支持自动建库、SHA 冲突检测与可注入测试 Client）。
class GitHubSyncService {
  GitHubSyncService({http.Client? client}) : _client = client ?? http.Client();

  static const String _apiHost = 'https://api.github.com';
  static const String _oauthHost = 'https://github.com';
  static const Duration _httpTimeout = Duration(seconds: 30);
  static const int maxBinaryUploadBytes = 20 * 1024 * 1024;
  final http.Client _client;

  /// 对收集箱暂存项目执行只增不覆（append-only by unique node ID）合并：
  /// 保留本地与远端的所有未归档条目，避免多端并发捕获触发覆盖或静默丢数。
  static MindMapProject mergeInboxProjectsAppendOnly({
    required MindMapProject local,
    required MindMapProject remote,
  }) {
    final rootId = local.rootNodeId;
    final localRoot = local.nodes[rootId];
    final remoteRoot = remote.nodes[remote.rootNodeId];

    final mergedNodes = <String, MindNode>{};
    final orderedChildIds = <String>[];
    final seenChildIds = <String>{};

    void absorbItem(MindNode node) {
      if (node.id == rootId || node.id == remote.rootNodeId) return;
      final existing = mergedNodes[node.id];
      if (existing == null) {
        mergedNodes[node.id] = node.copyWith(parentId: rootId);
      } else if (node.updatedAt.isAfter(existing.updatedAt)) {
        mergedNodes[node.id] = node.copyWith(parentId: rootId);
      }
      if (seenChildIds.add(node.id)) {
        orderedChildIds.add(node.id);
      }
    }

    if (localRoot != null) {
      for (final cid in localRoot.childrenIds) {
        final node = local.nodes[cid];
        if (node != null) absorbItem(node);
      }
    }
    for (final node in local.nodes.values) {
      absorbItem(node);
    }

    if (remoteRoot != null) {
      for (final cid in remoteRoot.childrenIds) {
        final node = remote.nodes[cid];
        if (node != null) absorbItem(node);
      }
    }
    for (final node in remote.nodes.values) {
      absorbItem(node);
    }

    final now = DateTime.now().toUtc();
    final baseRoot = localRoot ??
        remoteRoot ??
        MindNode(id: rootId, title: local.name, createdAt: now, updatedAt: now);
    mergedNodes[rootId] = baseRoot.copyWith(
      id: rootId,
      childrenIds: orderedChildIds,
      updatedAt: now,
    );

    final primarySheet = local.resolvedSheets.first.copyWith(
      rootNodeId: rootId,
      nodes: mergedNodes,
    );
    return local.copyWith(
      nodes: mergedNodes,
      sheets: <MindCanvasSheet>[primarySheet],
      activeSheetId: primarySheet.id,
      updatedAt: now,
    );
  }

  /// 将项目 ID、文件 ID 与原始文件名清洗后拼接为仓库内安全的资产路径。
  static String buildAssetRemotePath(
    GitHubSyncConfig config, {
    required String projectId,
    required String fileId,
    required String fileName,
  }) {
    String sanitizeToken(String raw, String fallback, {int maxLen = 64}) {
      var cleaned = raw.trim().replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
      while (cleaned.contains('..')) {
        cleaned = cleaned.replaceAll('..', '_');
      }
      cleaned = cleaned.replaceAll(RegExp(r'^_+|_+$'), '');
      if (cleaned.isEmpty) return fallback;
      return cleaned.length > maxLen ? cleaned.substring(0, maxLen) : cleaned;
    }

    String sanitizeFileName(String raw) {
      var base = raw.trim().replaceAll('\\', '/');
      final slash = base.lastIndexOf('/');
      if (slash >= 0) base = base.substring(slash + 1);
      base = base.replaceAll(RegExp(r'[\x00-\x1F\x7F<>:"/\\|?*]+'), '_');
      while (base.contains('..')) {
        base = base.replaceAll('..', '_');
      }
      base = base.trim();
      if (base.isEmpty) return 'file.bin';
      if (base.length <= 120) return base;
      final dot = base.lastIndexOf('.');
      if (dot > 0 && base.length - dot <= 16) {
        final ext = base.substring(dot);
        return '${base.substring(0, 120 - ext.length)}$ext';
      }
      return base.substring(0, 120);
    }

    final safeProject = sanitizeToken(projectId, 'project');
    final safeFileId = sanitizeToken(fileId, 'file');
    final safeName = sanitizeFileName(fileName);
    final base = config.normalizedBasePath;
    final rel = 'assets/$safeProject/${safeFileId}_$safeName';
    return base.isEmpty ? rel : '$base/$rel';
  }

  Map<String, String> _tokenHeaders(String token) => <String, String>{
        'Authorization': 'Bearer ${token.trim()}',
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
        'Content-Type': 'application/json; charset=utf-8',
        if (!kIsWeb) 'User-Agent': 'ExMind-Desktop',
      };

  Map<String, String> _headers(GitHubSyncConfig config) =>
      _tokenHeaders(config.token);

  String _projectRemotePath(GitHubSyncConfig config, String projectId) {
    final base = config.normalizedBasePath;
    return base.isEmpty
        ? 'projects/$projectId.json'
        : '$base/projects/$projectId.json';
  }

  String _projectsDirPath(GitHubSyncConfig config) {
    final base = config.normalizedBasePath;
    return base.isEmpty ? 'projects' : '$base/projects';
  }

  Uri _contentsUri(GitHubSyncConfig config, String path, {bool withRef = true}) {
    final owner = Uri.encodeComponent(config.owner.trim());
    final repo = Uri.encodeComponent(config.repo.trim());
    final encodedPath = path.split('/').map(Uri.encodeComponent).join('/');
    final base = '$_apiHost/repos/$owner/$repo/contents/$encodedPath';
    if (!withRef) return Uri.parse(base);
    final branch = Uri.encodeQueryComponent(config.branch.trim());
    return Uri.parse('$base?ref=$branch');
  }

  /// 发起 GitHub OAuth Device Flow 授权码申请（无需 Client Secret）。
  Future<GitHubDeviceCode> requestDeviceCode(
    String clientId, {
    String scope = 'repo',
  }) async {
    final cleanId = clientId.trim();
    if (cleanId.isEmpty) {
      throw const FormatException('请先填写 GitHub OAuth App 的 Client ID');
    }
    final resp = await _client
        .post(
          Uri.parse('$_oauthHost/login/device/code'),
          headers: const <String, String>{
            'Accept': 'application/json',
            'Content-Type': 'application/x-www-form-urlencoded',
          },
          body: <String, String>{
            'client_id': cleanId,
            'scope': scope,
          },
        )
        .timeout(_httpTimeout);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('申请 GitHub 登录授权码失败 (${resp.statusCode})：${resp.body}');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final error = data['error']?.toString();
    if (error != null && error.isNotEmpty) {
      final desc = data['error_description']?.toString() ?? error;
      throw Exception('GitHub OAuth 初始化失败：$desc');
    }
    final deviceCode = data['device_code']?.toString() ?? '';
    final userCode = data['user_code']?.toString() ?? '';
    final verificationUri = data['verification_uri']?.toString() ??
        'https://github.com/login/device';
    if (deviceCode.isEmpty || userCode.isEmpty) {
      throw Exception('GitHub 未返回有效的设备授权码，请确认该 OAuth App 已启用 Device Flow');
    }
    return GitHubDeviceCode(
      deviceCode: deviceCode,
      userCode: userCode,
      verificationUri: verificationUri,
      expiresIn: (data['expires_in'] as num?)?.toInt() ?? 900,
      interval: (data['interval'] as num?)?.toInt() ?? 5,
    );
  }

  /// 轮询 GitHub OAuth Device Flow 授权结果。
  Future<GitHubDevicePollResult> pollDeviceAccessToken({
    required String clientId,
    required String deviceCode,
  }) async {
    final resp = await _client
        .post(
          Uri.parse('$_oauthHost/login/oauth/access_token'),
          headers: const <String, String>{
            'Accept': 'application/json',
            'Content-Type': 'application/x-www-form-urlencoded',
          },
          body: <String, String>{
            'client_id': clientId.trim(),
            'device_code': deviceCode,
            'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
          },
        )
        .timeout(_httpTimeout);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      return GitHubDevicePollResult(
        status: GitHubDevicePollStatus.failed,
        message: '轮询授权状态失败 (${resp.statusCode})',
      );
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final token = data['access_token']?.toString() ?? '';
    if (token.isNotEmpty) {
      return GitHubDevicePollResult(
        status: GitHubDevicePollStatus.authorized,
        accessToken: token,
      );
    }
    final error = data['error']?.toString() ?? '';
    final desc = data['error_description']?.toString();
    return switch (error) {
      'authorization_pending' => const GitHubDevicePollResult(
          status: GitHubDevicePollStatus.pending,
        ),
      'slow_down' => GitHubDevicePollResult(
          status: GitHubDevicePollStatus.slowDown,
          interval: (data['interval'] as num?)?.toInt(),
        ),
      'expired_token' => const GitHubDevicePollResult(
          status: GitHubDevicePollStatus.expired,
          message: '登录授权码已过期，请重新发起登录',
        ),
      'access_denied' => const GitHubDevicePollResult(
          status: GitHubDevicePollStatus.accessDenied,
          message: '已取消 GitHub 授权',
        ),
      _ => GitHubDevicePollResult(
          status: GitHubDevicePollStatus.failed,
          message: desc ?? '授权失败：$error',
        ),
    };
  }

  /// 获取当前 Token 对应的 GitHub 账号信息。
  Future<GitHubAccountInfo> fetchAuthenticatedUser(String token) async {
    final cleanToken = token.trim();
    if (cleanToken.isEmpty) {
      throw const FormatException('访问令牌不能为空');
    }
    final resp = await _client
        .get(
          Uri.parse('$_apiHost/user'),
          headers: _tokenHeaders(cleanToken),
        )
        .timeout(_httpTimeout);
    if (resp.statusCode == 401) {
      throw Exception('GitHub 身份认证失败 (401)：令牌无效或已过期');
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('获取 GitHub 账号信息失败 (${resp.statusCode})');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final login = data['login']?.toString().trim() ?? '';
    if (login.isEmpty) {
      throw Exception('无法读取 GitHub 用户名');
    }
    return GitHubAccountInfo(
      login: login,
      name: (data['name'] as String?)?.trim().isNotEmpty == true
          ? (data['name'] as String).trim()
          : null,
      avatarUrl: data['avatar_url']?.toString(),
    );
  }

  /// 自动检查并在不存在时创建一个属于当前账号的私有同步仓库（默认 `exmind-vault`）。
  Future<GitHubRepoSetupResult> ensureSyncRepository({
    required String token,
    required String owner,
    String repoName = GitHubSyncConfig.defaultRepoName,
    String description = 'ExMind 私有思维导图同步库',
  }) async {
    final cleanOwner = owner.trim();
    final cleanRepo = repoName.trim().isEmpty
        ? GitHubSyncConfig.defaultRepoName
        : repoName.trim();
    final headers = _tokenHeaders(token);

    // 1. 先检查仓库是否已存在
    final checkUri = Uri.parse(
      '$_apiHost/repos/${Uri.encodeComponent(cleanOwner)}/${Uri.encodeComponent(cleanRepo)}',
    );
    final checkResp =
        await _client.get(checkUri, headers: headers).timeout(_httpTimeout);
    if (checkResp.statusCode == 200) {
      final data = jsonDecode(checkResp.body) as Map<String, dynamic>;
      final canPush = (data['permissions'] as Map?)?['push'] != false;
      if (!canPush) {
        throw Exception('仓库 $cleanOwner/$cleanRepo 缺少写入权限');
      }
      return GitHubRepoSetupResult(
        owner: (data['owner'] as Map?)?['login']?.toString() ?? cleanOwner,
        repo: data['name']?.toString() ?? cleanRepo,
        branch: (data['default_branch'] as String?)?.trim().isNotEmpty == true
            ? (data['default_branch'] as String).trim()
            : 'main',
        isPrivate: data['private'] == true,
        created: false,
      );
    }

    if (checkResp.statusCode != 404) {
      if (checkResp.statusCode == 401) {
        throw Exception('认证失败 (401)：令牌无效或已过期');
      }
      throw Exception('检查仓库失败 (${checkResp.statusCode})：${checkResp.body}');
    }

    // 2. 仓库不存在 -> 自动创建私有同步仓库并初始化默认分支
    final createResp = await _client
        .post(
          Uri.parse('$_apiHost/user/repos'),
          headers: headers,
          body: jsonEncode(<String, dynamic>{
            'name': cleanRepo,
            'description': description,
            'private': true,
            'auto_init': true,
          }),
        )
        .timeout(_httpTimeout);
    if (createResp.statusCode == 403) {
      throw Exception(
        '当前令牌缺少自动创建私有仓库的权限（OAuth 需 repo 权限，PAT 需开启 Administration/Contents 读写）',
      );
    }
    if (createResp.statusCode == 422) {
      throw Exception('创建仓库「$cleanRepo」失败 (422)：名称可能不合法或已被占用');
    }
    if (createResp.statusCode < 200 || createResp.statusCode >= 300) {
      throw Exception(
        '自动创建私有仓库失败 (${createResp.statusCode})：${createResp.body}',
      );
    }

    final createdData = jsonDecode(createResp.body) as Map<String, dynamic>;
    return GitHubRepoSetupResult(
      owner: (createdData['owner'] as Map?)?['login']?.toString() ?? cleanOwner,
      repo: createdData['name']?.toString() ?? cleanRepo,
      branch:
          (createdData['default_branch'] as String?)?.trim().isNotEmpty == true
              ? (createdData['default_branch'] as String).trim()
              : 'main',
      isPrivate: createdData['private'] == true,
      created: true,
    );
  }

  /// 测试 GitHub 令牌与目标仓库连通性及写权限。
  Future<String> testConnection(GitHubSyncConfig config) async {
    if (!config.isConfigured) {
      throw const FormatException('请先登录 GitHub 或填写仓库所有者、仓库名与访问令牌');
    }
    final owner = Uri.encodeComponent(config.owner.trim());
    final repo = Uri.encodeComponent(config.repo.trim());
    final uri = Uri.parse('$_apiHost/repos/$owner/$repo');
    final resp = await _client
        .get(uri, headers: _headers(config))
        .timeout(_httpTimeout);
    if (resp.statusCode == 401) {
      throw Exception('认证失败 (401)：访问令牌无效或已过期');
    }
    if (resp.statusCode == 404) {
      throw Exception('未找到仓库 ${config.repoFullName} (404)，请确认仓库名或权限');
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('连接失败 (${resp.statusCode})：${resp.body}');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final isPrivate = data['private'] == true;
    final fullName = data['full_name']?.toString() ?? config.repoFullName;
    final canPush = (data['permissions'] as Map?)?['push'] != false;
    if (!canPush) {
      throw Exception('仓库 $fullName 仅可读，当前令牌缺少 contents:write 写入权限');
    }
    return '连接成功：$fullName（${isPrivate ? '私有库' : '公开库'}）';
  }

  Future<String?> _fetchBlobContentBase64(
    GitHubSyncConfig config,
    String sha,
  ) async {
    final trimmedSha = sha.trim();
    if (trimmedSha.isEmpty) return null;
    final owner = Uri.encodeComponent(config.owner.trim());
    final repo = Uri.encodeComponent(config.repo.trim());
    final uri = Uri.parse(
      '$_apiHost/repos/$owner/$repo/git/blobs/${Uri.encodeComponent(trimmedSha)}',
    );
    final resp = await _client
        .get(uri, headers: _headers(config))
        .timeout(_httpTimeout);
    if (resp.statusCode != 200) return null;
    final data = jsonDecode(resp.body);
    if (data is! Map<String, dynamic>) return null;
    final raw = (data['content'] as String?)?.replaceAll(RegExp(r'\s+'), '');
    return (raw == null || raw.isEmpty) ? null : raw;
  }

  Future<
      ({
        int statusCode,
        String? sha,
        String? contentBase64,
        MindMapProject? project,
        String? decodeError,
        bool notModified,
      })> _fetchRemoteProjectFile(
    GitHubSyncConfig config,
    String remotePath, {
    String? knownRemoteSha,
  }) async {
    final trimmedKnownSha = knownRemoteSha?.trim();
    final hasKnownSha = trimmedKnownSha != null && trimmedKnownSha.isNotEmpty;
    final headers = _headers(config);
    if (hasKnownSha) {
      headers['If-None-Match'] = '"$trimmedKnownSha"';
    }
    final resp = await _client
        .get(
          _contentsUri(config, remotePath, withRef: true),
          headers: headers,
        )
        .timeout(_httpTimeout);
    if (resp.statusCode == 304) {
      return (
        statusCode: 304,
        sha: trimmedKnownSha,
        contentBase64: null,
        project: null,
        decodeError: null,
        notModified: true,
      );
    }
    if (resp.statusCode != 200) {
      return (
        statusCode: resp.statusCode,
        sha: null,
        contentBase64: null,
        project: null,
        decodeError: null,
        notModified: false,
      );
    }
    final meta = jsonDecode(resp.body) as Map<String, dynamic>;
    final sha = meta['sha']?.toString();
    if (hasKnownSha && sha != null && sha.trim() == trimmedKnownSha) {
      return (
        statusCode: 200,
        sha: sha,
        contentBase64: null,
        project: null,
        decodeError: null,
        notModified: true,
      );
    }
    var rawB64 = (meta['content'] as String?)?.replaceAll(RegExp(r'\s+'), '');
    if ((rawB64 == null || rawB64.isEmpty) && sha != null && sha.isNotEmpty) {
      rawB64 = await _fetchBlobContentBase64(config, sha);
    }
    MindMapProject? parsedProject;
    String? decodeError;
    if (rawB64 != null && rawB64.isNotEmpty) {
      try {
        final decoded = utf8.decode(base64Decode(rawB64));
        final map = jsonDecode(decoded);
        if (map is Map<String, dynamic>) {
          parsedProject = MindMapProject.fromJson(
            FilePathSecurity.sanitizeProjectJsonForLocalBackup(map),
          );
        } else {
          decodeError = 'JSON 根节点不是对象';
        }
      } catch (e) {
        decodeError = '$e';
      }
    }
    return (
      statusCode: 200,
      sha: sha,
      contentBase64: rawB64,
      project: parsedProject,
      decodeError: decodeError,
      notModified: false,
    );
  }

  /// 读取单个项目的远端快照与 SHA（用于启动/切回前台/切项目轻量同步检测）。
  Future<
      ({
        int statusCode,
        String? sha,
        MindMapProject? project,
        String? decodeError,
        bool notModified,
      })> fetchRemoteProjectSnapshot(
    GitHubSyncConfig config,
    String projectId, {
    String? knownRemoteSha,
  }) async {
    final res = await _fetchRemoteProjectFile(
      config,
      _projectRemotePath(config, projectId),
      knownRemoteSha: knownRemoteSha,
    );
    return (
      statusCode: res.statusCode,
      sha: res.sha,
      project: res.project,
      decodeError: res.decodeError,
      notModified: res.notModified,
    );
  }

  /// 推送单个项目到 GitHub，自动校验远端 SHA 防止多端覆盖冲突。
  Future<GitHubPushResult> pushProject(
    GitHubSyncConfig config,
    MindMapProject project, {
    String? knownRemoteSha,
    bool forceOverwrite = false,
  }) async {
    if (!config.isConfigured) {
      return GitHubPushResult(
        outcome: GitHubPushOutcome.failed,
        projectId: project.id,
        message: 'GitHub 同步尚未配置',
      );
    }

    final remotePath = _projectRemotePath(config, project.id);
    final trimmedKnownSha = knownRemoteSha?.trim();
    final hasKnownRemoteSha =
        trimmedKnownSha != null && trimmedKnownSha.isNotEmpty;
    String? existingRemoteSha;
    MindMapProject? existingRemoteProject;

    if (hasKnownRemoteSha) {
      // 1. 已有基准 SHA 时跳过预检 GET，直接携带 sha 乐观 PUT；若远端已变更由 HTTP 409 触发单次回拉
      existingRemoteSha = trimmedKnownSha;
    } else {
      // 1. 无基准 SHA 时先检查远端当前 SHA（超过 1 MB 自动回退 Git Blob API 读取）
      final remoteState = await _fetchRemoteProjectFile(config, remotePath);
      if (remoteState.statusCode == 200) {
        existingRemoteSha = remoteState.sha;
        existingRemoteProject = remoteState.project;

        // SHA 冲突检测：本地无基准但远端已有内容
        if (existingRemoteSha != null && !forceOverwrite) {
          if (existingRemoteProject != null &&
              computeProjectSemanticHash(project) ==
                  computeProjectSemanticHash(existingRemoteProject)) {
            return GitHubPushResult(
              outcome: GitHubPushOutcome.synced,
              projectId: project.id,
              message: '云端与本地内容一致，已校准同步版本号',
              remoteSha: existingRemoteSha,
              knownRemoteSha: knownRemoteSha,
              shaReconciled: true,
            );
          }
          return GitHubPushResult(
            outcome: GitHubPushOutcome.conflict,
            projectId: project.id,
            message: '检测到远端文件已被其他设备更新（SHA 不一致），请查看冲突差异后选择处理方式',
            remoteSha: existingRemoteSha,
            knownRemoteSha: knownRemoteSha,
            remoteProject: existingRemoteProject,
            conflictCause: '本地缺少上次同步基准，远端已存在同名项目',
          );
        }
      } else if (remoteState.statusCode != 404) {
        return GitHubPushResult(
          outcome: GitHubPushOutcome.failed,
          projectId: project.id,
          message: '查询远端状态失败 (${remoteState.statusCode})',
        );
      }
    }

    // 2. PUT 提交最新项目 JSON
    final prettyJson =
        const JsonEncoder.withIndent('  ').convert(project.toJson());
    final encodedContent = base64Encode(utf8.encode(prettyJson));
    final body = <String, dynamic>{
      'message': 'sync(exmind): update ${project.name} (${project.id})',
      'content': encodedContent,
      'branch': config.branch.trim(),
      'sha': ?existingRemoteSha,
    };

    final putResp = await _client
        .put(
          _contentsUri(config, remotePath, withRef: false),
          headers: _headers(config),
          body: jsonEncode(body),
        )
        .timeout(_httpTimeout);
    if (putResp.statusCode == 409) {
      String? freshSha = existingRemoteSha;
      MindMapProject? freshProject = existingRemoteProject;
      int? refetchStatus;
      try {
        final refetched = await _fetchRemoteProjectFile(config, remotePath);
        refetchStatus = refetched.statusCode;
        if (refetched.statusCode == 200 &&
            refetched.sha != null &&
            refetched.sha!.isNotEmpty) {
          freshSha = refetched.sha;
          freshProject = refetched.project ?? freshProject;
        } else if (refetched.statusCode == 404) {
          freshSha = null;
          freshProject = null;
        }
      } catch (_) {}

      if (forceOverwrite &&
          ((refetchStatus == 200 && freshSha != null && freshSha.isNotEmpty) ||
              refetchStatus == 404)) {
        final retryBody = <String, dynamic>{
          'message': 'sync(exmind): update ${project.name} (${project.id})',
          'content': encodedContent,
          'branch': config.branch.trim(),
          'sha': ?freshSha,
        };
        final retryResp = await _client
            .put(
              _contentsUri(config, remotePath, withRef: false),
              headers: _headers(config),
              body: jsonEncode(retryBody),
            )
            .timeout(_httpTimeout);
        if (retryResp.statusCode >= 200 && retryResp.statusCode < 300) {
          final putData = jsonDecode(retryResp.body) as Map<String, dynamic>;
          final newSha = (putData['content'] as Map?)?['sha']?.toString();
          return GitHubPushResult(
            outcome: GitHubPushOutcome.synced,
            projectId: project.id,
            message: '已同步「${project.name}」到 ${config.repoFullName}',
            remoteSha: newSha,
            knownRemoteSha: knownRemoteSha,
          );
        }
        if (retryResp.statusCode == 409) {
          return GitHubPushResult(
            outcome: GitHubPushOutcome.conflict,
            projectId: project.id,
            message: '提交时发生远端并发冲突 (409)，请查看冲突差异后重试或拉取最新版本',
            remoteSha: freshSha,
            knownRemoteSha: knownRemoteSha,
            remoteProject: freshProject,
            conflictCause: '推送提交期间远端发生并发更新 (HTTP 409)',
          );
        }
        return GitHubPushResult(
          outcome: GitHubPushOutcome.failed,
          projectId: project.id,
          message: '推送失败 (${retryResp.statusCode})：${retryResp.body}',
        );
      }

      if (!forceOverwrite &&
          freshProject != null &&
          freshSha != null &&
          freshSha.isNotEmpty &&
          computeProjectSemanticHash(project) ==
              computeProjectSemanticHash(freshProject)) {
        return GitHubPushResult(
          outcome: GitHubPushOutcome.synced,
          projectId: project.id,
          message: '云端与本地内容一致，已校准同步版本号',
          remoteSha: freshSha,
          knownRemoteSha: knownRemoteSha,
          shaReconciled: true,
        );
      }

      return GitHubPushResult(
        outcome: GitHubPushOutcome.conflict,
        projectId: project.id,
        message: '提交时发生远端并发冲突 (409)，请查看冲突差异后重试或拉取最新版本',
        remoteSha: freshSha,
        knownRemoteSha: knownRemoteSha,
        remoteProject: freshProject,
        conflictCause: '推送提交期间远端发生并发更新 (HTTP 409)',
      );
    }
    if (putResp.statusCode < 200 || putResp.statusCode >= 300) {
      return GitHubPushResult(
        outcome: GitHubPushOutcome.failed,
        projectId: project.id,
        message: '推送失败 (${putResp.statusCode})：${putResp.body}',
      );
    }

    final putData = jsonDecode(putResp.body) as Map<String, dynamic>;
    final newSha = (putData['content'] as Map?)?['sha']?.toString();
    return GitHubPushResult(
      outcome: GitHubPushOutcome.synced,
      projectId: project.id,
      message: '已同步「${project.name}」到 ${config.repoFullName}',
      remoteSha: newSha,
      knownRemoteSha: knownRemoteSha,
    );
  }

  static const int _pullBatchSize = 6;

  /// 从 GitHub 私有库拉取 `{basePath}/projects/*.json` 下全部导图项目。
  Future<List<GitHubPulledProject>> pullAllProjects(
    GitHubSyncConfig config, {
    Map<String, String> knownRemoteShas = const <String, String>{},
    void Function(String projectId)? onSkippedUnchanged,
    void Function(String warning)? onWarning,
  }) async {
    if (!config.isConfigured) {
      throw const FormatException('请先完成 GitHub 登录或填写完整同步配置');
    }
    final dirUri = _contentsUri(config, _projectsDirPath(config), withRef: true);
    final listResp = await _client
        .get(dirUri, headers: _headers(config))
        .timeout(_httpTimeout);
    if (listResp.statusCode == 404) {
      return const <GitHubPulledProject>[];
    }
    if (listResp.statusCode < 200 || listResp.statusCode >= 300) {
      throw Exception('拉取云端项目目录失败 (${listResp.statusCode})');
    }

    final entries = jsonDecode(listResp.body);
    if (entries is! List) return const <GitHubPulledProject>[];

    final toFetch = <({String name, String path})>[];
    for (final raw in entries) {
      if (raw is! Map) continue;
      final name = raw['name']?.toString() ?? '';
      final path = raw['path']?.toString() ?? '';
      if (!name.toLowerCase().endsWith('.json') || path.isEmpty) continue;

      final entrySha = raw['sha']?.toString().trim() ?? '';
      if (name.toLowerCase().endsWith('.json') && entrySha.isNotEmpty) {
        final candidateId = name.substring(0, name.length - 5);
        final knownSha = knownRemoteShas[candidateId]?.trim();
        if (candidateId.isNotEmpty &&
            knownSha != null &&
            knownSha.isNotEmpty &&
            knownSha == entrySha) {
          onSkippedUnchanged?.call(candidateId);
          continue;
        }
      }

      toFetch.add((name: name, path: path));
    }

    final out = <GitHubPulledProject>[];
    for (var i = 0; i < toFetch.length; i += _pullBatchSize) {
      final slice =
          toFetch.skip(i).take(_pullBatchSize).toList(growable: false);
      final results = await Future.wait(
        slice.map((entry) => _fetchRemoteProjectFile(config, entry.path)),
      );
      for (var j = 0; j < slice.length; j++) {
        final name = slice[j].name;
        final fileState = results[j];
        if (fileState.statusCode != 200) {
          onWarning?.call('跳过 $name：拉取失败 (${fileState.statusCode})');
          continue;
        }
        if (fileState.contentBase64 == null ||
            fileState.contentBase64!.isEmpty) {
          onWarning?.call('跳过 $name：远端内容为空');
          continue;
        }
        final proj = fileState.project;
        if (proj == null) {
          onWarning?.call(
            '跳过 $name：解析失败${fileState.decodeError == null ? '' : '（${fileState.decodeError}）'}',
          );
          continue;
        }
        if (proj.nodes.isEmpty) {
          onWarning?.call('跳过 $name：项目无有效节点');
          continue;
        }
        out.add(
          GitHubPulledProject(
            project: proj,
            remoteSha: fileState.sha ?? '',
          ),
        );
      }
    }
    return out;
  }

  /// 将文件节点二进制内容上传至绑定的 GitHub 同步仓库（支持 409 SHA 重试与 20 MB 上限保护）。
  Future<GitHubUploadedFile> uploadBinaryFile(
    GitHubSyncConfig config, {
    required String remotePath,
    required Uint8List bytes,
    String? existingSha,
    String? commitMessage,
  }) async {
    if (!config.isConfigured) {
      throw const FormatException('GitHub 同步尚未配置');
    }
    if (bytes.length > maxBinaryUploadBytes) {
      throw const FormatException('文件超过 20 MB 上限，无法同步至 GitHub 仓库');
    }
    final cleanPath = remotePath.trim().replaceAll(RegExp(r'^/+'), '');
    if (cleanPath.isEmpty || cleanPath.contains('..')) {
      throw const FormatException('远端文件路径无效');
    }

    String? sha = existingSha?.trim().isNotEmpty == true
        ? existingSha!.trim()
        : null;
    if (sha == null) {
      final checkResp = await _client
          .get(
            _contentsUri(config, cleanPath, withRef: true),
            headers: _headers(config),
          )
          .timeout(_httpTimeout);
      if (checkResp.statusCode == 200) {
        final meta = jsonDecode(checkResp.body);
        if (meta is Map<String, dynamic>) {
          sha = meta['sha']?.toString();
        }
      } else if (checkResp.statusCode != 404) {
        throw Exception('查询远端文件状态失败 (${checkResp.statusCode})');
      }
    }

    final encodedContent = base64Encode(bytes);
    final branch = config.branch.trim();
    final msg = commitMessage ?? 'sync(exmind): upload asset $cleanPath';

    Future<http.Response> sendPut(String? currentSha) {
      final body = <String, dynamic>{
        'message': msg,
        'content': encodedContent,
        'branch': branch,
        'sha': ?currentSha,
      };
      return _client
          .put(
            _contentsUri(config, cleanPath, withRef: false),
            headers: _headers(config),
            body: jsonEncode(body),
          )
          .timeout(_httpTimeout);
    }

    var putResp = await sendPut(sha);
    if (putResp.statusCode == 409) {
      final refetch = await _client
          .get(
            _contentsUri(config, cleanPath, withRef: true),
            headers: _headers(config),
          )
          .timeout(_httpTimeout);
      if (refetch.statusCode == 200) {
        final meta = jsonDecode(refetch.body);
        if (meta is Map<String, dynamic>) {
          sha = meta['sha']?.toString();
        }
      }
      putResp = await sendPut(sha);
    }
    if (putResp.statusCode < 200 || putResp.statusCode >= 300) {
      throw Exception('上传文件至 GitHub 失败 (${putResp.statusCode})：${putResp.body}');
    }

    final data = jsonDecode(putResp.body) as Map<String, dynamic>;
    final content = data['content'] as Map<String, dynamic>?;
    final owner = Uri.encodeComponent(config.owner.trim());
    final repo = Uri.encodeComponent(config.repo.trim());
    final encodedBranch = Uri.encodeComponent(branch);
    final encodedSegments =
        cleanPath.split('/').map(Uri.encodeComponent).join('/');
    final htmlUrl = content?['html_url']?.toString().trim().isNotEmpty == true
        ? content!['html_url'].toString().trim()
        : 'https://github.com/$owner/$repo/blob/$encodedBranch/$encodedSegments';
    final downloadUrl =
        content?['download_url']?.toString().trim().isNotEmpty == true
            ? content!['download_url'].toString().trim()
            : 'https://raw.githubusercontent.com/$owner/$repo/$encodedBranch/$encodedSegments';
    final newSha = content?['sha']?.toString() ?? sha ?? '';
    return GitHubUploadedFile(
      remotePath: cleanPath,
      sha: newSha,
      htmlUrl: htmlUrl,
      downloadUrl: downloadUrl,
      sizeBytes: bytes.length,
    );
  }

  /// 从绑定的 GitHub 同步仓库下载二进制文件内容（支持 raw、JSON content 与 Git Blob 回退）。
  Future<Uint8List> downloadBinaryFile(
    GitHubSyncConfig config, {
    required String remotePath,
    String? expectedSha,
  }) async {
    if (!config.isConfigured) {
      throw const FormatException('GitHub 同步尚未配置');
    }
    final cleanPath = remotePath.trim().replaceAll(RegExp(r'^/+'), '');
    if (cleanPath.isEmpty || cleanPath.contains('..')) {
      throw const FormatException('远端文件路径无效');
    }
    final headers = <String, String>{
      ..._headers(config),
      'Accept': 'application/vnd.github.raw+json',
    };
    final resp = await _client
        .get(
          _contentsUri(config, cleanPath, withRef: true),
          headers: headers,
        )
        .timeout(_httpTimeout);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('下载远端文件失败 (${resp.statusCode})');
    }
    final contentType = (resp.headers['content-type'] ?? '').toLowerCase();
    if (contentType.contains('application/json')) {
      final decoded = jsonDecode(resp.body);
      if (decoded is Map<String, dynamic>) {
        final sha = decoded['sha']?.toString() ?? expectedSha;
        var rawB64 =
            (decoded['content'] as String?)?.replaceAll(RegExp(r'\s+'), '');
        if ((rawB64 == null || rawB64.isEmpty) &&
            sha != null &&
            sha.isNotEmpty) {
          rawB64 = await _fetchBlobContentBase64(config, sha);
        }
        if (rawB64 != null && rawB64.isNotEmpty) {
          final bytes = Uint8List.fromList(base64Decode(rawB64));
          if (bytes.length > maxBinaryUploadBytes) {
            throw const FormatException('远端文件超过 20 MB 上限');
          }
          return bytes;
        }
      }
      throw const FormatException('远端文件内容为空或格式异常');
    }
    if (resp.bodyBytes.length > maxBinaryUploadBytes) {
      throw const FormatException('远端文件超过 20 MB 上限');
    }
    return Uint8List.fromList(resp.bodyBytes);
  }

  void close() => _client.close();
}
