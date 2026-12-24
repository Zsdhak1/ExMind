import 'dart:io';

import 'package:flutter/widgets.dart';

ImageProvider<Object>? createPlatformLocalImageProvider(
  String? localPath, {
  int? cacheWidth,
}) {
  final path = localPath?.trim() ?? '';
  if (path.isEmpty) return null;
  final base = FileImage(File(path));
  if (cacheWidth != null && cacheWidth > 0) {
    return ResizeImage(base, width: cacheWidth, allowUpscaling: false);
  }
  return base;
}

bool platformLocalFileExistsSync(String? localPath) {
  final path = localPath?.trim() ?? '';
  if (path.isEmpty) return false;
  try {
    return File(path).existsSync();
  } catch (_) {
    return false;
  }
}
