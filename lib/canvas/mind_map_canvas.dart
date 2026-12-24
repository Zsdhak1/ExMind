import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/mind_map_project.dart';
import '../models/mind_node.dart';
import '../state/mind_map_controller.dart';
import '../theme/node_palette.dart';
import 'edge_painter.dart';
import 'node_card.dart';
import 'tree_layout_engine.dart';

/// 供外层工具栏与搜索弹窗调用的画布视口控制句柄。
class CanvasViewportController extends ChangeNotifier {
  double _scale = 1.0;
  double get scale => _scale;

  VoidCallback? _onFitToScreen;
  VoidCallback? _onResetZoom;
  VoidCallback? _onZoomIn;
  VoidCallback? _onZoomOut;
  ValueChanged<String>? _onCenterOnNode;

  void _attach({
    required VoidCallback onFitToScreen,
    required VoidCallback onResetZoom,
    required VoidCallback onZoomIn,
    required VoidCallback onZoomOut,
    required ValueChanged<String> onCenterOnNode,
  }) {
    _onFitToScreen = onFitToScreen;
    _onResetZoom = onResetZoom;
    _onZoomIn = onZoomIn;
    _onZoomOut = onZoomOut;
    _onCenterOnNode = onCenterOnNode;
  }

  void _detach() {
    _onFitToScreen = null;
    _onResetZoom = null;
    _onZoomIn = null;
    _onZoomOut = null;
    _onCenterOnNode = null;
  }

  void _updateScale(double value) {
    if ((_scale - value).abs() < 0.001) return;
    _scale = value;
    notifyListeners();
  }

  void fitToScreen() => _onFitToScreen?.call();
  void resetZoom() => _onResetZoom?.call();
  void zoomIn() => _onZoomIn?.call();
  void zoomOut() => _onZoomOut?.call();
  void centerOnNode(String nodeId) => _onCenterOnNode?.call(nodeId);
}

/// 无限画布：采用视口坐标定位所有节点，避免负坐标点击裁切，并支持双模式拖拽。
class MindMapCanvas extends StatefulWidget {
  const MindMapCanvas({
    super.key,
    required this.controller,
    required this.viewportController,
    required this.onEditNote,
    required this.onEditStyle,
    this.onAiDecompose,
    this.onAiChat,
    this.onOpenHarness,
    this.onTapHarnessChip,
    this.onCopyNodeId,
  });

  final MindMapController controller;
  final CanvasViewportController viewportController;
  final ValueChanged<String> onEditNote;
  final ValueChanged<String> onEditStyle;
  final ValueChanged<String>? onAiDecompose;
  final ValueChanged<String>? onAiChat;
  final ValueChanged<String>? onOpenHarness;
  final ValueChanged<String>? onTapHarnessChip;
  final ValueChanged<String>? onCopyNodeId;

  @override
  State<MindMapCanvas> createState() => _MindMapCanvasState();
}

class _MindMapCanvasState extends State<MindMapCanvas> {
  static const double _minScale = 0.25;
  static const double _maxScale = 2.5;
  static const TreeLayoutEngine _layoutEngine = TreeLayoutEngine();

  final GlobalKey _stackKey = GlobalKey();
  final CanvasCameraNotifier _camera = CanvasCameraNotifier();

  Size _viewportSize = Size.zero;
  String? _fittedProjectId;
  MindMapProject? _cachedLayoutProject;
  Color? _cachedRootPrimary;
  LayoutResult _latestLayout = LayoutResult.empty;

  Offset get _panOffset => _camera.pan;
  double get _scale => _camera.scale;

  LayoutResult _layoutFor(MindMapProject project, Color rootPrimary) {
    if (identical(_cachedLayoutProject, project) &&
        _cachedRootPrimary == rootPrimary) {
      return _latestLayout;
    }
    final computed = _layoutEngine.compute(project, rootPrimary: rootPrimary);
    _cachedLayoutProject = project;
    _cachedRootPrimary = rootPrimary;
    _latestLayout = computed;
    return computed;
  }

