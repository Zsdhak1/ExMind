import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'file_path_security.dart';
import 'media_preview_service.dart';
import 'thumbnail_service.dart';

ThumbnailService createPlatformThumbnailService() => IoThumbnailService();

/// 桌面端（Windows / IO）紧凑缩略图管线实现：
/// - 图片通过 `ui.instantiateImageCodec` 限尺寸解码并输出紧凑 PNG/JPEG；
/// - 文档/PPTX/PDF 复用 `MediaPreviewService` 首屏渲染结果或纯 Dart 轻量卡片绘制；
/// - 完整兼容无头 `flutter test` 环境，且对 > 40 MB 文件实施安全保护。
class IoThumbnailService extends BaseThumbnailService {
  IoThumbnailService() : super(maxCacheEntries: 64, maxConcurrency: 2);

  static const int _compactPngThresholdBytes = 48 * 1024;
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
      compute: () => _generateImageInternal(
        bytes: bytes,
        cacheKey: cacheKey,
        mimeType: mimeType,
        maxDimension: safeMax,
        originalBytes: bytes.length,
      ),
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
        final lower = fileName.trim().toLowerCase();
        if (badge.category == 'ppt' && lower.endsWith('.pptx')) {
          final parsed = parsePptxBytesFallback(bytes, page: 1);
          if (parsed.imageBytes != null && parsed.imageBytes!.isNotEmpty) {
            return _generateImageInternal(
              bytes: parsed.imageBytes!,
              cacheKey: cacheKey,
              mimeType: 'image/jpeg',
              maxDimension: safeMax,
              originalBytes: bytes.length,
            );
          }
          return _renderDocumentCardThumbnail(
            cacheKey: cacheKey,
            badge: badge,
            title: parsed.slideTitle ?? fileName,
            subtitle: '$fileName · ${parsed.pageCount} 页',
            lines: parsed.slideBullets.take(5).toList(),
            width: safeMax,
            height: (safeMax * 2 / 3).round(),
            originalBytes: bytes.length,
          );
        }

        if (badge.category == 'doc' && lower.endsWith('.docx')) {
          final parsed = parseDocxBytesFallback(bytes);
          final lines = LineSplitter.split(parsed.textContent ?? '')
              .map((l) => l.trim())
              .where((l) => l.isNotEmpty)
              .take(7)
              .toList();
          return _renderDocumentCardThumbnail(
            cacheKey: cacheKey,
            badge: badge,
            title: fileName,
            subtitle: 'DOCX 文档摘要',
            lines: lines,
            width: safeMax,
            height: (safeMax * 260 / 360).round(),
            originalBytes: bytes.length,
          );
        }

        if (badge.category == 'text') {
          final slice = bytes.length > _maxTextReadBytes
              ? bytes.sublist(0, _maxTextReadBytes)
              : bytes;
          final text = utf8.decode(slice, allowMalformed: true);
          final lines = LineSplitter.split(text)
              .map((l) => l.trimRight())
              .where((l) => l.trim().isNotEmpty)
              .take(8)
              .toList();
          return _renderDocumentCardThumbnail(
            cacheKey: cacheKey,
            badge: badge,
            title: fileName,
            subtitle: '${badge.shortLabel} · ${formatFileSizeBytes(bytes.length)}',
            lines: lines,
            width: safeMax,
            height: (safeMax * 260 / 360).round(),
            originalBytes: bytes.length,
          );
        }

        if (badge.category == 'pdf') {
          return _renderDocumentCardThumbnail(
            cacheKey: cacheKey,
            badge: badge,
            title: fileName,
            subtitle: 'PDF 文档 · ${formatFileSizeBytes(bytes.length)}',
            lines: const <String>['文档缩略图预览', '打开节点可查看完整页面'],
            width: safeMax,
            height: (safeMax * 260 / 360).round(),
            originalBytes: bytes.length,
          );
        }

