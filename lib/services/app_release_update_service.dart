import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'app_release_update_web.dart'
    if (dart.library.io) 'app_release_update_io.dart' as impl;
import 'app_version_info.dart';

/// 单个可下载的发布资产描述（来自 GitHub Release 或镜像清单）。
class ReleaseAssetInfo {
  const ReleaseAssetInfo({
    required this.name,
    required this.downloadUrl,
    this.sizeBytes = 0,
    this.sha256,
  });

  final String name;
  final String downloadUrl;
  final int sizeBytes;
  final String? sha256;

  ReleaseAssetInfo copyWith({String? sha256}) {
    return ReleaseAssetInfo(
      name: name,
      downloadUrl: downloadUrl,
      sizeBytes: sizeBytes,
      sha256: sha256 ?? this.sha256,
    );
  }

  factory ReleaseAssetInfo.fromGitHubJson(Map<String, dynamic> json) {
    return ReleaseAssetInfo(
      name: (json['name'] as String? ?? '').trim(),
      downloadUrl: (json['browser_download_url'] as String? ?? '').trim(),
      sizeBytes: (json['size'] as num?)?.toInt() ?? 0,
      sha256: (json['sha256'] as String?)?.trim(),
    );
  }
}

/// 远端最新发布版本信息（支持 Windows 与 Android 多架构安装包匹配）。
class AppReleaseInfo {
  const AppReleaseInfo({
    required this.version,
    required this.tagName,
    this.name = '',
    this.notes = '',
    this.publishedAt = '',
    this.htmlUrl = '',
    this.assets = const <ReleaseAssetInfo>[],
    this.matchedAsset,
  });

  final String version;
  final String tagName;
  final String name;
  final String notes;
  final String publishedAt;
  final String htmlUrl;
  final List<ReleaseAssetInfo> assets;
  final ReleaseAssetInfo? matchedAsset;

  String get displayLabel => 'v$version';

  AppReleaseInfo copyWith({ReleaseAssetInfo? matchedAsset}) {
    return AppReleaseInfo(
      version: version,
      tagName: tagName,
      name: name,
      notes: notes,
      publishedAt: publishedAt,
      htmlUrl: htmlUrl,
      assets: assets,
      matchedAsset: matchedAsset ?? this.matchedAsset,
    );
  }

  static String normalizeVersion(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final stripped = trimmed.replaceFirst(RegExp(r'^[vV]'), '');
    final plusIdx = stripped.indexOf('+');
    return plusIdx >= 0 ? stripped.substring(0, plusIdx) : stripped;
  }

  /// 从 GitHub Releases API `/releases/latest` 响应解析。
  factory AppReleaseInfo.fromGitHubReleaseJson(Map<String, dynamic> json) {
    final tag = (json['tag_name'] as String? ?? '').trim();
    final rawAssets = json['assets'] as List<dynamic>? ?? const <dynamic>[];
    final assets = <ReleaseAssetInfo>[
      for (final item in rawAssets)
        if (item is Map<String, dynamic>)
          ReleaseAssetInfo.fromGitHubJson(item),
    ];
    return AppReleaseInfo(
      version: normalizeVersion(tag),
      tagName: tag,
      name: (json['name'] as String? ?? tag).trim(),
      notes: (json['body'] as String? ?? '').trim(),
      publishedAt: (json['published_at'] as String? ?? '').trim(),
      htmlUrl: (json['html_url'] as String? ?? '').trim(),
      assets: assets,
    );
  }

