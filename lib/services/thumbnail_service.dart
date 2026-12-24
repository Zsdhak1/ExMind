import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/painting.dart';

import '../models/node_payload.dart';
import 'media_preview_service.dart';
import 'thumbnail_service_web.dart'
    if (dart.library.io) 'thumbnail_service_io.dart' as impl;

/// 紧凑缩略图缓存条目（内存 LRU 与载荷持久化共用）。
class CachedThumbnail {
  CachedThumbnail({
    required this.bytes,
    required this.base64Data,
    required this.mimeType,
    required this.width,
    required this.height,
    required this.sourceKey,
    this.originalBytes,
  });

  final Uint8List bytes;
  final String base64Data;
  final String mimeType;
  final double width;
  final double height;
  final String sourceKey;
  final int? originalBytes;

  MemoryImage? _memoryImage;

  /// 懒加载且复用的 Flutter `MemoryImage`，避免重复创建触发重复解码。
  MemoryImage get memoryImage => _memoryImage ??= MemoryImage(bytes);

  /// 语义别名，便于与 `Image` 组件直接对接。
  MemoryImage get imageProvider => memoryImage;

  /// 原始文件字节大小别名。
  int? get originalSizeBytes => originalBytes;

  /// 缩略图安全宽高比（宽 / 高）。
  double get aspectRatio {
    if (width > 0 && height > 0) {
      return (width / height).clamp(0.4, 2.8);
    }
    return 1.5;
  }
}

/// 跨端紧凑缩略图管线服务：
/// - 统一长边上限（默认 360 px），大幅压缩大体积图片与文档预览体积；
/// - 三层缓存：同步内存 LRU + 并发去重（in-flight dedup）+ Web Cache API / 载荷内嵌复用；
/// - 异步并发限流（`AsyncPermitPool(2)`）与大文件保护（> 40 MB 安全跳过）。
abstract class ThumbnailService {
  static const int defaultMaxDimension = 360;
  static const int maxSourceBytes = 40 * 1024 * 1024;

  static ThumbnailService? _shared;
  static ThumbnailService get instance =>
      _shared ??= impl.createPlatformThumbnailService();

  int get cacheHits;
  int get generationCount;

  /// 同步从节点载荷解析内嵌缩略图并写入内存 LRU；后续访问零解码直出。
  CachedThumbnail? resolveFromPayloadSync(NodePayload? payload);

  /// 同步查询内存 LRU 缓存（命中时累加 `cacheHits`）。
  CachedThumbnail? getCachedSync(String sourceKey);

  /// 从图片原始字节异步生成紧凑缩略图（带缓存与并发去重）。
  Future<CachedThumbnail?> generateImageThumbnailFromBytes(
    Uint8List bytes, {
    required String sourceKey,
    String? mimeType,
    int maxDimension = defaultMaxDimension,
  });

  /// 从可预览文件字节（图片 / PPTX / DOCX / 文本 / PDF）异步生成紧凑缩略图。
  Future<CachedThumbnail?> generateFileThumbnailFromBytes(
    Uint8List bytes, {
    required String fileName,
    required String sourceKey,
    String? mimeType,
    int maxDimension = defaultMaxDimension,
  });

  /// 从本地磁盘路径生成紧凑缩略图（桌面端可用；Web 端返回 null）。
  Future<CachedThumbnail?> generateThumbnailForLocalPath(
    String localPath, {
    required String fileName,
    String? mimeType,
    int maxDimension = defaultMaxDimension,
  });

  /// 清空内存缓存并重置统计计数。
  void clearCache();
}

/// 共享的缩略图缓存、并发限流与统计基类（IO 与 Web 子类共同复用）。
abstract class BaseThumbnailService implements ThumbnailService {
  BaseThumbnailService({int maxCacheEntries = 64, int maxConcurrency = 2})
      : _memoryCache =
            BoundedLruCache<String, CachedThumbnail>(maxEntries: maxCacheEntries),
        permitPool = AsyncPermitPool(maxConcurrency);

  final BoundedLruCache<String, CachedThumbnail> _memoryCache;
  final Map<String, Future<CachedThumbnail?>> _inflight =
      <String, Future<CachedThumbnail?>>{};
  final AsyncPermitPool permitPool;

  int _cacheHits = 0;
  int _generationCount = 0;

  @override
  int get cacheHits => _cacheHits;

  @override
  int get generationCount => _generationCount;

  @override
  CachedThumbnail? getCachedSync(String sourceKey) {
    final trimmed = sourceKey.trim();
    if (trimmed.isEmpty) return null;
    final hit = _memoryCache.get(trimmed);
    if (hit != null) {
      _cacheHits++;
    }
    return hit;
  }

