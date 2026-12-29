import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart' as crypt;
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'app_release_update_web.dart'
    if (dart.library.io) 'app_release_update_io.dart' as impl;
import 'app_version_info.dart';

/// 应用更新通道：默认仅接收正式版（Stable），可按需切换接收测试版（Beta）。
enum AppUpdateChannel {
  stable,
  beta;

  String get label => switch (this) {
        AppUpdateChannel.stable => '正式版 (Stable)',
        AppUpdateChannel.beta => '测试版 (Beta)',
      };
}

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
    this.isPrerelease = false,
    this.isDraft = false,
    this.assets = const <ReleaseAssetInfo>[],
    this.matchedAsset,
  });

  final String version;
  final String tagName;
  final String name;
  final String notes;
  final String publishedAt;
  final String htmlUrl;
  final bool isPrerelease;
  final bool isDraft;
  final List<ReleaseAssetInfo> assets;
  final ReleaseAssetInfo? matchedAsset;

  String get displayLabel => 'v$version';

  AppReleaseInfo copyWith({
    ReleaseAssetInfo? matchedAsset,
    bool? isPrerelease,
    bool? isDraft,
  }) {
    return AppReleaseInfo(
      version: version,
      tagName: tagName,
      name: name,
      notes: notes,
      publishedAt: publishedAt,
      htmlUrl: htmlUrl,
      isPrerelease: isPrerelease ?? this.isPrerelease,
      isDraft: isDraft ?? this.isDraft,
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

  /// 判断版本号是否包含 SemVer 预发布标识（如 `1.0.1-beta.1`、`1.2.0-rc.2`）。
  static bool isPrereleaseVersion(String raw) =>
      normalizeVersion(raw).contains('-');

  /// 从 GitHub Releases API（`/releases/latest` 或 `/releases` 单项）解析。
  factory AppReleaseInfo.fromGitHubReleaseJson(Map<String, dynamic> json) {
    final tag = (json['tag_name'] as String? ?? '').trim();
    final version = normalizeVersion(tag);
    final rawAssets = json['assets'] as List<dynamic>? ?? const <dynamic>[];
    final assets = <ReleaseAssetInfo>[
      for (final item in rawAssets)
        if (item is Map<String, dynamic>)
          ReleaseAssetInfo.fromGitHubJson(item),
    ];
    final prereleaseFlag = json['prerelease'] as bool? ?? false;
    final draftFlag = json['draft'] as bool? ?? false;
    return AppReleaseInfo(
      version: version,
      tagName: tag,
      name: (json['name'] as String? ?? tag).trim(),
      notes: (json['body'] as String? ?? '').trim(),
      publishedAt: (json['published_at'] as String? ?? '').trim(),
      htmlUrl: (json['html_url'] as String? ?? '').trim(),
      isPrerelease: prereleaseFlag || isPrereleaseVersion(version),
      isDraft: draftFlag,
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
    final prereleaseFlag = json['prerelease'] as bool? ?? false;
    final draftFlag = json['draft'] as bool? ?? false;
    return AppReleaseInfo(
      version: version,
      tagName: tag,
      name: (json['name'] as String? ?? tag).trim(),
      notes: (json['notes'] as String? ?? '').trim(),
      publishedAt: (json['publishedAt'] as String? ?? '').trim(),
      htmlUrl: (json['htmlUrl'] as String? ?? '').trim(),
      isPrerelease: prereleaseFlag || isPrereleaseVersion(version),
      isDraft: draftFlag,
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
    bool Function(Uri uri)? validateUri,
  });

  /// 计算已下载文件的 SHA-256 十六进制摘要。
  Future<String> computeFileSha256(String filePath);

  /// 执行安装：Windows 解压便携包并启动脱离式更新脚本替换后自动重启；Android 调起系统安装器。
  Future<({bool started, String message})> installDownloadedPackage({
    required String packagePath,
    required String versionTag,
  });

  /// 安全删除已下载的临时更新包（如校验失败或下载后被取消时调用）。
  Future<void> deleteTempFile(String path) async {}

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

  static const String defaultProxyBaseUrl = String.fromEnvironment(
    'EXMIND_UPDATE_PROXY_URL',
    defaultValue: 'https://exmind.hljup.cn',
  );

  static const String customManifestUrl = String.fromEnvironment(
    'EXMIND_RELEASE_MANIFEST_URL',
    defaultValue: '',
  );

  static const String betaChannelPrefsKey = 'exmind.update.include_beta_channel';

  /// 默认受信任的更新包与校验文件下载域名白名单（仅允许 HTTPS）。
  static const Set<String> defaultAllowedDownloadHosts = <String>{
    'github.com',
    'objects.githubusercontent.com',
    'release-assets.githubusercontent.com',
    'exmind.hljup.cn',
  };

  /// 可选逗号分隔的受信任镜像下载域名（通过 `--dart-define=EXMIND_UPDATE_ALLOWED_HOSTS=...` 注入）。
  static const String extraAllowedDownloadHostsEnv = String.fromEnvironment(
    'EXMIND_UPDATE_ALLOWED_HOSTS',
    defaultValue: '',
  );

  /// 可选内置离线 Ed25519 发布签名公钥（32 字节 Base64）。
  ///
  /// 默认留空以兼容尚未配置 `RELEASE_SIGNING_PRIVATE_KEY_BASE64` Secret 及历史未签名版本（如 `v1.0.1-beta.11`）；
  /// 维护者离线生成 Ed25519 密钥对并配置 GitHub Secret 后，CI 会自动通过
  /// `--dart-define=EXMIND_RELEASE_PUBLIC_KEY=<base64>` 透传真实公钥（也可同步写入此默认值），
  /// 客户端随后自动启用强制 Ed25519 分离签名校验。
  static const String defaultReleaseSigningPublicKeyBase64 = '';

  static const String configuredReleaseSigningPublicKeyBase64 =
      String.fromEnvironment(
    'EXMIND_RELEASE_PUBLIC_KEY',
    defaultValue: '',
  );

  static final RegExp _sha256HexPattern = RegExp(r'^[a-f0-9]{64}$');
  static const int _maxValidatedRedirects = 5;

  AppReleaseUpdateService({
    AppVersionInfo? currentVersion,
    http.Client? httpClient,
    AppReleasePlatformDelegate? platformDelegate,
    String? repository,
    Uri? releaseApiUri,
    Uri? proxyBaseUri,
    bool disableProxy = false,
    this._authTokenProvider,
    bool initialIncludeBeta = false,
    bool? persistPreferences,
    Iterable<String>? allowedDownloadHosts,
    List<int>? releaseSigningPublicKey,
    String? releaseSigningPublicKeyBase64,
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
                : null),
        _proxyBaseUri = disableProxy
            ? null
            : (proxyBaseUri ??
                ((releaseApiUri == null &&
                        customManifestUrl.trim().isEmpty &&
                        (repository ?? defaultRepo).trim() == defaultRepo)
                    ? Uri.tryParse(defaultProxyBaseUrl.trim())
                    : null)),
        _allowedDownloadHosts = _buildAllowedDownloadHosts(
          extraHosts: allowedDownloadHosts,
          customManifestUri: releaseApiUri ??
              (customManifestUrl.trim().isNotEmpty
                  ? Uri.tryParse(customManifestUrl.trim())
                  : null),
          proxyBaseUri: disableProxy
              ? null
              : (proxyBaseUri ??
                  ((releaseApiUri == null &&
                          customManifestUrl.trim().isEmpty &&
                          (repository ?? defaultRepo).trim() == defaultRepo)
                      ? Uri.tryParse(defaultProxyBaseUrl.trim())
                      : null)),
        ),
        _signingKeyConfig = _resolveSigningPublicKey(
          rawKey: releaseSigningPublicKey,
          base64Key: releaseSigningPublicKeyBase64,
        ),
        _includeBetaUpdates = initialIncludeBeta,
        _persistPreferences =
            persistPreferences ?? (httpClient == null && platformDelegate == null);

  final AppVersionInfo _currentVersion;
  final http.Client _httpClient;
  final bool _ownsHttpClient;
  final AppReleasePlatformDelegate _platform;
  final String _repository;
  final Uri? _customUri;
  final Uri? _proxyBaseUri;
  final Set<String> _allowedDownloadHosts;
  final ({bool configured, Uint8List? publicKey}) _signingKeyConfig;
  String? Function()? _authTokenProvider;
  final bool _persistPreferences;
  final Duration checkInterval;
  final Duration initialDelay;

  /// 当前客户端是否已配置 Ed25519 发布签名公钥（配置后强制验证 `SHA256SUMS.txt.sig`）。
  bool get isSignatureVerificationEnabled => _signingKeyConfig.configured;

  static Set<String> _buildAllowedDownloadHosts({
    Iterable<String>? extraHosts,
    Uri? customManifestUri,
    Uri? proxyBaseUri,
  }) {
    final hosts = <String>{...defaultAllowedDownloadHosts};
    for (final raw in extraAllowedDownloadHostsEnv.split(',')) {
      final normalized = raw.trim().toLowerCase();
      if (normalized.isNotEmpty) {
        hosts.add(normalized);
      }
    }
    if (extraHosts != null) {
      for (final raw in extraHosts) {
        final normalized = raw.trim().toLowerCase();
        if (normalized.isNotEmpty) {
          hosts.add(normalized);
        }
      }
    }
    if (customManifestUri != null &&
        customManifestUri.scheme.toLowerCase() == 'https' &&
        customManifestUri.host.isNotEmpty) {
      hosts.add(customManifestUri.host.toLowerCase());
    }
    if (proxyBaseUri != null &&
        proxyBaseUri.scheme.toLowerCase() == 'https' &&
        proxyBaseUri.host.isNotEmpty) {
      hosts.add(proxyBaseUri.host.toLowerCase());
    }
    return Set<String>.unmodifiable(hosts);
  }

  static ({bool configured, Uint8List? publicKey}) _resolveSigningPublicKey({
    List<int>? rawKey,
    String? base64Key,
  }) {
    if (rawKey != null) {
      return (
        configured: true,
        publicKey: rawKey.length == 32 ? Uint8List.fromList(rawKey) : null,
      );
    }
    final explicitBase64 = base64Key?.trim() ?? '';
    if (explicitBase64.isNotEmpty) {
      return (
        configured: true,
        publicKey: decodeEd25519PublicKey(explicitBase64),
      );
    }
    final envBase64 = configuredReleaseSigningPublicKeyBase64.trim();
    if (envBase64.isNotEmpty) {
      return (
        configured: true,
        publicKey: decodeEd25519PublicKey(envBase64),
      );
    }
    final defaultBase64 = defaultReleaseSigningPublicKeyBase64.trim();
    if (defaultBase64.isNotEmpty) {
      return (
        configured: true,
        publicKey: decodeEd25519PublicKey(defaultBase64),
      );
    }
    return (configured: false, publicKey: null);
  }

  /// 校验下载/校验文件 URI 是否为受信任的 HTTPS 域名白名单地址。
  static bool isAllowedDownloadUri(
    Uri? uri, {
    Set<String> allowedHosts = defaultAllowedDownloadHosts,
  }) {
    if (uri == null) return false;
    if (uri.scheme.toLowerCase() != 'https') return false;
    if (uri.host.isEmpty || uri.userInfo.isNotEmpty) return false;
    if (uri.hasPort && uri.port != 443) return false;
    return allowedHosts.contains(uri.host.toLowerCase());
  }

  /// 使用当前服务实例配置的受信任域名白名单校验下载 URI。
  bool isTrustedDownloadUri(Uri? uri) =>
      isAllowedDownloadUri(uri, allowedHosts: _allowedDownloadHosts);

  /// 校验字符串是否为合法的 64 位小写十六进制 SHA-256 摘要。
  static bool isValidSha256Hex(String value) =>
      _sha256HexPattern.hasMatch(value.trim().toLowerCase());

  /// 解码 Base64 编码的 32 字节 Ed25519 公钥。
  static Uint8List? decodeEd25519PublicKey(String rawBase64) {
    final trimmed = rawBase64.trim();
    if (trimmed.isEmpty) return null;
    try {
      final decoded = base64Decode(trimmed);
      if (decoded.length != 32) return null;
      return Uint8List.fromList(decoded);
    } catch (_) {
      return null;
    }
  }

  /// 解码 64 字节 Ed25519 分离签名（同时兼容原始 64 字节二进制与 Base64 文本格式）。
  static Uint8List? decodeEd25519Signature(Uint8List rawBytes) {
    if (rawBytes.length == 64) {
      return rawBytes;
    }
    try {
      final text = utf8.decode(rawBytes, allowMalformed: false).trim();
      if (text.isEmpty) return null;
      final decoded = base64Decode(text);
      if (decoded.length != 64) return null;
      return Uint8List.fromList(decoded);
    } catch (_) {
      return null;
    }
  }

  /// 使用固定 Ed25519 公钥验证 `SHA256SUMS.txt` 的分离签名。
  static Future<bool> verifyDetachedSignature({
    required Uint8List messageBytes,
    required Uint8List signatureBytes,
    required Uint8List publicKeyBytes,
  }) async {
    if (publicKeyBytes.length != 32) return false;
    final decodedSig = decodeEd25519Signature(signatureBytes);
    if (decodedSig == null) return false;
    try {
      final algorithm = crypt.Ed25519();
      final publicKey = crypt.SimplePublicKey(
        publicKeyBytes,
        type: crypt.KeyPairType.ed25519,
      );
      final signature = crypt.Signature(
        decodedSig,
        publicKey: publicKey,
      );
      return await algorithm.verify(
        messageBytes,
        signature: signature,
      );
    } catch (_) {
      return false;
    }
  }

  final Map<String, String> _etagByEndpoint = <String, String>{};
  final Map<String, List<AppReleaseInfo>> _cachedReleasesByEndpoint =
      <String, List<AppReleaseInfo>>{};

  /// 注入可选的 GitHub 令牌读取器（仅向 `api.github.com` 发起回退请求时附带）。
  void setAuthTokenProvider(String? Function()? provider) {
    _authTokenProvider = provider;
  }

  Timer? _initialTimer;
  Timer? _periodicTimer;
  bool _started = false;
  bool _disposed = false;
  bool _cancelRequested = false;
  bool _includeBetaUpdates;
  Future<void>? _prefsLoadFuture;
  bool _channelManuallySet = false;
  int _channelEpoch = 0;

  AppUpdatePhase _phase = AppUpdatePhase.idle;
  AppReleaseInfo? _availableRelease;
  String? _downloadedFilePath;
  int _downloadedBytes = 0;
  int _totalBytes = 0;
  DateTime? _lastCheckedAt;
  String? _statusMessage;
  String? _lastError;

  AppVersionInfo get currentVersion => _currentVersion;
  bool get isCurrentVersionPrerelease => _currentVersion.isPrerelease;
  bool get includeBetaUpdates => _includeBetaUpdates;
  AppUpdateChannel get updateChannel => _includeBetaUpdates
      ? AppUpdateChannel.beta
      : AppUpdateChannel.stable;

  /// 当前运行测试版但已切回正式版通道，且暂无更高正式版可升级时为 true。
  bool get isAwaitingStableRelease =>
      !_includeBetaUpdates &&
      _currentVersion.isPrerelease &&
      _availableRelease == null;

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

  /// 从本机读取用户保存的更新通道偏好（默认关闭测试版，仅接收正式版）。
  Future<void> loadPreferences() {
    if (_disposed) return Future<void>.value();
    final existing = _prefsLoadFuture;
    if (existing != null) return existing;
    final future = _loadPreferencesImpl();
    _prefsLoadFuture = future;
    return future;
  }

  Future<void> _loadPreferencesImpl() async {
    if (!_persistPreferences) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getBool(betaChannelPrefsKey);
      if (saved != null &&
          saved != _includeBetaUpdates &&
          !_disposed &&
          !_channelManuallySet) {
        _includeBetaUpdates = saved;
        _safeNotify();
      }
    } catch (_) {
      // 读取偏好失败时安全保持默认正式版通道
    }
  }

  /// 切换是否接收测试版（Beta）更新；立即清理通道不匹配的缓存更新并持久化。
  Future<void> setIncludeBetaUpdates(
    bool enabled, {
    bool recheck = true,
  }) async {
    if (_disposed || isInstalling) return;
    _channelManuallySet = true;
    _prefsLoadFuture ??= Future<void>.value();
    if (_includeBetaUpdates == enabled) return;

    if (isDownloading) {
      _cancelRequested = true;
    }

    _includeBetaUpdates = enabled;
    _channelEpoch++;
    _downloadedFilePath = null;
    _downloadedBytes = 0;
    _totalBytes = 0;
    _lastError = null;

    if (!enabled && _availableRelease?.isPrerelease == true) {
      // 关闭测试版通道时立刻清除已缓存的预发布更新，杜绝通道串扰
      _availableRelease = null;
    }
    _phase = _availableRelease != null
        ? AppUpdatePhase.available
        : AppUpdatePhase.idle;
    _statusMessage = !enabled
        ? (_currentVersion.isPrerelease
            ? '已切回正式版通道；不支持自动降级，将在发布不低于当前测试版的正式版后自动更新'
            : '已切回正式版（Stable）更新通道')
        : '已开启测试版（Beta）更新通道';

    _safeNotify();

    if (_persistPreferences) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool(betaChannelPrefsKey, enabled);
      } catch (_) {
        // 忽略本机持久化异常，不阻断内存通道生效
      }
    }

    if (recheck && _platform.isSupported && !_disposed) {
      await checkForUpdate(silent: true);
    }
  }

  /// 开启后台自动检测更新（幂等，仅在桌面端/Android 生效）。
  void start() {
    if (!_platform.isSupported || _started || _disposed) return;
    _started = true;
    unawaited(loadPreferences());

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

  static final RegExp _numericIdPattern = RegExp(r'^\d+$');

  /// 完整 SemVer 2.0.0 语义化版本比较：`a > b` 返回正数，相等返回 0，`a < b` 返回负数。
  ///
  /// 正确处理预发布标识符分段比较：
  /// - 正式版 > 同主版本号预发布版（`1.1.0 > 1.1.0-rc.1 > 1.1.0-beta.10 > 1.1.0-beta.2`）；
  /// - 预发布段内纯数字按数值大小比较（`beta.10 > beta.2`），避免字典序误判；
  /// - 纯数字段优先级低于非数字段（`1.0.0-1 < 1.0.0-alpha`）；
  /// - 前缀相同时段数更多者更高（`1.0.0-beta < 1.0.0-beta.1`）。
  static int compareSemVer(String aRaw, String bRaw) {
    final aClean = AppReleaseInfo.normalizeVersion(aRaw);
    final bClean = AppReleaseInfo.normalizeVersion(bRaw);
    if (aClean == bClean) return 0;

    final aDash = aClean.indexOf('-');
    final bDash = bClean.indexOf('-');
    final aCore = aDash >= 0 ? aClean.substring(0, aDash) : aClean;
    final bCore = bDash >= 0 ? bClean.substring(0, bDash) : bClean;

    final aNums = aCore
        .split('.')
        .map((s) => int.tryParse(s) ?? 0)
        .toList(growable: false);
    final bNums = bCore
        .split('.')
        .map((s) => int.tryParse(s) ?? 0)
        .toList(growable: false);

    final coreLen = aNums.length > bNums.length ? aNums.length : bNums.length;
    for (var i = 0; i < coreLen; i++) {
      final av = i < aNums.length ? aNums[i] : 0;
      final bv = i < bNums.length ? bNums[i] : 0;
      if (av != bv) return av.compareTo(bv);
    }

    final aPre = aDash >= 0 ? aClean.substring(aDash + 1) : '';
    final bPre = bDash >= 0 ? bClean.substring(bDash + 1) : '';
    if (aPre.isEmpty && bPre.isEmpty) return 0;
    if (aPre.isEmpty && bPre.isNotEmpty) return 1;
    if (aPre.isNotEmpty && bPre.isEmpty) return -1;

    final aIds = aPre.split('.');
    final bIds = bPre.split('.');
    final minLen = aIds.length < bIds.length ? aIds.length : bIds.length;
    for (var i = 0; i < minLen; i++) {
      final ai = aIds[i];
      final bi = bIds[i];
      if (ai == bi) continue;
      final aIsNum = _numericIdPattern.hasMatch(ai);
      final bIsNum = _numericIdPattern.hasMatch(bi);
      if (aIsNum && bIsNum) {
        final cmp = int.parse(ai).compareTo(int.parse(bi));
        if (cmp != 0) return cmp;
      } else if (aIsNum != bIsNum) {
        return aIsNum ? -1 : 1;
      } else {
        final cmp = ai.compareTo(bi);
        if (cmp != 0) return cmp;
      }
    }
    return aIds.length.compareTo(bIds.length);
  }

  /// 按当前更新通道从候选发布列表中挑选最高可用版本，严格隔离正式版与测试版通道。
  static AppReleaseInfo? selectCandidateRelease(
    Iterable<AppReleaseInfo> releases, {
    required bool includePrerelease,
  }) {
    AppReleaseInfo? best;
    for (final release in releases) {
      if (release.isDraft || release.version.isEmpty) continue;
      if (!includePrerelease && release.isPrerelease) continue;
      if (best == null || compareSemVer(release.version, best.version) > 0) {
        best = release;
      }
    }
    return best;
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
      for (final arch in architectures) {
        final key = arch.toLowerCase();
        for (final asset in lowerAssets) {
          final n = asset.name.toLowerCase();
          if (n.contains('windows') && n.contains(key) && n.endsWith('.exe')) {
            return asset;
          }
        }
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

  List<Uri> _resolveCandidateUris({required bool includeBeta}) {
    if (_customUri != null) {
      if (_customUri.scheme.toLowerCase() != 'https' ||
          _customUri.host.isEmpty) {
        return const <Uri>[];
      }
      return <Uri>[_customUri];
    }
    final direct = Uri.parse(
      includeBeta
          ? 'https://api.github.com/repos/$_repository/releases?per_page=20'
          : 'https://api.github.com/repos/$_repository/releases/latest',
    );
    final proxy = _proxyBaseUri;
    if (proxy != null &&
        proxy.scheme.toLowerCase() == 'https' &&
        proxy.host.isNotEmpty &&
        _repository == defaultRepo) {
      final base = proxy.toString().replaceAll(RegExp(r'/+$'), '');
      final proxyUri = Uri.parse(
        includeBeta
            ? '$base/api/releases?per_page=20'
            : '$base/api/releases/latest',
      );
      return <Uri>[proxyUri, direct];
    }
    return <Uri>[direct];
  }

  /// 发起严格校验 HTTPS 域名白名单及每一跳重定向目标的 GET 请求（用于拉取校验清单与签名文件）。
  Future<http.Response> _getValidatedDownloadResource(
    Uri initialUri, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    var currentUri = initialUri;
    for (var hop = 0; hop <= _maxValidatedRedirects; hop++) {
      if (!isTrustedDownloadUri(currentUri)) {
        throw FormatException('拒绝访问不受信任的下载地址：$currentUri');
      }
      final req = http.Request('GET', currentUri)
        ..followRedirects = false
        ..maxRedirects = 0;
      req.headers['User-Agent'] = 'ExMind-AutoUpdater';
      final streamed = await _httpClient.send(req).timeout(timeout);
      final status = streamed.statusCode;
      if (status == 301 ||
          status == 302 ||
          status == 303 ||
          status == 307 ||
          status == 308) {
        await streamed.stream.drain<void>();
        final location = (streamed.headers['location'] ?? '').trim();
        if (location.isEmpty) {
          throw FormatException('下载重定向缺少 Location 目标地址');
        }
        currentUri = currentUri.resolve(location);
        if (hop == _maxValidatedRedirects) {
          throw FormatException('下载重定向次数过多');
        }
        continue;
      }
      return await http.Response.fromStream(streamed).timeout(timeout);
    }
    throw FormatException('下载重定向次数过多');
  }

  /// 下载并校验 `SHA256SUMS.txt`（强制 HTTPS 白名单；当客户端已配置 Ed25519 公钥时，同步强制校验 `SHA256SUMS.txt.sig`）。
  Future<({Map<String, String>? sums, String? error})>
      _fetchAndVerifyChecksums(AppReleaseInfo release) async {
    final requireSignature = _signingKeyConfig.configured;
    final publicKey = _signingKeyConfig.publicKey;
    if (requireSignature && (publicKey == null || publicKey.length != 32)) {
      return (sums: null, error: '内置发布签名公钥无效，已拒绝安装以保障安全');
    }

    final checksumAsset = release.assets.cast<ReleaseAssetInfo?>().firstWhere(
          (a) => a != null && a.name.toUpperCase() == 'SHA256SUMS.TXT',
          orElse: () => null,
        );
    if (checksumAsset == null || checksumAsset.downloadUrl.isEmpty) {
      return (sums: null, error: '发布版本缺少 SHA256SUMS.txt 校验清单，已拒绝安装以保障安全');
    }

    final checksumUri = Uri.tryParse(checksumAsset.downloadUrl);
    if (!isTrustedDownloadUri(checksumUri)) {
      return (
        sums: null,
        error: '校验清单下载地址不受信任（仅允许受信任 HTTPS 发布源）',
      );
    }

    Uri? signatureUri;
    if (requireSignature) {
      final signatureAsset = release.assets.cast<ReleaseAssetInfo?>().firstWhere(
            (a) => a != null && a.name.toUpperCase() == 'SHA256SUMS.TXT.SIG',
            orElse: () => null,
          );
      if (signatureAsset == null || signatureAsset.downloadUrl.isEmpty) {
        return (
          sums: null,
          error: '发布版本缺少 SHA256SUMS.txt.sig 数字签名文件，已拒绝安装以保障安全',
        );
      }
      signatureUri = Uri.tryParse(signatureAsset.downloadUrl);
      if (!isTrustedDownloadUri(signatureUri)) {
        return (
          sums: null,
          error: '签名文件下载地址不受信任（仅允许受信任 HTTPS 发布源）',
        );
      }
    }

    try {
      final sumRes = await _getValidatedDownloadResource(checksumUri!);
      if (sumRes.statusCode != 200) {
        return (
          sums: null,
          error: '未能获取安装包 SHA-256 校验清单（HTTP ${sumRes.statusCode}），已拒绝安装以保障安全',
        );
      }

      if (requireSignature) {
        final sigRes = await _getValidatedDownloadResource(signatureUri!);
        if (sigRes.statusCode != 200) {
          return (
            sums: null,
            error: '未能获取安装包数字签名文件（HTTP ${sigRes.statusCode}），已拒绝安装以保障安全',
          );
        }

        final validSignature = await verifyDetachedSignature(
          messageBytes: sumRes.bodyBytes,
          signatureBytes: sigRes.bodyBytes,
          publicKeyBytes: publicKey!,
        );
        if (!validSignature) {
          return (sums: null, error: 'SHA256SUMS.txt 数字签名验证失败，已拒绝安装以保障安全');
        }
      }

      final parsed = parseSha256Sums(utf8.decode(sumRes.bodyBytes));
      return (sums: parsed, error: null);
    } catch (_) {
      return (sums: null, error: '拉取或验证签名校验清单失败，已拒绝安装以保障安全');
    }
  }

  Map<String, String> _buildRequestHeaders(
    Uri uri, {
    bool includeAuthToken = true,
    String? ifNoneMatch,
  }) {
    final headers = <String, String>{
      'Accept': 'application/vnd.github+json',
      'User-Agent': 'ExMind-AutoUpdater',
      'Cache-Control': 'no-cache',
    };
    if (ifNoneMatch != null && ifNoneMatch.isNotEmpty) {
      headers['If-None-Match'] = ifNoneMatch;
    }
    // 严格限制：用户 GitHub 令牌只允许发往 api.github.com，绝不发往中转代理或自定义镜像。
    if (includeAuthToken && uri.host.toLowerCase() == 'api.github.com') {
      final token = _authTokenProvider?.call()?.trim() ?? '';
      if (token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
    }
    return headers;
  }

  Future<http.Response> _getWithOptionalAuthRetry(
    Uri uri, {
    String? ifNoneMatch,
  }) async {
    final headers = _buildRequestHeaders(
      uri,
      includeAuthToken: true,
      ifNoneMatch: ifNoneMatch,
    );
    final hadAuth = headers.containsKey('Authorization');
    var response =
        await _httpClient.get(uri, headers: headers).timeout(const Duration(seconds: 15));
    if (response.statusCode == 401 && hadAuth) {
      // 若已保存的 PAT/OAuth Token 失效，自动回退匿名重试一次
      final anonHeaders = _buildRequestHeaders(
        uri,
        includeAuthToken: false,
        ifNoneMatch: ifNoneMatch,
      );
      response = await _httpClient
          .get(uri, headers: anonHeaders)
          .timeout(const Duration(seconds: 15));
    }
    return response;
  }

  String _formatUpdateHttpError(http.Response response) {
    final code = response.statusCode;
    final remaining =
        (response.headers['x-ratelimit-remaining'] ?? '').trim();
    final bodyLower = utf8.decode(response.bodyBytes, allowMalformed: true).toLowerCase();
    final isRateLimited = (code == 403 || code == 429) &&
        (remaining == '0' || bodyLower.contains('rate limit'));
    if (isRateLimited) {
      final resetRaw = (response.headers['x-ratelimit-reset'] ?? '').trim();
      final resetEpoch = int.tryParse(resetRaw);
      if (resetEpoch != null && resetEpoch > 0) {
        final resetAt = DateTime.fromMillisecondsSinceEpoch(
          resetEpoch * 1000,
          isUtc: true,
        ).toLocal();
        final hh = resetAt.hour.toString().padLeft(2, '0');
        final mm = resetAt.minute.toString().padLeft(2, '0');
        return 'GitHub 接口匿名请求已达每小时上限（预计 $hh:$mm 恢复），请稍后重试或登录 GitHub 云同步提升额度';
      }
      return 'GitHub 接口匿名请求已达每小时上限，请稍后重试或登录 GitHub 云同步提升额度';
    }
    return '检查更新失败（HTTP $code）';
  }

  List<AppReleaseInfo>? _parseReleasePayload(dynamic decoded) {
    AppReleaseInfo? parseOne(Map<String, dynamic> map) {
      final parsed = map.containsKey('tag_name')
          ? AppReleaseInfo.fromGitHubReleaseJson(map)
          : AppReleaseInfo.fromManifestJson(map);
      return parsed.version.isEmpty ? null : parsed;
    }

    if (decoded is Map<String, dynamic>) {
      final one = parseOne(decoded);
      return one == null ? const <AppReleaseInfo>[] : <AppReleaseInfo>[one];
    }
    if (decoded is List<dynamic>) {
      final out = <AppReleaseInfo>[];
      for (final item in decoded) {
        if (item is Map<String, dynamic>) {
          final parsed = parseOne(item);
          if (parsed != null) out.add(parsed);
        }
      }
      return out;
    }
    return null;
  }

  /// 检查远端最新版本（严格遵循当前正式版 / 测试版更新通道，桌面端与 Android 均可随时调用）。
  Future<bool> checkForUpdate({bool silent = false}) async {
    if (!_platform.isSupported || _disposed) return false;
    await loadPreferences();
    if (_disposed) return false;
    if (isChecking || isDownloading || isInstalling) return hasUpdate;

    final requestIncludeBeta = _includeBetaUpdates;
    final requestEpoch = _channelEpoch;

    _phase = AppUpdatePhase.checking;
    _lastError = null;
    if (!silent) {
      _statusMessage = requestIncludeBeta
          ? '正在检查最新版本（含测试版通道）...'
          : '正在检查最新正式版...';
    }
    _safeNotify();

    try {
      final candidates = _resolveCandidateUris(includeBeta: requestIncludeBeta);
      http.Response? response;
      Uri? respondedUri;
      Object? lastErr;

      for (var i = 0; i < candidates.length; i++) {
        final uri = candidates[i];
        final isLast = i == candidates.length - 1;
        final key = uri.toString();
        final cachedList = _cachedReleasesByEndpoint[key];
        final cachedEtag = cachedList != null ? _etagByEndpoint[key] : null;
        try {
          final res = await _getWithOptionalAuthRetry(
            uri,
            ifNoneMatch: cachedEtag,
          );
          if (_disposed || _channelEpoch != requestEpoch) {
            return false;
          }
          final usable = res.statusCode == 200 ||
              res.statusCode == 304 ||
              res.statusCode == 404;
          if (usable || isLast) {
            response = res;
            respondedUri = uri;
            break;
          }
        } catch (err) {
          lastErr = err;
          if (isLast) rethrow;
        }
      }

      if (response == null || respondedUri == null) {
        if (lastErr != null) throw lastErr;
        _lastError = '检查更新失败，请稍后重试';
        _phase = hasUpdate ? AppUpdatePhase.available : AppUpdatePhase.error;
        return hasUpdate;
      }

      _lastCheckedAt = DateTime.now();

      if (response.statusCode == 404) {
        _availableRelease = null;
        _downloadedFilePath = null;
        _phase = AppUpdatePhase.upToDate;
        if (!requestIncludeBeta && _currentVersion.isPrerelease) {
          _statusMessage =
              '当前运行测试版 v${_currentVersion.version}，已处于正式版通道；不支持自动降级，将在后续正式版发布后自动推送更新';
        } else {
          _statusMessage = requestIncludeBeta
              ? '暂未发布线上正式版或测试版（当前 ${_currentVersion.displayLabel}）'
              : '暂未发布线上正式版（当前 ${_currentVersion.displayLabel}）';
        }
        return false;
      }

      final cacheKey = respondedUri.toString();
      List<AppReleaseInfo>? parsedList;
      if (response.statusCode == 304) {
        parsedList = _cachedReleasesByEndpoint[cacheKey];
        if (parsedList == null) {
          _lastError = '远端版本缓存不可用，请重试';
          _phase = hasUpdate ? AppUpdatePhase.available : AppUpdatePhase.error;
          return hasUpdate;
        }
      } else if (response.statusCode != 200) {
        _lastError = _formatUpdateHttpError(response);
        _phase = hasUpdate ? AppUpdatePhase.available : AppUpdatePhase.error;
        return hasUpdate;
      } else {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        parsedList = _parseReleasePayload(decoded);
        if (parsedList == null) {
          _lastError = '远端版本数据格式无效';
          _phase = hasUpdate ? AppUpdatePhase.available : AppUpdatePhase.error;
          return hasUpdate;
        }
        _cachedReleasesByEndpoint[cacheKey] = parsedList;
        final etag = response.headers['etag']?.trim();
        if (etag != null && etag.isNotEmpty) {
          _etagByEndpoint[cacheKey] = etag;
        }
      }

      var release = selectCandidateRelease(
        parsedList,
        includePrerelease: requestIncludeBeta,
      );

      // 容错保护：若 /releases/latest 意外返回了未正确勾选 prerelease 标记的 `-beta` 版本，
      // 主动回查 /releases 列表并严格筛出正式版，确保正式版通道绝不推送测试版。
      if (release == null &&
          !requestIncludeBeta &&
          _customUri == null &&
          parsedList.isNotEmpty) {
        final fallbackCandidates = _resolveCandidateUris(includeBeta: true);
        for (final fbUri in fallbackCandidates) {
          try {
            final fallbackRes = await _getWithOptionalAuthRetry(fbUri);
            if (_disposed || _channelEpoch != requestEpoch) {
              return false;
            }
            if (fallbackRes.statusCode == 200) {
              final fallbackDecoded =
                  jsonDecode(utf8.decode(fallbackRes.bodyBytes));
              final fallbackList = _parseReleasePayload(fallbackDecoded);
              if (fallbackList != null) {
                release = selectCandidateRelease(
                  fallbackList,
                  includePrerelease: false,
                );
                break;
              }
            }
          } catch (_) {
            // 继续尝试下一个候选源
          }
        }
      }

      if (release == null) {
        _availableRelease = null;
        _downloadedFilePath = null;
        _phase = AppUpdatePhase.upToDate;
        if (!requestIncludeBeta && _currentVersion.isPrerelease) {
          _statusMessage =
              '当前运行测试版 v${_currentVersion.version}，已切回正式版通道；不支持自动降级，将等待正式版发布后自动更新';
        } else {
          _statusMessage = requestIncludeBeta
              ? '暂未发布可用的线上版本（当前 ${_currentVersion.displayLabel}）'
              : '暂未发布可用的正式版（当前 ${_currentVersion.displayLabel}）';
        }
        return false;
      }

      final cmp = compareSemVer(release.version, _currentVersion.version);
      if (cmp <= 0) {
        _availableRelease = null;
        _downloadedFilePath = null;
        _phase = AppUpdatePhase.upToDate;
        if (!requestIncludeBeta && _currentVersion.isPrerelease) {
          _statusMessage =
              '当前运行测试版 v${_currentVersion.version}，已切回正式版通道；不支持自动降级至旧正式版（${release.displayLabel}），将等待版本号不低于当前测试版的正式版发布后自动更新';
        } else {
          _statusMessage = requestIncludeBeta
              ? '已是最新版本（含测试版通道 · v${_currentVersion.version}）'
              : '已是最新正式版（v${_currentVersion.version}）';
        }
        return false;
      }

      final archs = await _platform.detectArchitectures();
      if (_disposed || _channelEpoch != requestEpoch) {
        return false;
      }
      var matched = selectBestAsset(
        assets: release.assets,
        isWindows: _platform.isWindows,
        isAndroid: _platform.isAndroid,
        architectures: archs,
      );

      // 仅当安装包与校验文件来自受信任 HTTPS 发布源（且已配置公钥时通过 Ed25519 验签），才预填充 SHA-256 摘要
      if (matched != null &&
          isTrustedDownloadUri(Uri.tryParse(matched.downloadUrl))) {
        final verified = await _fetchAndVerifyChecksums(release);
        if (_disposed || _channelEpoch != requestEpoch) {
          return false;
        }
        final expected = (verified.sums?[matched.name] ?? '').trim().toLowerCase();
        if (isValidSha256Hex(expected)) {
          matched = matched.copyWith(sha256: expected);
        }
      }

      if (_disposed || _channelEpoch != requestEpoch) {
        return false;
      }

      final keepDownloaded = _availableRelease?.tagName == release.tagName &&
          _downloadedFilePath != null;
      _availableRelease = release.copyWith(matchedAsset: matched);
      if (keepDownloaded) {
        _phase = AppUpdatePhase.readyToInstall;
        _statusMessage = _platform.isWindows
            ? '更新包已就绪，点击即可自动替换并重启'
            : 'APK 安装包已就绪，点击即可调起系统安装';
      } else {
        _downloadedFilePath = null;
        _phase = AppUpdatePhase.available;
        _statusMessage = release.isPrerelease
            ? '发现测试版更新 ${release.displayLabel}'
            : '发现正式版更新 ${release.displayLabel}';
      }
      _lastError = null;
      return true;
    } catch (e) {
      if (_disposed || _channelEpoch != requestEpoch) {
        return false;
      }
      _lastCheckedAt = DateTime.now();
      _lastError = '检查更新异常：$e';
      _phase = hasUpdate ? AppUpdatePhase.available : AppUpdatePhase.error;
      return hasUpdate;
    } finally {
      if (!_disposed && _channelEpoch == requestEpoch) {
        _safeNotify();
      }
    }
  }

  /// 取消正在进行的更新包下载。
  void cancelDownload() {
    if (!isDownloading) return;
    _cancelRequested = true;
    _statusMessage = '正在取消下载...';
    _safeNotify();
  }

  Future<void> _deleteTempFileSafely(String path) async {
    if (path.isEmpty) return;
    try {
      await _platform.deleteTempFile(path);
    } catch (_) {
      // 忽略清理异常，不影响取消或错误提示
    }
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

    final assetUri = Uri.tryParse(asset.downloadUrl);
    if (!isTrustedDownloadUri(assetUri)) {
      _lastError = '更新包下载地址不受信任（仅允许受信任 HTTPS 发布源），已拒绝下载';
      _phase = AppUpdatePhase.error;
      _safeNotify();
      return false;
    }

    final requestEpoch = _channelEpoch;
    _cancelRequested = false;
    _downloadedBytes = 0;
    _totalBytes = asset.sizeBytes;
    _downloadedFilePath = null;
    _lastError = null;
    _phase = AppUpdatePhase.verifying;
    _statusMessage = _signingKeyConfig.configured
        ? '正在验证数字签名并获取校验清单...'
        : '正在获取安装包校验清单...';
    _safeNotify();

    String? downloadedPath;
    try {
      // 1. 先验签校验清单（或拉取受信任 HTTPS 校验清单），再下载安装包，避免未通过校验时浪费流量与磁盘。
      final verified = await _fetchAndVerifyChecksums(release);
      if (_disposed || _channelEpoch != requestEpoch) {
        return false;
      }
      if (_cancelRequested) {
        _phase = _availableRelease != null
            ? AppUpdatePhase.available
            : AppUpdatePhase.idle;
        _statusMessage = '已取消下载';
        _safeNotify();
        return false;
      }
      if (verified.sums == null) {
        _lastError = verified.error ?? '未能验证安装包数字签名与校验清单，已拒绝下载以保障安全';
        _phase = AppUpdatePhase.error;
        _safeNotify();
        return false;
      }

      final expectedSha = (verified.sums![asset.name] ?? '').trim().toLowerCase();
      if (!isValidSha256Hex(expectedSha)) {
        _lastError = '未能获取有效的安装包 SHA-256 校验值，已拒绝下载以保障安全';
        _phase = AppUpdatePhase.error;
        _safeNotify();
        return false;
      }

      final manifestSha = asset.sha256?.trim().toLowerCase() ?? '';
      if (manifestSha.isNotEmpty && manifestSha != expectedSha) {
        _lastError = '安装包 SHA-256 校验值与签名清单不一致，已拒绝下载以保障安全';
        _phase = AppUpdatePhase.error;
        _safeNotify();
        return false;
      }

      // 2. 校验清单通过后再流式下载安装包。
      _phase = AppUpdatePhase.downloading;
      _statusMessage = '正在下载 ${asset.name}...';
      _safeNotify();

      final path = await _platform.downloadToTempFile(
        client: _httpClient,
        url: assetUri!,
        versionTag: release.tagName,
        fileName: asset.name,
        onProgress: (received, total) {
          if (_disposed || _channelEpoch != requestEpoch) return;
          _downloadedBytes = received;
          if (total > 0) _totalBytes = total;
          _safeNotify();
        },
        isCancelled: () =>
            _cancelRequested || _disposed || _channelEpoch != requestEpoch,
        validateUri: isTrustedDownloadUri,
      );
      downloadedPath = path;

      if (_disposed || _channelEpoch != requestEpoch) {
        await _deleteTempFileSafely(path);
        return false;
      }
      if (_cancelRequested) {
        await _deleteTempFileSafely(path);
        _phase = _availableRelease != null
            ? AppUpdatePhase.available
            : AppUpdatePhase.idle;
        _statusMessage = '已取消下载';
        _safeNotify();
        return false;
      }

      // 3. 校验已下载安装包的 SHA-256 摘要。
      _phase = AppUpdatePhase.verifying;
      _statusMessage = '正在校验安装包完整性 (SHA-256)...';
      _safeNotify();

      final actualSha =
          (await _platform.computeFileSha256(path)).trim().toLowerCase();
      if (_disposed || _channelEpoch != requestEpoch) {
        await _deleteTempFileSafely(path);
        return false;
      }
      if (_cancelRequested) {
        await _deleteTempFileSafely(path);
        _phase = _availableRelease != null
            ? AppUpdatePhase.available
            : AppUpdatePhase.idle;
        _statusMessage = '已取消下载';
        _safeNotify();
        return false;
      }
      if (actualSha != expectedSha) {
        await _deleteTempFileSafely(path);
        _lastError = '安装包 SHA-256 校验失败，请重试下载';
        _phase = AppUpdatePhase.error;
        _safeNotify();
        return false;
      }

      if (_disposed || _channelEpoch != requestEpoch) {
        await _deleteTempFileSafely(path);
        return false;
      }
      if (_cancelRequested) {
        await _deleteTempFileSafely(path);
        _phase = _availableRelease != null
            ? AppUpdatePhase.available
            : AppUpdatePhase.idle;
        _statusMessage = '已取消下载';
        _safeNotify();
        return false;
      }

      _downloadedFilePath = path;
      _phase = AppUpdatePhase.readyToInstall;
      _statusMessage = _platform.isWindows
          ? '更新包已就绪，点击即可自动替换并重启'
          : 'APK 安装包已就绪，点击即可调起系统安装';
      _safeNotify();
      return true;
    } catch (e) {
      if (downloadedPath != null) {
        await _deleteTempFileSafely(downloadedPath);
      }
      if (_disposed || _channelEpoch != requestEpoch) {
        return false;
      }
      if (_cancelRequested) {
        _phase = _availableRelease != null
            ? AppUpdatePhase.available
            : AppUpdatePhase.idle;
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
        // 交接给系统安装器/外部替换脚本后恢复为 readyToInstall：
        // Windows 端会在约 220ms 后自行退出进程；Android 端若用户在系统安装器点取消返回，
        // 界面不会永久锁死在“安装中...”，仍可重试或切换更新通道。
        _phase = AppUpdatePhase.readyToInstall;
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

  static bool isAllowedExternalHttpUri(Uri uri) =>
      (uri.scheme == 'http' || uri.scheme == 'https') && uri.host.isNotEmpty;

  Future<bool> openReleasePage() async {
    final raw = _availableRelease?.htmlUrl.trim() ?? '';
    final uri = raw.isNotEmpty
        ? Uri.tryParse(raw)
        : Uri.parse('https://github.com/$_repository/releases');
    if (uri == null || !isAllowedExternalHttpUri(uri)) return false;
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
