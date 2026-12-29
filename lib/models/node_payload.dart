import 'mind_node.dart';

const Object _payloadUnset = Object();

/// 思维导图节点内容类型（向后兼容旧版 JSON：缺省默认为 `topic`）。
enum NodeKind {
  topic,
  image,
  file,
  checklist,
  code,
  link,
  metric,
  callout,
}

extension NodeKindX on NodeKind {
  String get label => switch (this) {
        NodeKind.topic => '普通主题',
        NodeKind.image => '图片节点',
        NodeKind.file => '文件节点',
        NodeKind.checklist => '微型清单',
        NodeKind.code => '代码片段',
        NodeKind.link => '网页书签',
        NodeKind.metric => '关键指标',
        NodeKind.callout => '决策 / 标注',
      };

  /// 是否属于支持「收起收纳 / 展开」的富内容节点类型。
  bool get supportsContentCollapse => this != NodeKind.topic;
}

/// 文件节点的两种呈现形态：
/// - `badgeCard`：显示文件类型徽标与文件名；
/// - `inlinePreview`：在画布节点内直接显示文件内容预览（PDF / PPTX / 文本 / 图片等）。
enum FileNodeDisplayMode {
  badgeCard,
  inlinePreview,
}

/// 微型清单节点（`NodeKind.checklist`）单条待办项。
class NodeChecklistItem {
  const NodeChecklistItem({
    required this.id,
    required this.text,
    this.isDone = false,
  });

  final String id;
  final String text;
  final bool isDone;

  NodeChecklistItem copyWith({
    String? id,
    String? text,
    bool? isDone,
  }) {
    return NodeChecklistItem(
      id: id ?? this.id,
      text: text ?? this.text,
      isDone: isDone ?? this.isDone,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'text': text,
      'isDone': isDone,
    };
  }

