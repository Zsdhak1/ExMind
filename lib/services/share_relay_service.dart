import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/mind_map_project.dart';

/// 临时分享创建成功后的服务端返回值。
class CreatedShareResult {
  const CreatedShareResult({
    required this.shareId,
    required this.shareUrl,
    required this.title,
    required this.createdAt,
    required this.expiresAt,
    required this.deleteToken,
    required this.sizeBytes,
  });

  final String shareId;
  final String shareUrl;
  final String title;
  final DateTime createdAt;
  final DateTime expiresAt;
  final String deleteToken;
  final int sizeBytes;
}

/// 从临时分享中转服务拉取到的导图快照。
class FetchedShareResult {
  const FetchedShareResult({
    required this.shareId,
    required this.title,
    required this.createdAt,
    required this.expiresAt,
    required this.project,
  });

  final String shareId;
  final String title;
  final DateTime createdAt;
  final DateTime expiresAt;
  final MindMapProject project;
}

/// 临时分享中转请求异常（附带可直接面向用户展示的中文错误信息）。
class ShareRelayException implements Exception {
  const ShareRelayException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// ExMind 在线临时分享中转客户端服务。
///
/// 上传前会对导图快照做深度脱敏（移除本机磁盘路径与工作区目录），
/// 保留导图结构、备注、缩略图与公开网页链接，避免泄露分享者本地隐私。
class ShareRelayService {
  ShareRelayService({
    this._client,
    String? baseUrl,
    this.timeout = const Duration(seconds: 20),
  }) : baseUrl = _normalizeBaseUrl(baseUrl ?? resolveDefaultBaseUrl());

  static const String defaultRelayBaseUrl = 'https://exmind.hljup.cn';
  static const int maxUploadBytes = 5 * 1024 * 1024;
  static const int defaultTtlHours = 72;
  static final RegExp shareIdPattern = RegExp(r'^[A-Za-z0-9_-]{6,32}$');
  static final RegExp _windowsDrivePrefix = RegExp(r'^[A-Za-z]:[\\/]');

  final http.Client? _client;
  final String baseUrl;
  final Duration timeout;

  /// 解析当前运行环境下的默认中转服务基地址。
  static String resolveDefaultBaseUrl() {
    if (kIsWeb) {
      final uri = Uri.base;
      final isHttp = uri.scheme == 'http' || uri.scheme == 'https';
      final isLocalHost = uri.host == 'localhost' ||
          uri.host == '127.0.0.1' ||
          uri.host == '[::1]';
      if (isHttp && uri.host.isNotEmpty && !isLocalHost) {
        return uri.origin;
      }
    }
    return defaultRelayBaseUrl;
  }

