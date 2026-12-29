import 'dart:math' as math;

import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

/// 覆盖在画布之上的居中悬浮层容器（纯 GPU 纹理合成）：
/// - `LayoutBuilder` 置于 `AnimatedBuilder` 外层，动画期间 0 次布局重算；
/// - 整张浮层卡片（含 36px 阴影、圆角裁切与页面主体）整体包进 `RepaintBoundary` 作为 `AnimatedBuilder.child`，
///   展开/收起全程仅由 GPU 对单张缓存纹理做平移、微缩与透明度合成，彻底消除每帧 `saveLayer` 与大阴影重绘。
class WorkbenchCenterOverlay extends StatefulWidget {
  const WorkbenchCenterOverlay({
    super.key,
    required this.animation,
    required this.isActive,
    required this.maxWidth,
    required this.maxHeight,
    required this.topClearance,
    required this.onDismiss,
    required this.child,
  });

  final Animation<double> animation;
  final bool isActive;
  final double maxWidth;
  final double maxHeight;

  /// Windows 桌面端为顶部窗口控制条预留的安全距离；非桌面端可设较小值。
  final double topClearance;
  final VoidCallback onDismiss;
  final Widget child;

  @override
  State<WorkbenchCenterOverlay> createState() => _WorkbenchCenterOverlayState();
}

class _WorkbenchCenterOverlayState extends State<WorkbenchCenterOverlay> {
  static final ValueNotifier<double> _zeroScrim = ValueNotifier<double>(0.0);
  final AetherOverlayController _overlayController = AetherOverlayController();
  bool _syncScheduled = false;
  bool _targetOpen = false;

