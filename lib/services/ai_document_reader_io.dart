import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:http/http.dart' as http;
import 'package:pdfrx/pdfrx.dart';

import 'ai_document_reader_service.dart';
import 'file_path_security.dart';
import 'media_preview_service.dart';

AiDocumentReaderService createPlatformAiDocumentReaderService() =>
    IoAiDocumentReaderService();

/// 桌面端 / 移动端真实文档、图片与网页上下文读取实现：
/// - 有界 LRU 缓存（48 项），按路径 + 修改时间 + 文件大小 + 字符预算失活；
/// - 文件大小硬上限：PDF/Office 25MB、纯文本 2MB、图片 12MB；
/// - PDF 通过 pdfrx `page.loadText()` 提取真实正文（超 16 页采样前 12 页 + 末 2 页）；
/// - Office (DOCX/PPTX/XLSX) 使用纯 Dart ZIP 解析；
/// - 图片优先受管路径 -> 本地路径 -> 缩略图，超过 1.5MB 自动缩放到 1280px 以内；
/// - 网页链接使用 8 秒超时 + 256KB 流式读取上限。
class IoAiDocumentReaderService implements AiDocumentReaderService {
  static const int _maxOfficeOrPdfBytes = 25 * 1024 * 1024;
  static const int _maxPlainTextBytes = 2 * 1024 * 1024;
  static const int _maxImageBytes = 12 * 1024 * 1024;
  static const int _inlineImageRawLimit = 1536 * 1024; // 1.5 MB
  static const int _maxWebResponseBytes = 256 * 1024; // 256 KB

  final BoundedLruCache<String, AiExtractedSource> _cache =
      BoundedLruCache<String, AiExtractedSource>(maxEntries: 48);
  bool _pdfrxReady = false;

  @override
  bool get supportsLocalDiskFiles => true;

  Future<void> _ensurePdfrxInitialized() async {
    if (_pdfrxReady) return;
    await pdfrxFlutterInitialize();
    _pdfrxReady = true;
  }

  String? _pickExistingLocalPath(String? managedPath, String? localPath) {
    final candidates = <String>[
      if (managedPath != null && managedPath.trim().isNotEmpty)
        managedPath.trim(),
      if (localPath != null && localPath.trim().isNotEmpty) localPath.trim(),
    ];
    for (final path in candidates) {
      if (!FilePathSecurity.validateLocalPathForRead(path).isAllowed) {
        continue;
      }
      try {
        if (File(path).existsSync()) return path;
      } catch (_) {
        // 忽略非法路径
      }
    }
    return null;
  }

  bool _hasBlockedLocalPath(String? managedPath, String? localPath) {
    final candidates = <String>[
      if (managedPath != null && managedPath.trim().isNotEmpty)
        managedPath.trim(),
      if (localPath != null && localPath.trim().isNotEmpty) localPath.trim(),
    ];
    return candidates.any(FilePathSecurity.isBlockedUncOrDevicePath);
  }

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
    final existingPath = _pickExistingLocalPath(managedPath, localPath);
    if (existingPath == null) {
      if (_hasBlockedLocalPath(managedPath, localPath)) {
        return AiExtractedSource(
          id: sourceId,
          nodeId: nodeId,
          label: displayName,
          kind: 'file',
          status: AiReadSourceStatus.error,
          note: '出于安全策略，已阻止读取网络共享或设备路径',
        );
      }
      final url = (webUrl ?? '').trim();
      if (url.startsWith('http://') || url.startsWith('https://')) {
        return readWebLinkText(
          sourceId: sourceId,
          nodeId: nodeId,
          url: url,
          maxChars: maxChars,
        );
      }
      return AiExtractedSource(
        id: sourceId,
        nodeId: nodeId,
        label: displayName,
        kind: 'file',
        status: AiReadSourceStatus.missing,
        note: '未找到本地文件，可能已移动或删除',
      );
    }

    final file = File(existingPath);
    FileStat stat;
    try {
      stat = await file.stat();
    } catch (e) {
      return AiExtractedSource(
        id: sourceId,
        nodeId: nodeId,
        label: displayName,
        kind: 'file',
        status: AiReadSourceStatus.error,
        note: '读取文件元信息失败：$e',
      );
    }

