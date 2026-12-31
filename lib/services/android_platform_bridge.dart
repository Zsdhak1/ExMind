import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'rich_clipboard_platform_web.dart'
    if (dart.library.io) 'rich_clipboard_platform_io.dart' as platform;

/// Android 原生系统能力通道（通过 `MainActivity.kt` 提供，零额外第三方插件依赖）：
/// - 系统浏览器打开链接（支撑 GitHub OAuth 登录与外部附件链接）
/// - `exmind://auth/...` OAuth 回调 Deep Link 监听
/// - Storage Access Framework（SAF）选择图片与文件、导出保存文件
/// - FileProvider 安全调起第三方应用打开附件与安装 APK 更新包
/// - 读取设备支持的 CPU ABI 列表（支撑多架构精准匹配 APK 更新）
class AndroidPlatformBridge {
  const AndroidPlatformBridge._();

  static const MethodChannel _channel = MethodChannel('exmind/android_platform');
  static final StreamController<Uri> _oauthCallbackController =
      StreamController<Uri>.broadcast();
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
      }
      return null;
    });
  }

  /// Android `exmind://auth/...` 回调事件流（用于在浏览器授权完成后立即触发凭证领取）。
  static Stream<Uri> get oauthCallbackUris {
    _ensureMethodCallHandler();
    return _oauthCallbackController.stream;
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

  static bool get isAndroid => !kIsWeb && platform.isNativeAndroidHost;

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
