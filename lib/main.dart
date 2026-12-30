import 'dart:async';
import 'dart:ui';

import 'package:aether_ui/aether_ui.dart';
import 'package:aether_ui/surface_lab.dart';
import 'package:aether_window/aether_window.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, ValueListenable, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart'
    show BrowserContextMenu, SystemChrome, SystemUiMode, SystemUiOverlayStyle;
import 'package:material_ui/material_ui.dart';

import 'models/ai_config.dart';
import 'services/ai_service.dart';
import 'services/android_platform_bridge.dart';
import 'services/app_release_update_service.dart';
import 'services/desktop_tray_service.dart';
import 'services/telemetry_service.dart';
import 'services/web_update_service.dart';
import 'state/mind_map_controller.dart';
import 'storage/local_storage_factory.dart';
import 'storage/storage_repository.dart';
import 'theme/app_theme.dart';
import 'theme/surface_tuning.dart';
import 'ui/quick_capture_bar.dart';
import 'ui/theme_transition_shell.dart';
import 'ui/workbench_page.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final startInBackground = args.contains('--background');
  if (kIsWeb) {
    unawaited(BrowserContextMenu.disableContextMenu());
  } else if (defaultTargetPlatform == TargetPlatform.android) {
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  }
  final window = AetherWindowController();
  if (await window.attach()) {
    runApp(
      ExMindApp(
        windowController: window,
        startInBackground: startInBackground,
      ),
    );
  } else {
    window.dispose();
    runApp(ExMindApp(startInBackground: startInBackground));
  }
}

class ExMindApp extends StatefulWidget {
  const ExMindApp({
    super.key,
    this.storage,
    this.aiService,
    this.initialAiConfig,
    this.windowController,
    this.enableAutoOnboarding,
    this.persistOnboarding,
    this.startInBackground = false,
    this.headlessModeListenable,
    this.quickCaptureOverlayListenable,
  });

  /// 允许测试时注入内存存档，避免读写本机真实目录。
  final ProjectStorageRepository? storage;

  /// 允许测试时注入离线 AI 替身服务。
  final AiService? aiService;

  /// 允许测试时注入初始 AI 配置。
  final AiConfig? initialAiConfig;

  /// Windows 原生自定义窗口控制器（Web 与测试下为 null）。
  final AetherWindowController? windowController;

  /// 是否启用首次自动教学与高阶功能延迟按需教学（默认正式环境开启，测试注入 storage 时关闭）。
  final bool? enableAutoOnboarding;

  /// 是否持久化新版 5 模式引导状态到 SharedPreferences（默认跟随 storage == null）。
  final bool? persistOnboarding;

  /// 是否以 `--background` 参数静默启动到系统托盘（不挂载画布 UI，仅保活本地 MCP）。
  final bool startInBackground;

  /// 可选注入的后台无头状态监听器（测试使用；正式环境复用 `DesktopTrayService.instance`）。
  final ValueListenable<bool>? headlessModeListenable;

  /// 可选注入的快速捕获浮层状态监听器（测试使用；正式环境复用 `DesktopTrayService.instance`）。
  final ValueListenable<bool>? quickCaptureOverlayListenable;

  @override
  State<ExMindApp> createState() => _ExMindAppState();
}

class _ExMindAppState extends State<ExMindApp> {
  late final MindMapController _controller;
  late final AppLifecycleListener _lifecycleListener;
  late final ValueListenable<bool> _headlessListenable;
  late final ValueListenable<bool> _quickCaptureOverlayListenable;
  late final Listenable _homeModeListenable;
  StreamSubscription<AndroidSharedPayload>? _androidShareSub;
  Widget? _cachedHomeWidget;

  // 缓存计算开销大的色板与 ThemeData，避免窗口拖动调尺寸时每帧重建全应用主题
  Brightness? _cachedBrightness;
  Color? _cachedSeed;
  AetherDensity? _cachedDensity;
  AetherThemeData? _cachedAetherData;
  ThemeData? _cachedMaterialTheme;
  bool? _lastWindowDarkMode;