    final cacheKey =
        '$existingPath|${stat.modified.millisecondsSinceEpoch}|${stat.size}|$maxChars';
    final cached = _cache.get(cacheKey);
    if (cached != null) {
      return AiExtractedSource(
        id: sourceId,
        nodeId: nodeId,
        label: cached.label,
        kind: cached.kind,
        status: cached.status,
        textContent: cached.textContent,
        imageDataUrl: cached.imageDataUrl,
        charCount: cached.charCount,
        pageCount: cached.pageCount,
        readPages: cached.readPages,
        note: cached.note,
      );
    }

    final ext = normalizeFileExtension(
      displayName.trim().isNotEmpty ? displayName : existingPath,
    );
    AiExtractedSource result;
    if (ext == 'pdf') {
      result = await _readPdfFile(
        sourceId: sourceId,
        nodeId: nodeId,
        displayName: displayName,
        file: file,
        fileSize: stat.size,
        maxChars: maxChars,
      );
    } else if (ext == 'docx' || ext == 'pptx' || ext == 'xlsx') {
      if (stat.size > _maxOfficeOrPdfBytes) {
        result = AiExtractedSource(
          id: sourceId,
          nodeId: nodeId,
          label: displayName,
          kind: 'file',
          status: AiReadSourceStatus.error,
          note: '文档体积超过 25 MB 上限，暂跳过全文读取',
        );
      } else {
        try {
          final bytes = await file.readAsBytes();
          result = extractSourceFromMemoryBytes(
                sourceId: sourceId,
                nodeId: nodeId,
                fileName: displayName,
                bytes: bytes,
                maxChars: maxChars,
              ) ??
              AiExtractedSource(
                id: sourceId,
                nodeId: nodeId,
                label: displayName,
                kind: 'file',
                status: AiReadSourceStatus.unsupported,
                note: '暂不支持解析 .$ext 文件',
              );
        } catch (e) {
          result = AiExtractedSource(
            id: sourceId,
            nodeId: nodeId,
            label: displayName,
            kind: 'file',
            status: AiReadSourceStatus.error,
            note: '读取文档失败：$e',
          );
        }
      }
    } else if (ext == 'html' || ext == 'htm' || isTextReadableExtension(ext)) {
      result = await _readTextFile(
        sourceId: sourceId,
        nodeId: nodeId,
        displayName: displayName,
        file: file,
        ext: ext,
        fileSize: stat.size,
        maxChars: maxChars,
      );
    } else {
      result = AiExtractedSource(
        id: sourceId,
        nodeId: nodeId,
        label: displayName,
        kind: 'file',
        status: AiReadSourceStatus.unsupported,
        note: '暂不支持直接读取 .$ext 文件正文',
      );
    }

