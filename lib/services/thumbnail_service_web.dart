import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'media_preview_service.dart';
import 'thumbnail_service.dart';

ThumbnailService createPlatformThumbnailService() => WebThumbnailService();

/// 网页端紧凑缩略图管线实现（基于 `package:web` + `<canvas>` + Cache API）：
/// - 图片通过 `Blob` + `HTMLImageElement` 异步解码并离屏 `<canvas>` 等比缩放到 <= 360px，导出高压缩 WebP / JPEG；
/// - PPTX 优先提取内嵌缩略图压缩，缺省与 DOCX/文本/PDF 统一离屏 `<canvas>` 渲染紧凑预览卡片；
/// - 除内存 LRU 与并发去重外，额外持久化到浏览器 Cache API（`exmind-thumbnails-v1`）跨刷新复用。
class WebThumbnailService extends BaseThumbnailService {
  WebThumbnailService() : super(maxCacheEntries: 64, maxConcurrency: 2);

  static const String _cacheStorageName = 'exmind-thumbnails-v1';
  static const int _maxTextReadBytes = 6 * 1024;

  @override
  Future<CachedThumbnail?> generateImageThumbnailFromBytes(
    Uint8List bytes, {
    required String sourceKey,
    String? mimeType,
    int maxDimension = ThumbnailService.defaultMaxDimension,
  }) {
    if (bytes.isEmpty || bytes.length > ThumbnailService.maxSourceBytes) {
      return Future<CachedThumbnail?>.value(null);
    }
    final safeMax = maxDimension.clamp(64, 1024);
    final cacheKey = normalizeCacheKey(sourceKey, safeMax);

    return runDeduplicated(
      cacheKey: cacheKey,
      compute: () async {
        final persisted = await _readFromBrowserCache(cacheKey);
        if (persisted != null) {
          recordExternalCacheHit();
          return persisted;
        }
        final generated = await _downscaleImageOnCanvas(
          bytes: bytes,
          cacheKey: cacheKey,
          mimeType: mimeType,
          maxDimension: safeMax,
          originalBytes: bytes.length,
        );
        if (generated != null) {
          unawaited(_writeToBrowserCache(cacheKey, generated));
        }
        return generated;
      },
    );
  }

