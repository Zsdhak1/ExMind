import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, VoidCallback, defaultTargetPlatform, kIsWeb, visibleForTesting;
import 'package:flutter/painting.dart' show PaintingBinding;
import 'package:flutter/services.dart' show MethodCall, MethodChannel;
import 'package:flutter/widgets.dart' show ChangeNotifier, ValueNotifier, WidgetsBinding;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/quick_capture_hotkey.dart';
import '../state/mind_map_controller.dart';
import 'harness_bridge_service.dart';
import 'media_preview_service.dart';
import 'thumbnail_service.dart';

/// Windows 桌面端系统托盘后台保活与低内存休眠管理器：
/// - 窗口隐藏至托盘（或以 `--background` 静默自启）时，切换至空壳 UI 彻底卸载画布、PDF 与光影着色器，
///   清空图片/预览/缩略图/搜索/历史撤销缓存并把 `imageCache` 上限临时压至 1 MB，
///   同时保持 `MindMapController` 与本地 MCP / Hook 服务在线以便外部 AI 持续操作。
/// - 原生层调用 `SetProcessWorkingSetSizeEx(-1, -1)` 主动回收物理工作集；
///   唤醒时先恢复缓存上限并挂载最新界面，下一帧再显示窗口避免闪屏。
class DesktopTrayService extends ChangeNotifier {
  DesktopTrayService({
    MethodChannel? channel,
    this._isSupportedOverride,
    this._trimDelay = const Duration(milliseconds: 350),
  }) : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'exmind/desktop_tray';
  static const String prefBalloonShown = 'exmind.tray.balloonShown';
  static const String prefQuickCaptureHotkeyEnabled =
      'exmind.tray.quickCaptureHotkeyEnabled';
  static const String prefQuickCaptureHotkey =
      'exmind.tray.quickCaptureHotkey';
  static const int backgroundImageCacheMaxBytes = 1 << 20; // 1 MB
  static const int backgroundImageCacheMaxCount = 20;

  static final DesktopTrayService instance = DesktopTrayService();

  final MethodChannel _channel;
  final bool? _isSupportedOverride;
  final Duration _trimDelay;

  /// 当为 `true` 时，`ExMindApp` 会卸载完整 `WorkbenchPage` 以释放画布与 GPU 资源。
  final ValueNotifier<bool> headlessModeListenable = ValueNotifier<bool>(false);

  /// 当为 `true` 时显示轻量快速捕获浮条（无头模式下仅挂载捕获浮条，保持 `WorkbenchPage` 卸载）。
  final ValueNotifier<bool> quickCaptureOverlayListenable =
      ValueNotifier<bool>(false);

  MindMapController? _controller;
  VoidCallback? _controllerListener;
  Timer? _trimTimer;
  bool _attached = false;
  bool _launchAtStartup = false;
  bool _balloonShownLoaded = false;
  bool _balloonShown = false;
  bool _hotkeyPrefsLoaded = false;
  bool _quickCaptureHotkeyEnabled = true;
  QuickCaptureHotkey _quickCaptureHotkey = QuickCaptureHotkey.defaultHotkey;
  bool _quickCaptureHotkeyRegistered = false;
  bool _quickCaptureHotkeyConflict = false;
  String? _quickCaptureHotkeyError;
  bool _quitting = false;
  int? _lastMemoryUsageBytes;
  int? _savedImageCacheMaxBytes;
  int? _savedImageCacheMaxCount;
  bool? _lastKeepAliveSent;
  String? _lastTooltipSent;
  String? _lastMcpUrlSent;
  bool? _lastMcpRunningSent;

