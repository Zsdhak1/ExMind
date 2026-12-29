import 'dart:math' as math;

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';

import '../models/mind_map_project.dart';
import '../state/mind_map_controller.dart';
import '../ui/exmind_brand_mark.dart';
import 'edge_painter.dart';
import 'tree_layout_engine.dart';

/// ExMind-D8 潮汐丝带主色序列（珊瑚橙 → 玫红 → 靛紫 → 钴蓝），供思考环、沿线脉冲与扫光共用。
const List<Color> kExMindTideColors = <Color>[
  Color(0xFFFF7F4A),
  Color(0xFFE23C66),
  Color(0xFF4731B9),
  Color(0xFF5F78FF),
  Color(0xFFFF7F4A),
];

/// AI 画布协作动效覆盖层（严格位于 `worldScene` 外部）：
/// - 全程由独立 `Ticker` 与 `CustomPaint` 驱动，零重排、零 `worldScene` 大纹理重绘；
/// - 无活跃动效时完全停止 `Ticker`，平时零帧开销；
/// - 自动尊重系统 `reduceMotion` 与设置中的「AI 画布协作动效」开关。
class AiCanvasEffectsLayer extends StatefulWidget {
  const AiCanvasEffectsLayer({
    super.key,
    required this.controller,
    required this.camera,
    required this.layout,
    required this.project,
    required this.viewportSize,
    required this.topSafeClearance,
    required this.onJumpToNode,
  });

  final MindMapController controller;
  final CanvasCameraNotifier camera;
  final LayoutResult layout;
  final MindMapProject project;
  final Size viewportSize;
  final double topSafeClearance;
  final ValueChanged<String> onJumpToNode;

  @override
  State<AiCanvasEffectsLayer> createState() => _AiCanvasEffectsLayerState();
}

