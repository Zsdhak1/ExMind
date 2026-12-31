import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/foundation.dart';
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

class _ConstantBoolListenable implements ValueListenable<bool?> {
  const _ConstantBoolListenable(this.value);

  @override
  final bool? value;

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}

const ValueListenable<bool?> _kFalseListenable = _ConstantBoolListenable(false);

class _FileExistsCacheEntry {
  const _FileExistsCacheEntry({
    required this.exists,
    required this.checkedAtMs,
  });

  final bool exists;
  final int checkedAtMs;
}

class _PathExistenceListenable extends ValueNotifier<bool?> {
  _PathExistenceListenable({
    required this.path,
    required this._owner,
    required bool? initialValue,
  }) : super(initialValue);

  final String path;
  final _LocalFileExistenceCache _owner;

  bool get isAttached => hasListeners;

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) {
      _owner._detachNotifier(path, this);
    }
  }
}

class _LocalFileExistenceCache {
  static const int defaultMaxEntries = 2000;
  static const Duration defaultTtl = Duration(seconds: 30);

  final LinkedHashMap<String, _FileExistsCacheEntry> _entries =
      LinkedHashMap<String, _FileExistsCacheEntry>();
  final Map<String, Future<bool>> _inFlight = <String, Future<bool>>{};
  final Map<String, _PathExistenceListenable> _notifiers =
      <String, _PathExistenceListenable>{};
  final Map<String, int> _pathGenerations = <String, int>{};

  int _globalGeneration = 0;
  int _maxEntries = defaultMaxEntries;
  int _ttlMs = defaultTtl.inMilliseconds;
  final Stopwatch _stopwatch = Stopwatch()..start();
  int _cachedNowMs = 0;
  bool _nowMsValid = false;
  DateTime Function()? _clockOverride;
  Future<bool> Function(String path) _probe = _defaultProbe;

  static Future<bool> _defaultProbe(String path) async {
    try {
      return await File(path).exists();
    } catch (_) {
      return false;
    }
  }

  String? _normalizeSafePath(String? rawPath) {
    if (rawPath == null || rawPath.isEmpty) {
      return null;
    }
    final len = rawPath.length;
    final needsTrim =
        rawPath.codeUnitAt(0) <= 0x20 || rawPath.codeUnitAt(len - 1) <= 0x20;
    final path = needsTrim ? rawPath.trim() : rawPath;
    if (path.isEmpty || FilePathSecurity.isBlockedUncOrDevicePath(path)) {
      return null;
    }
    return path;
  }

  int _refreshNowMs() {
    _cachedNowMs = _stopwatch.elapsedMilliseconds;
    _nowMsValid = true;
    scheduleMicrotask(_invalidateNowMs);
    return _cachedNowMs;
  }

  int _nowMs() {
    final override = _clockOverride;
    if (override != null) {
      return override().millisecondsSinceEpoch;
    }
    return _nowMsValid ? _cachedNowMs : _refreshNowMs();
  }

  void _invalidateNowMs() {
    _nowMsValid = false;
  }

  int _generationFor(String path) =>
      _globalGeneration + (_pathGenerations[path] ?? 0);

  bool _isFresh(_FileExistsCacheEntry entry, int nowMs) =>
      (nowMs - entry.checkedAtMs) < _ttlMs;

  _FileExistsCacheEntry? _readEntry(String path) {
    final entry = _entries[path];
    if (entry != null && _entries.length >= _maxEntries) {
      _entries.remove(path);
      _entries[path] = entry;
    }
    return entry;
  }

  void _putEntry(String path, bool exists, int checkedAtMs) {
    _entries.remove(path);
    _entries[path] = _FileExistsCacheEntry(
      exists: exists,
      checkedAtMs: checkedAtMs,
    );
    while (_entries.length > _maxEntries) {
      final oldestKey = _entries.keys.first;
      _entries.remove(oldestKey);
      _pathGenerations.remove(oldestKey);
    }
  }

  void _detachNotifier(String path, _PathExistenceListenable notifier) {
    if (identical(_notifiers[path], notifier)) {
      _notifiers.remove(path);
    }
  }

  void _pruneOrphanNotifiers() {
    if (_notifiers.length <= _maxEntries) return;
    final toRemove = <String>[];
    _notifiers.forEach((key, notifier) {
      if (!notifier.isAttached) {
        toRemove.add(key);
      }
    });
    for (final key in toRemove) {
      _notifiers.remove(key);
    }
  }

  bool? readCached(String? rawPath) {
    if (rawPath == null || rawPath.isEmpty) {
      return false;
    }
    // _entries 仅存放通过 _normalizeSafePath 校验的安全规范化路径，直接命中可跳过重复字符串扫描。
    var entry = _entries[rawPath];
    String path;
    if (entry != null) {
      path = rawPath;
    } else {
      final normalized = _normalizeSafePath(rawPath);
      if (normalized == null) {
        return false;
      }
      path = normalized;
      if (!identical(path, rawPath)) {
        entry = _entries[path];
      }
      if (entry == null) {
        return null;
      }
    }
    if (_entries.length >= _maxEntries) {
      _entries.remove(path);
      _entries[path] = entry;
    }
    final nowMs = _clockOverride != null
        ? _clockOverride!().millisecondsSinceEpoch
        : (_nowMsValid ? _cachedNowMs : _refreshNowMs());
    if ((nowMs - entry.checkedAtMs) >= _ttlMs) {
      unawaited(checkExistsAsync(path, forceRefresh: true));
    }
    return entry.exists;
  }

