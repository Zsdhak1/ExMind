import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'file_path_security.dart';

/// 通过 Android 系统分享面板传入 ExMind 的单个本地文件条目。
class AndroidSharedFile {
  const AndroidSharedFile({
    required this.name,
    required this.path,
    this.mimeType = '',
    this.sizeBytes,
  });

  final String name;
  final String path;
  final String mimeType;
  final int? sizeBytes;
}

/// 通过 Android `ACTION_SEND` / `ACTION_SEND_MULTIPLE` 传入 ExMind 的分享载荷。
class AndroidSharedPayload {
  const AndroidSharedPayload({
    this.text = '',
    this.subject = '',
    this.mimeType = '',
    this.files = const <AndroidSharedFile>[],
  });

  final String text;
  final String subject;
  final String mimeType;
  final List<AndroidSharedFile> files;

  bool get isEmpty =>
      text.trim().isEmpty && subject.trim().isEmpty && files.isEmpty;

  /// 解析并校验原生层传入的分享 Map（通过 [FilePathSecurity] 过滤危险路径与超大文件）。
  static AndroidSharedPayload? fromChannelMap(
    Map<Object?, Object?> raw, {
    int maxFileSizeBytes = AndroidPlatformBridge.maxSharedFileSizeBytes,
  }) {
    final text = (raw['text'] as String? ?? '').trim();
    final subject = (raw['subject'] as String? ?? '').trim();
    final mimeType = (raw['mimeType'] as String? ?? '').trim();
    final rawFiles = raw['files'];
    final safeFiles = <AndroidSharedFile>[];
    if (rawFiles is List) {
      for (final entry in rawFiles) {
        if (entry is! Map) continue;
        final rawPath = (entry['path'] as String? ?? '').trim();
        if (rawPath.isEmpty) continue;
        final pathSegments = rawPath.split(RegExp(r'[/\\]'));
        if (pathSegments.any((seg) => seg == '..')) continue;
        final readCheck = FilePathSecurity.validateLocalPathForRead(rawPath);
        if (!readCheck.isAllowed) continue;
        if (FilePathSecurity.isBlockedExecutablePath(rawPath)) continue;

        final rawSize = entry['sizeBytes'];
        final sizeBytes = rawSize is int
            ? rawSize
            : (rawSize is num ? rawSize.toInt() : null);
        if (sizeBytes != null && (sizeBytes < 0 || sizeBytes > maxFileSizeBytes)) {
          continue;
        }

        final rawName = (entry['name'] as String? ?? '').trim();
        final fallbackName = rawPath.split('/').last;
        final safeName = FilePathSecurity.sanitizeOnlineOpenFileName(
          rawName.isEmpty ? fallbackName : rawName,
        );
        if (safeName.isEmpty ||
            FilePathSecurity.isBlockedExecutablePath(safeName)) {
          continue;
        }

        safeFiles.add(
          AndroidSharedFile(
            name: safeName,
            path: rawPath,
            mimeType: (entry['mimeType'] as String? ?? '').trim(),
            sizeBytes: sizeBytes,
          ),
        );
      }
    }

    final payload = AndroidSharedPayload(
      text: text,
      subject: subject,
      mimeType: mimeType,
      files: List<AndroidSharedFile>.unmodifiable(safeFiles),
    );
    return payload.isEmpty ? null : payload;
  }
}

/// Android 原生系统能力通道（通过 `MainActivity.kt` 提供，零额外第三方插件依赖）：
/// - 系统浏览器打开链接（支撑 GitHub OAuth 登录与外部附件链接）
/// - `exmind://auth/...` OAuth 回调 Deep Link 监听
/// - `ACTION_SEND` / `ACTION_SEND_MULTIPLE` 系统分享面板内容接入
/// - Storage Access Framework（SAF）选择图片与文件、导出保存文件
/// - FileProvider 安全调起第三方应用打开附件与安装 APK 更新包
/// - 读取设备支持的 CPU ABI 列表（支撑多架构精准匹配 APK 更新）
class AndroidPlatformBridge {
  const AndroidPlatformBridge._();

  static const int maxSharedFileSizeBytes = 25 * 1024 * 1024;
  static const MethodChannel _channel = MethodChannel('exmind/android_platform');
  static final StreamController<Uri> _oauthCallbackController =
      StreamController<Uri>.broadcast();
  static final StreamController<AndroidSharedPayload>
      _sharedPayloadController =
      StreamController<AndroidSharedPayload>.broadcast();
  static bool _handlerRegistered = false;