  // 右键/中键画布平移状态（支持从任意位置起手，右键移动超过阈值进入平移不弹菜单）
  int? _panPointerId;
  int _panButtons = 0;
  Offset? _panStartLocal;
  Offset? _lastPanLocal;
  final ValueNotifier<bool> _isCanvasPanning = ValueNotifier<bool>(false);

  // 左键空白画布框选状态（独立 ValueNotifier 驱动选框重绘，拖动期间零重建节点树）
  Offset? _marqueeStartLocal;
  Set<String> _marqueeBaseSelection = const <String>{};
  int _marqueeMode = 0; // 0=替换, 1=Shift加选, 2=Ctrl反选切换
  final ValueNotifier<Rect?> _marqueeViewportRect = ValueNotifier<Rect?>(null);

  // 节点拖拽状态
  String? _draggingNodeId;
  Offset? _dragPointerLocal;
  Offset? _lastFreeGlobalPos;
  DropPreviewTarget? _dropTarget;

  @override
  void initState() {
    super.initState();
    widget.viewportController._attach(
      onFitToScreen: _fitToScreen,
      onResetZoom: _resetZoom,
      onZoomIn: () => _zoomAtViewportCenter(1.18),
      onZoomOut: () => _zoomAtViewportCenter(1 / 1.18),
      onCenterOnNode: _centerOnNode,
    );
  }

