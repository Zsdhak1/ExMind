import 'dart:async';
import 'dart:ui';

import 'package:aether_ui/aether_ui.dart';
import 'package:aether_ui/surface_lab.dart';
import 'package:aether_window/aether_window.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart'
    show BrowserContextMenu, SystemChrome, SystemUiMode, SystemUiOverlayStyle;
import 'package:material_ui/material_ui.dart';

import 'models/ai_config.dart';
import 'services/ai_service.dart';
import 'services/app_release_update_service.dart';
import 'services/web_update_service.dart';
import 'state/mind_map_controller.dart';
import 'storage/local_storage_factory.dart';
import 'storage/storage_repository.dart';
import 'theme/app_theme.dart';
import 'ui/workbench_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb) {
    unawaited(BrowserContextMenu.disableContextMenu());
  } else if (defaultTargetPlatform == TargetPlatform.android) {
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  }
  final window = AetherWindowController();
  if (await window.attach()) {
    runApp(ExMindApp(windowController: window));
  } else {
    window.dispose();
    runApp(const ExMindApp());
  }
}

class ExMindApp extends StatefulWidget {
  const ExMindApp({
    super.key,
    this.storage,
    this.aiService,
    this.initialAiConfig,
    this.windowController,
  });

  /// 允许测试时注入内存存档，避免读写本机真实目录。
  final ProjectStorageRepository? storage;

  /// 允许测试时注入离线 AI 替身服务。
  final AiService? aiService;

  /// 允许测试时注入初始 AI 配置。
  final AiConfig? initialAiConfig;

  /// Windows 原生自定义窗口控制器（Web 与测试下为 null）。
  final AetherWindowController? windowController;

  @override
  State<ExMindApp> createState() => _ExMindAppState();
}

class _ExMindAppState extends State<ExMindApp> {
  late final MindMapController _controller;
  late final AppLifecycleListener _lifecycleListener;
  final AetherDepth _surfaceDepth = AppTheme.createDefaultDepth();
  late final Widget _homeWidget;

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
        AppReleaseUpdateService.instance.start();
      }
    }

    _homeWidget = AetherOverlayHost(
      child: WorkbenchPage(
        controller: _controller,
        windowController: widget.windowController,
      ),
    );

    _lifecycleListener = AppLifecycleListener(
      onInactive: () => unawaited(_controller.flushSave()),
      onHide: () => unawaited(_controller.flushSave()),
      onExitRequested: () async {
        await _controller.flushSave();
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
      }
    }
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
    if (window == null || _lastWindowDarkMode == isDark) return;
    _lastWindowDarkMode = isDark;
    unawaited(window.setDarkMode(isDark));
  }

  @override
  Widget build(BuildContext context) {
    // 仅监听外观主题变更，彻底隔绝节点选中/画布拖拽/缩放滑块对 MaterialApp 的无效重建
    return ValueListenableBuilder<int>(
      valueListenable: _controller.appearanceRevision,
      builder: (context, _, _) {
        return MaterialApp(
          title: 'ExMind',
          debugShowCheckedModeBanner: false,
          scrollBehavior: const _ExMindScrollBehavior(),
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: _controller.themeMode,
          builder: (context, child) {
            final brightness = switch (_controller.themeMode) {
              ThemeMode.light => Brightness.light,
              ThemeMode.dark => Brightness.dark,
              ThemeMode.system => MediaQuery.platformBrightnessOf(context),
            };
            _syncWindowDarkMode(brightness == Brightness.dark);

            final resolved = _resolveCachedTheme(
              brightness: brightness,
              seedColor: _controller.accentSeed,
              density: _controller.density,
            );

            Widget themedContent = AetherTheme(
              data: resolved.aether,
              child: Theme(
                data: resolved.material,
                child: child ?? const SizedBox.shrink(),
              ),
            );
            if (_controller.surfaceLightingEnabled) {
              themedContent = AetherSurfaceLab(
                finish: _controller.surfaceFinish,
                lighting: AppTheme.defaultLighting,
                depth: _controller.surfaceFinish == AetherFinish.dynamic
                    ? _surfaceDepth
                    : null,
                tactile: _controller.tactileMotionEnabled,
                child: themedContent,
              );
            }

            // 固定保留同一层缩放外壳（1.0 时 GPU 恒等矩阵零开销），跨过 100% 永不卸载重建整棵应用树
            return _GlobalUiScaleShell(
              scaleListenable: _controller.uiScaleListenable,
              child: themedContent,
            );
          },
          home: _homeWidget,
        );
      },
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
            final scaledMedia = isUnit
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
