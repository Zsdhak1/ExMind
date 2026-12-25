import 'dart:math' as math;

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../models/onboarding_state.dart';
import '../state/onboarding_controller.dart';
import 'exmind_tooltip.dart';

/// 解析真实 UI 控件或目标节点在全局坐标系下的屏幕矩形。
typedef OnboardingAnchorRectResolver = Rect? Function(
  OnboardingAnchorId anchor,
  String? focusNodeId,
);

/// 延迟按需教学（Deferred Feature Teaching）礼貌询问弹窗。
///
/// 无论用户通过按钮选择还是点击遮罩/按 Esc 关闭，均保证 `onAccept` 或 `onDecline`
/// 仅被调用一次。
Future<void> showDeferredFeatureTeachingDialog(
  BuildContext context, {
  required DeferredFeatureLesson lesson,
  required VoidCallback onAccept,
  required void Function({required bool neverAskAgain}) onDecline,
}) async {
  var handled = false;
  await showAetherDialog<void>(
    context: context,
    width: 440,
    barrierDismissible: true,
    builder: (dialogContext) {
      final colors = AetherTheme.colorsOf(dialogContext);
      final isDark = colors.scheme.brightness == Brightness.dark;
      final hairline = colors.onSurface.withValues(alpha: isDark ? 0.10 : 0.08);

      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: isDark ? 0.18 : 0.10),
                  borderRadius: BorderRadius.circular(8),
                ),
                alignment: Alignment.center,
                child: AetherIcon(
                  AetherIcons.lightbulb,
                  size: 18,
                  color: colors.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '是否开始教学？',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                    color: colors.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              AetherTag(
                label: lesson.estimatedTime,
                size: AetherControlSize.small,
                tone: AetherTone.primary,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            lesson.title,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.15,
              color: colors.onSurface,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            lesson.promptQuestion,
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: hairline),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: AetherIcon(
                    AetherIcons.info,
                    size: 14,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    lesson.summary,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.45,
                      color: colors.onSurface.withValues(alpha: 0.88),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              AetherButton(
                key: const ValueKey('deferred_teaching_never_btn'),
                label: '不再提示这类教学',
                variant: AetherButtonVariant.text,
                tone: AetherTone.neutral,
                size: AetherControlSize.small,
                onPressed: () {
                  if (handled) return;
                  handled = true;
                  Navigator.of(dialogContext).pop();
                  onDecline(neverAskAgain: true);
                },
              ),
              AetherButton(
                key: const ValueKey('deferred_teaching_decline_btn'),
                label: '暂不需要',
                variant: AetherButtonVariant.tonal,
                tone: AetherTone.neutral,
                size: AetherControlSize.small,
                onPressed: () {
                  if (handled) return;
                  handled = true;
                  Navigator.of(dialogContext).pop();
                  onDecline(neverAskAgain: false);
                },
              ),
              AetherButton(
                key: const ValueKey('deferred_teaching_accept_btn'),
                label: '开始教学',
                leadingIcon: AetherIcons.autoAwesome,
                variant: AetherButtonVariant.filled,
                size: AetherControlSize.small,
                onPressed: () {
                  if (handled) return;
                  handled = true;
                  Navigator.of(dialogContext).pop();
                  onAccept();
                },
              ),
            ],
          ),
        ],
      );
    },
  );

  if (!handled) {
    handled = true;
    onDecline(neverAskAgain: false);
  }
}

/// ExMind 5 模式交互式新手引导视觉浮层。
///
/// 统一承载：
/// 1. Product Tour（暗幕挖空 + 锚点卡片）
/// 2. Interactive Walkthrough（非阻塞顶部紧凑横幅 + 实时目标节点脉冲框 + 庆祝卡片）
/// 3. Coach Marks（非阻塞精准指向气泡 + 实绘方向箭头）
/// 4. Feature Spotlight（暗幕挖空 + 挖空区域点击透传 + 锚点讲解卡片）
/// 5. Checklist（右下角可折叠渐进式任务清单胶囊 / 卡片）
class OnboardingOverlayLayer extends StatefulWidget {
  const OnboardingOverlayLayer({
    super.key,
    required this.controller,
    required this.resolveAnchorGlobalRect,
    required this.onFocusNode,
    required this.onJumpToChecklistItem,
    required this.onResetTutorialProject,
    required this.onSpotlightPrimaryAction,
    required this.onOpenGuideSheet,
    required this.onOpenProjectHome,
    this.repaintListenable,
    this.topSafe = 0.0,
    this.bottomSafe = 0.0,
    this.leftSafe = 0.0,
    this.rightSafe = 0.0,
    this.topToolbarReserve = 56.0,
    this.leftReserve = 0.0,
    this.rightReserve = 0.0,
    this.bottomRightPillReserve = 56.0,
    this.suppressOverlays = false,
  });

  final OnboardingController controller;
  final OnboardingAnchorRectResolver resolveAnchorGlobalRect;
  final ValueChanged<String> onFocusNode;
  final ValueChanged<String> onJumpToChecklistItem;
  final VoidCallback onResetTutorialProject;
  final ValueChanged<SpotlightLesson> onSpotlightPrimaryAction;
  final VoidCallback onOpenGuideSheet;
  final VoidCallback onOpenProjectHome;
  final Listenable? repaintListenable;
  final double topSafe;
  final double bottomSafe;
  final double leftSafe;
  final double rightSafe;
  final double topToolbarReserve;
  final double leftReserve;
  final double rightReserve;
  final double bottomRightPillReserve;
  final bool suppressOverlays;

  @override
  State<OnboardingOverlayLayer> createState() => _OnboardingOverlayLayerState();
}

enum _CardSide { top, bottom, left, right }

class _AnchoredPlacement {
  const _AnchoredPlacement({
    required this.side,
    required this.left,
    required this.top,
    required this.bottom,
    required this.right,
    required this.width,
    required this.maxHeight,
    required this.estimatedRect,
  });

  final _CardSide? side;
  final double? left;
  final double? top;
  final double? bottom;
  final double? right;
  final double width;
  final double maxHeight;
  final Rect estimatedRect;
}