  @override
  void initState() {
    super.initState();
    final repo = widget.storage ?? createLocalStorageRepository();
    _controller = MindMapController(
      storage: repo,
      aiService: widget.aiService,
      initialAiConfig: widget.initialAiConfig,
      persistAppearance: widget.storage == null,
      enableLocalBridge: widget.storage == null,
    );
    _controller.initialize();
    if (widget.storage == null) {
      if (kIsWeb) {
        WebUpdateService.instance.start();
      } else {
        AppReleaseUpdateService.instance.setAuthTokenProvider(
          () => _controller.githubSyncConfig.token,
        );
        AppReleaseUpdateService.instance.start();
        DesktopTrayService.instance.attach(
          controller: _controller,
          startInBackground: widget.startInBackground,
        );
      }
      unawaited(
        TelemetryService.instance.start(
          channelProvider: () => AppReleaseUpdateService.instance.updateChannel,
        ),
      );
    }

    _headlessListenable = widget.headlessModeListenable ??
        (widget.startInBackground && widget.storage != null
            ? ValueNotifier<bool>(true)
            : DesktopTrayService.instance.headlessModeListenable);
    _quickCaptureOverlayListenable = widget.quickCaptureOverlayListenable ??
        DesktopTrayService.instance.quickCaptureOverlayListenable;
    _homeModeListenable = Listenable.merge(<Listenable>[
      _headlessListenable,
      _quickCaptureOverlayListenable,
    ]);

    if (AndroidPlatformBridge.isAndroid) {
      _androidShareSub = AndroidPlatformBridge.sharedPayloads.listen((payload) {
        unawaited(_controller.ingestAndroidSharedPayload(payload));
      });
      unawaited(_consumePendingAndroidShares());
    }

    _lifecycleListener = AppLifecycleListener(
      onResume: () => unawaited(_controller.handleAppResumedForSync()),
      onInactive: () => unawaited(_controller.flushSave()),
      onHide: () {
        unawaited(_controller.flushSave());
        if (_controller.hasPendingAutoSyncPush) {
          unawaited(_controller.flushPendingGitHubSync());
        }
      },
      onExitRequested: () async {
        await _controller.flushSave();
        await _controller.flushPendingGitHubSync();
        return AppExitResponse.exit;
      },
    );
  }

  @override
  void dispose() {
    if (widget.storage == null) {
      if (kIsWeb) {
        WebUpdateService.instance.stop();
      } else {
        AppReleaseUpdateService.instance.stop();
        DesktopTrayService.instance.detach();
      }
    }
    if (widget.headlessModeListenable == null &&
        widget.startInBackground &&
        widget.storage != null) {
      (_headlessListenable as ValueNotifier<bool>).dispose();
    }
    unawaited(_androidShareSub?.cancel());
    _lifecycleListener.dispose();
    widget.windowController?.dispose();
    _controller.dispose();
    super.dispose();
  }

  ({AetherThemeData aether, ThemeData material}) _resolveCachedTheme({
    required Brightness brightness,
    required Color seedColor,
    required AetherDensity density,
  }) {
    if (_cachedAetherData != null &&
        _cachedMaterialTheme != null &&
        _cachedBrightness == brightness &&
        _cachedSeed == seedColor &&
        _cachedDensity == density) {
      return (aether: _cachedAetherData!, material: _cachedMaterialTheme!);
    }
    final aether = AppTheme.aetherData(
      brightness: brightness,
      seedColor: seedColor,
      density: density,
    );
    final material = AppTheme.enhanceMaterialTheme(aether.toThemeData());
    _cachedBrightness = brightness;
    _cachedSeed = seedColor;
    _cachedDensity = density;
    _cachedAetherData = aether;
    _cachedMaterialTheme = material;
    return (aether: aether, material: material);
  }

