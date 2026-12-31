import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart'
    show
        ChangeNotifier,
        FlutterError,
        FlutterErrorDetails,
        TargetPlatform,
        defaultTargetPlatform,
        kIsWeb;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'app_release_update_service.dart';
import 'app_version_info.dart';

/// 隐私安全的匿名版本心跳与脱敏未捕获异常上报服务。
///
/// 仅在非本地开发构建（或测试显式允许）且用户未关闭开关时工作；
/// 绝不包含导图内容、文件路径用户名、账号凭证或 URL 查询参数。
class TelemetryService extends ChangeNotifier {
  TelemetryService({
    http.Client? client,
    Uri? baseUri,
    AppVersionInfo? versionInfo,
    this._platformOverride,
    this._osVersionOverride,
    this._localeOverride,
    DateTime Function()? clock,
    this.allowInDevBuildForTest = false,
    this.heartbeatDelay = const Duration(seconds: 3),
  })  : _client = client ?? http.Client(),
        _ownsClient = client == null,
        _baseUri = baseUri ?? Uri.parse(defaultBaseUrl),
        _versionInfo = versionInfo ?? AppVersionInfo.current,
        _clock = clock ?? DateTime.now;

  static final TelemetryService instance = TelemetryService();

  static const String defaultBaseUrl = 'https://exmind.hljup.cn';
  static const String enabledPrefsKey = 'exmind.telemetry.enabled';
  static const String installIdPrefsKey = 'exmind.telemetry.installId';
  static const String lastHeartbeatKeyPrefsKey =
      'exmind.telemetry.lastHeartbeatKey';

  static const int _maxErrorsPerSession = 10;
  static const int _maxContextEntries = 12;
  static const int _maxContextValueLength = 200;
  static const Duration _requestTimeout = Duration(seconds: 8);
  static const Duration _errorDedupWindow = Duration(minutes: 5);
  static const Uuid _uuid = Uuid();

  static final RegExp _winUserPathPattern = RegExp(
    r'([A-Za-z]:\\Users\\)[^\\/\r\n"\x27<>|:*?]+(\\)',
    caseSensitive: false,
  );
  static final RegExp _winUserSlashPathPattern = RegExp(
    r'([A-Za-z]:/Users/)[^\\/\r\n"\x27<>|:*?]+(/)',
    caseSensitive: false,
  );
  static final RegExp _macUserPathPattern = RegExp(
    r'(/Users/)[^/\r\n"\x27:]+(/)',
  );
  static final RegExp _linuxUserPathPattern = RegExp(
    r'(/home/)[^/\r\n"\x27:]+(/)',
  );
  static final RegExp _urlQueryPattern = RegExp(
    r'(https?://[^\s?#"\x27<>)]+)\?[^\s#"\x27<>)]*',
    caseSensitive: false,
  );
  static final RegExp _bearerTokenPattern = RegExp(
    r'Bearer\s+[A-Za-z0-9\-._~+/]+=*',
    caseSensitive: false,
  );
  static final RegExp _githubPatPattern = RegExp(r'\bgithub_pat_[A-Za-z0-9_]+');
  static final RegExp _githubTokenPattern = RegExp(r'\bgh[pousr]_[A-Za-z0-9_]+');
  static final RegExp _skTokenPattern = RegExp(r'\bsk-[A-Za-z0-9_\-]{6,}');
  static final RegExp _emailPattern = RegExp(
    r'\b[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}\b',
  );

  final http.Client _client;
  final bool _ownsClient;
  final Uri _baseUri;
  final AppVersionInfo _versionInfo;
  final String? _platformOverride;
  final String? _osVersionOverride;
  final String? _localeOverride;
  final DateTime Function() _clock;
  final bool allowInDevBuildForTest;
  final Duration heartbeatDelay;

  AppUpdateChannel Function()? _channelProvider;
  Future<void>? _loadFuture;
  Timer? _heartbeatTimer;

  bool _enabled = true;
  bool _enabledManuallySet = false;
  bool _started = false;
  bool _disposed = false;
  bool _heartbeatInFlight = false;
  String _installId = '';
  String _lastHeartbeatKey = '';
  int _sentErrorsThisSession = 0;
  final Map<String, DateTime> _recentErrorTimestamps = <String, DateTime>{};

  void Function(FlutterErrorDetails details)? _previousFlutterError;
  void Function(FlutterErrorDetails details)? _installedFlutterError;
  bool Function(Object error, StackTrace stack)? _previousPlatformError;
  bool Function(Object error, StackTrace stack)? _installedPlatformError;

  bool get enabled => _enabled;

  bool get shouldReport =>
      _enabled && (allowInDevBuildForTest || !_versionInfo.isDevBuild);

  String get installId => _installId;

  String get platformName =>
      _platformOverride ??
      (kIsWeb
          ? 'web'
          : switch (defaultTargetPlatform) {
              TargetPlatform.windows => 'windows',
              TargetPlatform.android => 'android',
              TargetPlatform.macOS => 'macos',
              TargetPlatform.linux => 'linux',
              TargetPlatform.iOS => 'ios',
              _ => 'unknown',
            });

