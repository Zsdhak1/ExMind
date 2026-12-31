import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'ai_document_reader_web.dart'
    if (dart.library.io) 'ai_document_reader_io.dart' as impl;
import 'bounded_zip_reader.dart';

/// AI 读取导图上下文时的覆盖范围。
enum AiContextScope {
  nodeOnly,
  branchSubtree,
  wholeMap,
  allSheets,
}

extension AiContextScopeX on AiContextScope {
  String get label => switch (this) {
        AiContextScope.nodeOnly => '当前节点',
        AiContextScope.branchSubtree => '当前分支',
        AiContextScope.wholeMap => '整张导图',
        AiContextScope.allSheets => '全部画布',
      };

  static AiContextScope fromRaw(Object? raw) {
    final lower = (raw ?? '').toString().trim().toLowerCase();
    return switch (lower) {
      'branchsubtree' => AiContextScope.branchSubtree,
      'wholemap' => AiContextScope.wholeMap,
      'nodeonly' => AiContextScope.nodeOnly,
      _ => AiContextScope.nodeOnly,
    };
  }
}

/// 单个文件 / 图片 / 链接上下文源的读取结果状态。
enum AiReadSourceStatus {
  ready,
  truncated,
  unavailableOnWeb,
  missing,
  unsupported,
  error,
}

/// 从文件、图片或网页链接中提取出的单个上下文来源。
class AiExtractedSource {
  const AiExtractedSource({
    required this.id,
    required this.nodeId,
    required this.label,
    required this.kind,
    required this.status,
    this.textContent = '',
    this.imageDataUrl,
    this.charCount = 0,
    this.pageCount,
    this.readPages,
    this.note,
  });

  /// 唯一标识（例如 `file:<nodeId>:<path>` 或 `image:<nodeId>`）。
  final String id;
  final String nodeId;

  /// 面向 UI 展示的来源标签（例如 `需求文档.pdf (6页)`）。
  final String label;

  /// `file` / `image` / `link`。
  final String kind;
  final AiReadSourceStatus status;
  final String textContent;

  /// 图片 data URL（例如 `data:image/jpeg;base64,...`）。
  final String? imageDataUrl;
  final int charCount;
  final int? pageCount;
  final int? readPages;

  /// 面向用户可读的状态、截断或错误说明。
  final String? note;

  bool get hasUsableContent =>
      (textContent.trim().isNotEmpty) ||
      (imageDataUrl != null && imageDataUrl!.trim().isNotEmpty);
}

/// 传给多模态视觉模型的单张图片附件。
class AiImageAttachment {
  const AiImageAttachment({
    required this.label,
    required this.dataUrl,
    required this.nodeId,
  });

  final String label;
  final String dataUrl;
  final String nodeId;
}

/// 组装完成的 AI 上下文数据包（文本 + 图片 + 来源明细）。
class AiContextBundle {
  const AiContextBundle({
    required this.textContext,
    this.images = const <AiImageAttachment>[],
    this.sources = const <AiExtractedSource>[],
    this.estimatedChars = 0,
    this.includedNodeCount = 0,
  });

  final String textContext;
  final List<AiImageAttachment> images;
  final List<AiExtractedSource> sources;
  final int estimatedChars;
  final int includedNodeCount;
}

/// 跨平台文档与图片上下文读取服务抽象（桌面/移动端 IO 实现 + Web 优雅降级）。
abstract class AiDocumentReaderService {
  static AiDocumentReaderService? _shared;
  static AiDocumentReaderService get instance =>
      _shared ??= impl.createPlatformAiDocumentReaderService();

  /// 当前平台是否允许直接读取本地磁盘路径。
  bool get supportsLocalDiskFiles;

  Future<AiExtractedSource> readFileNodeSource({
    required String sourceId,
    required String nodeId,
    required String displayName,
    String? localPath,
    String? managedPath,
    String? webUrl,
    int maxChars = 10000,
  });

