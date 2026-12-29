import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'attachment_service.dart';
import 'bounded_zip_reader.dart';
import 'media_preview_service_web.dart'
    if (dart.library.io) 'media_preview_service_io.dart' as impl;

/// 选定或粘贴得到的图片元数据（含提前探测好的原始像素尺寸与紧凑缩略图，防布局跳动）。
class PickedImageFile {
  const PickedImageFile({
    required this.name,
    this.localPath,
    this.managedPath,
    this.webUrl,
    this.naturalWidth,
    this.naturalHeight,
    this.sizeBytes,
    this.thumbnailBase64,
    this.thumbnailMime,
    this.thumbnailWidth,
    this.thumbnailHeight,
    this.thumbnailSourceKey,
  });

  final String name;
  final String? localPath;
  final String? managedPath;
  final String? webUrl;
  final double? naturalWidth;
  final double? naturalHeight;
  final int? sizeBytes;
  final String? thumbnailBase64;
  final String? thumbnailMime;
  final double? thumbnailWidth;
  final double? thumbnailHeight;
  final String? thumbnailSourceKey;
}

/// 文件节点预览状态枚举。
enum FilePreviewStatus {
  readyImage,
  readyText,
  readySlideOutline,
  missing,
  unsupported,
  error,
}

/// 单个文件节点某页的异步预览结果（不可变缓存值）。
class FilePreviewResult {
  const FilePreviewResult({
    required this.status,
    this.imageBytes,
    this.textContent,
    this.slideTitle,
    this.slideBullets = const <String>[],
    this.pageIndex = 1,
    this.pageCount = 1,
    this.aspectRatio,
    this.modeLabel,
    this.message,
    this.truncated = false,
  });

  final FilePreviewStatus status;
  final Uint8List? imageBytes;
  final String? textContent;
  final String? slideTitle;
  final List<String> slideBullets;
  final int pageIndex;
  final int pageCount;
  final double? aspectRatio;
  final String? modeLabel;
  final String? message;
  final bool truncated;
}

/// 文件元信息快照（用于文件卡片形态与缓存失活校验）。
class LocalFileStatInfo {
  const LocalFileStatInfo({
    required this.exists,
    this.sizeBytes,
    this.modifiedMs,
  });

  final bool exists;
  final int? sizeBytes;
  final int? modifiedMs;
}

/// 媒体与文件预览服务抽象（桌面端真实实现 + Web 端优雅降级）。
abstract class MediaPreviewService {
  static MediaPreviewService? _shared;
  static MediaPreviewService get instance =>
      _shared ??= impl.createPlatformMediaPreviewService();

  bool get supportsLocalMedia;

  Future<List<PickedImageFile>> pickImageFiles();

  Future<PickedImageFile?> readClipboardImageToFile(String projectId);

  Future<LocalFileStatInfo> statLocalFile(String localPath);

  Future<({double width, double height})?> probeImageFileDimensions(
    String localPath,
  );

  /// 同步查询内存 LRU 缓存（命中时零帧直出，收起再展开或回翻页面零闪烁）。
  FilePreviewResult? getCachedPreviewSync({
    required String? localPath,
    int page = 1,
    int targetWidth = 520,
  });

  /// 异步加载文件内容预览（带内存+磁盘 LRU 缓存与并发限流，绝不阻塞画布主线程）。
  Future<FilePreviewResult> loadFilePreview({
    required String? localPath,
    required String fileName,
    String? mimeType,
    int page = 1,
    int targetWidth = 520,
    bool allowOfficeAutomation = true,
  });

  /// 同步查询在线字节流预览的内存缓存。
  FilePreviewResult? getCachedBytesPreviewSync({
    required String cacheKey,
    int page = 1,
    int targetWidth = 520,
  }) =>
      null;

  /// 从已拉取的文件字节生成节点预览（支持图片、Markdown/文本/代码、DOCX、PPTX，以及 IO 端多页 PDF）。
  Future<FilePreviewResult> loadFilePreviewFromBytes({
    required String cacheKey,
    required Uint8List bytes,
    required String fileName,
    String? mimeType,
    int page = 1,
    int targetWidth = 520,
  }) async {
    return previewFileBytesCommon(
      bytes: bytes,
      fileName: fileName,
      mimeType: mimeType,
      page: page,
    );
  }