  /// 从 CI 生成的 `latest.json` 镜像清单解析。
  factory AppReleaseInfo.fromManifestJson(Map<String, dynamic> json) {
    final version = normalizeVersion(
      (json['version'] as String? ?? json['tag'] as String? ?? ''),
    );
    final tag = (json['tag'] as String? ?? 'v$version').trim();
    final rawAssets = json['assets'] as List<dynamic>? ?? const <dynamic>[];
    final assets = <ReleaseAssetInfo>[
      for (final item in rawAssets)
        if (item is Map<String, dynamic>)
          ReleaseAssetInfo(
            name: (item['name'] as String? ?? '').trim(),
            downloadUrl:
                (item['url'] as String? ?? item['downloadUrl'] as String? ?? '')
                    .trim(),
            sizeBytes: (item['size'] as num?)?.toInt() ?? 0,
            sha256: (item['sha256'] as String?)?.trim(),
          ),
    ];
    return AppReleaseInfo(
      version: version,
      tagName: tag,
      name: (json['name'] as String? ?? tag).trim(),
      notes: (json['notes'] as String? ?? '').trim(),
      publishedAt: (json['publishedAt'] as String? ?? '').trim(),
      htmlUrl: (json['htmlUrl'] as String? ?? '').trim(),
      assets: assets,
    );
  }
}

enum AppUpdatePhase {
  idle,
  checking,
  available,
  downloading,
  verifying,
  readyToInstall,
  installing,
  upToDate,
  error,
}

/// 原生端（Windows 桌面 / Android）自动更新平台委托接口。
abstract class AppReleasePlatformDelegate {
  bool get isSupported;
  bool get isWindows;
  bool get isAndroid;
  String get platformLabel;

  /// 返回当前设备匹配的架构候选顺序（如 Windows `['x64']` / `['arm64', 'x64']`，Android `['arm64-v8a', 'armeabi-v7a']`）。
  Future<List<String>> detectArchitectures();

  /// 将远端更新包流式写入临时目录并返回本地文件路径。
  Future<String> downloadToTempFile({
    required http.Client client,
    required Uri url,
    required String versionTag,
    required String fileName,
    required void Function(int received, int total) onProgress,
    required bool Function() isCancelled,
  });

  /// 计算已下载文件的 SHA-256 十六进制摘要。
  Future<String> computeFileSha256(String filePath);

  /// 执行安装：Windows 解压便携包并启动脱离式更新脚本替换后自动重启；Android 调起系统安装器。
  Future<({bool started, String message})> installDownloadedPackage({
    required String packagePath,
    required String versionTag,
  });

  /// 用系统浏览器打开 Release 页面（用于降级手动下载）。
  Future<bool> openReleasePage(Uri uri);
}

/// 桌面端（Windows）与移动端（Android）统一自动检测与自动更新服务：
/// - 启动静默延迟探测 + 定时后台轮询 GitHub Releases（支持自定义镜像清单 URL）；
/// - 严格 SemVer 比对 + 多架构（x64 / arm64-v8a / armeabi-v7a / x86_64）自动匹配安装包；
/// - 支持流式下载实时进度、可取消下载、SHA-256 完整性校验；
/// - Windows 端支持先保存项目后一键解压替换并自动重启；Android 端支持调起系统安装器升级 APK。
class AppReleaseUpdateService extends ChangeNotifier {
  static AppReleaseUpdateService? _shared;
  static AppReleaseUpdateService get instance =>
      _shared ??= AppReleaseUpdateService();

  static const String defaultRepo = String.fromEnvironment(
    'EXMIND_UPDATE_REPO',
    defaultValue: 'Zsdhak1/ExMind',
  );

  static const String customManifestUrl = String.fromEnvironment(
    'EXMIND_RELEASE_MANIFEST_URL',
    defaultValue: '',
  );

  AppReleaseUpdateService({
    AppVersionInfo? currentVersion,
    http.Client? httpClient,
    AppReleasePlatformDelegate? platformDelegate,
    String? repository,
    Uri? releaseApiUri,
    this.checkInterval = const Duration(minutes: 30),
    this.initialDelay = const Duration(seconds: 8),
  })  : _currentVersion = currentVersion ?? AppVersionInfo.current,
        _httpClient = httpClient ?? http.Client(),
        _ownsHttpClient = httpClient == null,
        _platform =
            platformDelegate ?? impl.createAppReleasePlatformDelegate(),
        _repository = (repository ?? defaultRepo).trim(),
        _customUri = releaseApiUri ??
            (customManifestUrl.trim().isNotEmpty
                ? Uri.tryParse(customManifestUrl.trim())
                : null);