  void _scheduleOverlaySync(bool shouldOpen) {
    _targetOpen = shouldOpen;
    if (_overlayController.isOpen == shouldOpen || _syncScheduled) return;
    _syncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncScheduled = false;
      if (!mounted) return;
      if (_targetOpen && !_overlayController.isOpen) {
        _overlayController.open();
      } else if (!_targetOpen && _overlayController.isOpen) {
        _overlayController.close();
      }
    });
  }

  @override
  void initState() {
    super.initState();
    if (widget.isActive) {
      _scheduleOverlaySync(true);
    }
  }

  @override
  void didUpdateWidget(covariant WorkbenchCenterOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive != oldWidget.isActive) {
      _scheduleOverlaySync(widget.isActive);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final isDark = scheme.brightness == Brightness.dark;
    final scrimBaseAlpha = isDark ? 0.52 : 0.24;
    final safePad = MediaQuery.paddingOf(context);
    final viewInsets = MediaQuery.viewInsetsOf(context);

    return AetherOverlayAnchor(
      controller: _overlayController,
      layer: AetherOverlayLayer.dialog,
      modal: true,
      dismissible: true,
      dismissOnOutsideClick: true,
      morphEnabled: false,
      scrimFactor: _zeroScrim,
      onCancel: widget.onDismiss,
      builder: (context, anchor, viewport, controller) {
        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fromRect(
              rect: anchor,
              child: IgnorePointer(
                ignoring: !widget.isActive,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isMobileSheet = constraints.maxWidth < 600;
                    final double horizontalPad;
                    final double topPad;
                    final double bottomPad;
                    final double radius;
                    final double availW;
                    final double availH;

                    if (isMobileSheet) {
                      horizontalPad = 0.0;
                      topPad = safePad.top;
                      bottomPad = math.max(safePad.bottom, viewInsets.bottom);
                      radius = safePad.top > 0 ? 14.0 : 0.0;
                      availW = constraints.maxWidth;
                      availH = math.max(
                        240.0,
                        constraints.maxHeight - topPad - bottomPad,
                      );
                    } else {
                      horizontalPad = constraints.maxWidth >= 960 ? 32.0 : 16.0;
                      final baseBottomPad =
                          constraints.maxHeight >= 720 ? 24.0 : 16.0;
                      bottomPad = math.max(
                        math.max(baseBottomPad, safePad.bottom),
                        viewInsets.bottom,
                      );
                      final baseTopPad = widget.topClearance > baseBottomPad
                          ? widget.topClearance
                          : baseBottomPad;
                      topPad = math.max(baseTopPad, safePad.top);
                      radius = 16.0;
                      availW = (constraints.maxWidth - horizontalPad * 2)
                          .clamp(280.0, widget.maxWidth);
                      final maxAvailH = math.max(
                        0.0,
                        constraints.maxHeight - topPad - bottomPad,
                      );
                      availH = maxAvailH >= 280.0
                          ? maxAvailH.clamp(280.0, widget.maxHeight)
                          : math.min(
                              widget.maxHeight,
                              math.max(200.0, maxAvailH),
                            );
                    }

                    final surfaceRadius = isMobileSheet
                        ? BorderRadius.vertical(top: Radius.circular(radius))
                        : BorderRadius.circular(radius);

                    // 将阴影与主体打包为单张静态 GPU 纹理，展开/收起动画全程零重绘
                    final cachedSurface = RepaintBoundary(
                      child: Container(
                        key: const ValueKey('workbench_center_overlay_surface'),
                        width: availW,
                        height: availH,
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: surfaceRadius,
                          border: isMobileSheet
                              ? null
                              : Border.all(
                                  color: scheme.onSurface.withValues(
                                    alpha: isDark ? 0.10 : 0.08,
                                  ),
                                ),
                          boxShadow: isMobileSheet && radius == 0
                              ? null
                              : [
                                  BoxShadow(
                                    color: Colors.black.withValues(
                                      alpha: isDark ? 0.42 : 0.14,
                                    ),
                                    blurRadius: isMobileSheet ? 20 : 32,
                                    offset: Offset(
                                      0,
                                      isMobileSheet ? -4 : 14,
                                    ),
                                  ),
                                  if (!isMobileSheet)
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: isDark ? 0.22 : 0.05,
                                      ),
                                      blurRadius: 8,
                                      offset: const Offset(0, 2),
                                    ),
                                ],
                        ),
                        child: ClipRRect(
                          borderRadius: surfaceRadius,
                          child: widget.child,
                        ),
                      ),
                    );

                    return Stack(
                      children: [
                        // 半透明中性遮罩：仅在动画值变化时更新纯色透明度，不触及下方内容子树
                        Positioned.fill(
                          child: GestureDetector(
                            key: const ValueKey(
                              'workbench_center_overlay_scrim',
                            ),
                            behavior: HitTestBehavior.opaque,
                            onTap: widget.isActive ? widget.onDismiss : null,
                            child: AnimatedBuilder(
                              animation: widget.animation,
                              builder: (_, _) {
                                final t = widget.animation.value.clamp(
                                  0.0,
                                  1.0,
                                );
                                return ColoredBox(
                                  color: Colors.black
                                      .withValues(alpha: scrimBaseAlpha * t),
                                );
                              },
                            ),
                          ),
                        ),
                        // 居中悬浮页面主体：纯 GPU 合成变换，零布局零阴影重算
                        Positioned.fill(
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              horizontalPad,
                              topPad,
                              horizontalPad,
                              bottomPad,
                            ),
                            child: Align(
                              alignment: isMobileSheet
                                  ? Alignment.bottomCenter
                                  : Alignment.center,
                              child: AnimatedBuilder(
                                animation: widget.animation,
                                child: cachedSurface,
                                builder: (_, surfaceChild) {
                                  final t = widget.animation.value.clamp(
                                    0.0,
                                    1.0,
                                  );
                                  final scale = isMobileSheet
                                      ? 1.0
                                      : 0.965 + 0.035 * t;
                                  final translateY =
                                      (isMobileSheet ? 18.0 : 10.0) * (1.0 - t);
                                  return Transform.translate(
                                    offset: Offset(0, translateY),
                                    child: Transform.scale(
                                      scale: scale,
                                      alignment: Alignment.center,
                                      child: Opacity(
                                        opacity: t,
                                        child: surfaceChild,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        );
      },
      child: const SizedBox.expand(),
    );
  }
}