  void clearMemoryCache();
}

/// 跨平台通用的内存字节预览解析（图片 / PPTX / DOCX / 文本与代码）。
FilePreviewResult previewFileBytesCommon({
  required Uint8List bytes,
  required String fileName,
  String? mimeType,
  int page = 1,
  int maxTextBytes = 12 * 1024,
}) {
  final badge = describeFileType(fileName, mimeType);
  final lower = fileName.trim().toLowerCase();
  switch (badge.category) {
    case 'image':
      final dims = probeImageHeaderBytes(bytes);
      final ratio = (dims != null && dims.height > 0)
          ? (dims.width / dims.height).clamp(0.45, 2.5)
          : 1.5;
      return FilePreviewResult(
        status: FilePreviewStatus.readyImage,
        imageBytes: bytes,
        pageIndex: 1,
        pageCount: 1,
        aspectRatio: ratio,
        modeLabel: '在线图片预览',
      );
    case 'ppt':
      if (lower.endsWith('.pptx')) {
        return parsePptxBytesFallback(bytes, page: page);
      }
      return const FilePreviewResult(
        status: FilePreviewStatus.unsupported,
        message: '在线暂仅支持 PPTX 内嵌预览，可点击右上角在浏览器中打开或下载',
      );
    case 'doc':
      if (lower.endsWith('.docx')) {
        return parseDocxBytesFallback(bytes);
      }
      return const FilePreviewResult(
        status: FilePreviewStatus.unsupported,
        message: '在线暂仅支持 DOCX 内嵌预览，可点击右上角在浏览器中打开或下载',
      );
    case 'text':
      final slice =
          bytes.length > maxTextBytes ? bytes.sublist(0, maxTextBytes) : bytes;
      final text = utf8.decode(slice, allowMalformed: true);
      final lines = LineSplitter.split(text).take(36).toList();
      return FilePreviewResult(
        status: FilePreviewStatus.readyText,
        textContent: lines.isEmpty ? '（空文件）' : lines.join('\n'),
        pageIndex: 1,
        pageCount: 1,
        aspectRatio: 1.28,
        modeLabel: '在线文本预览',
        truncated: bytes.length > maxTextBytes || lines.length >= 36,
      );
    case 'pdf':
      return const FilePreviewResult(
        status: FilePreviewStatus.unsupported,
        message: '在线 PDF 已就绪，点击右上角即可在浏览器中直接预览或下载',
      );
    default:
      return FilePreviewResult(
        status: FilePreviewStatus.unsupported,
        message: '${badge.shortLabel} 文件暂不支持内嵌直览，可点击右上角打开或下载',
      );
  }
}

/// 纯 Dart 文件类型分类与展示元信息。
class FileTypeBadgeInfo {
  const FileTypeBadgeInfo({
    required this.shortLabel,
    required this.category,
    required this.colorValue,
    required this.defaultAspectRatio,
    required this.supportsInlinePreview,
  });

  final String shortLabel;
  final String category; // pdf / ppt / doc / sheet / image / text / archive / other
  final int colorValue;
  final double defaultAspectRatio;
  final bool supportsInlinePreview;
}

