import 'dart:ui' as ui;

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// 在两个 [AetherColorPalette] 之间按 [t]（0..1）平滑插值全部色板与语义色角色。
///
/// 覆盖 `ColorScheme` 的全部中性阶、主/辅/强调色，以及 `AetherSemanticColors`
/// 的 info / success / warning / danger 四组语义色。
AetherColorPalette lerpAetherColorPalette(
  AetherColorPalette a,
  AetherColorPalette b,
  double t,
) {
  if (t <= 0.0 || identical(a, b)) return a;
  if (t >= 1.0) return b;
  return AetherColorPalette(
    scheme: ColorScheme.lerp(a.scheme, b.scheme, t),
    semantic: a.semantic.lerp(b.semantic, t),
    diagnostics: t < 0.5 ? a.diagnostics : b.diagnostics,
  );
}

/// 在两个 [AetherThemeData] 之间按 [t]（0..1）平滑插值连续参数（种子色、对比度）
/// 并同步切换离散令牌（明暗极性、密度、变体）。
///
/// 当连续参数未发生变化（例如仅切换浅色/深色）时，直接复用已有实例，避免在动画帧中
/// 重复触发 `AetherPaletteEngine` 计算或抖动 LRU 缓存。
AetherThemeData lerpAetherThemeData(
  AetherThemeData a,
  AetherThemeData b,
  double t,
) {
  if (t <= 0.0 || identical(a, b)) return a;
  if (t >= 1.0) return b;
  final base = t < 0.5 ? a : b;
  final seed = Color.lerp(a.seedColor, b.seedColor, t) ?? base.seedColor;
  final contrast =
      (ui.lerpDouble(a.contrastLevel, b.contrastLevel, t) ?? base.contrastLevel)
          .clamp(0.0, 1.0);
  if (seed == base.seedColor && (contrast - base.contrastLevel).abs() < 1e-6) {
    return base;
  }
  return base.copyWith(
    seedColor: seed,
    contrastLevel: contrast,
  );
}

/// 丝滑明暗与强调色主题过渡外壳：
///
/// 1. 使用单一 [AnimationController] 驱动相锁的 [ThemeData.lerp] 与
///    [lerpAetherColorPalette]，保证 Material 体系与 Aether 色板同相逐帧过渡；
/// 2. 在深浅切换与强调色切换瞬间，通过轻量 GPU 渲染层快照叠加平滑淡出（`RawImage`
///    直接绑定透明动画，零 `saveLayer` 开销），使依赖 `AetherTheme.colorsOf` 的
///    AUI 控件与依赖 `brightness` 分支的无限画布底色同样呈丝滑像素级溶变，且不引起
///    全树高频重建或 `t = 0.5` 跳变；
/// 3. 保持 `child` 在 `Stack` 中的槽位恒定，永不卸载重建 `WorkbenchPage` 或
///    `MindMapCanvas`；支持动画中途反复快速切换无缝接续、视口缩放自动回退，以及
///    `reduceMotion` 下 0ms 立即生效且零残留计时器。
class ThemeTransitionShell extends StatefulWidget {
  const ThemeTransitionShell({
    super.key,
    required this.aetherData,
    required this.materialTheme,
    required this.child,
    this.duration = defaultDuration,
    this.curve = defaultCurve,
    this.reduceMotion,
    this.enableSnapshotCrossFade = true,
  });

  /// 默认过渡时长（280ms，兼顾视觉从容感与桌面端响应速度）。
  static const Duration defaultDuration = Duration(milliseconds: 280);

  /// 默认缓动曲线（平缓起止，避免深浅切换首帧刺眼闪烁）。
  static const Curve defaultCurve = Curves.easeInOutCubic;

  final AetherThemeData aetherData;
  final ThemeData materialTheme;
  final Widget child;
  final Duration duration;
  final Curve curve;

  /// 可选显式覆盖减少动态效果；为 `null` 时自动跟随
  /// `aetherData.motion.reduceMotion || MediaQuery.disableAnimationsOf(context)`。
  final bool? reduceMotion;

  /// 是否启用 GPU 渲染层跨主题平滑溶变快照（默认开启）。
  final bool enableSnapshotCrossFade;