  factory NodeChecklistItem.fromJson(Map<String, dynamic> json) {
    return NodeChecklistItem(
      id: json['id'] as String? ?? '',
      text: json['text'] as String? ?? '',
      isDone: json['isDone'] as bool? ?? false,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NodeChecklistItem &&
          id == other.id &&
          text == other.text &&
          isDone == other.isDone;

  @override
  int get hashCode => Object.hash(id, text, isDone);
}

/// 富内容节点的结构化扩展载荷（按需序列化，保持普通节点 JSON 精简）。
class NodePayload {
  NodePayload({
    this.imageLocalPath,
    this.imageManagedPath,
    this.imageWebUrl,
    this.imageAltText,
    this.imageNaturalWidth,
    this.imageNaturalHeight,
    this.thumbnailBase64,
    this.thumbnailMime,
    this.thumbnailWidth,
    this.thumbnailHeight,
    this.thumbnailSourceKey,
    this.displayWidth,
    this.fileRef,
    this.fileDisplayMode = FileNodeDisplayMode.badgeCard,
    this.previewPage = 1,
    this.pageCount,
    this.fileSizeBytes,
    this.previewAspectRatio,
    this.onlineViewable = false,
    this.remoteRepoPath,
    this.remoteFileSha,
    this.remoteContentHash,
    this.onlineViewUrl,
    this.onlineDownloadUrl,
    this.remoteFileId,
    this.onlineUploadedAt,
    List<NodeChecklistItem> checklistItems = const <NodeChecklistItem>[],
    this.codeLanguage,
    this.codeContent,
    this.linkUrl,
    this.linkDomain,
    this.linkDescription,
    this.metricValue,
    this.metricTarget,
    this.metricUnit,
    this.metricProgress,
    this.calloutTone,
  }) : checklistItems = List<NodeChecklistItem>.unmodifiable(checklistItems);

  // ── 图片节点字段 ──
  final String? imageLocalPath;
  final String? imageManagedPath;
  final String? imageWebUrl;
  final String? imageAltText;
  final double? imageNaturalWidth;
  final double? imageNaturalHeight;

  // ── 轻量缩略图缓存载荷（跨端同步持久化，网页端秒出免重算）──
  final String? thumbnailBase64;
  final String? thumbnailMime;
  final double? thumbnailWidth;
  final double? thumbnailHeight;
  final String? thumbnailSourceKey;

  /// 图片/文件预览/代码等节点的自定义展示宽度（像素）。
  final double? displayWidth;

  // ── 文件节点字段 ──
  final AttachmentRef? fileRef;
  final FileNodeDisplayMode fileDisplayMode;

  /// 1-based 当前预览页码（PDF / PPTX）。
  final int previewPage;
  final int? pageCount;
  final int? fileSizeBytes;

  /// 预览画幅宽高比（宽 / 高），预先缓存以避免异步渲染完成时画布跳动。
  final double? previewAspectRatio;

  // ── 可选在线查看与远程持久化字段（仅当非默认/非空时序列化）──
  final bool onlineViewable;
  final String? remoteRepoPath;
  final String? remoteFileSha;
  final String? remoteContentHash;
  final String? onlineViewUrl;
  final String? onlineDownloadUrl;
  final String? remoteFileId;
  final DateTime? onlineUploadedAt;

  /// 是否已绑定可远程读取的在线源（公网直链或 GitHub 同步库路径）。
  bool get hasOnlineSource =>
      (onlineDownloadUrl?.trim().isNotEmpty ?? false) ||
      (onlineViewUrl?.trim().isNotEmpty ?? false) ||
      (remoteRepoPath?.trim().isNotEmpty ?? false);

  /// 优先返回可供浏览器直接查看的链接，缺省回退至文件引用上的备用网址。
  String? get effectiveOnlineViewUrl {
    final direct = onlineViewUrl?.trim();
    if (direct != null && direct.isNotEmpty) return direct;
    final fallback = fileRef?.webFallbackUrl?.trim();
    if (fallback != null && fallback.isNotEmpty) return fallback;
    return null;
  }

  // ── 阶段 C 功能节点字段（提前结构化预留，保持零迁移）──
  final List<NodeChecklistItem> checklistItems;
  final String? codeLanguage;
  final String? codeContent;
  final String? linkUrl;
  final String? linkDomain;
  final String? linkDescription;
  final String? metricValue;
  final String? metricTarget;
  final String? metricUnit;
  final double? metricProgress;
  final String? calloutTone; // decision / risk / blocked / idea

  /// 解析当前最优先可用的本地图片路径（优先原始路径，其次应用托管拷贝）。
  String? get effectiveImageLocalPath {
    final local = imageLocalPath?.trim();
    if (local != null && local.isNotEmpty) return local;
    final managed = imageManagedPath?.trim();
    if (managed != null && managed.isNotEmpty) return managed;
    return null;
  }

  /// 是否内嵌了可直接渲染的紧凑缩略图。
  bool get hasThumbnail => (thumbnailBase64?.trim().isNotEmpty ?? false);

  /// 图片宽高比（宽 / 高），缺省按 16:10 兜底防布局跳动。
  double get effectiveImageAspectRatio {
    final w = imageNaturalWidth ?? thumbnailWidth;
    final h = imageNaturalHeight ?? thumbnailHeight;
    if (w != null && h != null && w > 0 && h > 0) {
      return (w / h).clamp(0.45, 2.6);
    }
    return 1.6;
  }

  NodePayload copyWith({
    Object? imageLocalPath = _payloadUnset,
    Object? imageManagedPath = _payloadUnset,
    Object? imageWebUrl = _payloadUnset,
    Object? imageAltText = _payloadUnset,
    Object? imageNaturalWidth = _payloadUnset,
    Object? imageNaturalHeight = _payloadUnset,
    Object? thumbnailBase64 = _payloadUnset,
    Object? thumbnailMime = _payloadUnset,
    Object? thumbnailWidth = _payloadUnset,
    Object? thumbnailHeight = _payloadUnset,
    Object? thumbnailSourceKey = _payloadUnset,
    Object? displayWidth = _payloadUnset,
    Object? fileRef = _payloadUnset,
    FileNodeDisplayMode? fileDisplayMode,
    int? previewPage,
    Object? pageCount = _payloadUnset,
    Object? fileSizeBytes = _payloadUnset,
    Object? previewAspectRatio = _payloadUnset,
    bool? onlineViewable,
    Object? remoteRepoPath = _payloadUnset,
    Object? remoteFileSha = _payloadUnset,
    Object? remoteContentHash = _payloadUnset,
    Object? onlineViewUrl = _payloadUnset,
    Object? onlineDownloadUrl = _payloadUnset,
    Object? remoteFileId = _payloadUnset,
    Object? onlineUploadedAt = _payloadUnset,
    List<NodeChecklistItem>? checklistItems,
    Object? codeLanguage = _payloadUnset,
    Object? codeContent = _payloadUnset,
    Object? linkUrl = _payloadUnset,
    Object? linkDomain = _payloadUnset,
    Object? linkDescription = _payloadUnset,
    Object? metricValue = _payloadUnset,
    Object? metricTarget = _payloadUnset,
    Object? metricUnit = _payloadUnset,
    Object? metricProgress = _payloadUnset,
    Object? calloutTone = _payloadUnset,
  }) {
    return NodePayload(
      imageLocalPath: identical(imageLocalPath, _payloadUnset)
          ? this.imageLocalPath
          : imageLocalPath as String?,
      imageManagedPath: identical(imageManagedPath, _payloadUnset)
          ? this.imageManagedPath
          : imageManagedPath as String?,
      imageWebUrl: identical(imageWebUrl, _payloadUnset)
          ? this.imageWebUrl
          : imageWebUrl as String?,
      imageAltText: identical(imageAltText, _payloadUnset)
          ? this.imageAltText
          : imageAltText as String?,
      imageNaturalWidth: identical(imageNaturalWidth, _payloadUnset)
          ? this.imageNaturalWidth
          : imageNaturalWidth as double?,
      imageNaturalHeight: identical(imageNaturalHeight, _payloadUnset)
          ? this.imageNaturalHeight
          : imageNaturalHeight as double?,
      thumbnailBase64: identical(thumbnailBase64, _payloadUnset)
          ? this.thumbnailBase64
          : thumbnailBase64 as String?,
      thumbnailMime: identical(thumbnailMime, _payloadUnset)
          ? this.thumbnailMime
          : thumbnailMime as String?,
      thumbnailWidth: identical(thumbnailWidth, _payloadUnset)
          ? this.thumbnailWidth
          : thumbnailWidth as double?,
      thumbnailHeight: identical(thumbnailHeight, _payloadUnset)
          ? this.thumbnailHeight
          : thumbnailHeight as double?,
      thumbnailSourceKey: identical(thumbnailSourceKey, _payloadUnset)
          ? this.thumbnailSourceKey
          : thumbnailSourceKey as String?,
      displayWidth: identical(displayWidth, _payloadUnset)
          ? this.displayWidth
          : displayWidth as double?,
      fileRef: identical(fileRef, _payloadUnset)
          ? this.fileRef
          : fileRef as AttachmentRef?,
      fileDisplayMode: fileDisplayMode ?? this.fileDisplayMode,
      previewPage: previewPage ?? this.previewPage,
      pageCount: identical(pageCount, _payloadUnset)
          ? this.pageCount
          : pageCount as int?,
      fileSizeBytes: identical(fileSizeBytes, _payloadUnset)
          ? this.fileSizeBytes
          : fileSizeBytes as int?,
      previewAspectRatio: identical(previewAspectRatio, _payloadUnset)
          ? this.previewAspectRatio
          : previewAspectRatio as double?,
      onlineViewable: onlineViewable ?? this.onlineViewable,
      remoteRepoPath: identical(remoteRepoPath, _payloadUnset)
          ? this.remoteRepoPath
          : remoteRepoPath as String?,
      remoteFileSha: identical(remoteFileSha, _payloadUnset)
          ? this.remoteFileSha
          : remoteFileSha as String?,
      remoteContentHash: identical(remoteContentHash, _payloadUnset)
          ? this.remoteContentHash
          : remoteContentHash as String?,
      onlineViewUrl: identical(onlineViewUrl, _payloadUnset)
          ? this.onlineViewUrl
          : onlineViewUrl as String?,
      onlineDownloadUrl: identical(onlineDownloadUrl, _payloadUnset)
          ? this.onlineDownloadUrl
          : onlineDownloadUrl as String?,
      remoteFileId: identical(remoteFileId, _payloadUnset)
          ? this.remoteFileId
          : remoteFileId as String?,
      onlineUploadedAt: identical(onlineUploadedAt, _payloadUnset)
          ? this.onlineUploadedAt
          : onlineUploadedAt as DateTime?,
      checklistItems: checklistItems ?? this.checklistItems,
      codeLanguage: identical(codeLanguage, _payloadUnset)
          ? this.codeLanguage
          : codeLanguage as String?,
      codeContent: identical(codeContent, _payloadUnset)
          ? this.codeContent
          : codeContent as String?,
      linkUrl: identical(linkUrl, _payloadUnset)
          ? this.linkUrl
          : linkUrl as String?,
      linkDomain: identical(linkDomain, _payloadUnset)
          ? this.linkDomain
          : linkDomain as String?,
      linkDescription: identical(linkDescription, _payloadUnset)
          ? this.linkDescription
          : linkDescription as String?,
      metricValue: identical(metricValue, _payloadUnset)
          ? this.metricValue
          : metricValue as String?,
      metricTarget: identical(metricTarget, _payloadUnset)
          ? this.metricTarget
          : metricTarget as String?,
      metricUnit: identical(metricUnit, _payloadUnset)
          ? this.metricUnit
          : metricUnit as String?,
      metricProgress: identical(metricProgress, _payloadUnset)
          ? this.metricProgress
          : metricProgress as double?,
      calloutTone: identical(calloutTone, _payloadUnset)
          ? this.calloutTone
          : calloutTone as String?,
    );
  }

  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{};
    if (imageLocalPath != null) map['imageLocalPath'] = imageLocalPath;
    if (imageManagedPath != null) map['imageManagedPath'] = imageManagedPath;
    if (imageWebUrl != null) map['imageWebUrl'] = imageWebUrl;
    if (imageAltText != null && imageAltText!.trim().isNotEmpty) {
      map['imageAltText'] = imageAltText;
    }
    if (imageNaturalWidth != null) map['imageNaturalWidth'] = imageNaturalWidth;
    if (imageNaturalHeight != null) {
      map['imageNaturalHeight'] = imageNaturalHeight;
    }
    if (thumbnailBase64 != null) map['thumbnailBase64'] = thumbnailBase64;
    if (thumbnailMime != null) map['thumbnailMime'] = thumbnailMime;
    if (thumbnailWidth != null) map['thumbnailWidth'] = thumbnailWidth;
    if (thumbnailHeight != null) map['thumbnailHeight'] = thumbnailHeight;
    if (thumbnailSourceKey != null) {
      map['thumbnailSourceKey'] = thumbnailSourceKey;
    }
    if (displayWidth != null) map['displayWidth'] = displayWidth;
    if (fileRef != null) map['fileRef'] = fileRef!.toJson();
    if (fileRef != null || fileDisplayMode != FileNodeDisplayMode.badgeCard) {
      map['fileDisplayMode'] = fileDisplayMode.name;
    }
    if (previewPage != 1) map['previewPage'] = previewPage;
    if (pageCount != null) map['pageCount'] = pageCount;
    if (fileSizeBytes != null) map['fileSizeBytes'] = fileSizeBytes;
    if (previewAspectRatio != null) {
      map['previewAspectRatio'] = previewAspectRatio;
    }
    if (onlineViewable) map['onlineViewable'] = true;
    if (remoteRepoPath != null) map['remoteRepoPath'] = remoteRepoPath;
    if (remoteFileSha != null) map['remoteFileSha'] = remoteFileSha;
    if (remoteContentHash != null) map['remoteContentHash'] = remoteContentHash;
    if (onlineViewUrl != null) map['onlineViewUrl'] = onlineViewUrl;
    if (onlineDownloadUrl != null) map['onlineDownloadUrl'] = onlineDownloadUrl;
    if (remoteFileId != null) map['remoteFileId'] = remoteFileId;
    if (onlineUploadedAt != null) {
      map['onlineUploadedAt'] = onlineUploadedAt!.toUtc().toIso8601String();
    }
    if (checklistItems.isNotEmpty) {
      map['checklistItems'] = checklistItems.map((e) => e.toJson()).toList();
    }
    if (codeLanguage != null) map['codeLanguage'] = codeLanguage;
    if (codeContent != null) map['codeContent'] = codeContent;
    if (linkUrl != null) map['linkUrl'] = linkUrl;
    if (linkDomain != null) map['linkDomain'] = linkDomain;
    if (linkDescription != null) map['linkDescription'] = linkDescription;
    if (metricValue != null) map['metricValue'] = metricValue;
    if (metricTarget != null) map['metricTarget'] = metricTarget;
    if (metricUnit != null) map['metricUnit'] = metricUnit;
    if (metricProgress != null) map['metricProgress'] = metricProgress;
    if (calloutTone != null) map['calloutTone'] = calloutTone;
    return map;
  }

  factory NodePayload.fromJson(Map<String, dynamic> json) {
    final rawFileRef = json['fileRef'] as Map<String, dynamic>?;
    final rawMode = json['fileDisplayMode'] as String?;
    final parsedMode = FileNodeDisplayMode.values.firstWhere(
      (e) => e.name == rawMode,
      orElse: () => FileNodeDisplayMode.badgeCard,
    );
    final rawItems =
        json['checklistItems'] as List<dynamic>? ?? const <dynamic>[];
    final rawUploadedAt = json['onlineUploadedAt'] as String?;
    return NodePayload(
      imageLocalPath: json['imageLocalPath'] as String?,
      imageManagedPath: json['imageManagedPath'] as String?,
      imageWebUrl: json['imageWebUrl'] as String?,
      imageAltText: json['imageAltText'] as String?,
      imageNaturalWidth: (json['imageNaturalWidth'] as num?)?.toDouble(),
      imageNaturalHeight: (json['imageNaturalHeight'] as num?)?.toDouble(),
      thumbnailBase64: json['thumbnailBase64'] as String?,
      thumbnailMime: json['thumbnailMime'] as String?,
      thumbnailWidth: (json['thumbnailWidth'] as num?)?.toDouble(),
      thumbnailHeight: (json['thumbnailHeight'] as num?)?.toDouble(),
      thumbnailSourceKey: json['thumbnailSourceKey'] as String?,
      displayWidth: (json['displayWidth'] as num?)?.toDouble(),
      fileRef: rawFileRef == null ? null : AttachmentRef.fromJson(rawFileRef),
      fileDisplayMode: parsedMode,
      previewPage: ((json['previewPage'] as num?)?.toInt() ?? 1).clamp(1, 9999),
      pageCount: (json['pageCount'] as num?)?.toInt(),
      fileSizeBytes: (json['fileSizeBytes'] as num?)?.toInt(),
      previewAspectRatio: (json['previewAspectRatio'] as num?)?.toDouble(),
      onlineViewable: json['onlineViewable'] == true,
      remoteRepoPath: json['remoteRepoPath'] as String?,
      remoteFileSha: json['remoteFileSha'] as String?,
      remoteContentHash: json['remoteContentHash'] as String?,
      onlineViewUrl: json['onlineViewUrl'] as String?,
      onlineDownloadUrl: json['onlineDownloadUrl'] as String?,
      remoteFileId: json['remoteFileId'] as String?,
      onlineUploadedAt:
          rawUploadedAt == null ? null : DateTime.tryParse(rawUploadedAt),
      checklistItems: rawItems
          .whereType<Map<String, dynamic>>()
          .map(NodeChecklistItem.fromJson)
          .toList(),
      codeLanguage: json['codeLanguage'] as String?,
      codeContent: json['codeContent'] as String?,
      linkUrl: json['linkUrl'] as String?,
      linkDomain: json['linkDomain'] as String?,
      linkDescription: json['linkDescription'] as String?,
      metricValue: json['metricValue'] as String?,
      metricTarget: json['metricTarget'] as String?,
      metricUnit: json['metricUnit'] as String?,
      metricProgress: (json['metricProgress'] as num?)?.toDouble(),
      calloutTone: json['calloutTone'] as String?,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! NodePayload) return false;
    if (checklistItems.length != other.checklistItems.length) return false;
    for (var i = 0; i < checklistItems.length; i++) {
      if (checklistItems[i] != other.checklistItems[i]) return false;
    }
    return imageLocalPath == other.imageLocalPath &&
        imageManagedPath == other.imageManagedPath &&
        imageWebUrl == other.imageWebUrl &&
        imageAltText == other.imageAltText &&
        imageNaturalWidth == other.imageNaturalWidth &&
        imageNaturalHeight == other.imageNaturalHeight &&
        thumbnailBase64 == other.thumbnailBase64 &&
        thumbnailMime == other.thumbnailMime &&
        thumbnailWidth == other.thumbnailWidth &&
        thumbnailHeight == other.thumbnailHeight &&
        thumbnailSourceKey == other.thumbnailSourceKey &&
        displayWidth == other.displayWidth &&
        fileRef == other.fileRef &&
        fileDisplayMode == other.fileDisplayMode &&
        previewPage == other.previewPage &&
        pageCount == other.pageCount &&
        fileSizeBytes == other.fileSizeBytes &&
        previewAspectRatio == other.previewAspectRatio &&
        onlineViewable == other.onlineViewable &&
        remoteRepoPath == other.remoteRepoPath &&
        remoteFileSha == other.remoteFileSha &&
        remoteContentHash == other.remoteContentHash &&
        onlineViewUrl == other.onlineViewUrl &&
        onlineDownloadUrl == other.onlineDownloadUrl &&
        remoteFileId == other.remoteFileId &&
        onlineUploadedAt == other.onlineUploadedAt &&
        codeLanguage == other.codeLanguage &&
        codeContent == other.codeContent &&
        linkUrl == other.linkUrl &&
        linkDomain == other.linkDomain &&
        linkDescription == other.linkDescription &&
        metricValue == other.metricValue &&
        metricTarget == other.metricTarget &&
        metricUnit == other.metricUnit &&
        metricProgress == other.metricProgress &&
        calloutTone == other.calloutTone;
  }

  @override
  int get hashCode => Object.hashAll(<Object?>[
        imageLocalPath,
        imageManagedPath,
        imageWebUrl,
        imageAltText,
        imageNaturalWidth,
        imageNaturalHeight,
        thumbnailBase64,
        thumbnailMime,
        thumbnailWidth,
        thumbnailHeight,
        thumbnailSourceKey,
        displayWidth,
        fileRef,
        fileDisplayMode,
        previewPage,
        pageCount,
        fileSizeBytes,
        previewAspectRatio,
        onlineViewable,
        remoteRepoPath,
        remoteFileSha,
        remoteContentHash,
        onlineViewUrl,
        onlineDownloadUrl,
        remoteFileId,
        onlineUploadedAt,
        Object.hashAll(checklistItems),
        codeLanguage,
        codeContent,
        linkUrl,
        linkDomain,
        linkDescription,
        metricValue,
        metricTarget,
        metricUnit,
        metricProgress,
        calloutTone,
      ]);
}