FileTypeBadgeInfo describeFileType(String fileName, [String? mimeType]) {
  final lower = fileName.trim().toLowerCase();
  final dot = lower.lastIndexOf('.');
  final ext = dot >= 0 && dot < lower.length - 1 ? lower.substring(dot + 1) : '';
  final mime = (mimeType ?? inferMimeFromName(fileName) ?? '').toLowerCase();

  if (ext == 'pdf' || mime == 'application/pdf') {
    return const FileTypeBadgeInfo(
      shortLabel: 'PDF',
      category: 'pdf',
      colorValue: 0xFFDC2626,
      defaultAspectRatio: 0.78,
      supportsInlinePreview: true,
    );
  }
  if (ext == 'pptx' || ext == 'ppt' || ext == 'ppsx') {
    return FileTypeBadgeInfo(
      shortLabel: ext == 'ppt' ? 'PPT' : 'PPTX',
      category: 'ppt',
      colorValue: 0xFFD97706,
      defaultAspectRatio: 1.5,
      supportsInlinePreview: true,
    );
  }
  if (ext == 'docx' || ext == 'doc') {
    return FileTypeBadgeInfo(
      shortLabel: ext.toUpperCase(),
      category: 'doc',
      colorValue: 0xFF2563EB,
      defaultAspectRatio: 0.82,
      supportsInlinePreview: true,
    );
  }
  if (ext == 'xlsx' || ext == 'xls' || ext == 'csv') {
    return FileTypeBadgeInfo(
      shortLabel: ext.toUpperCase(),
      category: ext == 'csv' ? 'text' : 'sheet',
      colorValue: 0xFF059669,
      defaultAspectRatio: 1.35,
      supportsInlinePreview: ext == 'csv',
    );
  }
  if (mime.startsWith('image/') ||
      const <String>{'png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'}.contains(ext)) {
    return FileTypeBadgeInfo(
      shortLabel: ext.isEmpty ? 'IMG' : ext.toUpperCase(),
      category: 'image',
      colorValue: 0xFF7C3AED,
      defaultAspectRatio: 1.5,
      supportsInlinePreview: true,
    );
  }
  if (const <String>{
    'md',
    'markdown',
    'txt',
    'json',
    'yaml',
    'yml',
    'toml',
    'xml',
    'dart',
    'py',
    'js',
    'ts',
    'tsx',
    'jsx',
    'html',
    'css',
    'scss',
    'c',
    'cpp',
    'h',
    'hpp',
    'rs',
    'go',
    'java',
    'kt',
    'sql',
    'sh',
    'ps1',
    'bat',
    'log',
    'ini',
    'env',
  }.contains(ext)) {
    return FileTypeBadgeInfo(
      shortLabel: ext == 'markdown' ? 'MD' : ext.toUpperCase(),
      category: 'text',
      colorValue: 0xFF0F766E,
      defaultAspectRatio: 1.28,
      supportsInlinePreview: true,
    );
  }
  if (const <String>{'zip', 'rar', '7z', 'tar', 'gz'}.contains(ext)) {
    return FileTypeBadgeInfo(
      shortLabel: ext.toUpperCase(),
      category: 'archive',
      colorValue: 0xFF64748B,
      defaultAspectRatio: 1.4,
      supportsInlinePreview: false,
    );
  }
  return FileTypeBadgeInfo(
    shortLabel: ext.isEmpty ? 'FILE' : ext.toUpperCase().substring(0, ext.length > 5 ? 5 : ext.length),
    category: 'other',
    colorValue: 0xFF475569,
    defaultAspectRatio: 1.4,
    supportsInlinePreview: false,
  );
}

