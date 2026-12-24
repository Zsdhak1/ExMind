import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/github_sync_config.dart';
import '../models/mind_map_project.dart';

enum GitHubPushOutcome {
  synced,
  conflict,
  failed,
}

class GitHubPushResult {
  const GitHubPushResult({
    required this.outcome,
    required this.message,
    this.remoteSha,
    this.remoteProject,
  });

  final GitHubPushOutcome outcome;
  final String message;
  final String? remoteSha;
  final MindMapProject? remoteProject;
}

class GitHubPulledProject {
  const GitHubPulledProject({
    required this.project,
    required this.remoteSha,
  });

  final MindMapProject project;
  final String remoteSha;
}

/// 基于 GitHub REST Contents API 的纯 Dart 私有库同步服务（支持 SHA 冲突检测与可注入测试 Client）。
class GitHubSyncService {
  GitHubSyncService({http.Client? client}) : _client = client ?? http.Client();

  static const String _apiHost = 'https://api.github.com';
  final http.Client _client;

  Map<String, String> _headers(GitHubSyncConfig config) => <String, String>{
        'Authorization': 'Bearer ${config.token.trim()}',
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
        'Content-Type': 'application/json; charset=utf-8',
        'User-Agent': 'ExMind-Desktop',
      };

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
    final encodedPath =
        path.split('/').map(Uri.encodeComponent).join('/');
    final base = '$_apiHost/repos/$owner/$repo/contents/$encodedPath';
    if (!withRef) return Uri.parse(base);
    final branch = Uri.encodeQueryComponent(config.branch.trim());
    return Uri.parse('$base?ref=$branch');
  }

  /// 测试 GitHub PAT 与目标仓库连通性及写权限。
  Future<String> testConnection(GitHubSyncConfig config) async {
    if (!config.isConfigured) {
      throw const FormatException('请先填写仓库所有者、仓库名与 GitHub PAT Token');
    }
    final owner = Uri.encodeComponent(config.owner.trim());
    final repo = Uri.encodeComponent(config.repo.trim());
    final uri = Uri.parse('$_apiHost/repos/$owner/$repo');
    final resp = await _client.get(uri, headers: _headers(config));
    if (resp.statusCode == 401) {
      throw Exception('认证失败 (401)：PAT Token 无效或已过期');
    }
    if (resp.statusCode == 404) {
      throw Exception('未找到仓库 ${config.repoFullName} (404)，请确认仓库名或 PAT 仓库权限');
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('连接失败 (${resp.statusCode})：${resp.body}');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final isPrivate = data['private'] == true;
    final fullName = data['full_name']?.toString() ?? config.repoFullName;
    final canPush = (data['permissions'] as Map?)?['push'] != false;
    if (!canPush) {
      throw Exception('仓库 $fullName 仅可读，当前 PAT 缺少 contents:write 写入权限');
    }
    return '连接成功：$fullName（${isPrivate ? '私有库' : '公开库'}）';
  }

  /// 推送单个项目到 GitHub，自动校验远端 SHA 防止多端覆盖冲突。
  Future<GitHubPushResult> pushProject(
    GitHubSyncConfig config,
    MindMapProject project, {
    String? knownRemoteSha,
    bool forceOverwrite = false,
  }) async {
    if (!config.isConfigured) {
      return const GitHubPushResult(
        outcome: GitHubPushOutcome.failed,
        message: 'GitHub 同步尚未配置',
      );
    }

    final remotePath = _projectRemotePath(config, project.id);
    String? existingRemoteSha;
    MindMapProject? existingRemoteProject;

    // 1. 先检查远端当前 SHA
    final getResp = await _client.get(
      _contentsUri(config, remotePath, withRef: true),
      headers: _headers(config),
    );
    if (getResp.statusCode == 200) {
      final meta = jsonDecode(getResp.body) as Map<String, dynamic>;
      existingRemoteSha = meta['sha']?.toString();
      final rawB64 = (meta['content'] as String?)?.replaceAll('\n', '');
      if (rawB64 != null && rawB64.isNotEmpty) {
        try {
          final decoded = utf8.decode(base64Decode(rawB64));
          final map = jsonDecode(decoded);
          if (map is Map<String, dynamic>) {
            existingRemoteProject = MindMapProject.fromJson(map);
          }
        } catch (_) {}
      }

      // SHA 冲突检测：若远端已存在文件且本地记录的基准 SHA 与远端不一致（或本地无基准但远端已有内容）
      final shaDiverged = existingRemoteSha != null &&
          (knownRemoteSha == null || knownRemoteSha != existingRemoteSha);
      if (shaDiverged && !forceOverwrite) {
        return GitHubPushResult(
          outcome: GitHubPushOutcome.conflict,
          message: '检测到远端文件已被其他设备更新（SHA 不一致），请选择「拉取云端」或「覆盖云端」',
          remoteSha: existingRemoteSha,
          remoteProject: existingRemoteProject,
        );
      }
    } else if (getResp.statusCode != 404) {
      return GitHubPushResult(
        outcome: GitHubPushOutcome.failed,
        message: '查询远端状态失败 (${getResp.statusCode})',
      );
    }

    // 2. PUT 提交最新项目 JSON
    final prettyJson = const JsonEncoder.withIndent('  ').convert(project.toJson());
    final encodedContent = base64Encode(utf8.encode(prettyJson));
    final body = <String, dynamic>{
      'message': 'sync(exmind): update ${project.name} (${project.id})',
      'content': encodedContent,
      'branch': config.branch.trim(),
      'sha': ?existingRemoteSha,
    };

    final putResp = await _client.put(
      _contentsUri(config, remotePath, withRef: false),
      headers: _headers(config),
      body: jsonEncode(body),
    );
    if (putResp.statusCode == 409) {
      return GitHubPushResult(
        outcome: GitHubPushOutcome.conflict,
        message: '提交时发生远端并发冲突 (409)，请重试或拉取最新版本',
        remoteSha: existingRemoteSha,
        remoteProject: existingRemoteProject,
      );
    }
    if (putResp.statusCode < 200 || putResp.statusCode >= 300) {
      return GitHubPushResult(
        outcome: GitHubPushOutcome.failed,
        message: '推送失败 (${putResp.statusCode})：${putResp.body}',
      );
    }

    final putData = jsonDecode(putResp.body) as Map<String, dynamic>;
    final newSha = (putData['content'] as Map?)?['sha']?.toString();
    return GitHubPushResult(
      outcome: GitHubPushOutcome.synced,
      message: '已同步「${project.name}」到 ${config.repoFullName}',
      remoteSha: newSha,
    );
  }

  /// 从 GitHub 私有库拉取 `{basePath}/projects/*.json` 下全部导图项目。
  Future<List<GitHubPulledProject>> pullAllProjects(
    GitHubSyncConfig config,
  ) async {
    if (!config.isConfigured) {
      throw const FormatException('请先填写完整的 GitHub 同步配置');
    }
    final dirUri = _contentsUri(config, _projectsDirPath(config), withRef: true);
    final listResp = await _client.get(dirUri, headers: _headers(config));
    if (listResp.statusCode == 404) {
      return const <GitHubPulledProject>[];
    }
    if (listResp.statusCode < 200 || listResp.statusCode >= 300) {
      throw Exception('拉取云端项目目录失败 (${listResp.statusCode})');
    }

    final entries = jsonDecode(listResp.body);
    if (entries is! List) return const <GitHubPulledProject>[];

    final out = <GitHubPulledProject>[];
    for (final raw in entries) {
      if (raw is! Map) continue;
      final name = raw['name']?.toString() ?? '';
      final path = raw['path']?.toString() ?? '';
      if (!name.toLowerCase().endsWith('.json') || path.isEmpty) continue;

      final fileResp = await _client.get(
        _contentsUri(config, path, withRef: true),
        headers: _headers(config),
      );
      if (fileResp.statusCode != 200) continue;
      final fileMap = jsonDecode(fileResp.body) as Map<String, dynamic>;
      final sha = fileMap['sha']?.toString() ?? '';
      final b64 = (fileMap['content'] as String?)?.replaceAll('\n', '') ?? '';
      if (b64.isEmpty) continue;
      try {
        final decoded = utf8.decode(base64Decode(b64));
        final projJson = jsonDecode(decoded);
        if (projJson is Map<String, dynamic>) {
          final proj = MindMapProject.fromJson(projJson);
          if (proj.nodes.isNotEmpty) {
            out.add(GitHubPulledProject(project: proj, remoteSha: sha));
          }
        }
      } catch (_) {}
    }
    return out;
  }

  void close() => _client.close();
}
