import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'ai_document_reader_service.dart';
import 'ssrf_guard.dart';

AiDocumentReaderService createPlatformAiDocumentReaderService() =>
    WebAiDocumentReaderService();

/// Web 端上下文读取实现：
/// - 无法直接访问桌面端本地磁盘路径，返回 `unavailableOnWeb` 并给出诚实提示；
/// - 支持在浏览器内存中直接解析临时上传的 Office / HTML / 文本 / 图片字节；
/// - 图片优先复用内嵌缩略图 Base64 或 `http(s)`/`data:` 链接。
class WebAiDocumentReaderService implements AiDocumentReaderService {
  static const int _maxWebResponseBytes = 256 * 1024;

  @override
  bool get supportsLocalDiskFiles => false;

  @override
  Future<AiExtractedSource> readFileNodeSource({
    required String sourceId,
    required String nodeId,
    required String displayName,
    String? localPath,
    String? managedPath,
    String? webUrl,
    int maxChars = 10000,
  }) async {
    final url = (webUrl ?? '').trim();
    if (url.startsWith('http://') || url.startsWith('https://')) {
      return readWebLinkText(
        sourceId: sourceId,
        nodeId: nodeId,
        url: url,
        maxChars: maxChars,
      );
    }

    final hasLocalPath = (localPath ?? '').trim().isNotEmpty ||
        (managedPath ?? '').trim().isNotEmpty;
    if (hasLocalPath) {
      return AiExtractedSource(
        id: sourceId,
        nodeId: nodeId,
        label: displayName,
        kind: 'file',
        status: AiReadSourceStatus.unavailableOnWeb,
        note: '该文件保存在桌面端本地路径，网页端无法直接读取磁盘文件（可点击临时选取本地文件读取）',
      );
    }

    return AiExtractedSource(
      id: sourceId,
      nodeId: nodeId,
      label: displayName,
      kind: 'file',
      status: AiReadSourceStatus.missing,
      note: '未关联可读取的文件地址',
    );
  }

  @override
  Future<AiExtractedSource> readImageNodeSource({
    required String sourceId,
    required String nodeId,
    required String displayName,
    String? localPath,
    String? managedPath,
    String? thumbnailBase64,
    String? thumbnailMime,
    String? webUrl,
  }) async {
    final thumb = (thumbnailBase64 ?? '').trim();
    if (thumb.isNotEmpty) {
      final mime =
          inferImageMimeType(null, fallback: thumbnailMime ?? 'image/jpeg');
      return AiExtractedSource(
        id: sourceId,
        nodeId: nodeId,
        label: displayName,
        kind: 'image',
        status: AiReadSourceStatus.ready,
        imageDataUrl: 'data:$mime;base64,$thumb',
      );
    }

    final url = (webUrl ?? '').trim();
    if (url.startsWith('data:image/') ||
        url.startsWith('http://') ||
        url.startsWith('https://')) {
      return AiExtractedSource(
        id: sourceId,
        nodeId: nodeId,
        label: displayName,
        kind: 'image',
        status: AiReadSourceStatus.ready,
        imageDataUrl: url,
      );
    }

    final hasLocalPath = (localPath ?? '').trim().isNotEmpty ||
        (managedPath ?? '').trim().isNotEmpty;
    if (hasLocalPath) {
      return AiExtractedSource(
        id: sourceId,
        nodeId: nodeId,
        label: displayName,
        kind: 'image',
        status: AiReadSourceStatus.unavailableOnWeb,
        note: '该图片仅保存在桌面端本地路径，网页端无法直接读取磁盘原图',
      );
    }

    return AiExtractedSource(
      id: sourceId,
      nodeId: nodeId,
      label: displayName,
      kind: 'image',
      status: AiReadSourceStatus.missing,
      note: '未找到可用的图片链接或缩略图',
    );
  }

  @override
  Future<AiExtractedSource> readWebLinkText({
    required String sourceId,
    required String nodeId,
    required String url,
    int maxChars = 6000,
  }) async {
    final trimmed = url.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        !uri.hasScheme ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      return AiExtractedSource(
        id: sourceId,
        nodeId: nodeId,
        label: trimmed,
        kind: 'link',
        status: AiReadSourceStatus.error,
        note: '链接地址格式不正确',
      );
    }

    final blocked = await SsrfGuard.validateOutboundUri(uri);
    if (blocked != null) {
      return AiExtractedSource(
        id: sourceId,
        nodeId: nodeId,
        label: uri.host.isEmpty ? trimmed : uri.host,
        kind: 'link',
        status: AiReadSourceStatus.error,
        note: blocked,
      );
    }

    final client = http.Client();
    try {
      final response =
          await client.get(uri).timeout(const Duration(seconds: 8));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return AiExtractedSource(
          id: sourceId,
          nodeId: nodeId,
          label: uri.host,
          kind: 'link',
          status: AiReadSourceStatus.error,
          note: '抓取网页失败（HTTP ${response.statusCode}）',
        );
      }
      final bytes = response.bodyBytes.length > _maxWebResponseBytes
          ? response.bodyBytes.sublist(0, _maxWebResponseBytes)
          : response.bodyBytes;
      final truncatedByBytes = response.bodyBytes.length > _maxWebResponseBytes;
      final rawText = utf8.decode(bytes, allowMalformed: true);
      final contentType = (response.headers['content-type'] ?? '').toLowerCase();
      final cleaned = contentType.contains('html') || rawText.contains('<html')
          ? stripHtmlToReadableText(rawText, maxChars: maxChars)
          : (rawText.length > maxChars
              ? '${rawText.substring(0, maxChars)}\n...[已截断，仅展示前 $maxChars 字符]'
              : rawText.trim());
      final truncated = truncatedByBytes || cleaned.contains('...[已截断');
      return AiExtractedSource(
        id: sourceId,
        nodeId: nodeId,
        label: uri.host,
        kind: 'link',
        status: truncated
            ? AiReadSourceStatus.truncated
            : AiReadSourceStatus.ready,
        textContent: cleaned,
        charCount: cleaned.length,
        note: truncated ? '网页内容较长，已截断读取前段正文' : null,
      );
    } on TimeoutException {
      return AiExtractedSource(
        id: sourceId,
        nodeId: nodeId,
        label: uri.host,
        kind: 'link',
        status: AiReadSourceStatus.error,
        note: '读取网页超时（8 秒）',
      );
    } catch (e) {
      return AiExtractedSource(
        id: sourceId,
        nodeId: nodeId,
        label: uri.host,
        kind: 'link',
        status: AiReadSourceStatus.error,
        note: '网页端可能受浏览器跨域限制（CORS），无法直接读取：$e',
      );
    } finally {
      client.close();
    }
  }

  @override
  Future<AiExtractedSource?> readUploadedBytes({
    required String sourceId,
    required String nodeId,
    required String fileName,
    required Uint8List bytes,
    int maxChars = 10000,
  }) async {
    return extractSourceFromMemoryBytes(
      sourceId: sourceId,
      nodeId: nodeId,
      fileName: fileName,
      bytes: bytes,
      maxChars: maxChars,
    );
  }
}