  Future<AiExtractedSource> readImageNodeSource({
    required String sourceId,
    required String nodeId,
    required String displayName,
    String? localPath,
    String? managedPath,
    String? thumbnailBase64,
    String? thumbnailMime,
    String? webUrl,
  });

  Future<AiExtractedSource> readWebLinkText({
    required String sourceId,
    required String nodeId,
    required String url,
    int maxChars = 6000,
  });

  /// 直接解析内存字节（桌面端与 Web 端均可用，方便网页端临时选取文件给 AI 阅读）。
  Future<AiExtractedSource?> readUploadedBytes({
    required String sourceId,
    required String nodeId,
    required String fileName,
    required Uint8List bytes,
    int maxChars = 10000,
  });
}

const Set<String> _textReadableExtensions = <String>{
  'txt',
  'md',
  'markdown',
  'json',
  'yaml',
  'yml',
  'xml',
  'csv',
  'tsv',
  'log',
  'ini',
  'toml',
  'env',
  'dart',
  'py',
  'js',
  'ts',
  'tsx',
  'jsx',
  'java',
  'kt',
  'swift',
  'go',
  'rs',
  'c',
  'cpp',
  'h',
  'hpp',
  'cs',
  'php',
  'rb',
  'sh',
  'ps1',
  'sql',
  'html',
  'css',
  'scss',
  'vue',
  'svelte',
  'svg',
};

/// 归一化文件扩展名（小写、去掉前导 `.`）。
String normalizeFileExtension(String fileNameOrExt) {
  final trimmed = fileNameOrExt.trim().toLowerCase();
  if (trimmed.isEmpty) return '';
  if (!trimmed.contains('/') && !trimmed.contains('\\')) {
    if (trimmed.startsWith('.') && trimmed.indexOf('.', 1) == -1) {
      return trimmed.substring(1);
    }
    final dot = trimmed.lastIndexOf('.');
    if (dot >= 0 && dot < trimmed.length - 1) {
      return trimmed.substring(dot + 1);
    }
    return trimmed;
  }
  final normalized = trimmed.replaceAll('\\', '/');
  final name = normalized.substring(normalized.lastIndexOf('/') + 1);
  final dot = name.lastIndexOf('.');
  return (dot >= 0 && dot < name.length - 1) ? name.substring(dot + 1) : '';
}

/// 判断扩展名（支持带点或不带点）是否可按纯文本/代码直接读取。
bool isTextReadableExtension(String ext) {
  final normalized = normalizeFileExtension(ext);
  return _textReadableExtensions.contains(normalized);
}

/// 根据文件名推断常见图片 MIME 类型。
String inferImageMimeType(String? fileName, {String? fallback}) {
  final ext = normalizeFileExtension(fileName ?? '');
  final byExt = switch (ext) {
    'png' => 'image/png',
    'jpg' || 'jpeg' => 'image/jpeg',
    'webp' => 'image/webp',
    'gif' => 'image/gif',
    'bmp' => 'image/bmp',
    _ => null,
  };
  if (byExt != null) return byExt;
  final fb = (fallback ?? '').trim();
  if (fb.startsWith('image/')) return fb;
  return 'image/jpeg';
}

/// 纯 Dart 解析 `.docx` 字节并提取纯文本段落（全平台可运行与单测）。
String extractPlainTextFromDocxBytes(
  Uint8List bytes, {
  int maxChars = 12000,
}) {
  final archive = decodeZipArchiveBounded(bytes);
  ArchiveFile? docEntry;
  for (final entry in archive.files) {
    if (!entry.isFile) continue;
    if (entry.name.replaceAll('\\', '/').toLowerCase() == 'word/document.xml') {
      docEntry = entry;
      break;
    }
  }
  if (docEntry == null) {
    throw const FormatException('未在 DOCX 文件中找到 word/document.xml');
  }
  final xml = utf8.decode(readZipEntryBytesBounded(docEntry), allowMalformed: true);
  final paragraphs = _extractXmlParagraphs(xml, paraTag: 'w:p', textTag: 'w:t');
  return _truncateReadableText(paragraphs.join('\n'), maxChars);
}

