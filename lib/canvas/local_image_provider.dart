import 'package:flutter/widgets.dart';

import 'local_image_provider_web.dart'
    if (dart.library.io) 'local_image_provider_io.dart' as impl;

/// 跨端本地文件图片提供器：桌面端返回 `FileImage`（配合 `ResizeImage` 限分辨率解码），网页端返回 null。
ImageProvider<Object>? createLocalFileImageProvider(
  String? localPath, {
  int? cacheWidth,
}) =>
    impl.createPlatformLocalImageProvider(localPath, cacheWidth: cacheWidth);

bool localFileExistsSync(String? localPath) =>
    impl.platformLocalFileExistsSync(localPath);
