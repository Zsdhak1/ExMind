import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'local_image_provider_web.dart'
    if (dart.library.io) 'local_image_provider_io.dart' as impl;

/// 跨端本地文件图片提供器：桌面端返回 `FileImage`（配合 `ResizeImage` 限分辨率解码），网页端返回 null。
ImageProvider<Object>? createLocalFileImageProvider(
  String? localPath, {
  int? cacheWidth,
}) =>
    impl.createPlatformLocalImageProvider(localPath, cacheWidth: cacheWidth);

/// 非阻塞读取本地文件存在性缓存。
///
/// - 空路径、被安全策略拦截的 UNC/设备路径或 Web 端立即返回 `false`。
/// - 缓存命中时直接返回 `bool`（不触发磁盘 I/O）；过期条目会在后台异步刷新。
/// - 尚未探测过时返回 `null`。
bool? localFileExistsCached(String? localPath) =>
    impl.platformLocalFileExistsCached(localPath);

/// 获取按路径隔离的存在性监听器，供组件在 `build()` 中无阻塞读取并在状态变更时局部重建。
///
/// 当缓存缺失或过期时会自动触发去重的异步探测；空路径、危险路径或 Web 端返回常驻 `false` 的监听器。
ValueListenable<bool?> watchLocalFileExists(String? localPath) =>
    impl.platformWatchLocalFileExists(localPath);

/// 异步探测本地文件是否存在，按规范化路径去重并发探测并写入有界 LRU 缓存。
Future<bool> localFileExistsAsync(
  String? localPath, {
  bool forceRefresh = false,
}) =>
    impl.platformLocalFileExistsAsync(localPath, forceRefresh: forceRefresh);

/// 失效单个路径的存在性缓存；若当前有挂载组件监听该路径，会立即触发异步重探。
void invalidateLocalFileExists(String? localPath) =>
    impl.platformInvalidateLocalFileExists(localPath);

/// 失效全部路径的存在性缓存（如应用恢复前台焦点或整库恢复后）；已挂载监听器会自动异步重探。
void invalidateAllLocalFileExists() =>
    impl.platformInvalidateAllLocalFileExists();

@visibleForTesting
void resetLocalFileExistsCacheForTesting({
  Future<bool> Function(String path)? probeOverride,
  DateTime Function()? clockOverride,
  Duration? ttl,
  int? maxEntries,
}) =>
    impl.platformResetLocalFileExistsCacheForTesting(
      probeOverride: probeOverride,
      clockOverride: clockOverride,
      ttl: ttl,
      maxEntries: maxEntries,
    );
