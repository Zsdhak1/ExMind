import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/mind_map_project.dart';
import '../models/mind_node.dart';
import '../models/share_link_record.dart';

/// 临时在线文件上传成功后的服务端返回值。
class UploadedShareFileResult {
  const UploadedShareFileResult({
    required this.fileId,
    required this.fileName,
    required this.mimeType,
    required this.sizeBytes,
    required this.viewUrl,
    required this.downloadUrl,
    required this.deleteToken,
    required this.createdAt,
    required this.expiresAt,
  });

  final String fileId;
  final String fileName;
  final String mimeType;
  final int sizeBytes;
  final String viewUrl;
  final String downloadUrl;
  final String deleteToken;
  final DateTime createdAt;
  final DateTime expiresAt;
}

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
    this.uploadedFiles = const <UploadedShareFileResult>[],
    this.skippedOnlineFileNames = const <String>[],
  });

  final String shareId;
  final String shareUrl;
  final String title;
  final DateTime createdAt;
  final DateTime expiresAt;
  final String deleteToken;
  final int sizeBytes;
  final List<UploadedShareFileResult> uploadedFiles;
  final List<String> skippedOnlineFileNames;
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

/// 临时分享或文件直链撤销结果（含关联在线文件级联清理统计）。
class ShareRevokeResult {
  const ShareRevokeResult({
    required this.ok,
    required this.alreadyGone,
    required this.revokedFileCount,
    required this.failedFileCount,
    required this.message,
  });