  final AppVersionInfo _currentVersion;
  final http.Client _httpClient;
  final bool _ownsHttpClient;
  final AppReleasePlatformDelegate _platform;
  final String _repository;
  final Uri? _customUri;
  final Duration checkInterval;
  final Duration initialDelay;

  Timer? _initialTimer;
  Timer? _periodicTimer;
  bool _started = false;
  bool _disposed = false;
  bool _cancelRequested = false;

  AppUpdatePhase _phase = AppUpdatePhase.idle;
  AppReleaseInfo? _availableRelease;
  String? _downloadedFilePath;
  int _downloadedBytes = 0;
  int _totalBytes = 0;
  DateTime? _lastCheckedAt;
  String? _statusMessage;
  String? _lastError;

  AppVersionInfo get currentVersion => _currentVersion;
  bool get isSupported => _platform.isSupported;
  bool get isWindows => _platform.isWindows;
  bool get isAndroid => _platform.isAndroid;
  String get platformLabel => _platform.platformLabel;

  AppUpdatePhase get phase => _phase;
  AppReleaseInfo? get availableRelease => _availableRelease;
  bool get hasUpdate => _availableRelease != null;
  bool get isChecking => _phase == AppUpdatePhase.checking;
  bool get isDownloading =>
      _phase == AppUpdatePhase.downloading ||
      _phase == AppUpdatePhase.verifying;
  bool get isInstalling => _phase == AppUpdatePhase.installing;
  bool get isReadyToInstall =>
      _downloadedFilePath != null &&
      _phase == AppUpdatePhase.readyToInstall;
  String? get downloadedFilePath => _downloadedFilePath;
  int get downloadedBytes => _downloadedBytes;
  int get totalBytes => _totalBytes;
  double get downloadProgress =>
      _totalBytes > 0 ? (_downloadedBytes / _totalBytes).clamp(0.0, 1.0) : 0.0;
  DateTime? get lastCheckedAt => _lastCheckedAt;
  String? get statusMessage => _statusMessage;
  String? get lastError => _lastError;

  /// 开启后台自动检测更新（幂等，仅在桌面端/Android 生效）。
  void start() {
    if (!_platform.isSupported || _started || _disposed) return;
    _started = true;

    _initialTimer?.cancel();
    _initialTimer = Timer(initialDelay, () {
      if (_disposed) return;
      unawaited(checkForUpdate(silent: true));
    });

    _periodicTimer?.cancel();
    _periodicTimer = Timer.periodic(checkInterval, (_) {
      if (_disposed) return;
      unawaited(checkForUpdate(silent: true));
    });
  }

  void stop() {
    _initialTimer?.cancel();
    _initialTimer = null;
    _periodicTimer?.cancel();
    _periodicTimer = null;
    _started = false;
  }

  /// 语义化版本比较：`a > b` 返回正数，相等返回 0，`a < b` 返回负数。
  static int compareSemVer(String aRaw, String bRaw) {
    final aClean = AppReleaseInfo.normalizeVersion(aRaw);
    final bClean = AppReleaseInfo.normalizeVersion(bRaw);
    if (aClean == bClean) return 0;

    final aParts = aClean.split('-');
    final bParts = bClean.split('-');
    final aNums = aParts[0]
        .split('.')
        .map((s) => int.tryParse(s) ?? 0)
        .toList(growable: false);
    final bNums = bParts[0]
        .split('.')
        .map((s) => int.tryParse(s) ?? 0)
        .toList(growable: false);

    final len = aNums.length > bNums.length ? aNums.length : bNums.length;
    for (var i = 0; i < len; i++) {
      final av = i < aNums.length ? aNums[i] : 0;
      final bv = i < bNums.length ? bNums[i] : 0;
      if (av != bv) return av.compareTo(bv);
    }

    // 正式版高于同版本号的预发布版（如 1.1.0 > 1.1.0-rc.1）
    final aPre = aParts.length > 1 ? aParts.sublist(1).join('-') : '';
    final bPre = bParts.length > 1 ? bParts.sublist(1).join('-') : '';
    if (aPre.isEmpty && bPre.isNotEmpty) return 1;
    if (aPre.isNotEmpty && bPre.isEmpty) return -1;
    return aPre.compareTo(bPre);
  }

