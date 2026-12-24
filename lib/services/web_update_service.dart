import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'app_version_info.dart';
import 'web_update_service_web.dart'
    if (dart.library.io) 'web_update_service_io.dart' as impl;

export 'app_version_info.dart';

/// 服务端 `/version.json` 清单模型。
class AppVersionManifest {
  const AppVersionManifest({
    required this.version,
    required this.buildId,
    this.builtAt = '',
    this.notes = '',
  });

  final String version;
  final String buildId;
  final String builtAt;
  final String notes;

  String get displayLabel {
    final trimmedBuild = buildId.trim();
    return trimmedBuild.isEmpty ? 'v$version' : 'v$version ($trimmedBuild)';
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'version': version,
      'buildId': buildId,
      'builtAt': builtAt,
      'notes': notes,
    };
  }

  factory AppVersionManifest.fromJson(Map<String, dynamic> json) {
    final rawBuildId = (json['buildId'] ?? json['build_id']) as String? ?? '';
    final rawBuiltAt = (json['builtAt'] ?? json['built_at']) as String? ?? '';
    return AppVersionManifest(
      version: (json['version'] as String? ?? '').trim(),
      buildId: rawBuildId.trim(),
      builtAt: rawBuiltAt.trim(),
      notes: (json['notes'] as String? ?? '').trim(),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppVersionManifest &&
          version == other.version &&
          buildId == other.buildId &&
          builtAt == other.builtAt &&
          notes == other.notes;

  @override
  int get hashCode => Object.hash(version, buildId, builtAt, notes);
}

/// 平台级 Web 更新能力委托接口（桌面端空实现，Web 端接管可见性监听、SW 预热与无感清缓存刷新）。
abstract class WebUpdatePlatformDelegate {
  bool get isWebPlatform;

  Uri? resolveDefaultManifestUri();

  VoidCallback? attachVisibilityListener(VoidCallback onVisible);

  Future<void> prepareBackgroundUpdate();

  Future<void> applyCleanReload();
}

/// Web 自动更新探测与无打断平滑升级服务：
/// - 启动延迟探测 + 定时轮询 + 切回标签页节流探测 `/version.json`（带防缓存时间戳）；
/// - 发现新 `buildId` 后仅静默预热 Service Worker 并通知 UI 展示温和更新入口，绝不强制刷新打断用户编辑；
/// - 用户点击更新时先等待 `beforeReload`（例如 `controller.flushSave()`），再清理旧缓存与 SW 并执行干净刷新。
class WebUpdateService extends ChangeNotifier {
  static WebUpdateService? _shared;
  static WebUpdateService get instance => _shared ??= WebUpdateService();

  WebUpdateService({
    AppVersionInfo? currentVersion,
    http.Client? httpClient,
    this._manifestUri,
    this._checkInterval = const Duration(minutes: 3),
    this._initialDelay = const Duration(seconds: 6),
    this._resumeThrottle = const Duration(seconds: 45),
    bool? enabled,
    this._onApplyReload,
    this._onPrepareBackgroundUpdate,
  })  : _platform = impl.createWebUpdatePlatformDelegate(),
        _currentVersion = currentVersion ?? AppVersionInfo.current,
        _httpClient = httpClient ?? http.Client(),
        _ownsHttpClient = httpClient == null {
    _enabled = enabled ?? _platform.isWebPlatform;
  }

  final WebUpdatePlatformDelegate _platform;
  final AppVersionInfo _currentVersion;
  final http.Client _httpClient;
  final bool _ownsHttpClient;
  final Uri? _manifestUri;
  final Duration _checkInterval;
  final Duration _initialDelay;
  final Duration _resumeThrottle;
  final Future<void> Function()? _onApplyReload;
  final Future<void> Function()? _onPrepareBackgroundUpdate;
  late final bool _enabled;

  Timer? _initialTimer;
  Timer? _periodicTimer;
  VoidCallback? _detachVisibility;
  bool _started = false;
  bool _disposed = false;

  AppVersionManifest? _availableUpdate;
  bool _isChecking = false;
  bool _isApplying = false;
  DateTime? _lastCheckedAt;
  String? _lastError;

  AppVersionInfo get currentVersion => _currentVersion;
  AppVersionManifest? get availableUpdate => _availableUpdate;
  bool get hasUpdate => _availableUpdate != null;
  bool get isChecking => _isChecking;
  bool get isApplying => _isApplying;
  DateTime? get lastCheckedAt => _lastCheckedAt;
  String? get lastError => _lastError;
  bool get isSupported => _enabled;

  /// 开启自动版本探测（幂等，仅在支持的平台生效）。
  void start() {
    if (!_enabled || _started || _disposed) return;
    _started = true;

    _initialTimer?.cancel();
    _initialTimer = Timer(_initialDelay, () {
      if (_disposed) return;
      unawaited(checkForUpdate());
    });

    _periodicTimer?.cancel();
    _periodicTimer = Timer.periodic(_checkInterval, (_) {
      if (_disposed) return;
      unawaited(checkForUpdate());
    });

    _detachVisibility?.call();
    _detachVisibility = _platform.attachVisibilityListener(() {
      if (_disposed) return;
      unawaited(checkForUpdate(respectThrottle: true));
    });
  }

  /// 停止自动探测并清理定时器与事件监听。
  void stop() {
    _initialTimer?.cancel();
    _initialTimer = null;
    _periodicTimer?.cancel();
    _periodicTimer = null;
    _detachVisibility?.call();
    _detachVisibility = null;
    _started = false;
  }

  /// 探测远端 `/version.json` 是否有更新的 `buildId`（绝不强制刷新页面）。
  Future<bool> checkForUpdate({
    bool respectThrottle = false,
    bool forceCheckDev = false,
  }) async {
    if (!_enabled || _disposed) return false;
    if (_currentVersion.isDevBuild && !forceCheckDev) return false;
    if (_isChecking || _isApplying) return hasUpdate;

    final now = DateTime.now();
    if (respectThrottle &&
        _lastCheckedAt != null &&
        now.difference(_lastCheckedAt!) < _resumeThrottle) {
      return hasUpdate;
    }

    final baseUri = _manifestUri ?? _platform.resolveDefaultManifestUri();
    if (baseUri == null) return false;

    final query = Map<String, String>.from(baseUri.queryParameters);
    query['_t'] = now.millisecondsSinceEpoch.toString();
    final requestUri = baseUri.replace(queryParameters: query);

    _isChecking = true;
    _lastError = null;
    _safeNotify();

    try {
      final response = await _httpClient.get(
        requestUri,
        headers: const <String, String>{
          'Cache-Control': 'no-cache',
          'Pragma': 'no-cache',
          'Accept': 'application/json',
        },
      ).timeout(const Duration(seconds: 12));

      _lastCheckedAt = DateTime.now();

      if (response.statusCode != 200) {
        _lastError = '版本检查失败（HTTP ${response.statusCode}）';
        return hasUpdate;
      }

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, dynamic>) {
        _lastError = '版本清单格式无效';
        return hasUpdate;
      }

      final remote = AppVersionManifest.fromJson(decoded);
      final remoteBuildId = remote.buildId.trim();
      final localBuildId = _currentVersion.buildId.trim();

      if (remoteBuildId.isNotEmpty && remoteBuildId != localBuildId) {
        final isNewDiscovery = _availableUpdate?.buildId != remoteBuildId;
        _availableUpdate = remote;
        _lastError = null;
        if (isNewDiscovery) {
          final prepare =
              _onPrepareBackgroundUpdate ?? _platform.prepareBackgroundUpdate;
          unawaited(prepare().catchError((_) {}));
        }
        return true;
      }

      _availableUpdate = null;
      _lastError = null;
      return false;
    } catch (e) {
      _lastCheckedAt = DateTime.now();
      _lastError = '版本检查异常：$e';
      return hasUpdate;
    } finally {
      _isChecking = false;
      _safeNotify();
    }
  }

  /// 应用可用更新：先执行外部保存回调（如 `flushSave`），再清缓存与 SW 并执行干净刷新。
  Future<void> applyUpdate({Future<void> Function()? beforeReload}) async {
    if (_isApplying || _disposed) return;
    _isApplying = true;
    _lastError = null;
    _safeNotify();

    try {
      if (beforeReload != null) {
        await beforeReload();
      }
      final reloadFn = _onApplyReload ?? _platform.applyCleanReload;
      await reloadFn();
    } catch (e) {
      _lastError = '应用更新失败：$e';
      rethrow;
    } finally {
      _isApplying = false;
      _safeNotify();
    }
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    if (_ownsHttpClient) {
      _httpClient.close();
    }
    super.dispose();
  }
}