({String text, int slideCount}) _extractPptxWithSlideCount(
  Uint8List bytes, {
  int maxChars = 12000,
}) {
  final archive = decodeZipArchiveBounded(bytes);
  final budget = ZipBudgetTracker();
  final slideRegex =
      RegExp(r'^ppt/slides/slide(\d+)\.xml$', caseSensitive: false);
  final slides = <({int index, ArchiveFile file})>[];
  for (final entry in archive.files) {
    if (!entry.isFile) continue;
    final name = entry.name.replaceAll('\\', '/');
    final match = slideRegex.firstMatch(name);
    if (match == null) continue;
    final idx = int.tryParse(match.group(1) ?? '');
    if (idx != null) slides.add((index: idx, file: entry));
  }
  if (slides.isEmpty) {
    throw const FormatException('未在 PPTX 文件中找到任何幻灯片正文');
  }
  slides.sort((a, b) => a.index.compareTo(b.index));

  final buffer = StringBuffer();
  var truncated = false;
  for (final slide in slides) {
    final xml = utf8.decode(
      readZipEntryBytesBounded(slide.file, budget: budget),
      allowMalformed: true,
    );
    final lines = _extractXmlParagraphs(xml, paraTag: 'a:p', textTag: 'a:t');
    final section = lines.isEmpty
        ? '--- 第 ${slide.index} 页 ---\n（空白或仅含图片）'
        : '--- 第 ${slide.index} 页 ---\n${lines.join('\n')}';
    if (buffer.isNotEmpty) buffer.writeln();
    if (buffer.length + section.length > maxChars) {
      final remaining = maxChars - buffer.length;
      if (remaining > 0) {
        buffer.write(section.substring(0, remaining));
      }
      truncated = true;
      break;
    }
    buffer.writeln(section);
  }
  final out = buffer.toString().trimRight();
  return (
    text: truncated ? '$out\n...[已截断，仅展示前 $maxChars 字符]' : out,
    slideCount: slides.length,
  );
}

/// 纯 Dart 解析 `.pptx` 字节，按页码顺序提取全部幻灯片文本（全平台可运行与单测）。
String extractPlainTextFromPptxBytes(
  Uint8List bytes, {
  int maxChars = 12000,
}) =>
    _extractPptxWithSlideCount(bytes, maxChars: maxChars).text;

