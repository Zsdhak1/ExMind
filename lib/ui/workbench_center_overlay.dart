import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

/// 覆盖在画布之上的居中悬浮层容器：
/// - 画布保留在底层作为上下文不被切走或重置；
/// - 统一提供平滑展开/收起过渡（淡入 + 微缩 + 轻浮）、响应式最大宽高、点击遮罩收起与防穿透保护。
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
    final scrimColor = Colors.black.withValues(alpha: isDark ? 0.52 : 0.24);

    return IgnorePointer(
      ignoring: !isActive,
      child: AnimatedBuilder(
        animation: animation,
        builder: (context, overlayChild) {
          final t = animation.value.clamp(0.0, 1.0);
          final scale = 0.965 + 0.035 * t;
          final translateY = 12.0 * (1.0 - t);

          return Stack(
            children: [
              // 半透明中性遮罩：画布上下文清晰可辨，点击外部区域平滑收起
              Positioned.fill(
                child: GestureDetector(
                  key: const ValueKey('workbench_center_overlay_scrim'),
                  behavior: HitTestBehavior.opaque,
                  onTap: isActive ? onDismiss : null,
                  child: ColoredBox(
                    color: scrimColor.withValues(alpha: scrimColor.a * t),
                  ),
                ),
              ),
              // 居中悬浮页面主体：固定留出外边距与顶部窗口安全区，尺寸确定无跳位
              Positioned.fill(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final horizontalPad = constraints.maxWidth >= 960 ? 32.0 : 16.0;
                    final bottomPad = constraints.maxHeight >= 720 ? 24.0 : 16.0;
                    final topPad = topClearance > bottomPad
                        ? topClearance
                        : bottomPad;
                    final availW = (constraints.maxWidth - horizontalPad * 2)
                        .clamp(280.0, maxWidth);
                    final availH =
                        (constraints.maxHeight - topPad - bottomPad)
                            .clamp(280.0, maxHeight);

                    return Padding(
                      padding: EdgeInsets.fromLTRB(
                        horizontalPad,
                        topPad,
                        horizontalPad,
                        bottomPad,
                      ),
                      child: Align(
                        alignment: Alignment.center,
                        child: Opacity(
                          opacity: t,
                          child: Transform.translate(
                            offset: Offset(0, translateY),
                            child: Transform.scale(
                              scale: scale,
                              alignment: Alignment.center,
                              child: AnimatedContainer(
                                key: const ValueKey(
                                  'workbench_center_overlay_surface',
                                ),
                                duration: const Duration(milliseconds: 180),
                                curve: Curves.easeOutCubic,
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
                                        alpha: isDark ? 0.44 : 0.14,
                                      ),
                                      blurRadius: 36,
                                      offset: const Offset(0, 16),
                                    ),
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: isDark ? 0.24 : 0.05,
                                      ),
                                      blurRadius: 8,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(16),
                                  child: RepaintBoundary(child: overlayChild),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
        child: child,
      ),
    );
  }
}
