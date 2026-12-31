import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

class _WebConstantBoolListenable implements ValueListenable<bool?> {
  const _WebConstantBoolListenable(this.value);

  @override
  final bool? value;

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}

const ValueListenable<bool?> _kWebFalseListenable =
    _WebConstantBoolListenable(false);

ImageProvider<Object>? createPlatformLocalImageProvider(
  String? localPath, {
  int? cacheWidth,
}) =>
    null;

bool? platformLocalFileExistsCached(String? localPath) => false;

ValueListenable<bool?> platformWatchLocalFileExists(String? localPath) =>
    _kWebFalseListenable;

Future<bool> platformLocalFileExistsAsync(
  String? localPath, {
  bool forceRefresh = false,
}) =>
    Future<bool>.value(false);

void platformInvalidateLocalFileExists(String? localPath) {}

void platformInvalidateAllLocalFileExists() {}

void platformResetLocalFileExistsCacheForTesting({
  Future<bool> Function(String path)? probeOverride,
  DateTime Function()? clockOverride,
  Duration? ttl,
  int? maxEntries,
}) {}