  @override
  CachedThumbnail? resolveFromPayloadSync(NodePayload? payload) {
    if (payload == null || !payload.hasThumbnail) return null;
    final raw = payload.thumbnailBase64!.trim();
    if (raw.isEmpty) return null;

    final explicitKey = payload.thumbnailSourceKey?.trim();
    final key = (explicitKey != null && explicitKey.isNotEmpty)
        ? explicitKey
        : 'payload_${fnv1aHex(raw)}';

    final cached = _memoryCache.get(key);
    if (cached != null) {
      _cacheHits++;
      return cached;
    }

    try {
      var pureBase64 = raw;
      var parsedMime = payload.thumbnailMime?.trim();
      final commaIdx = raw.indexOf(',');
      if (raw.startsWith('data:') && commaIdx > 5) {
        final header = raw.substring(5, commaIdx);
        final semiIdx = header.indexOf(';');
        if (parsedMime == null || parsedMime.isEmpty) {
          parsedMime = semiIdx > 0 ? header.substring(0, semiIdx) : header;
        }
        pureBase64 = raw.substring(commaIdx + 1).trim();
      }
      final bytes = base64Decode(pureBase64);
      if (bytes.isEmpty) return null;

      final probed = probeImageHeaderBytes(bytes);
      final w = (payload.thumbnailWidth != null && payload.thumbnailWidth! > 0)
          ? payload.thumbnailWidth!
          : (probed?.width ?? ThumbnailService.defaultMaxDimension.toDouble());
      final h = (payload.thumbnailHeight != null && payload.thumbnailHeight! > 0)
          ? payload.thumbnailHeight!
          : (probed?.height ?? 240.0);

      final thumb = CachedThumbnail(
        bytes: bytes,
        base64Data: pureBase64,
        mimeType: (parsedMime != null && parsedMime.isNotEmpty)
            ? parsedMime
            : 'image/png',
        width: w,
        height: h,
        sourceKey: key,
        originalBytes: payload.fileSizeBytes,
      );
      _memoryCache.put(key, thumb);
      return thumb;
    } catch (_) {
      return null;
    }
  }

  /// 构造标准化缓存键（默认 360px 保持与 `sourceKey` 完全一致，便于同步直查）。
  String normalizeCacheKey(String sourceKey, int maxDimension) {
    final trimmed = sourceKey.trim();
    if (maxDimension == ThumbnailService.defaultMaxDimension) {
      return trimmed;
    }
    return '$trimmed|d$maxDimension';
  }

  /// 写入内存 LRU 缓存。
  void putMemoryCache(String cacheKey, CachedThumbnail thumbnail) {
    _memoryCache.put(cacheKey, thumbnail);
  }

  /// 标记一次外部持久化缓存（如 Web Cache API）命中。
  void recordExternalCacheHit() {
    _cacheHits++;
  }

  /// 标记一次真实缩略图生成完成。
  void recordGeneration() {
    _generationCount++;
  }

  /// 统一的「内存缓存 → 并发去重 → 信号量限流生成 → 写回缓存」调度器。
  Future<CachedThumbnail?> runDeduplicated({
    required String cacheKey,
    required Future<CachedThumbnail?> Function() compute,
  }) async {
    if (cacheKey.isEmpty) return null;
    final memHit = _memoryCache.get(cacheKey);
    if (memHit != null) {
      _cacheHits++;
      return memHit;
    }

    final existing = _inflight[cacheKey];
    if (existing != null) {
      return existing;
    }

    final future = _executeWithPool(cacheKey, compute);
    _inflight[cacheKey] = future;
    try {
      return await future;
    } finally {
      if (identical(_inflight[cacheKey], future)) {
        _inflight.remove(cacheKey);
      }
    }
  }

  Future<CachedThumbnail?> _executeWithPool(
    String cacheKey,
    Future<CachedThumbnail?> Function() compute,
  ) {
    return permitPool.run(() async {
      final secondCheck = _memoryCache.get(cacheKey);
      if (secondCheck != null) {
        _cacheHits++;
        return secondCheck;
      }
      try {
        final result = await compute();
        if (result != null) {
          _memoryCache.put(cacheKey, result);
        }
        return result;
      } catch (_) {
        return null;
      }
    });
  }

  @override
  void clearCache() {
    _memoryCache.clear();
    _cacheHits = 0;
    _generationCount = 0;
  }

  /// 按比例计算不超过 `maxDimension` 的目标整数尺寸（不放大原图）。
  static ({int width, int height}) computeTargetSize({
    required double sourceWidth,
    required double sourceHeight,
    required int maxDimension,
  }) {
    final safeMax = maxDimension.clamp(64, 1024);
    if (sourceWidth <= 0 || sourceHeight <= 0) {
      return (width: safeMax, height: (safeMax * 2 / 3).round());
    }
    final longest = sourceWidth >= sourceHeight ? sourceWidth : sourceHeight;
    if (longest <= safeMax) {
      return (
        width: sourceWidth.round().clamp(1, safeMax),
        height: sourceHeight.round().clamp(1, safeMax),
      );
    }
    final scale = safeMax / longest;
    return (
      width: (sourceWidth * scale).round().clamp(1, safeMax),
      height: (sourceHeight * scale).round().clamp(1, safeMax),
    );
  }

  /// 轻量 32-bit FNV-1a 哈希（用于无显式 key 时对 base64 生成稳定摘要）。
  static String fnv1aHex(String input) {
    var hash = 0x811c9dc5;
    final len = input.length;
    // 长串采样首尾与中段以保证同步路径 O(1) 极速完成
    if (len <= 512) {
      for (var i = 0; i < len; i++) {
        hash ^= input.codeUnitAt(i);
        hash = (hash * 0x01000193) & 0xFFFFFFFF;
      }
    } else {
      hash ^= len;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
      for (var i = 0; i < 128; i++) {
        hash ^= input.codeUnitAt(i);
        hash = (hash * 0x01000193) & 0xFFFFFFFF;
      }
      final mid = len >> 1;
      for (var i = mid - 64; i < mid + 64; i++) {
        hash ^= input.codeUnitAt(i);
        hash = (hash * 0x01000193) & 0xFFFFFFFF;
      }
      for (var i = len - 128; i < len; i++) {
        hash ^= input.codeUnitAt(i);
        hash = (hash * 0x01000193) & 0xFFFFFFFF;
      }
    }
    return '${hash.toRadixString(16).padLeft(8, '0')}_$len';
  }
}