/// 格式化文件大小（如 `1.4 MB`、`320 KB`）。
String formatFileSizeBytes(int? bytes) {
  if (bytes == null || bytes < 0) return '';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

/// 纯 Dart 从图片字节头部快速探测原始宽高（< 1ms，无需完整位图解码），支持 PNG / JPEG / GIF / BMP / WebP。
({double width, double height})? probeImageHeaderBytes(Uint8List bytes) {
  if (bytes.length < 16) return null;
  final data = ByteData.sublistView(bytes);

  // PNG: 89 50 4E 47 0D 0A 1A 0A, IHDR width@16, height@20 (big-endian)
  if (bytes.length >= 24 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    final w = data.getUint32(16, Endian.big);
    final h = data.getUint32(20, Endian.big);
    if (w > 0 && h > 0) return (width: w.toDouble(), height: h.toDouble());
  }

  // GIF: "GIF87a" / "GIF89a", width@6, height@8 (little-endian)
  if (bytes[0] == 0x47 && bytes[1] == 0x49 && bytes[2] == 0x46) {
    final w = data.getUint16(6, Endian.little);
    final h = data.getUint16(8, Endian.little);
    if (w > 0 && h > 0) return (width: w.toDouble(), height: h.toDouble());
  }

  // BMP: "BM", width@18, height@22 (little-endian signed int32)
  if (bytes.length >= 26 && bytes[0] == 0x42 && bytes[1] == 0x4D) {
    final w = data.getInt32(18, Endian.little).abs();
    final h = data.getInt32(22, Endian.little).abs();
    if (w > 0 && h > 0) return (width: w.toDouble(), height: h.toDouble());
  }

  // WebP: RIFF....WEBP
  if (bytes.length >= 30 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    final chunk = String.fromCharCodes(bytes.sublist(12, 16));
    if (chunk == 'VP8X' && bytes.length >= 30) {
      final w = 1 + (bytes[24] | (bytes[25] << 8) | (bytes[26] << 16));
      final h = 1 + (bytes[27] | (bytes[28] << 8) | (bytes[29] << 16));
      if (w > 0 && h > 0) return (width: w.toDouble(), height: h.toDouble());
    } else if (chunk == 'VP8 ' && bytes.length >= 30) {
      final w = data.getUint16(26, Endian.little) & 0x3FFF;
      final h = data.getUint16(28, Endian.little) & 0x3FFF;
      if (w > 0 && h > 0) return (width: w.toDouble(), height: h.toDouble());
    } else if (chunk == 'VP8L' && bytes.length >= 25) {
      final bits = data.getUint32(21, Endian.little);
      final w = (bits & 0x3FFF) + 1;
      final h = ((bits >> 14) & 0x3FFF) + 1;
      if (w > 0 && h > 0) return (width: w.toDouble(), height: h.toDouble());
    }
  }

  // JPEG: FF D8 ... SOF0..SOF3
  if (bytes[0] == 0xFF && bytes[1] == 0xD8) {
    var offset = 2;
    while (offset + 9 < bytes.length) {
      if (bytes[offset] != 0xFF) {
        offset++;
        continue;
      }
      while (offset < bytes.length && bytes[offset] == 0xFF) {
        offset++;
      }
      if (offset >= bytes.length) break;
      final marker = bytes[offset++];
      if (marker == 0xD8 || marker == 0xD9 || marker == 0x01) continue;
      if (offset + 2 > bytes.length) break;
      final segLen = data.getUint16(offset, Endian.big);
      if (segLen < 2 || offset + segLen > bytes.length) break;
      final isSof = (marker >= 0xC0 && marker <= 0xC3) ||
          (marker >= 0xC5 && marker <= 0xC7) ||
          (marker >= 0xC9 && marker <= 0xCB) ||
          (marker >= 0xCD && marker <= 0xCF);
      if (isSof && segLen >= 7) {
        final h = data.getUint16(offset + 3, Endian.big);
        final w = data.getUint16(offset + 5, Endian.big);
        if (w > 0 && h > 0) return (width: w.toDouble(), height: h.toDouble());
      }
      offset += segLen;
    }
  }

  return null;
}

/// 纯 Dart 解析 `.pptx` 压缩包，提取缩略图与逐页幻灯片结构文本（无 Office/LibreOffice 时的真实轻量预览兜底）。
FilePreviewResult parsePptxBytesFallback(Uint8List zipBytes, {int page = 1}) {
  try {
    final archive = decodeZipArchiveBounded(zipBytes);
    final budget = ZipBudgetTracker();
    Uint8List? thumb;
    final slideEntries = <({int index, ArchiveFile file})>[];
    final slideRegex = RegExp(r'^ppt/slides/slide(\d+)\.xml$', caseSensitive: false);

    for (final entry in archive.files) {
      if (!entry.isFile) continue;
      final name = entry.name.replaceAll('\\', '/');
      final lower = name.toLowerCase();
      if (lower == 'docprops/thumbnail.jpeg' ||
          lower == 'docprops/thumbnail.jpg' ||
          lower == 'docprops/thumbnail.png') {
        thumb = Uint8List.fromList(
          readZipEntryBytesBounded(entry, budget: budget),
        );
      }
      final match = slideRegex.firstMatch(name);
      if (match != null) {
        final idx = int.tryParse(match.group(1) ?? '');
        if (idx != null) {
          slideEntries.add((index: idx, file: entry));
        }
      }
    }

    slideEntries.sort((a, b) => a.index.compareTo(b.index));
    final total = slideEntries.isEmpty ? 1 : slideEntries.length;
    final clampedPage = page.clamp(1, total);

    String slideTitle = '第 $clampedPage 页';
    final bullets = <String>[];
    if (slideEntries.isNotEmpty) {
      final rawBytes = readZipEntryBytesBounded(
        slideEntries[clampedPage - 1].file,
        budget: budget,
      );
      final xml = utf8.decode(rawBytes, allowMalformed: true);
      final paragraphs = _extractXmlTextLines(xml, tagName: 'a:p', textTag: 'a:t');
      if (paragraphs.isNotEmpty) {
        slideTitle = paragraphs.first;
        bullets.addAll(paragraphs.skip(1).take(10));
      }
    }

    return FilePreviewResult(
      status: FilePreviewStatus.readySlideOutline,
      imageBytes: clampedPage == 1 ? thumb : null,
      slideTitle: slideTitle,
      slideBullets: bullets,
      pageIndex: clampedPage,
      pageCount: total,
      aspectRatio: 1.5,
      modeLabel: '轻量幻灯片预览',
    );
  } catch (e) {
    return FilePreviewResult(
      status: FilePreviewStatus.error,
      message: '解析 PPTX 失败：$e',
    );
  }
}

/// 纯 Dart 解析 `.docx` 文本段落预览（无 Office/LibreOffice 时的真实轻量兜底）。
FilePreviewResult parseDocxBytesFallback(Uint8List zipBytes) {
  try {
    final archive = decodeZipArchiveBounded(zipBytes);
    for (final entry in archive.files) {
      if (!entry.isFile) continue;
      if (entry.name.replaceAll('\\', '/').toLowerCase() == 'word/document.xml') {
        final xml = utf8.decode(
          readZipEntryBytesBounded(entry),
          allowMalformed: true,
        );
        final lines = _extractXmlTextLines(xml, tagName: 'w:p', textTag: 'w:t');
        final previewLines = lines.take(40).toList();
        return FilePreviewResult(
          status: FilePreviewStatus.readyText,
          textContent: previewLines.isEmpty ? '（文档无纯文本段落）' : previewLines.join('\n'),
          pageIndex: 1,
          pageCount: 1,
          aspectRatio: 0.85,
          modeLabel: 'DOCX 文本预览',
          truncated: lines.length > 40,
        );
      }
    }
    return const FilePreviewResult(
      status: FilePreviewStatus.unsupported,
      message: '未在 DOCX 包中找到正文内容',
    );
  } catch (e) {
    return FilePreviewResult(
      status: FilePreviewStatus.error,
      message: '解析 DOCX 失败：$e',
    );
  }
}

List<String> _extractXmlTextLines(
  String xml, {
  required String tagName,
  required String textTag,
}) {
  final paraRegex = RegExp(
    '<$tagName\\b[^>]*>(.*?)</$tagName>',
    dotAll: true,
  );
  final textRegex = RegExp(
    '<$textTag\\b[^>]*>(.*?)</$textTag>',
    dotAll: true,
  );
  final result = <String>[];
  for (final para in paraRegex.allMatches(xml)) {
    final body = para.group(1) ?? '';
    final buf = StringBuffer();
    for (final t in textRegex.allMatches(body)) {
      buf.write(_unescapeXml(t.group(1) ?? ''));
    }
    final line = buf.toString().trim();
    if (line.isNotEmpty) {
      result.add(line);
    }
  }
  return result;
}

String _unescapeXml(String raw) {
  return raw
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&');
}

/// 简单有界内存 LRU 缓存（供图片/文档预览共享，严格控制内存上限）。
class BoundedLruCache<K, V> {
  BoundedLruCache({this.maxEntries = 32});

  final int maxEntries;
  final LinkedHashMap<K, V> _map = LinkedHashMap<K, V>();

  V? get(K key) {
    final val = _map.remove(key);
    if (val != null) {
      _map[key] = val;
    }
    return val;
  }

  void put(K key, V value) {
    _map.remove(key);
    _map[key] = value;
    while (_map.length > maxEntries) {
      _map.remove(_map.keys.first);
    }
  }

  V? remove(K key) => _map.remove(key);

  void clear() => _map.clear();
}

/// 异步并发信号量：限制同时运行的重度 PDF/PPT 渲染任务数，防止打开多文档导图时拖慢画布。
class AsyncPermitPool {
  AsyncPermitPool(this._permits);

  int _permits;
  final Queue<Completer<void>> _waiters = Queue<Completer<void>>();

  Future<T> run<T>(Future<T> Function() action) async {
    if (_permits > 0) {
      _permits--;
    } else {
      final waiter = Completer<void>();
      _waiters.addLast(waiter);
      await waiter.future;
    }
    try {
      return await action();
    } finally {
      if (_waiters.isNotEmpty) {
        _waiters.removeFirst().complete();
      } else {
        _permits++;
      }
    }
  }
}
