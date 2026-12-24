import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

/// 覆盖在画布之上的居中悬浮层容器（纯 GPU 纹理合成）：
/// - `LayoutBuilder` 置于 `AnimatedBuilder` 外层，动画期间 0 次布局重算；
/// - 整张浮层卡片（含 36px 阴影、圆角裁切与页面主体）整体包进 `RepaintBoundary` 作为 `AnimatedBuilder.child`，
///   展开/收起全程仅由 GPU 对单张缓存纹理做平移、微缩与透明度合成，彻底消除每帧 `saveLayer` 与大阴影重绘。
class WorkbenchCenterOverlay extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final isDark = scheme.brightness == Brightness.dark;
    final scrimBaseAlpha = isDark ? 0.52 : 0.24;

    return IgnorePointer(
      ignoring: !isActive,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final horizontalPad = constraints.maxWidth >= 960 ? 32.0 : 16.0;
          final bottomPad = constraints.maxHeight >= 720 ? 24.0 : 16.0;
          final topPad = topClearance > bottomPad ? topClearance : bottomPad;
          final availW = (constraints.maxWidth - horizontalPad * 2)
              .clamp(280.0, maxWidth);
          final availH = (constraints.maxHeight - topPad - bottomPad)
              .clamp(280.0, maxHeight);

          // 将阴影与主体打包为单张静态 GPU 纹理，展开/收起动画全程零重绘
          final cachedSurface = RepaintBoundary(
            child: Container(
              key: const ValueKey('workbench_center_overlay_surface'),
              width: availW,
              height: availH,
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: scheme.onSurface.withValues(
                    alpha: isDark ? 0.10 : 0.08,
                  ),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: isDark ? 0.42 : 0.14,
                    ),
                    blurRadius: 32,
                    offset: const Offset(0, 14),
                  ),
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
                borderRadius: BorderRadius.circular(16),
                child: child,
              ),
            ),
          );

          return Stack(
            children: [
              // 半透明中性遮罩：仅在动画值变化时更新纯色透明度，不触及下方内容子树
              Positioned.fill(
                child: GestureDetector(
                  key: const ValueKey('workbench_center_overlay_scrim'),
                  behavior: HitTestBehavior.opaque,
                  onTap: isActive ? onDismiss : null,
                  child: AnimatedBuilder(
                    animation: animation,
                    builder: (_, _) {
                      final t = animation.value.clamp(0.0, 1.0);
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
                    alignment: Alignment.center,
                    child: AnimatedBuilder(
                      animation: animation,
                      child: cachedSurface,
                      builder: (_, surfaceChild) {
                        final t = animation.value.clamp(0.0, 1.0);
                        final scale = 0.965 + 0.035 * t;
                        final translateY = 10.0 * (1.0 - t);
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
    );
  }
}
