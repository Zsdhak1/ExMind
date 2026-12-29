import 'dart:convert';

/// 分享链接类型：导图快照分享或单个临时在线文件直链。
enum ShareLinkKind {
  mindMap,
  tempFile,
}

/// 远端探测返回的分享链接状态。
enum ShareLinkRemoteStatus {
  active,
  expired,
  gone,
  networkError,
}

/// 随导图分享一并上传的临时在线文件记录（仅本地保存撤销凭证）。
class ShareUploadedFileRecord {
  const ShareUploadedFileRecord({
    required this.fileId,
    required this.fileName,
    required this.deleteToken,
  });

  final String fileId;
  final String fileName;
  final String deleteToken;

  ShareUploadedFileRecord copyWith({
    String? fileId,
    String? fileName,
    String? deleteToken,
  }) {
    return ShareUploadedFileRecord(
      fileId: fileId ?? this.fileId,
      fileName: fileName ?? this.fileName,
      deleteToken: deleteToken ?? this.deleteToken,
    );
  }

  Map<String, dynamic> toJson({bool includeSecrets = false}) =>
      <String, dynamic>{
        'fileId': fileId,
        'fileName': fileName,
        if (includeSecrets && deleteToken.isNotEmpty)
          'deleteToken': deleteToken,
      };

  static ShareUploadedFileRecord? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final fileId = map['fileId']?.toString().trim() ?? '';
    if (fileId.isEmpty) return null;
    final deleteToken = map['deleteToken']?.toString().trim() ?? '';
    final fileName = map['fileName']?.toString().trim();
    return ShareUploadedFileRecord(
      fileId: fileId,
      fileName: (fileName == null || fileName.isEmpty) ? fileId : fileName,
      deleteToken: deleteToken,
    );
  }
}

/// 本地持久化的已生成分享链接历史记录。
///
/// `deleteToken` 仅保存在本机 `SharedPreferences`，绝不写入项目 JSON、GitHub 同步库或导出文件。
class ShareLinkRecord {
  const ShareLinkRecord({
    required this.id,
    required this.kind,
    required this.url,
    required this.title,
    required this.createdAt,
    required this.expiresAt,
    required this.sizeBytes,
    this.projectId,
    this.projectName,
    this.deleteToken,
    this.uploadedFiles = const <ShareUploadedFileRecord>[],
    this.revokedAt,
    this.lastCheckedAt,
    this.serverGone = false,
  });

  static const Object _unset = Object();

  final String id;
  final ShareLinkKind kind;
  final String url;
  final String title;
  final String? projectId;
  final String? projectName;
  final DateTime createdAt;
  final DateTime expiresAt;
  final int sizeBytes;
  final String? deleteToken;
  final List<ShareUploadedFileRecord> uploadedFiles;
  final DateTime? revokedAt;
  final DateTime? lastCheckedAt;
  final bool serverGone;

  bool get isRevoked => revokedAt != null;
  bool isExpiredAt(DateTime now) => !now.isBefore(expiresAt);
  bool isActiveAt(DateTime now) =>
      !isRevoked && !serverGone && !isExpiredAt(now);
  bool get isExpired => isExpiredAt(DateTime.now());
  bool get isActive => isActiveAt(DateTime.now());

  /// 生成面向用户的剩余有效期短文案。
  String formatRemaining([DateTime? now]) {
    if (isRevoked) return '已撤销';
    if (serverGone) return '已失效';
    final current = now ?? DateTime.now();
    if (isExpiredAt(current)) return '已过期';
    final diff = expiresAt.difference(current);
    if (diff.inDays >= 1) {
      final remHours = diff.inHours % 24;
      return remHours > 0
          ? '剩余 ${diff.inDays} 天 $remHours 小时'
          : '剩余 ${diff.inDays} 天';
    }
    if (diff.inHours >= 1) {
      final remMins = diff.inMinutes % 60;
      return remMins > 0 && diff.inHours < 6
          ? '剩余 ${diff.inHours} 小时 $remMins 分钟'
          : '剩余 ${diff.inHours} 小时';
    }
    if (diff.inMinutes >= 1) {
      return '剩余 ${diff.inMinutes} 分钟';
    }
    return '即将过期';
  }