  /// 读取当前过渡帧的实时插值 [AetherColorPalette]（不存在壳层时返回 `null`）。
  static AetherColorPalette? maybePaletteOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_ThemeTransitionScope>()
          ?.palette;

  /// 读取当前过渡帧的实时插值 [AetherColorPalette]，回退到 [AetherTheme.colorsOf]。
  static AetherColorPalette paletteOf(BuildContext context) =>
      maybePaletteOf(context) ?? AetherTheme.colorsOf(context);

  /// 读取当前过渡进度（0.0..1.0，静止时为 1.0）。
  static double progressOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_ThemeTransitionScope>()
          ?.progress ??
      1.0;

  /// 当前是否正处于主题过渡动画中。
  static bool isTransitioningOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_ThemeTransitionScope>()
          ?.isTransitioning ??
      false;

  @override
  State<ThemeTransitionShell> createState() => _ThemeTransitionShellState();
}

class _ThemeTransitionShellState extends State<ThemeTransitionShell>
    with SingleTickerProviderStateMixin {
  final GlobalKey _snapshotBoundaryKey = GlobalKey(
    debugLabel: 'theme_transition_snapshot',
  );

  late final AnimationController _controller;
  late CurvedAnimation _curvedAnimation;
  late Animation<double> _snapshotOpacity;

  late AetherThemeData _beginAether;
  late AetherThemeData _endAether;
  late AetherThemeData _activeAether;
  AetherThemeData? _previousTargetAether;

  late AetherColorPalette _beginPalette;
  late AetherColorPalette _endPalette;

  late ThemeData _beginMaterial;
  late ThemeData _endMaterial;

  ui.Image? _outgoingSnapshot;
  Size? _snapshotLogicalSize;
  final List<ui.Image> _deferredDisposals = <ui.Image>[];
  bool _disposalScheduled = false;
  bool _hasFlippedFallbackAether = false;
  bool _isRetargeting = false;

  @override
  void initState() {
    super.initState();
    _beginAether = widget.aetherData;
    _endAether = widget.aetherData;
    _activeAether = widget.aetherData;
    _beginPalette = widget.aetherData.colors;
    _endPalette = widget.aetherData.colors;
    _beginMaterial = widget.materialTheme;
    _endMaterial = widget.materialTheme;

    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: 1.0,
    );
    _curvedAnimation = CurvedAnimation(
      parent: _controller,
      curve: widget.curve,
    );
    _snapshotOpacity = Tween<double>(
      begin: 1.0,
      end: 0.0,
    ).animate(_curvedAnimation);
    _controller.addListener(_onAnimationTick);
    _controller.addStatusListener(_onAnimationStatus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_shouldReduceMotion(context) &&
        (_controller.isAnimating || _outgoingSnapshot != null)) {
      _snapImmediatelyTo(widget.aetherData, widget.materialTheme);
    }
  }

  @override
  void didUpdateWidget(covariant ThemeTransitionShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.curve != oldWidget.curve) {
      _curvedAnimation.curve = widget.curve;
    }
    if (widget.duration != oldWidget.duration && !_controller.isAnimating) {
      _controller.duration = widget.duration;
    }

    final reduceMotion = _shouldReduceMotion(context);
    final aetherIdentical = identical(widget.aetherData, oldWidget.aetherData);
    final materialIdentical =
        identical(widget.materialTheme, oldWidget.materialTheme);

    if (aetherIdentical && materialIdentical) {
      if (reduceMotion &&
          (_controller.isAnimating || _outgoingSnapshot != null)) {
        _snapImmediatelyTo(widget.aetherData, widget.materialTheme);
      }
      return;
    }

    final colorChanged = _hasVisualColorChange(
      oldAether: _endAether,
      newAether: widget.aetherData,
      oldMaterial: _endMaterial,
      newMaterial: widget.materialTheme,
    );
    final layoutMetricsChanged = _endAether.density != widget.aetherData.density;

    if (!colorChanged) {
      _endAether = widget.aetherData;
      _endMaterial = widget.materialTheme;
      _endPalette = widget.aetherData.colors;
      if (!_controller.isAnimating) {
        _beginAether = _endAether;
        _beginMaterial = _endMaterial;
        _beginPalette = _endPalette;
        _activeAether = _endAether;
      } else if (layoutMetricsChanged) {
        _clearSnapshot();
        _activeAether = _endAether;
        _hasFlippedFallbackAether = true;
      }
      return;
    }

    if (reduceMotion || widget.duration <= Duration.zero) {
      _snapImmediatelyTo(widget.aetherData, widget.materialTheme);
      return;
    }

    // 采集动画中途当前插值状态作为新起点，确保反复快速切换零跳变。
    final currentT =
        _controller.isAnimating ? _curvedAnimation.value.clamp(0.0, 1.0) : 1.0;
    final currentMaterial = _resolveMaterialAt(
      currentT,
      alignBrightnessToEnd: false,
    );
    final currentPalette = lerpAetherColorPalette(
      _beginPalette,
      _endPalette,
      currentT,
    );
    final currentAether =
        _controller.isAnimating ? _activeAether : _endAether;

    final isReversing = _controller.isAnimating &&
        _previousTargetAether != null &&
        _sameVisualTheme(widget.aetherData, _previousTargetAether!);
    final prevTarget = _endAether;

    // 在新主题尚未绘制前捕获旧合成层快照，避免旧界面与新控件产生双影或 1 帧硬切。
    ({ui.Image image, Size size})? captured;
    if (widget.enableSnapshotCrossFade && !layoutMetricsChanged) {
      captured = _captureOutgoingSnapshot();
    }
    _replaceSnapshot(captured?.image, captured?.size);

    final baseMs = widget.duration.inMilliseconds;
    final effectiveDuration = isReversing
        ? Duration(
            milliseconds: (baseMs * _controller.value.clamp(0.55, 1.0))
                .round()
                .clamp(1, baseMs),
          )
        : widget.duration;

    _previousTargetAether = prevTarget;
    _beginMaterial = currentMaterial;
    _endMaterial = widget.materialTheme;
    _beginPalette = currentPalette;
    _endPalette = widget.aetherData.colors;
    _beginAether = currentAether;
    _endAether = widget.aetherData;
    _hasFlippedFallbackAether = false;

    // 存在跨层溶变快照时，底层 AetherTheme 仅需切换一次至目标主题：
    // 顶层旧快照以 (1 - p) 透明度淡出，与底层合成后天然等价于全屏逐像素 Color.lerp，
    // 既避免 AUI 控件每帧全量重建，又彻底消除 t = 0.5 处的亮度阶跃。
    _activeAether = _outgoingSnapshot != null ? _endAether : _beginAether;

    _isRetargeting = true;
    try {
      _controller
        ..duration = effectiveDuration
        ..forward(from: 0.0);
    } finally {
      _isRetargeting = false;
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onAnimationTick);
    _controller.removeStatusListener(_onAnimationStatus);
    _curvedAnimation.dispose();
    _controller.dispose();
    final activeSnapshot = _outgoingSnapshot;
    _outgoingSnapshot = null;
    _snapshotLogicalSize = null;
    final pendingDisposals = List<ui.Image>.of(_deferredDisposals);
    _deferredDisposals.clear();
    super.dispose();
    activeSnapshot?.dispose();
    for (final image in pendingDisposals) {
      image.dispose();
    }
  }

  bool _shouldReduceMotion(BuildContext context) {
    final override = widget.reduceMotion;
    if (override != null) return override;
    return widget.aetherData.motion.reduceMotion ||
        MediaQuery.disableAnimationsOf(context);
  }

  bool _sameVisualTheme(AetherThemeData a, AetherThemeData b) {
    return a.brightness == b.brightness &&
        a.seedColor == b.seedColor &&
        a.variant == b.variant &&
        (a.contrastLevel - b.contrastLevel).abs() < 1e-6;
  }

  bool _hasVisualColorChange({
    required AetherThemeData oldAether,
    required AetherThemeData newAether,
    required ThemeData oldMaterial,
    required ThemeData newMaterial,
  }) {
    if (!_sameVisualTheme(oldAether, newAether)) return true;
    return oldMaterial.colorScheme != newMaterial.colorScheme ||
        oldMaterial.scaffoldBackgroundColor !=
            newMaterial.scaffoldBackgroundColor;
  }

  void _snapImmediatelyTo(AetherThemeData aether, ThemeData material) {
    if (_controller.isAnimating) {
      _controller.stop();
    }
    _controller.value = 1.0;
    _beginAether = aether;
    _endAether = aether;
    _activeAether = aether;
    _previousTargetAether = null;
    _beginPalette = aether.colors;
    _endPalette = aether.colors;
    _beginMaterial = material;
    _endMaterial = material;
    _hasFlippedFallbackAether = false;
    _clearSnapshot();
  }

  void _onAnimationTick() {
    if (_isRetargeting || _outgoingSnapshot != null || _hasFlippedFallbackAether) {
      return;
    }
    if (_curvedAnimation.value >= 0.5) {
      _hasFlippedFallbackAether = true;
      if (!identical(_activeAether, _endAether) && mounted) {
        setState(() {
          _activeAether = _endAether;
        });
      }
    }
  }

  void _onAnimationStatus(AnimationStatus status) {
    if (_isRetargeting || status != AnimationStatus.completed) {
      return;
    }
    final hadSnapshot = _outgoingSnapshot != null;
    final needsAetherSync = !identical(_activeAether, _endAether);
    _beginAether = _endAether;
    _beginPalette = _endPalette;
    _beginMaterial = _endMaterial;
    _previousTargetAether = null;
    _hasFlippedFallbackAether = false;
    _activeAether = _endAether;
    _clearSnapshot();
    if ((hadSnapshot || needsAetherSync) && mounted) {
      setState(() {});
    }
  }

  _RenderThemeSnapshotBoundary? _findSnapshotBoundary() {
    final renderObject = _snapshotBoundaryKey.currentContext?.findRenderObject();
    return renderObject is _RenderThemeSnapshotBoundary ? renderObject : null;
  }

  ({ui.Image image, Size size})? _captureOutgoingSnapshot() {
    final boundary = _findSnapshotBoundary();
    if (boundary == null) return null;
    final dpr =
        (MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0).clamp(1.0, 2.0);
    return boundary.captureCommittedFrame(pixelRatio: dpr);
  }

  void _replaceSnapshot(ui.Image? nextImage, Size? nextSize) {
    final prev = _outgoingSnapshot;
    _outgoingSnapshot = nextImage;
    _snapshotLogicalSize = nextSize;
    if (prev != null && !identical(prev, nextImage)) {
      _deferDisposeImage(prev);
    }
  }

  void _clearSnapshot() {
    _replaceSnapshot(null, null);
  }

  void _deferDisposeImage(ui.Image image) {
    _deferredDisposals.add(image);
    if (_disposalScheduled) return;
    _disposalScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _disposalScheduled = false;
      if (_deferredDisposals.isEmpty) return;
      final batch = List<ui.Image>.of(_deferredDisposals);
      _deferredDisposals.clear();
      for (final img in batch) {
        img.dispose();
      }
    });
  }

  void _handleBoundaryResized() {
    if (_outgoingSnapshot == null || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _outgoingSnapshot == null) return;
      final boundary = _findSnapshotBoundary();
      final expected = _snapshotLogicalSize;
      if (boundary != null &&
          boundary.hasSize &&
          expected != null &&
          (boundary.size.width - expected.width).abs() <= 1.0 &&
          (boundary.size.height - expected.height).abs() <= 1.0) {
        return;
      }
      setState(() {
        _clearSnapshot();
        if (_controller.isAnimating && _curvedAnimation.value < 0.5) {
          _activeAether = _beginAether;
          _hasFlippedFallbackAether = false;
        } else {
          _activeAether = _endAether;
          _hasFlippedFallbackAether = true;
        }
      });
    });
  }

  ThemeData _resolveMaterialAt(
    double t, {
    required bool alignBrightnessToEnd,
  }) {
    if (t <= 0.0) return _beginMaterial;
    if (t >= 1.0) return _endMaterial;
    final lerped = ThemeData.lerp(_beginMaterial, _endMaterial, t);
    if (alignBrightnessToEnd && lerped.brightness != _endMaterial.brightness) {
      return lerped.copyWith(
        colorScheme: lerped.colorScheme.copyWith(
          brightness: _endMaterial.brightness,
        ),
      );
    }
    return lerped;
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _outgoingSnapshot;
    final showSnapshot = snapshot != null && _controller.isAnimating;
    final textDirection =
        Directionality.maybeOf(context) ?? TextDirection.ltr;

    final liveTree = AetherTheme(
      data: _activeAether,
      child: AnimatedBuilder(
        animation: _controller,
        child: widget.child,
        builder: (context, stableChild) {
          final isAnimating = _controller.isAnimating;
          final curvedT = isAnimating
              ? _curvedAnimation.value.clamp(0.0, 1.0)
              : 1.0;
          final palette = isAnimating
              ? lerpAetherColorPalette(_beginPalette, _endPalette, curvedT)
              : _endPalette;
          final material = isAnimating
              ? _resolveMaterialAt(
                  curvedT,
                  alignBrightnessToEnd: _outgoingSnapshot != null,
                )
              : _endMaterial;
          return _ThemeTransitionScope(
            palette: palette,
            progress: curvedT,
            isTransitioning: isAnimating,
            child: Theme(
              data: material,
              child: stableChild!,
            ),
          );
        },
      ),
    );

    return _ThemeSnapshotBoundary(
      key: _snapshotBoundaryKey,
      onSizeChanged: _handleBoundaryResized,
      child: Stack(
        alignment: Alignment.topLeft,
        textDirection: textDirection,
        fit: StackFit.passthrough,
        children: <Widget>[
          liveTree,
          if (showSnapshot)
            Positioned.fill(
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: RepaintBoundary(
                    child: RawImage(
                      image: snapshot,
                      opacity: _snapshotOpacity,
                      fit: BoxFit.fill,
                      filterQuality: FilterQuality.low,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ThemeTransitionScope extends InheritedWidget {
  const _ThemeTransitionScope({
    required this.palette,
    required this.progress,
    required this.isTransitioning,
    required super.child,
  });

  final AetherColorPalette palette;
  final double progress;
  final bool isTransitioning;

  @override
  bool updateShouldNotify(_ThemeTransitionScope oldWidget) =>
      !identical(palette, oldWidget.palette) ||
      progress != oldWidget.progress ||
      isTransitioning != oldWidget.isTransitioning;
}

class _ThemeSnapshotBoundary extends SingleChildRenderObjectWidget {
  const _ThemeSnapshotBoundary({
    super.key,
    this.onSizeChanged,
    super.child,
  });

  final VoidCallback? onSizeChanged;

  @override
  _RenderThemeSnapshotBoundary createRenderObject(BuildContext context) {
    return _RenderThemeSnapshotBoundary(onSizeChanged: onSizeChanged);
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderThemeSnapshotBoundary renderObject,
  ) {
    renderObject.onSizeChanged = onSizeChanged;
  }
}

class _RenderThemeSnapshotBoundary extends RenderRepaintBoundary {
  _RenderThemeSnapshotBoundary({this.onSizeChanged});

  VoidCallback? onSizeChanged;
  Size? _lastSize;

  @override
  void performLayout() {
    super.performLayout();
    final prev = _lastSize;
    if (prev != null &&
        ((prev.width - size.width).abs() > 1.0 ||
            (prev.height - size.height).abs() > 1.0)) {
      onSizeChanged?.call();
    }
    _lastSize = size;
  }

  /// 直接从已提交的 [OffsetLayer] 同步创建 GPU 纹理句柄，避免因按钮按压脏标记
  /// 触发 `debugNeedsPaint` 断言，也无需延迟 1 帧等待异步回读。
  ({ui.Image image, Size size})? captureCommittedFrame({
    required double pixelRatio,
  }) {
    if (!attached || !hasSize || size.isEmpty) return null;
    final currentLayer = layer;
    if (currentLayer is! OffsetLayer ||
        !currentLayer.attached ||
        currentLayer.firstChild == null ||
        !currentLayer.supportsRasterization()) {
      return null;
    }
    final safeRatio = pixelRatio.isFinite && pixelRatio > 0 ? pixelRatio : 1.0;
    final width = (size.width * safeRatio).ceil();
    final height = (size.height * safeRatio).ceil();
    if (width <= 0 || height <= 0) return null;
    try {
      final image = currentLayer.toImageSync(
        Offset.zero & size,
        pixelRatio: safeRatio,
      );
      return (image: image, size: size);
    } catch (_) {
      return null;
    }
  }
}