  void _syncWindowDarkMode(bool isDark) {
    if (_lastWindowDarkMode == isDark) return;
    _lastWindowDarkMode = isDark;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      SystemChrome.setSystemUIOverlayStyle(
        SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: Colors.transparent,
          statusBarIconBrightness:
              isDark ? Brightness.light : Brightness.dark,
          systemNavigationBarIconBrightness:
              isDark ? Brightness.light : Brightness.dark,
          statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
        ),
      );
    }
    final window = widget.windowController;
    if (window != null) {
      unawaited(window.setDarkMode(isDark));
    }
  }

  Future<void> _consumePendingAndroidShares() async {
    final pending = await AndroidPlatformBridge.consumePendingSharedPayloads();
    for (final payload in pending) {
      if (!mounted) return;
      await _controller.ingestAndroidSharedPayload(payload);
    }
  }

  void _dismissQuickCaptureOverlay() {
    if (widget.quickCaptureOverlayListenable is ValueNotifier<bool>) {
      (widget.quickCaptureOverlayListenable as ValueNotifier<bool>).value =
          false;
      return;
    }
    unawaited(DesktopTrayService.instance.dismissQuickCaptureOverlay());
  }

  @override
  Widget build(BuildContext context) {
    // MaterialApp 保持常量壳层永不因外观/缩放变更重建，
    // 主题丝滑过渡、光影与整体缩放均在 builder 内就地更新且保持子树稳定。
    return MaterialApp(
      title: 'ExMind',
      debugShowCheckedModeBanner: false,
      scrollBehavior: const _ExMindScrollBehavior(),
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeAnimationDuration: Duration.zero,
      builder: (context, child) {
        // 固定保留同一层缩放外壳（1.0 时 GPU 恒等矩阵零开销），跨过 100% 永不卸载重建整棵应用树
        return _GlobalUiScaleShell(
          scaleListenable: _controller.uiScaleListenable,
          child: ValueListenableBuilder<int>(
            valueListenable: _controller.appearanceRevision,
            child: child ?? const SizedBox.shrink(),
            builder: (context, _, appChild) {
              final brightness = switch (_controller.themeMode) {
                ThemeMode.light => Brightness.light,
                ThemeMode.dark => Brightness.dark,
                ThemeMode.system => MediaQuery.platformBrightnessOf(context),
              };
              _syncWindowDarkMode(brightness == Brightness.dark);

              final isCompactPhoneViewport =
                  MediaQuery.sizeOf(context).width < 600.0;
              // 手机窄屏在默认标准密度下自动提升为触控密度（44dp 舒适热区），用户显式选择紧凑密度时尊重偏好
              final effectiveDensity = (isCompactPhoneViewport &&
                      _controller.density == AetherDensity.standard)
                  ? AetherDensity.touch
                  : _controller.density;

              final resolved = _resolveCachedTheme(
                brightness: brightness,
                seedColor: _controller.accentSeed,
                density: effectiveDensity,
              );

              final tactile = _controller.tactileMotionEnabled;
              final finish = _controller.surfaceFinish;
              return ValueListenableBuilder<SurfaceTuning>(
                valueListenable: _controller.surfaceTuning,
                builder: (_, tuning, themedChild) => AetherSurfaceLab(
                  enabled: _controller.surfaceLightingEnabled,
                  finish: finish,
                  lighting: tuning.lighting,
                  depth: finish == AetherFinish.dynamic && tuning.usesDepth(tactile)
                      ? tuning.depth
                      : null,
                  tactile: tactile,
                  child: themedChild!,
                ),
                child: ThemeTransitionShell(
                  aetherData: resolved.aether,
                  materialTheme: resolved.material,
                  child: appChild!,
                ),
              );
            },
          ),
        );
      },
      home: ListenableBuilder(
        listenable: _homeModeListenable,
        builder: (context, _) {
          final isHeadless = _headlessListenable.value;
          final isQuickCapture = _quickCaptureOverlayListenable.value;
          if (isHeadless) {
            _cachedHomeWidget = null;
            if (isQuickCapture) {
              return QuickCaptureHeadlessShell(
                controller: _controller,
                onDismiss: _dismissQuickCaptureOverlay,
              );
            }
            return const ColoredBox(
              key: ValueKey('tray_headless_placeholder'),
              color: Colors.transparent,
            );
          }
          return _cachedHomeWidget ??= AetherOverlayHost(
            toastAdaptToMobile: true,
            child: WorkbenchPage(
              controller: _controller,
              windowController: widget.windowController,
              enableAutoOnboarding:
                  widget.enableAutoOnboarding ?? (widget.storage == null),
              persistOnboarding:
                  widget.persistOnboarding ?? (widget.storage == null),
              quickCaptureOverlayListenable: _quickCaptureOverlayListenable,
              onDismissQuickCaptureOverlay: _dismissQuickCaptureOverlay,
            ),
          );
        },
      ),
    );
  }
}

/// 独立响应整体缩放比例的轻量壳层：拖动缩放滑块时只更新变换矩阵与 MediaQuery，
/// 既不重建 MaterialApp/Theme，也不在跨越 100% 时改变子树结构。
class _GlobalUiScaleShell extends StatelessWidget {
  const _GlobalUiScaleShell({
    required this.scaleListenable,
    required this.child,
  });

  final ValueNotifier<double> scaleListenable;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: scaleListenable,
      child: child,
      builder: (context, uiScale, stableChild) {
        final safeScale = uiScale.clamp(0.75, 1.50);
        final isUnit = (safeScale - 1.0).abs() < 0.002;
        return LayoutBuilder(
          builder: (layoutContext, constraints) {
            final media = MediaQuery.of(layoutContext);
            final baseSize =
                constraints.hasBoundedWidth && constraints.hasBoundedHeight
                    ? constraints.biggest
                    : media.size;
            final scaledSize = isUnit ? baseSize : baseSize / safeScale;
            final scaledMedia = (isUnit && media.size == baseSize)
                ? media
                : media.copyWith(
                    size: scaledSize,
                    devicePixelRatio: media.devicePixelRatio * safeScale,
                    padding: media.padding / safeScale,
                    viewPadding: media.viewPadding / safeScale,
                    viewInsets: media.viewInsets / safeScale,
                    systemGestureInsets: media.systemGestureInsets / safeScale,
                  );
            return ClipRect(
              child: Transform.scale(
                scale: isUnit ? 1.0 : safeScale,
                alignment: Alignment.topLeft,
                child: OverflowBox(
                  alignment: Alignment.topLeft,
                  minWidth: scaledSize.width,
                  maxWidth: scaledSize.width,
                  minHeight: scaledSize.height,
                  maxHeight: scaledSize.height,
                  child: MediaQuery(
                    data: scaledMedia,
                    child: stableChild!,
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// 统一开启触控屏、手写笔、触控板与鼠标的全设备拖拽滚动支持（兼容 Windows 桌面触屏与 Web 端）。
class _ExMindScrollBehavior extends MaterialScrollBehavior {
  const _ExMindScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const <PointerDeviceKind>{
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.stylus,
        PointerDeviceKind.invertedStylus,
        PointerDeviceKind.trackpad,
      };
}