  ShareLinkRecord copyWith({
    String? id,
    ShareLinkKind? kind,
    String? url,
    String? title,
    Object? projectId = _unset,
    Object? projectName = _unset,
    DateTime? createdAt,
    DateTime? expiresAt,
    int? sizeBytes,
    Object? deleteToken = _unset,
    List<ShareUploadedFileRecord>? uploadedFiles,
    Object? revokedAt = _unset,
    Object? lastCheckedAt = _unset,
    bool? serverGone,
  }) {
    return ShareLinkRecord(
      id: id ?? this.id,
      kind: kind ?? this.kind,
      url: url ?? this.url,
      title: title ?? this.title,
      projectId: identical(projectId, _unset)
          ? this.projectId
          : projectId as String?,
      projectName: identical(projectName, _unset)
          ? this.projectName
          : projectName as String?,
      createdAt: createdAt ?? this.createdAt,
      expiresAt: expiresAt ?? this.expiresAt,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      deleteToken: identical(deleteToken, _unset)
          ? this.deleteToken
          : deleteToken as String?,
      uploadedFiles: uploadedFiles ?? this.uploadedFiles,
      revokedAt: identical(revokedAt, _unset)
          ? this.revokedAt
          : revokedAt as DateTime?,
      lastCheckedAt: identical(lastCheckedAt, _unset)
          ? this.lastCheckedAt
          : lastCheckedAt as DateTime?,
      serverGone: serverGone ?? this.serverGone,
    );
  }

  Map<String, dynamic> toJson({bool includeSecrets = false}) =>
      <String, dynamic>{
        'id': id,
        'kind': kind.name,
        'url': url,
        'title': title,
        if (projectId != null) 'projectId': projectId,
        if (projectName != null) 'projectName': projectName,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'expiresAt': expiresAt.toUtc().toIso8601String(),
        'sizeBytes': sizeBytes,
        if (includeSecrets && deleteToken != null && deleteToken!.isNotEmpty)
          'deleteToken': deleteToken,
        if (uploadedFiles.isNotEmpty)
          'uploadedFiles': uploadedFiles
              .map((e) => e.toJson(includeSecrets: includeSecrets))
              .toList(),
        if (revokedAt != null) 'revokedAt': revokedAt!.toUtc().toIso8601String(),
        if (lastCheckedAt != null)
          'lastCheckedAt': lastCheckedAt!.toUtc().toIso8601String(),
        if (serverGone) 'serverGone': true,
      };

  static ShareLinkRecord? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final id = map['id']?.toString().trim() ?? '';
    final url = map['url']?.toString().trim() ?? '';
    if (id.isEmpty || url.isEmpty) return null;

    final rawKind = map['kind']?.toString().trim();
    final kind = rawKind == ShareLinkKind.tempFile.name
        ? ShareLinkKind.tempFile
        : ShareLinkKind.mindMap;

    final createdAt = _parseDate(map['createdAt']);
    final expiresAt = _parseDate(map['expiresAt']);
    if (createdAt == null || expiresAt == null) return null;

    final rawTitle = map['title']?.toString().trim() ?? '';
    final title = rawTitle.isEmpty
        ? (kind == ShareLinkKind.tempFile ? '未命名文件' : '未命名导图')
        : rawTitle;
    final rawFiles = map['uploadedFiles'];
    final uploadedFiles = <ShareUploadedFileRecord>[];
    if (rawFiles is List) {
      for (final item in rawFiles) {
        final parsed = ShareUploadedFileRecord.fromJson(item);
        if (parsed != null) uploadedFiles.add(parsed);
      }
    }

    final rawProjectId = map['projectId']?.toString().trim();
    final rawProjectName = map['projectName']?.toString().trim();
    final rawDeleteToken = map['deleteToken']?.toString().trim();

    return ShareLinkRecord(
      id: id,
      kind: kind,
      url: url,
      title: title,
      projectId:
          (rawProjectId == null || rawProjectId.isEmpty) ? null : rawProjectId,
      projectName: (rawProjectName == null || rawProjectName.isEmpty)
          ? null
          : rawProjectName,
      createdAt: createdAt.toLocal(),
      expiresAt: expiresAt.toLocal(),
      sizeBytes: (map['sizeBytes'] as num?)?.toInt() ?? 0,
      deleteToken: (rawDeleteToken == null || rawDeleteToken.isEmpty)
          ? null
          : rawDeleteToken,
      uploadedFiles: List<ShareUploadedFileRecord>.unmodifiable(uploadedFiles),
      revokedAt: _parseDate(map['revokedAt'])?.toLocal(),
      lastCheckedAt: _parseDate(map['lastCheckedAt'])?.toLocal(),
      serverGone: map['serverGone'] == true,
    );
  }

  static DateTime? _parseDate(dynamic raw) {
    if (raw is! String || raw.trim().isEmpty) return null;
    return DateTime.tryParse(raw.trim());
  }

  static String encodeList(
    List<ShareLinkRecord> items, {
    bool includeSecrets = false,
  }) {
    return jsonEncode(
      items
          .map((e) => e.toJson(includeSecrets: includeSecrets))
          .toList(growable: false),
    );
  }

  static List<ShareLinkRecord> decodeList(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const <ShareLinkRecord>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <ShareLinkRecord>[];
      final result = <ShareLinkRecord>[];
      for (final item in decoded) {
        final parsed = fromJson(item);
        if (parsed != null) result.add(parsed);
      }
      return List<ShareLinkRecord>.unmodifiable(result);
    } catch (_) {
      return const <ShareLinkRecord>[];
    }
  }
}
