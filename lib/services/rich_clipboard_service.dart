import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;

import 'android_platform_bridge.dart';
import 'rich_clipboard_platform_web.dart'
    if (dart.library.io) 'rich_clipboard_platform_io.dart' as platform;

/// 从系统剪贴板读取的富文本载荷（支持纯文本、`CF_HTML` 与 `MathML`）。
class RichClipboardPayload {
  const RichClipboardPayload({
    this.plainText,
    this.html,
    this.mathml,
  });

  final String? plainText;
  final String? html;
  final String? mathml;

  bool get hasPlainText => plainText != null && plainText!.trim().isNotEmpty;
  bool get hasHtml => html != null && html!.trim().isNotEmpty;
  bool get hasMathMl => mathml != null && mathml!.trim().isNotEmpty;
  bool get isEmpty => !hasPlainText && !hasHtml && !hasMathMl;
}

/// 跨平台富剪贴板读取服务：
/// - Windows：通过原生 Win32 `MethodChannel("exmind/clipboard")` 读取
///   `CF_UNICODETEXT`、`HTML Format`（含 Word OMML 条件注释）与 `MathML`；
/// - Android：通过 `AndroidPlatformBridge.readRichClipboard` 读取纯文本与 `htmlText`；
/// - Web / 其他平台：回退为标准 `Clipboard.getData(Clipboard.kTextPlain)`。
class RichClipboardService {
  RichClipboardService._();

  static const String channelName = 'exmind/clipboard';
  static const MethodChannel _winChannel = MethodChannel(channelName);

  static final RichClipboardService instance = RichClipboardService._();

  Future<RichClipboardPayload> Function()? _readerOverride;
  bool _winChannelAvailable = true;

  @visibleForTesting
  void setReaderOverride(Future<RichClipboardPayload> Function()? reader) {
    _readerOverride = reader;
  }

  bool _isRunningUnderTestBinding() {
    try {
      return WidgetsBinding.instance.runtimeType.toString().contains('Test');
    } catch (_) {
      return false;
    }
  }

  Future<RichClipboardPayload> read() async {
    final override = _readerOverride;
    if (override != null) {
      return override();
    }

    final useNativeChannels = !_isRunningUnderTestBinding();

    if (useNativeChannels &&
        _winChannelAvailable &&
        !kIsWeb &&
        platform.isNativeWindowsHost) {
      try {
        final raw = await _winChannel.invokeMethod<Map<Object?, Object?>>(
          'readRichClipboard',
        );
        if (raw != null && raw.isNotEmpty) {
          return RichClipboardPayload(
            plainText: raw['plainText'] is String
                ? raw['plainText'] as String
                : null,
            html: raw['html'] is String ? raw['html'] as String : null,
            mathml: raw['mathml'] is String ? raw['mathml'] as String : null,
          );
        }
      } on MissingPluginException {
        _winChannelAvailable = false;
      } on PlatformException {
        // 回退到标准剪贴板
      }
    }

    if (useNativeChannels && AndroidPlatformBridge.isAndroid) {
      final raw = await AndroidPlatformBridge.readRichClipboard();
      if (raw.isNotEmpty) {
        return RichClipboardPayload(
          plainText: raw['plainText'],
          html: raw['html'],
        );
      }
    }

    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      return RichClipboardPayload(plainText: data?.text);
    } catch (_) {
      return const RichClipboardPayload();
    }
  }
}