/// 纯 Dart 解析 `.xlsx` 字节，提取共享字符串与各工作表行列文本（全平台可运行与单测）。
String extractPlainTextFromXlsxBytes(
  Uint8List bytes, {
  int maxChars = 12000,
}) {
  final archive = decodeZipArchiveBounded(bytes);
  final budget = ZipBudgetTracker();
  final sharedStrings = <String>[];
  final sheetNames = <int, String>{};
  final sheets = <({int index, ArchiveFile file})>[];
  final sheetRegex =
      RegExp(r'^xl/worksheets/sheet(\d+)\.xml$', caseSensitive: false);

  for (final entry in archive.files) {
    if (!entry.isFile) continue;
    final name = entry.name.replaceAll('\\', '/');
    final lower = name.toLowerCase();
    if (lower == 'xl/sharedstrings.xml') {
      final xml = utf8.decode(
        readZipEntryBytesBounded(entry, budget: budget),
        allowMalformed: true,
      );
      sharedStrings.addAll(_parseXlsxSharedStrings(xml));
    } else if (lower == 'xl/workbook.xml') {
      final xml = utf8.decode(
        readZipEntryBytesBounded(entry, budget: budget),
        allowMalformed: true,
      );
      sheetNames.addAll(_parseXlsxSheetNames(xml));
    } else {
      final match = sheetRegex.firstMatch(name);
      if (match != null) {
        final idx = int.tryParse(match.group(1) ?? '');
        if (idx != null) sheets.add((index: idx, file: entry));
      }
    }
  }

  if (sheets.isEmpty) {
    throw const FormatException('未在 XLSX 文件中找到任何工作表');
  }
  sheets.sort((a, b) => a.index.compareTo(b.index));

  final buffer = StringBuffer();
  var truncated = false;
  final rowRegex = RegExp(r'<row\b[^>]*>(.*?)</row>', dotAll: true);
  final cellRegex = RegExp(r'<c\b([^>]*)>(.*?)</c>', dotAll: true);
  final typeRegex = RegExp(r'\bt="([^"]+)"');
  final valueRegex = RegExp(r'<v\b[^>]*>(.*?)</v>', dotAll: true);
  final textRegex = RegExp(r'<t\b[^>]*>(.*?)</t>', dotAll: true);

  for (final sheet in sheets) {
    final label = sheetNames[sheet.index] ?? 'Sheet${sheet.index}';
    final header = '--- 工作表：$label ---\n';
    if (buffer.length + header.length > maxChars) {
      truncated = true;
      break;
    }
    buffer.write(header);

    final xml = utf8.decode(
      readZipEntryBytesBounded(sheet.file, budget: budget),
      allowMalformed: true,
    );
    for (final rowMatch in rowRegex.allMatches(xml)) {
      final rowBody = rowMatch.group(1) ?? '';
      final values = <String>[];
      for (final cellMatch in cellRegex.allMatches(rowBody)) {
        final attrs = cellMatch.group(1) ?? '';
        final cellBody = cellMatch.group(2) ?? '';
        final cellType = typeRegex.firstMatch(attrs)?.group(1) ?? '';
        String cellText = '';
        if (cellType == 'inlineStr') {
          final sb = StringBuffer();
          for (final t in textRegex.allMatches(cellBody)) {
            sb.write(_unescapeXmlEntities(t.group(1) ?? ''));
          }
          cellText = sb.toString().trim();
        } else {
          final rawVal = valueRegex.firstMatch(cellBody)?.group(1);
          if (rawVal != null) {
            if (cellType == 's') {
              final idx = int.tryParse(rawVal.trim());
              if (idx != null && idx >= 0 && idx < sharedStrings.length) {
                cellText = sharedStrings[idx].trim();
              }
            } else if (cellType == 'b') {
              cellText = rawVal.trim() == '1' ? 'TRUE' : 'FALSE';
            } else {
              cellText = _unescapeXmlEntities(rawVal).trim();
            }
          }
        }
        if (cellText.isNotEmpty) values.add(cellText);
      }
      if (values.isEmpty) continue;
      final line = '${values.join(' | ')}\n';
      if (buffer.length + line.length > maxChars) {
        final remaining = maxChars - buffer.length;
        if (remaining > 0) buffer.write(line.substring(0, remaining));
        truncated = true;
        break;
      }
      buffer.write(line);
    }
    if (truncated) break;
    buffer.writeln();
  }

  final out = buffer.toString().trimRight();
  return truncated ? '$out\n...[已截断，仅展示前 $maxChars 字符]' : out;
}

/// 将 HTML 页面清洗为适合 LLM 阅读的纯文本。
String stripHtmlToReadableText(String html, {int maxChars = 8000}) {
  var text = html;
  text = text.replaceAll(
    RegExp(r'<!--[\s\S]*?-->'),
    ' ',
  );
  text = text.replaceAll(
    RegExp(
      r'<(script|style|noscript|svg|head)\b[^>]*>[\s\S]*?</\1>',
      caseSensitive: false,
    ),
    ' ',
  );
  text = text.replaceAll(
    RegExp(
      r'</?(?:p|div|section|article|header|footer|main|aside|li|ul|ol|tr|h[1-6]|blockquote|pre|br)\b[^>]*>',
      caseSensitive: false,
    ),
    '\n',
  );
  text = text.replaceAll(RegExp(r'<[^>]+>'), ' ');
  text = _unescapeXmlEntities(text);

  final lines = text
      .replaceAll('\r\n', '\n')
      .split('\n')
      .map((line) => line.replaceAll(RegExp(r'[ \t\f\v]+'), ' ').trim())
      .where((line) => line.isNotEmpty)
      .toList();
  return _truncateReadableText(lines.join('\n'), maxChars);
}