        return null;
      },
    );
  }

  @override
  Future<CachedThumbnail?> generateThumbnailForLocalPath(
    String localPath, {
    required String fileName,
    String? mimeType,
    int maxDimension = ThumbnailService.defaultMaxDimension,
  }) async {
    final trimmed = localPath.trim();
    if (trimmed.isEmpty) return null;
    if (!FilePathSecurity.validateLocalPathForRead(trimmed).isAllowed) {
      return null;
    }
    try {
      final file = File(trimmed);
      if (!await file.exists()) return null;
      final stat = await file.stat();
      if (stat.size <= 0 || stat.size > ThumbnailService.maxSourceBytes) {
        return null;
      }

      final safeMax = maxDimension.clamp(64, 1024);
      final sourceKey =
          'local|$trimmed|${stat.modified.millisecondsSinceEpoch}|${stat.size}';
      final cacheKey = normalizeCacheKey(sourceKey, safeMax);
      final badge = describeFileType(fileName, mimeType);

      if (badge.category == 'image') {
        return await runDeduplicated(
          cacheKey: cacheKey,
          compute: () async {
            final bytes = await file.readAsBytes();
            if (bytes.isEmpty ||
                bytes.length > ThumbnailService.maxSourceBytes) {
              return null;
            }
            return _generateImageInternal(
              bytes: bytes,
              cacheKey: cacheKey,
              mimeType: mimeType,
              maxDimension: safeMax,
              originalBytes: bytes.length,
            );
          },
        );
      }

      return await runDeduplicated(
        cacheKey: cacheKey,
        compute: () async {
          final preview = await MediaPreviewService.instance.loadFilePreview(
            localPath: trimmed,
            fileName: fileName,
            mimeType: mimeType,
            page: 1,
            targetWidth: safeMax,
          );

          if ((preview.status == FilePreviewStatus.readyImage ||
                  preview.status == FilePreviewStatus.readySlideOutline) &&
              preview.imageBytes != null &&
              preview.imageBytes!.isNotEmpty) {
            return _generateImageInternal(
              bytes: preview.imageBytes!,
              cacheKey: cacheKey,
              mimeType: 'image/png',
              maxDimension: safeMax,
              originalBytes: stat.size,
            );
          }

          if (preview.status == FilePreviewStatus.readySlideOutline) {
            return _renderDocumentCardThumbnail(
              cacheKey: cacheKey,
              badge: badge,
              title: preview.slideTitle ?? fileName,
              subtitle: '$fileName · ${preview.pageCount} 页',
              lines: preview.slideBullets.take(5).toList(),
              width: safeMax,
              height: (safeMax * 2 / 3).round(),
              originalBytes: stat.size,
            );
          }

          if (preview.status == FilePreviewStatus.readyText) {
            final lines = LineSplitter.split(preview.textContent ?? '')
                .map((l) => l.trimRight())
                .where((l) => l.trim().isNotEmpty)
                .take(8)
                .toList();
            return _renderDocumentCardThumbnail(
              cacheKey: cacheKey,
              badge: badge,
              title: fileName,
              subtitle: '${badge.shortLabel} · ${formatFileSizeBytes(stat.size)}',
              lines: lines,
              width: safeMax,
              height: (safeMax * 260 / 360).round(),
              originalBytes: stat.size,
            );
          }

          return null;
        },
      );
    } catch (_) {
      return null;
    }
  }

  Future<CachedThumbnail?> _generateImageInternal({
    required Uint8List bytes,
    required String cacheKey,
    required String? mimeType,
    required int maxDimension,
    required int originalBytes,
  }) async {
    final probed = probeImageHeaderBytes(bytes);
    int? decodeTargetW;
    int? decodeTargetH;
    if (probed != null) {
      final target = BaseThumbnailService.computeTargetSize(
        sourceWidth: probed.width,
        sourceHeight: probed.height,
        maxDimension: maxDimension,
      );
      decodeTargetW = target.width;
      decodeTargetH = target.height;
    }

    ui.Codec? codec;
    ui.Image? image;
    try {
      codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: decodeTargetW,
        targetHeight: decodeTargetH,
      );
      final frame = await codec.getNextFrame();
      image = frame.image;

      // 若头部未探测到尺寸但解码后超过上限，则离屏等比缩放
      final maxSide = image.width >= image.height ? image.width : image.height;
      if (maxSide > maxDimension) {
        final scaledTarget = BaseThumbnailService.computeTargetSize(
          sourceWidth: image.width.toDouble(),
          sourceHeight: image.height.toDouble(),
          maxDimension: maxDimension,
        );
        final resized = await _resizeUiImage(
          image,
          scaledTarget.width,
          scaledTarget.height,
        );
        image.dispose();
        image = resized;
      }

      var outW = image.width.toDouble();
      var outH = image.height.toDouble();
      final pngData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (pngData == null) return null;
      var outBytes = pngData.buffer.asUint8List();
      var outMime = 'image/png';

      // 若原图本身尺寸已合格且体积比重新编码的 PNG 更小，直接复用原图字节避免体积膨胀
      final originalFits = probed != null &&
          probed.width <= maxDimension &&
          probed.height <= maxDimension &&
          bytes.length <= _compactPngThresholdBytes;
      if (originalFits && bytes.length < outBytes.length) {
        outBytes = bytes;
        outMime = (mimeType != null && mimeType.startsWith('image/'))
            ? mimeType
            : 'image/png';
      } else if (outBytes.length > _compactPngThresholdBytes ||
          outBytes.length > bytes.length) {
        // 大体积写真图在 Windows 桌面端优先压缩为 JPEG q=72；测试/其他环境降档二次缩放确保紧凑
        final jpeg = await _tryCompressPngToJpegWindows(outBytes, quality: 72);
        if (jpeg != null && jpeg.length < outBytes.length) {
          outBytes = jpeg;
          outMime = 'image/jpeg';
        } else if (outBytes.length > _compactPngThresholdBytes &&
            maxDimension > 220) {
          final smaller = BaseThumbnailService.computeTargetSize(
            sourceWidth: outW,
            sourceHeight: outH,
            maxDimension: 220,
          );
          final smallerImg =
              await _resizeUiImage(image, smaller.width, smaller.height);
          try {
            final smallerData =
                await smallerImg.toByteData(format: ui.ImageByteFormat.png);
            final smallerBytes = smallerData?.buffer.asUint8List();
            if (smallerBytes != null && smallerBytes.length < outBytes.length) {
              outBytes = smallerBytes;
              outW = smallerImg.width.toDouble();
              outH = smallerImg.height.toDouble();
              outMime = 'image/png';
            }
          } finally {
            smallerImg.dispose();
          }
        }
      }

      recordGeneration();
      return CachedThumbnail(
        bytes: outBytes,
        base64Data: base64Encode(outBytes),
        mimeType: outMime,
        width: outW,
        height: outH,
        sourceKey: cacheKey,
        originalBytes: originalBytes,
      );
    } catch (_) {
      return null;
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }

  Future<ui.Image> _resizeUiImage(
    ui.Image source,
    int targetWidth,
    int targetHeight,
  ) async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final srcRect = ui.Rect.fromLTWH(
      0,
      0,
      source.width.toDouble(),
      source.height.toDouble(),
    );
    final dstRect = ui.Rect.fromLTWH(
      0,
      0,
      targetWidth.toDouble(),
      targetHeight.toDouble(),
    );
    final paint = ui.Paint()..filterQuality = ui.FilterQuality.medium;
    canvas.drawImageRect(source, srcRect, dstRect, paint);
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(targetWidth, targetHeight);
    } finally {
      picture.dispose();
    }
  }

  Future<Uint8List?> _tryCompressPngToJpegWindows(
    Uint8List pngBytes, {
    int quality = 72,
  }) async {
    // 无头单元测试跳过外部进程调用，确保测试毫秒级且零环境依赖
    if (!Platform.isWindows || Platform.environment.containsKey('FLUTTER_TEST')) {
      return null;
    }
    Directory? tempDir;
    try {
      tempDir = await Directory.systemTemp.createTemp('exmind_thumb_');
      final inFile = File('${tempDir.path}${Platform.pathSeparator}in.png');
      final outFile = File('${tempDir.path}${Platform.pathSeparator}out.jpg');
      await inFile.writeAsBytes(pngBytes, flush: false);
      const script = r'''
Add-Type -AssemblyName System.Drawing
$img = [System.Drawing.Image]::FromFile($env:EXMIND_IMG_IN)
try {
  $codec = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' } | Select-Object -First 1
  $encParams = New-Object System.Drawing.Imaging.EncoderParameters(1)
  $encParams.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter([System.Drawing.Imaging.Encoder]::Quality, [long]$env:EXMIND_IMG_QUALITY)
  $img.Save($env:EXMIND_IMG_OUT, $codec, $encParams)
} finally {
  $img.Dispose()
}
''';
      final res = await Process.run(
        'powershell',
        const <String>['-NoProfile', '-NonInteractive', '-Command', script],
        environment: <String, String>{
          'EXMIND_IMG_IN': inFile.path,
          'EXMIND_IMG_OUT': outFile.path,
          'EXMIND_IMG_QUALITY': '$quality',
        },
      ).timeout(const Duration(seconds: 4));
      if (res.exitCode == 0 && await outFile.exists()) {
        final jpg = await outFile.readAsBytes();
        if (jpg.isNotEmpty) return jpg;
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      if (tempDir != null) {
        try {
          await tempDir.delete(recursive: true);
        } catch (_) {}
      }
    }
  }

  Future<CachedThumbnail?> _renderDocumentCardThumbnail({
    required String cacheKey,
    required FileTypeBadgeInfo badge,
    required String title,
    required String subtitle,
    required List<String> lines,
    required int width,
    required int height,
    required int originalBytes,
  }) async {
    ui.Image? image;
    try {
      final w = width.clamp(180, 480);
      final h = height.clamp(120, 480);
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      final accent = ui.Color(badge.colorValue);

      // 卡片底色与细边框
      final cardRect = ui.RRect.fromRectAndRadius(
        ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
        const ui.Radius.circular(10),
      );
      canvas.drawRRect(
        cardRect,
        ui.Paint()..color = const ui.Color(0xFFFAFAFC),
      );
      canvas.drawRRect(
        ui.RRect.fromRectAndRadius(
          ui.Rect.fromLTWH(0.5, 0.5, w - 1.0, h - 1.0),
          const ui.Radius.circular(10),
        ),
        ui.Paint()
          ..color = const ui.Color(0xFFE4E7EC)
          ..style = ui.PaintingStyle.stroke
          ..strokeWidth = 1.0,
      );

      // 顶部语义色带
      canvas.drawRRect(
        ui.RRect.fromRectAndCorners(
          ui.Rect.fromLTWH(0, 0, w.toDouble(), 5),
          topLeft: const ui.Radius.circular(10),
          topRight: const ui.Radius.circular(10),
        ),
        ui.Paint()..color = accent,
      );

      // 类型徽标
      final badgeRect = ui.RRect.fromRectAndRadius(
        const ui.Rect.fromLTWH(14, 16, 48, 22),
        const ui.Radius.circular(5),
      );
      canvas.drawRRect(
        badgeRect,
        ui.Paint()..color = accent.withValues(alpha: 0.14),
      );
      _paintText(
        canvas,
        text: badge.shortLabel,
        offset: const ui.Offset(18, 20),
        maxWidth: 40,
        fontSize: 10.5,
        fontWeight: ui.FontWeight.w700,
        color: accent,
      );

      // 标题与副标题
      _paintText(
        canvas,
        text: title,
        offset: const ui.Offset(70, 15),
        maxWidth: (w - 84).toDouble(),
        fontSize: 12.5,
        fontWeight: ui.FontWeight.w600,
        color: const ui.Color(0xFF18181B),
        maxLines: 1,
      );
      _paintText(
        canvas,
        text: subtitle,
        offset: const ui.Offset(70, 32),
        maxWidth: (w - 84).toDouble(),
        fontSize: 9.5,
        fontWeight: ui.FontWeight.w400,
        color: const ui.Color(0xFF71717A),
        maxLines: 1,
      );

      // 分割线
      canvas.drawLine(
        const ui.Offset(14, 52),
        ui.Offset(w - 14.0, 52),
        ui.Paint()
          ..color = const ui.Color(0xFFE4E7EC)
          ..strokeWidth = 1,
      );

      // 内容摘要行
      var y = 62.0;
      final contentLines = lines.isEmpty ? <String>[title] : lines;
      for (final line in contentLines) {
        if (y > h - 18) break;
        _paintText(
          canvas,
          text: line,
          offset: ui.Offset(16, y),
          maxWidth: (w - 32).toDouble(),
          fontSize: 10.5,
          fontWeight: ui.FontWeight.w400,
          color: const ui.Color(0xFF3F3F46),
          maxLines: 1,
        );
        y += 18.0;
      }

      final picture = recorder.endRecording();
      try {
        image = await picture.toImage(w, h);
      } finally {
        picture.dispose();
      }
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final png = data?.buffer.asUint8List();
      if (png == null || png.isEmpty) return null;

      recordGeneration();
      return CachedThumbnail(
        bytes: png,
        base64Data: base64Encode(png),
        mimeType: 'image/png',
        width: w.toDouble(),
        height: h.toDouble(),
        sourceKey: cacheKey,
        originalBytes: originalBytes,
      );
    } catch (_) {
      return null;
    } finally {
      image?.dispose();
    }
  }

  void _paintText(
    ui.Canvas canvas, {
    required String text,
    required ui.Offset offset,
    required double maxWidth,
    required double fontSize,
    required ui.FontWeight fontWeight,
    required ui.Color color,
    int maxLines = 1,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: fontWeight,
          color: color,
        ),
      ),
      textDirection: ui.TextDirection.ltr,
      maxLines: maxLines,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth > 0 ? maxWidth : 100);
    painter.paint(canvas, offset);
  }
}