  bool get isSupported =>
      _isSupportedOverride ??
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows);

  bool get isHeadlessMode => headlessModeListenable.value;
  bool get isQuickCaptureOverlayOpen => quickCaptureOverlayListenable.value;
  bool get launchAtStartup => _launchAtStartup;
  int? get lastMemoryUsageBytes => _lastMemoryUsageBytes;
  bool get quickCaptureHotkeyEnabled => _quickCaptureHotkeyEnabled;
  QuickCaptureHotkey get quickCaptureHotkey => _quickCaptureHotkey;
  bool get quickCaptureHotkeyRegistered => _quickCaptureHotkeyRegistered;
  bool get quickCaptureHotkeyConflict => _quickCaptureHotkeyConflict;
  String? get quickCaptureHotkeyError => _quickCaptureHotkeyError;

  /// 绑定控制器并注册原生托盘回调。可在 `ExMindApp.initState()` 中幂等调用。
  void attach({
    required MindMapController controller,
    bool startInBackground = false,
  }) {
    if (!isSupported) return;
    if (_attached && identical(_controller, controller)) return;
    detach();
    _controller = controller;
    _attached = true;
    _quitting = false;

    _channel.setMethodCallHandler(_handleNativeCall);
    _controllerListener = () => unawaited(syncConfig(controller));
    controller.addListener(_controllerListener!);

    if (startInBackground) {
      unawaited(
        enterHeadlessTrayMode(
          controller,
          hideNativeWindow: false,
          allowBalloon: false,
        ),
      );
    }

    unawaited(_initAsync(controller));
  }

  Future<void> _initAsync(MindMapController controller) async {
    await _ensureBalloonPrefLoaded();
    await _ensureHotkeyPrefsLoaded();
    await syncConfig(controller, force: true);
    await _syncQuickCaptureHotKeyToNative();
    await refreshLaunchAtStartup();
    await refreshMemoryUsage();
  }

  void detach() {
    _trimTimer?.cancel();
    _trimTimer = null;
    if (_controller != null && _controllerListener != null) {
      _controller!.removeListener(_controllerListener!);
    }
    _controller = null;
    _controllerListener = null;
    if (_attached) {
      _channel.setMethodCallHandler(null);
    }
    _attached = false;
    _lastKeepAliveSent = null;
    _lastTooltipSent = null;
    _lastMcpUrlSent = null;
    _lastMcpRunningSent = null;
  }

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    final ctrl = _controller;
    switch (call.method) {
      case 'onWindowHiddenToTray':
        if (ctrl != null) {
          await enterHeadlessTrayMode(
            ctrl,
            hideNativeWindow: false,
            allowBalloon: true,
          );
        }
        return null;
      case 'onShowWindowRequested':
        await wakeFromTray();
        return null;
      case 'onQuickCaptureRequested':
        await openQuickCaptureOverlay();
        return null;
      case 'onTrimMemoryRequested':
        if (ctrl != null && headlessModeListenable.value) {
          await ctrl.releaseMemoryForBackgroundTray();
          _evictFlutterCaches(capForBackground: true);
        }
        await trimMemoryNow();
        return null;
      case 'onQuitRequested':
        if (ctrl != null) {
          await quitApplication(ctrl);
        } else {
          await _safeInvoke<void>('quitApp');
        }
        return null;
      case 'onMcpUrlCopied':
        return null;
      default:
        return null;
    }
  }

  Future<void> _ensureBalloonPrefLoaded() async {
    if (_balloonShownLoaded) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      _balloonShown = prefs.getBool(prefBalloonShown) ?? false;
      _balloonShownLoaded = true;
    } catch (_) {
      _balloonShownLoaded = true;
    }
  }

  Future<void> _markBalloonShown() async {
    _balloonShown = true;
    _balloonShownLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(prefBalloonShown, true);
    } catch (_) {}
  }

  Future<void> _ensureHotkeyPrefsLoaded() async {
    if (_hotkeyPrefsLoaded) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      _quickCaptureHotkeyEnabled =
          prefs.getBool(prefQuickCaptureHotkeyEnabled) ?? true;
      final saved = prefs.getString(prefQuickCaptureHotkey);
      _quickCaptureHotkey =
          QuickCaptureHotkey.tryParse(saved) ?? QuickCaptureHotkey.defaultHotkey;
      _hotkeyPrefsLoaded = true;
    } catch (_) {
      _hotkeyPrefsLoaded = true;
    }
  }

  Future<void> _saveHotkeyPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(
        prefQuickCaptureHotkeyEnabled,
        _quickCaptureHotkeyEnabled,
      );
      await prefs.setString(
        prefQuickCaptureHotkey,
        _quickCaptureHotkey.displayLabel,
      );
    } catch (_) {}
  }

  /// 更新 Windows 全局快速捕获快捷键开关或组合键，并检测系统热键冲突。
  Future<bool> configureQuickCaptureHotkey({
    bool? enabled,
    QuickCaptureHotkey? hotkey,
  }) async {
    await _ensureHotkeyPrefsLoaded();
    if (enabled != null) {
      _quickCaptureHotkeyEnabled = enabled;
    }
    if (hotkey != null && hotkey.isValid) {
      _quickCaptureHotkey = hotkey;
    }
    await _saveHotkeyPrefs();
    return _syncQuickCaptureHotKeyToNative();
  }

  Future<bool> _syncQuickCaptureHotKeyToNative() async {
    if (!isSupported) {
      _quickCaptureHotkeyRegistered = false;
      _quickCaptureHotkeyConflict = false;
      _quickCaptureHotkeyError = null;
      notifyListeners();
      return false;
    }
    final res = await _safeInvoke<Map<Object?, Object?>>(
      'registerQuickCaptureHotKey',
      _quickCaptureHotkey.toChannelArgs(enabled: _quickCaptureHotkeyEnabled),
    );
    if (!_quickCaptureHotkeyEnabled) {
      _quickCaptureHotkeyRegistered = false;
      _quickCaptureHotkeyConflict = false;
      _quickCaptureHotkeyError = null;
      notifyListeners();
      return true;
    }
    if (res == null) {
      _quickCaptureHotkeyRegistered = false;
      _quickCaptureHotkeyConflict = false;
      _quickCaptureHotkeyError = null;
      notifyListeners();
      return false;
    }
    final registered = res['registered'] == true;
    final conflict = res['conflict'] == true;
    _quickCaptureHotkeyRegistered = registered;
    _quickCaptureHotkeyConflict = conflict;
    if (conflict) {
      _quickCaptureHotkeyError =
          '快捷键 ${_quickCaptureHotkey.displayLabel} 已被其他应用占用，请在设置中更换组合键';
    } else if (!registered) {
      _quickCaptureHotkeyError =
          '注册全局快捷键 ${_quickCaptureHotkey.displayLabel} 失败，请尝试其他组合键';
    } else {
      _quickCaptureHotkeyError = null;
    }
    notifyListeners();
    return registered;
  }

  /// 打开轻量快速捕获浮条：
  /// - 无头托盘模式下保持 `isHeadlessMode == true` 且不恢复 `imageCache` 上限，绝不挂载 `WorkbenchPage`；
  /// - 前台模式下直接在画布顶部居中展示浮动捕获栏。
  Future<void> openQuickCaptureOverlay() async {
    _trimTimer?.cancel();
    _trimTimer = null;
    if (!quickCaptureOverlayListenable.value) {
      quickCaptureOverlayListenable.value = true;
      notifyListeners();
    }
    if (!isSupported) return;

    if (headlessModeListenable.value) {
      final completer = Completer<void>();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!completer.isCompleted) completer.complete();
      });
      WidgetsBinding.instance.scheduleFrame();
      await completer.future.timeout(
        const Duration(milliseconds: 200),
        onTimeout: () {},
      );
      await _safeInvoke<void>('showQuickCaptureOverlay');
    } else {
      await _safeInvoke<void>('showQuickCaptureOverlay');
    }
  }

  /// 关闭快速捕获浮条；若处于无头托盘模式，则重新隐藏窗口、清理缓存并回收工作集内存。
  Future<void> dismissQuickCaptureOverlay() async {
    final wasOpen = quickCaptureOverlayListenable.value;
    if (wasOpen) {
      quickCaptureOverlayListenable.value = false;
      notifyListeners();
    }
    if (!isSupported) return;

    if (headlessModeListenable.value) {
      await _safeInvoke<void>(
        'hideQuickCaptureOverlay',
        const <String, Object?>{'returnToTray': true},
      );
      _evictFlutterCaches(capForBackground: true);
      if (_trimDelay == Duration.zero) {
        await trimMemoryNow();
      } else {
        _trimTimer?.cancel();
        _trimTimer = Timer(_trimDelay, () {
          unawaited(trimMemoryNow());
        });
      }
    }
  }

  Future<T?> _safeInvoke<T>(String method, [Object? arguments]) async {
    if (!isSupported) return null;
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } catch (_) {
      return null;
    }
  }

  /// 同步托盘悬停提示、关闭保活策略与本地 MCP 地址至原生层（字段未变时自动跳过）。
  Future<void> syncConfig(
    MindMapController controller, {
    bool force = false,
  }) async {
    if (!isSupported) return;
    final keepAlive = controller.trayKeepAliveEnabled;
    final mcpRunning = controller.mcpServerState == HarnessServerState.running;
    final mcpUrl = controller.mcpEndpointUrl;
    final tooltip = mcpRunning
        ? 'ExMind · 后台保活中 (MCP :${controller.mcpActivePort})'
        : 'ExMind · 后台保活中';

    if (!force &&
        _lastKeepAliveSent == keepAlive &&
        _lastTooltipSent == tooltip &&
        _lastMcpUrlSent == mcpUrl &&
        _lastMcpRunningSent == mcpRunning) {
      return;
    }
    _lastKeepAliveSent = keepAlive;
    _lastTooltipSent = tooltip;
    _lastMcpUrlSent = mcpUrl;
    _lastMcpRunningSent = mcpRunning;

    await _safeInvoke<void>('configure', <String, Object?>{
      'keepAliveOnClose': keepAlive,
      'tooltip': tooltip,
      'mcpUrl': mcpUrl,
      'mcpRunning': mcpRunning,
    });
  }

  /// 进入后台托盘低内存休眠：落盘、卸载界面、清理缓存并压低图片缓存上限，随后回收物理工作集。
  Future<void> enterHeadlessTrayMode(
    MindMapController controller, {
    bool hideNativeWindow = false,
    bool allowBalloon = true,
  }) async {
    if (!isSupported) return;
    _trimTimer?.cancel();
    _trimTimer = null;

    if (!headlessModeListenable.value) {
      headlessModeListenable.value = true;
      notifyListeners();
    }
    if (quickCaptureOverlayListenable.value) {
      quickCaptureOverlayListenable.value = false;
      notifyListeners();
    }

    await controller.releaseMemoryForBackgroundTray();
    _evictFlutterCaches(capForBackground: true);

    await _ensureBalloonPrefLoaded();
    final showBalloon = allowBalloon && !_balloonShown;
    if (hideNativeWindow) {
      await _safeInvoke<void>('hideToTray', <String, Object?>{
        'showBalloon': showBalloon,
        'balloonTitle': 'ExMind 已退入托盘后台保活',
        'balloonMessage': '已释放画布与预览缓存，本地 MCP 服务保持运行，点击托盘图标可随时恢复窗口。',
      });
      if (showBalloon) {
        await _markBalloonShown();
      }
    } else if (showBalloon) {
      await _safeInvoke<void>('showBalloon', <String, Object?>{
        'balloonTitle': 'ExMind 已退入托盘后台保活',
        'balloonMessage': '已释放画布与预览缓存，本地 MCP 服务保持运行，点击托盘图标可随时恢复窗口。',
      });
      await _markBalloonShown();
    }

    if (_trimDelay == Duration.zero) {
      await trimMemoryNow();
    } else {
      _trimTimer = Timer(_trimDelay, () {
        unawaited(trimMemoryNow());
      });
    }
  }

  /// 从托盘唤醒完整工作台界面：恢复图片缓存上限、重建画布，并在下一帧呈现窗口避免闪烁。
  Future<void> wakeFromTray() async {
    if (!isSupported) return;
    _trimTimer?.cancel();
    _trimTimer = null;

    _restoreImageCacheLimits();
    if (quickCaptureOverlayListenable.value) {
      quickCaptureOverlayListenable.value = false;
    }
    final wasHeadless = headlessModeListenable.value;
    if (wasHeadless) {
      headlessModeListenable.value = false;
      notifyListeners();
    }

    if (wasHeadless) {
      final completer = Completer<void>();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!completer.isCompleted) completer.complete();
      });
      WidgetsBinding.instance.scheduleFrame();
      await completer.future.timeout(
        const Duration(milliseconds: 200),
        onTimeout: () {},
      );
    }
    await _safeInvoke<void>('showWindow');
    await refreshMemoryUsage();
  }

  void _evictFlutterCaches({required bool capForBackground}) {
    try {
      MediaPreviewService.instance.clearMemoryCache();
    } catch (_) {}
    try {
      ThumbnailService.instance.clearCache();
    } catch (_) {}
    try {
      final cache = PaintingBinding.instance.imageCache;
      if (capForBackground) {
        _savedImageCacheMaxBytes ??= cache.maximumSizeBytes;
        _savedImageCacheMaxCount ??= cache.maximumSize;
        cache.maximumSizeBytes = backgroundImageCacheMaxBytes;
        cache.maximumSize = backgroundImageCacheMaxCount;
      }
      cache.clear();
      cache.clearLiveImages();
    } catch (_) {}
  }

  void _restoreImageCacheLimits() {
    try {
      final cache = PaintingBinding.instance.imageCache;
      if (_savedImageCacheMaxBytes != null) {
        cache.maximumSizeBytes = _savedImageCacheMaxBytes!;
        _savedImageCacheMaxBytes = null;
      }
      if (_savedImageCacheMaxCount != null) {
        cache.maximumSize = _savedImageCacheMaxCount!;
        _savedImageCacheMaxCount = null;
      }
    } catch (_) {}
  }

  Future<int?> trimMemoryNow() async {
    if (!isSupported) return null;
    final bytes = await _safeInvoke<int>('trimMemory');
    if (bytes != null && bytes >= 0) {
      _lastMemoryUsageBytes = bytes;
      notifyListeners();
    }
    return bytes;
  }

  Future<int?> refreshMemoryUsage() async {
    if (!isSupported) return null;
    final bytes = await _safeInvoke<int>('getMemoryUsageBytes');
    if (bytes != null && bytes >= 0) {
      _lastMemoryUsageBytes = bytes;
      notifyListeners();
    }
    return bytes;
  }

  Future<bool> refreshLaunchAtStartup() async {
    if (!isSupported) return false;
    final enabled = await _safeInvoke<bool>('getLaunchAtStartup') ?? false;
    if (_launchAtStartup != enabled) {
      _launchAtStartup = enabled;
      notifyListeners();
    }
    return enabled;
  }

  Future<bool> setLaunchAtStartup(bool enabled) async {
    if (!isSupported) return false;
    final ok = await _safeInvoke<bool>(
          'setLaunchAtStartup',
          <String, Object?>{'enabled': enabled},
        ) ??
        false;
    if (ok) {
      _launchAtStartup = enabled;
      notifyListeners();
    }
    return ok;
  }

  /// 在自动更新退出进程前移除托盘图标，避免系统栏残留失效图标。
  Future<void> removeTrayIconForExit() async {
    if (!isSupported) return;
    await _safeInvoke<void>('removeTrayIcon');
  }

  /// 彻底退出应用：先落盘与同步，再停止本地 MCP 服务并通知原生窗口销毁。
  Future<void> quitApplication(MindMapController controller) async {
    if (_quitting) return;
    _quitting = true;
    _trimTimer?.cancel();
    _trimTimer = null;
    try {
      await controller.flushSave();
      if (controller.hasPendingAutoSyncPush) {
        await controller.flushPendingGitHubSync();
      }
      await controller.stopLocalMcpServer();
    } catch (_) {}
    await _safeInvoke<void>('quitApp');
  }

  @visibleForTesting
  void resetForTest() {
    detach();
    _restoreImageCacheLimits();
    headlessModeListenable.value = false;
    quickCaptureOverlayListenable.value = false;
    _launchAtStartup = false;
    _balloonShownLoaded = false;
    _balloonShown = false;
    _hotkeyPrefsLoaded = false;
    _quickCaptureHotkeyEnabled = true;
    _quickCaptureHotkey = QuickCaptureHotkey.defaultHotkey;
    _quickCaptureHotkeyRegistered = false;
    _quickCaptureHotkeyConflict = false;
    _quickCaptureHotkeyError = null;
    _quitting = false;
    _lastMemoryUsageBytes = null;
  }

  @override
  void dispose() {
    detach();
    headlessModeListenable.dispose();
    super.dispose();
  }
}