    if (result.status == AiReadSourceStatus.ready ||
        result.status == AiReadSourceStatus.truncated) {
      _cache.put(cacheKey, result);
    }
    return result;
  }

  Future<AiExtractedSource> _readTextFile({
    required String sourceId,
    required String nodeId,
    required String displayName,
    required File file,
    required String ext,
    required int fileSize,
    required int maxChars,
  }) async {
    try {
      final readCap = fileSize > _maxPlainTextBytes ? _maxPlainTextBytes : fileSize;
      final raf = await file.open();
      late Uint8List bytes;
      try {
        bytes = await raf.read(readCap);
      } finally {
        await raf.close();
      }
      var text = utf8.decode(bytes, allowMalformed: true);
      if (ext == 'html' || ext == 'htm') {
        text = stripHtmlToReadableText(text, maxChars: maxChars);
      }
      final truncatedBySize = fileSize > _maxPlainTextBytes;
      final truncatedByChars = text.length > maxChars;
      final finalText = truncatedByChars
          ? '${text.substring(0, maxChars)}\n...[已截断，仅展示前 $maxChars 字符]'
          : text;
      final isTruncated = truncatedBySize || truncatedByChars;
      return AiExtractedSource(
        id: sourceId,
        nodeId: nodeId,
        label: displayName,
        kind: 'file',
        status: isTruncated
            ? AiReadSourceStatus.truncated
            : AiReadSourceStatus.ready,
        textContent: finalText,
        charCount: finalText.length,
        note: isTruncated ? '文件较大，已截断读取核心片段' : null,
      );
    } catch (e) {
      return AiExtractedSource(
        id: sourceId,
        nodeId: nodeId,
        label: displayName,
        kind: 'file',
        status: AiReadSourceStatus.error,
        note: '读取文本文件失败：$e',
      );
    }
  }

  Future<AiExtractedSource> _readPdfFile({
    required String sourceId,
    required String nodeId,
    required String displayName,
    required File file,
    required int fileSize,
    required int maxChars,
  }) async {
    if (fileSize > _maxOfficeOrPdfBytes) {
      return AiExtractedSource(
        id: sourceId,
        nodeId: nodeId,
        label: displayName,
        kind: 'file',
        status: AiReadSourceStatus.error,
        note: 'PDF 文件超过 25 MB 上限，暂跳过全文读取',
      );
    }

    try {
      await _ensurePdfrxInitialized();
      final doc = await PdfDocument.openFile(file.path);
      try {
        final total = doc.pages.length;
        if (total <= 0) {
          return AiExtractedSource(
            id: sourceId,
            nodeId: nodeId,
            label: displayName,
            kind: 'file',
            status: AiReadSourceStatus.error,
            note: 'PDF 不包含可读取页面',
          );
        }

        final targetPages = <int>[];
        if (total <= 16) {
          for (var i = 1; i <= total; i++) {
            targetPages.add(i);
          }
        } else {
          for (var i = 1; i <= 12; i++) {
            targetPages.add(i);
          }
          targetPages.add(total - 1);
          targetPages.add(total);
        }

        final buffer = StringBuffer();
        var readPages = 0;
        var truncated = total > 16;
        int? previousPage;

        for (final pageNum in targetPages) {
          if (previousPage != null && pageNum > previousPage + 1) {
            buffer.writeln(
              '\n[...共 $total 页，已跳过第 ${previousPage + 1}~${pageNum - 1} 页...]\n',
            );
          }
          previousPage = pageNum;
          final page = doc.pages[pageNum - 1];
          final rawText = await page.loadText();
          final text = (rawText?.fullText ?? '').trim();
          final section = '--- 第 $pageNum 页 ---\n${text.isEmpty ? '（无可选文本，可能为扫描页）' : text}';
          if (buffer.length + section.length > maxChars) {
            final remaining = maxChars - buffer.length;
            if (remaining > 0) {
              buffer.write(section.substring(0, remaining));
              readPages++;
            }
            truncated = true;
            break;
          }
          buffer.writeln(section);
          readPages++;
        }

        final content = buffer.toString().trimRight();
        final finalText = truncated
            ? '$content\n...[已截断，已读 $readPages/$total 页]'
            : content;
        return AiExtractedSource(
          id: sourceId,
          nodeId: nodeId,
          label: '$displayName ($total页)',
          kind: 'file',
          status: truncated
              ? AiReadSourceStatus.truncated
              : AiReadSourceStatus.ready,
          textContent: finalText,
          charCount: finalText.length,
          pageCount: total,
          readPages: readPages,
          note: truncated ? 'PDF 较长，已采样读取 $readPages/$total 页' : null,
        );
      } finally {
        await doc.dispose();
      }
    } catch (e) {
      return AiExtractedSource(
        id: sourceId,
        nodeId: nodeId,
        label: displayName,
        kind: 'file',
        status: AiReadSourceStatus.error,
        note: '解析 PDF 失败：$e',
      );
    }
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
    final existingPath = _pickExistingLocalPath(managedPath, localPath);
    if (existingPath != null) {
      try {
        final file = File(existingPath);
        final stat = await file.stat();
        final cacheKey =
            'img|$existingPath|${stat.modified.millisecondsSinceEpoch}|${stat.size}';
        final cached = _cache.get(cacheKey);
        if (cached != null) {
          return AiExtractedSource(
            id: sourceId,
            nodeId: nodeId,
            label: displayName,
            kind: 'image',
            status: cached.status,
            imageDataUrl: cached.imageDataUrl,
            note: cached.note,
          );
        }

        if (stat.size <= _inlineImageRawLimit && stat.size > 0) {
          final bytes = await file.readAsBytes();
          final mime = inferImageMimeType(existingPath);
          final dataUrl = 'data:$mime;base64,${base64Encode(bytes)}';
          final res = AiExtractedSource(
            id: sourceId,
            nodeId: nodeId,
            label: displayName,
            kind: 'image',
            status: AiReadSourceStatus.ready,
            imageDataUrl: dataUrl,
          );
          _cache.put(cacheKey, res);
          return res;
        }

        // 大图优先复用已生成的紧凑缩略图，避免重复解码耗时。
        final thumb = (thumbnailBase64 ?? '').trim();
        if (thumb.isNotEmpty) {
          final mime = inferImageMimeType(
            null,
            fallback: thumbnailMime ?? 'image/jpeg',
          );
          return AiExtractedSource(
            id: sourceId,
            nodeId: nodeId,
            label: displayName,
            kind: 'image',
            status: AiReadSourceStatus.ready,
            imageDataUrl: 'data:$mime;base64,$thumb',
            note: '原图较大，已使用紧凑缩略图发送',
          );
        }

        if (stat.size > _maxImageBytes) {
          return AiExtractedSource(
            id: sourceId,
            nodeId: nodeId,
            label: displayName,
            kind: 'image',
            status: AiReadSourceStatus.error,
            note: '图片体积超过 12 MB 上限且无可用缩略图',
          );
        }

        // 无缩略图且超过 1.5MB 时，尝试使用 dart:ui 压缩到 1280px 宽度。
        final bytes = await file.readAsBytes();
        final resizedUrl = await _downscaleImageToDataUrl(bytes, targetWidth: 1280);
        if (resizedUrl != null) {
          final res = AiExtractedSource(
            id: sourceId,
            nodeId: nodeId,
            label: displayName,
            kind: 'image',
            status: AiReadSourceStatus.ready,
            imageDataUrl: resizedUrl,
            note: '原图较大，已自动压缩至 1280px 发送',
          );
          _cache.put(cacheKey, res);
          return res;
        }
      } catch (e) {
        return AiExtractedSource(
          id: sourceId,
          nodeId: nodeId,
          label: displayName,
          kind: 'image',
          status: AiReadSourceStatus.error,
          note: '读取图片失败：$e',
        );
      }
    }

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

    return AiExtractedSource(
      id: sourceId,
      nodeId: nodeId,
      label: displayName,
      kind: 'image',
      status: AiReadSourceStatus.missing,
      note: '未找到可用的图片文件或缩略图',
    );
  }

  Future<String?> _downscaleImageToDataUrl(
    Uint8List bytes, {
    int targetWidth = 1280,
  }) async {
    ui.Codec? codec;
    ui.Image? image;
    try {
      codec = await ui.instantiateImageCodec(bytes, targetWidth: targetWidth);
      final frame = await codec.getNextFrame();
      image = frame.image;
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      final png = byteData?.buffer.asUint8List();
      if (png == null || png.isEmpty) return null;
      return 'data:image/png;base64,${base64Encode(png)}';
    } catch (_) {
      return null;
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }

  /// 判断 IP 地址是否属于本机回环、私网、链路本地、元数据、组播或保留地址段（防 SSRF）。
  static bool isBlockedAddress(InternetAddress addr) {
    final bytes = addr.rawAddress;
    if (bytes.length == 4) {
      return _isBlockedIpv4(bytes[0], bytes[1], bytes[2], bytes[3]);
    }
    if (bytes.length == 16) {
      var allZero = true;
      for (var i = 0; i < 16; i++) {
        if (bytes[i] != 0) {
          allZero = false;
          break;
        }
      }
      if (allZero) return true; // ::

      var isLoopback = true;
      for (var i = 0; i < 15; i++) {
        if (bytes[i] != 0) {
          isLoopback = false;
          break;
        }
      }
      if (isLoopback && bytes[15] == 1) return true; // ::1

      var isIpv4Mapped = true;
      for (var i = 0; i < 10; i++) {
        if (bytes[i] != 0) {
          isIpv4Mapped = false;
          break;
        }
      }
      if (isIpv4Mapped && bytes[10] == 0xff && bytes[11] == 0xff) {
        return _isBlockedIpv4(bytes[12], bytes[13], bytes[14], bytes[15]);
      }

      if (bytes[0] == 0xfe && (bytes[1] & 0xc0) == 0x80) return true; // fe80::/10
      if ((bytes[0] & 0xfe) == 0xfc) return true; // fc00::/7
      if (bytes[0] == 0xff) return true; // ff00::/8
      return false;
    }
    return true;
  }

  static bool _isBlockedIpv4(int b0, int b1, int b2, int b3) {
    if (b0 == 0) return true; // 0.0.0.0/8
    if (b0 == 10) return true; // 10.0.0.0/8
    if (b0 == 100 && b1 >= 64 && b1 <= 127) return true; // 100.64.0.0/10
    if (b0 == 127) return true; // 127.0.0.0/8
    if (b0 == 169 && b1 == 254) return true; // 169.254.0.0/16
    if (b0 == 172 && b1 >= 16 && b1 <= 31) return true; // 172.16.0.0/12
    if (b0 == 192 && b1 == 168) return true; // 192.168.0.0/16
    if (b0 >= 224) return true; // 224.0.0.0/4 multicast + 240.0.0.0/4 reserved
    return false;
  }

  static bool _isBlockedHostName(String host) {
    var normalized = host.trim().toLowerCase();
    if (normalized.startsWith('[') && normalized.endsWith(']')) {
      normalized = normalized.substring(1, normalized.length - 1);
    }
    if (normalized.endsWith('.')) {
      normalized = normalized.substring(0, normalized.length - 1);
    }
    return normalized.isEmpty ||
        normalized == 'localhost' ||
        normalized.endsWith('.localhost');
  }

  static Future<String?> _validateTargetUri(Uri uri) async {
    if (!uri.hasScheme ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      return '链接地址格式不正确';
    }
    var cleanHost = uri.host.trim();
    if (cleanHost.startsWith('[') && cleanHost.endsWith(']')) {
      cleanHost = cleanHost.substring(1, cleanHost.length - 1);
    }
    if (_isBlockedHostName(cleanHost)) {
      return '已拦截访问本机地址（SSRF 防护）';
    }
    final literal = InternetAddress.tryParse(cleanHost);
    if (literal != null) {
      if (isBlockedAddress(literal)) {
        return '已拦截访问内网或保留 IP 地址（SSRF 防护）';
      }
      return null;
    }
    final List<InternetAddress> addrs;
    try {
      addrs = await InternetAddress.lookup(cleanHost)
          .timeout(const Duration(seconds: 5));
    } on TimeoutException {
      return '域名解析超时';
    } catch (e) {
      return '域名解析失败：$e';
    }
    if (addrs.isEmpty) {
      return '未能解析目标域名地址';
    }
    for (final addr in addrs) {
      if (isBlockedAddress(addr)) {
        return '已拦截访问内网或保留 IP 地址（SSRF 防护）';
      }
    }
    return null;
  }

  @override
  Future<AiExtractedSource> readWebLinkText({
    required String sourceId,
    required String nodeId,
    required String url,
    int maxChars = 6000,
  }) async {
    final trimmed = url.trim();
    final initialUri = Uri.tryParse(trimmed);
    if (initialUri == null ||
        !initialUri.hasScheme ||
        (initialUri.scheme != 'http' && initialUri.scheme != 'https') ||
        initialUri.host.isEmpty) {
      return AiExtractedSource(
        id: sourceId,
        nodeId: nodeId,
        label: trimmed,
        kind: 'link',
        status: AiReadSourceStatus.error,
        note: '链接地址格式不正确',
      );
    }

    const redirectCodes = <int>{301, 302, 303, 307, 308};
    const maxRedirects = 3;
    final client = http.Client();
    var currentUri = initialUri;
    try {
      http.StreamedResponse? response;
      for (var hop = 0; hop <= maxRedirects; hop++) {
        final blockedReason = await _validateTargetUri(currentUri);
        if (blockedReason != null) {
          return AiExtractedSource(
            id: sourceId,
            nodeId: nodeId,
            label: currentUri.host.isEmpty ? trimmed : currentUri.host,
            kind: 'link',
            status: AiReadSourceStatus.error,
            note: blockedReason,
          );
        }

        final request = http.Request('GET', currentUri)
          ..followRedirects = false
          ..headers['Accept'] =
              'text/html,text/plain,application/json;q=0.9,*/*;q=0.5';
        final currentRes =
            await client.send(request).timeout(const Duration(seconds: 8));
        if (redirectCodes.contains(currentRes.statusCode)) {
          unawaited(
            currentRes.stream
                .listen((_) {}, onError: (_) {}, cancelOnError: true)
                .cancel(),
          );
          if (hop >= maxRedirects) {
            return AiExtractedSource(
              id: sourceId,
              nodeId: nodeId,
              label: currentUri.host,
              kind: 'link',
              status: AiReadSourceStatus.error,
              note: '网页重定向次数过多（超过 $maxRedirects 次）',
            );
          }
          final location = currentRes.headers['location']?.trim();
          if (location == null || location.isEmpty) {
            return AiExtractedSource(
              id: sourceId,
              nodeId: nodeId,
              label: currentUri.host,
              kind: 'link',
              status: AiReadSourceStatus.error,
              note: '网页重定向缺少 Location 目标地址',
            );
          }
          try {
            currentUri = currentUri.resolve(location);
          } on FormatException {
            return AiExtractedSource(
              id: sourceId,
              nodeId: nodeId,
              label: currentUri.host,
              kind: 'link',
              status: AiReadSourceStatus.error,
              note: '网页重定向目标地址格式不正确',
            );
          }
          continue;
        }
        response = currentRes;
        break;
      }

      if (response == null) {
        return AiExtractedSource(
          id: sourceId,
          nodeId: nodeId,
          label: currentUri.host,
          kind: 'link',
          status: AiReadSourceStatus.error,
          note: '抓取网页失败（无响应）',
        );
      }

      if (response.statusCode < 200 || response.statusCode >= 300) {
        unawaited(
          response.stream
              .listen((_) {}, onError: (_) {}, cancelOnError: true)
              .cancel(),
        );
        return AiExtractedSource(
          id: sourceId,
          nodeId: nodeId,
          label: currentUri.host,
          kind: 'link',
          status: AiReadSourceStatus.error,
          note: '抓取网页失败（HTTP ${response.statusCode}）',
        );
      }

      final builder = BytesBuilder(copy: false);
      var truncatedByBytes = false;
      await for (final chunk
          in response.stream.timeout(const Duration(seconds: 8))) {
        final remaining = _maxWebResponseBytes - builder.length;
        if (remaining <= 0) {
          truncatedByBytes = true;
          break;
        }
        if (chunk.length <= remaining) {
          builder.add(chunk);
        } else {
          builder.add(chunk.sublist(0, remaining));
          truncatedByBytes = true;
          break;
        }
      }

      final contentType = (response.headers['content-type'] ?? '').toLowerCase();
      final rawText = utf8.decode(builder.toBytes(), allowMalformed: true);
      final cleaned = contentType.contains('html') || rawText.contains('<html')
          ? stripHtmlToReadableText(rawText, maxChars: maxChars)
          : (rawText.length > maxChars
              ? '${rawText.substring(0, maxChars)}\n...[已截断，仅展示前 $maxChars 字符]'
              : rawText.trim());
      final truncated = truncatedByBytes || cleaned.contains('...[已截断');
      return AiExtractedSource(
        id: sourceId,
        nodeId: nodeId,
        label: currentUri.host,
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
        label: currentUri.host,
        kind: 'link',
        status: AiReadSourceStatus.error,
        note: '读取网页超时（8 秒）',
      );
    } catch (e) {
      return AiExtractedSource(
        id: sourceId,
        nodeId: nodeId,
        label: currentUri.host,
        kind: 'link',
        status: AiReadSourceStatus.error,
        note: '读取网页失败：$e',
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