  @override
  void didUpdateWidget(covariant MindMapCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewportController != widget.viewportController) {
      oldWidget.viewportController._detach();
      widget.viewportController._attach(
        onFitToScreen: _fitToScreen,
        onResetZoom: _resetZoom,
        onZoomIn: () => _zoomAtViewportCenter(1.18),
        onZoomOut: () => _zoomAtViewportCenter(1 / 1.18),
        onCenterOnNode: _centerOnNode,
      );
    }
  }

  @override
  void dispose() {
    widget.viewportController._detach();
    _camera.dispose();
    _isCanvasPanning.dispose();
    _marqueeViewportRect.dispose();
    super.dispose();
  }

  void _beginMarquee(Offset originLocal, Offset currentLocal) {
    if (widget.controller.isEditing) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    final hw = HardwareKeyboard.instance;
    if (hw.isControlPressed || hw.isMetaPressed) {
      _marqueeMode = 2;
      _marqueeBaseSelection = Set<String>.from(widget.controller.selectedNodeIds);
    } else if (hw.isShiftPressed) {
      _marqueeMode = 1;
      _marqueeBaseSelection = Set<String>.from(widget.controller.selectedNodeIds);
    } else {
      _marqueeMode = 0;
      _marqueeBaseSelection = const <String>{};
    }
    _marqueeStartLocal = originLocal;
    _updateMarquee(currentLocal);
  }

  void _updateMarquee(Offset localPos) {
    final start = _marqueeStartLocal;
    if (start == null) return;
    final vpRect = Rect.fromPoints(start, localPos);
    _marqueeViewportRect.value = vpRect;

    final worldRect = Rect.fromLTRB(
      (vpRect.left - _panOffset.dx) / _scale,
      (vpRect.top - _panOffset.dy) / _scale,
      (vpRect.right - _panOffset.dx) / _scale,
      (vpRect.bottom - _panOffset.dy) / _scale,
    );

    final boxed = <String>{};
    String? primaryHit;
    for (final entry in _latestLayout.nodeRects.entries) {
      if (entry.value.overlaps(worldRect)) {
        boxed.add(entry.key);
        primaryHit ??= entry.key;
      }
    }

    final Set<String> hits;
    if (_marqueeMode == 2) {
      // Ctrl 框选：对框内节点做反选切换（未选变选中，已选变取消）
      hits = <String>{..._marqueeBaseSelection};
      for (final id in boxed) {
        if (!hits.remove(id)) hits.add(id);
      }
    } else if (_marqueeMode == 1) {
      // Shift 框选：叠加到原有选区
      hits = <String>{..._marqueeBaseSelection, ...boxed};
    } else {
      hits = boxed;
    }
    widget.controller.setSelectedNodes(
      hits,
      primaryId: primaryHit != null && hits.contains(primaryHit)
          ? primaryHit
          : (hits.isEmpty ? null : hits.first),
    );
  }

  void _endMarquee() {
    _marqueeStartLocal = null;
    _marqueeBaseSelection = const <String>{};
    _marqueeMode = 0;
    _marqueeViewportRect.value = null;
  }

  Offset _globalToViewport(Offset globalPos) {
    final renderBox =
        _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox == null) return globalPos;
    return renderBox.globalToLocal(globalPos);
  }

  void _setScale(double newScale, Offset anchorLocal) {
    final clamped = newScale.clamp(_minScale, _maxScale);
    if ((clamped - _scale).abs() < 0.0005) return;
    final focalWorld = (anchorLocal - _panOffset) / _scale;
    final nextPan = anchorLocal - focalWorld * clamped;
    _camera.setTransform(nextPan, clamped);
    widget.viewportController._updateScale(clamped);
  }

  void _zoomAtViewportCenter(double factor) {
    final center = _viewportSize == Size.zero
        ? Offset.zero
        : Offset(_viewportSize.width / 2, _viewportSize.height / 2);
    _setScale(_scale * factor, center);
  }

  void _resetZoom() {
    final center = _viewportSize == Size.zero
        ? Offset.zero
        : Offset(_viewportSize.width / 2, _viewportSize.height / 2);
    _setScale(1.0, center);
  }

  void _fitToScreen() {
    if (_viewportSize.isEmpty || _latestLayout.nodeRects.isEmpty) return;
    final bounds = _latestLayout.bounds.inflate(64);
    if (bounds.width <= 0 || bounds.height <= 0) return;

    final scaleX = _viewportSize.width / bounds.width;
    final scaleY = _viewportSize.height / bounds.height;
    final targetScale = math.min(scaleX, scaleY).clamp(_minScale, 1.15);

    final viewportCenter =
        Offset(_viewportSize.width / 2, _viewportSize.height / 2);
    final nextPan = viewportCenter - bounds.center * targetScale;

    _camera.setTransform(nextPan, targetScale);
    widget.viewportController._updateScale(targetScale);
  }

  void _centerOnNode(String nodeId) {
    widget.controller.expandAncestorsOf(nodeId);
    final project = widget.controller.activeProject;
    if (project == null || _viewportSize.isEmpty) return;

    final rootPrimary = _cachedRootPrimary ?? const Color(0xFF2563EB);
    final layout = _layoutFor(project, rootPrimary);
    final rect = layout.nodeRects[nodeId];
    if (rect == null) return;

    final targetScale = _scale < 0.7 ? 1.0 : _scale;
    final viewportCenter =
        Offset(_viewportSize.width / 2, _viewportSize.height / 2);
    _camera.setTransform(
      viewportCenter - rect.center * targetScale,
      targetScale,
    );
    widget.viewportController._updateScale(targetScale);
    widget.controller.selectNode(nodeId);
  }

  DropPreviewTarget? _hitTestDropTarget(String draggedId, Offset localPos) {
    final project = widget.controller.activeProject;
    if (project == null) return null;
    final worldPos = (localPos - _panOffset) / _scale;

    for (final entry in _latestLayout.nodeRects.entries) {
      final candidateId = entry.key;
      if (candidateId == draggedId) continue;
      if (widget.controller.isDescendant(draggedId, candidateId)) continue;

      final rect = entry.value;
      final hitRect = rect.inflate(10);
      if (!hitRect.contains(worldPos)) continue;

      if (candidateId == project.rootNodeId) {
        return DropPreviewTarget(
          targetId: candidateId,
          targetRect: rect,
          zone: DropZone.inside,
        );
      }

      final relativeY =
          ((worldPos.dy - rect.top) / rect.height).clamp(0.0, 1.0);
      final zone = relativeY < 0.25
          ? DropZone.above
          : (relativeY > 0.75 ? DropZone.below : DropZone.inside);

      return DropPreviewTarget(
        targetId: candidateId,
        targetRect: rect,
        zone: zone,
      );
    }
    return null;
  }

  void _handleNodeDragStart(String nodeId, Offset globalPos) {
    final project = widget.controller.activeProject;
    if (project == null) return;

    widget.controller.selectNode(nodeId);
    if (project.layoutMode == LayoutMode.free) {
      final node = project.nodes[nodeId];
      final nodeTopLeft =
          _latestLayout.nodeRects[nodeId]?.topLeft ?? Offset.zero;
      final parentId = node?.parentId;
      final parentTopLeft = parentId == null
          ? Offset.zero
          : (_latestLayout.nodeRects[parentId]?.topLeft ?? Offset.zero);
      widget.controller.beginFreeDrag(nodeId, nodeTopLeft - parentTopLeft);
      setState(() {
        _draggingNodeId = nodeId;
        _lastFreeGlobalPos = _globalToViewport(globalPos);
      });
      return;
    }

    // 自动排版模式不允许拖拽根节点
    if (nodeId == project.rootNodeId) return;
    setState(() {
      _draggingNodeId = nodeId;
      _dragPointerLocal = _globalToViewport(globalPos);
      _dropTarget = null;
    });
  }

  void _handleNodeDragUpdate(String nodeId, DragUpdateDetails details) {
    final project = widget.controller.activeProject;
    if (project == null || _draggingNodeId != nodeId) return;

    if (project.layoutMode == LayoutMode.free) {
      final currentLocal = _globalToViewport(details.globalPosition);
      final prev = _lastFreeGlobalPos ?? currentLocal;
      final viewportDelta = currentLocal - prev;
      _lastFreeGlobalPos = currentLocal;
      widget.controller.updateFreePositionLive(nodeId, viewportDelta / _scale);
      return;
    }

    final localPos = _globalToViewport(details.globalPosition);
    final hit = _hitTestDropTarget(nodeId, localPos);
    setState(() {
      _dragPointerLocal = localPos;
      _dropTarget = hit;
    });
  }

  void _handleNodeDragEnd(String nodeId) {
    final project = widget.controller.activeProject;
    if (project == null || _draggingNodeId != nodeId) return;

    if (project.layoutMode == LayoutMode.free) {
      widget.controller.endFreeDrag();
      setState(() {
        _draggingNodeId = null;
        _lastFreeGlobalPos = null;
      });
      return;
    }

    final drop = _dropTarget;
    setState(() {
      _draggingNodeId = null;
      _dragPointerLocal = null;
      _dropTarget = null;
    });
    if (drop != null) {
      widget.controller.moveNode(nodeId, drop.targetId, drop.zone);
    }
  }

  void _handleNodeDragCancel() {
    final project = widget.controller.activeProject;
    if (project?.layoutMode == LayoutMode.free) {
      widget.controller.endFreeDrag();
    }
    setState(() {
      _draggingNodeId = null;
      _dragPointerLocal = null;
      _lastFreeGlobalPos = null;
      _dropTarget = null;
    });
  }

  void _handleContextAction(String nodeId, NodeContextAction action) {
    final ctrl = widget.controller;
    switch (action) {
      case NodeContextAction.addChild:
        ctrl.addChildNode(nodeId);
      case NodeContextAction.addSibling:
        ctrl.addSiblingNode(nodeId);
      case NodeContextAction.rename:
        ctrl.startEditing(nodeId);
      case NodeContextAction.toggleTask:
        ctrl.toggleTask(nodeId);
      case NodeContextAction.editStyle:
        widget.onEditStyle(nodeId);
      case NodeContextAction.editNote:
        widget.onEditNote(nodeId);
      case NodeContextAction.aiDecompose:
        widget.onAiDecompose?.call(nodeId);
      case NodeContextAction.aiChat:
        widget.onAiChat?.call(nodeId);
      case NodeContextAction.harnessLink:
        widget.onOpenHarness?.call(nodeId);
      case NodeContextAction.copyNodeId:
        widget.onCopyNodeId?.call(nodeId);
      case NodeContextAction.duplicateSubtree:
        ctrl.duplicateSubtree(nodeId);
      case NodeContextAction.toggleCollapse:
        ctrl.toggleCollapse(nodeId);
      case NodeContextAction.resetToAutoLayout:
        ctrl.resetNodeToAutoLayout(nodeId);
      case NodeContextAction.delete:
        ctrl.deleteNode(nodeId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final project = widget.controller.activeProject;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    if (project == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final layout = _layoutFor(project, scheme.primary);
    final focusedIds = widget.controller.computeFocusedNodeIds();
    final selectedPathIds = widget.controller.computeSelectedPathIds();
    final hasFocusFilter = focusedIds.isNotEmpty;
    final selectedId = widget.controller.selectedNodeId;
    final selectedNode = selectedId == null ? null : project.nodes[selectedId];
    final selectedRect =
        selectedId == null ? null : layout.nodeRects[selectedId];
    final rootRect = layout.nodeRects[project.rootNodeId];

    final draggingAutoNode = project.layoutMode == LayoutMode.auto &&
            _draggingNodeId != null
        ? project.nodes[_draggingNodeId!]
        : null;

    final cs = project.canvasStyle;
    final colorScheme = NodePalette.schemeById(cs.colorSchemeId);
    final canvasBg = NodePalette.parseHex(cs.backgroundColorHex) ??
        (isDark ? colorScheme.canvasBgDark : colorScheme.canvasBgLight);
    final dpr = View.maybeOf(context)?.devicePixelRatio ?? 1.0;

    // 预构建固定世界坐标场景：所有节点与连线均位于正坐标包围盒内，
    // 窗口改尺寸、画布平移、滚轮缩放全程仅更新外层 GPU Transform，零节点重建零连线重绘。
    final contentBounds = layout.bounds.inflate(160);
    final worldOrigin = contentBounds.topLeft;
    final worldScene = SizedBox(
      width: math.max(1.0, contentBounds.width),
      height: math.max(1.0, contentBounds.height),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: MindMapEdgePainter(
                    edges: layout.edges,
                    braceGroups: layout.braceGroups,
                    worldOrigin: worldOrigin,
                    edgeColor: scheme.outline,
                    activeEdgeColor: scheme.primary,
                    dropAccentColor: scheme.primary,
                    selectedPathIds: selectedPathIds,
                    focusedIds: focusedIds,
                    dropTarget: _dropTarget,
                  ),
                ),
              ),
            ),
          ),
          for (final entry in layout.nodeRects.entries)
            if (project.nodes.containsKey(entry.key))
              Positioned(
                key: ValueKey('node_${entry.key}'),
                left: entry.value.left - worldOrigin.dx,
                top: entry.value.top - worldOrigin.dy,
                width: entry.value.width,
                height: entry.value.height,
                child: NodeCard(
                  node: project.nodes[entry.key]!,
                  depth: layout.depths[entry.key] ?? 0,
                  accentColor: NodePalette.resolveBranchColor(
                    project,
                    entry.key,
                    scheme.primary,
                  ),
                  canvasStyle: cs,
                  numberLabel: layout.numberLabels[entry.key],
                  progress:
                      layout.taskProgressMap[entry.key] ?? TaskProgress.empty,
                  hiddenDescendantCount: project.nodes[entry.key]!.isCollapsed
                      ? widget.controller.countDescendants(entry.key)
                      : 0,
                  isSelected: widget.controller.isNodeSelected(entry.key),
                  isEditing: widget.controller.editingNodeId == entry.key,
                  isDimmed: hasFocusFilter && !focusedIds.contains(entry.key),
                  isBeingDragged: project.layoutMode == LayoutMode.auto &&
                      _draggingNodeId == entry.key,
                  onTap: () {
                    if (widget.controller.editingNodeId != null &&
                        widget.controller.editingNodeId != entry.key) {
                      FocusManager.instance.primaryFocus?.unfocus();
                    }
                    final hw = HardwareKeyboard.instance;
                    if (hw.isShiftPressed) {
                      widget.controller.selectRangeToNode(entry.key);
                    } else if (hw.isControlPressed || hw.isMetaPressed) {
                      widget.controller.toggleNodeSelection(entry.key);
                    } else {
                      widget.controller.selectNode(entry.key);
                    }
                  },
                  onDoubleTap: () => widget.controller.startEditing(entry.key),
                  onToggleDone: () => widget.controller.toggleDone(entry.key),
                  onToggleCollapse: () =>
                      widget.controller.toggleCollapse(entry.key),
                  onCommitEdit: (value) =>
                      widget.controller.renameNode(entry.key, value),
                  onCancelEdit: widget.controller.stopEditing,
                  onContextAction: (action) =>
                      _handleContextAction(entry.key, action),
                  onTapHarness: widget.onTapHarnessChip == null
                      ? null
                      : () => widget.onTapHarnessChip!(entry.key),
                  onDragStart: (globalPos) =>
                      _handleNodeDragStart(entry.key, globalPos),
                  onDragUpdate: (details) =>
                      _handleNodeDragUpdate(entry.key, details),
                  onDragEnd: () => _handleNodeDragEnd(entry.key),
                  onDragCancel: _handleNodeDragCancel,
                ),
              ),
        ],
      ),
    );

    final gridLayer = cs.showGrid
        ? RepaintBoundary(
            child: CustomPaint(
              painter: CanvasGridPainter(
                camera: _camera,
                dotColor: (canvasBg.computeLuminance() < 0.45
                        ? Colors.white
                        : Colors.black)
                    .withValues(alpha: isDark ? 0.09 : 0.085),
                devicePixelRatio: dpr,
              ),
            ),
          )
        : const SizedBox.expand();

    final canvasContent = Listener(
      onPointerSignal: (event) {
        if (event is PointerScrollEvent) {
          final factor = event.scrollDelta.dy < 0 ? 1.1 : 1 / 1.1;
          _setScale(_scale * factor, event.localPosition);
        }
      },
      onPointerDown: (event) {
        if (event.buttons == kSecondaryMouseButton ||
            event.buttons == kMiddleMouseButton) {
          _panPointerId = event.pointer;
          _panButtons = event.buttons;
          _panStartLocal = event.localPosition;
          _lastPanLocal = event.localPosition;
          if (event.buttons == kMiddleMouseButton) {
            _isCanvasPanning.value = true;
          }
        }
      },
      onPointerMove: (event) {
        if (_panPointerId == event.pointer && _lastPanLocal != null) {
          final delta = event.localPosition - _lastPanLocal!;
          if (!_isCanvasPanning.value) {
            final moved = (event.localPosition - (_panStartLocal ?? event.localPosition))
                .distance;
            if (_panButtons == kSecondaryMouseButton && moved < 4.0) {
              return;
            }
            _isCanvasPanning.value = true;
          }
          _lastPanLocal = event.localPosition;
          _camera.panBy(delta);
        }
      },
      onPointerUp: (event) {
        if (_panPointerId == event.pointer) {
          _panPointerId = null;
          _panButtons = 0;
          _panStartLocal = null;
          _lastPanLocal = null;
          _isCanvasPanning.value = false;
        }
      },
      onPointerCancel: (event) {
        if (_panPointerId == event.pointer) {
          _panPointerId = null;
          _panButtons = 0;
          _panStartLocal = null;
          _lastPanLocal = null;
          _isCanvasPanning.value = false;
        }
      },
      child: ValueListenableBuilder<bool>(
        valueListenable: _isCanvasPanning,
        builder: (context, panning, child) => MouseRegion(
          cursor:
              panning ? SystemMouseCursors.grabbing : SystemMouseCursors.basic,
          child: child,
        ),
        child: ColoredBox(
          color: canvasBg,
          child: Stack(
            key: _stackKey,
            clipBehavior: Clip.hardEdge,
            children: [
              // 空白画布交互：单击取消选中/结束编辑，左键拖动拉出框选矩形（右键/中键拖动平移画布）
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    _marqueeStartLocal = null;
                    if (widget.controller.isEditing) {
                      FocusManager.instance.primaryFocus?.unfocus();
                    }
                    widget.controller.clearSelection();
                  },
                  onPanDown: (details) {
                    _marqueeStartLocal = details.localPosition;
                  },
                  onPanStart: (details) => _beginMarquee(
                    _marqueeStartLocal ?? details.localPosition,
                    details.localPosition,
                  ),
                  onPanUpdate: (details) =>
                      _updateMarquee(details.localPosition),
                  onPanEnd: (_) => _endMarquee(),
                  onPanCancel: _endMarquee,
                  child: gridLayer,
                ),
              ),
              // 纯 GPU 变换的世界场景层（连线 + 全部节点卡片）
              Positioned.fill(
                child: ListenableBuilder(
                  listenable: _camera,
                  child: worldScene,
                  builder: (context, scene) {
                    final pan = _camera.pan;
                    final scale = _camera.scale;
                    return OverflowBox(
                      alignment: Alignment.topLeft,
                      minWidth: 0,
                      maxWidth: double.infinity,
                      minHeight: 0,
                      maxHeight: double.infinity,
                      child: Transform(
                        alignment: Alignment.topLeft,
                        transform: Matrix4.identity()
                          ..translateByDouble(
                            pan.dx + worldOrigin.dx * scale,
                            pan.dy + worldOrigin.dy * scale,
                            0.0,
                            1.0,
                          )
                          ..scaleByDouble(scale, scale, 1.0, 1.0),
                        child: scene,
                      ),
                    );
                  },
                ),
              ),
              // 左键框选蓝框覆盖层（纯 CustomPaint，拖动期间不重建节点树）
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _MarqueeSelectionPainter(
                      rectListenable: _marqueeViewportRect,
                      color: scheme.primary,
                    ),
                  ),
                ),
              ),
              // 选中单个节点旁边的 XMind 风格悬浮“+”快捷新增按钮（多选时隐藏保持画面整洁）
              if (widget.controller.selectedCount == 1 &&
                  selectedNode != null &&
                  selectedRect != null &&
                  !widget.controller.isEditing &&
                  _draggingNodeId == null)
                Positioned.fill(
                  child: ListenableBuilder(
                    listenable: _camera,
                    builder: (context, _) => Stack(
                      clipBehavior: Clip.none,
                      children: _buildQuickAddButtons(
                        structure: cs.structure,
                        node: selectedNode,
                        rect: selectedRect,
                        rootRect: rootRect,
                        accentColor: scheme.primary,
                        surfaceColor: canvasBg,
                      ),
                    ),
                  ),
                ),
              // 自动排版模式下的悬浮拖拽幽灵卡片
              if (draggingAutoNode != null && _dragPointerLocal != null)
                Positioned(
                  left: _dragPointerLocal!.dx + 12,
                  top: _dragPointerLocal!.dy - 18,
                  child: IgnorePointer(
                    child: Material(
                      elevation: 8,
                      borderRadius: BorderRadius.circular(10),
                      color: scheme.primaryContainer.withValues(alpha: 0.94),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _dropTarget == null
                                  ? Icons.drag_indicator
                                  : (_dropTarget!.zone == DropZone.inside
                                      ? Icons.subdirectory_arrow_right
                                      : Icons.swap_vert_rounded),
                              size: 16,
                              color: scheme.onPrimaryContainer,
                            ),
                            const SizedBox(width: 6),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 180),
                              child: Text(
                                draggingAutoNode.title,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onPrimaryContainer,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final nextSize = constraints.biggest;
        if (nextSize != _viewportSize) {
          // 窗口拉动改尺寸时保持画布以左上角锚定（像 XMind/Figma 一样纹丝不动，彻底消除居中抢拉导致的抽搐）；
          // 右侧面板展开/收起时的居中左移由 WorkbenchPage 外层的弹簧 Transform.translate 独立驱动。
          _viewportSize = nextSize;
        }

        // 首次加载或切换项目时自动居中适配屏幕
        if (_fittedProjectId != project.id && !_viewportSize.isEmpty) {
          _fittedProjectId = project.id;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _fitToScreen();
          });
        }

        return canvasContent;
      },
    );
  }

  List<Widget> _buildQuickAddButtons({
    required MapStructure structure,
    required MindNode node,
    required Rect rect,
    required Rect? rootRect,
    required Color accentColor,
    required Color surfaceColor,
  }) {
    const double btnSize = 18;
    const double gap = 6;
    final capsuleReserve =
        node.harness != null ? TreeLayoutEngine.harnessCapsuleReserve : 0.0;
    final cardBottom = rect.bottom - capsuleReserve;
    final left = rect.left * _scale + _panOffset.dx;
    final right = rect.right * _scale + _panOffset.dx;
    final bottom = rect.bottom * _scale + _panOffset.dy;
    final centerX = rect.center.dx * _scale + _panOffset.dx;
    final cardCenterY = ((rect.top + cardBottom) / 2) * _scale + _panOffset.dy;

    final bool expandLeft = structure == MapStructure.logicLeft ||
        (structure == MapStructure.mindMap &&
            !node.isRoot &&
            rootRect != null &&
            rect.center.dx < rootRect.center.dx);

    late final Offset childPos;
    late final Offset siblingPos;
    if (structure == MapStructure.orgChart) {
      childPos = Offset(centerX - btnSize / 2, bottom + gap);
      siblingPos = Offset(right + gap, cardCenterY - btnSize / 2);
    } else if (expandLeft) {
      childPos = Offset(left - btnSize - gap, cardCenterY - btnSize / 2);
      // 贴近下边缘居中；有下方悬浮胶囊时放在胶囊下方避免遮挡
      siblingPos = Offset(
        centerX - btnSize / 2,
        node.harness != null ? bottom + 2 : bottom - 5,
      );
    } else {
      childPos = Offset(right + gap, cardCenterY - btnSize / 2);
      siblingPos = Offset(
        centerX - btnSize / 2,
        node.harness != null ? bottom + 2 : bottom - 5,
      );
    }

    return <Widget>[
      Positioned(
        left: childPos.dx,
        top: childPos.dy,
        child: _QuickAddDotButton(
          key: const ValueKey('quick_add_child'),
          tooltip: '添加子节点 (Tab)',
          accentColor: accentColor,
          haloColor: surfaceColor,
          onTap: () => widget.controller.addChildNode(node.id),
        ),
      ),
      if (!node.isRoot)
        Positioned(
          left: siblingPos.dx,
          top: siblingPos.dy,
          child: _QuickAddDotButton(
            key: const ValueKey('quick_add_sibling'),
            tooltip: '添加同级主题 (Enter)',
            accentColor: accentColor,
            haloColor: surfaceColor,
            onTap: () => widget.controller.addSiblingNode(node.id),
          ),
        ),
    ];
  }
}