/// 跨平台通用的内存文件字节解析器（供 IO 与 Web 的 `readUploadedBytes` 共享）。
AiExtractedSource? extractSourceFromMemoryBytes({
  required String sourceId,
  required String nodeId,
  required String fileName,
  required Uint8List bytes,
  int maxChars = 10000,
}) {
  final ext = normalizeFileExtension(fileName);
  try {
    if (ext == 'docx') {
      final raw = extractPlainTextFromDocxBytes(bytes, maxChars: maxChars);
      final isTruncated = raw.contains('...[已截断');
      return AiExtractedSource(
        id: sourceId,
        nodeId: nodeId,
        label: fileName,
        kind: 'file',
        status: isTruncated
            ? AiReadSourceStatus.truncated
            : AiReadSourceStatus.ready,
        textContent: raw,
        charCount: raw.length,
        note: isTruncated ? '文档较长，已截断至 $maxChars 字符' : null,
      );
    }
    if (ext == 'pptx') {
      final parsed = _extractPptxWithSlideCount(bytes, maxChars: maxChars);
      final slideCount = parsed.slideCount;
      final raw = parsed.text;
      final isTruncated = raw.contains('...[已截断');
      final label = slideCount > 0 ? '$fileName ($slideCount页)' : fileName;
      return AiExtractedSource(
        id: sourceId,
        nodeId: nodeId,
        label: label,
        kind: 'file',
        status: isTruncated
            ? AiReadSourceStatus.truncated
            : AiReadSourceStatus.ready,
        textContent: raw,
        charCount: raw.length,
        pageCount: slideCount > 0 ? slideCount : null,
        readPages: slideCount > 0 ? slideCount : null,
        note: isTruncated ? '幻灯片内容较长，已截断至 $maxChars 字符' : null,
      );
    }
    if (ext == 'xlsx') {
      final raw = extractPlainTextFromXlsxBytes(bytes, maxChars: maxChars);
      final isTruncated = raw.contains('...[已截断');
      return AiExtractedSource(
        id: sourceId,
        nodeId: nodeId,
        label: fileName,
        kind: 'file',
        status: isTruncated
            ? AiReadSourceStatus.truncated
            : AiReadSourceStatus.ready,
        textContent: raw,
        charCount: raw.length,
        note: isTruncated ? '表格内容较长，已截断至 $maxChars 字符' : null,
      );
    }
    if (ext == 'html' || ext == 'htm') {
      final html = utf8.decode(bytes, allowMalformed: true);
      final text = stripHtmlToReadableText(html, maxChars: maxChars);
      final isTruncated = text.contains('...[已截断');
      return AiExtractedSource(
        id: sourceId,
        nodeId: nodeId,
        label: fileName,
        kind: 'file',
        status: isTruncated
            ? AiReadSourceStatus.truncated
            : AiReadSourceStatus.ready,
        textContent: text,
        charCount: text.length,
        note: isTruncated ? '网页文本较长，已截断至 $maxChars 字符' : null,
      );
    }
    if (isTextReadableExtension(ext)) {
      final decoded = utf8.decode(bytes, allowMalformed: true);
      final isTruncated = decoded.length > maxChars;
      final text = _truncateReadableText(decoded, maxChars);
      return AiExtractedSource(
        id: sourceId,
        nodeId: nodeId,
        label: fileName,
        kind: 'file',
        status: isTruncated
            ? AiReadSourceStatus.truncated
            : AiReadSourceStatus.ready,
        textContent: text,
        charCount: text.length,
        note: isTruncated ? '文件较长，已截断至 $maxChars 字符' : null,
      );
    }
    if (const <String>{'png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'}
        .contains(ext)) {
      final mime = inferImageMimeType(fileName);
      final dataUrl = 'data:$mime;base64,${base64Encode(bytes)}';
      return AiExtractedSource(
        id: sourceId,
        nodeId: nodeId,
        label: fileName,
        kind: 'image',
        status: AiReadSourceStatus.ready,
        imageDataUrl: dataUrl,
      );
    }
    return AiExtractedSource(
      id: sourceId,
      nodeId: nodeId,
      label: fileName,
      kind: 'file',
      status: AiReadSourceStatus.unsupported,
      note: '暂不支持直接解析 .$ext 格式内容',
    );
  } catch (e) {
    return AiExtractedSource(
      id: sourceId,
      nodeId: nodeId,
      label: fileName,
      kind: 'file',
      status: AiReadSourceStatus.error,
      note: '解析文件失败：$e',
    );
  }
}