  @override
  Future<CachedThumbnail?> generateFileThumbnailFromBytes(
    Uint8List bytes, {
    required String fileName,
    required String sourceKey,
    String? mimeType,
    int maxDimension = ThumbnailService.defaultMaxDimension,
  }) {
    if (bytes.isEmpty || bytes.length > ThumbnailService.maxSourceBytes) {
      return Future<CachedThumbnail?>.value(null);
    }
    final safeMax = maxDimension.clamp(64, 1024);
    final cacheKey = normalizeCacheKey(sourceKey, safeMax);
    final badge = describeFileType(fileName, mimeType);

    if (badge.category == 'image') {
      return generateImageThumbnailFromBytes(
        bytes,
        sourceKey: sourceKey,
        mimeType: mimeType,
        maxDimension: safeMax,
      );
    }

    return runDeduplicated(
      cacheKey: cacheKey,
      compute: () async {
        final persisted = await _readFromBrowserCache(cacheKey);
        if (persisted != null) {
          recordExternalCacheHit();
          return persisted;
        }

        CachedThumbnail? generated;
        final lower = fileName.trim().toLowerCase();

        if (badge.category == 'ppt' && lower.endsWith('.pptx')) {
          final parsed = parsePptxBytesFallback(bytes, page: 1);
          if (parsed.imageBytes != null && parsed.imageBytes!.isNotEmpty) {
            generated = await _downscaleImageOnCanvas(
              bytes: parsed.imageBytes!,
              cacheKey: cacheKey,
              mimeType: 'image/jpeg',
              maxDimension: safeMax,
              originalBytes: bytes.length,
            );
          }
          generated ??= _renderCardOnCanvas(
            cacheKey: cacheKey,
            badge: badge,
            title: parsed.slideTitle ?? fileName,
            subtitle: '$fileName · ${parsed.pageCount} 页',
            lines: parsed.slideBullets.take(5).toList(),
            width: safeMax,
            height: (safeMax * 2 / 3).round(),
            originalBytes: bytes.length,
          );
        } else if (badge.category == 'doc' && lower.endsWith('.docx')) {
          final parsed = parseDocxBytesFallback(bytes);
          final lines = LineSplitter.split(parsed.textContent ?? '')
              .map((l) => l.trim())
              .where((l) => l.isNotEmpty)
              .take(7)
              .toList();
          generated = _renderCardOnCanvas(
            cacheKey: cacheKey,
            badge: badge,
            title: fileName,
            subtitle: 'DOCX 文档摘要 · ${formatFileSizeBytes(bytes.length)}',
            lines: lines,
            width: safeMax,
            height: (safeMax * 260 / 360).round(),
            originalBytes: bytes.length,
          );
        } else if (badge.category == 'text') {
          final slice = bytes.length > _maxTextReadBytes
              ? bytes.sublist(0, _maxTextReadBytes)
              : bytes;
          final text = utf8.decode(slice, allowMalformed: true);
          final lines = LineSplitter.split(text)
              .map((l) => l.trimRight())
              .where((l) => l.trim().isNotEmpty)
              .take(8)
              .toList();
          generated = _renderCardOnCanvas(
            cacheKey: cacheKey,
            badge: badge,
            title: fileName,
            subtitle: '${badge.shortLabel} · ${formatFileSizeBytes(bytes.length)}',
            lines: lines,
            width: safeMax,
            height: (safeMax * 260 / 360).round(),
            originalBytes: bytes.length,
          );
        } else if (badge.category == 'pdf') {
          generated = _renderCardOnCanvas(
            cacheKey: cacheKey,
            badge: badge,
            title: fileName,
            subtitle: 'PDF 文档 · ${formatFileSizeBytes(bytes.length)}',
            lines: const <String>[
              '网页端轻量缩略图预览',
              '使用桌面端或备用链接可查看完整分页内容',
            ],
            width: safeMax,
            height: (safeMax * 260 / 360).round(),
            originalBytes: bytes.length,
          );
        }

        if (generated != null) {
          unawaited(_writeToBrowserCache(cacheKey, generated));
        }
        return generated;
      },
    );
  }

  @override
  Future<CachedThumbnail?> generateThumbnailForLocalPath(
    String localPath, {
    required String fileName,
    String? mimeType,
    int maxDimension = ThumbnailService.defaultMaxDimension,
  }) async =>
      null;

  Future<CachedThumbnail?> _downscaleImageOnCanvas({
    required Uint8List bytes,
    required String cacheKey,
    required String? mimeType,
    required int maxDimension,
    required int originalBytes,
  }) async {
    final effectiveMime = (mimeType != null && mimeType.startsWith('image/'))
        ? mimeType
        : 'image/png';
    final blobParts = <JSAny>[bytes.toJS].toJS;
    final blob = web.Blob(blobParts, web.BlobPropertyBag(type: effectiveMime));
    final objectUrl = web.URL.createObjectURL(blob);

    try {
      final img = await _loadHtmlImage(objectUrl);
      if (img == null) return null;

      final natW = img.naturalWidth.toDouble();
      final natH = img.naturalHeight.toDouble();
      if (natW <= 0 || natH <= 0) return null;

      final target = BaseThumbnailService.computeTargetSize(
        sourceWidth: natW,
        sourceHeight: natH,
        maxDimension: maxDimension,
      );

      final canvas = web.HTMLCanvasElement()
        ..width = target.width
        ..height = target.height;
      final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D?;
      if (ctx == null) return null;

      ctx.imageSmoothingEnabled = true;
      ctx.imageSmoothingQuality = 'high';
      ctx.drawImage(
        img,
        0,
        0,
        target.width.toDouble(),
        target.height.toDouble(),
      );

      final exported = _exportCanvasCompact(canvas);
      if (exported == null) return null;

      recordGeneration();
      return CachedThumbnail(
        bytes: exported.bytes,
        base64Data: exported.base64Data,
        mimeType: exported.mimeType,
        width: target.width.toDouble(),
        height: target.height.toDouble(),
        sourceKey: cacheKey,
        originalBytes: originalBytes,
      );
    } catch (_) {
      return null;
    } finally {
      try {
        web.URL.revokeObjectURL(objectUrl);
      } catch (_) {}
    }
  }