  String get _osVersion =>
      _osVersionOverride ?? (kIsWeb ? 'web' : defaultTargetPlatform.name);

  String get _locale {
    if (_localeOverride != null) return _localeOverride;
    try {
      return PlatformDispatcher.instance.locale.toLanguageTag();
    } catch (_) {
      return '';
    }
  }

  String get _normalizedVersion => _versionInfo.normalizedVersion.isNotEmpty
      ? _versionInfo.normalizedVersion
      : _versionInfo.version;

  String get _resolvedChannel =>
      _channelProvider?.call().name ??
      (_versionInfo.isPrerelease ? 'beta' : 'stable');

  /// 对错误文本、堆栈与附加上下文执行脱敏与长度截断。
  static String sanitizeText(String raw, {int maxLength = 400}) {
    if (maxLength <= 0 || raw.isEmpty) return '';
    var text = raw;
    text = text.replaceAllMapped(
      _winUserPathPattern,
      (m) => '${m.group(1)}<user>${m.group(2)}',
    );
    text = text.replaceAllMapped(
      _winUserSlashPathPattern,
      (m) => '${m.group(1)}<user>${m.group(2)}',
    );
    text = text.replaceAllMapped(
      _macUserPathPattern,
      (m) => '${m.group(1)}<user>${m.group(2)}',
    );
    text = text.replaceAllMapped(
      _linuxUserPathPattern,
      (m) => '${m.group(1)}<user>${m.group(2)}',
    );
    text = text.replaceAllMapped(
      _urlQueryPattern,
      (m) => '${m.group(1)}?<redacted>',
    );
    text = text.replaceAll(_bearerTokenPattern, 'Bearer <redacted>');
    text = text.replaceAll(_githubPatPattern, '<redacted>');
    text = text.replaceAll(_githubTokenPattern, '<redacted>');
    text = text.replaceAll(_skTokenPattern, '<redacted>');
    text = text.replaceAll(_emailPattern, '<email>');
    if (text.length > maxLength) {
      return text.substring(0, maxLength);
    }
    return text;
  }

  /// 初始化匿名遥测并挂载未捕获异常监听器（幂等）。
  Future<void> start({
    required AppUpdateChannel Function() channelProvider,
  }) async {
    if (_disposed || _started) return;
    _started = true;
    _channelProvider = channelProvider;

    await _ensureLoaded();
    if (_disposed) return;

    if (shouldReport) {
      await _ensureInstallId();
      if (_disposed) return;
    }

    _installErrorHandlers();

    if (heartbeatDelay == Duration.zero) {
      await maybeSendHeartbeat();
    } else {
      _heartbeatTimer?.cancel();
      _heartbeatTimer = Timer(heartbeatDelay, () {
        _heartbeatTimer = null;
        if (_disposed) return;
        unawaited(maybeSendHeartbeat());
      });
    }
  }

  void _installErrorHandlers() {
    _previousFlutterError = FlutterError.onError;
    void onFlutterError(FlutterErrorDetails details) {
      _previousFlutterError?.call(details);
      if (_disposed) return;
      unawaited(
        reportError(
          details.exception,
          details.stack,
          source: 'flutter_error',
          context: <String, Object?>{'library': details.library ?? ''},
        ),
      );
    }

    _installedFlutterError = onFlutterError;
    FlutterError.onError = onFlutterError;

    _previousPlatformError = PlatformDispatcher.instance.onError;
    bool onPlatformError(Object error, StackTrace stack) {
      if (!_disposed) {
        unawaited(
          reportError(error, stack, source: 'platform_error'),
        );
      }
      return _previousPlatformError?.call(error, stack) ?? false;
    }

    _installedPlatformError = onPlatformError;
    PlatformDispatcher.instance.onError = onPlatformError;
  }

  Future<void> _ensureLoaded() {
    final existing = _loadFuture;
    if (existing != null) return existing;
    final future = _loadFromPrefs();
    _loadFuture = future;
    return future;
  }