class _AiCanvasEffectsLayerState extends State<AiCanvasEffectsLayer>
    with SingleTickerProviderStateMixin {
  static const int _growthEdgeMs = 280;
  static const int _growthCardMs = 380;
  static const int _growthStaggerMs = 35;
  static const int _growthMaxStaggerMs = 280;
  static const int _shimmerMs = 360;
  static const int _acceptMs = 320;
  static const int _rejectMs = 220;
  static const int _reducedMs = 260;
  static const int _badgeTotalMs = 2240; // 180 fade-in + 1800 hold + 260 fade-out
  static const int _noticeTotalMs = 4500;
  static const int _thinkingPeriodMs = 1800;

  late final Ticker _ticker;
  final ValueNotifier<int> _paintTick = ValueNotifier<int>(0);
  int _elapsedMs = 0;
  int _lastEventId = -1;
  bool _reduceMotion = false;

  String? _lastProjectId;
  String? _lastSheetId;
  Map<String, Rect> _lastKnownRects = const <String, Rect>{};

  Set<String> _thinkingNodeIds = const <String>{};
  final List<_GrowthBurst> _growthBursts = <_GrowthBurst>[];
  final List<_CardShimmer> _shimmers = <_CardShimmer>[];
  final List<_AcceptWave> _acceptWaves = <_AcceptWave>[];
  final List<_RejectShrink> _rejectShrinks = <_RejectShrink>[];
  final List<_ReducedFlash> _reducedFlashes = <_ReducedFlash>[];
  _CollaboratorBadgeState? _badge;
  _OffscreenNoticeState? _offscreenNotice;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _lastProjectId = widget.project.id;
    _lastSheetId = widget.project.activeSheetId;
    _lastKnownRects = Map<String, Rect>.of(widget.layout.nodeRects);
    _thinkingNodeIds = widget.controller.aiThinkingNodeIdsListenable.value;
    widget.controller.aiCanvasEffectListenable.addListener(_onEffectEvent);
    widget.controller.aiThinkingNodeIdsListenable
        .addListener(_onThinkingChanged);
    widget.controller.appearanceRevision.addListener(_onAppearanceChanged);
    _syncTicker();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AetherTheme.motionOf(context).reduceMotion;
  }

  @override
  void didUpdateWidget(covariant AiCanvasEffectsLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.aiCanvasEffectListenable
          .removeListener(_onEffectEvent);
      oldWidget.controller.aiThinkingNodeIdsListenable
          .removeListener(_onThinkingChanged);
      oldWidget.controller.appearanceRevision
          .removeListener(_onAppearanceChanged);
      widget.controller.aiCanvasEffectListenable.addListener(_onEffectEvent);
      widget.controller.aiThinkingNodeIdsListenable
          .addListener(_onThinkingChanged);
      widget.controller.appearanceRevision.addListener(_onAppearanceChanged);
    }

    if (_lastProjectId != widget.project.id ||
        _lastSheetId != widget.project.activeSheetId) {
      _lastProjectId = widget.project.id;
      _lastSheetId = widget.project.activeSheetId;
      _clearAllTransient();
      _lastKnownRects = Map<String, Rect>.of(widget.layout.nodeRects);
      _syncTicker();
      return;
    }

    // 保留上一帧已知矩形，确保节点被拒绝删除时仍能向父节点播放收缩虚影。
    if (widget.layout.nodeRects.isNotEmpty) {
      final merged = Map<String, Rect>.of(_lastKnownRects);
      merged.addAll(widget.layout.nodeRects);
      if (merged.length > widget.layout.nodeRects.length + 64) {
        _lastKnownRects = Map<String, Rect>.of(widget.layout.nodeRects);
      } else {
        _lastKnownRects = merged;
      }
    }
  }

  @override
  void dispose() {
    widget.controller.aiCanvasEffectListenable.removeListener(_onEffectEvent);
    widget.controller.aiThinkingNodeIdsListenable
        .removeListener(_onThinkingChanged);
    widget.controller.appearanceRevision.removeListener(_onAppearanceChanged);
    _ticker.dispose();
    _paintTick.dispose();
    super.dispose();
  }

  void _onAppearanceChanged() {
    if (!mounted) return;
    if (!widget.controller.aiCanvasEffectsEnabled) {
      _clearAllTransient();
      _syncTicker();
    }
    setState(() {});
  }

  void _onThinkingChanged() {
    if (!mounted) return;
    final next = widget.controller.aiThinkingNodeIdsListenable.value;
    if (!widget.controller.aiCanvasEffectsEnabled) {
      _thinkingNodeIds = const <String>{};
      _syncTicker();
      return;
    }
    _thinkingNodeIds = next;
    _paintTick.value++;
    _syncTicker();
    if (_reduceMotion) {
      setState(() {});
    }
  }

  void _onEffectEvent() {
    final event = widget.controller.aiCanvasEffectListenable.value;
    if (!mounted || event == null || event.id == _lastEventId) return;
    _lastEventId = event.id;
    if (!widget.controller.aiCanvasEffectsEnabled) return;
    if (event.projectId != widget.project.id ||
        event.sheetId != widget.project.activeSheetId) {
      return;
    }
    if (event.nodeIds.isEmpty) return;

    final startMs = _elapsedMs;
    var overlayChanged = false;

    if (_reduceMotion) {
      if (event.kind != AiCanvasEffectKind.nodesRejected) {
        _reducedFlashes.add(
          _ReducedFlash(
            nodeIds: List<String>.unmodifiable(event.nodeIds),
            startedAtMs: startMs,
            durationMs: _reducedMs,
          ),
        );
      }
    } else {
      switch (event.kind) {
        case AiCanvasEffectKind.nodesInserted:
          _growthBursts.add(
            _GrowthBurst(
              parentNodeId: event.parentNodeId,
              nodeIds: List<String>.unmodifiable(event.nodeIds),
              startedAtMs: startMs,
            ),
          );
        case AiCanvasEffectKind.nodesUpdated:
          _shimmers.add(
            _CardShimmer(
              nodeIds: List<String>.unmodifiable(event.nodeIds),
              startedAtMs: startMs,
              isCompletion: event.isCompletion,
            ),
          );
        case AiCanvasEffectKind.nodesAccepted:
          final sorted = List<String>.from(event.nodeIds)
            ..sort(
              (a, b) => (widget.layout.depths[a] ?? 0)
                  .compareTo(widget.layout.depths[b] ?? 0),
            );
          _acceptWaves.add(
            _AcceptWave(
              nodeIds: List<String>.unmodifiable(sorted),
              startedAtMs: startMs,
            ),
          );
        case AiCanvasEffectKind.nodesRejected:
          final parentRect = event.parentNodeId == null
              ? null
              : (widget.layout.nodeRects[event.parentNodeId!] ??
                  _lastKnownRects[event.parentNodeId!]);
          final items = <({Rect rect, Offset targetCenter})>[];
          for (final id in event.nodeIds) {
            final rect =
                widget.layout.nodeRects[id] ?? _lastKnownRects[id];
            if (rect == null) continue;
            items.add((
              rect: rect,
              targetCenter: parentRect?.center ?? rect.center,
            ));
          }
          if (items.isNotEmpty) {
            _rejectShrinks.add(
              _RejectShrink(items: items, startedAtMs: startMs),
            );
          }
      }
    }

    if (event.isFromMcp && event.kind != AiCanvasEffectKind.nodesRejected) {
      final anchorId = event.nodeIds.first;
      final isVisible = _isNodeVisibleInViewport(anchorId);
      final action = event.actionSummary?.trim();
      final labelText = (action != null && action.isNotEmpty)
          ? '${event.sourceLabel} · $action'
          : event.sourceLabel;

      if (isVisible) {
        _badge = _CollaboratorBadgeState(
          nodeId: anchorId,
          label: labelText,
          startedAtMs: startMs,
        );
        overlayChanged = true;
      } else {
        final rawTitle = widget.project.nodes[anchorId]?.title
                .replaceAll('\n', ' ')
                .trim() ??
            '';
        final shortTitle = rawTitle.length > 14
            ? '${rawTitle.substring(0, 14)}…'
            : rawTitle;
        final verb = event.kind == AiCanvasEffectKind.nodesInserted
            ? '新增了'
            : '更新了';
        _offscreenNotice = _OffscreenNoticeState(
          nodeId: anchorId,
          message: shortTitle.isEmpty
              ? '${event.sourceLabel} $verb画布内容'
              : '${event.sourceLabel} $verb「$shortTitle」',
          startedAtMs: startMs,
        );
        overlayChanged = true;
      }
    }

    _paintTick.value++;
    _syncTicker();
    if (overlayChanged) {
      setState(() {});
    }
  }

  bool _isNodeVisibleInViewport(String nodeId) {
    final rect = widget.layout.nodeRects[nodeId];
    final effectiveSize = (mounted && context.size != null && !context.size!.isEmpty)
        ? context.size!
        : widget.viewportSize;
    if (rect == null || effectiveSize.isEmpty) return true;
    final pan = widget.camera.pan;
    final scale = widget.camera.scale;
    final screenRect = Rect.fromLTWH(
      rect.left * scale + pan.dx,
      rect.top * scale + pan.dy,
      rect.width * scale,
      rect.height * scale,
    );
    final viewportRect = Offset.zero & effectiveSize;
    return viewportRect.overlaps(screenRect);
  }

  void _clearAllTransient() {
    _growthBursts.clear();
    _shimmers.clear();
    _acceptWaves.clear();
    _rejectShrinks.clear();
    _reducedFlashes.clear();
    _badge = null;
    _offscreenNotice = null;
    _thinkingNodeIds = const <String>{};
  }

  bool get _hasActiveEffects {
    return _thinkingNodeIds.isNotEmpty ||
        _growthBursts.isNotEmpty ||
        _shimmers.isNotEmpty ||
        _acceptWaves.isNotEmpty ||
        _rejectShrinks.isNotEmpty ||
        _reducedFlashes.isNotEmpty ||
        _badge != null ||
        _offscreenNotice != null;
  }

  void _syncTicker() {
    final shouldRun = widget.controller.aiCanvasEffectsEnabled &&
        _hasActiveEffects &&
        !(_reduceMotion &&
            _growthBursts.isEmpty &&
            _shimmers.isEmpty &&
            _acceptWaves.isEmpty &&
            _rejectShrinks.isEmpty &&
            _reducedFlashes.isEmpty &&
            _badge == null &&
            _offscreenNotice == null);
    if (shouldRun) {
      if (!_ticker.isActive) {
        _ticker.start();
      }
    } else if (_ticker.isActive) {
      _ticker.stop();
      _elapsedMs = 0;
    }
  }

  void _onTick(Duration elapsed) {
    _elapsedMs = elapsed.inMilliseconds;
    var overlayChanged = false;

    _growthBursts.removeWhere((b) {
      final maxDelay =
          math.min((b.nodeIds.length - 1) * _growthStaggerMs, _growthMaxStaggerMs);
      return _elapsedMs - b.startedAtMs >=
          maxDelay + _growthEdgeMs + _growthCardMs;
    });
    _shimmers.removeWhere(
      (s) => _elapsedMs - s.startedAtMs >= _shimmerMs + (s.isCompletion ? 120 : 0),
    );
    _acceptWaves.removeWhere((w) {
      final maxDelay = math.min((w.nodeIds.length - 1) * 28, 180);
      return _elapsedMs - w.startedAtMs >= maxDelay + _acceptMs;
    });
    _rejectShrinks.removeWhere(
      (r) => _elapsedMs - r.startedAtMs >= _rejectMs,
    );
    _reducedFlashes.removeWhere(
      (f) => _elapsedMs - f.startedAtMs >= f.durationMs,
    );

    if (_badge != null && _elapsedMs - _badge!.startedAtMs >= _badgeTotalMs) {
      _badge = null;
      overlayChanged = true;
    }
    if (_offscreenNotice != null &&
        _elapsedMs - _offscreenNotice!.startedAtMs >= _noticeTotalMs) {
      _offscreenNotice = null;
      overlayChanged = true;
    }

    _paintTick.value++;
    if (!_hasActiveEffects) {
      _syncTicker();
    }
    if (overlayChanged && mounted) {
      setState(() {});
    }
  }

  double _overlayOpacity(int startedAtMs, int totalMs) {
    final dt = _elapsedMs - startedAtMs;
    if (dt <= 0) return 0.02;
    if (dt < 180) {
      return Curves.easeOutCubic.transform(dt / 180.0).clamp(0.02, 1.0);
    }
    if (dt > totalMs - 260) {
      return (1.0 - Curves.easeInCubic.transform((dt - (totalMs - 260)) / 260.0))
          .clamp(0.0, 1.0);
    }
    return 1.0;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.controller.aiCanvasEffectsEnabled) {
      return const SizedBox.shrink();
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AetherTheme.colorsOf(context);
    final badge = _badge;
    final notice = _offscreenNotice;

    return LayoutBuilder(
      builder: (context, constraints) {
        final effectiveSize = constraints.biggest.isEmpty
            ? widget.viewportSize
            : constraints.biggest;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            // 1. 纯 GPU 世界坐标动效绘制层（思考流光环 / 沿线脉冲 / 斜向扫光 / 收口光波 / 拒绝虚影）
            Positioned.fill(
              child: ExcludeSemantics(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _AiCanvasEffectsPainter(
                      camera: widget.camera,
                      paintTick: _paintTick,
                      getElapsedMs: () => _elapsedMs,
                      getThinkingNodeIds: () => _thinkingNodeIds,
                      layout: widget.layout,
                      isDark: isDark,
                      reduceMotion: _reduceMotion,
                      growthBursts: _growthBursts,
                      shimmers: _shimmers,
                      acceptWaves: _acceptWaves,
                      rejectShrinks: _rejectShrinks,
                      reducedFlashes: _reducedFlashes,
                      thinkingPeriodMs: _thinkingPeriodMs,
                      growthEdgeMs: _growthEdgeMs,
                      growthCardMs: _growthCardMs,
                      growthStaggerMs: _growthStaggerMs,
                      growthMaxStaggerMs: _growthMaxStaggerMs,
                      shimmerMs: _shimmerMs,
                      acceptMs: _acceptMs,
                      rejectMs: _rejectMs,
                    ),
                  ),
                ),
              ),
            ),
            // 2. MCP 视口内轻量协作者署名胶囊（停留在目标节点右上角，自动淡出）
            if (badge != null)
              Positioned.fill(
                child: IgnorePointer(
                  child: ListenableBuilder(
                    listenable: Listenable.merge(
                      <Listenable>[widget.camera, _paintTick],
                    ),
                    builder: (context, _) {
                      final rect = widget.layout.nodeRects[badge.nodeId];
                      if (rect == null) return const SizedBox.shrink();
                      final op =
                          _overlayOpacity(badge.startedAtMs, _badgeTotalMs);
                      if (op <= 0.0 && _elapsedMs - badge.startedAtMs > 0) {
                        return const SizedBox.shrink();
                      }
                      final pan = widget.camera.pan;
                      final scale = widget.camera.scale;
                      final screenRight = rect.right * scale + pan.dx;
                      final screenTop = rect.top * scale + pan.dy;
                      final lift =
                          (1.0 - Curves.easeOutCubic.transform(op)) * 6.0;
                      final minTop =
                          math.max(12.0, widget.topSafeClearance + 4);
                      final maxTop =
                          math.max(minTop, effectiveSize.height - 40);
                      final maxLeft =
                          math.max(12.0, effectiveSize.width - 196);
                      final left = (screenRight - 140)
                          .clamp(12.0, maxLeft)
                          .toDouble();
                      final top = (screenTop - 28 + lift)
                          .clamp(minTop, maxTop)
                          .toDouble();

                  return Stack(
                    children: [
                      Positioned(
                        left: left,
                        top: top,
                        child: Opacity(
                          opacity: op,
                          child: Container(
                            key: const ValueKey('ai_collaborator_badge'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF1A1D26)
                                      .withValues(alpha: 0.94)
                                  : Colors.white.withValues(alpha: 0.96),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: const Color(0xFF5F78FF)
                                    .withValues(alpha: isDark ? 0.36 : 0.28),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(
                                    alpha: isDark ? 0.32 : 0.09,
                                  ),
                                  blurRadius: 12,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const ExMindBrandMark(size: 12),
                                const SizedBox(width: 5),
                                Text(
                                  badge.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: colors.onSurface,
                                    height: 1.1,
                                  ),
                                ),
                              ],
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
        // 3. MCP 屏外修改轻量定位胶囊（不抢镜头，点击才平滑飞往目标节点）
        if (notice != null)
          Positioned(
            top: widget.topSafeClearance + 10,
            left: 0,
            right: 0,
            child: Center(
              child: ListenableBuilder(
                listenable: _paintTick,
                builder: (context, _) {
                  final op =
                      _overlayOpacity(notice.startedAtMs, _noticeTotalMs);
                  if (op <= 0.01) return const SizedBox.shrink();
                  return Opacity(
                    opacity: op,
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        key: const ValueKey('ai_offscreen_notice_pill'),
                        borderRadius: BorderRadius.circular(999),
                        onTap: () {
                          final targetId = notice.nodeId;
                          setState(() => _offscreenNotice = null);
                          _syncTicker();
                          widget.onJumpToNode(targetId);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF1A1D26)
                                    .withValues(alpha: 0.94)
                                : Colors.white.withValues(alpha: 0.97),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: const Color(0xFFE23C66)
                                  .withValues(alpha: isDark ? 0.42 : 0.30),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(
                                  alpha: isDark ? 0.36 : 0.10,
                                ),
                                blurRadius: 16,
                                offset: const Offset(0, 5),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const ExMindBrandMark(size: 13),
                              const SizedBox(width: 7),
                              Text(
                                notice.message,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: colors.onSurface,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF5F78FF)
                                      .withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '定位',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: isDark
                                        ? const Color(0xFF93AAFF)
                                        : const Color(0xFF3B55D9),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          ],
        );
      },
    );
  }
}

class _GrowthBurst {
  const _GrowthBurst({
    required this.parentNodeId,
    required this.nodeIds,
    required this.startedAtMs,
  });

  final String? parentNodeId;
  final List<String> nodeIds;
  final int startedAtMs;
}

class _CardShimmer {
  const _CardShimmer({
    required this.nodeIds,
    required this.startedAtMs,
    required this.isCompletion,
  });

  final List<String> nodeIds;
  final int startedAtMs;
  final bool isCompletion;
}

class _AcceptWave {
  const _AcceptWave({
    required this.nodeIds,
    required this.startedAtMs,
  });

  final List<String> nodeIds;
  final int startedAtMs;
}

class _RejectShrink {
  const _RejectShrink({
    required this.items,
    required this.startedAtMs,
  });

  final List<({Rect rect, Offset targetCenter})> items;
  final int startedAtMs;
}

class _ReducedFlash {
  const _ReducedFlash({
    required this.nodeIds,
    required this.startedAtMs,
    required this.durationMs,
  });

  final List<String> nodeIds;
  final int startedAtMs;
  final int durationMs;
}

class _CollaboratorBadgeState {
  const _CollaboratorBadgeState({
    required this.nodeId,
    required this.label,
    required this.startedAtMs,
  });

  final String nodeId;
  final String label;
  final int startedAtMs;
}

class _OffscreenNoticeState {
  const _OffscreenNoticeState({
    required this.nodeId,
    required this.message,
    required this.startedAtMs,
  });

  final String nodeId;
  final String message;
  final int startedAtMs;
}

class _AiCanvasEffectsPainter extends CustomPainter {
  _AiCanvasEffectsPainter({
    required this.camera,
    required this.paintTick,
    required this.getElapsedMs,
    required this.getThinkingNodeIds,
    required this.layout,
    required this.isDark,
    required this.reduceMotion,
    required this.growthBursts,
    required this.shimmers,
    required this.acceptWaves,
    required this.rejectShrinks,
    required this.reducedFlashes,
    required this.thinkingPeriodMs,
    required this.growthEdgeMs,
    required this.growthCardMs,
    required this.growthStaggerMs,
    required this.growthMaxStaggerMs,
    required this.shimmerMs,
    required this.acceptMs,
    required this.rejectMs,
  }) : super(repaint: Listenable.merge(<Listenable>[camera, paintTick]));

  final CanvasCameraNotifier camera;
  final ValueNotifier<int> paintTick;
  final int Function() getElapsedMs;
  final Set<String> Function() getThinkingNodeIds;
  final LayoutResult layout;
  final bool isDark;
  final bool reduceMotion;
  final List<_GrowthBurst> growthBursts;
  final List<_CardShimmer> shimmers;
  final List<_AcceptWave> acceptWaves;
  final List<_RejectShrink> rejectShrinks;
  final List<_ReducedFlash> reducedFlashes;
  final int thinkingPeriodMs;
  final int growthEdgeMs;
  final int growthCardMs;
  final int growthStaggerMs;
  final int growthMaxStaggerMs;
  final int shimmerMs;
  final int acceptMs;
  final int rejectMs;

  @override
  void paint(Canvas canvas, Size size) {
    final nowMs = getElapsedMs();
    final thinkingNodeIds = getThinkingNodeIds();
    if (thinkingNodeIds.isEmpty &&
        growthBursts.isEmpty &&
        shimmers.isEmpty &&
        acceptWaves.isEmpty &&
        rejectShrinks.isEmpty &&
        reducedFlashes.isEmpty) {
      return;
    }

    canvas.save();
    canvas.translate(camera.pan.dx, camera.pan.dy);
    canvas.scale(camera.scale);

    // 减弱动效模式：仅保留极简静态柔光边框
    if (reduceMotion) {
      for (final id in thinkingNodeIds) {
        final rect = layout.nodeRects[id];
        if (rect == null) continue;
        final rrect =
            RRect.fromRectAndRadius(rect.inflate(3), const Radius.circular(13));
        canvas.drawRRect(
          rrect,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6
            ..color = const Color(0xFF5F78FF).withValues(alpha: 0.65),
        );
      }
      for (final flash in reducedFlashes) {
        final dt = nowMs - flash.startedAtMs;
        if (dt < 0 || dt >= flash.durationMs) continue;
        final alpha = (1.0 - dt / flash.durationMs) * 0.65;
        for (final id in flash.nodeIds) {
          final rect = layout.nodeRects[id];
          if (rect == null) continue;
          final rrect = RRect.fromRectAndRadius(
            rect.inflate(2.5),
            const Radius.circular(13),
          );
          canvas.drawRRect(
            rrect,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.8
              ..color = const Color(0xFF5F78FF).withValues(alpha: alpha),
          );
        }
      }
      canvas.restore();
      return;
    }

    final edgeByChild = <String, LayoutEdge>{
      for (final edge in layout.edges) edge.childId: edge,
    };

    // 1. 思考 / 读取中：D8 潮汐细流光环缓慢旋转
    if (thinkingNodeIds.isNotEmpty) {
      final phase = (nowMs % thinkingPeriodMs) / thinkingPeriodMs;
      final angle = phase * math.pi * 2;
      final breathe = 0.85 + 0.15 * math.sin(phase * math.pi * 2);
      for (final id in thinkingNodeIds) {
        final rect = layout.nodeRects[id];
        if (rect == null) continue;
        final ringRect = rect.inflate(3.5);
        final rrect = RRect.fromRectAndRadius(
          ringRect,
          const Radius.circular(14),
        );
        final shader = SweepGradient(
          colors: kExMindTideColors,
          transform: GradientRotation(angle),
        ).createShader(ringRect);
        // 柔和微晕层
        canvas.drawRRect(
          rrect,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 5.4
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5.0)
            ..shader = shader
            ..color = Color.fromRGBO(
              255,
              255,
              255,
              (isDark ? 0.65 : 0.48) * breathe,
            ),
        );
        // 锐利 1.9px 核心流光环
        canvas.drawRRect(
          rrect,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.9
            ..shader = shader
            ..color = Color.fromRGBO(
              255,
              255,
              255,
              (isDark ? 0.98 : 0.92) * breathe,
            ),
        );
      }
    }

    // 2. 新增 / 拆解节点：沿真实父→子贝塞尔连线潮汐脉冲 + 错峰卡片收敛描边
    for (final burst in growthBursts) {
      for (var i = 0; i < burst.nodeIds.length; i++) {
        final id = burst.nodeIds[i];
        final delay = math.min(i * growthStaggerMs, growthMaxStaggerMs);
        final localMs = nowMs - burst.startedAtMs - delay;
        if (localMs < 0) continue;

        final edge = edgeByChild[id];
        if (edge != null && localMs <= growthEdgeMs + 120) {
          final rawT = (localMs / growthEdgeMs).clamp(0.0, 1.0);
          final headT = Curves.easeOutCubic.transform(rawT);
          final tailT = math.max(0.0, headT - 0.42);
          final fade = localMs > growthEdgeMs
              ? (1.0 - (localMs - growthEdgeMs) / 120.0).clamp(0.0, 1.0)
              : 1.0;

          final path = MindMapEdgePainter.buildEdgePath(edge);
          final edgeColorStart = const Color(0xFFFF7F4A);
          final edgeColorEnd = const Color(0xFF5F78FF);
          final pulseShader = LinearGradient(
            begin: edge.isLeftward ? Alignment.centerRight : Alignment.centerLeft,
            end: edge.isLeftward ? Alignment.centerLeft : Alignment.centerRight,
            colors: <Color>[
              edgeColorStart.withValues(alpha: 0.0),
              const Color(0xFFE23C66).withValues(alpha: 0.88 * fade),
              edgeColorEnd.withValues(alpha: 0.98 * fade),
            ],
            stops: const <double>[0.0, 0.55, 1.0],
          ).createShader(Rect.fromPoints(edge.start, edge.end).inflate(8));

          for (final metric in path.computeMetrics()) {
            final len = metric.length;
            if (len <= 0) continue;
            final seg = metric.extractPath(len * tailT, len * headT);
            canvas.drawPath(
              seg,
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeCap = StrokeCap.round
                ..strokeWidth = edge.strokeWidth + 4.4
                ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.2)
                ..shader = pulseShader,
            );
            canvas.drawPath(
              seg,
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeCap = StrokeCap.round
                ..strokeWidth = edge.strokeWidth + 1.8
                ..shader = pulseShader,
            );
            final tangent = metric.getTangentForOffset(len * headT);
            if (tangent != null && fade > 0.1) {
              canvas.drawCircle(
                tangent.position,
                4.2,
                Paint()
                  ..color = const Color(0xFF5F78FF).withValues(alpha: 0.35 * fade)
                  ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3.0),
              );
              canvas.drawCircle(
                tangent.position,
                2.4,
                Paint()
                  ..color = (isDark ? Colors.white : const Color(0xFF4731B9))
                      .withValues(alpha: 0.92 * fade),
              );
            }
          }
        }

        // 流光抵达后，目标卡片边缘掠过收敛微光
        final cardLocalMs = localMs - (growthEdgeMs * 0.65).round();
        if (cardLocalMs >= 0 && cardLocalMs <= growthCardMs) {
          final rect = layout.nodeRects[id];
          if (rect != null) {
            final t = (cardLocalMs / growthCardMs).clamp(0.0, 1.0);
            final ease = Curves.easeOutCubic.transform(t);
            final alpha = (1.0 - ease);
            final inflate = 5.0 * (1.0 - ease) + 1.0;
            final cardRect = rect.inflate(inflate);
            final rrect = RRect.fromRectAndRadius(
              cardRect,
              const Radius.circular(13),
            );
            canvas.drawRRect(
              rrect,
              Paint()
                ..style = PaintingStyle.fill
                ..color = const Color(0xFF5F78FF)
                    .withValues(alpha: (isDark ? 0.18 : 0.11) * alpha),
            );
            final borderShader = LinearGradient(
              colors: <Color>[
                const Color(0xFFFF7F4A).withValues(alpha: 0.90 * alpha),
                const Color(0xFFE23C66).withValues(alpha: 0.90 * alpha),
                const Color(0xFF5F78FF).withValues(alpha: 0.95 * alpha),
              ],
            ).createShader(cardRect);
            canvas.drawRRect(
              rrect,
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1.9
                ..shader = borderShader,
            );
          }
        }
      }
    }

    // 3. 改写 / 重排 / 完成：18° 低饱和潮汐斜向扫光 + 完成微脉动
    for (final shimmer in shimmers) {
      final dt = nowMs - shimmer.startedAtMs;
      if (dt < 0) continue;
      final t = (dt / shimmerMs).clamp(0.0, 1.0);
      final ease = Curves.easeInOutCubic.transform(t);

      for (final id in shimmer.nodeIds) {
        final rect = layout.nodeRects[id];
        if (rect == null) continue;
        if (dt <= shimmerMs) {
          final rrect =
              RRect.fromRectAndRadius(rect, const Radius.circular(11));
          canvas.save();
          canvas.clipRRect(rrect);
          final cx = rect.center.dx;
          final cy = rect.center.dy;
          final bandW = math.max(38.0, rect.width * 0.42);
          final travel = rect.width + bandW * 2.2;
          final x = rect.left - bandW * 1.1 + travel * ease;
          canvas.translate(cx, cy);
          canvas.rotate(18 * math.pi / 180);
          canvas.translate(-cx, -cy);
          final sweepRect = Rect.fromLTWH(
            x,
            rect.top - rect.height * 0.6,
            bandW,
            rect.height * 2.2,
          );
          final peakAlpha = isDark ? 0.34 : 0.28;
          final grad = LinearGradient(
            colors: <Color>[
              const Color(0xFFFF7F4A).withValues(alpha: 0.0),
              const Color(0xFFFF7F4A).withValues(alpha: peakAlpha * 0.8),
              const Color(0xFFE23C66).withValues(alpha: peakAlpha),
              const Color(0xFF5F78FF).withValues(alpha: peakAlpha * 0.9),
              const Color(0xFF5F78FF).withValues(alpha: 0.0),
            ],
          ).createShader(sweepRect);
          canvas.drawRect(sweepRect, Paint()..shader = grad);
          canvas.restore();

          final borderAlpha = math.sin(t * math.pi) * (isDark ? 0.85 : 0.72);
          canvas.drawRRect(
            RRect.fromRectAndRadius(rect.inflate(1.2), const Radius.circular(12)),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.6
              ..shader = LinearGradient(
                colors: <Color>[
                  const Color(0xFFFF7F4A).withValues(alpha: borderAlpha),
                  const Color(0xFF5F78FF).withValues(alpha: borderAlpha),
                ],
              ).createShader(rect),
          );
        }

        if (shimmer.isCompletion) {
          final ct = (dt / (shimmerMs + 120)).clamp(0.0, 1.0);
          final cEase = Curves.easeOutCubic.transform(ct);
          final pulseRect = rect.inflate(1.5 + 4.0 * cEase);
          canvas.drawRRect(
            RRect.fromRectAndRadius(pulseRect, const Radius.circular(13)),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.0 * (1.0 - cEase)
              ..color = const Color(0xFF10B981)
                  .withValues(alpha: (1.0 - cEase) * 0.85),
          );
        }
      }
    }

    // 4. 审阅接受：由近及远确认光波
    for (final wave in acceptWaves) {
      for (var i = 0; i < wave.nodeIds.length; i++) {
        final delay = math.min(i * 28, 180);
        final dt = nowMs - wave.startedAtMs - delay;
        if (dt < 0 || dt > acceptMs) continue;
        final rect = layout.nodeRects[wave.nodeIds[i]];
        if (rect == null) continue;
        final t = Curves.easeOutCubic.transform((dt / acceptMs).clamp(0.0, 1.0));
        final rrect = RRect.fromRectAndRadius(
          rect.inflate(2.0 + 3.0 * t),
          const Radius.circular(13),
        );
        canvas.drawRRect(
          rrect,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.2 * (1.0 - t)
            ..color =
                const Color(0xFF10B981).withValues(alpha: (1.0 - t) * 0.88),
        );
      }
    }

    // 5. 审阅拒绝：向父节点收缩消散虚影
    for (final shrink in rejectShrinks) {
      final dt = nowMs - shrink.startedAtMs;
      if (dt < 0 || dt > rejectMs) continue;
      final t = Curves.easeInCubic.transform((dt / rejectMs).clamp(0.0, 1.0));
      final scale = 1.0 - 0.35 * t;
      final alpha = (1.0 - t) * 0.65;
      for (final item in shrink.items) {
        final center = Offset.lerp(item.rect.center, item.targetCenter, t * 0.55)!;
        final ghost = Rect.fromCenter(
          center: center,
          width: item.rect.width * scale,
          height: item.rect.height * scale,
        );
        final rrect = RRect.fromRectAndRadius(ghost, const Radius.circular(11));
        canvas.drawRRect(
          rrect,
          Paint()
            ..style = PaintingStyle.fill
            ..color = const Color(0xFFE23C66).withValues(alpha: alpha * 0.22),
        );
        canvas.drawRRect(
          rrect,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4
            ..color = const Color(0xFFE23C66).withValues(alpha: alpha),
        );
      }
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _AiCanvasEffectsPainter oldDelegate) {
    return oldDelegate.isDark != isDark ||
        oldDelegate.reduceMotion != reduceMotion ||
        oldDelegate.layout != layout ||
        oldDelegate.camera != camera ||
        oldDelegate.paintTick != paintTick;
  }
}
