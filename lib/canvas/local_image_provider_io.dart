import 'dart:io';

import 'package:flutter/widgets.dart';

import '../services/file_path_security.dart';

ImageProvider<Object>? createPlatformLocalImageProvider(
  String? localPath, {
  int? cacheWidth,
}) {
  final path = localPath?.trim() ?? '';
  if (path.isEmpty || FilePathSecurity.isBlockedUncOrDevicePath(path)) {
    return null;
  }
  final base = FileImage(File(path));
  if (cacheWidth != null && cacheWidth > 0) {
    return ResizeImage(base, width: cacheWidth, allowUpscaling: false);
  }
  return base;
}

bool platformLocalFileExistsSync(String? localPath) {
  final path = localPath?.trim() ?? '';
  if (path.isEmpty || FilePathSecurity.isBlockedUncOrDevicePath(path)) {
    return false;
  }
  try {
    return File(path).existsSync();
  } catch (_) {
    return false;
  }
}
