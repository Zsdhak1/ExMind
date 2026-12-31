import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, VoidCallback, defaultTargetPlatform, kIsWeb, visibleForTesting;
import 'package:flutter/painting.dart' show PaintingBinding;
import 'package:flutter/services.dart' show MethodCall, MethodChannel;
import 'package:flutter/widgets.dart' show ChangeNotifier, ValueNotifier, WidgetsBinding;
import 'package:shared_preferences/shared_preferences.dart';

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
  static const int backgroundImageCacheMaxBytes = 1 << 20; // 1 MB
  static const int backgroundImageCacheMaxCount = 20;

  static final DesktopTrayService instance = DesktopTrayService();

  final MethodChannel _channel;
  final bool? _isSupportedOverride;
  final Duration _trimDelay;

  /// 当为 `true` 时，`ExMindApp` 会卸载完整 `WorkbenchPage` 以释放画布与 GPU 资源。
  final ValueNotifier<bool> headlessModeListenable = ValueNotifier<bool>(false);

  MindMapController? _controller;
  VoidCallback? _controllerListener;
  Timer? _trimTimer;
  bool _attached = false;
  bool _launchAtStartup = false;
  bool _balloonShownLoaded = false;
  bool _balloonShown = false;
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
  bool get launchAtStartup => _launchAtStartup;
  int? get lastMemoryUsageBytes => _lastMemoryUsageBytes;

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
    await syncConfig(controller, force: true);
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
    _launchAtStartup = false;
    _balloonShownLoaded = false;
    _balloonShown = false;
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