  static void _ensureMethodCallHandler() {
    if (_handlerRegistered || !isAndroid) return;
    _handlerRegistered = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onOAuthCallbackUri') {
        final raw = call.arguments?.toString().trim() ?? '';
        final parsed = Uri.tryParse(raw);
        if (parsed != null && parsed.scheme == 'exmind') {
          _oauthCallbackController.add(parsed);
        }
      } else if (call.method == 'onSharedPayload') {
        final raw = call.arguments;
        if (raw is Map<Object?, Object?>) {
          final parsed = AndroidSharedPayload.fromChannelMap(raw);
          if (parsed != null) {
            _sharedPayloadController.add(parsed);
          }
        }
      }
      return null;
    });
  }

  /// Android `exmind://auth/...` 回调事件流（用于在浏览器授权完成后立即触发凭证领取）。
  static Stream<Uri> get oauthCallbackUris {
    _ensureMethodCallHandler();
    return _oauthCallbackController.stream;
  }

  /// Android 系统分享面板传入的实时事件流（热启动 `onNewIntent` 触发）。
  static Stream<AndroidSharedPayload> get sharedPayloads {
    _ensureMethodCallHandler();
    return _sharedPayloadController.stream;
  }

  /// 消费应用冷启动期间收到的系统分享载荷队列。
  static Future<List<AndroidSharedPayload>> consumePendingSharedPayloads() async {
    if (!isAndroid) return const <AndroidSharedPayload>[];
    _ensureMethodCallHandler();
    try {
      final raw = await _channel.invokeMethod<List<Object?>>(
        'consumePendingSharedPayloads',
      );
      if (raw == null || raw.isEmpty) {
        return const <AndroidSharedPayload>[];
      }
      final results = <AndroidSharedPayload>[];
      for (final item in raw) {
        if (item is Map<Object?, Object?>) {
          final parsed = AndroidSharedPayload.fromChannelMap(item);
          if (parsed != null) {
            results.add(parsed);
          }
        }
      }
      return results;
    } on MissingPluginException {
      return const <AndroidSharedPayload>[];
    } on PlatformException {
      return const <AndroidSharedPayload>[];
    }
  }

  @visibleForTesting
  static void resetHandlerForTest() {
    _handlerRegistered = false;
  }

  /// 消费应用在恢复前台瞬间收到的最近一次 `exmind://auth/...` 回调 URI。
  static Future<Uri?> consumePendingOAuthCallbackUri() async {
    if (!isAndroid) return null;
    _ensureMethodCallHandler();
    try {
      final raw = await _channel.invokeMethod<String>(
        'consumePendingOAuthCallbackUri',
      );
      if (raw == null || raw.trim().isEmpty) return null;
      return Uri.tryParse(raw.trim());
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  static bool get isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<bool> openExternalUrl(String url) async {
    if (!isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>(
            'openExternalUrl',
            <String, Object?>{'url': url},
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// 调用 Android SAF 选择一个或多个文件，并复制到应用私有目录返回可读本地路径列表。
  static Future<List<({String name, String path, String mimeType})>> pickFiles({
    required List<String> mimeTypes,
    bool allowMultiple = true,
    String targetSubdir = 'attachments',
  }) async {
    if (!isAndroid) {
      return const <({String name, String path, String mimeType})>[];
    }
    try {
      final raw = await _channel.invokeMethod<List<Object?>>(
        'pickFiles',
        <String, Object?>{
          'mimeTypes': mimeTypes,
          'allowMultiple': allowMultiple,
          'targetSubdir': targetSubdir,
        },
      );
      if (raw == null || raw.isEmpty) {
        return const <({String name, String path, String mimeType})>[];
      }
      final results = <({String name, String path, String mimeType})>[];
      for (final item in raw) {
        if (item is Map) {
          final name = (item['name'] as String? ?? '').trim();
          final path = (item['path'] as String? ?? '').trim();
          final mime = (item['mimeType'] as String? ?? '').trim();
          if (path.isNotEmpty) {
            results.add((
              name: name.isEmpty ? path.split('/').last : name,
              path: path,
              mimeType: mime,
            ));
          }
        }
      }
      return results;
    } on MissingPluginException {
      return const <({String name, String path, String mimeType})>[];
    } on PlatformException {
      return const <({String name, String path, String mimeType})>[];
    }
  }

  /// 调用 Android SAF 创建文档并将暂存文件写入用户选择的位置。
  static Future<String?> saveFile({
    required String suggestedName,
    required String mimeType,
    required String sourcePath,
  }) async {
    if (!isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>(
        'saveFile',
        <String, Object?>{
          'suggestedName': suggestedName,
          'mimeType': mimeType,
          'sourcePath': sourcePath,
        },
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// 读取系统剪贴板中的纯文本与 HTML（供 Word/网页富文本粘贴转换 Markdown 使用）。
  static Future<Map<String, String?>> readRichClipboard() async {
    if (!isAndroid) return const <String, String?>{};
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
        'readRichClipboard',
      );
      if (raw == null || raw.isEmpty) {
        return const <String, String?>{};
      }
      return <String, String?>{
        if (raw['plainText'] is String) 'plainText': raw['plainText'] as String,
        if (raw['html'] is String) 'html': raw['html'] as String,
      };
    } on MissingPluginException {
      return const <String, String?>{};
    } on PlatformException {
      return const <String, String?>{};
    }
  }

  /// 通过 FileProvider 调起系统默认程序打开本地附件。
  static Future<bool> openLocalFile({
    required String path,
    String mimeType = '*/*',
  }) async {
    if (!isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>(
            'openLocalFile',
            <String, Object?>{'path': path, 'mimeType': mimeType},
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// 获取当前设备按优先级排列的 CPU ABI 列表（如 `['arm64-v8a', 'armeabi-v7a']`）。
  static Future<List<String>> getSupportedAbis() async {
    if (!isAndroid) return const <String>[];
    try {
      final raw = await _channel.invokeMethod<List<Object?>>('getSupportedAbis');
      if (raw == null) return const <String>[];
      return raw
          .whereType<String>()
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList(growable: false);
    } on MissingPluginException {
      return const <String>[];
    } on PlatformException {
      return const <String>[];
    }
  }

  /// 调起 Android 系统包安装器安装已下载的 APK 更新包。
  static Future<({bool launched, String? message})> installApk(
    String apkPath,
  ) async {
    if (!isAndroid) {
      return (launched: false, message: '仅支持在 Android 设备安装 APK');
    }
    try {
      final res = await _channel.invokeMethod<Map<Object?, Object?>>(
        'installApk',
        <String, Object?>{'path': apkPath},
      );
      if (res == null) {
        return (launched: false, message: '无法调起系统安装器');
      }
      return (
        launched: res['launched'] == true,
        message: res['message'] as String?,
      );
    } on MissingPluginException {
      return (launched: false, message: '当前环境未注册 Android 安装通道');
    } on PlatformException catch (e) {
      return (launched: false, message: e.message ?? '调起系统安装器失败');
    }
  }
}