/// 统计 `.pptx` 字节包内的幻灯片页数。
int countPptxSlides(Uint8List bytes) {
  try {
    final archive = decodeZipArchiveBounded(bytes);
    final slideRegex =
        RegExp(r'^ppt/slides/slide(\d+)\.xml$', caseSensitive: false);
    var count = 0;
    for (final entry in archive.files) {
      if (!entry.isFile) continue;
      if (slideRegex.hasMatch(entry.name.replaceAll('\\', '/'))) {
        count++;
      }
    }
    return count;
  } catch (_) {
    return 0;
  }
}

List<String> _parseXlsxSharedStrings(String xml) {
  final siRegex = RegExp(r'<si\b[^>]*>(.*?)</si>', dotAll: true);
  final tRegex = RegExp(r'<t\b[^>]*>(.*?)</t>', dotAll: true);
  final result = <String>[];
  for (final si in siRegex.allMatches(xml)) {
    final body = si.group(1) ?? '';
    final buf = StringBuffer();
    for (final t in tRegex.allMatches(body)) {
      buf.write(_unescapeXmlEntities(t.group(1) ?? ''));
    }
    result.add(buf.toString());
  }
  return result;
}

Map<int, String> _parseXlsxSheetNames(String xml) {
  final sheetTagRegex = RegExp(r'<sheet\b([^>]*)/?>');
  final nameRegex = RegExp(r'\bname="([^"]+)"');
  final map = <int, String>{};
  var index = 1;
  for (final match in sheetTagRegex.allMatches(xml)) {
    final attrs = match.group(1) ?? '';
    final name = nameRegex.firstMatch(attrs)?.group(1);
    if (name != null && name.trim().isNotEmpty) {
      map[index] = _unescapeXmlEntities(name.trim());
    }
    index++;
  }
  return map;
}

List<String> _extractXmlParagraphs(
  String xml, {
  required String paraTag,
  required String textTag,
}) {
  final paraRegex = RegExp('<$paraTag\\b[^>]*>(.*?)</$paraTag>', dotAll: true);
  final textRegex = RegExp('<$textTag\\b[^>]*>(.*?)</$textTag>', dotAll: true);
  final result = <String>[];
  for (final para in paraRegex.allMatches(xml)) {
    final body = para.group(1) ?? '';
    final buf = StringBuffer();
    for (final t in textRegex.allMatches(body)) {
      buf.write(_unescapeXmlEntities(t.group(1) ?? ''));
    }
    final line = buf.toString().trim();
    if (line.isNotEmpty) result.add(line);
  }
  return result;
}

String _unescapeXmlEntities(String raw) {
  var result = raw
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&#39;', "'");
  result = result.replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
    final code = int.tryParse(m.group(1) ?? '', radix: 16);
    return code != null ? String.fromCharCode(code) : m.group(0)!;
  });
  result = result.replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
    final code = int.tryParse(m.group(1) ?? '');
    return code != null ? String.fromCharCode(code) : m.group(0)!;
  });
  // 最后解码 &amp; 防止二次反转义（如 &amp;lt;）
  return result.replaceAll('&amp;', '&');
}

String _truncateReadableText(String text, int maxChars) {
  final trimmed = text.trim();
  if (maxChars <= 0 || trimmed.length <= maxChars) return trimmed;
  return '${trimmed.substring(0, maxChars)}\n...[已截断，仅展示前 $maxChars 字符]';
}