  final bool ok;
  final bool alreadyGone;
  final int revokedFileCount;
  final int failedFileCount;
  final String message;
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
  static const int maxFileUploadBytes = 15 * 1024 * 1024;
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
        payload.remove('remoteRepoPath');
        payload.remove('remoteFileSha');
        payload.remove('remoteContentHash');
        final thumbKey = payload['thumbnailSourceKey'];
        if (thumbKey is String && _looksLikeLocalPath(thumbKey)) {
          payload.remove('thumbnailSourceKey');
        }
        final isOnlineViewable = payload['onlineViewable'] == true;
        String? strippedOnlineUrl;
        String? strippedDownloadUrl;
        if (!isOnlineViewable) {
          strippedOnlineUrl = payload['onlineViewUrl']?.toString().trim();
          strippedDownloadUrl = payload['onlineDownloadUrl']?.toString().trim();
          payload.remove('onlineViewUrl');
          payload.remove('onlineDownloadUrl');
          payload.remove('remoteFileId');
          payload.remove('onlineUploadedAt');
        }
        final fileRef = payload['fileRef'];
        if (fileRef is Map<String, dynamic>) {
          final fallback = fileRef['webFallbackUrl']?.toString().trim();
          final shouldStripFallback = !isOnlineViewable &&
              fallback != null &&
              fallback.isNotEmpty &&
              ((strippedOnlineUrl != null && fallback == strippedOnlineUrl) ||
                  (strippedDownloadUrl != null &&
                      fallback == strippedDownloadUrl) ||
                  fallback.contains('/api/share/files/'));
          _sanitizeAttachmentMap(fileRef, keepWebUrl: !shouldStripFallback);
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

  static void _sanitizeAttachmentMap(
    Map<String, dynamic> map, {
    bool keepWebUrl = true,
  }) {
    map.remove('localPath');
    if (!keepWebUrl) {
      map.remove('webFallbackUrl');
    }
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

  /// 上传单个标记为「可在线查看」的文件到中转服务 `/api/share/files`。
  Future<UploadedShareFileResult> uploadShareFile(
    Uint8List bytes, {
    required String fileName,
    String? mimeType,
    int ttlHours = defaultTtlHours,
  }) async {
    if (bytes.isEmpty) {
      throw const ShareRelayException('文件内容为空，无法上传', statusCode: 400);
    }
    if (bytes.length > maxFileUploadBytes) {
      throw const ShareRelayException(
        '单个在线文件超过 15 MB 限制，请压缩或精简后重试',
        statusCode: 413,
      );
    }
    final safeName = fileName.trim().isEmpty ? 'file.bin' : fileName.trim();
    final safeMime = (mimeType?.trim().isNotEmpty == true)
        ? mimeType!.trim()
        : 'application/octet-stream';

    final ownsClient = _client == null;
    final client = _client ?? http.Client();
    try {
      final resp = await client
          .post(
            Uri.parse('$baseUrl/api/share/files'),
            headers: <String, String>{
              'Content-Type': 'application/octet-stream',
              'Accept': 'application/json',
              'X-File-Name': Uri.encodeComponent(safeName),
              'X-File-Mime': safeMime,
              'X-Share-Ttl-Hours': '$ttlHours',
            },
            body: bytes,
          )
          .timeout(const Duration(seconds: 60));
      final data = _decodeJsonBytes(resp.bodyBytes);
      if (resp.statusCode != 200 && resp.statusCode != 201) {
        throw _buildHttpException(resp.statusCode, data);
      }
      final fileId = data['fileId']?.toString().trim() ?? '';
      final viewUrl = data['viewUrl']?.toString().trim() ?? '';
      final downloadUrl = data['downloadUrl']?.toString().trim() ?? '';
      final deleteToken = data['deleteToken']?.toString().trim() ?? '';
      if (fileId.isEmpty || viewUrl.isEmpty || deleteToken.isEmpty) {
        throw const ShareRelayException('服务器返回的在线文件信息不完整，请稍后重试');
      }
      return UploadedShareFileResult(
        fileId: fileId,
        fileName: data['fileName']?.toString() ?? safeName,
        mimeType: data['mimeType']?.toString() ?? safeMime,
        sizeBytes: (data['sizeBytes'] as num?)?.toInt() ?? bytes.length,
        viewUrl: viewUrl,
        downloadUrl: downloadUrl.isEmpty ? '$viewUrl?download=1' : downloadUrl,
        deleteToken: deleteToken,
        createdAt: _parseTimestamp(data['createdAt']),
        expiresAt: _parseTimestamp(data['expiresAt']),
      );
    } on ShareRelayException {
      rethrow;
    } on TimeoutException {
      throw const ShareRelayException('上传在线文件超时，请检查网络后重试');
    } on http.ClientException {
      throw const ShareRelayException('无法连接文件分享服务器，请检查网络后重试');
    } on FormatException {
      throw const ShareRelayException('分享服务器响应格式异常，请稍后重试');
    } finally {
      if (ownsClient) client.close();
    }
  }

  /// 撤销已上传的临时在线文件。
  Future<void> revokeShareFile({
    required String fileId,
    required String deleteToken,
  }) async {
    final normalizedId = fileId.trim();
    if (!shareIdPattern.hasMatch(normalizedId) || deleteToken.trim().isEmpty) {
      return;
    }
    final ownsClient = _client == null;
    final client = _client ?? http.Client();
    try {
      await client
          .delete(
            Uri.parse('$baseUrl/api/share/files/$normalizedId'),
            headers: <String, String>{
              'Accept': 'application/json',
              'X-Share-Delete-Token': deleteToken.trim(),
            },
          )
          .timeout(timeout);
    } finally {
      if (ownsClient) client.close();
    }
  }

  /// 扫描全项目内所有已标记 `onlineViewable` 的文件节点，按需中转上传后创建分享快照；
  /// 若创建分享快照失败，自动尽力回滚已上传的临时文件。
  Future<CreatedShareResult> createShareWithOnlineFiles(
    MindMapProject project, {
    required Future<Uint8List?> Function(MindNode node) resolveFileBytes,
    int ttlHours = defaultTtlHours,
    void Function(int done, int total, String fileName)? onFileProgress,
  }) async {
    final targets = <MindNode>[];
    final nodeIdsByDedup = <String, List<String>>{};
    for (final sheet in project.resolvedSheets) {
      for (final node in sheet.nodes.values) {
        final p = node.payload;
        if (node.kind != NodeKind.file || p == null || !p.onlineViewable) {
          continue;
        }
        final existingRelay = p.onlineViewUrl?.trim() ?? '';
        if (existingRelay.startsWith('$baseUrl/api/share/files/')) {
          continue;
        }
        final dedup = _onlineFileDedupKey(node);
        final list = nodeIdsByDedup.putIfAbsent(dedup, () => <String>[]);
        if (list.isEmpty) {
          targets.add(node);
        }
        list.add(node.id);
      }
    }

    final uploadedByNodeId = <String, UploadedShareFileResult>{};
    final uploadedFiles = <UploadedShareFileResult>[];
    final skippedNames = <String>[];

    for (var i = 0; i < targets.length; i++) {
      final node = targets[i];
      final fileName = node.payload?.fileRef?.name ?? node.title;
      onFileProgress?.call(i + 1, targets.length, fileName);
      final key = _onlineFileDedupKey(node);
      Uint8List? bytes;
      try {
        bytes = await resolveFileBytes(node);
      } catch (_) {
        bytes = null;
      }
      if (bytes == null || bytes.isEmpty || bytes.length > maxFileUploadBytes) {
        skippedNames.add(fileName);
        continue;
      }
      try {
        final uploaded = await uploadShareFile(
          bytes,
          fileName: fileName,
          mimeType: node.payload?.fileRef?.mimeType,
          ttlHours: ttlHours,
        );
        for (final nodeId in nodeIdsByDedup[key] ?? const <String>[]) {
          uploadedByNodeId[nodeId] = uploaded;
        }
        uploadedFiles.add(uploaded);
      } catch (_) {
        skippedNames.add(fileName);
      }
    }

    final sanitized = sanitizeProjectForShare(project);
    if (uploadedByNodeId.isNotEmpty) {
      _injectUploadedFilesIntoSanitizedMap(
        sanitized['nodes'],
        uploadedByNodeId,
      );
      final sheets = sanitized['sheets'];
      if (sheets is List) {
        for (final sheet in sheets) {
          if (sheet is Map<String, dynamic>) {
            _injectUploadedFilesIntoSanitizedMap(
              sheet['nodes'],
              uploadedByNodeId,
            );
          }
        }
      }
    }

    try {
      final created = await _postSanitizedShare(
        sanitized,
        title: project.name.trim().isEmpty ? '未命名导图' : project.name.trim(),
        ttlHours: ttlHours,
      );
      return CreatedShareResult(
        shareId: created.shareId,
        shareUrl: created.shareUrl,
        title: created.title,
        createdAt: created.createdAt,
        expiresAt: created.expiresAt,
        deleteToken: created.deleteToken,
        sizeBytes: created.sizeBytes,
        uploadedFiles: uploadedFiles,
        skippedOnlineFileNames: skippedNames,
      );
    } catch (_) {
      for (final file in uploadedFiles) {
        try {
          await revokeShareFile(
            fileId: file.fileId,
            deleteToken: file.deleteToken,
          );
        } catch (_) {}
      }
      rethrow;
    }
  }

  static String _onlineFileDedupKey(MindNode node) {
    final p = node.payload;
    final repoPath = p?.remoteRepoPath?.trim() ?? '';
    if (repoPath.isNotEmpty) return 'repo:$repoPath';
    final localPath = p?.fileRef?.localPath?.trim() ?? '';
    if (localPath.isNotEmpty) return 'local:$localPath';
    return 'node:${node.id}:${p?.fileRef?.id ?? ''}';
  }

  static void _injectUploadedFilesIntoSanitizedMap(
    dynamic rawNodes,
    Map<String, UploadedShareFileResult> uploadedByNodeId,
  ) {
    if (rawNodes is! Map<String, dynamic>) return;
    for (final entry in rawNodes.entries) {
      final match = uploadedByNodeId[entry.key];
      if (match == null) continue;
      final value = entry.value;
      if (value is! Map<String, dynamic>) continue;
      final payload = value['payload'];
      if (payload is! Map<String, dynamic> ||
          payload['onlineViewable'] != true) {
        continue;
      }
      final fileRef = payload['fileRef'];
      payload['onlineViewUrl'] = match.viewUrl;
      payload['onlineDownloadUrl'] = match.downloadUrl;
      payload['remoteFileId'] = match.fileId;
      payload['onlineUploadedAt'] = match.createdAt.toUtc().toIso8601String();
      if (fileRef is Map<String, dynamic>) {
        fileRef['webFallbackUrl'] = match.viewUrl;
      }
    }
  }

  /// 上传脱敏后的导图快照并创建临时分享链接。
  Future<CreatedShareResult> createShare(
    MindMapProject project, {
    int ttlHours = defaultTtlHours,
  }) async {
    final sanitized = sanitizeProjectForShare(project);
    final title = project.name.trim().isEmpty ? '未命名导图' : project.name.trim();
    return _postSanitizedShare(sanitized, title: title, ttlHours: ttlHours);
  }

  Future<CreatedShareResult> _postSanitizedShare(
    Map<String, dynamic> sanitized, {
    required String title,
    required int ttlHours,
  }) async {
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

  /// 使用轻量 `HEAD` 探测远端分享链接或临时文件状态；若服务端返回 405/501 则回退至 `GET`。
  Future<ShareLinkRemoteStatus> checkShareLinkStatus(
    ShareLinkRecord record,
  ) async {
    final normalizedId = record.id.trim();
    if (!shareIdPattern.hasMatch(normalizedId)) {
      return ShareLinkRemoteStatus.gone;
    }
    final endpoint = record.kind == ShareLinkKind.tempFile
        ? Uri.parse('$baseUrl/api/share/files/$normalizedId')
        : Uri.parse('$baseUrl/api/share/$normalizedId');

    final ownsClient = _client == null;
    final client = _client ?? http.Client();
    try {
      var resp = await client.head(endpoint).timeout(timeout);
      if (resp.statusCode == 405 || resp.statusCode == 501) {
        resp = await client
            .get(
              endpoint,
              headers: const <String, String>{'Accept': 'application/json'},
            )
            .timeout(timeout);
      }
      if (resp.statusCode == 200 || resp.statusCode == 204) {
        return ShareLinkRemoteStatus.active;
      }
      if (resp.statusCode == 410) {
        return ShareLinkRemoteStatus.expired;
      }
      if (resp.statusCode == 404 || resp.statusCode == 400) {
        return ShareLinkRemoteStatus.gone;
      }
      return ShareLinkRemoteStatus.networkError;
    } catch (_) {
      return ShareLinkRemoteStatus.networkError;
    } finally {
      if (ownsClient) client.close();
    }
  }

  /// 撤销单条分享记录（主分享 + 尽力级联撤销关联临时在线文件）。
  Future<ShareRevokeResult> revokeShareRecord(ShareLinkRecord record) async {
    final normalizedId = record.id.trim();
    final token = record.deleteToken?.trim() ?? '';
    if (!shareIdPattern.hasMatch(normalizedId)) {
      return const ShareRevokeResult(
        ok: false,
        alreadyGone: true,
        revokedFileCount: 0,
        failedFileCount: 0,
        message: '分享 ID 格式无效，已标记为失效',
      );
    }
    if (token.isEmpty) {
      return const ShareRevokeResult(
        ok: false,
        alreadyGone: false,
        revokedFileCount: 0,
        failedFileCount: 0,
        message: '缺少撤销令牌，无法撤销该链接',
      );
    }

    final ownsClient = _client == null;
    final client = _client ?? http.Client();
    var alreadyGone = false;
    try {
      final endpoint = record.kind == ShareLinkKind.tempFile
          ? Uri.parse('$baseUrl/api/share/files/$normalizedId')
          : Uri.parse('$baseUrl/api/share/$normalizedId');
      final resp = await client
          .delete(
            endpoint,
            headers: <String, String>{
              'Accept': 'application/json',
              'X-Share-Delete-Token': token,
            },
          )
          .timeout(timeout);
      if (resp.statusCode == 404 || resp.statusCode == 410) {
        alreadyGone = true;
      } else if (resp.statusCode != 200 && resp.statusCode != 204) {
        final data = _decodeJsonBytes(resp.bodyBytes);
        final err = _buildHttpException(resp.statusCode, data);
        return ShareRevokeResult(
          ok: false,
          alreadyGone: false,
          revokedFileCount: 0,
          failedFileCount: 0,
          message: err.message,
        );
      }

      var revokedFiles = 0;
      var failedFiles = 0;
      if (record.kind == ShareLinkKind.mindMap &&
          record.uploadedFiles.isNotEmpty) {
        for (final file in record.uploadedFiles) {
          final fid = file.fileId.trim();
          final ftoken = file.deleteToken.trim();
          if (!shareIdPattern.hasMatch(fid) || ftoken.isEmpty) {
            continue;
          }
          try {
            final fResp = await client
                .delete(
                  Uri.parse('$baseUrl/api/share/files/$fid'),
                  headers: <String, String>{
                    'Accept': 'application/json',
                    'X-Share-Delete-Token': ftoken,
                  },
                )
                .timeout(timeout);
            if (fResp.statusCode == 200 ||
                fResp.statusCode == 204 ||
                fResp.statusCode == 404 ||
                fResp.statusCode == 410) {
              revokedFiles++;
            } else {
              failedFiles++;
            }
          } catch (_) {
            failedFiles++;
          }
        }
      }

      final message = alreadyGone
          ? (revokedFiles > 0
              ? '链接已过期或不存在，已同步清理 $revokedFiles 个关联文件'
              : '链接已过期或不存在，已标记为失效')
          : (failedFiles > 0
              ? '已撤销主链接（$revokedFiles 个关联文件已清理，$failedFiles 个清理失败）'
              : (revokedFiles > 0
                  ? '已撤销分享并清理 $revokedFiles 个关联在线文件'
                  : '已撤销分享链接'));
      return ShareRevokeResult(
        ok: true,
        alreadyGone: alreadyGone,
        revokedFileCount: revokedFiles,
        failedFileCount: failedFiles,
        message: message,
      );
    } on TimeoutException {
      return const ShareRevokeResult(
        ok: false,
        alreadyGone: false,
        revokedFileCount: 0,
        failedFileCount: 0,
        message: '撤销分享超时，请稍后重试',
      );
    } on http.ClientException {
      return const ShareRevokeResult(
        ok: false,
        alreadyGone: false,
        revokedFileCount: 0,
        failedFileCount: 0,
        message: '无法连接分享服务器，请检查网络后重试',
      );
    } on FormatException {
      return const ShareRevokeResult(
        ok: false,
        alreadyGone: false,
        revokedFileCount: 0,
        failedFileCount: 0,
        message: '分享服务器响应格式异常，请稍后重试',
      );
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