  Future<web.HTMLImageElement?> _loadHtmlImage(String src) {
    final completer = Completer<web.HTMLImageElement?>();
    final img = web.HTMLImageElement();
    late final JSFunction onLoad;
    late final JSFunction onError;

    void cleanup() {
      img.removeEventListener('load', onLoad);
      img.removeEventListener('error', onError);
    }

    onLoad = ((web.Event _) {
      cleanup();
      if (!completer.isCompleted) completer.complete(img);
    }).toJS;

    onError = ((web.Event _) {
      cleanup();
      if (!completer.isCompleted) completer.complete(null);
    }).toJS;

    img.addEventListener('load', onLoad);
    img.addEventListener('error', onError);
    img.src = src;
    return completer.future.timeout(
      const Duration(seconds: 12),
      onTimeout: () {
        cleanup();
        return null;
      },
    );
  }

  CachedThumbnail? _renderCardOnCanvas({
    required String cacheKey,
    required FileTypeBadgeInfo badge,
    required String title,
    required String subtitle,
    required List<String> lines,
    required int width,
    required int height,
    required int originalBytes,
  }) {
    try {
      final w = width.clamp(180, 480);
      final h = height.clamp(120, 480);
      final canvas = web.HTMLCanvasElement()
        ..width = w
        ..height = h;
      final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D?;
      if (ctx == null) return null;

      final hexAccent = _colorToCssHex(badge.colorValue);

      // 卡片背景
      ctx.fillStyle = '#FAFAFC'.toJS;
      ctx.fillRect(0, 0, w.toDouble(), h.toDouble());

      // 顶部色带
      ctx.fillStyle = hexAccent.toJS;
      ctx.fillRect(0, 0, w.toDouble(), 5);

      // 细边框
      ctx.strokeStyle = '#E4E7EC'.toJS;
      ctx.lineWidth = 1;
      ctx.strokeRect(0.5, 0.5, w - 1.0, h - 1.0);

      // 类型徽标底色
      ctx.fillStyle = _colorToCssRgba(badge.colorValue, 0.14).toJS;
      ctx.fillRect(14, 16, 48, 22);
      ctx.fillStyle = hexAccent.toJS;
      ctx.font = 'bold 11px sans-serif';
      ctx.fillText(_truncateText(badge.shortLabel, 6), 19, 31, 40);

      // 标题与副标题
      ctx.fillStyle = '#18181B'.toJS;
      ctx.font = '600 13px sans-serif';
      ctx.fillText(_truncateText(title, 34), 70, 28, (w - 84).toDouble());

      ctx.fillStyle = '#71717A'.toJS;
      ctx.font = '400 10px sans-serif';
      ctx.fillText(_truncateText(subtitle, 44), 70, 44, (w - 84).toDouble());

      // 分割线
      ctx.strokeStyle = '#E4E7EC'.toJS;
      ctx.beginPath();
      ctx.moveTo(14, 54);
      ctx.lineTo(w - 14.0, 54);
      ctx.stroke();

      // 正文行
      ctx.fillStyle = '#3F3F46'.toJS;
      ctx.font = '400 11px sans-serif';
      var y = 74.0;
      final displayLines = lines.isEmpty ? <String>[title] : lines;
      for (final line in displayLines) {
        if (y > h - 14) break;
        ctx.fillText(_truncateText(line, 48), 16, y, (w - 32).toDouble());
        y += 20.0;
      }

      final exported = _exportCanvasCompact(canvas);
      if (exported == null) return null;

      recordGeneration();
      return CachedThumbnail(
        bytes: exported.bytes,
        base64Data: exported.base64Data,
        mimeType: exported.mimeType,
        width: w.toDouble(),
        height: h.toDouble(),
        sourceKey: cacheKey,
        originalBytes: originalBytes,
      );
    } catch (_) {
      return null;
    }
  }