  Future<void> _loadFromPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedEnabled = prefs.getBool(enabledPrefsKey);
      if (savedEnabled != null && !_enabledManuallySet) {
        final changed = _enabled != savedEnabled;
        _enabled = savedEnabled;
        if (changed) _safeNotify();
      }
      _installId = prefs.getString(installIdPrefsKey) ?? '';
      _lastHeartbeatKey = prefs.getString(lastHeartbeatKeyPrefsKey) ?? '';
    } catch (_) {
      // 读取偏好失败时安全保持默认值
    }
  }

  Future<String> _ensureInstallId() async {
    if (_installId.isNotEmpty) return _installId;
    final generated = _uuid.v4();
    _installId = generated;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(installIdPrefsKey, generated);
    } catch (_) {
      // 忽略持久化失败，仅本次会话使用内存随机标识
    }
    return generated;
  }

  /// 开启或关闭匿名版本统计与脱敏崩溃日志上报。
  Future<void> setEnabled(bool value) async {
    if (_disposed) return;
    _enabledManuallySet = true;
    final changed = _enabled != value;
    _enabled = value;
    if (changed) _safeNotify();

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(enabledPrefsKey, value);
    } catch (_) {
      // 忽略持久化异常，不阻断内存状态切换
    }

    if (value && !_disposed) {
      unawaited(maybeSendHeartbeat());
    }
  }

  /// 按 `UTC日期|版本|更新通道` 去重发送匿名版本心跳。
  Future<bool> maybeSendHeartbeat({bool force = false}) async {
    await _ensureLoaded();
    if (_disposed || !shouldReport || _heartbeatInFlight) return false;

    final nowUtc = _clock().toUtc();
    final utcDay = '${nowUtc.year.toString().padLeft(4, '0')}-'
        '${nowUtc.month.toString().padLeft(2, '0')}-'
        '${nowUtc.day.toString().padLeft(2, '0')}';
    final version = _normalizedVersion;
    final channel = _resolvedChannel;
    final key = '$utcDay|$version|$channel';
    if (!force && key == _lastHeartbeatKey) return false;

    _heartbeatInFlight = true;
    try {
      final id = await _ensureInstallId();
      if (_disposed || !shouldReport) return false;

      final response = await _client
          .post(
            _baseUri.resolve('/api/telemetry/heartbeat'),
            headers: const <String, String>{
              'Content-Type': 'application/json; charset=utf-8',
            },
            body: jsonEncode(<String, Object?>{
              'installId': id,
              'version': version,
              'buildId': _versionInfo.buildId,
              'platform': platformName,
              'osVersion': _osVersion,
              'channel': channel,
              'locale': _locale,
            }),
          )
          .timeout(_requestTimeout);

      if (response.statusCode == 200) {
        _lastHeartbeatKey = key;
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(lastHeartbeatKeyPrefsKey, key);
        } catch (_) {
          // 忽略持久化异常
        }
        return true;
      }
      return false;
    } catch (_) {
      return false;
    } finally {
      _heartbeatInFlight = false;
    }
  }

  /// 脱敏、去重并限流上报未捕获异常。
  Future<bool> reportError(
    Object error,
    StackTrace? stack, {
    String source = 'app',
    Map<String, Object?>? context,
  }) async {
    await _ensureLoaded();
    if (_disposed || !shouldReport) return false;
    if (_sentErrorsThisSession >= _maxErrorsPerSession) return false;

    final errorType = error.runtimeType.toString();
    final message = sanitizeText(error.toString(), maxLength: 500);
    final sanitizedStack =
        stack == null ? '' : sanitizeText(stack.toString(), maxLength: 4000);
    final dedupPrefix = message.substring(0, math.min(message.length, 160));
    final dedupKey = '$source|$errorType|$dedupPrefix';

    final now = _clock();
    final previous = _recentErrorTimestamps[dedupKey];
    if (previous != null) {
      final elapsed = now.difference(previous);
      if (elapsed >= Duration.zero && elapsed < _errorDedupWindow) {
        return false;
      }
    }

    final id = await _ensureInstallId();
    if (_disposed || !shouldReport) return false;
    if (_sentErrorsThisSession >= _maxErrorsPerSession) return false;
    final afterIdPrevious = _recentErrorTimestamps[dedupKey];
    if (afterIdPrevious != null) {
      final elapsed = now.difference(afterIdPrevious);
      if (elapsed >= Duration.zero && elapsed < _errorDedupWindow) {
        return false;
      }
    }

    final sanitizedContext = <String, String>{};
    if (context != null) {
      for (final entry in context.entries) {
        if (sanitizedContext.length >= _maxContextEntries) break;
        final safeKey = sanitizeText(entry.key, maxLength: 64);
        if (safeKey.isEmpty) continue;
        final rawValue = entry.value;
        sanitizedContext[safeKey] = rawValue == null
            ? ''
            : sanitizeText(
                rawValue.toString(),
                maxLength: _maxContextValueLength,
              );
      }
    }

    _sentErrorsThisSession++;
    _recentErrorTimestamps[dedupKey] = now;

    try {
      final response = await _client
          .post(
            _baseUri.resolve('/api/telemetry/error'),
            headers: const <String, String>{
              'Content-Type': 'application/json; charset=utf-8',
            },
            body: jsonEncode(<String, Object?>{
              'installId': id,
              'version': _normalizedVersion,
              'buildId': _versionInfo.buildId,
              'platform': platformName,
              'osVersion': _osVersion,
              'channel': _resolvedChannel,
              'source': source,
              'errorType': errorType,
              'message': message,
              'stack': sanitizedStack,
              'context': sanitizedContext,
            }),
          )
          .timeout(_requestTimeout);
      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (_) {
      return false;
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
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    if (_installedFlutterError != null &&
        identical(FlutterError.onError, _installedFlutterError)) {
      FlutterError.onError = _previousFlutterError;
    }
    if (_installedPlatformError != null &&
        identical(PlatformDispatcher.instance.onError, _installedPlatformError)) {
      PlatformDispatcher.instance.onError = _previousPlatformError;
    }
    if (_ownsClient) {
      _client.close();
    }
    super.dispose();
  }
}