  /// 解析 `SHA256SUMS.txt` 文本为 `文件名 -> 小写十六进制摘要` 映射。
  static Map<String, String> parseSha256Sums(String rawText) {
    final out = <String, String>{};
    final pattern = RegExp(r'^([a-fA-F0-9]{64})\s+\*?(.+)$');
    for (final line in LineSplitter.split(rawText)) {
      final match = pattern.firstMatch(line.trim());
      if (match != null) {
        final hash = match.group(1)!.toLowerCase();
        final name = match.group(2)!.trim().split('/').last;
        out[name] = hash;
      }
    }
    return out;
  }

  /// 根据当前平台与 CPU 架构列表，从发布资产中精准挑选最优安装包。
  static ReleaseAssetInfo? selectBestAsset({
    required List<ReleaseAssetInfo> assets,
    required bool isWindows,
    required bool isAndroid,
    required List<String> architectures,
  }) {
    if (assets.isEmpty) return null;
    final lowerAssets = assets
        .where((a) => a.downloadUrl.isNotEmpty && a.name.isNotEmpty)
        .toList(growable: false);

    if (isWindows) {
      // 优先选择与本机架构一致的便携更新 zip（支持一键静默替换重启）
      for (final arch in architectures) {
        final key = arch.toLowerCase();
        for (final asset in lowerAssets) {
          final n = asset.name.toLowerCase();
          if (n.contains('windows') && n.contains(key) && n.endsWith('.zip')) {
            return asset;
          }
        }
      }
      for (final asset in lowerAssets) {
        final n = asset.name.toLowerCase();
        if (n.contains('windows') && n.endsWith('.zip')) return asset;
      }
      for (final asset in lowerAssets) {
        final n = asset.name.toLowerCase();
        if (n.contains('windows') && n.endsWith('.exe')) return asset;
      }
      return null;
    }

    if (isAndroid) {
      for (final abi in architectures) {
        final key = abi.toLowerCase();
        for (final asset in lowerAssets) {
          final n = asset.name.toLowerCase();
          if (n.endsWith('.apk') && n.contains(key)) {
            return asset;
          }
        }
      }
      for (final asset in lowerAssets) {
        final n = asset.name.toLowerCase();
        if (n.endsWith('.apk') && n.contains('universal')) return asset;
      }
      for (final asset in lowerAssets) {
        if (asset.name.toLowerCase().endsWith('.apk')) return asset;
      }
      return null;
    }

    return null;
  }

  Uri _resolveEndpointUri() {
    if (_customUri != null) return _customUri;
    return Uri.parse(
      'https://api.github.com/repos/$_repository/releases/latest',
    );
  }