  static String _normalizeBaseUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return defaultRelayBaseUrl;
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  /// 从完整分享 URL 或裸分享 ID 中解析出合法的 `shareId`，无效则返回 `null`。
  static String? parseShareIdFromInput(String rawInput) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) return null;
    if (shareIdPattern.hasMatch(trimmed)) {
      return trimmed;
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.scheme.isEmpty) return null;
    final fromQuery = uri.queryParameters['share']?.trim();
    if (fromQuery != null && shareIdPattern.hasMatch(fromQuery)) {
      return fromQuery;
    }
    return null;
  }

  /// 生成适合公开临时分享的导图 JSON 副本，不修改原始 [MindMapProject] 实例。
  static Map<String, dynamic> sanitizeProjectForShare(MindMapProject project) {
    final cloned =
        jsonDecode(jsonEncode(project.toJson())) as Map<String, dynamic>;
    _sanitizeNodesMap(cloned['nodes']);
    final sheets = cloned['sheets'];
    if (sheets is List) {
      for (final sheet in sheets) {
        if (sheet is Map<String, dynamic>) {
          _sanitizeNodesMap(sheet['nodes']);
        }
      }
    }
    return cloned;
  }

  static void _sanitizeNodesMap(dynamic rawNodes) {
    if (rawNodes is! Map<String, dynamic>) return;
    for (final value in rawNodes.values) {
      if (value is! Map<String, dynamic>) continue;

      final payload = value['payload'];
      if (payload is Map<String, dynamic>) {
        payload.remove('imageLocalPath');
        payload.remove('imageManagedPath');
        final thumbKey = payload['thumbnailSourceKey'];
        if (thumbKey is String && _looksLikeLocalPath(thumbKey)) {
          payload.remove('thumbnailSourceKey');
        }
        final fileRef = payload['fileRef'];
        if (fileRef is Map<String, dynamic>) {
          _sanitizeAttachmentMap(fileRef);
        }
      }

      final attachments = value['attachments'];
      if (attachments is List) {
        for (final item in attachments) {
          if (item is Map<String, dynamic>) {
            _sanitizeAttachmentMap(item);
          }
        }
      }

      final harness = value['harness'];
      if (harness is Map<String, dynamic>) {
        harness.remove('workspacePath');
        harness.remove('resumeCommand');
      }
    }
  }

  static void _sanitizeAttachmentMap(Map<String, dynamic> map) {
    map.remove('localPath');
    final isUrl = map['isUrl'] == true;
    if (!isUrl && map.containsKey('target')) {
      map['target'] = '';
    }
  }

  static bool _looksLikeLocalPath(String value) {
    return value.contains('/') ||
        value.contains('\\') ||
        _windowsDrivePrefix.hasMatch(value);
  }

  /// 上传脱敏后的导图快照并创建临时分享链接。
  Future<CreatedShareResult> createShare(
    MindMapProject project, {
    int ttlHours = defaultTtlHours,
  }) async {
    final sanitized = sanitizeProjectForShare(project);
    final title = project.name.trim().isEmpty ? '未命名导图' : project.name.trim();
    final encodedBody = utf8.encode(
      jsonEncode(<String, dynamic>{
        'project': sanitized,
        'title': title,
        'ttlHours': ttlHours,
      }),
    );
    if (encodedBody.length > maxUploadBytes) {
      throw const ShareRelayException(
        '导图体积超过 5 MB 限制，请精简部分内容后重试',
        statusCode: 413,
      );
    }

    final ownsClient = _client == null;
    final client = _client ?? http.Client();
    try {
      final resp = await client
          .post(
            Uri.parse('$baseUrl/api/share'),
            headers: const <String, String>{
              'Content-Type': 'application/json; charset=utf-8',
              'Accept': 'application/json',
            },
            body: encodedBody,
          )
          .timeout(timeout);
      final data = _decodeJsonBytes(resp.bodyBytes);
      if (resp.statusCode != 200 && resp.statusCode != 201) {
        throw _buildHttpException(resp.statusCode, data);
      }
      final shareId = data['shareId']?.toString().trim() ?? '';
      final shareUrl = data['shareUrl']?.toString().trim() ?? '';
      final deleteToken = data['deleteToken']?.toString().trim() ?? '';
      if (shareId.isEmpty || shareUrl.isEmpty || deleteToken.isEmpty) {
        throw const ShareRelayException('服务器返回的分享信息不完整，请稍后重试');
      }
      return CreatedShareResult(
        shareId: shareId,
        shareUrl: shareUrl,
        title: data['title']?.toString() ?? title,
        createdAt: _parseTimestamp(data['createdAt']),
        expiresAt: _parseTimestamp(data['expiresAt']),
        deleteToken: deleteToken,
        sizeBytes: (data['sizeBytes'] as num?)?.toInt() ?? encodedBody.length,
      );
    } on ShareRelayException {
      rethrow;
    } on TimeoutException {
      throw const ShareRelayException('连接分享服务器超时，请检查网络后重试');
    } on http.ClientException {
      throw const ShareRelayException('无法连接分享服务器，请检查网络后重试');
    } on FormatException {
      throw const ShareRelayException('分享服务器响应格式异常，请稍后重试');
    } finally {
      if (ownsClient) client.close();
    }
  }

  /// 根据分享链接或分享 ID 拉取远程导图快照。
  Future<FetchedShareResult> fetchShare(String shareIdOrUrl) async {
    final shareId = parseShareIdFromInput(shareIdOrUrl);
    if (shareId == null) {
      throw const ShareRelayException('请输入有效的分享链接或分享 ID', statusCode: 400);
    }

    final ownsClient = _client == null;
    final client = _client ?? http.Client();
    try {
      final resp = await client
          .get(
            Uri.parse('$baseUrl/api/share/$shareId'),
            headers: const <String, String>{'Accept': 'application/json'},
          )
          .timeout(timeout);
      final data = _decodeJsonBytes(resp.bodyBytes);
      if (resp.statusCode != 200) {
        throw _buildHttpException(resp.statusCode, data);
      }
      final rawProject = data['project'];
      if (rawProject is! Map<String, dynamic> ||
          rawProject['nodes'] is! Map<String, dynamic>) {
        throw const ShareRelayException('分享数据格式异常，无法打开该导图');
      }
      final project = MindMapProject.fromJson(rawProject);
      return FetchedShareResult(
        shareId: data['shareId']?.toString() ?? shareId,
        title: data['title']?.toString() ?? project.name,
        createdAt: _parseTimestamp(data['createdAt']),
        expiresAt: _parseTimestamp(data['expiresAt']),
        project: project,
      );
    } on ShareRelayException {
      rethrow;
    } on TimeoutException {
      throw const ShareRelayException('读取分享导图超时，请检查网络后重试');
    } on http.ClientException {
      throw const ShareRelayException('无法连接分享服务器，请检查网络后重试');
    } on FormatException {
      throw const ShareRelayException('分享服务器响应格式异常，请稍后重试');
    } finally {
      if (ownsClient) client.close();
    }
  }

  /// 使用创建时获得的 `deleteToken` 立即撤销并删除服务器上的分享快照。
  Future<void> revokeShare({
    required String shareId,
    required String deleteToken,
  }) async {
    final normalizedId = shareId.trim();
    if (!shareIdPattern.hasMatch(normalizedId)) {
      throw const ShareRelayException('分享 ID 格式不正确', statusCode: 400);
    }
    if (deleteToken.trim().isEmpty) {
      throw const ShareRelayException('缺少撤销令牌，无法撤销分享', statusCode: 403);
    }

    final ownsClient = _client == null;
    final client = _client ?? http.Client();
    try {
      final resp = await client
          .delete(
            Uri.parse('$baseUrl/api/share/$normalizedId'),
            headers: <String, String>{
              'Accept': 'application/json',
              'X-Share-Delete-Token': deleteToken.trim(),
            },
          )
          .timeout(timeout);
      if (resp.statusCode == 200 || resp.statusCode == 204) {
        return;
      }
      final data = _decodeJsonBytes(resp.bodyBytes);
      throw _buildHttpException(resp.statusCode, data);
    } on ShareRelayException {
      rethrow;
    } on TimeoutException {
      throw const ShareRelayException('撤销分享超时，请稍后重试');
    } on http.ClientException {
      throw const ShareRelayException('无法连接分享服务器，请检查网络后重试');
    } on FormatException {
      throw const ShareRelayException('分享服务器响应格式异常，请稍后重试');
    } finally {
      if (ownsClient) client.close();
    }
  }

  static Map<String, dynamic> _decodeJsonBytes(List<int> bodyBytes) {
    if (bodyBytes.isEmpty) return <String, dynamic>{};
    final body = utf8.decode(bodyBytes);
    if (body.trim().isEmpty) return <String, dynamic>{};
    final decoded = jsonDecode(body);
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
    throw const FormatException('Expected JSON object');
  }

  static DateTime _parseTimestamp(dynamic raw) {
    if (raw is String) {
      final parsed = DateTime.tryParse(raw);
      if (parsed != null) return parsed.toLocal();
    }
    return DateTime.now();
  }

  static ShareRelayException _buildHttpException(
    int statusCode,
    Map<String, dynamic> data,
  ) {
    final serverMessage = data['message']?.toString().trim();
    final message = switch (statusCode) {
      400 => (serverMessage != null && serverMessage.isNotEmpty)
          ? serverMessage
          : '分享请求参数不正确',
      403 => '撤销令牌无效，无法删除该分享链接',
      404 => '分享链接不存在或已被撤销',
      410 => '分享链接已过期',
      413 => '导图体积超过 5 MB 限制',
      _ => (serverMessage != null && serverMessage.isNotEmpty)
          ? serverMessage
          : '分享服务请求失败（HTTP $statusCode）',
    };
    return ShareRelayException(message, statusCode: statusCode);
  }
}