class _QuickAddDotButton extends StatefulWidget {
  const _QuickAddDotButton({
    super.key,
    required this.tooltip,
    required this.accentColor,
    required this.haloColor,
    required this.onTap,
  });

  final String tooltip;
  final Color accentColor;
  final Color haloColor;
  final VoidCallback onTap;

  @override
  State<_QuickAddDotButton> createState() => _QuickAddDotButtonState();
}

class _QuickAddDotButtonState extends State<_QuickAddDotButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedScale(
            scale: _hovered ? 1.15 : 1.0,
            duration: const Duration(milliseconds: 110),
            child: Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: widget.accentColor,
                border: Border.all(color: widget.haloColor, width: 1.6),
                boxShadow: [
                  BoxShadow(
                    color: widget.accentColor.withValues(alpha: 0.28),
                    blurRadius: 5,
                    offset: const Offset(0, 1.5),
                  ),
                ],
              ),
              child: const Icon(
                Icons.add_rounded,
                size: 12,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 左键空白画布拖出的半透明框选矩形，直接订阅 ValueNotifier 独立重绘，不触发节点树重建。
class _MarqueeSelectionPainter extends CustomPainter {
  _MarqueeSelectionPainter({
    required this.rectListenable,
    required this.color,
  }) : super(repaint: rectListenable);

  final ValueNotifier<Rect?> rectListenable;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = rectListenable.value;
    if (rect == null || (rect.width < 2 && rect.height < 2)) return;

    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(4));
    final fillPaint = Paint()
      ..color = color.withValues(alpha: 0.12)
      ..style = PaintingStyle.fill;
    final strokePaint = Paint()
      ..color = color.withValues(alpha: 0.78)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25;
    canvas.drawRRect(rrect, fillPaint);
    canvas.drawRRect(rrect, strokePaint);
  }

  @override
  bool shouldRepaint(covariant _MarqueeSelectionPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.rectListenable != rectListenable;
  }
}