  /// 检查远端最新版本（桌面端与 Android 均可随时调用）。
  Future<bool> checkForUpdate({bool silent = false}) async {
    if (!_platform.isSupported || _disposed) return false;
    if (isChecking || isDownloading || isInstalling) return hasUpdate;

    _phase = AppUpdatePhase.checking;
    _lastError = null;
    if (!silent) _statusMessage = '正在检查最新版本...';
    _safeNotify();

    try {
      final uri = _resolveEndpointUri();
      final response = await _httpClient.get(
        uri,
        headers: const <String, String>{
          'Accept': 'application/vnd.github+json',
          'User-Agent': 'ExMind-AutoUpdater',
          'Cache-Control': 'no-cache',
        },
      ).timeout(const Duration(seconds: 15));

      _lastCheckedAt = DateTime.now();

      if (response.statusCode == 404) {
        // 仓库尚未发布任何 Release
        _availableRelease = null;
        _phase = AppUpdatePhase.upToDate;
        _statusMessage = '暂未发布线上正式版（当前 ${_currentVersion.displayLabel}）';
        return false;
      }

      if (response.statusCode != 200) {
        _lastError = '检查更新失败（HTTP ${response.statusCode}）';
        _phase = hasUpdate ? AppUpdatePhase.available : AppUpdatePhase.error;
        return hasUpdate;
      }

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, dynamic>) {
        _lastError = '远端版本数据格式无效';
        _phase = hasUpdate ? AppUpdatePhase.available : AppUpdatePhase.error;
        return hasUpdate;
      }

      final release = decoded.containsKey('tag_name')
          ? AppReleaseInfo.fromGitHubReleaseJson(decoded)
          : AppReleaseInfo.fromManifestJson(decoded);

      if (release.version.isEmpty) {
        _lastError = '无法解析远端版本号';
        _phase = hasUpdate ? AppUpdatePhase.available : AppUpdatePhase.error;
        return hasUpdate;
      }

      final cmp = compareSemVer(release.version, _currentVersion.version);
      if (cmp <= 0) {
        _availableRelease = null;
        _downloadedFilePath = null;
        _phase = AppUpdatePhase.upToDate;
        _statusMessage = '已是最新版本（v${_currentVersion.version}）';
        return false;
      }

      final archs = await _platform.detectArchitectures();
      var matched = selectBestAsset(
        assets: release.assets,
        isWindows: _platform.isWindows,
        isAndroid: _platform.isAndroid,
        architectures: archs,
      );

      // 若发布包附带 SHA256SUMS.txt，顺手解析目标包的校验和
      if (matched != null && (matched.sha256 == null || matched.sha256!.isEmpty)) {
        final checksumAsset = release.assets.cast<ReleaseAssetInfo?>().firstWhere(
              (a) => a != null && a.name.toUpperCase() == 'SHA256SUMS.TXT',
              orElse: () => null,
            );
        if (checksumAsset != null && checksumAsset.downloadUrl.isNotEmpty) {
          try {
            final sumRes = await _httpClient
                .get(Uri.parse(checksumAsset.downloadUrl))
                .timeout(const Duration(seconds: 10));
            if (sumRes.statusCode == 200) {
              final map = parseSha256Sums(utf8.decode(sumRes.bodyBytes));
              final expected = map[matched.name];
              if (expected != null && expected.isNotEmpty) {
                matched = matched.copyWith(sha256: expected);
              }
            }
          } catch (_) {
            // 校验清单读取失败时不阻断发现新版本
          }
        }
      }

      _availableRelease = release.copyWith(matchedAsset: matched);
      _phase = AppUpdatePhase.available;
      _statusMessage = '发现新版本 ${release.displayLabel}';
      _lastError = null;
      return true;
    } catch (e) {
      _lastCheckedAt = DateTime.now();
      _lastError = '检查更新异常：$e';
      _phase = hasUpdate ? AppUpdatePhase.available : AppUpdatePhase.error;
      return hasUpdate;
    } finally {
      _safeNotify();
    }
  }

  /// 取消正在进行的更新包下载。
  void cancelDownload() {
    if (!isDownloading) return;
    _cancelRequested = true;
    _statusMessage = '正在取消下载...';
    _safeNotify();
  }

  /// 流式下载当前已发现的更新包并做 SHA-256 校验。
  Future<bool> downloadUpdate() async {
    final release = _availableRelease;
    final asset = release?.matchedAsset;
    if (release == null || asset == null || asset.downloadUrl.isEmpty) {
      _lastError = '当前平台暂无可直接下载的更新包，请前往 GitHub Release 手动获取';
      _phase = AppUpdatePhase.error;
      _safeNotify();
      return false;
    }
    if (isDownloading || isInstalling) return false;

    _cancelRequested = false;
    _downloadedBytes = 0;
    _totalBytes = asset.sizeBytes;
    _downloadedFilePath = null;
    _lastError = null;
    _phase = AppUpdatePhase.downloading;
    _statusMessage = '正在下载 ${asset.name}...';
    _safeNotify();

    try {
      final path = await _platform.downloadToTempFile(
        client: _httpClient,
        url: Uri.parse(asset.downloadUrl),
        versionTag: release.tagName,
        fileName: asset.name,
        onProgress: (received, total) {
          _downloadedBytes = received;
          if (total > 0) _totalBytes = total;
          _safeNotify();
        },
        isCancelled: () => _cancelRequested || _disposed,
      );

      if (_cancelRequested || _disposed) {
        _phase = AppUpdatePhase.available;
        _statusMessage = '已取消下载';
        _safeNotify();
        return false;
      }

      final expectedSha = asset.sha256?.trim().toLowerCase();
      if (expectedSha != null && expectedSha.isNotEmpty) {
        _phase = AppUpdatePhase.verifying;
        _statusMessage = '正在校验安装包完整性 (SHA-256)...';
        _safeNotify();
        final actualSha =
            (await _platform.computeFileSha256(path)).trim().toLowerCase();
        if (actualSha != expectedSha) {
          _lastError = '安装包 SHA-256 校验失败，请重试下载';
          _phase = AppUpdatePhase.error;
          _safeNotify();
          return false;
        }
      }

      _downloadedFilePath = path;
      _phase = AppUpdatePhase.readyToInstall;
      _statusMessage = _platform.isWindows
          ? '更新包已就绪，点击即可自动替换并重启'
          : 'APK 安装包已就绪，点击即可调起系统安装';
      _safeNotify();
      return true;
    } catch (e) {
      if (_cancelRequested) {
        _phase = AppUpdatePhase.available;
        _statusMessage = '已取消下载';
      } else {
        _lastError = '下载更新失败：$e';
        _phase = AppUpdatePhase.error;
      }
      _safeNotify();
      return false;
    }
  }

  /// 一键安装已下载的更新包（先安全执行 `beforeInstall` 如 `flushSave`）。
  Future<({bool started, String message})> installDownloadedUpdate({
    Future<void> Function()? beforeInstall,
  }) async {
    final path = _downloadedFilePath;
    final release = _availableRelease;
    if (path == null || path.isEmpty || release == null) {
      return (started: false, message: '尚未下载完成更新包');
    }
    if (isInstalling) {
      return (started: false, message: '正在执行更新安装...');
    }

    _phase = AppUpdatePhase.installing;
    _lastError = null;
    _statusMessage =
        _platform.isWindows ? '正在保存数据并应用更新...' : '正在调起系统安装器...';
    _safeNotify();

    try {
      if (beforeInstall != null) {
        await beforeInstall();
      }
      final result = await _platform.installDownloadedPackage(
        packagePath: path,
        versionTag: release.tagName,
      );
      if (!result.started) {
        _lastError = result.message;
        _phase = AppUpdatePhase.readyToInstall;
        _safeNotify();
      } else {
        _statusMessage = result.message;
        _safeNotify();
      }
      return result;
    } catch (e) {
      _lastError = '启动更新安装失败：$e';
      _phase = AppUpdatePhase.readyToInstall;
      _safeNotify();
      return (started: false, message: _lastError!);
    }
  }

  /// 便捷组合：若未下载则先下载校验，成功后立即安装。
  Future<({bool started, String message})> downloadAndInstall({
    Future<void> Function()? beforeInstall,
  }) async {
    if (!isReadyToInstall) {
      final ok = await downloadUpdate();
      if (!ok) {
        return (started: false, message: _lastError ?? _statusMessage ?? '下载未完成');
      }
    }
    return installDownloadedUpdate(beforeInstall: beforeInstall);
  }

  Future<bool> openReleasePage() async {
    final raw = _availableRelease?.htmlUrl.trim() ?? '';
    final uri = raw.isNotEmpty
        ? Uri.tryParse(raw)
        : Uri.parse('https://github.com/$_repository/releases');
    if (uri == null) return false;
    return _platform.openReleasePage(uri);
  }

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '$bytes B';
  }

  static String sha256HexOfBytes(Uint8List bytes) =>
      sha256.convert(bytes).toString();

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelRequested = true;
    stop();
    if (_ownsHttpClient) {
      _httpClient.close();
    }
    super.dispose();
  }
}