class _OnboardingOverlayLayerState extends State<OnboardingOverlayLayer>
    with SingleTickerProviderStateMixin {
  final GlobalKey _overlayStackKey = GlobalKey();
  final GlobalKey _walkthroughBannerKey = GlobalKey();

  late Listenable _mergedListenable;
  late final AnimationController _pulseController;

  bool _reduceMotion = false;
  String _lastAnchorStateKey = '';
  int _remeasureAttempts = 0;
  bool _remeasureScheduled = false;
  Size _lastViewportSize = Size.zero;

  @override
  void initState() {
    super.initState();
    _mergedListenable = _buildMergedListenable();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion =
        AetherTheme.motionOf(context).reduceMotion ||
        MediaQuery.disableAnimationsOf(context);
    _syncPulseAnimation();
  }

  @override
  void didUpdateWidget(covariant OnboardingOverlayLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
    if (oldWidget.controller != widget.controller ||
        oldWidget.repaintListenable != widget.repaintListenable) {
      _mergedListenable = _buildMergedListenable();
    }
    if (oldWidget.suppressOverlays != widget.suppressOverlays) {
      _remeasureAttempts = 0;
      _syncPulseAnimation();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _pulseController.dispose();
    super.dispose();
  }

  Listenable _buildMergedListenable() {
    return Listenable.merge(<Listenable?>[
      widget.controller,
      widget.repaintListenable,
    ]);
  }

  void _onControllerChanged() {
    _syncPulseAnimation();
  }

  bool get _needsPulseAnimation {
    final c = widget.controller;
    if (c.activeMode == OnboardingMode.featureSpotlight) return true;
    if (widget.suppressOverlays) return false;
    return c.activeMode == OnboardingMode.productTour ||
        c.activeMode == OnboardingMode.interactiveWalkthrough;
  }

  void _syncPulseAnimation() {
    if (!mounted) return;
    if (_reduceMotion || !_needsPulseAnimation) {
      if (_pulseController.isAnimating) {
        _pulseController.stop();
      }
      if (_pulseController.value != 0.0) {
        _pulseController.value = 0.0;
      }
      return;
    }
    if (!_pulseController.isAnimating) {
      _pulseController.repeat(reverse: true);
    }
  }

  String _computeAnchorStateKey(OnboardingController c) {
    return '${c.activeMode.name}|${c.tourStepIndex}|${c.walkthroughStepIndex}|'
        '${c.spotlightStepIndex}|${c.activeCoachMark?.id ?? ""}|'
        '${c.walkthroughCelebrationVisible}|${widget.suppressOverlays}';
  }

  void _schedulePostFrameRemeasure({required bool force}) {
    if (_remeasureScheduled) return;
    if (!force && _remeasureAttempts >= 2) return;
    _remeasureScheduled = true;
    if (!force) {
      _remeasureAttempts++;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _remeasureScheduled = false;
      if (mounted) {
        setState(() {});
      }
    });
  }

  Rect? _resolveLocalRect(OnboardingAnchorId anchor, String? focusNodeId) {
    final globalRect = widget.resolveAnchorGlobalRect(anchor, focusNodeId);
    if (globalRect == null || !globalRect.isFinite || globalRect.isEmpty) {
      return null;
    }
    final renderObject = _overlayStackKey.currentContext?.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) {
      return null;
    }
    final topLeft = renderObject.globalToLocal(globalRect.topLeft);
    final bottomRight = renderObject.globalToLocal(globalRect.bottomRight);
    final local = Rect.fromPoints(topLeft, bottomRight);
    if (!local.isFinite || local.isEmpty) {
      return null;
    }
    return local;
  }

  Rect? _measureWalkthroughBannerRect(Size viewport) {
    final renderObject = _walkthroughBannerKey.currentContext
        ?.findRenderObject();
    final stackBox = _overlayStackKey.currentContext?.findRenderObject();
    if (renderObject is RenderBox &&
        renderObject.hasSize &&
        stackBox is RenderBox &&
        stackBox.hasSize) {
      final topLeft = stackBox.globalToLocal(
        renderObject.localToGlobal(Offset.zero),
      );
      final bottomRight = stackBox.globalToLocal(
        renderObject.localToGlobal(
          Offset(renderObject.size.width, renderObject.size.height),
        ),
      );
      final measured = Rect.fromPoints(topLeft, bottomRight);
      if (measured.isFinite && !measured.isEmpty) {
        return measured.inflate(6);
      }
    }
    final bounds = _topCenterHorizontalBounds(viewport);
    final width = math.min(620.0, bounds.width);
    final left = bounds.left + (bounds.width - width) * 0.5;
    final top = widget.topSafe + widget.topToolbarReserve + 4;
    return Rect.fromLTWH(left, top, width, 118);
  }

  ({double left, double width}) _topCenterHorizontalBounds(Size viewport) {
    var availLeft = widget.leftSafe + widget.leftReserve + 12.0;
    var availRight =
        viewport.width - widget.rightSafe - widget.rightReserve - 12.0;
    if (availRight - availLeft < 280.0) {
      availLeft = widget.leftSafe + 12.0;
      availRight = math.max(
        availLeft + 240.0,
        viewport.width - widget.rightSafe - 12.0,
      );
    }
    return (left: availLeft, width: math.max(200.0, availRight - availLeft));
  }

  Rect _safeViewportRect(Size viewport) {
    final left = (widget.leftSafe + 12.0).clamp(0.0, viewport.width);
    final right = (viewport.width - widget.rightSafe - 12.0).clamp(
      left,
      viewport.width,
    );
    final top = (widget.topSafe + 12.0).clamp(0.0, viewport.height);
    final bottom = (viewport.height - widget.bottomSafe - 12.0).clamp(
      top,
      viewport.height,
    );
    return Rect.fromLTRB(left, top, right, bottom);
  }

  Rect? _prepareCutoutRect(Rect? rawRect, Size viewport) {
    if (rawRect == null || rawRect.isEmpty) return null;
    final viewportRect = Offset.zero & viewport;
    if (!rawRect.overlaps(viewportRect)) return null;
    final isHuge =
        rawRect.width > viewport.width * 0.72 &&
        rawRect.height > viewport.height * 0.72;
    final expanded = isHuge ? rawRect : rawRect.inflate(8.0);
    final clamped = expanded.intersect(viewportRect.deflate(3.0));
    if (clamped.isEmpty) return null;
    return clamped;
  }

  bool _isLargeWorkspaceAnchor(Rect? rect, Size viewport) {
    if (rect == null) return true;
    return rect.width > viewport.width * 0.65 &&
        rect.height > viewport.height * 0.65;
  }

  _AnchoredPlacement _computeModalCardPlacement({
    required Rect? cutoutRect,
    required Size viewport,
    required Rect safeRect,
    required double preferredWidth,
    required double estimatedHeight,
  }) {
    final cardWidth = math.min(preferredWidth, math.max(220.0, safeRect.width));
    final maxAllowedHeight = math.max(160.0, safeRect.height);
    final estH = math.min(estimatedHeight, maxAllowedHeight);

    if (cutoutRect == null || _isLargeWorkspaceAnchor(cutoutRect, viewport)) {
      final left = (safeRect.left + (safeRect.width - cardWidth) * 0.5)
          .clamp(
            safeRect.left,
            math.max(safeRect.left, safeRect.right - cardWidth),
          )
          .toDouble();
      final bottomGap = math.max(16.0, widget.bottomSafe + 20.0);
      final top = (viewport.height - bottomGap - estH)
          .clamp(safeRect.top, math.max(safeRect.top, safeRect.bottom - estH))
          .toDouble();
      return _AnchoredPlacement(
        side: null,
        left: left,
        top: null,
        bottom: (viewport.height - (top + estH))
            .clamp(
              widget.bottomSafe + 12.0,
              math.max(
                widget.bottomSafe + 12.0,
                viewport.height - safeRect.top - 120.0,
              ),
            )
            .toDouble(),
        right: null,
        width: cardWidth,
        maxHeight: maxAllowedHeight,
        estimatedRect: Rect.fromLTWH(left, top, cardWidth, estH),
      );
    }

    const gap = 14.0;
    final minLeft = safeRect.left;
    final maxLeft = math.max(minLeft, safeRect.right - cardWidth);
    final minTop = safeRect.top;
    final maxTop = math.max(minTop, safeRect.bottom - estH);

    final candidates = <(_CardSide, _AnchoredPlacement)>[
      // Prefer bottom
      () {
        final left = (cutoutRect.center.dx - cardWidth * 0.5).clamp(
          minLeft,
          maxLeft,
        );
        final top = cutoutRect.bottom + gap;
        final availH = math.max(120.0, safeRect.bottom - top);
        return (
          _CardSide.bottom,
          _AnchoredPlacement(
            side: _CardSide.bottom,
            left: left,
            top: top,
            bottom: null,
            right: null,
            width: cardWidth,
            maxHeight: availH,
            estimatedRect: Rect.fromLTWH(left, top, cardWidth, estH),
          ),
        );
      }(),
      // Flip top
      () {
        final left = (cutoutRect.center.dx - cardWidth * 0.5).clamp(
          minLeft,
          maxLeft,
        );
        final anchorBottom = cutoutRect.top - gap;
        final top = anchorBottom - estH;
        final availH = math.max(120.0, anchorBottom - safeRect.top);
        return (
          _CardSide.top,
          _AnchoredPlacement(
            side: _CardSide.top,
            left: left,
            top: null,
            bottom: viewport.height - anchorBottom,
            right: null,
            width: cardWidth,
            maxHeight: availH,
            estimatedRect: Rect.fromLTWH(left, top, cardWidth, estH),
          ),
        );
      }(),
      // Flip right
      () {
        final left = cutoutRect.right + gap;
        final top = (cutoutRect.center.dy - estH * 0.5).clamp(minTop, maxTop);
        return (
          _CardSide.right,
          _AnchoredPlacement(
            side: _CardSide.right,
            left: left,
            top: top,
            bottom: null,
            right: null,
            width: cardWidth,
            maxHeight: math.max(120.0, safeRect.bottom - top),
            estimatedRect: Rect.fromLTWH(left, top, cardWidth, estH),
          ),
        );
      }(),
      // Flip left
      () {
        final anchorRight = cutoutRect.left - gap;
        final left = anchorRight - cardWidth;
        final top = (cutoutRect.center.dy - estH * 0.5).clamp(minTop, maxTop);
        return (
          _CardSide.left,
          _AnchoredPlacement(
            side: _CardSide.left,
            left: null,
            top: top,
            bottom: null,
            right: viewport.width - anchorRight,
            width: cardWidth,
            maxHeight: math.max(120.0, safeRect.bottom - top),
            estimatedRect: Rect.fromLTWH(left, top, cardWidth, estH),
          ),
        );
      }(),
    ];

    for (final (_, placement) in candidates) {
      final r = placement.estimatedRect;
      final fitsSafe =
          r.left >= safeRect.left - 0.5 &&
          r.right <= safeRect.right + 0.5 &&
          r.top >= safeRect.top - 0.5 &&
          r.bottom <= safeRect.bottom + 0.5;
      if (fitsSafe && !r.overlaps(cutoutRect)) {
        return placement;
      }
    }

    // Fallback: pick side with most clearance and clamp inside safeRect.
    final clearances = <(_CardSide, double)>[
      (_CardSide.bottom, safeRect.bottom - cutoutRect.bottom),
      (_CardSide.top, cutoutRect.top - safeRect.top),
      (_CardSide.right, safeRect.right - cutoutRect.right),
      (_CardSide.left, cutoutRect.left - safeRect.left),
    ]..sort((a, b) => b.$2.compareTo(a.$2));

    final bestSide = clearances.first.$1;
    double left;
    double top;
    switch (bestSide) {
      case _CardSide.bottom:
        left = (cutoutRect.center.dx - cardWidth * 0.5).clamp(minLeft, maxLeft);
        top = (cutoutRect.bottom + gap).clamp(minTop, maxTop);
      case _CardSide.top:
        left = (cutoutRect.center.dx - cardWidth * 0.5).clamp(minLeft, maxLeft);
        top = (cutoutRect.top - gap - estH).clamp(minTop, maxTop);
      case _CardSide.right:
        left = (cutoutRect.right + gap).clamp(minLeft, maxLeft);
        top = (cutoutRect.center.dy - estH * 0.5).clamp(minTop, maxTop);
      case _CardSide.left:
        left = (cutoutRect.left - gap - cardWidth).clamp(minLeft, maxLeft);
        top = (cutoutRect.center.dy - estH * 0.5).clamp(minTop, maxTop);
    }

    return _AnchoredPlacement(
      side: bestSide,
      left: left,
      top: top,
      bottom: null,
      right: null,
      width: cardWidth,
      maxHeight: math.max(120.0, safeRect.bottom - top),
      estimatedRect: Rect.fromLTWH(left, top, cardWidth, estH),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final viewport = constraints.biggest;
        if (viewport.isEmpty) {
          return const SizedBox.shrink();
        }
        if (_lastViewportSize != viewport) {
          _lastViewportSize = viewport;
          if (widget.controller.activeMode != OnboardingMode.none) {
            _schedulePostFrameRemeasure(force: true);
          }
        }

        return ListenableBuilder(
          listenable: _mergedListenable,
          builder: (context, _) {
            final c = widget.controller;
            final stateKey = _computeAnchorStateKey(c);
            final stateChanged = stateKey != _lastAnchorStateKey;
            if (stateChanged) {
              _lastAnchorStateKey = stateKey;
              _remeasureAttempts = 0;
              if (c.activeMode != OnboardingMode.none) {
                _schedulePostFrameRemeasure(force: true);
              }
            }

            final colors = AetherTheme.colorsOf(context);
            final isDark = colors.scheme.brightness == Brightness.dark;
            final safeRect = _safeViewportRect(viewport);
            final suppress = widget.suppressOverlays;

            final children = <Widget>[];

            // 1. Mode 2 — Interactive Walkthrough target node live highlight ring (non-blocking).
            if (!suppress &&
                c.activeMode == OnboardingMode.interactiveWalkthrough) {
              final step = c.currentWalkthroughStep;
              if (step != null) {
                final targetRect = _resolveLocalRect(
                  OnboardingAnchorId.canvasWorkspace,
                  step.targetNodeId,
                );
                if (targetRect == null) {
                  _schedulePostFrameRemeasure(force: false);
                } else {
                  final ringWidget = _buildWalkthroughTargetRing(
                    targetRect: targetRect,
                    viewport: viewport,
                    colors: colors,
                    isDark: isDark,
                  );
                  if (ringWidget != null) {
                    children.add(ringWidget);
                  }
                }
              }
            }

            // 2. Mode 5 — Checklist floating pill / expanded card (bottom-right, non-blocking).
            if (!suppress && c.checklistVisible) {
              children.add(
                _buildChecklistOverlay(
                  controller: c,
                  viewport: viewport,
                  colors: colors,
                  isDark: isDark,
                ),
              );
            }

            // 3. Mode 2 — Interactive Walkthrough compact top banner & Celebration card (non-blocking).
            if (!suppress &&
                c.activeMode == OnboardingMode.interactiveWalkthrough) {
              final step = c.currentWalkthroughStep;
              if (step != null) {
                children.add(
                  _buildWalkthroughBanner(
                    controller: c,
                    step: step,
                    viewport: viewport,
                    colors: colors,
                    isDark: isDark,
                  ),
                );
              }
            }
            if (!suppress && c.walkthroughCelebrationVisible) {
              children.add(
                _buildWalkthroughCelebrationCard(
                  controller: c,
                  viewport: viewport,
                  colors: colors,
                  isDark: isDark,
                ),
              );
            }

            // 4. Mode 3 — Coach Marks (non-blocking directional callout).
            if (!suppress && c.activeCoachMark != null) {
              final cue = c.activeCoachMark!;
              var anchorRect = _resolveLocalRect(cue.anchor, cue.targetNodeId);
              if (anchorRect == null && cue.targetNodeId != null) {
                anchorRect = _resolveLocalRect(
                  OnboardingAnchorId.canvasWorkspace,
                  cue.targetNodeId,
                );
              }
              if (anchorRect == null) {
                _schedulePostFrameRemeasure(force: false);
              } else if (anchorRect.overlaps(Offset.zero & viewport)) {
                children.addAll(
                  _buildCoachMarkLayer(
                    controller: c,
                    cue: cue,
                    anchorRect: anchorRect,
                    viewport: viewport,
                    safeRect: safeRect,
                    colors: colors,
                    isDark: isDark,
                  ),
                );
              }
            }

            // 5. Mode 1 — Product Tour (modal scrim with cutout + smart-positioned card).
            if (!suppress && c.activeMode == OnboardingMode.productTour) {
              final step = c.currentTourStep;
              if (step != null) {
                final rawAnchor = _resolveLocalRect(
                  step.anchor,
                  step.focusNodeId,
                );
                if (rawAnchor == null) {
                  _schedulePostFrameRemeasure(force: false);
                }
                children.add(
                  _buildProductTourOverlay(
                    controller: c,
                    step: step,
                    rawAnchorRect: rawAnchor,
                    viewport: viewport,
                    safeRect: safeRect,
                    colors: colors,
                    isDark: isDark,
                  ),
                );
              }
            }

            // 6. Mode 4 — Feature Spotlight (topmost; still rendered when suppressOverlays == true).
            if (c.activeMode == OnboardingMode.featureSpotlight) {
              final lesson = c.currentSpotlightLesson;
              if (lesson != null) {
                final rawAnchor = _resolveLocalRect(
                  lesson.anchor,
                  lesson.focusNodeId,
                );
                if (rawAnchor == null) {
                  _schedulePostFrameRemeasure(force: false);
                }
                children.add(
                  _buildSpotlightOverlay(
                    controller: c,
                    lesson: lesson,
                    rawAnchorRect: rawAnchor,
                    viewport: viewport,
                    safeRect: safeRect,
                    colors: colors,
                    isDark: isDark,
                  ),
                );
              }
            }

            return Stack(
              key: _overlayStackKey,
              fit: StackFit.expand,
              clipBehavior: Clip.none,
              children: children,
            );
          },
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Shared restrained AUI surface decoration
  // ---------------------------------------------------------------------------

  Color _cardSurfaceColor(AetherColorPalette colors, bool isDark) =>
      isDark ? colors.surfaceContainerHigh : colors.surface;

  Color _hairlineBorderColor(AetherColorPalette colors, bool isDark) =>
      colors.onSurface.withValues(alpha: isDark ? 0.11 : 0.09);

  List<BoxShadow> _cardShadows(bool isDark) => isDark
      ? <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.40),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.22),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ]
      : <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.10),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 5,
            offset: const Offset(0, 1),
          ),
        ];

  BoxDecoration _floatingCardDecoration(
    AetherColorPalette colors,
    bool isDark, {
    double radius = 14.0,
    Color? borderColor,
  }) {
    return BoxDecoration(
      color: _cardSurfaceColor(colors, isDark),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: borderColor ?? _hairlineBorderColor(colors, isDark),
      ),
      boxShadow: _cardShadows(isDark),
    );
  }

  Widget _buildTipChip(String text, AetherColorPalette colors, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: colors.onSurface.withValues(alpha: isDark ? 0.08 : 0.06),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1.5),
            child: AetherIcon(
              AetherIcons.lightbulb,
              size: 13.5,
              color: colors.primary,
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProgressDots({
    required int total,
    required int activeIndex,
    required AetherColorPalette colors,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < total; i++) ...[
          if (i > 0) const SizedBox(width: 5),
          AnimatedContainer(
            duration: _reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            width: i == activeIndex ? 16 : 5,
            height: 5,
            decoration: BoxDecoration(
              color: i == activeIndex
                  ? colors.primary
                  : colors.onSurface.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        ],
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Mode 1: Product Tour
  // ---------------------------------------------------------------------------

  Widget _buildProductTourOverlay({
    required OnboardingController controller,
    required OnboardingTourStep step,
    required Rect? rawAnchorRect,
    required Size viewport,
    required Rect safeRect,
    required AetherColorPalette colors,
    required bool isDark,
  }) {
    final cutoutRect = _prepareCutoutRect(rawAnchorRect, viewport);
    final idx = controller.tourStepIndex;
    final total = controller.tourSteps.length;
    final placement = _computeModalCardPlacement(
      cutoutRect: cutoutRect,
      viewport: viewport,
      safeRect: safeRect,
      preferredWidth: 360.0,
      estimatedHeight: step.tip != null ? 256.0 : 212.0,
    );

    final scrimColor = colors.scrim.withValues(alpha: isDark ? 0.56 : 0.42);

    return Positioned.fill(
      key: const ValueKey('onboarding_tour_overlay'),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Dimmed scrim with real cutout + absorbs pointer/wheel outside the tour card.
          Positioned.fill(
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (_) {},
              onPointerSignal: (_) {},
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {},
                child: AnimatedBuilder(
                  animation: _pulseController,
                  builder: (_, _) => CustomPaint(
                    painter: _ScrimCutoutPainter(
                      scrimColor: scrimColor,
                      ringColor: colors.primary,
                      cutoutRect: cutoutRect,
                      cutoutRadius: 12.0,
                      pulseValue: _reduceMotion ? 0.0 : _pulseController.value,
                      reduceMotion: _reduceMotion,
                      isDark: isDark,
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Smart-positioned Tour card.
          Positioned(
            left: placement.left,
            top: placement.top,
            right: placement.right,
            bottom: placement.bottom,
            width: placement.width,
            child: AetherWindowInteractive(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 360.0,
                  maxHeight: placement.maxHeight,
                ),
                child: DecoratedBox(
                  key: const ValueKey('onboarding_tour_card'),
                  decoration: _floatingCardDecoration(colors, isDark),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            AetherTag(
                              label: '分区导览 ${idx + 1} / $total',
                              size: AetherControlSize.small,
                              tone: AetherTone.primary,
                            ),
                            const Spacer(),
                            _buildProgressDots(
                              total: total,
                              activeIndex: idx,
                              colors: colors,
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          step.title,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                            color: colors.onSurface,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          step.description,
                          style: TextStyle(
                            fontSize: 12.8,
                            height: 1.5,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        if (step.tip != null &&
                            step.tip!.trim().isNotEmpty) ...[
                          const SizedBox(height: 10),
                          _buildTipChip(step.tip!, colors, isDark),
                        ],
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              AetherButton(
                                key: const ValueKey('onboarding_tour_skip_btn'),
                                label: '跳过导览',
                                variant: AetherButtonVariant.text,
                                tone: AetherTone.neutral,
                                size: AetherControlSize.small,
                                onPressed: () => controller.skipProductTour(
                                  enterWalkthrough: false,
                                ),
                              ),
                              Wrap(
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  if (idx > 0)
                                    AetherButton(
                                      key: const ValueKey(
                                        'onboarding_tour_prev_btn',
                                      ),
                                      label: '上一步',
                                      variant: AetherButtonVariant.outlined,
                                      tone: AetherTone.neutral,
                                      size: AetherControlSize.small,
                                      onPressed: controller.prevTourStep,
                                    ),
                                  AetherButton(
                                    key: const ValueKey(
                                      'onboarding_tour_next_btn',
                                    ),
                                    label: step.ctaLabel ?? '下一步',
                                    trailingIcon: idx < total - 1
                                        ? AetherIcons.arrowForward
                                        : AetherIcons.playArrow,
                                    variant: AetherButtonVariant.filled,
                                    size: AetherControlSize.small,
                                    onPressed: controller.nextTourStep,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Mode 2: Interactive Walkthrough (strictly non-blocking)
  // ---------------------------------------------------------------------------

  Widget? _buildWalkthroughTargetRing({
    required Rect targetRect,
    required Size viewport,
    required AetherColorPalette colors,
    required bool isDark,
  }) {
    final viewportRect = Offset.zero & viewport;
    if (!targetRect.overlaps(viewportRect.inflate(36))) {
      return null;
    }
    const pad = 12.0;
    final outerRect = targetRect.inflate(pad);
    return Positioned.fromRect(
      rect: outerRect,
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: _pulseController,
          builder: (_, _) => CustomPaint(
            key: const ValueKey('onboarding_walkthrough_target_ring'),
            painter: _TargetNodeRingPainter(
              color: colors.primary,
              inset: pad,
              pulseValue: _reduceMotion ? 0.0 : _pulseController.value,
              reduceMotion: _reduceMotion,
              isDark: isDark,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWalkthroughBanner({
    required OnboardingController controller,
    required WalkthroughStep step,
    required Size viewport,
    required AetherColorPalette colors,
    required bool isDark,
  }) {
    final total = controller.walkthroughSteps.length;
    final hBounds = _topCenterHorizontalBounds(viewport);
    final maxBannerWidth = math.min(620.0, hBounds.width);
    final top = widget.topSafe + widget.topToolbarReserve + 6.0;

    return Positioned(
      top: top,
      left: hBounds.left,
      width: hBounds.width,
      child: Align(
        alignment: Alignment.topCenter,
        child: AetherWindowInteractive(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxBannerWidth),
            child: KeyedSubtree(
              key: _walkthroughBannerKey,
              child: DecoratedBox(
                key: const ValueKey('onboarding_walkthrough_banner'),
                decoration: _floatingCardDecoration(
                  colors,
                  isDark,
                  radius: 12.0,
                  borderColor: colors.primary.withValues(
                    alpha: isDark ? 0.34 : 0.24,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 9),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: colors.primary,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '实战 ${step.stepNumber} / $total',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: colors.onPrimary,
                                fontFeatures: const <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              step.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.1,
                                color: colors.onSurface,
                              ),
                            ),
                          ),
                          if (step.shortcutBadges.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Wrap(
                              spacing: 4,
                              runSpacing: 4,
                              children: [
                                for (final keyLabel in step.shortcutBadges)
                                  AetherKbd(keyLabel, small: true),
                              ],
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        step.instruction,
                        style: TextStyle(
                          fontSize: 12.4,
                          height: 1.45,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        alignment: WrapAlignment.end,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          AetherButton(
                            key: const ValueKey('onboarding_wt_focus_btn'),
                            label: '定位节点',
                            leadingIcon: AetherIcons.myLocation,
                            variant: AetherButtonVariant.tonal,
                            tone: AetherTone.primary,
                            size: AetherControlSize.small,
                            onPressed: () =>
                                widget.onFocusNode(step.targetNodeId),
                          ),
                          AetherButton(
                            key: const ValueKey('onboarding_wt_skip_btn'),
                            label: '跳过此步',
                            variant: AetherButtonVariant.text,
                            tone: AetherTone.neutral,
                            size: AetherControlSize.small,
                            onPressed: controller.skipCurrentWalkthroughStep,
                          ),
                          AetherButton(
                            key: const ValueKey('onboarding_wt_pause_btn'),
                            label: '暂停',
                            leadingIcon: AetherIcons.pause,
                            variant: AetherButtonVariant.text,
                            tone: AetherTone.neutral,
                            size: AetherControlSize.small,
                            onPressed: controller.pauseWalkthrough,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWalkthroughCelebrationCard({
    required OnboardingController controller,
    required Size viewport,
    required AetherColorPalette colors,
    required bool isDark,
  }) {
    final hBounds = _topCenterHorizontalBounds(viewport);
    final maxWidth = math.min(480.0, hBounds.width);
    final top = widget.topSafe + widget.topToolbarReserve + 8.0;

    return Positioned(
      top: top,
      left: hBounds.left,
      width: hBounds.width,
      child: Align(
        alignment: Alignment.topCenter,
        child: AetherWindowInteractive(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: DecoratedBox(
              key: const ValueKey('onboarding_walkthrough_celebration'),
              decoration: _floatingCardDecoration(
                colors,
                isDark,
                radius: 14.0,
                borderColor: colors.success.withValues(
                  alpha: isDark ? 0.36 : 0.28,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: colors.successContainer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          alignment: Alignment.center,
                          child: AetherIcon(
                            AetherIcons.checkCircle,
                            filled: true,
                            size: 19,
                            color: colors.success,
                          ),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '已完成全部 5 步核心实战',
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.15,
                                  color: colors.onSurface,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '你已熟练掌握 ExMind 核心操作，随时可前往项目主页新建导图，或重置示例继续练习。',
                                style: TextStyle(
                                  fontSize: 12.4,
                                  height: 1.45,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        AetherButton(
                          key: const ValueKey(
                            'onboarding_celebration_reset_btn',
                          ),
                          label: '重置再练一次',
                          leadingIcon: AetherIcons.restartAlt,
                          variant: AetherButtonVariant.text,
                          tone: AetherTone.neutral,
                          size: AetherControlSize.small,
                          onPressed: widget.onResetTutorialProject,
                        ),
                        AetherButton(
                          key: const ValueKey(
                            'onboarding_celebration_home_btn',
                          ),
                          label: '打开项目主页',
                          leadingIcon: AetherIcons.home,
                          variant: AetherButtonVariant.tonal,
                          tone: AetherTone.primary,
                          size: AetherControlSize.small,
                          onPressed: () {
                            controller.dismissWalkthroughCelebration();
                            widget.onOpenProjectHome();
                          },
                        ),
                        AetherButton(
                          key: const ValueKey(
                            'onboarding_celebration_close_btn',
                          ),
                          label: '完成',
                          leadingIcon: AetherIcons.check,
                          variant: AetherButtonVariant.filled,
                          size: AetherControlSize.small,
                          onPressed: controller.dismissWalkthroughCelebration,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Mode 3: Coach Marks (strictly non-blocking + painted directional pointer)
  // ---------------------------------------------------------------------------

  List<Widget> _buildCoachMarkLayer({
    required OnboardingController controller,
    required CoachMarkCue cue,
    required Rect anchorRect,
    required Size viewport,
    required Rect safeRect,
    required AetherColorPalette colors,
    required bool isDark,
  }) {
    final result = <Widget>[];
    final isLargeAnchor = _isLargeWorkspaceAnchor(anchorRect, viewport);

    // Subtle non-blocking highlight ring around the concrete target widget/node.
    if (!isLargeAnchor) {
      final highlightRect = anchorRect.inflate(4.0);
      result.add(
        Positioned.fromRect(
          rect: highlightRect,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: colors.primary.withValues(alpha: isDark ? 0.78 : 0.72),
                  width: 1.5,
                ),
              ),
            ),
          ),
        ),
      );
    }

    const arrowHeight = 8.0;
    const anchorGap = 6.0;
    final cardWidth = math.min(272.0, math.max(200.0, safeRect.width));
    final estBodyHeight =
        76.0 +
        ((cue.message.length / 16.0).ceil().clamp(1, 4) * 18.0) +
        (cue.shortcutHint != null ? 26.0 : 0.0);

    final bannerAvoidRect =
        controller.activeMode == OnboardingMode.interactiveWalkthrough
        ? _measureWalkthroughBannerRect(viewport)
        : null;
    final minAvoidTop = widget.topSafe + widget.topToolbarReserve + 120.0;

    final placementOrder = switch (cue.placement) {
      CoachMarkPlacement.bottom => const <_CardSide>[
        _CardSide.bottom,
        _CardSide.top,
        _CardSide.right,
        _CardSide.left,
      ],
      CoachMarkPlacement.top => const <_CardSide>[
        _CardSide.top,
        _CardSide.bottom,
        _CardSide.right,
        _CardSide.left,
      ],
      CoachMarkPlacement.left => const <_CardSide>[
        _CardSide.left,
        _CardSide.right,
        _CardSide.bottom,
        _CardSide.top,
      ],
      CoachMarkPlacement.right => const <_CardSide>[
        _CardSide.right,
        _CardSide.left,
        _CardSide.bottom,
        _CardSide.top,
      ],
      CoachMarkPlacement.auto => const <_CardSide>[
        _CardSide.bottom,
        _CardSide.top,
        _CardSide.right,
        _CardSide.left,
      ],
    };

    ({
      _CardSide cardSide,
      _PointerEdge pointerEdge,
      double? left,
      double? top,
      double? right,
      double? bottom,
      double width,
      double height,
      Rect rect,
    })
    buildCandidate(_CardSide side) {
      final isVert = side == _CardSide.top || side == _CardSide.bottom;
      final totalW = isVert ? cardWidth : cardWidth + arrowHeight;
      final totalH = isVert ? estBodyHeight + arrowHeight : estBodyHeight;
      final minLeft = safeRect.left;
      final maxLeft = math.max(minLeft, safeRect.right - totalW);
      final minTop = safeRect.top;
      final maxTop = math.max(minTop, safeRect.bottom - totalH);

      switch (side) {
        case _CardSide.bottom:
          final left = (anchorRect.center.dx - totalW * 0.5).clamp(
            minLeft,
            maxLeft,
          );
          final top = anchorRect.bottom + anchorGap;
          return (
            cardSide: side,
            pointerEdge: _PointerEdge.top,
            left: left,
            top: top,
            right: null,
            bottom: null,
            width: totalW,
            height: totalH,
            rect: Rect.fromLTWH(left, top, totalW, totalH),
          );
        case _CardSide.top:
          final left = (anchorRect.center.dx - totalW * 0.5).clamp(
            minLeft,
            maxLeft,
          );
          final bottomEdge = anchorRect.top - anchorGap;
          final top = bottomEdge - totalH;
          return (
            cardSide: side,
            pointerEdge: _PointerEdge.bottom,
            left: left,
            top: null,
            right: null,
            bottom: viewport.height - bottomEdge,
            width: totalW,
            height: totalH,
            rect: Rect.fromLTWH(left, top, totalW, totalH),
          );
        case _CardSide.right:
          final left = anchorRect.right + anchorGap;
          final top = (anchorRect.center.dy - totalH * 0.5).clamp(
            minTop,
            maxTop,
          );
          return (
            cardSide: side,
            pointerEdge: _PointerEdge.left,
            left: left,
            top: top,
            right: null,
            bottom: null,
            width: totalW,
            height: totalH,
            rect: Rect.fromLTWH(left, top, totalW, totalH),
          );
        case _CardSide.left:
          final rightEdge = anchorRect.left - anchorGap;
          final left = rightEdge - totalW;
          final top = (anchorRect.center.dy - totalH * 0.5).clamp(
            minTop,
            maxTop,
          );
          return (
            cardSide: side,
            pointerEdge: _PointerEdge.right,
            left: null,
            top: top,
            right: viewport.width - rightEdge,
            bottom: null,
            width: totalW,
            height: totalH,
            rect: Rect.fromLTWH(left, top, totalW, totalH),
          );
      }
    }

    bool fitsSafe(Rect r) =>
        r.left >= safeRect.left - 0.5 &&
        r.right <= safeRect.right + 0.5 &&
        r.top >= safeRect.top - 0.5 &&
        r.bottom <= safeRect.bottom + 0.5;

    final candidates = [
      for (final side in placementOrder) buildCandidate(side),
    ];

    var chosen = candidates.first;
    var foundClean = false;

    // Pass 1: inside safeRect, no anchor overlap, no walkthrough banner overlap.
    for (final c in candidates) {
      final hitsBanner =
          bannerAvoidRect != null && c.rect.overlaps(bannerAvoidRect);
      if (fitsSafe(c.rect) && !c.rect.overlaps(anchorRect) && !hitsBanner) {
        chosen = c;
        foundClean = true;
        break;
      }
    }

    // Pass 2: if anchor sits in top-center toolbar directly above the walkthrough banner,
    // shift downward below the walkthrough banner avoidance zone rather than covering it.
    if (!foundClean && bannerAvoidRect != null) {
      final bottomCandidate = candidates.firstWhere(
        (c) => c.cardSide == _CardSide.bottom,
        orElse: () => candidates.first,
      );
      if (bottomCandidate.rect.overlaps(bannerAvoidRect)) {
        final pushedTop = math.max(bannerAvoidRect.bottom + 8.0, minAvoidTop);
        final maxTop = math.max(
          safeRect.top,
          safeRect.bottom - bottomCandidate.height,
        );
        final clampedTop = pushedTop.clamp(safeRect.top, maxTop).toDouble();
        final clampedLeft = bottomCandidate.rect.left
            .clamp(
              safeRect.left,
              math.max(safeRect.left, safeRect.right - bottomCandidate.width),
            )
            .toDouble();
        chosen = (
          cardSide: _CardSide.bottom,
          pointerEdge: _PointerEdge.top,
          left: clampedLeft,
          top: clampedTop,
          right: null,
          bottom: null,
          width: bottomCandidate.width,
          height: bottomCandidate.height,
          rect: Rect.fromLTWH(
            clampedLeft,
            clampedTop,
            bottomCandidate.width,
            bottomCandidate.height,
          ),
        );
        foundClean = true;
      }
    }

    // Pass 3: inside safeRect without overlapping anchor.
    if (!foundClean) {
      for (final c in candidates) {
        if (fitsSafe(c.rect) && !c.rect.overlaps(anchorRect)) {
          chosen = c;
          foundClean = true;
          break;
        }
      }
    }

    // Pass 4: clamp preferred candidate strictly inside safeRect.
    if (!foundClean) {
      final fallback = candidates.first;
      final clampedLeft = fallback.rect.left
          .clamp(
            safeRect.left,
            math.max(safeRect.left, safeRect.right - fallback.width),
          )
          .toDouble();
      final clampedTop = fallback.rect.top
          .clamp(
            safeRect.top,
            math.max(safeRect.top, safeRect.bottom - fallback.height),
          )
          .toDouble();
      chosen = (
        cardSide: fallback.cardSide,
        pointerEdge: fallback.pointerEdge,
        left: clampedLeft,
        top: clampedTop,
        right: null,
        bottom: null,
        width: fallback.width,
        height: fallback.height,
        rect: Rect.fromLTWH(
          clampedLeft,
          clampedTop,
          fallback.width,
          fallback.height,
        ),
      );
    }

    final pointerOriginX =
        chosen.left ?? (viewport.width - (chosen.right ?? 0.0) - chosen.width);
    final pointerOriginY =
        chosen.top ??
        (viewport.height - (chosen.bottom ?? 0.0) - chosen.height);
    final tipX = anchorRect.center.dx - pointerOriginX;
    final tipY = anchorRect.center.dy - pointerOriginY;

    final bodyPadding = switch (chosen.pointerEdge) {
      _PointerEdge.top => const EdgeInsets.only(top: arrowHeight),
      _PointerEdge.bottom => const EdgeInsets.only(bottom: arrowHeight),
      _PointerEdge.left => const EdgeInsets.only(left: arrowHeight),
      _PointerEdge.right => const EdgeInsets.only(right: arrowHeight),
    };

    result.add(
      Positioned(
        left: chosen.left,
        top: chosen.top,
        right: chosen.right,
        bottom: chosen.bottom,
        width: chosen.width,
        child: AetherWindowInteractive(
          child: CustomPaint(
            key: const ValueKey('onboarding_coach_mark'),
            painter: _CoachMarkPointerPainter(
              pointerEdge: chosen.pointerEdge,
              arrowHeight: arrowHeight,
              arrowHalfWidth: 7.0,
              borderRadius: 12.0,
              tipX: tipX,
              tipY: tipY,
              fillColor: _cardSurfaceColor(colors, isDark),
              borderColor: colors.primary.withValues(
                alpha: isDark ? 0.36 : 0.28,
              ),
              shadowColor: Colors.black.withValues(alpha: isDark ? 0.38 : 0.14),
              isDark: isDark,
            ),
            child: Padding(
              padding: bodyPadding,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: colors.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            cue.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.8,
                              fontWeight: FontWeight.w600,
                              color: colors.onSurface,
                            ),
                          ),
                        ),
                        if (cue.dismissible)
                          AetherIconButton(
                            key: const ValueKey(
                              'onboarding_coach_mark_dismiss_btn',
                            ),
                            icon: AetherIcons.close,
                            semanticLabel: '关闭提示',
                            size: AetherControlSize.small,
                            onPressed: controller.dismissCoachMark,
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Text(
                        cue.message,
                        style: TextStyle(
                          fontSize: 12.2,
                          height: 1.45,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    if (cue.shortcutHint != null &&
                        cue.shortcutHint!.trim().isNotEmpty) ...[
                      const SizedBox(height: 7),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '快捷键',
                            style: TextStyle(
                              fontSize: 11,
                              color: colors.onSurfaceVariant.withValues(
                                alpha: 0.80,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          AetherKbd(cue.shortcutHint!, small: true),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return result;
  }

  // ---------------------------------------------------------------------------
  // Mode 4: Feature Spotlight (scrim cutout + interactive hole pass-through)
  // ---------------------------------------------------------------------------

  Widget _buildSpotlightOverlay({
    required OnboardingController controller,
    required SpotlightLesson lesson,
    required Rect? rawAnchorRect,
    required Size viewport,
    required Rect safeRect,
    required AetherColorPalette colors,
    required bool isDark,
  }) {
    final holeRect = _prepareCutoutRect(rawAnchorRect, viewport);
    final idx = controller.spotlightStepIndex;
    final total = controller.spotlightLessons.length;
    final placement = _computeModalCardPlacement(
      cutoutRect: holeRect,
      viewport: viewport,
      safeRect: safeRect,
      preferredWidth: 360.0,
      estimatedHeight: lesson.keyTip != null ? 268.0 : 220.0,
    );

    final scrimColor = colors.scrim.withValues(alpha: isDark ? 0.58 : 0.44);
    final headerLabel = total > 1 ? '功能聚光灯 ${idx + 1} / $total' : '功能聚光灯';

    return Positioned.fill(
      key: const ValueKey('onboarding_spotlight_overlay'),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Dimmed scrim with real cutout + interactive hole hit-test pass-through.
          Positioned.fill(
            child: _SpotlightHoleBarrier(
              holeRect: holeRect,
              holeRadius: 12.0,
              child: AnimatedBuilder(
                animation: _pulseController,
                builder: (_, _) => CustomPaint(
                  painter: _ScrimCutoutPainter(
                    scrimColor: scrimColor,
                    ringColor: colors.primary,
                    cutoutRect: holeRect,
                    cutoutRadius: 12.0,
                    pulseValue: _reduceMotion ? 0.0 : _pulseController.value,
                    reduceMotion: _reduceMotion,
                    isDark: isDark,
                  ),
                ),
              ),
            ),
          ),
          // Anchored Spotlight card.
          Positioned(
            left: placement.left,
            top: placement.top,
            right: placement.right,
            bottom: placement.bottom,
            width: placement.width,
            child: AetherWindowInteractive(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 360.0,
                  maxHeight: placement.maxHeight,
                ),
                child: DecoratedBox(
                  key: const ValueKey('onboarding_spotlight_card'),
                  decoration: _floatingCardDecoration(
                    colors,
                    isDark,
                    borderColor: colors.primary.withValues(
                      alpha: isDark ? 0.34 : 0.24,
                    ),
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            AetherTag(
                              label: headerLabel,
                              leadingIcon: AetherIcons.autoAwesome,
                              size: AetherControlSize.small,
                              tone: AetherTone.primary,
                            ),
                            if (total > 1) ...[
                              const Spacer(),
                              _buildProgressDots(
                                total: total,
                                activeIndex: idx,
                                colors: colors,
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          lesson.title,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                            color: colors.onSurface,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          lesson.description,
                          style: TextStyle(
                            fontSize: 12.8,
                            height: 1.5,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        if (lesson.keyTip != null &&
                            lesson.keyTip!.trim().isNotEmpty) ...[
                          const SizedBox(height: 10),
                          _buildTipChip(lesson.keyTip!, colors, isDark),
                        ],
                        const SizedBox(height: 14),
                        Wrap(
                          alignment: WrapAlignment.end,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            AetherButton(
                              key: const ValueKey(
                                'onboarding_spotlight_close_btn',
                              ),
                              label: '关闭',
                              variant: AetherButtonVariant.text,
                              tone: AetherTone.neutral,
                              size: AetherControlSize.small,
                              onPressed: controller.dismissSpotlight,
                            ),
                            if (lesson.primaryActionLabel != null &&
                                lesson.primaryActionLabel!.trim().isNotEmpty)
                              AetherButton(
                                key: const ValueKey(
                                  'onboarding_spotlight_action_btn',
                                ),
                                label: lesson.primaryActionLabel!,
                                variant: AetherButtonVariant.tonal,
                                tone: AetherTone.primary,
                                size: AetherControlSize.small,
                                onPressed: () =>
                                    widget.onSpotlightPrimaryAction(lesson),
                              ),
                            AetherButton(
                              key: const ValueKey(
                                'onboarding_spotlight_next_btn',
                              ),
                              label: idx < total - 1 ? '下一步' : '完成了解',
                              trailingIcon: idx < total - 1
                                  ? AetherIcons.arrowForward
                                  : AetherIcons.check,
                              variant: AetherButtonVariant.filled,
                              size: AetherControlSize.small,
                              onPressed: controller.nextSpotlightStep,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Mode 5: Checklist (non-blocking bottom-right pill / expanded card)
  // ---------------------------------------------------------------------------

  Widget _buildChecklistOverlay({
    required OnboardingController controller,
    required Size viewport,
    required AetherColorPalette colors,
    required bool isDark,
  }) {
    var right = widget.rightReserve + widget.rightSafe + 16.0;
    final bottom = widget.bottomSafe + widget.bottomRightPillReserve + 12.0;

    if (viewport.width - right - widget.leftSafe - 16.0 < 240.0) {
      right = widget.rightSafe + 16.0;
    }

    if (!controller.checklistExpanded) {
      return Positioned(
        right: right,
        bottom: bottom,
        child: AetherWindowInteractive(
          child: _buildChecklistCollapsedPill(
            controller: controller,
            colors: colors,
            isDark: isDark,
          ),
        ),
      );
    }

    final availableWidth = math.max(
      220.0,
      viewport.width - right - widget.leftSafe - 16.0,
    );
    final cardWidth = math.min(304.0, availableWidth);
    final maxHeight =
        (viewport.height -
                widget.topSafe -
                widget.bottomSafe -
                widget.bottomRightPillReserve -
                100.0)
            .clamp(220.0, 440.0);

    return Positioned(
      right: right,
      bottom: bottom,
      width: cardWidth,
      child: AetherWindowInteractive(
        child: _buildChecklistExpandedCard(
          controller: controller,
          maxHeight: maxHeight,
          colors: colors,
          isDark: isDark,
        ),
      ),
    );
  }

  Widget _buildChecklistCollapsedPill({
    required OnboardingController controller,
    required AetherColorPalette colors,
    required bool isDark,
  }) {
    final completed = controller.completedChecklistCount;
    final total = controller.totalChecklistCount;
    final progress = controller.checklistProgress.clamp(0.0, 1.0);
    final allDone = controller.isAllChecklistCompleted;
    final barColor = allDone ? colors.success : colors.primary;

    return DecoratedBox(
      decoration: _floatingCardDecoration(colors, isDark, radius: 999.0),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: const ValueKey('onboarding_checklist_pill'),
          borderRadius: BorderRadius.circular(999.0),
          onTap: () => controller.setChecklistExpanded(true),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AetherIcon(
                  AetherIcons.taskAlt,
                  size: 15,
                  color: allDone ? colors.success : colors.primary,
                ),
                const SizedBox(width: 7),
                Text(
                  '上手清单 $completed/$total',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 44,
                  height: 5,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.onSurface.withValues(
                          alpha: isDark ? 0.14 : 0.10,
                        ),
                      ),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: progress,
                          child: ColoredBox(color: barColor),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                AetherIcon(
                  AetherIcons.expandLess,
                  size: 16,
                  color: colors.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildChecklistExpandedCard({
    required OnboardingController controller,
    required double maxHeight,
    required AetherColorPalette colors,
    required bool isDark,
  }) {
    final completed = controller.completedChecklistCount;
    final total = controller.totalChecklistCount;
    final allDone = controller.isAllChecklistCompleted;
    final hairline = _hairlineBorderColor(colors, isDark);

    final coreItems = controller.checklistItems
        .where((item) => item.phase == OnboardingChecklistPhase.core)
        .toList(growable: false);
    final advancedItems = controller.checklistItems
        .where((item) => item.phase == OnboardingChecklistPhase.advanced)
        .toList(growable: false);

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: DecoratedBox(
        key: const ValueKey('onboarding_checklist_card'),
        decoration: _floatingCardDecoration(colors, isDark, radius: 14.0),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header + progress bar
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 6, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        AetherIcon(
                          AetherIcons.taskAlt,
                          size: 16,
                          color: allDone ? colors.success : colors.primary,
                        ),
                        const SizedBox(width: 7),
                        Text(
                          '上手清单',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.1,
                            color: colors.onSurface,
                          ),
                        ),
                        const SizedBox(width: 7),
                        AetherTag(
                          label: '$completed/$total',
                          size: AetherControlSize.small,
                          tone: allDone
                              ? AetherTone.success
                              : AetherTone.primary,
                        ),
                        const Spacer(),
                        ExMindTooltip(
                          message: '收起清单',
                          child: AetherIconButton(
                            key: const ValueKey(
                              'onboarding_checklist_collapse_btn',
                            ),
                            icon: AetherIcons.expandMore,
                            semanticLabel: '收起上手清单',
                            size: AetherControlSize.small,
                            onPressed: () =>
                                controller.setChecklistExpanded(false),
                          ),
                        ),
                        ExMindTooltip(
                          message: '隐藏清单',
                          child: AetherIconButton(
                            key: const ValueKey(
                              'onboarding_checklist_hide_btn',
                            ),
                            icon: AetherIcons.close,
                            semanticLabel: '隐藏上手清单',
                            size: AetherControlSize.small,
                            onPressed: () =>
                                controller.setChecklistVisible(false),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: AetherProgressBar(
                        value: controller.checklistProgress,
                        showStopIndicator: false,
                        tone: allDone ? AetherTone.success : AetherTone.primary,
                      ),
                    ),
                  ],
                ),
              ),
              // Paused walkthrough resume strip
              if (controller.hasPausedWalkthrough)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: colors.primaryContainer.withValues(
                        alpha: isDark ? 0.35 : 0.48,
                      ),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '实战演练已暂停',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: colors.onPrimaryContainer,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        AetherButton(
                          key: const ValueKey(
                            'onboarding_checklist_resume_btn',
                          ),
                          label: '继续实战演练',
                          leadingIcon: AetherIcons.playArrow,
                          variant: AetherButtonVariant.filled,
                          size: AetherControlSize.small,
                          onPressed: () => controller.startWalkthrough(),
                        ),
                      ],
                    ),
                  ),
                ),
              Divider(height: 1, thickness: 1, color: hairline),
              // Scrollable grouped checklist items
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (coreItems.isNotEmpty) ...[
                        _buildChecklistSectionLabel('核心上手', colors),
                        const SizedBox(height: 4),
                        for (final item in coreItems)
                          _buildChecklistRow(
                            controller: controller,
                            item: item,
                            colors: colors,
                            isDark: isDark,
                          ),
                      ],
                      if (advancedItems.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        _buildChecklistSectionLabel('进阶探索', colors),
                        const SizedBox(height: 4),
                        for (final item in advancedItems)
                          _buildChecklistRow(
                            controller: controller,
                            item: item,
                            colors: colors,
                            isDark: isDark,
                          ),
                      ],
                    ],
                  ),
                ),
              ),
              Divider(height: 1, thickness: 1, color: hairline),
              // Footer actions
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      AetherButton(
                        key: const ValueKey('onboarding_checklist_reset_btn'),
                        label: '重置示例导图',
                        leadingIcon: AetherIcons.restartAlt,
                        variant: AetherButtonVariant.text,
                        tone: AetherTone.neutral,
                        size: AetherControlSize.small,
                        onPressed: widget.onResetTutorialProject,
                      ),
                      AetherButton(
                        key: const ValueKey('onboarding_checklist_guide_btn'),
                        label: '速查与 AI 接入',
                        leadingIcon: AetherIcons.help,
                        variant: AetherButtonVariant.text,
                        tone: AetherTone.primary,
                        size: AetherControlSize.small,
                        onPressed: widget.onOpenGuideSheet,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildChecklistSectionLabel(String title, AetherColorPalette colors) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.2,
          color: colors.onSurfaceVariant.withValues(alpha: 0.80),
        ),
      ),
    );
  }

  Widget _buildChecklistRow({
    required OnboardingController controller,
    required OnboardingChecklistItem item,
    required AetherColorPalette colors,
    required bool isDark,
  }) {
    final completed = controller.isChecklistItemCompleted(item.id);
    final isActive =
        controller.activeMode == OnboardingMode.interactiveWalkthrough &&
        controller.currentWalkthroughStep?.checklistItemId == item.id;

    final rowBg = isActive
        ? colors.primary.withValues(alpha: isDark ? 0.14 : 0.08)
        : Colors.transparent;
    final rowBorder = isActive
        ? colors.primary.withValues(alpha: isDark ? 0.34 : 0.24)
        : Colors.transparent;

    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey('onboarding_checklist_item_${item.id}'),
          borderRadius: BorderRadius.circular(8),
          onTap: () => widget.onJumpToChecklistItem(item.id),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            decoration: BoxDecoration(
              color: rowBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: rowBorder),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: completed
                      ? AetherIcon(
                          AetherIcons.checkCircle,
                          filled: true,
                          size: 16,
                          color: colors.success,
                        )
                      : Container(
                          width: 16,
                          height: 16,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: isActive
                                  ? colors.primary
                                  : colors.outlineVariant,
                              width: isActive ? 1.8 : 1.4,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: isActive
                              ? Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: colors.primary,
                                    shape: BoxShape.circle,
                                  ),
                                )
                              : null,
                        ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.4,
                          fontWeight: isActive
                              ? FontWeight.w600
                              : FontWeight.w500,
                          decoration: completed
                              ? TextDecoration.lineThrough
                              : null,
                          decorationColor: colors.onSurfaceVariant,
                          color: completed
                              ? colors.onSurfaceVariant
                              : colors.onSurface,
                        ),
                      ),
                      const SizedBox(height: 1.5),
                      Text(
                        item.subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.35,
                          color: colors.onSurfaceVariant.withValues(
                            alpha: completed ? 0.72 : 0.90,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: AetherIcon(
                    AetherIcons.chevronRight,
                    size: 15,
                    color: isActive
                        ? colors.primary
                        : colors.onSurfaceVariant.withValues(alpha: 0.65),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// Custom RenderObject & Painters
// =============================================================================

/// 聚光灯暗幕挖空点击透传屏障：
/// - 落点在 [holeRect] 圆角挖空区域内时返回 `false`，事件直接透传到底层真实 UI 控件。
/// - 落点在挖空区域外时吸收事件，避免用户误点暗幕后方的无关控件。
class _SpotlightHoleBarrier extends SingleChildRenderObjectWidget {
  const _SpotlightHoleBarrier({
    required this.holeRect,
    this.holeRadius = 12.0,
    super.child,
  });

  final Rect? holeRect;
  final double holeRadius;

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderSpotlightHoleBarrier(holeRect, holeRadius);
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSpotlightHoleBarrier renderObject,
  ) {
    renderObject
      ..holeRect = holeRect
      ..holeRadius = holeRadius;
  }
}

class _RenderSpotlightHoleBarrier extends RenderProxyBox {
  _RenderSpotlightHoleBarrier(this._holeRect, this._holeRadius);

  Rect? _holeRect;
  Rect? get holeRect => _holeRect;
  set holeRect(Rect? value) {
    if (_holeRect == value) return;
    _holeRect = value;
  }

  double _holeRadius;
  double get holeRadius => _holeRadius;
  set holeRadius(double value) {
    if (_holeRadius == value) return;
    _holeRadius = value;
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!size.contains(position)) return false;
    final hole = _holeRect;
    if (hole != null && !hole.isEmpty) {
      final rrect = RRect.fromRectAndRadius(hole, Radius.circular(_holeRadius));
      if (rrect.contains(position)) {
        return false;
      }
    }
    result.add(BoxHitTestEntry(this, position));
    return true;
  }
}

/// 暗幕挖空与高亮描边画笔（供 Product Tour 与 Feature Spotlight 共用）。
class _ScrimCutoutPainter extends CustomPainter {
  const _ScrimCutoutPainter({
    required this.scrimColor,
    required this.ringColor,
    required this.cutoutRect,
    required this.cutoutRadius,
    required this.pulseValue,
    required this.reduceMotion,
    required this.isDark,
  });

  final Color scrimColor;
  final Color ringColor;
  final Rect? cutoutRect;
  final double cutoutRadius;
  final double pulseValue;
  final bool reduceMotion;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final fullPath = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size);

    final hole = cutoutRect;
    RRect? holeRRect;
    if (hole != null && !hole.isEmpty) {
      holeRRect = RRect.fromRectAndRadius(hole, Radius.circular(cutoutRadius));
      fullPath.addRRect(holeRRect);
    }

    canvas.drawPath(
      fullPath,
      Paint()
        ..color = scrimColor
        ..style = PaintingStyle.fill,
    );

    if (hole != null && holeRRect != null) {
      final eased = reduceMotion
          ? 0.0
          : Curves.easeInOutSine.transform(pulseValue.clamp(0.0, 1.0));
      final haloExpand = reduceMotion ? 2.5 : (2.0 + 4.5 * eased);
      final haloAlpha = reduceMotion
          ? (isDark ? 0.24 : 0.18)
          : (isDark ? 0.34 : 0.24) * (1.0 - 0.50 * eased);

      canvas.drawRRect(
        RRect.fromRectAndRadius(
          hole.inflate(haloExpand),
          Radius.circular(cutoutRadius + haloExpand * 0.45),
        ),
        Paint()
          ..color = ringColor.withValues(alpha: haloAlpha)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );

      canvas.drawRRect(
        holeRRect,
        Paint()
          ..color = ringColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ScrimCutoutPainter oldDelegate) {
    return oldDelegate.scrimColor != scrimColor ||
        oldDelegate.ringColor != ringColor ||
        oldDelegate.cutoutRect != cutoutRect ||
        oldDelegate.cutoutRadius != cutoutRadius ||
        oldDelegate.pulseValue != pulseValue ||
        oldDelegate.reduceMotion != reduceMotion ||
        oldDelegate.isDark != isDark;
  }
}

/// Interactive Walkthrough 目标教学节点实时脉冲高亮框画笔（非阻塞）。
class _TargetNodeRingPainter extends CustomPainter {
  const _TargetNodeRingPainter({
    required this.color,
    required this.inset,
    required this.pulseValue,
    required this.reduceMotion,
    required this.isDark,
  });

  final Color color;
  final double inset;
  final double pulseValue;
  final bool reduceMotion;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final baseRect = (Offset.zero & size).deflate(inset - 4.0);
    if (baseRect.isEmpty) return;

    const baseRadius = 12.0;
    final eased = reduceMotion
        ? 0.0
        : Curves.easeInOutSine.transform(pulseValue.clamp(0.0, 1.0));

    final haloExpand = reduceMotion ? 3.0 : (2.0 + 5.5 * eased);
    final haloAlpha = reduceMotion
        ? (isDark ? 0.28 : 0.20)
        : (isDark ? 0.38 : 0.28) * (1.0 - 0.55 * eased);

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        baseRect.inflate(haloExpand),
        Radius.circular(baseRadius + haloExpand * 0.45),
      ),
      Paint()
        ..color = color.withValues(alpha: haloAlpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );

    canvas.drawRRect(
      RRect.fromRectAndRadius(baseRect, const Radius.circular(baseRadius)),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
  }

  @override
  bool shouldRepaint(covariant _TargetNodeRingPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.inset != inset ||
        oldDelegate.pulseValue != pulseValue ||
        oldDelegate.reduceMotion != reduceMotion ||
        oldDelegate.isDark != isDark;
  }
}

enum _PointerEdge { top, bottom, left, right }

/// Coach Mark 一体化圆角气泡 + 精准方向指针三角画笔。
class _CoachMarkPointerPainter extends CustomPainter {
  const _CoachMarkPointerPainter({
    required this.pointerEdge,
    required this.arrowHeight,
    required this.arrowHalfWidth,
    required this.borderRadius,
    required this.tipX,
    required this.tipY,
    required this.fillColor,
    required this.borderColor,
    required this.shadowColor,
    required this.isDark,
  });

  final _PointerEdge pointerEdge;
  final double arrowHeight;
  final double arrowHalfWidth;
  final double borderRadius;
  final double tipX;
  final double tipY;
  final Color fillColor;
  final Color borderColor;
  final Color shadowColor;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 4 || size.height <= 4) return;

    final Rect cardRect = switch (pointerEdge) {
      _PointerEdge.top => Rect.fromLTWH(
        0,
        arrowHeight,
        size.width,
        math.max(0, size.height - arrowHeight),
      ),
      _PointerEdge.bottom => Rect.fromLTWH(
        0,
        0,
        size.width,
        math.max(0, size.height - arrowHeight),
      ),
      _PointerEdge.left => Rect.fromLTWH(
        arrowHeight,
        0,
        math.max(0, size.width - arrowHeight),
        size.height,
      ),
      _PointerEdge.right => Rect.fromLTWH(
        0,
        0,
        math.max(0, size.width - arrowHeight),
        size.height,
      ),
    };
    if (cardRect.width <= 4 || cardRect.height <= 4) return;

    final r = math.min(
      borderRadius,
      math.min(cardRect.width, cardRect.height) * 0.5,
    );
    final l = cardRect.left;
    final t = cardRect.top;
    final ri = cardRect.right;
    final b = cardRect.bottom;

    final canDrawHorizontalArrow = cardRect.width >= (r + arrowHalfWidth) * 2.0;
    final canDrawVerticalArrow = cardRect.height >= (r + arrowHalfWidth) * 2.0;

    final path = Path()..moveTo(l + r, t);

    // Top edge
    if (pointerEdge == _PointerEdge.top && canDrawHorizontalArrow) {
      final ax = tipX.clamp(l + r + arrowHalfWidth, ri - r - arrowHalfWidth);
      path
        ..lineTo(ax - arrowHalfWidth, t)
        ..lineTo(ax, t - arrowHeight)
        ..lineTo(ax + arrowHalfWidth, t);
    }
    path
      ..lineTo(ri - r, t)
      ..arcToPoint(Offset(ri, t + r), radius: Radius.circular(r));

    // Right edge
    if (pointerEdge == _PointerEdge.right && canDrawVerticalArrow) {
      final ay = tipY.clamp(t + r + arrowHalfWidth, b - r - arrowHalfWidth);
      path
        ..lineTo(ri, ay - arrowHalfWidth)
        ..lineTo(ri + arrowHeight, ay)
        ..lineTo(ri, ay + arrowHalfWidth);
    }
    path
      ..lineTo(ri, b - r)
      ..arcToPoint(Offset(ri - r, b), radius: Radius.circular(r));

    // Bottom edge
    if (pointerEdge == _PointerEdge.bottom && canDrawHorizontalArrow) {
      final ax = tipX.clamp(l + r + arrowHalfWidth, ri - r - arrowHalfWidth);
      path
        ..lineTo(ax + arrowHalfWidth, b)
        ..lineTo(ax, b + arrowHeight)
        ..lineTo(ax - arrowHalfWidth, b);
    }
    path
      ..lineTo(l + r, b)
      ..arcToPoint(Offset(l, b - r), radius: Radius.circular(r));

    // Left edge
    if (pointerEdge == _PointerEdge.left && canDrawVerticalArrow) {
      final ay = tipY.clamp(t + r + arrowHalfWidth, b - r - arrowHalfWidth);
      path
        ..lineTo(l, ay + arrowHalfWidth)
        ..lineTo(l - arrowHeight, ay)
        ..lineTo(l, ay - arrowHalfWidth);
    }
    path
      ..lineTo(l, t + r)
      ..arcToPoint(Offset(l + r, t), radius: Radius.circular(r))
      ..close();

    // Soft layered drop shadow
    canvas.save();
    canvas.translate(0, isDark ? 6 : 4);
    canvas.drawPath(
      path,
      Paint()
        ..color = shadowColor
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, isDark ? 12 : 9),
    );
    canvas.restore();

    // Fill
    canvas.drawPath(
      path,
      Paint()
        ..color = fillColor
        ..style = PaintingStyle.fill,
    );

    // Hairline stroke
    canvas.drawPath(
      path,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _CoachMarkPointerPainter oldDelegate) {
    return oldDelegate.pointerEdge != pointerEdge ||
        oldDelegate.arrowHeight != arrowHeight ||
        oldDelegate.arrowHalfWidth != arrowHalfWidth ||
        oldDelegate.borderRadius != borderRadius ||
        oldDelegate.tipX != tipX ||
        oldDelegate.tipY != tipY ||
        oldDelegate.fillColor != fillColor ||
        oldDelegate.borderColor != borderColor ||
        oldDelegate.shadowColor != shadowColor ||
        oldDelegate.isDark != isDark;
  }
}