  ({Uint8List bytes, String base64Data, String mimeType})? _exportCanvasCompact(
    web.HTMLCanvasElement canvas,
  ) {
    try {
      var dataUrl = canvas.toDataURL('image/webp', 0.72.toJS);
      var mime = 'image/webp';
      if (!dataUrl.startsWith('data:image/webp;base64,')) {
        dataUrl = canvas.toDataURL('image/jpeg', 0.72.toJS);
        mime = 'image/jpeg';
      }
      final commaIdx = dataUrl.indexOf(',');
      if (commaIdx < 0 || commaIdx >= dataUrl.length - 1) return null;
      final header = dataUrl.substring(5, commaIdx);
      final semiIdx = header.indexOf(';');
      if (semiIdx > 0) {
        mime = header.substring(0, semiIdx);
      }
      final base64Part = dataUrl.substring(commaIdx + 1);
      final bytes = base64Decode(base64Part);
      if (bytes.isEmpty) return null;
      return (bytes: bytes, base64Data: base64Part, mimeType: mime);
    } catch (_) {
      return null;
    }
  }

  String _browserCacheRequestUrl(String cacheKey) {
    return '/__exmind_thumb__/${Uri.encodeComponent(cacheKey)}';
  }

  Future<CachedThumbnail?> _readFromBrowserCache(String cacheKey) async {
    try {
      final cache = await web.window.caches.open(_cacheStorageName).toDart;
      final matched =
          await cache.match(_browserCacheRequestUrl(cacheKey).toJS).toDart;
      if (matched == null) return null;
      final text = (await matched.text().toDart).toDart;
      if (text.isEmpty) return null;
      final decoded = jsonDecode(text);
      if (decoded is! Map<String, dynamic>) return null;
      final base64Data = (decoded['base64'] as String? ?? '').trim();
      if (base64Data.isEmpty) return null;
      final bytes = base64Decode(base64Data);
      if (bytes.isEmpty) return null;
      return CachedThumbnail(
        bytes: bytes,
        base64Data: base64Data,
        mimeType: (decoded['mime'] as String? ?? 'image/webp').trim(),
        width: (decoded['w'] as num?)?.toDouble() ?? 360.0,
        height: (decoded['h'] as num?)?.toDouble() ?? 240.0,
        sourceKey: cacheKey,
        originalBytes: (decoded['orig'] as num?)?.toInt(),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeToBrowserCache(
    String cacheKey,
    CachedThumbnail thumb,
  ) async {
    try {
      final cache = await web.window.caches.open(_cacheStorageName).toDart;
      final payload = jsonEncode(<String, dynamic>{
        'base64': thumb.base64Data,
        'mime': thumb.mimeType,
        'w': thumb.width,
        'h': thumb.height,
        if (thumb.originalBytes != null) 'orig': thumb.originalBytes,
      });
      final response = web.Response(payload.toJS);
      await cache
          .put(_browserCacheRequestUrl(cacheKey).toJS, response)
          .toDart;
      const maxEntries = 200;
      final keys = (await cache.keys().toDart).toDart;
      if (keys.length > maxEntries) {
        final excess = keys.length - maxEntries;
        for (var i = 0; i < excess; i++) {
          await cache.delete(keys[i]).toDart;
        }
      }
    } catch (_) {
      // 受限浏览器上下文（非 HTTPS 或隐私模式）静默降级
    }
  }

  static String _colorToCssHex(int argb) {
    final rgb = argb & 0xFFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0')}';
  }

  static String _colorToCssRgba(int argb, double alpha) {
    final r = (argb >> 16) & 0xFF;
    final g = (argb >> 8) & 0xFF;
    final b = argb & 0xFF;
    return 'rgba($r,$g,$b,$alpha)';
  }

  static String _truncateText(String input, int maxChars) {
    final clean = input.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (clean.length <= maxChars) return clean;
    return '${clean.substring(0, maxChars - 1)}…';
  }
}
