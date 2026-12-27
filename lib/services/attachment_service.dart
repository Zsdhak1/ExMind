import '../models/mind_node.dart';
import 'attachment_service_web.dart'
    if (dart.library.io) 'attachment_service_io.dart' as impl;

/// 从本地选中的单个文件信息（可选附带文件大小与紧凑缩略图载荷）。
class PickedLocalFile {
  const PickedLocalFile({
    required this.name,
    required this.path,
    this.mimeType,
    this.sizeBytes,
    this.thumbnailBase64,
    this.thumbnailMime,
    this.thumbnailWidth,
    this.thumbnailHeight,
    this.thumbnailSourceKey,
    this.webMemoryKey,
  });

  final String name;
  final String path;
  final String? mimeType;
  final int? sizeBytes;
  final String? thumbnailBase64;
  final String? thumbnailMime;
  final double? thumbnailWidth;
  final double? thumbnailHeight;
  final String? thumbnailSourceKey;
  final String? webMemoryKey;
}

/// 打开附件或定位文件夹的结果。
class AttachmentActionResult {
  const AttachmentActionResult.ok([this.message]) : ok = true;
  const AttachmentActionResult.fail(this.message) : ok = false;

  final bool ok;
  final String? message;
}

/// 跨平台节点附件服务接口（桌面端原生打开，Web 端优雅降级）。
abstract class AttachmentService {
  static AttachmentService? _shared;
  static AttachmentService get instance =>
      _shared ??= createAttachmentService();

  bool get supportsLocalFiles;

  Future<List<PickedLocalFile>> pickLocalFiles();

  Future<AttachmentActionResult> openAttachment(AttachmentRef attachment);

  Future<AttachmentActionResult> revealInFolder(String localPath);
}

AttachmentService createAttachmentService() => impl.createPlatformAttachmentService();

/// 根据文件后缀推断轻量类型标识（用于图标展示与元数据保存）。
String? inferMimeFromName(String name) {
  final dot = name.lastIndexOf('.');
  if (dot < 0 || dot == name.length - 1) return null;
  final ext = name.substring(dot + 1).toLowerCase();
  return switch (ext) {
    'md' || 'markdown' => 'text/markdown',
    'txt' || 'log' => 'text/plain',
    'pdf' => 'application/pdf',
    'doc' || 'docx' => 'application/msword',
    'xls' || 'xlsx' || 'csv' => 'application/vnd.ms-excel',
    'ppt' || 'pptx' => 'application/vnd.ms-powerpoint',
    'png' || 'jpg' || 'jpeg' || 'webp' || 'gif' || 'svg' => 'image/$ext',
    'dart' ||
    'py' ||
    'js' ||
    'ts' ||
    'tsx' ||
    'json' ||
    'yaml' ||
    'yml' ||
    'cpp' ||
    'c' ||
    'h' ||
    'rs' ||
    'go' ||
    'java' ||
    'html' ||
    'css' =>
      'text/code',
    'zip' || 'rar' || '7z' || 'tar' || 'gz' => 'application/zip',
    _ => null,
  };
}