  ValueListenable<bool?> watch(String? rawPath) {
    if (rawPath == null || rawPath.isEmpty) {
      return _kFalseListenable;
    }
    var entry = _readEntry(rawPath);
    String path;
    if (entry != null) {
      path = rawPath;
    } else {
      final normalized = _normalizeSafePath(rawPath);
      if (normalized == null) {
        return _kFalseListenable;
      }
      path = normalized;
      if (!identical(path, rawPath)) {
        entry = _readEntry(path);
      }
    }

    final isFresh = entry != null && _isFresh(entry, _nowMs());

    var notifier = _notifiers[path];
    if (notifier == null) {
      _pruneOrphanNotifiers();
      notifier = _PathExistenceListenable(
        path: path,
        owner: this,
        initialValue: entry?.exists,
      );
      _notifiers[path] = notifier;
    }

    if (!isFresh) {
      unawaited(checkExistsAsync(path, forceRefresh: entry != null));
    }
    return notifier;
  }

  Future<bool> checkExistsAsync(
    String? rawPath, {
    bool forceRefresh = false,
  }) {
    final path = _normalizeSafePath(rawPath);
    if (path == null) {
      return Future<bool>.value(false);
    }

    if (!forceRefresh) {
      final entry = _readEntry(path);
      if (entry != null && _isFresh(entry, _nowMs())) {
        return Future<bool>.value(entry.exists);
      }
    }

    final existing = _inFlight[path];
    if (existing != null) {
      return existing;
    }

    final gen = _generationFor(path);
    late final Future<bool> future;
    future = () async {
      bool exists;
      try {
        exists = await _probe(path);
      } catch (_) {
        exists = false;
      }
      if (identical(_inFlight[path], future)) {
        _inFlight.remove(path);
      }
      // 仅当探测期间未被失效时才写回缓存与通知，防止旧结果覆盖新状态。
      if (_generationFor(path) == gen) {
        _putEntry(path, exists, _nowMs());
        final notifier = _notifiers[path];
        if (notifier != null && notifier.value != exists) {
          notifier.value = exists;
        }
      }
      return exists;
    }();
    _inFlight[path] = future;
    return future;
  }

  void invalidate(String? rawPath) {
    final path = _normalizeSafePath(rawPath);
    if (path == null) {
      return;
    }
    _entries.remove(path);
    _inFlight.remove(path);
    _pathGenerations[path] = (_pathGenerations[path] ?? 0) + 1;
    final notifier = _notifiers[path];
    if (notifier != null && notifier.isAttached) {
      unawaited(checkExistsAsync(path, forceRefresh: true));
    }
  }

  void invalidateAll() {
    _entries.clear();
    _inFlight.clear();
    _pathGenerations.clear();
    _globalGeneration++;
    final activePaths = <String>[
      for (final entry in _notifiers.entries)
        if (entry.value.isAttached) entry.key,
    ];
    for (final path in activePaths) {
      unawaited(checkExistsAsync(path, forceRefresh: true));
    }
  }

  void resetForTesting({
    Future<bool> Function(String path)? probeOverride,
    DateTime Function()? clockOverride,
    Duration? ttl,
    int? maxEntries,
  }) {
    _entries.clear();
    _inFlight.clear();
    _notifiers.clear();
    _pathGenerations.clear();
    _globalGeneration = 0;
    _probe = probeOverride ?? _defaultProbe;
    _clockOverride = clockOverride;
    _nowMsValid = false;
    _ttlMs = (ttl ?? defaultTtl).inMilliseconds;
    _maxEntries = maxEntries ?? defaultMaxEntries;
  }
}

final _LocalFileExistenceCache _fileExistsCache = _LocalFileExistenceCache();

bool? platformLocalFileExistsCached(String? localPath) =>
    _fileExistsCache.readCached(localPath);

ValueListenable<bool?> platformWatchLocalFileExists(String? localPath) =>
    _fileExistsCache.watch(localPath);

Future<bool> platformLocalFileExistsAsync(
  String? localPath, {
  bool forceRefresh = false,
}) =>
    _fileExistsCache.checkExistsAsync(localPath, forceRefresh: forceRefresh);

void platformInvalidateLocalFileExists(String? localPath) =>
    _fileExistsCache.invalidate(localPath);

void platformInvalidateAllLocalFileExists() =>
    _fileExistsCache.invalidateAll();

void platformResetLocalFileExistsCacheForTesting({
  Future<bool> Function(String path)? probeOverride,
  DateTime Function()? clockOverride,
  Duration? ttl,
  int? maxEntries,
}) =>
    _fileExistsCache.resetForTesting(
      probeOverride: probeOverride,
      clockOverride: clockOverride,
      ttl: ttl,
      maxEntries: maxEntries,
    );
