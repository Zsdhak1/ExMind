import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:aether_ui/aether_ui.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart'
    show ValueListenable, kIsWeb, setEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/mind_map_project.dart';
import '../services/media_preview_service.dart';
import 'ink_layer_painter.dart';
import 'stylus_state.dart';
import '../models/mind_node.dart';
import '../state/mind_map_controller.dart';
import '../theme/node_palette.dart';
import '../ui/exmind_glyphs.dart';
import '../ui/exmind_tooltip.dart';
import 'annotations_painter.dart';
import 'ai_canvas_effects.dart';
import 'canvas_quick_bars.dart';
import 'edge_painter.dart';
import 'markdown_node_content.dart';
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
  bool Function(LogicalKeyboardKey key)? _onNavigateDirection;
  Offset Function()? _onViewportCenterRelativeToRoot;
  bool Function(String nodeId)? _onStartConnectToParent;
  bool Function()? _onCancelConnectToParent;
  bool Function()? _isConnectingToParent;
  bool Function(String nodeId)? _onDetachFromParent;
  void Function(List<String> paths, Offset localPos)? _onSimulateExternalDrop;
  bool Function(String sourceNodeId)? _onStartAddRelationship;
  bool Function()? _onCancelAddRelationship;
  bool Function()? _isAddingRelationship;
  bool Function()? _onClearEdgeSelection;
  bool Function()? _onDetachSelectedEdge;
  Future<Uint8List?> Function({double pixelRatio})? _onCaptureScenePng;
  Rect? Function(String nodeId)? _onGetNodeGlobalRect;
  Rect? Function()? _onGetQuickBarGlobalRect;
  bool Function(MdInlineFormat format)? _applyInlineFormatHandler;
  bool Function()? _commitAndAddChildHandler;

  final ValueNotifier<int> _cameraMoveRevision = ValueNotifier<int>(0);
  final ValueNotifier<String?> _selectedEdgeChildId = ValueNotifier<String?>(null);

  /// 供外部引导浮层监听画布平移/缩放变化，使锚点高亮与箭头提示实时紧贴目标节点。
  Listenable get cameraListenable => _cameraMoveRevision;

  /// 供移动端底部上下文栏监听当前选中的分支连线子节点 ID。
  ValueNotifier<String?> get selectedEdgeChildIdListenable =>
      _selectedEdgeChildId;

  void _notifyCameraMoved() {
    _cameraMoveRevision.value++;
  }

  void _updateSelectedEdgeChildId(String? childId) {
    if (_selectedEdgeChildId.value != childId) {
      _selectedEdgeChildId.value = childId;
    }
  }

  void _attach({
    required VoidCallback onFitToScreen,
    required VoidCallback onResetZoom,
    required VoidCallback onZoomIn,
    required VoidCallback onZoomOut,
    required ValueChanged<String> onCenterOnNode,
    required bool Function(LogicalKeyboardKey key) onNavigateDirection,
    required Offset Function() onViewportCenterRelativeToRoot,
    required bool Function(String nodeId) onStartConnectToParent,
    required bool Function() onCancelConnectToParent,
    required bool Function() isConnectingToParent,
    required bool Function(String nodeId) onDetachFromParent,
    required void Function(List<String> paths, Offset localPos)
        onSimulateExternalDrop,
    required bool Function(String sourceNodeId) onStartAddRelationship,
    required bool Function() onCancelAddRelationship,
    required bool Function() isAddingRelationship,
    required bool Function() onClearEdgeSelection,
    required bool Function() onDetachSelectedEdge,
    required Future<Uint8List?> Function({double pixelRatio})
        onCaptureScenePng,
    required Rect? Function(String nodeId) onGetNodeGlobalRect,
    required Rect? Function() onGetQuickBarGlobalRect,
  }) {
    _onFitToScreen = onFitToScreen;
    _onResetZoom = onResetZoom;
    _onZoomIn = onZoomIn;
    _onZoomOut = onZoomOut;
    _onCenterOnNode = onCenterOnNode;
    _onNavigateDirection = onNavigateDirection;
    _onViewportCenterRelativeToRoot = onViewportCenterRelativeToRoot;
    _onStartConnectToParent = onStartConnectToParent;
    _onCancelConnectToParent = onCancelConnectToParent;
    _isConnectingToParent = isConnectingToParent;
    _onDetachFromParent = onDetachFromParent;
    _onSimulateExternalDrop = onSimulateExternalDrop;
    _onStartAddRelationship = onStartAddRelationship;
    _onCancelAddRelationship = onCancelAddRelationship;
    _isAddingRelationship = isAddingRelationship;
    _onClearEdgeSelection = onClearEdgeSelection;
    _onDetachSelectedEdge = onDetachSelectedEdge;
    _onCaptureScenePng = onCaptureScenePng;
    _onGetNodeGlobalRect = onGetNodeGlobalRect;
    _onGetQuickBarGlobalRect = onGetQuickBarGlobalRect;
  }

  void _detach() {
    _onFitToScreen = null;
    _onResetZoom = null;
    _onZoomIn = null;
    _onZoomOut = null;
    _onCenterOnNode = null;
    _onNavigateDirection = null;
    _onViewportCenterRelativeToRoot = null;
    _onStartConnectToParent = null;
    _onCancelConnectToParent = null;
    _isConnectingToParent = null;
    _onDetachFromParent = null;
    _onSimulateExternalDrop = null;
    _onStartAddRelationship = null;
    _onCancelAddRelationship = null;
    _isAddingRelationship = null;
    _onClearEdgeSelection = null;
    _onDetachSelectedEdge = null;
    _onCaptureScenePng = null;
    _onGetNodeGlobalRect = null;
    _onGetQuickBarGlobalRect = null;
    _applyInlineFormatHandler = null;
    _commitAndAddChildHandler = null;
  }

  /// 由当前处于行内编辑态的节点卡片注册，使移动端键盘辅助栏能直接操作实时输入控制器。
  void attachActiveEditorHandlers({
    bool Function(MdInlineFormat format)? applyInlineFormat,
    bool Function()? commitAndAddChild,
  }) {
    _applyInlineFormatHandler = applyInlineFormat;
    _commitAndAddChildHandler = commitAndAddChild;
  }

  /// 仅在回调仍匹配当前编辑器实例时注销，避免编辑节点切换时误清后继节点回调。
  void detachActiveEditorHandlers({
    bool Function(MdInlineFormat format)? applyInlineFormat,
    bool Function()? commitAndAddChild,
  }) {
    if (applyInlineFormat != null &&
        identical(_applyInlineFormatHandler, applyInlineFormat)) {
      _applyInlineFormatHandler = null;
    }
    if (commitAndAddChild != null &&
        identical(_commitAndAddChildHandler, commitAndAddChild)) {
      _commitAndAddChildHandler = null;
    }
  }

  bool applyInlineFormatToActiveEditor(MdInlineFormat format) =>
      _applyInlineFormatHandler?.call(format) ?? false;

  bool commitActiveEditAndAddChild() =>
      _commitAndAddChildHandler?.call() ?? false;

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
  bool navigateDirection(LogicalKeyboardKey key) =>
      _onNavigateDirection?.call(key) ?? false;
  Offset viewportCenterRelativeToRoot() =>
      _onViewportCenterRelativeToRoot?.call() ?? Offset.zero;
  bool startConnectToParent(String nodeId) =>
      _onStartConnectToParent?.call(nodeId) ?? false;
  bool cancelConnectToParent() => _onCancelConnectToParent?.call() ?? false;
  bool get isConnectingToParent => _isConnectingToParent?.call() ?? false;
  bool detachNodeFromParent(String nodeId) =>
      _onDetachFromParent?.call(nodeId) ?? false;
  void handleExternalFilesDrop(List<String> paths, Offset localPos) =>
      _onSimulateExternalDrop?.call(paths, localPos);
  bool startAddRelationship(String sourceNodeId) =>
      _onStartAddRelationship?.call(sourceNodeId) ?? false;
  bool cancelAddRelationship() => _onCancelAddRelationship?.call() ?? false;
  bool get isAddingRelationship => _isAddingRelationship?.call() ?? false;
  bool clearEdgeSelection() => _onClearEdgeSelection?.call() ?? false;
  bool detachSelectedEdge() => _onDetachSelectedEdge?.call() ?? false;
  Future<Uint8List?> captureScenePngBytes({double pixelRatio = 2.0}) =>
      _onCaptureScenePng?.call(pixelRatio: pixelRatio) ??
      Future<Uint8List?>.value(null);

  /// 获取指定节点卡片当前的全局屏幕矩形（用于精准对齐引导浮层、聚光灯与箭头提示）。
  Rect? getNodeGlobalRect(String nodeId) => _onGetNodeGlobalRect?.call(nodeId);

  /// 获取当前展示中的节点悬浮快捷编辑栏全局屏幕矩形。
  Rect? getQuickBarGlobalRect() => _onGetQuickBarGlobalRect?.call();

  @override
  void dispose() {
    _cameraMoveRevision.dispose();
    _selectedEdgeChildId.dispose();
    super.dispose();
  }
}

class _LayoutCacheEntry {
  const _LayoutCacheEntry({
    required this.projectId,
    required this.sheetId,
    required this.nodes,
    required this.layoutMode,
    required this.canvasStyle,
    required this.rootPrimary,
    required this.drillRootId,
    required this.result,
  });

  final String projectId;
  final String sheetId;
  final Map<String, MindNode> nodes;
  final LayoutMode layoutMode;
  final CanvasStyle canvasStyle;
  final Color rootPrimary;
  final String? drillRootId;
  final LayoutResult result;
}

/// 无限画布：采用视口坐标定位所有节点，避免负坐标点击裁切，并支持双模式拖拽。
class MindMapCanvas extends StatefulWidget {
  const MindMapCanvas({
    super.key,
    required this.controller,
    required this.viewportController,
    this.stylusController,
    this.onOpenPdfPip,
    required this.onEditNote,
    required this.onEditStyle,
    this.onAiDecompose,
    this.onAiExtractDocument,
    this.onAiChat,
    this.onOpenHarness,
    this.onTapHarnessChip,
    this.onCopyNodeId,
    this.onCopyNodes,
    this.onCutNodes,
    this.onPasteNodes,
    this.onInsertImageNode,
    this.onInsertFileNode,
    this.onInsertFromTemplate,
    this.onConvertNodeKind,
    this.onSaveNodeAsTemplate,
    this.onEditRichNodeContent,
    this.onOpenLinkNodeExternal,
    this.onCodeCopied,
    this.onOpenMediaLightbox,
    this.onOpenFileNodeExternal,
    this.onRelocateNodeMedia,
    this.onAiGenerateProject,
    this.onNodesConnected,
    this.onNodesDetached,
    this.onStyleCopied,
    this.onStylePasted,
    this.onExternalFilesDropped,
    this.showMinimap = false,
    this.minimapRightInset = 16.0,
    this.topSafeClearance = 56.0,
    this.bottomSafeClearance = 68.0,
    this.hideFloatingQuickBars = false,
    this.onContextMenuOpenChanged,
  });

  final MindMapController controller;
  final CanvasViewportController viewportController;
  final StylusController? stylusController;
  final ValueChanged<String>? onOpenPdfPip;
  final ValueChanged<String> onEditNote;
  final ValueChanged<String> onEditStyle;
  final ValueChanged<String>? onAiDecompose;
  final ValueChanged<String>? onAiExtractDocument;
  final ValueChanged<String>? onAiChat;
  final ValueChanged<String>? onOpenHarness;
  final ValueChanged<String>? onTapHarnessChip;
  final ValueChanged<String>? onCopyNodeId;
  final VoidCallback? onCopyNodes;
  final VoidCallback? onCutNodes;
  final void Function(String? targetParentId, Offset? floatingRelativeToRoot)?
      onPasteNodes;
  final void Function(String? targetParentId, Offset? floatingRelativeToRoot)?
      onInsertImageNode;
  final void Function(String? targetParentId, Offset? floatingRelativeToRoot)?
      onInsertFileNode;
  final void Function(String? targetParentId, Offset? floatingRelativeToRoot)?
      onInsertFromTemplate;
  final ValueChanged<String>? onConvertNodeKind;
  final ValueChanged<String>? onSaveNodeAsTemplate;
  final ValueChanged<String>? onEditRichNodeContent;
  final ValueChanged<String>? onOpenLinkNodeExternal;
  final VoidCallback? onCodeCopied;
  final ValueChanged<String>? onOpenMediaLightbox;
  final ValueChanged<String>? onOpenFileNodeExternal;
  final ValueChanged<String>? onRelocateNodeMedia;
  final VoidCallback? onAiGenerateProject;
  final void Function(int connectedCount, String targetTitle)? onNodesConnected;
  final ValueChanged<int>? onNodesDetached;
  final VoidCallback? onStyleCopied;
  final ValueChanged<int>? onStylePasted;
  final void Function(
    List<String> filePaths,
    String? targetParentId,
    Offset? floatingRelativeToRoot,
  )? onExternalFilesDropped;
  final bool showMinimap;
  final double minimapRightInset;
  final double topSafeClearance;
  final double bottomSafeClearance;

  /// 手机窄屏启用底部上下文拇指操作栏时隐藏节点/连线头顶的桌面小浮条，避免遮挡画布。
  final bool hideFloatingQuickBars;

  /// 当空白画布右键菜单或节点共享右键菜单打开/全部关闭时回调外层。
  final ValueChanged<bool>? onContextMenuOpenChanged;

  @override
  State<MindMapCanvas> createState() => _MindMapCanvasState();
}

class _MindMapCanvasState extends State<MindMapCanvas> {
  static const double _minScale = 0.25;
  static const double _maxScale = 2.5;
  static const TreeLayoutEngine _layoutEngine = TreeLayoutEngine();

  final GlobalKey _stackKey = GlobalKey();
  final GlobalKey _worldSceneBoundaryKey = GlobalKey();
  final GlobalKey _quickBarKey = GlobalKey();
  final CanvasCameraNotifier _camera = CanvasCameraNotifier();
  Color _lastCanvasBg = Colors.white;

  Size _viewportSize = Size.zero;
  double _lastViewportHeight = 0.0;
  double _lastRevealedViewportHeight = 0.0;
  String? _lastEditingNodeId;
  bool _pendingEnsureEditingVisible = false;
  double _pendingEditRevealViewInsetBottom = 0.0;
  String? _fittedProjectId;
  String? _fittedSheetId;
  String? _fittedDrillRootId;
  MindMapProject? _cachedLayoutProject;
  Color? _cachedRootPrimary;
  String? _cachedDrillRootId;
  LayoutResult _latestLayout = LayoutResult.empty;

  /// 多画布 / 多项目 LRU 布局缓存（最多保留 8 份）：
  /// 切换画布标签或来回切页时直接 O(1) 命中，避免每次重复执行数十个节点的 TextPainter.layout()。
  static const int _maxLayoutCacheEntries = 8;
  final List<_LayoutCacheEntry> _layoutLruCache = <_LayoutCacheEntry>[];

  Offset get _panOffset => _camera.pan;
  double get _scale => _camera.scale;

  LayoutResult _layoutFor(MindMapProject project, Color rootPrimary) {
    final drillId = widget.controller.drillDownRootId;
    if (identical(_cachedLayoutProject, project) &&
        _cachedRootPrimary == rootPrimary &&
        _cachedDrillRootId == drillId) {
      return _latestLayout;
    }
    for (var i = _layoutLruCache.length - 1; i >= 0; i--) {
      final entry = _layoutLruCache[i];
      if (entry.projectId == project.id &&
          entry.sheetId == project.activeSheetId &&
          identical(entry.nodes, project.nodes) &&
          entry.layoutMode == project.layoutMode &&
          entry.canvasStyle == project.canvasStyle &&
          entry.rootPrimary == rootPrimary &&
          entry.drillRootId == drillId) {
        if (i != _layoutLruCache.length - 1) {
          _layoutLruCache.removeAt(i);
          _layoutLruCache.add(entry);
        }
        _cachedLayoutProject = project;
        _cachedRootPrimary = rootPrimary;
        _cachedDrillRootId = drillId;
        _latestLayout = entry.result;
        return entry.result;
      }
    }
    final computed = _layoutEngine.compute(
      project,
      rootPrimary: rootPrimary,
      overrideRootId: drillId,
    );
    _layoutLruCache.add(
      _LayoutCacheEntry(
        projectId: project.id,
        sheetId: project.activeSheetId,
        nodes: project.nodes,
        layoutMode: project.layoutMode,
        canvasStyle: project.canvasStyle,
        rootPrimary: rootPrimary,
        drillRootId: drillId,
        result: computed,
      ),
    );
    if (_layoutLruCache.length > _maxLayoutCacheEntries) {
      _layoutLruCache.removeAt(0);
    }
    _cachedLayoutProject = project;
    _cachedRootPrimary = rootPrimary;
    _cachedDrillRootId = drillId;
    _latestLayout = computed;
    return computed;
  }

  // 右键/中键画布平移状态（支持从任意位置起手，右键移动超过阈值进入平移不弹菜单）
  int? _panPointerId;
  int _panButtons = 0;
  Offset? _panStartLocal;
  Offset? _lastPanLocal;
  final ValueNotifier<bool> _isCanvasPanning = ValueNotifier<bool>(false);

  // 触控多指捏合缩放 & 双指平移状态（纯 GPU 驱动 _camera，拖动/缩放期间零 setState）
  final Map<int, Offset> _activeTouchPointers = <int, Offset>{};
  double? _pinchStartDistance;
  double _pinchStartScale = 1.0;
  Offset? _pinchLastFocal;
  bool _isMultiTouchActive = false;
  bool _suppressTouchAfterPinch = false;

  // 笔记本精密触控板原生捏合缩放状态
  double _trackpadBaseScale = 1.0;

  // 空白画布单指触控平移 vs 鼠标左键框选分流状态
  PointerDeviceKind? _blankDragKind;
  bool _isBlankTouchPanning = false;
  Offset? _blankTouchLastLocal;

  bool _isFingerTouch(PointerDeviceKind? kind) =>
      kind == PointerDeviceKind.touch;
  bool _isStylusKind(PointerDeviceKind? kind) =>
      kind == PointerDeviceKind.stylus ||
      kind == PointerDeviceKind.invertedStylus;
  bool _isTouchLike(PointerDeviceKind? kind) =>
      _isFingerTouch(kind) || _isStylusKind(kind);

  final _stylusOverlayNotifier = ValueNotifier(ActiveStylusOverlay.empty);
  int? _activeStylusPointerId;
  DateTime? _lastStylusUpAt;
  bool get _isPalmRejected =>
      _activeStylusPointerId != null ||
      (_lastStylusUpAt != null &&
          DateTime.now().difference(_lastStylusUpAt!) <
              const Duration(milliseconds: 220));

  int _inkSeq = 0;
  // 笔迹不可变。布局移动只需平移包围盒，无需重新遍历每一个采样点。
  final _strokeBounds = Expando<Rect>();

  Rect _localInkBounds(MindInkStroke stroke) {
    final cached = _strokeBounds[stroke];
    if (cached != null) return cached;
    final first = stroke.points.first.toOffset();
    var bounds = Rect.fromPoints(first, first);
    for (final point in stroke.points.skip(1)) {
      final p = point.toOffset();
      bounds = bounds.expandToInclude(Rect.fromPoints(p, p));
    }
    return _strokeBounds[stroke] = bounds.inflate(stroke.strokeWidth);
  }

  _PenGesture? _gesture;
  final _inkSmoother = InkInputSmoother();
  List<ResolvedRelationshipGeometry> _inkRelationships = const [];

  Offset _inkWorld(Offset local) => (local - _panOffset) / _scale;
  String? _inkNodeAt(Offset local) {
    final world = _inkWorld(local);
    for (final entry in _latestLayout.nodeRects.entries) {
      if (entry.value.contains(world)) return entry.key;
    }
    return null;
  }

  bool _isInsideInlinePdfPreviewArea(String id, Offset local) {
    final node = widget.controller.activeProject?.nodes[id];
    if (node == null ||
        node.kind != NodeKind.file ||
        node.isContentCollapsed ||
        node.payload?.fileDisplayMode != FileNodeDisplayMode.inlinePreview) {
      return false;
    }
    final ref = node.payload?.fileRef;
    final rect = _latestLayout.nodeRects[id]!;
    return describeFileType(ref?.name ?? node.title, ref?.mimeType).category ==
            'pdf' &&
        Rect.fromLTRB(
          rect.left,
          rect.top + 34,
          rect.right,
          rect.bottom - 28,
        ).contains(_inkWorld(local));
  }

  bool _sideButton(PointerEvent e) =>
      e.buttons & (kPrimaryStylusButton | kSecondaryStylusButton) != 0;

  void _hoverPen(PointerHoverEvent? e) {
    final c = widget.stylusController;
    final old = _stylusOverlayNotifier.value;
    if (e == null || c == null ||
        (!_isStylusKind(e.kind) &&
            !(e.kind == PointerDeviceKind.mouse &&
                c.mode == StylusInteractionMode.ink))) {
      if (old.hover != null) {
        _stylusOverlayNotifier.value = old.copyWith(hover: null);
      }
      return;
    }
    final ink = c.mode == StylusInteractionMode.ink;
    final erase =
        e.kind == PointerDeviceKind.invertedStylus ||
        (ink && (_sideButton(e) || c.activeTool == InkToolKind.eraser));
    final theme = Theme.of(context);
    _stylusOverlayNotifier.value = old.copyWith(
      hover: StylusHoverState(
        viewportPos: e.localPosition,
        isEraser: erase,
        // 使用普通圆环，避免导航光标额外绘制十字线。
        inkTool: ink ? c.activeTool : InkToolKind.pen,
        radius: erase
            ? 10
            : ink
            ? c.activeStrokeWidth / 2
            : 7,
        color: erase
            ? const Color(0xffab6262)
            : ink
            ? StylusController.resolveDisplayColor(
                c.activeStrokeColorHex,
                isDark: theme.brightness == Brightness.dark,
                tool: c.activeTool,
              )
            : theme.colorScheme.primary,
      ),
    );
  }

  // Listener 仍接收原始事件，已接管的指针退出卡片拖动和空白菜单竞争。
  void _claimPointer(int pointer) {
    GestureBinding.instance.gestureArena
        .add(pointer, const _PenArenaMember())
        .resolve(GestureDisposition.accepted);
  }

  bool _startPen(PointerDownEvent e) {
    _hoverPen(null);
    final pen = _isStylusKind(e.kind);
    final finger = _isFingerTouch(e.kind);
    final c = widget.stylusController;
    final mouse = c?.mode == StylusInteractionMode.ink &&
        e.kind == PointerDeviceKind.mouse &&
        e.buttons == kPrimaryMouseButton;
    if (!pen && !finger && !mouse) return false;
    if (finger) {
      if (_isPalmRejected) {
        _claimPointer(e.pointer);
        return true;
      }
      _activeTouchPointers[e.pointer] = e.localPosition;
      if (_activeTouchPointers.length >= 2) {
        _cancelPen();
        _syncPinchStart();
        return true;
      }
    } else if (mouse) {
      if (_gesture != null || _activeStylusPointerId != null) {
        _claimPointer(e.pointer);
        return true;
      }
    } else {
      if (_activeStylusPointerId != null) {
        _claimPointer(e.pointer);
        return true;
      }
      _cancelPen();
      _activeStylusPointerId = e.pointer;
      if (_activeTouchPointers.isNotEmpty) {
        _suppressTouchAfterPinch = true;
        _isMultiTouchActive = false;
      }
    }
    final start = e.localPosition;
    final source = _inkNodeAt(start);
    if (source != null && _isInsideInlinePdfPreviewArea(source, start)) {
      // 子层 Listener 已收到原始事件。只阻止外层卡片拖动，不创建画布笔势。
      _claimPointer(e.pointer);
      return true;
    }
    final ink = c?.mode == StylusInteractionMode.ink;
    if (finger &&
        (!ink ||
            c!.stylusOnlyDrawing ||
            _isMultiTouchActive ||
            _suppressTouchAfterPinch)) {
      return false;
    }

    final rect = _latestLayout.nodeRects[source];
    final _PenAction action;
    if (e.kind == PointerDeviceKind.invertedStylus ||
        (ink && (_sideButton(e) || c!.activeTool == InkToolKind.eraser))) {
      action = _PenAction.erase;
    } else if (ink) {
      action = _PenAction.write;
    } else if (_isAddingRelationship || _isConnectingToParent) {
      return false;
    } else if (source == null) {
      action = _PenAction.lasso;
    } else if (_sideButton(e)) {
      action = _PenAction.relationship;
    } else if (!rect!.deflate(14 / _scale).contains(_inkWorld(start))) {
      action = _PenAction.branch;
    } else {
      return false;
    }

    _claimPointer(e.pointer);
    final theme = Theme.of(context);
    final rootId = widget.controller.activeProject?.rootNodeId;
    _inkSmoother.reset();
    final g = _gesture = _PenGesture(
      pointer: e.pointer,
      action: action,
      source: source,
      start: start,
      origin:
          rect?.topLeft ??
          _latestLayout.nodeRects[rootId]?.center ??
          Offset.zero,
      accent: theme.colorScheme.primary,
      ink: ink,
      controller: c,
      dark: theme.brightness == Brightness.dark,
    );
    if (ink || action == _PenAction.erase) c?.setActivelyDrawing(true);
    _samplePen(g, e);
    return true;
  }

  void _samplePen(_PenGesture g, PointerEvent e) {
    final p = e.localPosition;
    final previous = g.path.lastOrNull ?? p;
    final finishing = e is PointerUpEvent && g.action == _PenAction.write;
    if (g.path.isNotEmpty && p == previous && !finishing) return;
    g.path.add(p);
    final distance = (p - g.start).distance;
    final notifier = _stylusOverlayNotifier;
    switch (g.action) {
      case _PenAction.write:
        final sample = finishing
            ? InkPoint(p.dx, p.dy, p: g.points.last.p)
            : _inkSmoother.sampleFromEvent(e, p);
        final point = _inkWorld(sample.toOffset()) - g.origin;
        if (g.points.lastOrNull?.toOffset() == point) return;
        g.points.add(InkPoint(point.dx, point.dy, p: sample.p));
        notifier.value = ActiveStylusOverlay(
          activeStroke: ActiveStylusStroke(
            scope: g.scope,
            anchorNodeId: g.source,
            tool: g.tool,
            color: g.color,
            strokeWidth: g.width,
            opacity: g.opacity,
            points: g.points,
          ),
        );
      case _PenAction.erase:
        _collectInkHits(g, previous, p);
        notifier.value = ActiveStylusOverlay(eraserPath: g.path);
      case _PenAction.lasso:
        if (distance > 10 || notifier.value.lassoPoints != null) {
          notifier.value = ActiveStylusOverlay(lassoPoints: g.path);
        }
      case _PenAction.branch:
        notifier.value = distance > 36 && _inkNodeAt(p) == null
            ? ActiveStylusOverlay(
                branchPull: ActiveBranchPullPreview(
                  sourceNodeId: g.source!,
                  startViewport: g.start,
                  endViewport: p,
                  accentColor: g.accent,
                ),
              )
            : ActiveStylusOverlay.empty;
      case _PenAction.relationship:
        final target = _inkNodeAt(p);
        final rects = _latestLayout.nodeRects;
        Offset anchor(String id, Offset local) {
          final rect = rects[id]!;
          final a = MindRelationship.normalizeAnchorOnRect(
            rect,
            _inkWorld(local),
          );
          return _panOffset +
              MindRelationship.resolveAnchorPoint(rect, a) * _scale;
        }
        if (rects[g.source] == null) return;
        final hit = target == g.source ? null : target;
        notifier.value = ActiveStylusOverlay(
          relationshipPull: ActiveRelationshipPullPreview(
            sourceNodeId: g.source!,
            startViewport: anchor(g.source!, p),
            endViewport: hit == null ? p : anchor(hit, p),
            hoverTargetNodeId: hit,
            accentColor: g.accent,
          ),
        );
    }
  }

  void _collectInkHits(
    _PenGesture g,
    Offset from,
    Offset to, {
    bool scribble = false,
  }) {
    final project = widget.controller.activeProject;
    if (project == null) return;
    final rects = _latestLayout.nodeRects;
    final steps = math.max(1, ((to - from).distance / 4).ceil());
    bool intersects(List<Offset> path, double radius) {
      for (var i = 0; i <= steps; i++) {
        if (MindInkStroke.hitTestPolyline(
          path,
          _inkWorld(Offset.lerp(from, to, i / steps)!),
          radius,
        )) {
          return true;
        }
      }
      return false;
    }

    for (final s in project.inkStrokes) {
      if (g.controller?.inkVisible == false) break;
      if (s.scope == InkStrokeScope.pdfPage || g.erased.contains(s.id)) {
        continue;
      }
      if (scribble && (s.scope != g.scope || s.anchorNodeId != g.source)) {
        continue;
      }
      final origin = s.scope == InkStrokeScope.canvas
          ? rects[project.rootNodeId]?.center ?? Offset.zero
          : rects[s.anchorNodeId]?.topLeft;
      if (origin == null) continue;
      if (s.points.isEmpty ||
          !_localInkBounds(s)
              .shift(origin)
              .overlaps(
                Rect.fromPoints(
                  _inkWorld(from),
                  _inkWorld(to),
                ).inflate(10 / _scale),
              )) {
        continue;
      }
      final path = g.paths.putIfAbsent(
        s.id,
        () => [for (final sample in s.points) origin + sample.toOffset()],
      );
      if (intersects(path, (scribble ? 3 : 10) / _scale + s.strokeWidth / 2)) {
        g.erased.add(s.id);
      }
    }
    if (g.ink) return;
    if (g.erased.isNotEmpty) {
      widget.controller.removeInkStrokesByIds(g.erased);
      g.erased.clear();
    }
    for (final r in _inkRelationships) {
      final id = r.relationship.id;
      if (g.deleted.contains(id)) continue;
      final path = g.curves.putIfAbsent(
        id,
        () => [for (var i = 0; i <= 48; i++) _curvePoint(r, i / 48)],
      );
      if (intersects(path, 10 / _scale)) {
        g.deleted.add(id);
        widget.controller.deleteRelationship(id);
      }
    }
  }

  Offset _curvePoint(ResolvedRelationshipGeometry r, double t) {
    final u = 1 - t;
    return r.start * (u * u * u) +
        r.control1 * (3 * u * u * t) +
        r.control2 * (3 * u * t * t) +
        r.end * (t * t * t);
  }

  void _commitPen(_PenGesture g) {
    final ctrl = widget.controller;
    final overlay = _stylusOverlayNotifier.value;
    final rects = _latestLayout.nodeRects;
    switch (g.action) {
      case _PenAction.write:
        final world = g.path.map(_inkWorld).toList();
        if ((g.tool == InkToolKind.pen || g.tool == InkToolKind.ballpoint) &&
            g.controller!.scribbleEraseEnabled &&
            MindInkStroke.isScribbleEraseGesture(world)) {
          for (var i = 1; i < g.path.length; i++) {
            _collectInkHits(g, g.path[i - 1], g.path[i], scribble: true);
          }
          if (g.erased.isNotEmpty) {
            ctrl.removeInkStrokesByIds(g.erased.toList());
            return;
          }
        }
        final now = DateTime.now().toUtc();
        ctrl.addInkStroke(
          MindInkStroke(
            id: 'ink_${now.microsecondsSinceEpoch}_${_inkSeq++}',
            createdAt: now,
            scope: g.scope,
            anchorNodeId: g.source,
            tool: g.tool,
            colorHex: g.hex,
            strokeWidth: g.width,
            opacity: g.opacity,
            points: MindInkStroke.simplifyRdp(
              g.points,
              epsilon: 1.2 / _scale.clamp(0.4, 3.0),
            ),
          ),
        );
      case _PenAction.erase:
        if (g.erased.isNotEmpty) ctrl.removeInkStrokesByIds(g.erased);
      case _PenAction.lasso:
        final hits = overlay.lassoPoints == null
            ? <String>{}
            : MindInkStroke.hitTestLassoNodes(
                g.path.map(_inkWorld).toList(),
                rects,
              );
        ctrl.setSelectedNodes(hits, primaryId: hits.firstOrNull);
      case _PenAction.branch:
        if (overlay.branchPull != null) {
          ctrl.addChildNode(g.source!);
        } else if ((g.path.last - g.start).distance < 10) {
          ctrl.selectNode(g.source!);
        }
      case _PenAction.relationship:
        final pull = overlay.relationshipPull;
        final target = pull?.hoverTargetNodeId;
        if (target == null || rects[g.source] == null || rects[target] == null) {
          return;
        }
        ctrl.addRelationship(
          g.source!,
          target,
          sourceAnchor: MindRelationship.normalizeAnchorOnRect(
            rects[g.source]!,
            _inkWorld(pull!.startViewport),
          ),
          targetAnchor: MindRelationship.normalizeAnchorOnRect(
            rects[target]!,
            _inkWorld(pull.endViewport),
          ),
        );
    }
  }

  void _cancelPen({bool defer = false}) {
    final g = _gesture;
    _gesture = null;
    _stylusOverlayNotifier.value = ActiveStylusOverlay.empty;
    if (g == null || (!g.ink && g.action != _PenAction.erase)) return;
    if (defer) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_gesture == null) g.controller?.setActivelyDrawing(false);
      });
    } else {
      g.controller?.setActivelyDrawing(false);
    }
  }

  void _endPen(PointerEvent event) {
    if (event.pointer == _activeStylusPointerId) {
      _activeStylusPointerId = null;
      _lastStylusUpAt = DateTime.now();
    }
    final g = _gesture;
    if (g == null || event.pointer != g.pointer) return;
    try {
      if (event is PointerUpEvent) {
        _samplePen(g, event);
        _commitPen(g);
      }
    } finally {
      _cancelPen();
    }
  }

  Widget? _relationshipCandidate(ActiveStylusOverlay overlay, Color accent) {
    final target = overlay.relationshipPull?.hoverTargetNodeId;
    final rect = _latestLayout.nodeRects[target];
    if (rect == null) return null;
    return Stack(
      children: [
        Positioned.fromRect(
          rect: Rect.fromPoints(
            _panOffset + rect.topLeft * _scale,
            _panOffset + rect.bottomRight * _scale,
          ).inflate(4),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.08),
              border: Border.all(color: accent, width: 2),
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        ),
      ],
    );
  }

  void _syncPinchStart() {
    if (_activeTouchPointers.length < 2) return;
    final pts = _activeTouchPointers.values.take(2).toList();
    final dist = (pts[0] - pts[1]).distance;
    _pinchStartDistance = dist < 8.0 ? 8.0 : dist;
    _pinchStartScale = _scale;
    _pinchLastFocal = (pts[0] + pts[1]) * 0.5;
    _isMultiTouchActive = true;
    _suppressTouchAfterPinch = true;
    _isBlankTouchPanning = false;
    _blankTouchLastLocal = null;
    _endMarquee();
    _cancelNodeResize();
    if (_draggingNodeId != null) {
      _handleNodeDragCancel();
    }
  }

  void _updateMultiTouchPinch() {
    if (!_isMultiTouchActive || _activeTouchPointers.length < 2) return;
    final pts = _activeTouchPointers.values.take(2).toList();
    final newFocal = (pts[0] + pts[1]) * 0.5;
    final dist = (pts[0] - pts[1]).distance;
    final prevFocal = _pinchLastFocal ?? newFocal;
    final startDist = _pinchStartDistance ?? math.max(8.0, dist);
    final safeDist = dist < 8.0 ? 8.0 : dist;

    final nextScale =
        (_pinchStartScale * (safeDist / startDist)).clamp(_minScale, _maxScale);
    final worldAtPrevFocal = (prevFocal - _panOffset) / _scale;
    final nextPan = newFocal - worldAtPrevFocal * nextScale;

    _pinchLastFocal = newFocal;
    _camera.setTransform(nextPan, nextScale);
    widget.viewportController._updateScale(nextScale);
  }

  void _handleTouchPointerUpOrCancel(int pointer) {
    if (!_activeTouchPointers.containsKey(pointer)) return;
    _activeTouchPointers.remove(pointer);
    if (_activeTouchPointers.length >= 2) {
      _syncPinchStart();
    } else {
      _pinchStartDistance = null;
      _pinchLastFocal = null;
      _isMultiTouchActive = false;
      if (_activeTouchPointers.isEmpty) {
        _suppressTouchAfterPinch = false;
      }
    }
  }

  // 左键空白画布框选状态（独立 ValueNotifier 驱动选框重绘，拖动期间零重建节点树）
  Offset? _marqueeStartLocal;
  Set<String> _marqueeBaseSelection = const <String>{};
  int _marqueeMode = 0; // 0=替换, 1=Shift加选, 2=Ctrl反选切换
  final ValueNotifier<Rect?> _marqueeViewportRect = ValueNotifier<Rect?>(null);

  // 空白画布双击新建自由主题 + 右键菜单状态（零延迟单击检测）
  static const Duration _blankDoubleTapThreshold = Duration(milliseconds: 360);
  DateTime? _lastBlankTapAt;
  Offset? _lastBlankTapLocal;
  final AetherOverlayController _blankMenuController = AetherOverlayController();
  final AetherOverlayController _nodeMenuController = AetherOverlayController();
  String? _contextMenuNodeId;
  List<AetherMenuEntry> _nodeMenuItems = const <AetherMenuEntry>[];
  bool _blankMenuOpen = false;
  bool _nodeMenuOpen = false;
  bool _reportedContextMenuOpen = false;
  bool _switchingNodeMenu = false;
  Offset? _blankSecondaryDownGlobal;
  Offset? _blankMenuRelativeToRoot;

  // 节点拖拽状态（支持单节点与多选批量拖拽，拖动更新全程由 ValueNotifier 驱动，零整树重建与零重排）
  String? _draggingNodeId;
  List<String> _draggingNodeIds = const <String>[];
  Set<String> _draggingExcludedDropIds = const <String>{};
  final ValueNotifier<_AutoDragOverlayState?> _autoDragOverlay =
      ValueNotifier<_AutoDragOverlayState?>(null);
  Offset? _lastFreeGlobalPos;
  Set<String> _freeDragSubtreeIds = const <String>{};
  final ValueNotifier<Offset> _freeDragLiveWorldDelta =
      ValueNotifier<Offset>(Offset.zero);
  Offset _freeDragAccumulatedWorldDelta = Offset.zero;
  bool _freeDragActivated = false;

  // 自由节点「连接到上一级」交互模式状态（连线预览纯 ValueNotifier 驱动，60fps 零节点重建）
  List<String> _connectingNodeIds = const <String>[];
  bool _isConnectDragging = false;
  final ValueNotifier<Offset?> _connectPointerLocal =
      ValueNotifier<Offset?>(null);
  final ValueNotifier<String?> _connectHoverTargetId =
      ValueNotifier<String?>(null);

  bool get _isConnectingToParent => _connectingNodeIds.isNotEmpty;

  // 8 方向边框/角落无闪烁虚线框缩放状态（拖动全程仅更新 ValueNotifier 驱动纯 GPU 虚线预览，零重排零重载）
  String? _resizingNodeId;
  _ResizeHandleKind? _resizeHandle;
  Offset? _resizeStartLocal;
  Rect? _resizeStartWorldRect;
  final ValueNotifier<Rect?> _resizePreviewWorldRect =
      ValueNotifier<Rect?>(null);
  final ValueNotifier<String?> _resizePreviewLabel =
      ValueNotifier<String?>(null);

  // 桌面外部文件/图片原生拖入状态（纯 ValueNotifier 驱动，悬停拖动零重建）
  final ValueNotifier<bool> _isExternalFileDragging = ValueNotifier<bool>(false);
  final ValueNotifier<Offset?> _externalDropLocal =
      ValueNotifier<Offset?>(null);
  final ValueNotifier<String?> _externalDropHoverNodeId =
      ValueNotifier<String?>(null);

  // M3：跨分支联系线拾取模式 & 弧度/起止端点实时拖拽状态
  String? _relationshipSourceId;
  bool get _isAddingRelationship => _relationshipSourceId != null;
  final ValueNotifier<String?> _hoveredRelId = ValueNotifier<String?>(null);
  String? _draggingRelId;
  String? _draggingRelPart; // 'control' | 'start' | 'end'
  Offset? _draggingRelBaseOffset;
  Offset? _draggingRelLiveOffset;
  Offset? _draggingRelStartGlobal;
  String? _draggingRelSourceNodeId;
  Offset? _draggingRelSourceAnchor;
  Offset? _draggingRelFreeStartWorld;
  String? _draggingRelTargetNodeId;
  Offset? _draggingRelTargetAnchor;
  Offset? _draggingRelFreeEndWorld;
  String? _draggingRelCandidateNodeId;

  // 连线直接选中状态（以子节点 ID 唯一标识父子分支连线）
  String? _selectedEdgeChildId;

  void _syncContextMenuOpenState() {
    if (_switchingNodeMenu) return;
    final isOpen = _blankMenuOpen || _nodeMenuOpen;
    if (_reportedContextMenuOpen == isOpen) return;
    _reportedContextMenuOpen = isOpen;
    widget.onContextMenuOpenChanged?.call(isOpen);
  }

  void _handleBlankMenuChanged(bool open) {
    _blankMenuOpen = open;
    if (open && _nodeMenuController.isOpen) {
      _switchingNodeMenu = true;
      _nodeMenuController.close();
      _switchingNodeMenu = false;
    }
    _syncContextMenuOpenState();
  }

  void _handleNodeMenuChanged(bool open) {
    _nodeMenuOpen = open;
    if (!open) {
      _contextMenuNodeId = null;
    } else if (_blankMenuController.isOpen) {
      _switchingNodeMenu = true;
      _blankMenuController.close();
      _switchingNodeMenu = false;
    }
    _syncContextMenuOpenState();
  }

  void _openNodeContextMenu(String nodeId, Offset globalPosition) {
    final project = widget.controller.activeProject;
    if (project == null || !project.nodes.containsKey(nodeId)) return;
    final items = _buildNodeContextMenuItems(project, nodeId);
    setState(() {
      _contextMenuNodeId = nodeId;
      _nodeMenuItems = items;
    });
    if (_blankMenuController.isOpen) {
      _switchingNodeMenu = true;
      _blankMenuController.close();
      _switchingNodeMenu = false;
    }
    if (_nodeMenuController.isOpen) {
      _switchingNodeMenu = true;
      _nodeMenuController.close();
      _switchingNodeMenu = false;
    }
    _nodeMenuController.openAt(globalPosition);
  }

  void _resetTransientInteractionState({bool fromBuild = false}) {
    _activeStylusPointerId = null;
    _cancelPen(defer: fromBuild);
    final hadSelectedEdge = _selectedEdgeChildId != null;
    final hadHoverRel = _hoveredRelId.value != null;
    final hadConnecting = _connectingNodeIds.isNotEmpty ||
        _connectPointerLocal.value != null ||
        _connectHoverTargetId.value != null;
    final hadResizePreview = _resizePreviewWorldRect.value != null ||
        _resizePreviewLabel.value != null;

    _selectedEdgeChildId = null;
    _relationshipSourceId = null;
    _connectingNodeIds = const <String>[];
    _isConnectDragging = false;
    _clearRelDragState();
    _draggingNodeId = null;
    _draggingNodeIds = const <String>[];
    _draggingExcludedDropIds = const <String>{};
    _lastFreeGlobalPos = null;
    _freeDragSubtreeIds = const <String>{};
    _freeDragAccumulatedWorldDelta = Offset.zero;
    _freeDragActivated = false;
    final hadAutoDrag = _autoDragOverlay.value != null;
    final hadFreeDragDelta = _freeDragLiveWorldDelta.value != Offset.zero;
    _resizingNodeId = null;
    _resizeHandle = null;
    _resizeStartLocal = null;
    _resizeStartWorldRect = null;
    _contextMenuNodeId = null;
    _nodeMenuItems = const <AetherMenuEntry>[];

    void syncSideEffects() {
      if (hadAutoDrag) {
        _autoDragOverlay.value = null;
      }
      if (hadFreeDragDelta) {
        _freeDragLiveWorldDelta.value = Offset.zero;
      }
      if (hadSelectedEdge) {
        widget.viewportController._updateSelectedEdgeChildId(
          _selectedEdgeChildId,
        );
      }
      if (hadConnecting) {
        _connectPointerLocal.value = null;
        _connectHoverTargetId.value = null;
      }
      if (hadResizePreview) {
        _resizePreviewWorldRect.value = null;
        _resizePreviewLabel.value = null;
      }
      if (hadHoverRel) {
        _hoveredRelId.value = null;
      }
      if (_nodeMenuController.isOpen) {
        _nodeMenuController.close();
      }
      if (_blankMenuController.isOpen) {
        _blankMenuController.close();
      }
    }

    if (fromBuild) {
      if (hadSelectedEdge ||
          hadConnecting ||
          hadResizePreview ||
          hadHoverRel ||
          _nodeMenuController.isOpen ||
          _blankMenuController.isOpen) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          syncSideEffects();
        });
      }
    } else {
      syncSideEffects();
    }
  }

  void _setSelectedEdgeChildId(String? nextId) {
    if (_selectedEdgeChildId == nextId) return;
    setState(() => _selectedEdgeChildId = nextId);
    widget.viewportController._updateSelectedEdgeChildId(nextId);
  }

  bool _clearEdgeSelection() {
    if (_selectedEdgeChildId == null) return false;
    _setSelectedEdgeChildId(null);
    return true;
  }

  bool _detachSelectedEdge() {
    final cid = _selectedEdgeChildId;
    if (cid == null) return false;
    _setSelectedEdgeChildId(null);
    return _detachFromParent(cid);
  }

  void _handleCameraMoved() {
    widget.viewportController._notifyCameraMoved();
  }

  Rect? _getNodeGlobalRect(String nodeId) {
    final renderObj = _stackKey.currentContext?.findRenderObject();
    if (renderObj is! RenderBox || !renderObj.hasSize) return null;
    final worldRect = _latestLayout.nodeRects[nodeId];
    if (worldRect == null) return null;
    final localTopLeft = Offset(
      worldRect.left * _scale + _panOffset.dx,
      worldRect.top * _scale + _panOffset.dy,
    );
    final localBottomRight = Offset(
      worldRect.right * _scale + _panOffset.dx,
      worldRect.bottom * _scale + _panOffset.dy,
    );
    final globalTopLeft = renderObj.localToGlobal(localTopLeft);
    final globalBottomRight = renderObj.localToGlobal(localBottomRight);
    return Rect.fromPoints(globalTopLeft, globalBottomRight);
  }

  Rect? _getQuickBarGlobalRect() {
    final renderObj = _quickBarKey.currentContext?.findRenderObject();
    if (renderObj is! RenderBox || !renderObj.hasSize) return null;
    final topLeft = renderObj.localToGlobal(Offset.zero);
    final bottomRight = renderObj.localToGlobal(
      renderObj.size.bottomRight(Offset.zero),
    );
    return Rect.fromPoints(topLeft, bottomRight);
  }

  @override
  void initState() {
    super.initState();
    _camera.addListener(_handleCameraMoved);
    widget.viewportController._attach(
      onFitToScreen: _fitToScreen,
      onResetZoom: _resetZoom,
      onZoomIn: () => _zoomAtViewportCenter(1.18),
      onZoomOut: () => _zoomAtViewportCenter(1 / 1.18),
      onCenterOnNode: _centerOnNode,
      onNavigateDirection: _navigateDirection,
      onViewportCenterRelativeToRoot: _viewportCenterRelativeToRoot,
      onStartConnectToParent: _startConnectToParent,
      onCancelConnectToParent: _cancelConnectToParent,
      isConnectingToParent: () => _isConnectingToParent,
      onDetachFromParent: _detachFromParent,
      onSimulateExternalDrop: _dispatchExternalFileDrop,
      onStartAddRelationship: _startAddRelationship,
      onCancelAddRelationship: _cancelAddRelationship,
      isAddingRelationship: () => _isAddingRelationship,
      onClearEdgeSelection: _clearEdgeSelection,
      onDetachSelectedEdge: _detachSelectedEdge,
      onCaptureScenePng: _captureScenePngBytes,
      onGetNodeGlobalRect: _getNodeGlobalRect,
      onGetQuickBarGlobalRect: _getQuickBarGlobalRect,
    );
  }

  @override
  void didUpdateWidget(covariant MindMapCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.stylusController != oldWidget.stylusController) {
      _cancelPen(defer: true);
    }
    if (oldWidget.viewportController != widget.viewportController) {
      oldWidget.viewportController._detach();
      widget.viewportController._attach(
        onFitToScreen: _fitToScreen,
        onResetZoom: _resetZoom,
        onZoomIn: () => _zoomAtViewportCenter(1.18),
        onZoomOut: () => _zoomAtViewportCenter(1 / 1.18),
        onCenterOnNode: _centerOnNode,
        onNavigateDirection: _navigateDirection,
        onViewportCenterRelativeToRoot: _viewportCenterRelativeToRoot,
        onStartConnectToParent: _startConnectToParent,
        onCancelConnectToParent: _cancelConnectToParent,
        isConnectingToParent: () => _isConnectingToParent,
        onDetachFromParent: _detachFromParent,
        onSimulateExternalDrop: _dispatchExternalFileDrop,
        onStartAddRelationship: _startAddRelationship,
        onCancelAddRelationship: _cancelAddRelationship,
        isAddingRelationship: () => _isAddingRelationship,
        onClearEdgeSelection: _clearEdgeSelection,
        onDetachSelectedEdge: _detachSelectedEdge,
        onCaptureScenePng: _captureScenePngBytes,
        onGetNodeGlobalRect: _getNodeGlobalRect,
        onGetQuickBarGlobalRect: _getQuickBarGlobalRect,
      );
    }
  }

  @override
  void dispose() {
    if (_reportedContextMenuOpen) {
      _reportedContextMenuOpen = false;
      widget.onContextMenuOpenChanged?.call(false);
    }
    _contextMenuNodeId = null;
    _nodeMenuItems = const <AetherMenuEntry>[];
    _camera.removeListener(_handleCameraMoved);
    widget.viewportController._detach();
    _cancelPen(defer: true);
    _stylusOverlayNotifier.dispose();
    _camera.dispose();
    _isCanvasPanning.dispose();
    _marqueeViewportRect.dispose();
    _connectPointerLocal.dispose();
    _connectHoverTargetId.dispose();
    _resizePreviewWorldRect.dispose();
    _resizePreviewLabel.dispose();
    _hoveredRelId.dispose();
    _isExternalFileDragging.dispose();
    _externalDropLocal.dispose();
    _externalDropHoverNodeId.dispose();
    _autoDragOverlay.dispose();
    _freeDragLiveWorldDelta.dispose();
    super.dispose();
  }

  String? _hitTestAnyNode(Offset localPos) {
    final worldPos = (localPos - _panOffset) / _scale;
    for (final entry in _latestLayout.nodeRects.entries) {
      if (entry.value.inflate(10).contains(worldPos)) {
        return entry.key;
      }
    }
    return null;
  }

  void _dispatchExternalFileDrop(List<String> paths, Offset localPos) {
    final cleaned = paths.where((p) => p.trim().isNotEmpty).toList();
    if (cleaned.isEmpty) return;
    final hitNodeId = _hitTestAnyNode(localPos);
    final floatingPos =
        hitNodeId == null ? _viewportToRelativeToRoot(localPos) : null;
    widget.onExternalFilesDropped?.call(cleaned, hitNodeId, floatingPos);
  }

  Future<Uint8List?> _captureScenePngBytes({double pixelRatio = 2.0}) async {
    final renderObj = _worldSceneBoundaryKey.currentContext?.findRenderObject();
    if (renderObj is! RenderRepaintBoundary) return null;
    final size = renderObj.size;
    if (size.isEmpty) return null;

    // 限制最大导出单边像素不超过 6000，防止超大导图爆显存
    final maxDim = math.max(size.width, size.height);
    final safeRatio = math.min(pixelRatio, 6000.0 / math.max(1.0, maxDim)).clamp(0.75, 3.0);

    final fgImage = await renderObj.toImage(pixelRatio: safeRatio);
    try {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final w = fgImage.width.toDouble();
      final h = fgImage.height.toDouble();
      canvas.drawRect(
        Rect.fromLTWH(0, 0, w, h),
        Paint()..color = _lastCanvasBg,
      );
      canvas.drawImage(fgImage, Offset.zero, Paint());
      final picture = recorder.endRecording();
      final ui.Image composed;
      try {
        composed = await picture.toImage(
          fgImage.width,
          fgImage.height,
        );
      } finally {
        picture.dispose();
      }
      try {
        final byteData =
            await composed.toByteData(format: ui.ImageByteFormat.png);
        return byteData?.buffer.asUint8List();
      } finally {
        composed.dispose();
      }
    } finally {
      fgImage.dispose();
    }
  }

  bool _startAddRelationship(String sourceNodeId) {
    final project = widget.controller.activeProject;
    if (project == null || !project.nodes.containsKey(sourceNodeId)) {
      return false;
    }
    if (widget.controller.isEditing) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    _connectingNodeIds = const <String>[];
    _isConnectDragging = false;
    _connectPointerLocal.value = null;
    _connectHoverTargetId.value = null;
    setState(() => _relationshipSourceId = sourceNodeId);
    return true;
  }

  bool _cancelAddRelationship() {
    if (_relationshipSourceId == null) return false;
    _connectPointerLocal.value = null;
    _connectHoverTargetId.value = null;
    setState(() => _relationshipSourceId = null);
    return true;
  }

  bool _isValidRelationshipTarget(String candidateId) {
    final src = _relationshipSourceId;
    final project = widget.controller.activeProject;
    if (src == null || project == null) return false;
    return candidateId != src && project.nodes.containsKey(candidateId);
  }

  String? _hitTestRelationshipTarget(
    Offset localPos, {
    String? excludeNodeId,
  }) {
    final project = widget.controller.activeProject;
    if (project == null) return null;
    final worldPos = (localPos - _panOffset) / _scale;
    final excluded = excludeNodeId ?? _relationshipSourceId;
    if (excluded == null) return null;
    String? bestId;
    var bestDist = double.infinity;
    for (final entry in _latestLayout.nodeRects.entries) {
      if (entry.key == excluded || !project.nodes.containsKey(entry.key)) {
        continue;
      }
      if (!entry.value.inflate(18).contains(worldPos)) continue;
      final d = (entry.value.center - worldPos).distance;
      if (d < bestDist) {
        bestDist = d;
        bestId = entry.key;
      }
    }
    return bestId;
  }

  void _completeAddRelationship(
    String targetNodeId, {
    Offset? pointerLocal,
  }) {
    final src = _relationshipSourceId;
    if (src == null || !_isValidRelationshipTarget(targetNodeId)) return;
    final srcRect = _latestLayout.nodeRects[src];
    final dstRect = _latestLayout.nodeRects[targetNodeId];
    Offset? srcAnchor;
    Offset? dstAnchor;
    final effectiveLocal = pointerLocal ?? _connectPointerLocal.value;
    if (srcRect != null && dstRect != null && effectiveLocal != null) {
      final worldPos = (effectiveLocal - _panOffset) / _scale;
      dstAnchor = MindRelationship.normalizeAnchorOnRect(dstRect, worldPos);
      final dstPoint = MindRelationship.resolveAnchorPoint(dstRect, dstAnchor);
      srcAnchor = MindRelationship.normalizeAnchorOnRect(srcRect, dstPoint);
    }
    widget.controller.addRelationship(
      src,
      targetNodeId,
      sourceAnchor: srcAnchor,
      targetAnchor: dstAnchor,
    );
    _cancelAddRelationship();
  }

  void _clearRelDragState() {
    _draggingRelId = null;
    _draggingRelPart = null;
    _draggingRelBaseOffset = null;
    _draggingRelLiveOffset = null;
    _draggingRelStartGlobal = null;
    _draggingRelSourceNodeId = null;
    _draggingRelSourceAnchor = null;
    _draggingRelFreeStartWorld = null;
    _draggingRelTargetNodeId = null;
    _draggingRelTargetAnchor = null;
    _draggingRelFreeEndWorld = null;
    _draggingRelCandidateNodeId = null;
  }

  void _updateRelEndpointDrag({
    required MindRelationship rel,
    required bool isStart,
    required Offset globalPosition,
  }) {
    final box = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final localPos = box.globalToLocal(globalPosition);
    final worldPos = (localPos - _panOffset) / _scale;
    final fixedOtherId = isStart ? rel.targetNodeId : rel.sourceNodeId;
    final hitId = _hitTestRelationshipTarget(
      localPos,
      excludeNodeId: fixedOtherId,
    );
    setState(() {
      if (hitId != null && _latestLayout.nodeRects.containsKey(hitId)) {
        final hitRect = _latestLayout.nodeRects[hitId]!;
        final normAnchor =
            MindRelationship.normalizeAnchorOnRect(hitRect, worldPos);
        _draggingRelCandidateNodeId = hitId;
        if (isStart) {
          _draggingRelSourceNodeId = hitId;
          _draggingRelSourceAnchor = normAnchor;
          _draggingRelFreeStartWorld = null;
        } else {
          _draggingRelTargetNodeId = hitId;
          _draggingRelTargetAnchor = normAnchor;
          _draggingRelFreeEndWorld = null;
        }
      } else {
        _draggingRelCandidateNodeId = null;
        if (isStart) {
          _draggingRelFreeStartWorld = worldPos;
        } else {
          _draggingRelFreeEndWorld = worldPos;
        }
      }
    });
  }

  void _finishRelEndpointDrag({
    required MindRelationship rel,
    required bool isStart,
  }) {
    final relId = _draggingRelId;
    final nextSrcId = _draggingRelSourceNodeId;
    final nextSrcAnchor = _draggingRelSourceAnchor;
    final freeStart = _draggingRelFreeStartWorld;
    final nextDstId = _draggingRelTargetNodeId;
    final nextDstAnchor = _draggingRelTargetAnchor;
    final freeEnd = _draggingRelFreeEndWorld;
    setState(_clearRelDragState);
    if (relId != rel.id) return;

    if (isStart) {
      if (freeStart != null) {
        // 拖至空白处松手：保留原起点卡片，但将起点吸附到朝向松手方向的自定义外缘位置
        final origRect = _latestLayout.nodeRects[rel.sourceNodeId];
        if (origRect != null) {
          final fallbackAnchor =
              MindRelationship.normalizeAnchorOnRect(origRect, freeStart);
          widget.controller.updateRelationship(
            rel.id,
            sourceAnchor: fallbackAnchor,
          );
        }
        return;
      }
      if (nextSrcId != null && nextSrcAnchor != null) {
        widget.controller.updateRelationship(
          rel.id,
          sourceNodeId: nextSrcId,
          sourceAnchor: nextSrcAnchor,
        );
      }
    } else {
      if (freeEnd != null) {
        final origRect = _latestLayout.nodeRects[rel.targetNodeId];
        if (origRect != null) {
          final fallbackAnchor =
              MindRelationship.normalizeAnchorOnRect(origRect, freeEnd);
          widget.controller.updateRelationship(
            rel.id,
            targetAnchor: fallbackAnchor,
          );
        }
        return;
      }
      if (nextDstId != null && nextDstAnchor != null) {
        widget.controller.updateRelationship(
          rel.id,
          targetNodeId: nextDstId,
          targetAnchor: nextDstAnchor,
        );
      }
    }
  }

  Future<void> _showAnnotationEditDialog({
    required String dialogTitle,
    required String initialText,
    required String? initialColorHex,
    required void Function(String nextText, String? nextColorHex) onSave,
    required VoidCallback onDelete,
  }) async {
    await showAetherDialog<void>(
      context: context,
      width: 360,
      adaptToBottomSheet: true,
      header: Text(dialogTitle),
      builder: (_) => _AnnotationEditDialogBody(
        initialText: initialText,
        initialColorHex: initialColorHex,
        onSave: onSave,
        onDelete: onDelete,
      ),
    );
  }

  void _beginNodeResize(
    String nodeId,
    _ResizeHandleKind handle,
    Offset globalPos,
  ) {
    if (_isMultiTouchActive ||
        _suppressTouchAfterPinch ||
        _activeTouchPointers.length >= 2) {
      return;
    }
    final project = widget.controller.activeProject;
    final node = project?.nodes[nodeId];
    final fullRect = _latestLayout.nodeRects[nodeId];
    if (node == null || fullRect == null) return;

    final capsuleReserve =
        node.harness != null ? TreeLayoutEngine.harnessCapsuleReserve : 0.0;
    final cardRect = Rect.fromLTRB(
      fullRect.left,
      fullRect.top,
      fullRect.right,
      fullRect.bottom - capsuleReserve,
    );
    _resizingNodeId = nodeId;
    _resizeHandle = handle;
    _resizeStartLocal = _globalToViewport(globalPos);
    _resizeStartWorldRect = cardRect;
    _resizePreviewWorldRect.value = cardRect;
    _resizePreviewLabel.value = _formatResizeLabel(node, cardRect);
  }

  String _formatResizeLabel(MindNode node, Rect rect) {
    final isProportionalMedia = !node.isContentCollapsed &&
        (node.kind == NodeKind.image ||
            (node.kind == NodeKind.file &&
                (node.payload?.fileDisplayMode ??
                        FileNodeDisplayMode.badgeCard) ==
                    FileNodeDisplayMode.inlinePreview));
    if (isProportionalMedia) {
      return '${rect.width.round()} × ${rect.height.round()} px';
    }
    return '宽度 ${rect.width.round()} px';
  }

  void _updateNodeResize(Offset globalPos) {
    if (_isMultiTouchActive || _activeTouchPointers.length >= 2) {
      _cancelNodeResize();
      return;
    }
    final nodeId = _resizingNodeId;
    final handle = _resizeHandle;
    final startLocal = _resizeStartLocal;
    final startRect = _resizeStartWorldRect;
    final node = nodeId == null
        ? null
        : widget.controller.activeProject?.nodes[nodeId];
    if (node == null ||
        handle == null ||
        startLocal == null ||
        startRect == null) {
      return;
    }

    final currentLocal = _globalToViewport(globalPos);
    final worldDelta = (currentLocal - startLocal) / _scale;

    final isImage = node.kind == NodeKind.image && !node.isContentCollapsed;
    final isFilePreview = node.kind == NodeKind.file &&
        !node.isContentCollapsed &&
        (node.payload?.fileDisplayMode ?? FileNodeDisplayMode.badgeCard) ==
            FileNodeDisplayMode.inlinePreview;
    final isProportional = isImage || isFilePreview;

    final (double minW, double maxW) = switch (node.kind) {
      NodeKind.image => (140.0, 880.0),
      NodeKind.file => (180.0, 720.0),
      NodeKind.code => (208.0, 680.0),
      NodeKind.topic => (116.0, 760.0),
      _ => (176.0, 640.0),
    };

    double nextW = startRect.width;
    double nextH = startRect.height;

    final affectsLeft = handle == _ResizeHandleKind.left ||
        handle == _ResizeHandleKind.topLeft ||
        handle == _ResizeHandleKind.bottomLeft;
    final affectsRight = handle == _ResizeHandleKind.right ||
        handle == _ResizeHandleKind.topRight ||
        handle == _ResizeHandleKind.bottomRight;
    final affectsTop = handle == _ResizeHandleKind.top ||
        handle == _ResizeHandleKind.topLeft ||
        handle == _ResizeHandleKind.topRight;
    final affectsBottom = handle == _ResizeHandleKind.bottom ||
        handle == _ResizeHandleKind.bottomLeft ||
        handle == _ResizeHandleKind.bottomRight;

    if (isProportional) {
      final chromeH = isImage ? 50.0 : 84.0;
      final minMediaH = isImage ? 80.0 : 140.0;
      final maxMediaH = isImage ? 620.0 : 520.0;
      final aspect = isImage
          ? (node.payload?.effectiveImageAspectRatio ?? 1.6)
          : (node.payload?.previewAspectRatio ?? 1.33).clamp(0.55, 2.2);

      final widthFromX = affectsLeft
          ? startRect.width - worldDelta.dx
          : (affectsRight ? startRect.width + worldDelta.dx : startRect.width);
      final rawHFromY = affectsTop
          ? startRect.height - worldDelta.dy
          : (affectsBottom
              ? startRect.height + worldDelta.dy
              : startRect.height);
      final widthFromY =
          ((rawHFromY - chromeH).clamp(minMediaH, maxMediaH) * aspect) + 20.0;

      if ((affectsTop || affectsBottom) && !(affectsLeft || affectsRight)) {
        nextW = widthFromY.clamp(minW, maxW);
      } else if ((affectsLeft || affectsRight) &&
          !(affectsTop || affectsBottom)) {
        nextW = widthFromX.clamp(minW, maxW);
      } else {
        // 四角同时拖动：取相对原尺寸变化幅度更大的轴作为主驱动，手感贴合鼠标/手指
        final ratioX = (widthFromX - startRect.width).abs() /
            math.max(1.0, startRect.width);
        final ratioY = (widthFromY - startRect.width).abs() /
            math.max(1.0, startRect.width);
        nextW = (ratioY > ratioX ? widthFromY : widthFromX).clamp(minW, maxW);
      }
      final mediaH = ((nextW - 20.0) / aspect).clamp(minMediaH, maxMediaH);
      nextH = chromeH + mediaH;
    } else {
      if (affectsLeft) {
        nextW = (startRect.width - worldDelta.dx).clamp(minW, maxW);
      } else if (affectsRight) {
        nextW = (startRect.width + worldDelta.dx).clamp(minW, maxW);
      }
    }

    final left = affectsLeft
        ? startRect.right - nextW
        : (affectsRight
            ? startRect.left
            : startRect.center.dx - nextW / 2);
    final top = affectsTop ? startRect.bottom - nextH : startRect.top;
    final previewRect = Rect.fromLTWH(left, top, nextW, nextH);
    _resizePreviewWorldRect.value = previewRect;
    _resizePreviewLabel.value = _formatResizeLabel(node, previewRect);
  }

  void _endNodeResize() {
    final nodeId = _resizingNodeId;
    final startRect = _resizeStartWorldRect;
    final finalRect = _resizePreviewWorldRect.value;
    _resizingNodeId = null;
    _resizeHandle = null;
    _resizeStartLocal = null;
    _resizeStartWorldRect = null;
    _resizePreviewWorldRect.value = null;
    _resizePreviewLabel.value = null;

    if (nodeId == null || startRect == null || finalRect == null) return;
    if ((finalRect.width - startRect.width).abs() < 1.5 &&
        (finalRect.height - startRect.height).abs() < 1.5) {
      return;
    }

    final node = widget.controller.activeProject?.nodes[nodeId];
    Offset? nextFreePos;
    if (node != null && node.isFreePositioned && node.freePosition != null) {
      final shift = finalRect.topLeft - startRect.topLeft;
      if (shift.distance > 0.5) {
        nextFreePos = node.freePosition! + shift;
      }
    }
    widget.controller.resizeNodeWidth(
      nodeId,
      finalRect.width,
      updatedFreePosition: nextFreePos,
    );
  }

  void _cancelNodeResize() {
    _resizingNodeId = null;
    _resizeHandle = null;
    _resizeStartLocal = null;
    _resizeStartWorldRect = null;
    _resizePreviewWorldRect.value = null;
    _resizePreviewLabel.value = null;
  }

  bool _isValidConnectTarget(String candidateId) {
    final project = widget.controller.activeProject;
    if (project == null || _connectingNodeIds.isEmpty) return false;
    if (!project.nodes.containsKey(candidateId)) return false;
    if (_connectingNodeIds.contains(candidateId)) return false;
    for (final srcId in _connectingNodeIds) {
      if (widget.controller.isDescendant(srcId, candidateId)) return false;
    }
    return true;
  }

  String? _hitTestConnectTarget(Offset localPos) {
    if (_connectingNodeIds.isEmpty) return null;
    final worldPos = (localPos - _panOffset) / _scale;
    for (final entry in _latestLayout.nodeRects.entries) {
      if (!_isValidConnectTarget(entry.key)) continue;
      if (entry.value.inflate(12).contains(worldPos)) {
        return entry.key;
      }
    }
    return null;
  }

  bool _startConnectToParent(
    String nodeId, {
    bool fromDrag = false,
    Offset? initialLocal,
  }) {
    final project = widget.controller.activeProject;
    if (project == null) return false;
    final anchorNode = project.nodes[nodeId];
    if (anchorNode == null || anchorNode.isRoot) return false;

    if (widget.controller.isEditing) {
      FocusManager.instance.primaryFocus?.unfocus();
    }

    final List<String> targets;
    if (widget.controller.selectedCount > 1 &&
        widget.controller.isNodeSelected(nodeId)) {
      final selectedFloating = widget.controller
          .topLevelSelectedNodeIds(excludeRoot: true)
          .where((id) => project.nodes[id]?.isFloating ?? false)
          .toList();
      targets = selectedFloating.isNotEmpty ? selectedFloating : <String>[nodeId];
    } else {
      targets = <String>[nodeId];
    }

    _connectPointerLocal.value = initialLocal;
    setState(() {
      _connectingNodeIds = targets;
      _isConnectDragging = fromDrag;
    });
    _connectHoverTargetId.value =
        initialLocal == null ? null : _hitTestConnectTarget(initialLocal);
    return true;
  }

  bool _cancelConnectToParent() {
    if (_connectingNodeIds.isEmpty) return false;
    _connectPointerLocal.value = null;
    _connectHoverTargetId.value = null;
    setState(() {
      _connectingNodeIds = const <String>[];
      _isConnectDragging = false;
    });
    return true;
  }

  bool _completeConnectToParentFor(
    List<String> sourceIds,
    String targetParentId,
  ) {
    final project = widget.controller.activeProject;
    if (project == null || sourceIds.isEmpty) return false;
    final targetNode = project.nodes[targetParentId];
    if (targetNode == null) return false;

    Map<String, Offset>? preserved;
    if (project.layoutMode == LayoutMode.free) {
      final targetRect = _latestLayout.nodeRects[targetParentId];
      if (targetRect != null) {
        preserved = <String, Offset>{};
        for (final id in sourceIds) {
          final r = _latestLayout.nodeRects[id];
          if (r != null) {
            preserved[id] = r.topLeft - targetRect.topLeft;
          }
        }
      }
    }

    final ok = widget.controller.attachFloatingNodesToParent(
      sourceIds,
      targetParentId,
      preservedRelativePositions: preserved,
    );
    _cancelConnectToParent();
    if (ok) {
      final cleanTitle = targetNode.title.replaceAll('\n', ' ').trim();
      widget.onNodesConnected?.call(
        sourceIds.length,
        cleanTitle.isEmpty ? '目标节点' : cleanTitle,
      );
    }
    return ok;
  }

  bool _completeConnectToParent(String targetParentId) {
    if (_connectingNodeIds.isEmpty || !_isValidConnectTarget(targetParentId)) {
      return false;
    }
    return _completeConnectToParentFor(
      List<String>.from(_connectingNodeIds),
      targetParentId,
    );
  }

  bool _detachFromParent(String nodeId) {
    final ctrl = widget.controller;
    final project = ctrl.activeProject;
    if (project == null) return false;
    final targets = (ctrl.selectedCount > 1 && ctrl.isNodeSelected(nodeId))
        ? ctrl
            .topLevelSelectedNodeIds(excludeRoot: true)
            .where((id) => !(project.nodes[id]?.isFloating ?? true))
            .toList()
        : <String>[nodeId];
    if (targets.isEmpty) return false;

    final rootTopLeft =
        _latestLayout.nodeRects[project.rootNodeId]?.topLeft ?? Offset.zero;
    final relPositions = <String, Offset>{};
    for (final id in targets) {
      final rect = _latestLayout.nodeRects[id];
      if (rect != null) {
        relPositions[id] = rect.topLeft - rootTopLeft;
      }
    }

    final ok = ctrl.detachNodesToFloating(
      targets,
      relativeToRootPositions: relPositions,
    );
    if (ok) {
      widget.onNodesDetached?.call(targets.length);
    }
    return ok;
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

  void _fitToScreenSilent(LayoutResult layout) {
    if (_viewportSize.isEmpty || layout.nodeRects.isEmpty) return;
    final bounds = layout.bounds.inflate(64);
    if (bounds.width <= 0 || bounds.height <= 0) return;

    final scaleX = _viewportSize.width / bounds.width;
    final scaleY = _viewportSize.height / bounds.height;
    final targetScale = math.min(scaleX, scaleY).clamp(_minScale, 1.15);

    final viewportCenter =
        Offset(_viewportSize.width / 2, _viewportSize.height / 2);
    final nextPan = viewportCenter - bounds.center * targetScale;
    _camera.setTransformSilent(nextPan, targetScale);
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

  Offset _viewportToRelativeToRoot(Offset localPos) {
    final project = widget.controller.activeProject;
    final worldPos = (localPos - _panOffset) / _scale;
    final rootTopLeft = project == null
        ? Offset.zero
        : (_latestLayout.nodeRects[project.rootNodeId]?.topLeft ?? Offset.zero);
    return worldPos - rootTopLeft - const Offset(60, 20);
  }

  Offset _viewportCenterRelativeToRoot() {
    final center = _viewportSize.isEmpty
        ? Offset.zero
        : Offset(_viewportSize.width / 2, _viewportSize.height / 2);
    return _viewportToRelativeToRoot(center);
  }

  void _ensureNodeVisible(
    String nodeId, {
    double? topPadding,
    double? bottomPadding,
    double? horizontalPadding,
  }) {
    if (_viewportSize.isEmpty) return;
    final rect = _latestLayout.nodeRects[nodeId];
    if (rect == null) return;
    final padX = horizontalPadding ?? math.min(56.0, _viewportSize.width * 0.12);
    final maxVertPad = math.max(12.0, _viewportSize.height * 0.35);
    final padTop = (topPadding ?? math.max(56.0, widget.topSafeClearance))
        .clamp(12.0, maxVertPad)
        .toDouble();
    final padBottom =
        (bottomPadding ?? math.max(56.0, widget.bottomSafeClearance))
            .clamp(12.0, maxVertPad)
            .toDouble();
    final vpLeft = rect.left * _scale + _panOffset.dx;
    final vpRight = rect.right * _scale + _panOffset.dx;
    final vpTop = rect.top * _scale + _panOffset.dy;
    final vpBottom = rect.bottom * _scale + _panOffset.dy;

    var dx = 0.0;
    var dy = 0.0;
    final availW = _viewportSize.width - padX * 2;
    if (vpRight - vpLeft > availW) {
      dx = padX - vpLeft;
    } else if (vpLeft < padX) {
      dx = padX - vpLeft;
    } else if (vpRight > _viewportSize.width - padX) {
      dx = (_viewportSize.width - padX) - vpRight;
    }

    final availH = _viewportSize.height - padTop - padBottom;
    if (vpBottom - vpTop > availH) {
      dy = padTop - vpTop;
    } else if (vpTop < padTop) {
      dy = padTop - vpTop;
    } else if (vpBottom > _viewportSize.height - padBottom) {
      dy = (_viewportSize.height - padBottom) - vpBottom;
    }
    if (dx != 0.0 || dy != 0.0) {
      _camera.panBy(Offset(dx, dy));
    }
  }

  bool _navigateDirection(LogicalKeyboardKey key) {
    final project = widget.controller.activeProject;
    if (project == null) return false;
    final rects = _latestLayout.nodeRects;
    if (rects.isEmpty) return false;

    final currentId = widget.controller.selectedNodeId;
    if (currentId == null || !project.nodes.containsKey(currentId)) {
      widget.controller.selectNode(project.rootNodeId);
      _ensureNodeVisible(project.rootNodeId);
      return true;
    }

    final current = project.nodes[currentId]!;
    final currentRect = rects[currentId];
    final rootRect = rects[project.rootNodeId];
    final structure = project.canvasStyle.structure;

    String? pickClosestByY(List<String> ids, double targetY) {
      String? best;
      var bestDist = double.infinity;
      for (final id in ids) {
        final r = rects[id];
        if (r == null) continue;
        final d = (r.center.dy - targetY).abs();
        if (d < bestDist) {
          bestDist = d;
          best = id;
        }
      }
      return best;
    }

    String? pickSpatial(Offset dir) {
      if (currentRect == null) return null;
      final origin = currentRect.center;
      String? best;
      var bestScore = double.infinity;
      for (final entry in rects.entries) {
        if (entry.key == currentId) continue;
        final delta = entry.value.center - origin;
        final primary = delta.dx * dir.dx + delta.dy * dir.dy;
        if (primary <= 4.0) continue;
        final cross = (delta.dx * dir.dy - delta.dy * dir.dx).abs();
        final score = primary + cross * 1.45;
        if (score < bestScore) {
          bestScore = score;
          best = entry.key;
        }
      }
      return best;
    }

    final visibleChildren = current.isCollapsed
        ? const <String>[]
        : current.childrenIds.where(rects.containsKey).toList();

    String? targetId;
    if (structure == MapStructure.orgChart) {
      if (key == LogicalKeyboardKey.arrowUp) {
        targetId = current.parentId;
      } else if (key == LogicalKeyboardKey.arrowDown) {
        if (visibleChildren.isNotEmpty) {
          targetId = visibleChildren[visibleChildren.length ~/ 2];
        }
      } else if (key == LogicalKeyboardKey.arrowLeft ||
          key == LogicalKeyboardKey.arrowRight) {
        final parent =
            current.parentId == null ? null : project.nodes[current.parentId!];
        final siblings = parent == null
            ? const <String>[]
            : parent.childrenIds.where(rects.containsKey).toList()
          ..sort((a, b) => rects[a]!.center.dx.compareTo(rects[b]!.center.dx));
        final idx = siblings.indexOf(currentId);
        if (idx >= 0) {
          final nextIdx =
              key == LogicalKeyboardKey.arrowLeft ? idx - 1 : idx + 1;
          if (nextIdx >= 0 && nextIdx < siblings.length) {
            targetId = siblings[nextIdx];
          }
        }
        targetId ??= pickSpatial(
          key == LogicalKeyboardKey.arrowLeft
              ? const Offset(-1, 0)
              : const Offset(1, 0),
        );
      }
    } else {
      final isLeftSide = !current.isRoot &&
          ((_latestLayout.branchSides[currentId] ?? 1) < 0);

      if (current.isRoot &&
          structure == MapStructure.mindMap &&
          rootRect != null &&
          (key == LogicalKeyboardKey.arrowLeft ||
              key == LogicalKeyboardKey.arrowRight)) {
        final wantLeft = key == LogicalKeyboardKey.arrowLeft;
        final sideChildren = visibleChildren.where((cid) {
          final r = rects[cid];
          if (r == null) return false;
          return wantLeft
              ? r.center.dx < rootRect.center.dx
              : r.center.dx >= rootRect.center.dx;
        }).toList();
        targetId = pickClosestByY(
          sideChildren,
          currentRect?.center.dy ?? rootRect.center.dy,
        );
      } else {
        final childKey = isLeftSide
            ? LogicalKeyboardKey.arrowLeft
            : LogicalKeyboardKey.arrowRight;
        final parentKey = isLeftSide
            ? LogicalKeyboardKey.arrowRight
            : LogicalKeyboardKey.arrowLeft;

        if (key == parentKey) {
          if (current.style.edgeStyle == EdgeStyle.none) {
            targetId = pickSpatial(
              isLeftSide ? const Offset(1, 0) : const Offset(-1, 0),
            );
          } else {
            targetId = current.parentId;
          }
        } else if (key == childKey) {
          if (visibleChildren.isNotEmpty) {
            targetId = pickClosestByY(
              visibleChildren,
              currentRect?.center.dy ?? 0,
            );
          } else {
            targetId = pickSpatial(
              isLeftSide ? const Offset(-1, 0) : const Offset(1, 0),
            );
          }
        } else if (key == LogicalKeyboardKey.arrowUp ||
            key == LogicalKeyboardKey.arrowDown) {
          final parent = current.parentId == null
              ? null
              : project.nodes[current.parentId!];
          var siblings = parent == null
              ? const <String>[]
              : parent.childrenIds
                  .where((cid) =>
                      rects.containsKey(cid) &&
                      project.nodes[cid]?.style.edgeStyle != EdgeStyle.none)
                  .toList();
          if (parent != null &&
              parent.isRoot &&
              structure == MapStructure.mindMap &&
              rootRect != null &&
              currentRect != null &&
              current.style.edgeStyle != EdgeStyle.none) {
            final curLeft = currentRect.center.dx < rootRect.center.dx;
            siblings = siblings
                .where((cid) =>
                    (rects[cid]!.center.dx < rootRect.center.dx) == curLeft)
                .toList();
          }
          siblings.sort(
            (a, b) => rects[a]!.center.dy.compareTo(rects[b]!.center.dy),
          );
          final idx = siblings.indexOf(currentId);
          if (idx >= 0) {
            final nextIdx =
                key == LogicalKeyboardKey.arrowUp ? idx - 1 : idx + 1;
            if (nextIdx >= 0 && nextIdx < siblings.length) {
              targetId = siblings[nextIdx];
            }
          }
          targetId ??= pickSpatial(
            key == LogicalKeyboardKey.arrowUp
                ? const Offset(0, -1)
                : const Offset(0, 1),
          );
        }
      }
    }

    if (targetId == null || !project.nodes.containsKey(targetId)) {
      return false;
    }
    widget.controller.selectNode(targetId);
    _ensureNodeVisible(targetId);
    return true;
  }

  List<AetherMenuEntry> _buildBlankContextMenuItems() {
    final ctrl = widget.controller;
    return <AetherMenuEntry>[
      AetherMenuItem(
        '在此添加自由主题',
        iconWidget: const ExMindGlyphIcon(ExMindGlyph.addFloatingNode),
        shortcut: '双击空白',
        onPressed: () {
          final pos =
              _blankMenuRelativeToRoot ?? _viewportCenterRelativeToRoot();
          ctrl.addFloatingNodeAt(pos);
        },
      ),
      if (widget.onInsertFromTemplate != null)
        AetherMenuItem(
          '在此从模板插入...',
          icon: AetherIcons.dashboardCustomize,
          shortcut: 'Ctrl+Shift+N',
          onPressed: () {
            final pos =
                _blankMenuRelativeToRoot ?? _viewportCenterRelativeToRoot();
            widget.onInsertFromTemplate!(null, pos);
          },
        ),
      if (widget.onInsertImageNode != null)
        AetherMenuItem(
          '在此插入图片节点',
          icon: AetherIcons.image,
          onPressed: () {
            final pos =
                _blankMenuRelativeToRoot ?? _viewportCenterRelativeToRoot();
            widget.onInsertImageNode!(null, pos);
          },
        ),
      if (widget.onInsertFileNode != null)
        AetherMenuItem(
          '在此插入文件节点',
          icon: AetherIcons.attachFile,
          onPressed: () {
            final pos =
                _blankMenuRelativeToRoot ?? _viewportCenterRelativeToRoot();
            widget.onInsertFileNode!(null, pos);
          },
        ),
      AetherMenuItem(
        '粘贴到此位置',
        icon: AetherIcons.contentPaste,
        shortcut: 'Ctrl+V',
        onPressed: () {
          final pos =
              _blankMenuRelativeToRoot ?? _viewportCenterRelativeToRoot();
          widget.onPasteNodes?.call(null, pos);
        },
      ),
      const AetherMenuSeparator(),
      AetherMenuItem(
        '适应屏幕居中',
        icon: AetherIcons.fitScreen,
        shortcut: 'Ctrl+0',
        onPressed: _fitToScreen,
      ),
      AetherMenuItem(
        '恢复 100% 缩放',
        icon: AetherIcons.restartAlt,
        shortcut: 'Ctrl+1',
        onPressed: _resetZoom,
      ),
      AetherMenuItem(
        '展开全部节点',
        icon: AetherIcons.unfoldMore,
        onPressed: ctrl.expandAllNodes,
      ),
      AetherMenuItem(
        '折叠到一级分支',
        icon: AetherIcons.unfoldLess,
        onPressed: ctrl.collapseToLevelOne,
      ),
      if (widget.onAiGenerateProject != null) ...[
        const AetherMenuSeparator(),
        AetherMenuItem(
          'AI 一句话生成导图',
          icon: AetherIcons.autoAwesome,
          onPressed: widget.onAiGenerateProject!,
        ),
      ],
    ];
  }

  Set<String> _collectSubtreeIds(
    MindMapProject project,
    Iterable<String> rootIds, {
    bool visibleOnly = false,
  }) {
    final result = <String>{};
    final queue = <String>[];
    for (final id in rootIds) {
      if (project.nodes.containsKey(id) && result.add(id)) {
        queue.add(id);
      }
    }
    var head = 0;
    while (head < queue.length) {
      final current = project.nodes[queue[head++]];
      if (current == null) continue;
      for (final childId in current.childrenIds) {
        if (project.nodes.containsKey(childId) && result.add(childId)) {
          queue.add(childId);
        }
      }
    }
    if (visibleOnly) {
      result.removeWhere((id) => !_latestLayout.nodeRects.containsKey(id));
    }
    return result;
  }

  DropPreviewTarget? _hitTestDropTarget(
    List<String> draggedIds,
    Offset localPos,
  ) {
    final project = widget.controller.activeProject;
    if (project == null || draggedIds.isEmpty) return null;
    final worldPos = (localPos - _panOffset) / _scale;

    for (final entry in _latestLayout.nodeRects.entries) {
      final candidateId = entry.key;
      final rect = entry.value;
      final hitRect = rect.inflate(10);
      if (!hitRect.contains(worldPos)) continue;

      if (_draggingExcludedDropIds.isNotEmpty) {
        if (_draggingExcludedDropIds.contains(candidateId)) continue;
      } else {
        if (draggedIds.contains(candidateId)) continue;
        if (draggedIds
            .any((id) => widget.controller.isDescendant(id, candidateId))) {
          continue;
        }
      }

      final supportsManualSide =
          project.canvasStyle.structure == MapStructure.mindMap ||
              project.canvasStyle.structure == MapStructure.logicRight ||
              project.canvasStyle.structure == MapStructure.logicLeft;
      if (candidateId == project.rootNodeId) {
        final targetSide = supportsManualSide
            ? (worldPos.dx < rect.center.dx ? -1 : 1)
            : null;
        return DropPreviewTarget(
          targetId: candidateId,
          targetRect: rect,
          zone: DropZone.inside,
          targetSide: targetSide,
        );
      }

      final relativeY =
          ((worldPos.dy - rect.top) / rect.height).clamp(0.0, 1.0);
      final zone = relativeY < 0.25
          ? DropZone.above
          : (relativeY > 0.75 ? DropZone.below : DropZone.inside);
      final candidateNode = project.nodes[candidateId];
      final targetSide = (zone != DropZone.inside &&
              candidateNode?.parentId == project.rootNodeId &&
              supportsManualSide)
          ? (_latestLayout.branchSides[candidateId] ?? 1)
          : null;

      return DropPreviewTarget(
        targetId: candidateId,
        targetRect: rect,
        zone: zone,
        targetSide: targetSide,
      );
    }
    return null;
  }

  void _handleNodeDragStart(String nodeId, Offset globalPos) {
    if (_isConnectingToParent ||
        _isAddingRelationship ||
        _isMultiTouchActive ||
        _suppressTouchAfterPinch ||
        _activeTouchPointers.length >= 2) {
      return;
    }
    final project = widget.controller.activeProject;
    if (project == null) return;

    final isMultiDrag = widget.controller.selectedCount > 1 &&
        widget.controller.isNodeSelected(nodeId);
    if (!isMultiDrag) {
      widget.controller.selectNode(nodeId);
    }

    if (project.layoutMode == LayoutMode.free) {
      Offset relativeOriginOf(String id) {
        final n = project.nodes[id];
        final nTopLeft = _latestLayout.nodeRects[id]?.topLeft ?? Offset.zero;
        final pid = n?.parentId;
        final pTopLeft = pid == null
            ? Offset.zero
            : (_latestLayout.nodeRects[pid]?.topLeft ?? Offset.zero);
        return nTopLeft - pTopLeft;
      }

      Map<String, Offset>? multiOrigins;
      if (isMultiDrag) {
        final topIds = widget.controller.topLevelSelectedNodeIds();
        if (topIds.length > 1) {
          multiOrigins = <String, Offset>{
            for (final id in topIds) id: relativeOriginOf(id),
          };
        }
      }
      final dragIds = multiOrigins?.keys.toList() ?? <String>[nodeId];
      widget.controller.beginFreeDrag(
        nodeId,
        relativeOriginOf(nodeId),
        multiOrigins: multiOrigins,
      );
      _freeDragAccumulatedWorldDelta = Offset.zero;
      _freeDragActivated = false;
      _freeDragLiveWorldDelta.value = Offset.zero;
      setState(() {
        _draggingNodeId = nodeId;
        _draggingNodeIds = dragIds;
        _freeDragSubtreeIds = _collectSubtreeIds(
          project,
          dragIds,
          visibleOnly: true,
        );
        _lastFreeGlobalPos = _globalToViewport(globalPos);
      });
      return;
    }

    // 自动排版模式不允许拖拽根节点；多选拖拽时自动过滤根节点与已被祖先覆盖的子孙
    final dragIds = isMultiDrag
        ? widget.controller.topLevelSelectedNodeIds(excludeRoot: true)
        : (nodeId == project.rootNodeId ? const <String>[] : <String>[nodeId]);
    if (dragIds.isEmpty) return;
    _draggingExcludedDropIds = _collectSubtreeIds(project, dragIds);
    _autoDragOverlay.value = _AutoDragOverlayState(
      pointerLocal: _globalToViewport(globalPos),
    );
    setState(() {
      _draggingNodeId = nodeId;
      _draggingNodeIds = dragIds;
    });
  }

  void _handleNodeDragUpdate(String nodeId, DragUpdateDetails details) {
    if (_isMultiTouchActive || _activeTouchPointers.length >= 2) {
      _handleNodeDragCancel();
      return;
    }
    final project = widget.controller.activeProject;
    if (project == null || _draggingNodeId != nodeId) return;

    if (project.layoutMode == LayoutMode.free) {
      final currentLocal = _globalToViewport(details.globalPosition);
      final prev = _lastFreeGlobalPos ?? currentLocal;
      final viewportDelta = currentLocal - prev;
      _lastFreeGlobalPos = currentLocal;
      if (viewportDelta == Offset.zero) return;
      _freeDragAccumulatedWorldDelta += viewportDelta / _scale;
      if (!_freeDragActivated && _freeDragAccumulatedWorldDelta.distance < 3.0) {
        return;
      }
      _freeDragActivated = true;
      _freeDragLiveWorldDelta.value = _freeDragAccumulatedWorldDelta;
      return;
    }

    final localPos = _globalToViewport(details.globalPosition);
    final hit = _hitTestDropTarget(_draggingNodeIds, localPos);
    int? blankBranchSide;
    final supportsManualSide =
        project.canvasStyle.structure == MapStructure.mindMap ||
            project.canvasStyle.structure == MapStructure.logicRight ||
            project.canvasStyle.structure == MapStructure.logicLeft;
    if (hit == null &&
        supportsManualSide &&
        _draggingNodeIds.isNotEmpty) {
      final rootRect = _latestLayout.nodeRects[project.rootNodeId];
      if (rootRect != null) {
        final worldPos = (localPos - _panOffset) / _scale;
        final dxFromRoot = worldPos.dx - rootRect.center.dx;
        if (dxFromRoot.abs() >= 32.0) {
          final desiredSide = dxFromRoot < 0 ? -1 : 1;
          final anyNeedsSwitch = _draggingNodeIds.any((id) {
            final n = project.nodes[id];
            if (n == null || n.isRoot || n.isFloating) return false;
            final curSide = _latestLayout.branchSides[id] ?? 1;
            return n.parentId == project.rootNodeId && curSide != desiredSide;
          });
          if (anyNeedsSwitch) {
            blankBranchSide = desiredSide;
          }
        }
      }
    }
    _autoDragOverlay.value = _AutoDragOverlayState(
      pointerLocal: localPos,
      dropTarget: hit,
      blankBranchSide: blankBranchSide,
    );
  }

  void _handleNodeDragEnd(String nodeId) {
    final project = widget.controller.activeProject;
    if (project == null || _draggingNodeId != nodeId) return;

    if (project.layoutMode == LayoutMode.free) {
      final activated = _freeDragActivated;
      final totalDelta = _freeDragAccumulatedWorldDelta;
      _freeDragActivated = false;
      _freeDragAccumulatedWorldDelta = Offset.zero;
      _freeDragLiveWorldDelta.value = Offset.zero;
      setState(() {
        _draggingNodeId = null;
        _draggingNodeIds = const <String>[];
        _freeDragSubtreeIds = const <String>{};
        _lastFreeGlobalPos = null;
      });
      if (activated && totalDelta != Offset.zero) {
        widget.controller.updateFreePositionLive(nodeId, totalDelta);
      }
      widget.controller.endFreeDrag();
      return;
    }

    final overlay = _autoDragOverlay.value;
    final drop = overlay?.dropTarget;
    final blankSide = overlay?.blankBranchSide;
    final dragIds = List<String>.from(_draggingNodeIds);
    _autoDragOverlay.value = null;
    _draggingExcludedDropIds = const <String>{};
    setState(() {
      _draggingNodeId = null;
      _draggingNodeIds = const <String>[];
    });
    if (drop != null) {
      if (dragIds.length > 1) {
        widget.controller.moveNodes(
          dragIds,
          drop.targetId,
          drop.zone,
          targetBranchSide: drop.targetSide,
        );
      } else {
        widget.controller.moveNode(
          nodeId,
          drop.targetId,
          drop.zone,
          targetBranchSide: drop.targetSide,
        );
      }
    } else if (blankSide != null && dragIds.isNotEmpty) {
      widget.controller.setBranchSide(dragIds, blankSide);
    }
  }

  void _handleNodeDragCancel() {
    final project = widget.controller.activeProject;
    if (project?.layoutMode == LayoutMode.free) {
      widget.controller.endFreeDrag();
    }
    _autoDragOverlay.value = null;
    _draggingExcludedDropIds = const <String>{};
    _freeDragActivated = false;
    _freeDragAccumulatedWorldDelta = Offset.zero;
    _freeDragLiveWorldDelta.value = Offset.zero;
    setState(() {
      _draggingNodeId = null;
      _draggingNodeIds = const <String>[];
      _freeDragSubtreeIds = const <String>{};
      _lastFreeGlobalPos = null;
    });
  }

  List<AetherMenuEntry> _buildNodeContextMenuItems(
    MindMapProject project,
    String nodeId,
  ) {
    final node = project.nodes[nodeId];
    if (node == null) return const <AetherMenuEntry>[];
    final isRoot = node.isRoot;
    final isSelected = widget.controller.isNodeSelected(nodeId);
    final selectedCount = widget.controller.selectedCount;
    final hasCopiedStyle = widget.controller.hasCopiedNodeStyle;
    return <AetherMenuEntry>[
      if (node.isFloating) ...[
        AetherMenuItem(
          '连接到上一级...',
          iconWidget: const ExMindGlyphIcon(ExMindGlyph.connectParent),
          shortcut: 'Alt+L',
          onPressed: () =>
              _handleContextAction(nodeId, NodeContextAction.connectToParent),
        ),
        AetherMenuItem(
          '快速连接到中心主题',
          iconWidget: const ExMindGlyphIcon(ExMindGlyph.connectParent),
          onPressed: () =>
              _handleContextAction(nodeId, NodeContextAction.connectToRoot),
        ),
        const AetherMenuSeparator(),
      ],
      AetherMenuItem(
        '新建子节点',
        iconWidget: const ExMindGlyphIcon(ExMindGlyph.addChildNode),
        shortcut: 'Tab',
        onPressed: () =>
            _handleContextAction(nodeId, NodeContextAction.addChild),
      ),
      AetherMenuItem(
        '从模板插入子节点...',
        icon: AetherIcons.dashboardCustomize,
        shortcut: 'Ctrl+Shift+N',
        onPressed: () =>
            _handleContextAction(nodeId, NodeContextAction.insertFromTemplate),
      ),
      AetherMenuItem(
        '插入图片子节点',
        icon: AetherIcons.image,
        onPressed: () =>
            _handleContextAction(nodeId, NodeContextAction.insertImageChild),
      ),
      AetherMenuItem(
        '插入文件子节点',
        icon: AetherIcons.attachFile,
        onPressed: () =>
            _handleContextAction(nodeId, NodeContextAction.insertFileChild),
      ),
      if (node.supportsContentCollapse) ...[
        const AetherMenuSeparator(),
        if (node.kind == NodeKind.checklist ||
            node.kind == NodeKind.code ||
            node.kind == NodeKind.link ||
            node.kind == NodeKind.metric ||
            node.kind == NodeKind.callout)
          AetherMenuItem(
            '编辑${node.kind.label}内容',
            icon: AetherIcons.edit,
            onPressed: () =>
                _handleContextAction(nodeId, NodeContextAction.editRichContent),
          ),
        AetherMenuItem(
          node.isContentCollapsed ? '展开节点内容' : '收起节点内容',
          icon: node.isContentCollapsed
              ? AetherIcons.expandMore
              : AetherIcons.expandLess,
          shortcut: 'Alt+E',
          onPressed: () => _handleContextAction(
            nodeId,
            NodeContextAction.toggleContentCollapse,
          ),
        ),
        if (node.kind == NodeKind.file)
          AetherMenuItem(
            (node.payload?.fileDisplayMode ?? FileNodeDisplayMode.badgeCard) ==
                    FileNodeDisplayMode.inlinePreview
                ? '切换为文件卡片形态'
                : '切换为文件内容预览',
            icon: (node.payload?.fileDisplayMode ??
                        FileNodeDisplayMode.badgeCard) ==
                    FileNodeDisplayMode.inlinePreview
                ? AetherIcons.visibilityOff
                : AetherIcons.visibility,
            shortcut: 'Alt+P',
            onPressed: () => _handleContextAction(
              nodeId,
              NodeContextAction.toggleFileDisplayMode,
            ),
          ),
        if (node.kind == NodeKind.image || node.kind == NodeKind.file)
          AetherMenuItem(
            '放大预览',
            icon: AetherIcons.fullscreen,
            onPressed: () => _handleContextAction(
              nodeId,
              NodeContextAction.openMediaLightbox,
            ),
          ),
      ],
      const AetherMenuSeparator(),
      AetherMenuItem(
        '转换节点类型...',
        icon: AetherIcons.swapHoriz,
        onPressed: () =>
            _handleContextAction(nodeId, NodeContextAction.convertNodeKind),
      ),
      AetherMenuItem(
        '保存为我的模板',
        icon: AetherIcons.bookmark,
        onPressed: () =>
            _handleContextAction(nodeId, NodeContextAction.saveAsTemplate),
      ),
      if (!isRoot) ...[
        AetherMenuItem(
          '下方插入同级节点',
          iconWidget: const ExMindGlyphIcon(ExMindGlyph.addSiblingBelow),
          shortcut: 'Enter',
          onPressed: () =>
              _handleContextAction(nodeId, NodeContextAction.addSibling),
        ),
        AetherMenuItem(
          '上方插入同级节点',
          iconWidget: const ExMindGlyphIcon(ExMindGlyph.addSiblingAbove),
          shortcut: 'Shift+Enter',
          onPressed: () =>
              _handleContextAction(nodeId, NodeContextAction.addSiblingAbove),
        ),
        AetherMenuItem(
          '插入父节点',
          iconWidget: const ExMindGlyphIcon(ExMindGlyph.insertParentNode),
          shortcut: 'Shift+Tab',
          onPressed: () =>
              _handleContextAction(nodeId, NodeContextAction.insertParent),
        ),
        if (!node.isFloating)
          AetherMenuItem(
            '断开与上一级连接',
            iconWidget: const ExMindGlyphIcon(ExMindGlyph.detachParent),
            shortcut: 'Alt+Shift+L',
            onPressed: () => _handleContextAction(
              nodeId,
              NodeContextAction.detachFromParent,
            ),
          ),
      ],
      AetherMenuItem(
        '编辑正文 (Markdown)',
        icon: AetherIcons.edit,
        shortcut: 'F2',
        onPressed: () => _handleContextAction(nodeId, NodeContextAction.rename),
      ),
      const AetherMenuSeparator(),
      AetherMenuItem(
        '复制节点/子树',
        icon: AetherIcons.contentCopy,
        shortcut: 'Ctrl+C',
        onPressed: () => _handleContextAction(nodeId, NodeContextAction.copy),
      ),
      if (!isRoot)
        AetherMenuItem(
          '剪切节点/子树',
          icon: AetherIcons.contentCut,
          shortcut: 'Ctrl+X',
          onPressed: () => _handleContextAction(nodeId, NodeContextAction.cut),
        ),
      AetherMenuItem(
        '粘贴为子节点',
        icon: AetherIcons.contentPaste,
        shortcut: 'Ctrl+V',
        onPressed: () => _handleContextAction(nodeId, NodeContextAction.paste),
      ),
      const AetherMenuSeparator(),
      AetherMenuItem(
        '节点样式',
        icon: AetherIcons.palette,
        onPressed: () =>
            _handleContextAction(nodeId, NodeContextAction.editStyle),
      ),
      AetherMenuItem(
        '复制样式',
        icon: AetherIcons.formatPaint,
        shortcut: 'Ctrl+Alt+C',
        onPressed: () =>
            _handleContextAction(nodeId, NodeContextAction.copyStyle),
      ),
      if (hasCopiedStyle)
        AetherMenuItem(
          '粘贴样式',
          icon: AetherIcons.formatPaint,
          shortcut: 'Ctrl+Alt+V',
          onPressed: () =>
              _handleContextAction(nodeId, NodeContextAction.pasteStyle),
        ),
      AetherMenuItem(
        node.isTask ? '改为普通主题' : '改为可勾选任务',
        icon: node.isTask
            ? AetherIcons.radioButtonUnchecked
            : AetherIcons.taskAlt,
        onPressed: () =>
            _handleContextAction(nodeId, NodeContextAction.toggleTask),
      ),
      AetherMenuItem(
        node.isDeliverable ? '取消核心交付物' : '标记为核心交付物',
        icon: AetherIcons.workspacePremium,
        onPressed: () =>
            _handleContextAction(nodeId, NodeContextAction.toggleDeliverable),
      ),
      AetherMenuItem(
        '备注与文件附件',
        icon: AetherIcons.stickyNote2,
        onPressed: () =>
            _handleContextAction(nodeId, NodeContextAction.editNote),
      ),
      const AetherMenuSeparator(),
      AetherMenuItem(
        '添加跨分支联系线...',
        iconWidget: const ExMindGlyphIcon(ExMindGlyph.nodeRelationship),
        shortcut: 'Ctrl+Shift+R',
        onPressed: () =>
            _handleContextAction(nodeId, NodeContextAction.addRelationship),
      ),
      AetherMenuItem(
        '添加节点外框',
        iconWidget: const ExMindGlyphIcon(ExMindGlyph.nodeBoundary),
        shortcut: 'Ctrl+Shift+B',
        onPressed: () =>
            _handleContextAction(nodeId, NodeContextAction.addBoundary),
      ),
      if (!isRoot)
        AetherMenuItem(
          '添加分支概要',
          iconWidget: const ExMindGlyphIcon(ExMindGlyph.branchSummary),
          shortcut: 'Ctrl+Shift+S',
          onPressed: () =>
              _handleContextAction(nodeId, NodeContextAction.addSummary),
        ),
      const AetherMenuSeparator(),
      AetherMenuItem(
        'AI 拆解为子任务',
        iconWidget: const ExMindGlyphIcon(ExMindGlyph.aiDecompose),
        onPressed: () =>
            _handleContextAction(nodeId, NodeContextAction.aiDecompose),
      ),
      if (node.kind == NodeKind.file ||
          node.kind == NodeKind.image ||
          node.attachments.isNotEmpty)
        AetherMenuItem(
          'AI 读取并提炼分支',
          icon: AetherIcons.autoAwesome,
          onPressed: () => _handleContextAction(
            nodeId,
            NodeContextAction.aiExtractFromDocument,
          ),
        ),
      AetherMenuItem(
        '围绕节点 AI 对话',
        icon: AetherIcons.chatBubble,
        onPressed: () => _handleContextAction(nodeId, NodeContextAction.aiChat),
      ),
      AetherMenuItem(
        node.harness != null ? '查看 Harness 执行进度' : '关联外部 AI Harness',
        iconWidget: const ExMindGlyphIcon(ExMindGlyph.mcpHarnessLink),
        onPressed: () =>
            _handleContextAction(nodeId, NodeContextAction.harnessLink),
      ),
      AetherMenuItem(
        '复制节点 ID (MCP 联动)',
        icon: AetherIcons.contentCopy,
        onPressed: () =>
            _handleContextAction(nodeId, NodeContextAction.copyNodeId),
      ),
      if (!isRoot)
        AetherMenuItem(
          '专注当前分支',
          iconWidget: const ExMindGlyphIcon(ExMindGlyph.drillDownBranch),
          shortcut: 'Ctrl+Shift+F',
          onPressed: () =>
              _handleContextAction(nodeId, NodeContextAction.drillDownBranch),
        ),
      if (node.hasChildren)
        AetherMenuItem(
          node.isCollapsed ? '展开分支' : '折叠分支',
          icon: node.isCollapsed
              ? AetherIcons.unfoldMore
              : AetherIcons.unfoldLess,
          onPressed: () =>
              _handleContextAction(nodeId, NodeContextAction.toggleCollapse),
        ),
      if (node.isFreePositioned)
        AetherMenuItem(
          '恢复自动排版',
          icon: AetherIcons.restartAlt,
          onPressed: () =>
              _handleContextAction(nodeId, NodeContextAction.resetToAutoLayout),
        ),
      if (!isRoot) ...[
        const AetherMenuSeparator(),
        AetherMenuItem(
          '克隆副本',
          icon: AetherIcons.contentCopy,
          shortcut: 'Ctrl+D',
          onPressed: () =>
              _handleContextAction(nodeId, NodeContextAction.duplicateSubtree),
        ),
        AetherMenuItem(
          '拆分为独立子图',
          iconWidget: const ExMindGlyphIcon(ExMindGlyph.splitBranchSheet),
          onPressed: () => _handleContextAction(
            nodeId,
            NodeContextAction.splitBranchToNewSheet,
          ),
        ),
        if (isSelected && selectedCount >= 2)
          AetherMenuItem(
            '对齐与分布',
            icon: AetherIcons.alignHorizontalLeft,
            submenu: <AetherMenuEntry>[
              AetherMenuItem(
                '左对齐',
                icon: AetherIcons.alignHorizontalLeft,
                onPressed: () =>
                    _handleContextAction(nodeId, NodeContextAction.alignLeft),
              ),
              AetherMenuItem(
                '水平居中',
                icon: AetherIcons.alignHorizontalCenter,
                onPressed: () => _handleContextAction(
                  nodeId,
                  NodeContextAction.alignCenterX,
                ),
              ),
              AetherMenuItem(
                '右对齐',
                icon: AetherIcons.alignHorizontalRight,
                onPressed: () =>
                    _handleContextAction(nodeId, NodeContextAction.alignRight),
              ),
              const AetherMenuSeparator(),
              AetherMenuItem(
                '顶对齐',
                icon: AetherIcons.alignVerticalTop,
                onPressed: () =>
                    _handleContextAction(nodeId, NodeContextAction.alignTop),
              ),
              AetherMenuItem(
                '垂直居中',
                icon: AetherIcons.alignVerticalCenter,
                onPressed: () => _handleContextAction(
                  nodeId,
                  NodeContextAction.alignCenterY,
                ),
              ),
              AetherMenuItem(
                '底对齐',
                icon: AetherIcons.alignVerticalBottom,
                onPressed: () =>
                    _handleContextAction(nodeId, NodeContextAction.alignBottom),
              ),
              if (selectedCount >= 3) ...[
                const AetherMenuSeparator(),
                AetherMenuItem(
                  '水平等距分布',
                  icon: AetherIcons.horizontalDistribute,
                  onPressed: () => _handleContextAction(
                    nodeId,
                    NodeContextAction.distributeHorizontal,
                  ),
                ),
                AetherMenuItem(
                  '垂直等距分布',
                  icon: AetherIcons.verticalDistribute,
                  onPressed: () => _handleContextAction(
                    nodeId,
                    NodeContextAction.distributeVertical,
                  ),
                ),
              ],
            ],
          ),
        AetherMenuItem(
          '仅移除当前节点',
          iconWidget: const ExMindGlyphIcon(ExMindGlyph.removeKeepChildren),
          shortcut: 'Ctrl+Backspace',
          destructive: true,
          onPressed: () => _handleContextAction(
            nodeId,
            NodeContextAction.removeKeepingChildren,
          ),
        ),
        AetherMenuItem(
          '删除节点及分支',
          icon: AetherIcons.delete,
          shortcut: 'Del',
          destructive: true,
          onPressed: () =>
              _handleContextAction(nodeId, NodeContextAction.delete),
        ),
      ],
    ];
  }

  void _handleContextAction(String nodeId, NodeContextAction action) {
    final ctrl = widget.controller;
    switch (action) {
      case NodeContextAction.addChild:
        ctrl.addChildNode(nodeId);
      case NodeContextAction.addSibling:
        ctrl.addSiblingNode(nodeId);
      case NodeContextAction.addSiblingAbove:
        ctrl.addSiblingNode(nodeId, insertBefore: true);
      case NodeContextAction.insertParent:
        ctrl.insertParentNode(nodeId);
      case NodeContextAction.connectToParent:
        _startConnectToParent(nodeId);
      case NodeContextAction.connectToRoot:
        final project = ctrl.activeProject;
        if (project != null) {
          final targets = (ctrl.selectedCount > 1 && ctrl.isNodeSelected(nodeId))
              ? ctrl
                  .topLevelSelectedNodeIds(excludeRoot: true)
                  .where((id) => project.nodes[id]?.isFloating ?? false)
                  .toList()
              : <String>[nodeId];
          _completeConnectToParentFor(
            targets.isEmpty ? <String>[nodeId] : targets,
            project.rootNodeId,
          );
        }
      case NodeContextAction.detachFromParent:
        _detachFromParent(nodeId);
      case NodeContextAction.addRelationship:
        _startAddRelationship(nodeId);
      case NodeContextAction.addBoundary:
        final targets = (ctrl.selectedCount > 1 && ctrl.isNodeSelected(nodeId))
            ? ctrl.selectedNodeIds
            : <String>[nodeId];
        ctrl.addBoundaryForNodes(targets);
      case NodeContextAction.addSummary:
        final targets = (ctrl.selectedCount > 1 && ctrl.isNodeSelected(nodeId))
            ? ctrl.selectedNodeIds
            : <String>[nodeId];
        ctrl.addSummaryForNodes(targets);
      case NodeContextAction.drillDownBranch:
        ctrl.enterDrillDown(nodeId);
      case NodeContextAction.insertFromTemplate:
        widget.onInsertFromTemplate?.call(nodeId, null);
      case NodeContextAction.insertImageChild:
        widget.onInsertImageNode?.call(nodeId, null);
      case NodeContextAction.insertFileChild:
        widget.onInsertFileNode?.call(nodeId, null);
      case NodeContextAction.rename:
        ctrl.startEditing(nodeId);
      case NodeContextAction.editRichContent:
        widget.onEditRichNodeContent?.call(nodeId);
      case NodeContextAction.convertNodeKind:
        widget.onConvertNodeKind?.call(nodeId);
      case NodeContextAction.saveAsTemplate:
        widget.onSaveNodeAsTemplate?.call(nodeId);
      case NodeContextAction.toggleContentCollapse:
        ctrl.toggleNodeContentCollapsed(nodeId);
      case NodeContextAction.toggleFileDisplayMode:
        final node = ctrl.activeProject?.nodes[nodeId];
        if (node != null && node.kind == NodeKind.file) {
          final cur =
              node.payload?.fileDisplayMode ?? FileNodeDisplayMode.badgeCard;
          ctrl.setFileNodeDisplayMode(
            nodeId,
            cur == FileNodeDisplayMode.inlinePreview
                ? FileNodeDisplayMode.badgeCard
                : FileNodeDisplayMode.inlinePreview,
          );
        }
      case NodeContextAction.openMediaLightbox:
        widget.onOpenMediaLightbox?.call(nodeId);
      case NodeContextAction.toggleTask:
        ctrl.toggleTask(nodeId);
      case NodeContextAction.toggleDeliverable:
        ctrl.toggleDeliverable(nodeId);
      case NodeContextAction.editStyle:
        widget.onEditStyle(nodeId);
      case NodeContextAction.copyStyle:
        if (ctrl.copyNodeStyle(nodeId)) {
          widget.onStyleCopied?.call();
        }
      case NodeContextAction.pasteStyle:
        final targets = (ctrl.selectedCount > 1 && ctrl.isNodeSelected(nodeId))
            ? ctrl.selectedNodeIds
            : <String>[nodeId];
        final pasted = ctrl.pasteNodeStyleToNodes(targets);
        if (pasted > 0) {
          widget.onStylePasted?.call(pasted);
        }
      case NodeContextAction.editNote:
        widget.onEditNote(nodeId);
      case NodeContextAction.aiDecompose:
        widget.onAiDecompose?.call(nodeId);
      case NodeContextAction.aiExtractFromDocument:
        widget.onAiExtractDocument?.call(nodeId);
      case NodeContextAction.aiChat:
        widget.onAiChat?.call(nodeId);
      case NodeContextAction.harnessLink:
        widget.onOpenHarness?.call(nodeId);
      case NodeContextAction.copy:
        if (!ctrl.isNodeSelected(nodeId)) ctrl.selectNode(nodeId);
        widget.onCopyNodes?.call();
      case NodeContextAction.cut:
        if (!ctrl.isNodeSelected(nodeId)) ctrl.selectNode(nodeId);
        widget.onCutNodes?.call();
      case NodeContextAction.paste:
        widget.onPasteNodes?.call(nodeId, null);
      case NodeContextAction.copyNodeId:
        widget.onCopyNodeId?.call(nodeId);
      case NodeContextAction.duplicateSubtree:
        if (ctrl.selectedCount > 1 && ctrl.isNodeSelected(nodeId)) {
          ctrl.duplicateSelectedNodes();
        } else {
          ctrl.selectNode(nodeId);
          ctrl.duplicateSelectedNodes();
        }
      case NodeContextAction.splitBranchToNewSheet:
        ctrl.splitBranchToNewSheet(nodeId);
      case NodeContextAction.removeKeepingChildren:
        ctrl.removeNodeKeepingChildren(nodeId);
      case NodeContextAction.alignLeft:
        ctrl.alignSelectedNodes(NodeAlignment.left);
      case NodeContextAction.alignCenterX:
        ctrl.alignSelectedNodes(NodeAlignment.centerX);
      case NodeContextAction.alignRight:
        ctrl.alignSelectedNodes(NodeAlignment.right);
      case NodeContextAction.alignTop:
        ctrl.alignSelectedNodes(NodeAlignment.top);
      case NodeContextAction.alignCenterY:
        ctrl.alignSelectedNodes(NodeAlignment.centerY);
      case NodeContextAction.alignBottom:
        ctrl.alignSelectedNodes(NodeAlignment.bottom);
      case NodeContextAction.distributeHorizontal:
        ctrl.alignSelectedNodes(NodeAlignment.distributeHorizontal);
      case NodeContextAction.distributeVertical:
        ctrl.alignSelectedNodes(NodeAlignment.distributeVertical);
      case NodeContextAction.toggleCollapse:
        ctrl.toggleCollapse(nodeId);
      case NodeContextAction.resetToAutoLayout:
        ctrl.resetNodeToAutoLayout(nodeId);
      case NodeContextAction.delete:
        if (ctrl.selectedCount > 1 && ctrl.isNodeSelected(nodeId)) {
          ctrl.deleteSelectedNodes();
        } else {
          ctrl.deleteNode(nodeId);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final project = widget.controller.activeProject;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    if (project == null) {
      return const Center(child: AetherBusyIndicator(size: 26));
    }

    final layout = _layoutFor(project, scheme.primary);
    final topBranchIndexMap = NodePalette.buildTopBranchIndexMap(project);
    if (_contextMenuNodeId != null &&
        !project.nodes.containsKey(_contextMenuNodeId!)) {
      _contextMenuNodeId = null;
      _nodeMenuItems = const <AetherMenuEntry>[];
    }

    // 若已掌握视口尺寸且刚刚切换了项目/画布/专注根，在构建节点层前同步预对齐相机，
    // 彻底消除切画布时的 1 帧旧位置闪烁与次帧瞬间跳变。
    final curDrillId = widget.controller.drillDownRootId;
    if ((_fittedProjectId != project.id ||
            _fittedSheetId != project.activeSheetId ||
            _fittedDrillRootId != curDrillId) &&
        !_viewportSize.isEmpty) {
      _fittedProjectId = project.id;
      _fittedSheetId = project.activeSheetId;
      _fittedDrillRootId = curDrillId;
      _resetTransientInteractionState(fromBuild: true);
      _fitToScreenSilent(layout);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          widget.viewportController._updateScale(_camera.scale);
        }
      });
    }
    final focusedIds = widget.controller.computeFocusedNodeIds();
    final searchHighlightIds = widget.controller.searchHighlightedNodeIds;
    final searchActiveId = widget.controller.searchActiveMatchId;
    final selectedPathIds = widget.controller.computeSelectedPathIds();
    final effectiveFocusedIds =
        searchHighlightIds.isNotEmpty ? searchHighlightIds : focusedIds;
    final hasFocusFilter = effectiveFocusedIds.isNotEmpty;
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
    _lastCanvasBg = canvasBg;
    final dpr = View.maybeOf(context)?.devicePixelRatio ?? 1.0;

    // 预构建固定世界坐标场景：所有节点、连线与三件套标注均位于正坐标包围盒内，
    // 窗口改尺寸、画布平移、滚轮缩放全程仅更新外层 GPU Transform，零节点重建零连线重绘。
    final resolvedBoundaries = MindAnnotationsResolver.resolveBoundaries(
      project,
      layout,
      scheme.primary,
    );
    final resolvedSummaries = MindAnnotationsResolver.resolveSummaries(
      project,
      layout,
      scheme.primary,
    );
    final resolvedRelationships = MindAnnotationsResolver.resolveRelationships(
      project,
      layout,
      scheme.primary,
      overrideRelId: _draggingRelId,
      overrideControlOffset:
          _draggingRelPart == 'control' ? _draggingRelLiveOffset : null,
      overrideSourceNodeId:
          _draggingRelPart == 'start' ? _draggingRelSourceNodeId : null,
      overrideSourceAnchor:
          _draggingRelPart == 'start' ? _draggingRelSourceAnchor : null,
      overrideFreeStartWorld:
          _draggingRelPart == 'start' ? _draggingRelFreeStartWorld : null,
      overrideTargetNodeId:
          _draggingRelPart == 'end' ? _draggingRelTargetNodeId : null,
      overrideTargetAnchor:
          _draggingRelPart == 'end' ? _draggingRelTargetAnchor : null,
      overrideFreeEndWorld:
          _draggingRelPart == 'end' ? _draggingRelFreeEndWorld : null,
      highlightedRelId: null,
    );

    _inkRelationships = resolvedRelationships;
    var expandedBounds = layout.bounds;
    final pageInk = <String, List<MindInkStroke>>{};
    for (final stroke in project.inkStrokes) {
      final id = stroke.anchorNodeId;
      if (stroke.scope == InkStrokeScope.pdfPage) {
        if (id != null && stroke.pageIndex == (project.nodes[id]?.payload?.previewPage ?? 1)) {
          (pageInk[id] ??= []).add(stroke);
        }
        continue;
      }
      final origin = stroke.scope == InkStrokeScope.canvas
          ? rootRect?.center ?? Offset.zero
          : layout.nodeRects[id]?.topLeft;
      if (origin == null || stroke.points.isEmpty) continue;
      expandedBounds = expandedBounds.expandToInclude(
        _localInkBounds(stroke).shift(origin),
      );
    }
    for (final b in resolvedBoundaries) {
      expandedBounds = expandedBounds.expandToInclude(b.rect);
    }
    for (final s in resolvedSummaries) {
      final cardRect = Rect.fromCenter(
        center: Offset(
          s.isLeftSide ? s.tipPoint.dx - 76 : s.tipPoint.dx + 76,
          s.tipPoint.dy,
        ),
        width: 152,
        height: 44,
      );
      expandedBounds = expandedBounds.expandToInclude(cardRect);
    }
    for (final r in resolvedRelationships) {
      expandedBounds = expandedBounds
          .expandToInclude(
            Rect.fromCenter(center: r.midpoint, width: 120, height: 48),
          )
          .expandToInclude(
            Rect.fromCenter(center: r.start, width: 32, height: 32),
          )
          .expandToInclude(
            Rect.fromCenter(center: r.end, width: 32, height: 32),
          );
    }
    final contentBounds = expandedBounds.inflate(160);
    final worldOrigin = contentBounds.topLeft;
    final worldScene = RepaintBoundary(
      key: _worldSceneBoundaryKey,
      child: SizedBox(
        width: math.max(1.0, contentBounds.width),
        height: math.max(1.0, contentBounds.height),
        child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (resolvedBoundaries.isNotEmpty || resolvedSummaries.isNotEmpty)
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: MindAnnotationsBackdropPainter(
                      boundaries: resolvedBoundaries,
                      summaries: resolvedSummaries,
                      worldOrigin: worldOrigin,
                    ),
                  ),
                ),
              ),
            ),
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: TweenAnimationBuilder<double>(
                  key: ValueKey('edge_sel_${_selectedEdgeChildId ?? 'none'}'),
                  tween: Tween<double>(
                    begin: 0.0,
                    end: _selectedEdgeChildId == null ? 0.0 : 1.0,
                  ),
                  duration: AetherTheme.motionOf(context).reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 150),
                  curve: Curves.easeOutCubic,
                  builder: (context, selProgress, _) => CustomPaint(
                    painter: MindMapEdgePainter(
                      edges: layout.edges,
                      braceGroups: layout.braceGroups,
                      worldOrigin: worldOrigin,
                      edgeColor: scheme.outline,
                      activeEdgeColor: scheme.primary,
                      dropAccentColor: scheme.primary,
                      selectedPathIds: selectedPathIds,
                      focusedIds: effectiveFocusedIds,
                      dropTarget: null,
                      hiddenEdgeChildIds: _freeDragSubtreeIds,
                      selectedEdgeChildId: _selectedEdgeChildId,
                      edgeSelectionProgress: selProgress,
                    ),
                  ),
                ),
              ),
            ),
          ),
          // 非编辑态节点保持固定宽高 Positioned，零多余布局开销；
          // 当前正在编辑的单节点置顶渲染并放开高度上限，允许 Ctrl+Enter 换行实时向下撑开而不裁切。
          for (final entry in layout.nodeRects.entries)
            if (project.nodes.containsKey(entry.key) &&
                widget.controller.editingNodeId != entry.key)
              Positioned(
                key: ValueKey('node_${entry.key}'),
                left: entry.value.left - worldOrigin.dx,
                top: entry.value.top - worldOrigin.dy,
                width: entry.value.width,
                height: entry.value.height,
                // 保持 Opacity 槽位常驻（1.0 时零离屏开销），自由拖动隐藏原位副本但不卸载 GestureDetector。
                child: Opacity(
                  opacity: _freeDragSubtreeIds.contains(entry.key) ? 0.0 : 1.0,
                  child: NodeCard(
                  node: project.nodes[entry.key]!,
                  stylusController: widget.stylusController,
                  onOpenPdfPip: widget.onOpenPdfPip == null
                      ? null : () => widget.onOpenPdfPip!(entry.key),
                  pdfPageStrokes: pageInk[entry.key] ?? const <MindInkStroke>[],
                  onAddPdfStroke: widget.controller.addInkStroke,
                  onErasePdfStrokes: widget.controller.removeInkStrokesByIds,
                  depth: layout.depths[entry.key] ?? 0,
                  accentColor: NodePalette.resolveBranchColor(
                    project,
                    entry.key,
                    scheme.primary,
                    topBranchIndexMap: topBranchIndexMap,
                  ),
                  canvasStyle: cs,
                  numberLabel: layout.numberLabels[entry.key],
                  progress:
                      layout.taskProgressMap[entry.key] ?? TaskProgress.empty,
                  hiddenDescendantCount: project.nodes[entry.key]!.isCollapsed
                      ? widget.controller.countDescendants(entry.key)
                      : 0,
                  isSelected: widget.controller.isNodeSelected(entry.key),
                  selectedCount: widget.controller.selectedCount,
                  isEditing: false,
                  isDimmed:
                      hasFocusFilter && !effectiveFocusedIds.contains(entry.key),
                  isBeingDragged: project.layoutMode == LayoutMode.auto &&
                      _draggingNodeIds.contains(entry.key),
                  isPendingAi: widget.controller.isPendingAiNode(entry.key),
                  isPendingAiKept:
                      widget.controller.isPendingAiNodeKept(entry.key),
                  onTogglePendingAiKeep:
                      widget.controller.isPendingAiNode(entry.key)
                          ? () => widget.controller
                              .togglePendingAiNodeKept(entry.key)
                          : null,
                  hasCopiedStyle: widget.controller.hasCopiedNodeStyle,
                  expandLeft: !project.nodes[entry.key]!.isRoot &&
                      (layout.branchSides[entry.key] ?? 1) < 0,
                  onTap: () {
                    if (_isMultiTouchActive || _suppressTouchAfterPinch) return;
                    if (_selectedEdgeChildId != null) {
                      _setSelectedEdgeChildId(null);
                    }
                    if (_isAddingRelationship) {
                      if (_isValidRelationshipTarget(entry.key)) {
                        _completeAddRelationship(entry.key);
                      }
                      return;
                    }
                    if (_isConnectingToParent) {
                      if (_isValidConnectTarget(entry.key)) {
                        _completeConnectToParent(entry.key);
                      }
                      return;
                    }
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
                  onDoubleTap: () {
                    if (_isMultiTouchActive ||
                        _suppressTouchAfterPinch ||
                        _isConnectingToParent ||
                        _isAddingRelationship) {
                      return;
                    }
                    widget.controller.startEditing(entry.key);
                  },
                  isMultiTouchActive: () =>
                      _isMultiTouchActive || _suppressTouchAfterPinch,
                  onToggleDone: () => widget.controller.toggleDone(entry.key),
                  onToggleCollapse: () =>
                      widget.controller.toggleCollapse(entry.key),
                  onToggleNoteExpanded: () {
                    if (cs.showAllNotes) {
                      widget.onEditNote(entry.key);
                    } else {
                      widget.controller.toggleNodeNoteExpanded(entry.key);
                    }
                  },
                  onCommitEdit: (value) =>
                      widget.controller.renameNode(entry.key, value),
                  onCancelEdit: widget.controller.stopEditing,
                  onContextAction: (action) =>
                      _handleContextAction(entry.key, action),
                  onOpenContextMenu: (globalPos) =>
                      _openNodeContextMenu(entry.key, globalPos),
                  onTapHarness: widget.onTapHarnessChip == null
                      ? null
                      : () => widget.onTapHarnessChip!(entry.key),
                  onToggleContentCollapsed: () =>
                      widget.controller.toggleNodeContentCollapsed(entry.key),
                  onSetFileDisplayMode: (mode) =>
                      widget.controller.setFileNodeDisplayMode(entry.key, mode),
                  onChangeFilePage: (
                    page, {
                    int? pageCount,
                    double? aspectRatio,
                  }) =>
                      widget.controller.setFileNodePreviewPage(
                    entry.key,
                    page,
                    pageCount: pageCount,
                    aspectRatio: aspectRatio,
                  ),
                  onOpenFileExternal: widget.onOpenFileNodeExternal == null
                      ? null
                      : () => widget.onOpenFileNodeExternal!(entry.key),
                  onOpenMediaLightbox: widget.onOpenMediaLightbox == null
                      ? null
                      : () => widget.onOpenMediaLightbox!(entry.key),
                  onRelocateMedia: widget.onRelocateNodeMedia == null
                      ? null
                      : () => widget.onRelocateNodeMedia!(entry.key),
                  onResolveOnlineFileBytes:
                      widget.controller.resolveOnlineFileBytesForNode,
                  onToggleChecklistItem: (itemId) => widget.controller
                      .toggleChecklistItem(entry.key, itemId),
                  onEditRichContent: widget.onEditRichNodeContent == null
                      ? null
                      : () => widget.onEditRichNodeContent!(entry.key),
                  onOpenLinkExternal: widget.onOpenLinkNodeExternal == null
                      ? null
                      : () => widget.onOpenLinkNodeExternal!(entry.key),
                  onCodeCopied: widget.onCodeCopied,
                  onDragStart: (globalPos) =>
                      _handleNodeDragStart(entry.key, globalPos),
                  onDragUpdate: (details) =>
                      _handleNodeDragUpdate(entry.key, details),
                  onDragEnd: () => _handleNodeDragEnd(entry.key),
                  onDragCancel: _handleNodeDragCancel,
                ),
                ),
              ),
          if (project.inkStrokes.isNotEmpty)
            Positioned.fill(
              child: RepaintBoundary(
                child: IgnorePointer(
                  child: ListenableBuilder(
                    listenable: Listenable.merge([widget.stylusController]),
                    builder: (context, _) => CustomPaint(
                      painter: MindInkLayerPainter(
                        strokes: project.inkStrokes,
                        layout: layout,
                        worldOrigin: worldOrigin,
                        rootNodeId: project.rootNodeId,
                        isDark: isDark,
                        visible: widget.stylusController?.inkVisible ?? true,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (widget.controller.editingNodeId != null &&
              layout.nodeRects.containsKey(widget.controller.editingNodeId!) &&
              project.nodes.containsKey(widget.controller.editingNodeId!))
            () {
              final editId = widget.controller.editingNodeId!;
              final editRect = layout.nodeRects[editId]!;
              return Positioned(
                key: ValueKey('node_$editId'),
                left: editRect.left - worldOrigin.dx,
                top: editRect.top - worldOrigin.dy,
                width: editRect.width,
                child: NodeCard(
                  node: project.nodes[editId]!,
                  depth: layout.depths[editId] ?? 0,
                  accentColor: NodePalette.resolveBranchColor(
                    project,
                    editId,
                    scheme.primary,
                    topBranchIndexMap: topBranchIndexMap,
                  ),
                  canvasStyle: cs,
                  numberLabel: layout.numberLabels[editId],
                  progress:
                      layout.taskProgressMap[editId] ?? TaskProgress.empty,
                  hiddenDescendantCount: project.nodes[editId]!.isCollapsed
                      ? widget.controller.countDescendants(editId)
                      : 0,
                  isSelected: widget.controller.isNodeSelected(editId),
                  isEditing: true,
                  editReplaceInitialText:
                      widget.controller.editingReplaceInitialText,
                  minEditHeight: editRect.height,
                  isDimmed: hasFocusFilter && !focusedIds.contains(editId),
                  isBeingDragged: false,
                  onTap: () {},
                  onDoubleTap: () {},
                  onToggleDone: () => widget.controller.toggleDone(editId),
                  onToggleCollapse: () =>
                      widget.controller.toggleCollapse(editId),
                  onToggleNoteExpanded: () {
                    if (cs.showAllNotes) {
                      widget.onEditNote(editId);
                    } else {
                      widget.controller.toggleNodeNoteExpanded(editId);
                    }
                  },
                  onCommitEdit: (value) =>
                      widget.controller.renameNode(editId, value),
                  onCancelEdit: widget.controller.stopEditing,
                  onCommitAndAddChild: (text) {
                    widget.controller.renameNode(editId, text);
                    widget.controller.addChildNode(editId, startEdit: true);
                  },
                  onAttachEditorHandlers: ({
                    applyInlineFormat,
                    commitAndAddChild,
                  }) =>
                      widget.viewportController.attachActiveEditorHandlers(
                    applyInlineFormat: applyInlineFormat,
                    commitAndAddChild: commitAndAddChild,
                  ),
                  onDetachEditorHandlers: ({
                    applyInlineFormat,
                    commitAndAddChild,
                  }) =>
                      widget.viewportController.detachActiveEditorHandlers(
                    applyInlineFormat: applyInlineFormat,
                    commitAndAddChild: commitAndAddChild,
                  ),
                  onAdjustFontSize: (delta) =>
                      widget.controller.adjustNodeFontSize(editId, delta),
                  onContextAction: (action) =>
                      _handleContextAction(editId, action),
                  onOpenContextMenu: (globalPos) =>
                      _openNodeContextMenu(editId, globalPos),
                  onTapHarness: widget.onTapHarnessChip == null
                      ? null
                      : () => widget.onTapHarnessChip!(editId),
                  onDragStart: (_) {},
                  onDragUpdate: (_) {},
                  onDragEnd: () {},
                  onDragCancel: () {},
                ),
              );
            }(),
          // 展开/折叠分支按钮独立渲染在画布外层 Stack（完整 30×28+ 命中盒，不再受 NodeCard 边界裁切导致外侧半边点不到）
          for (final entry in layout.nodeRects.entries)
            if (project.nodes.containsKey(entry.key) &&
                project.nodes[entry.key]!.hasChildren &&
                widget.controller.editingNodeId != entry.key &&
                !_draggingNodeIds.contains(entry.key))
              () {
                final node = project.nodes[entry.key]!;
                final rect = entry.value;
                final isOrg = cs.structure == MapStructure.orgChart;
                final expandLeft =
                    !node.isRoot && (layout.branchSides[entry.key] ?? 1) < 0;
                final hiddenCount = node.isCollapsed
                    ? widget.controller.countDescendants(entry.key)
                    : 0;
                final label = node.isCollapsed ? '+$hiddenCount' : '−';
                final visualW = node.isCollapsed
                    ? math.max(22.0, 12.0 + label.length * 7.0)
                    : 22.0;
                final outwardShift = (node.isCollapsed && !isOrg)
                    ? math.max(0.0, visualW * 0.5 - 4.0)
                    : 0.0;
                final anchorX = isOrg
                    ? rect.center.dx
                    : (expandLeft
                        ? rect.left - outwardShift
                        : rect.right + outwardShift);
                final anchorY = isOrg ? rect.bottom : rect.center.dy;
                final isTouchViewport =
                    MediaQuery.sizeOf(context).width < 600.0 ||
                        AetherTheme.modalityOf(context).hoverSuppressed;
                final hitW = node.isCollapsed
                    ? math.max(
                        isTouchViewport ? 44.0 : 30.0,
                        20.0 + label.length * 6.5,
                      )
                    : (isTouchViewport ? 44.0 : 30.0);
                final hitH = isTouchViewport ? 44.0 : 28.0;
                final accent = NodePalette.resolveBranchColor(
                  project,
                  entry.key,
                  scheme.primary,
                  topBranchIndexMap: topBranchIndexMap,
                );
                final dimmed =
                    hasFocusFilter && !effectiveFocusedIds.contains(entry.key);
                return Positioned(
                  key: ValueKey('collapse_btn_${entry.key}'),
                  left: anchorX - worldOrigin.dx - hitW * 0.5,
                  top: anchorY - worldOrigin.dy - hitH * 0.5,
                  width: hitW,
                  height: hitH,
                  child: Opacity(
                    opacity: dimmed ? 0.28 : 1.0,
                    child: ExMindTooltip(
                      message: node.isCollapsed ? '展开分支' : '折叠分支',
                      child: AetherTouchHitArea(
                        minHitSize: isTouchViewport ? 44.0 : 28.0,
                        hapticStyle: AetherHapticStyle.selection,
                        onTap: () =>
                            widget.controller.toggleCollapse(entry.key),
                        child: Center(
                          child: Container(
                            height: 22,
                            constraints: const BoxConstraints(minWidth: 22),
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: node.isCollapsed
                                  ? accent
                                  : (isDark
                                      ? scheme.surfaceContainerHighest
                                      : Colors.white),
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(
                                color: node.isCollapsed
                                    ? accent
                                    : scheme.outlineVariant,
                                width: 1.2,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.10),
                                  blurRadius: 4,
                                ),
                              ],
                            ),
                            child: Text(
                              label,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: node.isCollapsed
                                    ? Colors.white
                                    : scheme.onSurfaceVariant,
                                height: 1.0,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }(),
          // 拖拽跨分支联系线端点时的目标节点吸附高亮框
          if (_draggingRelCandidateNodeId != null &&
              layout.nodeRects.containsKey(_draggingRelCandidateNodeId!))
            () {
              final r = layout.nodeRects[_draggingRelCandidateNodeId!]!;
              return Positioned(
                left: r.left - worldOrigin.dx - 4,
                top: r.top - worldOrigin.dy - 4,
                width: r.width + 8,
                height: r.height + 8,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(
                        color: scheme.primary.withValues(alpha: 0.85),
                        width: 2.0,
                      ),
                    ),
                  ),
                ),
              );
            }(),
          // 画布查找命中高亮框（普通命中柔和琥珀环，当前聚焦命中加强外圈）
          if (searchHighlightIds.isNotEmpty)
            for (final hitId in searchHighlightIds)
              if (layout.nodeRects.containsKey(hitId))
                Positioned(
                  left: layout.nodeRects[hitId]!.left - worldOrigin.dx - 4,
                  top: layout.nodeRects[hitId]!.top - worldOrigin.dy - 4,
                  width: layout.nodeRects[hitId]!.width + 8,
                  height: layout.nodeRects[hitId]!.height + 8,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      key: ValueKey('search_hit_ring_$hitId'),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(
                          color: hitId == searchActiveId
                              ? const Color(0xFFD97706)
                              : const Color(0xFFF59E0B).withValues(alpha: 0.65),
                          width: hitId == searchActiveId ? 2.6 : 1.6,
                        ),
                      ),
                    ),
                  ),
                ),
          // 跨分支联系线（绘制于节点之上以便清晰穿行）
          if (resolvedRelationships.isNotEmpty)
            Positioned.fill(
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: ValueListenableBuilder<String?>(
                    valueListenable: _hoveredRelId,
                    builder: (context, hoveredId, _) {
                      final relsForPaint = hoveredId == null
                          ? resolvedRelationships
                          : <ResolvedRelationshipGeometry>[
                              for (final r in resolvedRelationships)
                                r.relationship.id == hoveredId
                                    ? r.copyWithHighlight(true)
                                    : r,
                            ];
                      return CustomPaint(
                        painter: MindRelationshipsPainter(
                          relationships: relsForPaint,
                          worldOrigin: worldOrigin,
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          // 外框标题交互胶囊（点击编辑标题、配色或删除）
          for (final b in resolvedBoundaries)
            Positioned(
              key: ValueKey('boundary_pill_${b.boundary.id}'),
              left: b.rect.left - worldOrigin.dx + 10,
              top: b.rect.top - worldOrigin.dy - 11,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _showAnnotationEditDialog(
                  dialogTitle: '编辑外框分组',
                  initialText: b.boundary.title,
                  initialColorHex: b.boundary.colorHex,
                  onSave: (title, hex) => widget.controller.updateBoundary(
                    b.boundary.id,
                    title: title,
                    colorHex: hex,
                    clearColor: hex == null,
                  ),
                  onDelete: () =>
                      widget.controller.deleteBoundary(b.boundary.id),
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2.5,
                  ),
                  decoration: BoxDecoration(
                    color: b.color,
                    borderRadius: BorderRadius.circular(6),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.12),
                        blurRadius: 4,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                  child: Text(
                    b.boundary.title,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                      height: 1.2,
                    ),
                  ),
                ),
              ),
            ),
          // 概要总结卡片（紧贴花括号尖端，点击编辑文字、配色或删除）
          for (final s in resolvedSummaries)
            Positioned(
              key: ValueKey('summary_card_${s.summary.id}'),
              left: s.isLeftSide
                  ? s.tipPoint.dx - worldOrigin.dx - 134
                  : s.tipPoint.dx - worldOrigin.dx + 8,
              top: s.tipPoint.dy - worldOrigin.dy - 17,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _showAnnotationEditDialog(
                  dialogTitle: '编辑分支概要',
                  initialText: s.summary.title,
                  initialColorHex: s.summary.colorHex,
                  onSave: (title, hex) => widget.controller.updateSummary(
                    s.summary.id,
                    title: title,
                    colorHex: hex,
                    clearColor: hex == null,
                  ),
                  onDelete: () =>
                      widget.controller.deleteSummary(s.summary.id),
                ),
                child: Container(
                  constraints: const BoxConstraints(
                    minWidth: 72,
                    maxWidth: 168,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF1F2430)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: s.color.withValues(alpha: 0.65),
                      width: 1.4,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: isDark ? 0.28 : 0.07,
                        ),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Text(
                    s.summary.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                      height: 1.25,
                    ),
                  ),
                ),
              ),
            ),
          // 联系线起止两端点拖拽手柄（支持沿卡片四周自定义接入方向，也支持拖至另一张卡片重新连接）
          for (final r in resolvedRelationships) ...[
            Positioned(
              key: ValueKey('rel_start_handle_${r.relationship.id}'),
              left: r.start.dx - worldOrigin.dx - 11,
              top: r.start.dy - worldOrigin.dy - 11,
              width: 22,
              height: 22,
              child: ExMindTooltip(
                message: '拖拽调整起点接入方向或改连其他卡片',
                child: MouseRegion(
                  cursor: _draggingRelId == r.relationship.id &&
                          _draggingRelPart == 'start'
                      ? SystemMouseCursors.grabbing
                      : SystemMouseCursors.grab,
                  onEnter: (_) => _hoveredRelId.value = r.relationship.id,
                  onExit: (_) {
                    if (_hoveredRelId.value == r.relationship.id) {
                      _hoveredRelId.value = null;
                    }
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanStart: (d) {
                      setState(() {
                        _draggingRelId = r.relationship.id;
                        _draggingRelPart = 'start';
                        _draggingRelSourceNodeId = r.relationship.sourceNodeId;
                        _draggingRelSourceAnchor = r.relationship.sourceAnchor;
                        _draggingRelFreeStartWorld = null;
                        _draggingRelCandidateNodeId = null;
                      });
                      _updateRelEndpointDrag(
                        rel: r.relationship,
                        isStart: true,
                        globalPosition: d.globalPosition,
                      );
                    },
                    onPanUpdate: (d) {
                      if (_draggingRelId != r.relationship.id ||
                          _draggingRelPart != 'start') {
                        return;
                      }
                      _updateRelEndpointDrag(
                        rel: r.relationship,
                        isStart: true,
                        globalPosition: d.globalPosition,
                      );
                    },
                    onPanEnd: (_) => _finishRelEndpointDrag(
                      rel: r.relationship,
                      isStart: true,
                    ),
                    onPanCancel: () => setState(_clearRelDragState),
                    child: Center(
                      child: ValueListenableBuilder<String?>(
                        valueListenable: _hoveredRelId,
                        builder: (context, hoveredId, _) {
                          final isHl = r.isHighlighted ||
                              hoveredId == r.relationship.id;
                          return AnimatedContainer(
                            duration: const Duration(milliseconds: 110),
                            width: isHl ? 12 : 9,
                            height: isHl ? 12 : 9,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isHl
                                  ? Colors.white
                                  : Colors.transparent,
                              border: isHl
                                  ? Border.all(color: r.color, width: 2.2)
                                  : null,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              key: ValueKey('rel_end_handle_${r.relationship.id}'),
              left: r.end.dx - worldOrigin.dx - 12,
              top: r.end.dy - worldOrigin.dy - 12,
              width: 24,
              height: 24,
              child: ExMindTooltip(
                message: '拖拽调整箭头接入方向或改连其他卡片',
                child: MouseRegion(
                  cursor: _draggingRelId == r.relationship.id &&
                          _draggingRelPart == 'end'
                      ? SystemMouseCursors.grabbing
                      : SystemMouseCursors.grab,
                  onEnter: (_) => _hoveredRelId.value = r.relationship.id,
                  onExit: (_) {
                    if (_hoveredRelId.value == r.relationship.id) {
                      _hoveredRelId.value = null;
                    }
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanStart: (d) {
                      setState(() {
                        _draggingRelId = r.relationship.id;
                        _draggingRelPart = 'end';
                        _draggingRelTargetNodeId = r.relationship.targetNodeId;
                        _draggingRelTargetAnchor = r.relationship.targetAnchor;
                        _draggingRelFreeEndWorld = null;
                        _draggingRelCandidateNodeId = null;
                      });
                      _updateRelEndpointDrag(
                        rel: r.relationship,
                        isStart: false,
                        globalPosition: d.globalPosition,
                      );
                    },
                    onPanUpdate: (d) {
                      if (_draggingRelId != r.relationship.id ||
                          _draggingRelPart != 'end') {
                        return;
                      }
                      _updateRelEndpointDrag(
                        rel: r.relationship,
                        isStart: false,
                        globalPosition: d.globalPosition,
                      );
                    },
                    onPanEnd: (_) => _finishRelEndpointDrag(
                      rel: r.relationship,
                      isStart: false,
                    ),
                    onPanCancel: () => setState(_clearRelDragState),
                    child: Center(
                      child: ValueListenableBuilder<String?>(
                        valueListenable: _hoveredRelId,
                        builder: (context, hoveredId, _) {
                          final isHl = r.isHighlighted ||
                              hoveredId == r.relationship.id;
                          return AnimatedContainer(
                            duration: const Duration(milliseconds: 110),
                            width: isHl ? 13 : 10,
                            height: isHl ? 13 : 10,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isHl
                                  ? r.color.withValues(alpha: 0.22)
                                  : Colors.transparent,
                              border: isHl
                                  ? Border.all(color: r.color, width: 1.8)
                                  : null,
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
          // 联系线中点标签与拖拽调弧度手柄（点击编辑/删除，拖拽平滑调整弧度）
          for (final r in resolvedRelationships)
            Positioned(
              key: ValueKey('rel_pill_${r.relationship.id}'),
              left: r.midpoint.dx - worldOrigin.dx - 44,
              top: r.midpoint.dy - worldOrigin.dy - 13,
              width: 88,
              child: Center(
                child: MouseRegion(
                  cursor: SystemMouseCursors.grab,
                  onEnter: (_) => _hoveredRelId.value = r.relationship.id,
                  onExit: (_) {
                    if (_hoveredRelId.value == r.relationship.id) {
                      _hoveredRelId.value = null;
                    }
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _showAnnotationEditDialog(
                      dialogTitle: '编辑跨分支联系线',
                      initialText: r.relationship.label,
                      initialColorHex: r.relationship.colorHex,
                      onSave: (label, hex) =>
                          widget.controller.updateRelationship(
                        r.relationship.id,
                        label: label,
                        colorHex: hex,
                        clearColor: hex == null,
                      ),
                      onDelete: () => widget.controller
                          .deleteRelationship(r.relationship.id),
                    ),
                    onPanStart: (d) {
                      _draggingRelId = r.relationship.id;
                      _draggingRelPart = 'control';
                      _draggingRelBaseOffset = r.relationship.controlOffset;
                      _draggingRelLiveOffset = r.relationship.controlOffset;
                      _draggingRelStartGlobal = d.globalPosition;
                    },
                    onPanUpdate: (d) {
                      if (_draggingRelId != r.relationship.id ||
                          _draggingRelPart != 'control' ||
                          _draggingRelStartGlobal == null ||
                          _draggingRelBaseOffset == null) {
                        return;
                      }
                      final deltaWorld =
                          (d.globalPosition - _draggingRelStartGlobal!) /
                              _scale;
                      // 中点位移量 × 2 对应贝塞尔控制点位移，跟手度 1:1
                      setState(() {
                        _draggingRelLiveOffset =
                            _draggingRelBaseOffset! + deltaWorld * 2.0;
                      });
                    },
                    onPanEnd: (_) {
                      final relId = _draggingRelId;
                      final live = _draggingRelLiveOffset;
                      setState(_clearRelDragState);
                      if (relId != null && live != null) {
                        widget.controller.updateRelationship(
                          relId,
                          controlOffset: live,
                        );
                      }
                    },
                    onPanCancel: () => setState(_clearRelDragState),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF1F2430).withValues(alpha: 0.94)
                            : Colors.white.withValues(alpha: 0.96),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: r.color.withValues(alpha: 0.72),
                          width: 1.2,
                        ),
                      ),
                      child: Text(
                        r.relationship.label.isEmpty
                            ? '联系'
                            : r.relationship.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: r.color,
                          height: 1.2,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      ),
    );

    final gridLayer = cs.showGrid
        ? RepaintBoundary(
            child: CanvasDotGridLayer(
              camera: _camera,
              dotColor: (canvasBg.computeLuminance() < 0.45
                      ? Colors.white
                      : Colors.black)
                  .withValues(alpha: isDark ? 0.13 : 0.12),
              devicePixelRatio: dpr,
            ),
          )
        : const SizedBox.expand();

    final canvasContent = Listener(
      onPointerSignal: (event) {
        if (event is PointerScrollEvent) {
          final factor = event.scrollDelta.dy < 0 ? 1.1 : 1 / 1.1;
          _setScale(_scale * factor, event.localPosition);
        } else if (event is PointerScaleEvent) {
          _setScale(_scale * event.scale, event.localPosition);
        }
      },
      onPointerPanZoomStart: (event) {
        _trackpadBaseScale = _scale;
      },
      onPointerPanZoomUpdate: (event) {
        if (event.localPanDelta != Offset.zero) {
          _camera.panBy(event.localPanDelta);
        }
        if ((event.scale - 1.0).abs() > 0.001) {
          _setScale(_trackpadBaseScale * event.scale, event.localPosition);
        }
      },
      onPointerPanZoomEnd: (_) {
        _trackpadBaseScale = _scale;
      },
      onPointerDown: (event) {
        if (_startPen(event)) return;
        _blankDragKind = event.kind;
        if (_isAddingRelationship) {
          _connectPointerLocal.value = event.localPosition;
          _connectHoverTargetId.value =
              _hitTestRelationshipTarget(event.localPosition);
        }
        if (_isTouchLike(event.kind)) return;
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
      onPointerHover: (event) {
        _hoverPen(event);
        if (_isAddingRelationship) {
          _connectPointerLocal.value = event.localPosition;
          _connectHoverTargetId.value =
              _hitTestRelationshipTarget(event.localPosition);
        } else if (_isConnectingToParent && !_isConnectDragging) {
          _connectPointerLocal.value = event.localPosition;
          _connectHoverTargetId.value =
              _hitTestConnectTarget(event.localPosition);
        }
      },
      onPointerMove: (event) {
        if (_isFingerTouch(event.kind) && _isPalmRejected) return;
        final gesture = _gesture;
        if (gesture != null && gesture.pointer == event.pointer) {
          _samplePen(gesture, event);
          return;
        }
        if (event.kind == PointerDeviceKind.touch &&
            _activeTouchPointers.containsKey(event.pointer)) {
          _activeTouchPointers[event.pointer] = event.localPosition;
          if (_isMultiTouchActive && _activeTouchPointers.length >= 2) {
            _updateMultiTouchPinch();
            return;
          }
        }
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
        _endPen(event);
        if (event.kind == PointerDeviceKind.touch) {
          _handleTouchPointerUpOrCancel(event.pointer);
        }
        if (_panPointerId == event.pointer) {
          _panPointerId = null;
          _panButtons = 0;
          _panStartLocal = null;
          _lastPanLocal = null;
          _isCanvasPanning.value = false;
        }
      },
      onPointerCancel: (event) {
        _endPen(event);
        if (event.kind == PointerDeviceKind.touch) {
          _handleTouchPointerUpOrCancel(event.pointer);
        }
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
          onExit: (_) => _hoverPen(null),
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
              // 空白画布交互：
              // - 鼠标：单击取消选中，双击新建自由主题，左键拖动框选，右键短按弹画布菜单/长拖平移；
              // - 触控：单指拖动平移画布，双指捏合缩放，双击新建自由主题，长按弹出画布菜单。
              Positioned(
                left: 0,
                top: 0,
                width: 0,
                height: 0,
                child: IgnorePointer(
                  child: AetherMenu(
                    controller: _nodeMenuController,
                    width: 256,
                    adaptToMobileSheet: true,
                    onChanged: _handleNodeMenuChanged,
                    items: _nodeMenuItems,
                    trigger: (_, _) => const SizedBox.shrink(),
                  ),
                ),
              ),
              Positioned.fill(
                child: AetherMenu(
                  controller: _blankMenuController,
                  adaptToMobileSheet: true,
                  onChanged: _handleBlankMenuChanged,
                  items: _buildBlankContextMenuItems(),
                  trigger: (_, _) => GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (details) {
                      if (_isFingerTouch(details.kind) && _isPalmRejected) return;
                      _marqueeStartLocal = null;
                      _isBlankTouchPanning = false;
                      if (_isAddingRelationship) {
                        final edgeHit = _hitTestRelationshipTarget(
                          details.localPosition,
                        );
                        if (edgeHit != null) {
                          _completeAddRelationship(
                            edgeHit,
                            pointerLocal: details.localPosition,
                          );
                        } else {
                          _cancelAddRelationship();
                        }
                        return;
                      }
                      if (_isConnectingToParent) {
                        _cancelConnectToParent();
                        return;
                      }
                      if (_isMultiTouchActive || _suppressTouchAfterPinch) {
                        return;
                      }
                      if (widget.controller.isEditing) {
                        FocusManager.instance.primaryFocus?.unfocus();
                      }
                      // 优先检测是否直接点中某条分支连线：命中则选中连线并弹出连线样式条
                      final worldTap =
                          (details.localPosition - _panOffset) / _scale;
                      final hitEdge = MindMapEdgePainter.hitTestEdge(
                        _latestLayout.edges,
                        worldTap,
                        tolerance: 12.0 / _scale,
                      );
                      if (hitEdge != null &&
                          project.nodes.containsKey(hitEdge.childId)) {
                        _lastBlankTapAt = null;
                        _lastBlankTapLocal = null;
                        widget.controller.clearSelection();
                        _setSelectedEdgeChildId(hitEdge.childId);
                        return;
                      }
                      if (_selectedEdgeChildId != null) {
                        _setSelectedEdgeChildId(null);
                      }
                      final now = DateTime.now();
                      final prevAt = _lastBlankTapAt;
                      final prevLocal = _lastBlankTapLocal;
                      final doubleTapTolerance =
                          _isTouchLike(details.kind) ? 24.0 : 14.0;
                      if (prevAt != null &&
                          prevLocal != null &&
                          now.difference(prevAt) <= _blankDoubleTapThreshold &&
                          (details.localPosition - prevLocal).distance <=
                              doubleTapTolerance) {
                        _lastBlankTapAt = null;
                        _lastBlankTapLocal = null;
                        widget.controller.addFloatingNodeAt(
                          _viewportToRelativeToRoot(details.localPosition),
                        );
                        return;
                      }
                      _lastBlankTapAt = now;
                      _lastBlankTapLocal = details.localPosition;
                      widget.controller.clearSelection();
                    },
                    onLongPressStart: (details) {
                      if (_isFingerTouch(_blankDragKind) && _isPalmRejected) return;
                      if (_isMultiTouchActive || _suppressTouchAfterPinch) {
                        return;
                      }
                      if (widget.controller.isEditing) {
                        FocusManager.instance.primaryFocus?.unfocus();
                      }
                      HapticFeedback.selectionClick();
                      _blankMenuRelativeToRoot =
                          _viewportToRelativeToRoot(details.localPosition);
                      _blankMenuController.openAt(details.globalPosition);
                    },
                    onSecondaryTapDown: (details) {
                      _blankSecondaryDownGlobal = details.globalPosition;
                    },
                    onSecondaryTapUp: (details) {
                      final downPos = _blankSecondaryDownGlobal;
                      _blankSecondaryDownGlobal = null;
                      if (downPos != null &&
                          (details.globalPosition - downPos).distance >= 6.0) {
                        return;
                      }
                      if (widget.controller.isEditing) {
                        FocusManager.instance.primaryFocus?.unfocus();
                      }
                      _blankMenuRelativeToRoot =
                          _viewportToRelativeToRoot(details.localPosition);
                      _blankMenuController.openAt(details.globalPosition);
                    },
                    onPanDown: (details) {
                      _marqueeStartLocal = details.localPosition;
                      _blankTouchLastLocal = details.localPosition;
                      _isBlankTouchPanning = false;
                    },
                    onPanStart: (details) {
                      if (_isMultiTouchActive || _suppressTouchAfterPinch) {
                        return;
                      }
                      final kind = details.kind ?? _blankDragKind;
                      if (_isStylusKind(kind)) return;
                      if (_isFingerTouch(kind)) {
                        if (_isPalmRejected) return;
                        _isBlankTouchPanning = true;
                        _isCanvasPanning.value = true;
                        final prev =
                            _blankTouchLastLocal ?? details.localPosition;
                        final initialDelta = details.localPosition - prev;
                        _blankTouchLastLocal = details.localPosition;
                        if (initialDelta != Offset.zero) {
                          _camera.panBy(initialDelta);
                        }
                        return;
                      }
                      _beginMarquee(
                        _marqueeStartLocal ?? details.localPosition,
                        details.localPosition,
                      );
                    },
                    onPanUpdate: (details) {
                      if (_isStylusKind(_blankDragKind) ||
                          (_isFingerTouch(_blankDragKind) && _isPalmRejected)) {
                        return;
                      }
                      if (_isMultiTouchActive || _suppressTouchAfterPinch) {
                        return;
                      }
                      if (_isBlankTouchPanning) {
                        final prev =
                            _blankTouchLastLocal ?? details.localPosition;
                        final delta = details.localPosition - prev;
                        _blankTouchLastLocal = details.localPosition;
                        if (delta != Offset.zero) {
                          _camera.panBy(delta);
                        }
                        return;
                      }
                      _updateMarquee(details.localPosition);
                    },
                    onPanEnd: (_) {
                      _blankTouchLastLocal = null;
                      if (_isBlankTouchPanning) {
                        _isBlankTouchPanning = false;
                        _isCanvasPanning.value = false;
                        return;
                      }
                      _endMarquee();
                    },
                    onPanCancel: () {
                      _blankTouchLastLocal = null;
                      if (_isBlankTouchPanning) {
                        _isBlankTouchPanning = false;
                        _isCanvasPanning.value = false;
                      }
                      _endMarquee();
                    },
                    child: gridLayer,
                  ),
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
              // 自由排版拖动独立 GPU 图层：拖动全程仅更新 Transform.translate 与局部动态连线，零整页重建零重排
              if (_freeDragSubtreeIds.isNotEmpty) ...[
                Positioned.fill(
                  key: const ValueKey('free_drag_live_edges_layer'),
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _FreeDragLiveEdgesPainter(
                        camera: _camera,
                        deltaListenable: _freeDragLiveWorldDelta,
                        edges: layout.edges
                            .where(
                              (e) =>
                                  _freeDragSubtreeIds.contains(e.childId) ||
                                  _freeDragSubtreeIds.contains(e.parentId),
                            )
                            .toList(growable: false),
                        movingIds: _freeDragSubtreeIds,
                        edgeColor: scheme.outline,
                        activeEdgeColor: scheme.primary,
                        selectedPathIds: selectedPathIds,
                        focusedIds: effectiveFocusedIds,
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  key: const ValueKey('free_drag_live_nodes_layer'),
                  child: IgnorePointer(
                    child: ListenableBuilder(
                      listenable: _camera,
                      child: ValueListenableBuilder<Offset>(
                        valueListenable: _freeDragLiveWorldDelta,
                        child: RepaintBoundary(
                          child: SizedBox(
                            width: math.max(1.0, contentBounds.width),
                            height: math.max(1.0, contentBounds.height),
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                for (final id in _freeDragSubtreeIds)
                                  if (project.nodes.containsKey(id) &&
                                      layout.nodeRects.containsKey(id))
                                    Positioned(
                                      key: ValueKey('drag_mirror_$id'),
                                      left: layout.nodeRects[id]!.left -
                                          worldOrigin.dx,
                                      top: layout.nodeRects[id]!.top -
                                          worldOrigin.dy,
                                      width: layout.nodeRects[id]!.width,
                                      height: layout.nodeRects[id]!.height,
                                      child: NodeCard(
                                        node: project.nodes[id]!,
                                        depth: layout.depths[id] ?? 0,
                                        accentColor:
                                            NodePalette.resolveBranchColor(
                                          project,
                                          id,
                                          scheme.primary,
                                          topBranchIndexMap: topBranchIndexMap,
                                        ),
                                        canvasStyle: cs,
                                        numberLabel: layout.numberLabels[id],
                                        progress: layout.taskProgressMap[id] ??
                                            TaskProgress.empty,
                                        hiddenDescendantCount: project
                                                .nodes[id]!.isCollapsed
                                            ? widget.controller
                                                .countDescendants(id)
                                            : 0,
                                        isSelected:
                                            widget.controller.isNodeSelected(id),
                                        selectedCount:
                                            widget.controller.selectedCount,
                                        isEditing: false,
                                        isDimmed: hasFocusFilter &&
                                            !effectiveFocusedIds.contains(id),
                                        isBeingDragged: true,
                                        isPendingAi: widget.controller
                                            .isPendingAiNode(id),
                                        isPendingAiKept: widget.controller
                                            .isPendingAiNodeKept(id),
                                        hasCopiedStyle: widget
                                            .controller.hasCopiedNodeStyle,
                                        expandLeft: !project.nodes[id]!.isRoot &&
                                            (layout.branchSides[id] ?? 1) < 0,
                                        onTap: () {},
                                        onDoubleTap: () {},
                                        onToggleDone: () {},
                                        onToggleCollapse: () {},
                                        onToggleNoteExpanded: () {},
                                        onCommitEdit: (_) {},
                                        onCancelEdit: () {},
                                        onContextAction: (_) {},
                                        onOpenContextMenu: (_) {},
                                        onDragStart: (_) {},
                                        onDragUpdate: (_) {},
                                        onDragEnd: () {},
                                        onDragCancel: () {},
                                      ),
                                    ),
                              ],
                            ),
                          ),
                        ),
                        builder: (context, delta, mirror) => Transform.translate(
                          offset: delta,
                          child: mirror,
                        ),
                      ),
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
                ),
              ],
              // 自动排版拖拽落点高亮独立层（零 worldScene 重绘、零节点树重建）
              Positioned.fill(
                key: const ValueKey('auto_drag_drop_overlay_layer'),
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _AutoDragDropOverlayPainter(
                      camera: _camera,
                      dragStateListenable: _autoDragOverlay,
                      accentColor: scheme.primary,
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: RepaintBoundary(
                  child: IgnorePointer(
                    child: ListenableBuilder(
                      listenable: _camera,
                      builder: (context, _) => ValueListenableBuilder<ActiveStylusOverlay>(
                        valueListenable: _stylusOverlayNotifier,
                        builder: (context, overlay, _) => CustomPaint(
                          painter: ActiveStylusOverlayPainter(
                            overlay: overlay,
                            isDark: isDark,
                            accentColor: scheme.primary,
                            cameraPan: _panOffset,
                            cameraScale: _scale,
                            rootCenterWorld: rootRect?.center ?? Offset.zero,
                            nodeRects: layout.nodeRects,
                          ),
                          child: _relationshipCandidate(overlay, scheme.primary),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              // AI / MCP 画布协作动效独立 GPU 覆盖层（零重排、零 worldScene 重绘）
              Positioned.fill(
                key: const ValueKey('ai_canvas_effects_layer'),
                child: AiCanvasEffectsLayer(
                  controller: widget.controller,
                  camera: _camera,
                  layout: layout,
                  project: project,
                  viewportSize: _viewportSize,
                  topSafeClearance: widget.topSafeClearance,
                  onJumpToNode: _centerOnNode,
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
              // 8 方向边框/角落无闪烁虚线缩放预览层（60fps 纯 GPU 虚线框 + 实时像素标签，拖动期间零重排零重载）
              Positioned.fill(
                key: const ValueKey('resize_ghost_preview_layer'),
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _ResizeGhostPreviewPainter(
                      camera: _camera,
                      rectListenable: _resizePreviewWorldRect,
                      labelListenable: _resizePreviewLabel,
                      color: scheme.primary,
                    ),
                  ),
                ),
              ),
              // 自由节点「连接到上一级」/「添加跨分支联系线」实时弹性连线预览与目标吸附高亮层（60fps 纯 CustomPaint，零节点重建）
              if (_isConnectingToParent || _isAddingRelationship)
                Positioned.fill(
                  key: const ValueKey('connect_parent_preview_layer'),
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _ConnectParentPreviewPainter(
                        camera: _camera,
                        pointerListenable: _connectPointerLocal,
                        hoverTargetListenable: _connectHoverTargetId,
                        sourceNodeIds: _isAddingRelationship
                            ? <String>[_relationshipSourceId!]
                            : _connectingNodeIds,
                        nodeRects: layout.nodeRects,
                        color: scheme.primary,
                        isRelationshipMode: _isAddingRelationship,
                      ),
                    ),
                  ),
                ),
              // 选中单个节点旁边的悬浮“+”与自由节点「连接到上一级」手柄（拖拽连线手柄期间保持挂载以完整接收松手事件）
              if (widget.controller.selectedCount == 1 &&
                  selectedNode != null &&
                  selectedRect != null &&
                  !widget.controller.isEditing &&
                  _draggingNodeId == null &&
                  (!_isConnectingToParent || _isConnectDragging))
                Positioned.fill(
                  key: const ValueKey('quick_actions_overlay_layer'),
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
              // 跨分支联系线拾取模式顶部轻提示条
              if (_isAddingRelationship)
                Positioned(
                  top: 66,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Container(
                      key: const ValueKey('relationship_pick_banner'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF1F2430).withValues(alpha: 0.94)
                            : Colors.white.withValues(alpha: 0.96),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: scheme.primary.withValues(alpha: 0.35),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black
                                .withValues(alpha: isDark ? 0.32 : 0.10),
                            blurRadius: 14,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ExMindGlyphIcon(
                            ExMindGlyph.nodeRelationship,
                            size: 15,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 7),
                          Text(
                            '移至目标卡片任意边（上/下/左/右）点击连接，已连线两端也可直接拖拽调整',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              color: scheme.onSurface,
                            ),
                          ),
                          const SizedBox(width: 10),
                          GestureDetector(
                            key: const ValueKey('cancel_relationship_btn'),
                            behavior: HitTestBehavior.opaque,
                            onTap: _cancelAddRelationship,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2.5,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.onSurface
                                    .withValues(alpha: isDark ? 0.10 : 0.07),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '取消 (Esc)',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              // 自由节点连线拾取模式顶部轻提示条（支持点选取消，触控与键鼠均友好）
              if (_isConnectingToParent)
                Positioned(
                  top: 66,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Container(
                      key: const ValueKey('connect_parent_banner'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF1F2430).withValues(alpha: 0.94)
                            : Colors.white.withValues(alpha: 0.96),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: scheme.primary.withValues(alpha: 0.35),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black
                                .withValues(alpha: isDark ? 0.32 : 0.10),
                            blurRadius: 14,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ExMindGlyphIcon(
                            ExMindGlyph.connectParent,
                            size: 15,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 7),
                          Text(
                            _isConnectDragging
                                ? '拖向目标节点松手即可设为上一级'
                                : (_connectingNodeIds.length > 1
                                    ? '点击目标节点，将 ${_connectingNodeIds.length} 个自由节点连接到其下方'
                                    : '点击画布中任意目标节点，将其设为上一级'),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              color: scheme.onSurface,
                            ),
                          ),
                          const SizedBox(width: 10),
                          GestureDetector(
                            key: const ValueKey('cancel_connect_parent_btn'),
                            behavior: HitTestBehavior.opaque,
                            onTap: _cancelConnectToParent,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2.5,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.onSurface
                                    .withValues(alpha: isDark ? 0.10 : 0.07),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '取消 (Esc)',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              // 桌面外部文件/图片拖入高亮与落点提示层（纯 ValueNotifier 驱动，零整树重建）
              Positioned.fill(
                key: const ValueKey('external_drop_overlay_layer'),
                child: IgnorePointer(
                  child: ValueListenableBuilder<bool>(
                    valueListenable: _isExternalFileDragging,
                    builder: (context, dragging, _) {
                      if (!dragging) return const SizedBox.shrink();
                      return Stack(
                        children: [
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _ExternalDropTargetPainter(
                                camera: _camera,
                                pointerListenable: _externalDropLocal,
                                hoverNodeListenable: _externalDropHoverNodeId,
                                nodeRects: layout.nodeRects,
                                color: scheme.primary,
                              ),
                            ),
                          ),
                          Positioned(
                            top: 66,
                            left: 0,
                            right: 0,
                            child: Center(
                              child: ValueListenableBuilder<String?>(
                                valueListenable: _externalDropHoverNodeId,
                                builder: (context, hoverId, _) {
                                  final hoverTitle = hoverId == null
                                      ? null
                                      : project.nodes[hoverId]?.title
                                          .replaceAll('\n', ' ')
                                          .trim();
                                  return Container(
                                    key: const ValueKey('external_drop_banner'),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 7,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? const Color(0xFF1F2430)
                                              .withValues(alpha: 0.94)
                                          : Colors.white
                                              .withValues(alpha: 0.96),
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: scheme.primary
                                            .withValues(alpha: 0.42),
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withValues(
                                            alpha: isDark ? 0.34 : 0.10,
                                          ),
                                          blurRadius: 14,
                                          offset: const Offset(0, 4),
                                        ),
                                      ],
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        AetherIcon(
                                          AetherIcons.attachFile,
                                          size: 14,
                                          color: scheme.primary,
                                        ),
                                        const SizedBox(width: 7),
                                        Text(
                                          hoverTitle != null &&
                                                  hoverTitle.isNotEmpty
                                              ? '松手将文件添加为「$hoverTitle」的子节点'
                                              : '松手在此处创建独立图片 / 文件节点',
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w500,
                                            color: scheme.onSurface,
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
              // 7. 节点上方快捷编辑栏（选中节点且非编辑/拖拽/连线状态时自动弹出，智能防裁切；手机端改由底部上下文拇指栏承载）
              if (!widget.hideFloatingQuickBars &&
                  selectedNode != null &&
                  selectedRect != null &&
                  !widget.controller.isEditing &&
                  _draggingNodeId == null &&
                  _resizingNodeId == null &&
                  !_isConnectingToParent &&
                  !_isAddingRelationship &&
                  _selectedEdgeChildId == null &&
                  !_viewportSize.isEmpty)
                Positioned.fill(
                  key: const ValueKey('node_quick_bar_layer'),
                  child: ListenableBuilder(
                    listenable: _camera,
                    builder: (context, _) {
                      final capsuleReserve = selectedNode.harness != null
                          ? TreeLayoutEngine.harnessCapsuleReserve
                          : 0.0;
                      final nodeCenterX =
                          selectedRect.center.dx * _scale + _panOffset.dx;
                      final nodeTopY =
                          selectedRect.top * _scale + _panOffset.dy;
                      final nodeBottomY =
                          (selectedRect.bottom - capsuleReserve) * _scale +
                              _panOffset.dy;

                      const double barH = 36.0;
                      final barMaxW =
                          math.max(220.0, _viewportSize.width - 24.0);
                      final effectiveBarW = math.min(360.0, barMaxW);
                      final maxLeft = math.max(
                        12.0,
                        _viewportSize.width - effectiveBarW - 12.0,
                      );
                      final left = (nodeCenterX - effectiveBarW * 0.5)
                          .clamp(12.0, maxLeft)
                          .toDouble();
                      final minTop = math.max(56.0, widget.topSafeClearance);
                      final maxTop = math.max(
                        minTop,
                        _viewportSize.height -
                            widget.bottomSafeClearance -
                            barH,
                      );
                      final preferredTop = nodeTopY - barH - 16.0;
                      final bool flipBelow = preferredTop < minTop;
                      final double top = flipBelow
                          ? (nodeBottomY + 24.0)
                              .clamp(minTop, maxTop)
                              .toDouble()
                          : preferredTop.clamp(minTop, maxTop).toDouble();
                      final availMaxW = math.min(
                        barMaxW,
                        math.max(220.0, _viewportSize.width - left - 12.0),
                      );

                      return Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned(
                            left: left,
                            top: top,
                            child: TweenAnimationBuilder<double>(
                              key: ValueKey('node_qb_anim_${selectedNode.id}'),
                              tween: Tween<double>(begin: 0.0, end: 1.0),
                              duration: AetherTheme.motionOf(context).reduceMotion
                                  ? Duration.zero
                                  : const Duration(milliseconds: 140),
                              curve: Curves.easeOutCubic,
                              builder: (ctx, t, child) => Opacity(
                                opacity: t,
                                child: Transform.translate(
                                  offset: Offset(0, (1.0 - t) * 4.0),
                                  child: Transform.scale(
                                    scale: 0.97 + 0.03 * t,
                                    child: child,
                                  ),
                                ),
                              ),
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: availMaxW,
                                ),
                                child: KeyedSubtree(
                                  key: _quickBarKey,
                                  child: CanvasNodeQuickBar(
                                node: selectedNode,
                                selectedCount: widget.controller.selectedCount,
                                onAddChild: () =>
                                    widget.controller.addChildNode(selectedNode.id),
                                onToggleTask: () =>
                                    widget.controller.toggleTask(selectedNode.id),
                                onToggleDeliverable: () => widget.controller
                                    .toggleDeliverable(selectedNode.id),
                                onToggleFormat: (fmt) => widget.controller
                                    .toggleNodeMarkdownFormat(selectedNode.id, fmt),
                                onApplyQuickFill: (hex) => widget.controller
                                    .updateNodeStyle(
                                  selectedNode.id,
                                  (s) => s.copyWith(
                                    fillMode: hex == null
                                        ? null
                                        : NodeFillMode.solid,
                                    fillColorHex: hex,
                                  ),
                                ),
                                onApplyShape: (shape) => widget.controller
                                    .updateNodeStyle(
                                  selectedNode.id,
                                  (s) => s.copyWith(shape: shape),
                                ),
                                onToggleContentCollapse:
                                    selectedNode.supportsContentCollapse
                                        ? () => widget.controller
                                            .toggleNodeContentCollapsed(
                                              selectedNode.id,
                                            )
                                        : null,
                                onAddRelationship: () =>
                                    _startAddRelationship(selectedNode.id),
                                onAddBoundary: () {
                                  final targets =
                                      widget.controller.selectedCount > 1
                                          ? widget.controller.selectedNodeIds
                                          : <String>[selectedNode.id];
                                  widget.controller.addBoundaryForNodes(targets);
                                },
                                onEditNote: () =>
                                    widget.onEditNote(selectedNode.id),
                              onOpenStylePanel: () =>
                                  widget.onEditStyle(selectedNode.id),
                            ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              // 7.5 选中分支连线时的悬浮样式调节条（线型 / 粗细 / 终点箭头 / 颜色 / 断连 / 重置；手机端由底部上下文栏承载）
              if (!widget.hideFloatingQuickBars &&
                  _selectedEdgeChildId != null &&
                  project.nodes.containsKey(_selectedEdgeChildId!) &&
                  !_viewportSize.isEmpty)
                () {
                  LayoutEdge? activeEdge;
                  for (final e in layout.edges) {
                    if (e.childId == _selectedEdgeChildId) {
                      activeEdge = e;
                      break;
                    }
                  }
                  if (activeEdge == null) return const SizedBox.shrink();
                  final edgeChild = project.nodes[_selectedEdgeChildId!]!;
                  final midWorld = MindMapEdgePainter.edgeMidpoint(activeEdge);
                  return Positioned.fill(
                    key: const ValueKey('edge_quick_bar_layer'),
                    child: ListenableBuilder(
                      listenable: _camera,
                      builder: (context, _) {
                        final midVp = Offset(
                          midWorld.dx * _scale + _panOffset.dx,
                          midWorld.dy * _scale + _panOffset.dy,
                        );
                        const double barH = 36.0;
                        final barMaxW =
                            math.max(220.0, _viewportSize.width - 24.0);
                        final effectiveW = math.min(460.0, barMaxW);
                        final maxLeft = math.max(
                          12.0,
                          _viewportSize.width - effectiveW - 12.0,
                        );
                        final left = (midVp.dx - effectiveW * 0.5)
                            .clamp(12.0, maxLeft)
                            .toDouble();
                        final minTop = math.max(56.0, widget.topSafeClearance);
                        final maxTop = math.max(
                          minTop,
                          _viewportSize.height -
                              widget.bottomSafeClearance -
                              barH,
                        );
                        final top = (midVp.dy - 54.0)
                            .clamp(minTop, maxTop)
                            .toDouble();
                        final availMaxW = math.min(
                          barMaxW,
                          math.max(220.0, _viewportSize.width - left - 12.0),
                        );
                        return Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Positioned(
                              left: left,
                              top: top,
                              child: TweenAnimationBuilder<double>(
                                key: ValueKey('edge_qb_anim_${edgeChild.id}'),
                                tween: Tween<double>(begin: 0.0, end: 1.0),
                                duration:
                                    AetherTheme.motionOf(context).reduceMotion
                                        ? Duration.zero
                                        : const Duration(milliseconds: 140),
                                curve: Curves.easeOutCubic,
                                builder: (ctx, t, child) => Opacity(
                                  opacity: t,
                                  child: Transform.translate(
                                    offset: Offset(0, (1.0 - t) * 4.0),
                                    child: Transform.scale(
                                      scale: 0.97 + 0.03 * t,
                                      child: child,
                                    ),
                                  ),
                                ),
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: availMaxW,
                                  ),
                                  child: CanvasEdgeQuickBar(
                                    childNode: edgeChild,
                                    canvasStyle: cs,
                                    onChangeEdgeStyle: (style) => widget
                                        .controller
                                        .updateNodeStyle(
                                      edgeChild.id,
                                      (s) => s.copyWith(edgeStyle: style),
                                    ),
                                    onChangeWeight: (weight) => widget
                                        .controller
                                        .updateNodeStyle(
                                      edgeChild.id,
                                      (s) =>
                                          s.copyWith(branchLineWeight: weight),
                                    ),
                                    onChangeEndpoint: (ep) => widget.controller
                                        .updateNodeStyle(
                                      edgeChild.id,
                                      (s) => s.copyWith(branchEndpoint: ep),
                                    ),
                                    onChangeColor: (hex) => widget.controller
                                        .updateNodeStyle(
                                      edgeChild.id,
                                      (s) => s.copyWith(branchColorHex: hex),
                                    ),
                                    onDetach: () {
                                      final cid = edgeChild.id;
                                      _setSelectedEdgeChildId(null);
                                      _detachFromParent(cid);
                                    },
                                    onResetEdgeStyle: () => widget.controller
                                        .updateNodeStyle(
                                      edgeChild.id,
                                      (s) => s.copyWith(
                                        edgeStyle: null,
                                        branchLineWeight: null,
                                        branchEndpoint: null,
                                        branchColorHex: null,
                                      ),
                                    ),
                                    onClose: _clearEdgeSelection,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  );
                }(),
              // 7.9 AI 新节点审阅浮条（接受全部 / 仅保留勾选节点 / 全部拒绝）
              if (widget.controller.pendingAiReview != null)
                () {
                  final review = widget.controller.pendingAiReview!;
                  final aetherColors = AetherTheme.colorsOf(context);
                  return Positioned(
                    left: 16,
                    right: 16,
                    bottom: widget.bottomSafeClearance + 10,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 680),
                        child: AetherCard(
                          key: const ValueKey('ai_pending_review_bar'),
                          variant: AetherCardVariant.elevated,
                          compact: true,
                          magneticHover: false,
                          elevateOnHover: false,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          child: Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                spacing: 8,
                                children: [
                                  AetherIcon(
                                    AetherIcons.autoAwesome,
                                    size: 16,
                                    color: aetherColors.primary,
                                  ),
                                  Flexible(
                                    child: Text(
                                      '${review.summary}（已选 ${review.keptCount}/${review.totalCount}，点节点角标可增删）',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: aetherColors.onSurface,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  AetherButton(
                                    key: const ValueKey(
                                      'ai_review_accept_all_btn',
                                    ),
                                    label: '全部接受',
                                    leadingIcon: AetherIcons.check,
                                    variant: AetherButtonVariant.filled,
                                    size: AetherControlSize.small,
                                    onPressed: widget.controller
                                        .acceptAllPendingAiNodes,
                                  ),
                                  AetherButton(
                                    key: const ValueKey(
                                      'ai_review_keep_selected_btn',
                                    ),
                                    label: '仅保留选中 (${review.keptCount})',
                                    variant: AetherButtonVariant.tonal,
                                    size: AetherControlSize.small,
                                    onPressed: widget.controller
                                        .keepSelectedPendingAiNodes,
                                  ),
                                  AetherButton(
                                    key: const ValueKey(
                                      'ai_review_reject_all_btn',
                                    ),
                                    label: '全部拒绝',
                                    leadingIcon: AetherIcons.close,
                                    variant: AetherButtonVariant.outlined,
                                    tone: AetherTone.danger,
                                    size: AetherControlSize.small,
                                    onPressed: widget.controller
                                        .rejectAllPendingAiNodes,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }(),
              // 8. 可折叠实时画布小地图（Minimap，纯 GPU _camera 驱动，支持点击/拖动快速定位）
              if (widget.showMinimap &&
                  !_viewportSize.isEmpty &&
                  layout.nodeRects.isNotEmpty)
                Positioned(
                  right: widget.minimapRightInset,
                  bottom: 60,
                  child: _CanvasMinimapCard(
                    key: const ValueKey('canvas_minimap_card'),
                    camera: _camera,
                    viewportSize: _viewportSize,
                    layout: layout,
                    rootNodeId: widget.controller.drillDownRootId ??
                        project.rootNodeId,
                    selectedNodeIds: widget.controller.selectedNodeIds,
                    accentColor: scheme.primary,
                    isDark: isDark,
                    onJumpCameraPan: (nextPan) =>
                        _camera.setTransform(nextPan, _scale),
                  ),
                ),
              // 自动排版模式下的悬浮拖拽幽灵卡片（纯 ValueNotifier 驱动，拖动期间零整树重建）
              if (draggingAutoNode != null)
                ValueListenableBuilder<_AutoDragOverlayState?>(
                  valueListenable: _autoDragOverlay,
                  builder: (context, dragState, _) {
                    if (dragState == null) return const SizedBox.shrink();
                    final dropTarget = dragState.dropTarget;
                    final blankBranchSide = dragState.blankBranchSide;
                    return Positioned(
                      left: dragState.pointerLocal.dx + 12,
                      top: dragState.pointerLocal.dy - 18,
                      child: IgnorePointer(
                        child: Material(
                          elevation: 8,
                          borderRadius: BorderRadius.circular(10),
                          color:
                              scheme.primaryContainer.withValues(alpha: 0.94),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (dropTarget?.zone == DropZone.inside)
                                  ExMindGlyphIcon(
                                    ExMindGlyph.addChildNode,
                                    size: 16,
                                    color: scheme.onPrimaryContainer,
                                  )
                                else
                                  AetherIcon(
                                    dropTarget == null
                                        ? AetherIcons.dragIndicator
                                        : AetherIcons.swapVert,
                                    size: 16,
                                    color: scheme.onPrimaryContainer,
                                  ),
                                const SizedBox(width: 6),
                                ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 180),
                                  child: Text(
                                    blankBranchSide != null
                                        ? (blankBranchSide < 0
                                            ? '松手移至左侧排列'
                                            : '松手移至右侧排列')
                                        : (dropTarget != null &&
                                                dropTarget.targetId ==
                                                    project.rootNodeId &&
                                                dropTarget.targetSide != null
                                            ? (dropTarget.targetSide! < 0
                                                ? '移至中心主题左侧'
                                                : '移至中心主题右侧')
                                            : (draggingAutoNode.isFloating &&
                                                    dropTarget != null &&
                                                    project.nodes[dropTarget
                                                            .targetId] !=
                                                        null
                                                ? '连接到「${project.nodes[dropTarget.targetId]!.title.replaceAll('\n', ' ')}」'
                                                : (_draggingNodeIds.length > 1
                                                    ? '移动 ${_draggingNodeIds.length} 个节点'
                                                    : draggingAutoNode.title))),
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
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final nextSize = constraints.biggest;
        final viewInsetBottom = MediaQuery.viewInsetsOf(context).bottom;
        final effectiveHeight = math.max(0.0, nextSize.height - viewInsetBottom);
        if (nextSize != _viewportSize) {
          // 窗口拉动改尺寸时保持画布以左上角锚定（彻底消除居中抢拉导致的抽搐）；
          // 右侧面板展开/收起时的居中左移由 WorkbenchPage 外层的弹簧 Transform.translate 独立驱动。
          _viewportSize = nextSize;
        }

        // 移动端内联编辑自动避让软键盘：当进入编辑态或视口可用高度因软键盘显著收缩（>60px）时，
        // 在帧末自动平移相机使正在编辑的节点卡片保持在键盘与顶部安全区之间的舒适可见区域。
        final editingId = widget.controller.editingNodeId;
        final editingChanged = editingId != _lastEditingNodeId;
        _lastEditingNodeId = editingId;
        if (editingId == null) {
          _lastViewportHeight = effectiveHeight;
          _lastRevealedViewportHeight = effectiveHeight;
        } else if (!_viewportSize.isEmpty) {
          if (_lastViewportHeight == 0.0 ||
              effectiveHeight > _lastViewportHeight) {
            _lastViewportHeight = effectiveHeight;
          }
          if (effectiveHeight > _lastRevealedViewportHeight) {
            _lastRevealedViewportHeight = effectiveHeight;
          }
          final totalHeightDrop = _lastViewportHeight - effectiveHeight;
          final heightShrankSignificantly = totalHeightDrop > 60.0 &&
              (_lastRevealedViewportHeight - effectiveHeight).abs() > 1.0;
          if (editingChanged || heightShrankSignificantly) {
            _lastRevealedViewportHeight = effectiveHeight;
            _pendingEditRevealViewInsetBottom = viewInsetBottom;
            if (!_pendingEnsureEditingVisible) {
              _pendingEnsureEditingVisible = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                _pendingEnsureEditingVisible = false;
                if (!mounted) return;
                final activeEditId = widget.controller.editingNodeId;
                if (activeEditId != null) {
                  final bottomReserve = _pendingEditRevealViewInsetBottom +
                      math.max(28.0, math.min(widget.bottomSafeClearance, 72.0));
                  _ensureNodeVisible(
                    activeEditId,
                    topPadding: math.max(56.0, widget.topSafeClearance),
                    bottomPadding: bottomReserve,
                    horizontalPadding:
                        math.min(32.0, _viewportSize.width * 0.08),
                  );
                }
              });
            }
          }
        }

        // 首次冷启动（LayoutBuilder 首次获得非空视口尺寸）时自动居中适配屏幕
        final curDrillId = widget.controller.drillDownRootId;
        if ((_fittedProjectId != project.id ||
                _fittedSheetId != project.activeSheetId ||
                _fittedDrillRootId != curDrillId) &&
            !_viewportSize.isEmpty) {
          _fittedProjectId = project.id;
          _fittedSheetId = project.activeSheetId;
          _fittedDrillRootId = curDrillId;
          _resetTransientInteractionState(fromBuild: true);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _fitToScreen();
          });
        }

        final isWidgetTestBinding = WidgetsBinding.instance.runtimeType
            .toString()
            .contains('TestWidgetsFlutterBinding');
        if (isWidgetTestBinding || kIsWeb) {
          return canvasContent;
        }
        return DropTarget(
          acceptedKinds: const <DropItemKind>{DropItemKind.file},
          onEnter: (details) {
            _isExternalFileDragging.value = true;
            _externalDropLocal.value = details.localPosition;
            _externalDropHoverNodeId.value =
                _hitTestAnyNode(details.localPosition);
          },
          onMove: (details) {
            _externalDropLocal.value = details.localPosition;
            _externalDropHoverNodeId.value =
                _hitTestAnyNode(details.localPosition);
          },
          onLeave: () {
            _isExternalFileDragging.value = false;
            _externalDropLocal.value = null;
            _externalDropHoverNodeId.value = null;
          },
          onDrop: (details) {
            _isExternalFileDragging.value = false;
            _externalDropLocal.value = null;
            _externalDropHoverNodeId.value = null;
            final paths = <String>[];
            for (final item in details.items) {
              if (item is DropFileItem) {
                final p = item.localPath;
                if (p != null && p.trim().isNotEmpty) {
                  paths.add(p);
                }
              }
            }
            _dispatchExternalFileDrop(paths, details.localPosition);
          },
          child: canvasContent,
        );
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

    final bool expandLeft = !node.isRoot &&
        (_latestLayout.branchSides[node.id] ?? 1) < 0;

    late final Offset childPos;
    late final Offset siblingPos;
    late final Offset connectPos;
    const double connectSize = 20;
    final top = rect.top * _scale + _panOffset.dy;
    final double childGap =
        node.hasChildren ? (14.0 * _scale + 8.0) : gap;
    if (structure == MapStructure.orgChart) {
      childPos = Offset(centerX - btnSize / 2, bottom + childGap);
      siblingPos = Offset(right + gap, cardCenterY - btnSize / 2);
      connectPos = Offset(centerX - connectSize / 2, top - connectSize - gap);
    } else if (expandLeft) {
      childPos = Offset(left - btnSize - childGap, cardCenterY - btnSize / 2);
      // 放在卡片底边外侧 gap 处，避免与底边缩放手柄重叠；有下方悬浮胶囊时放在胶囊下方
      siblingPos = Offset(
        centerX - btnSize / 2,
        node.harness != null ? bottom + 3 : bottom + gap,
      );
      connectPos = Offset(right + gap, cardCenterY - connectSize / 2);
    } else {
      childPos = Offset(right + childGap, cardCenterY - btnSize / 2);
      siblingPos = Offset(
        centerX - btnSize / 2,
        node.harness != null ? bottom + 3 : bottom + gap,
      );
      connectPos = Offset(left - connectSize - gap, cardCenterY - connectSize / 2);
    }

    return <Widget>[
      if (!_isConnectingToParent)
        ..._buildResizeHandles(
          node: node,
          rect: rect,
          accentColor: accentColor,
          haloColor: surfaceColor,
        ),
      if (node.isFloating)
        Positioned(
          key: const ValueKey('quick_connect_parent_pos'),
          left: connectPos.dx,
          top: connectPos.dy,
          child: _QuickConnectParentButton(
            key: const ValueKey('quick_connect_parent'),
            tooltip: '连接到上一级 (点选目标节点，或直接拖向目标节点 · Alt+L)',
            accentColor: accentColor,
            haloColor: surfaceColor,
            onTap: () => _startConnectToParent(node.id),
            onDragStart: (globalPos) {
              HapticFeedback.selectionClick();
              _startConnectToParent(
                node.id,
                fromDrag: true,
                initialLocal: _globalToViewport(globalPos),
              );
            },
            onDragUpdate: (globalPos) {
              if (!_isConnectingToParent) return;
              final localPos = _globalToViewport(globalPos);
              _connectPointerLocal.value = localPos;
              _connectHoverTargetId.value = _hitTestConnectTarget(localPos);
            },
            onDragEnd: () {
              final hoverId = _connectHoverTargetId.value;
              if (hoverId != null && _isValidConnectTarget(hoverId)) {
                HapticFeedback.mediumImpact();
                _completeConnectToParent(hoverId);
              } else {
                _cancelConnectToParent();
              }
            },
            onDragCancel: _cancelConnectToParent,
          ),
        ),
      if (!_isConnectingToParent)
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
      if (!node.isRoot && !_isConnectingToParent)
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

  List<Widget> _buildResizeHandles({
    required MindNode node,
    required Rect rect,
    required Color accentColor,
    required Color haloColor,
  }) {
    final capsuleReserve =
        node.harness != null ? TreeLayoutEngine.harnessCapsuleReserve : 0.0;
    final left = rect.left * _scale + _panOffset.dx;
    final top = rect.top * _scale + _panOffset.dy;
    final right = rect.right * _scale + _panOffset.dx;
    final bottom = (rect.bottom - capsuleReserve) * _scale + _panOffset.dy;
    final w = right - left;
    final h = bottom - top;
    if (w < 36 || h < 20) return const <Widget>[];

    final isProportionalMedia = !node.isContentCollapsed &&
        (node.kind == NodeKind.image ||
            (node.kind == NodeKind.file &&
                (node.payload?.fileDisplayMode ??
                        FileNodeDisplayMode.badgeCard) ==
                    FileNodeDisplayMode.inlinePreview));

    const double cornerHit = 16.0;
    const double edgeThickness = 8.0;
    final edgeInsetX = math.min(12.0, w * 0.25);
    final edgeInsetY = math.min(10.0, h * 0.25);

    Widget buildEdge(_ResizeHandleKind kind, Rect box, MouseCursor cursor) {
      return Positioned(
        key: ValueKey('resize_handle_${kind.name}'),
        left: box.left,
        top: box.top,
        width: math.max(1.0, box.width),
        height: math.max(1.0, box.height),
        child: MouseRegion(
          cursor: cursor,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onDoubleTap: () => widget.controller.resizeNodeWidth(node.id, null),
            onPanDown: (d) =>
                _beginNodeResize(node.id, kind, d.globalPosition),
            onPanStart: (d) {
              if (_resizingNodeId == null) {
                _beginNodeResize(node.id, kind, d.globalPosition);
              } else {
                _updateNodeResize(d.globalPosition);
              }
            },
            onPanUpdate: (d) => _updateNodeResize(d.globalPosition),
            onPanEnd: (_) => _endNodeResize(),
            onPanCancel: _cancelNodeResize,
            child: const SizedBox.expand(),
          ),
        ),
      );
    }

    Widget buildCorner(_ResizeHandleKind kind, Offset center, MouseCursor cursor) {
      return Positioned(
        key: ValueKey('resize_handle_${kind.name}'),
        left: center.dx - cornerHit / 2,
        top: center.dy - cornerHit / 2,
        width: cornerHit,
        height: cornerHit,
        child: ExMindTooltip(
          message: '拖拽缩放（双击恢复默认宽度）',
          delay: const Duration(milliseconds: 650),
          child: MouseRegion(
            cursor: cursor,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onDoubleTap: () =>
                  widget.controller.resizeNodeWidth(node.id, null),
              onPanDown: (d) =>
                  _beginNodeResize(node.id, kind, d.globalPosition),
              onPanStart: (d) {
                if (_resizingNodeId == null) {
                  _beginNodeResize(node.id, kind, d.globalPosition);
                } else {
                  _updateNodeResize(d.globalPosition);
                }
              },
              onPanUpdate: (d) => _updateNodeResize(d.globalPosition),
              onPanEnd: (_) => _endNodeResize(),
              onPanCancel: _cancelNodeResize,
              child: Center(
                child: Container(
                  width: 8.5,
                  height: 8.5,
                  decoration: BoxDecoration(
                    color: haloColor,
                    borderRadius: BorderRadius.circular(2.5),
                    border: Border.all(color: accentColor, width: 1.6),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.14),
                        blurRadius: 3,
                        offset: const Offset(0, 1),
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

    return <Widget>[
      // 4 条边框拖动手柄：左右边全节点可用，上下边在图片/文件等比缩放节点上启用
      buildEdge(
        _ResizeHandleKind.left,
        Rect.fromLTWH(
          left - edgeThickness / 2,
          top + edgeInsetY,
          edgeThickness,
          math.max(4.0, h - edgeInsetY * 2),
        ),
        SystemMouseCursors.resizeLeftRight,
      ),
      buildEdge(
        _ResizeHandleKind.right,
        Rect.fromLTWH(
          right - edgeThickness / 2,
          top + edgeInsetY,
          edgeThickness,
          math.max(4.0, h - edgeInsetY * 2),
        ),
        SystemMouseCursors.resizeLeftRight,
      ),
      if (isProportionalMedia) ...[
        buildEdge(
          _ResizeHandleKind.top,
          Rect.fromLTWH(
            left + edgeInsetX,
            top - edgeThickness / 2,
            math.max(4.0, w - edgeInsetX * 2),
            edgeThickness,
          ),
          SystemMouseCursors.resizeUpDown,
        ),
        buildEdge(
          _ResizeHandleKind.bottom,
          Rect.fromLTWH(
            left + edgeInsetX,
            bottom - edgeThickness / 2,
            math.max(4.0, w - edgeInsetX * 2),
            edgeThickness,
          ),
          SystemMouseCursors.resizeUpDown,
        ),
      ],
      // 4 个角落缩放控制点
      buildCorner(
        _ResizeHandleKind.topLeft,
        Offset(left, top),
        SystemMouseCursors.resizeUpLeftDownRight,
      ),
      buildCorner(
        _ResizeHandleKind.topRight,
        Offset(right, top),
        SystemMouseCursors.resizeUpRightDownLeft,
      ),
      buildCorner(
        _ResizeHandleKind.bottomLeft,
        Offset(left, bottom),
        SystemMouseCursors.resizeUpRightDownLeft,
      ),
      buildCorner(
        _ResizeHandleKind.bottomRight,
        Offset(right, bottom),
        SystemMouseCursors.resizeUpLeftDownRight,
      ),
    ];
  }
}

enum _ResizeHandleKind {
  topLeft,
  top,
  topRight,
  right,
  bottomRight,
  bottom,
  bottomLeft,
  left,
}

/// 8 方向缩放过程中的纯 GPU 虚线框与实时像素尺寸标签（零重排、零图片重载闪烁）。
class _ResizeGhostPreviewPainter extends CustomPainter {
  _ResizeGhostPreviewPainter({
    required this.camera,
    required this.rectListenable,
    required this.labelListenable,
    required this.color,
  }) : super(
          repaint: Listenable.merge(<Listenable>[
            camera,
            rectListenable,
            labelListenable,
          ]),
        );

  final CanvasCameraNotifier camera;
  final ValueNotifier<Rect?> rectListenable;
  final ValueNotifier<String?> labelListenable;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final worldRect = rectListenable.value;
    if (worldRect == null) return;

    final s = camera.scale;
    final p = camera.pan;
    final vpRect = Rect.fromLTRB(
      worldRect.left * s + p.dx,
      worldRect.top * s + p.dy,
      worldRect.right * s + p.dx,
      worldRect.bottom * s + p.dy,
    );

    final rrect = RRect.fromRectAndRadius(vpRect, const Radius.circular(10));
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = color.withValues(alpha: 0.08)
        ..style = PaintingStyle.fill,
    );

    // 绘制虚线边框
    final dashPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      double distance = 0;
      const double dashLen = 7.0;
      const double gapLen = 4.5;
      while (distance < metric.length) {
        final next = math.min(distance + dashLen, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), dashPaint);
        distance = next + gapLen;
      }
    }

    // 绘制 4 个角落圆点标识
    final dotFill = Paint()..color = Colors.white;
    final dotStroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    for (final corner in <Offset>[
      vpRect.topLeft,
      vpRect.topRight,
      vpRect.bottomLeft,
      vpRect.bottomRight,
    ]) {
      canvas.drawCircle(corner, 4.0, dotFill);
      canvas.drawCircle(corner, 4.0, dotStroke);
    }

    // 绘制下方居中实时尺寸微标签
    final label = labelListenable.value;
    if (label != null && label.isNotEmpty) {
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.w600,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final pillW = tp.width + 14;
      final pillH = tp.height + 6;
      final pillRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          vpRect.center.dx - pillW / 2,
          vpRect.bottom + 8,
          pillW,
          pillH,
        ),
        const Radius.circular(6),
      );
      canvas.drawRRect(
        pillRect,
        Paint()..color = const Color(0xFF18181B).withValues(alpha: 0.88),
      );
      tp.paint(
        canvas,
        Offset(pillRect.left + 7, pillRect.top + 3),
      );
      tp.dispose();
    }
  }

  @override
  bool shouldRepaint(covariant _ResizeGhostPreviewPainter oldDelegate) {
    return oldDelegate.color != color;
  }
}

/// 注解编辑弹窗内容体：自行持有并释放输入控制器，确保退场动画完成后再 dispose。
class _AnnotationEditDialogBody extends StatefulWidget {
  const _AnnotationEditDialogBody({
    required this.initialText,
    required this.initialColorHex,
    required this.onSave,
    required this.onDelete,
  });

  final String initialText;
  final String? initialColorHex;
  final void Function(String nextText, String? nextColorHex) onSave;
  final VoidCallback onDelete;

  @override
  State<_AnnotationEditDialogBody> createState() =>
      _AnnotationEditDialogBodyState();
}

class _AnnotationEditDialogBodyState extends State<_AnnotationEditDialogBody> {
  static const _palette = <({String label, String? hex, Color color})>[
    (label: '默认', hex: null, color: Color(0xFF3B6EF5)),
    (label: '翠绿', hex: '#059669', color: Color(0xFF059669)),
    (label: '琥珀', hex: '#D97706', color: Color(0xFFD97706)),
    (label: '绯红', hex: '#DC2626', color: Color(0xFFDC2626)),
    (label: '靛紫', hex: '#7C3AED', color: Color(0xFF7C3AED)),
    (label: '石板', hex: '#64748B', color: Color(0xFF64748B)),
  ];

  late final TextEditingController _textCtrl;
  late String? _selectedHex;

  @override
  void initState() {
    super.initState();
    _textCtrl = TextEditingController(text: widget.initialText);
    _selectedHex = widget.initialColorHex;
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AetherTextField(
          controller: _textCtrl,
          autofocus: true,
          label: '文字标签',
          hintText: '输入说明文字',
          size: AetherControlSize.small,
          clearOnEscape: false,
          onSubmitted: (_) {
            widget.onSave(_textCtrl.text, _selectedHex);
            Navigator.of(context).pop();
          },
        ),
        const SizedBox(height: 14),
        const Text('配色', style: TextStyle(fontSize: 12)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final item in _palette)
              GestureDetector(
                onTap: () => setState(() => _selectedHex = item.hex),
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: item.color,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: _selectedHex == item.hex
                          ? Theme.of(context).colorScheme.onSurface
                          : Colors.transparent,
                      width: 2.2,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          spacing: 8,
          children: [
            AetherButton(
              label: '删除',
              variant: AetherButtonVariant.text,
              tone: AetherTone.danger,
              size: AetherControlSize.small,
              onPressed: () {
                widget.onDelete();
                Navigator.of(context).pop();
              },
            ),
            AetherButton(
              label: '取消',
              variant: AetherButtonVariant.text,
              tone: AetherTone.neutral,
              size: AetherControlSize.small,
              onPressed: () => Navigator.of(context).pop(),
            ),
            AetherButton(
              label: '保存',
              variant: AetherButtonVariant.filled,
              size: AetherControlSize.small,
              onPressed: () {
                widget.onSave(_textCtrl.text, _selectedHex);
                Navigator.of(context).pop();
              },
            ),
          ],
        ),
      ],
    );
  }
}

/// 桌面外部文件拖入画布时的边框提示与命中目标节点高亮绘制层。
class _ExternalDropTargetPainter extends CustomPainter {
  _ExternalDropTargetPainter({
    required this.camera,
    required this.pointerListenable,
    required this.hoverNodeListenable,
    required this.nodeRects,
    required this.color,
  }) : super(
          repaint: Listenable.merge(<Listenable>[
            camera,
            pointerListenable,
            hoverNodeListenable,
          ]),
        );

  final CanvasCameraNotifier camera;
  final ValueNotifier<Offset?> pointerListenable;
  final ValueNotifier<String?> hoverNodeListenable;
  final Map<String, Rect> nodeRects;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // 1. 画布四边柔和提示框
    final borderRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(6, 6, math.max(0, size.width - 12), math.max(0, size.height - 12)),
      const Radius.circular(12),
    );
    canvas.drawRRect(
      borderRect,
      Paint()
        ..color = color.withValues(alpha: 0.04)
        ..style = PaintingStyle.fill,
    );
    canvas.drawRRect(
      borderRect,
      Paint()
        ..color = color.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );

    // 2. 悬停节点高亮或空白落点圆环
    final hoverId = hoverNodeListenable.value;
    final hoverWorld = hoverId == null ? null : nodeRects[hoverId];
    if (hoverWorld != null) {
      final s = camera.scale;
      final p = camera.pan;
      final vpRect = Rect.fromLTRB(
        hoverWorld.left * s + p.dx,
        hoverWorld.top * s + p.dy,
        hoverWorld.right * s + p.dx,
        hoverWorld.bottom * s + p.dy,
      ).inflate(5);
      final rrect = RRect.fromRectAndRadius(vpRect, const Radius.circular(12));
      canvas.drawRRect(
        rrect,
        Paint()
          ..color = color.withValues(alpha: 0.14)
          ..style = PaintingStyle.fill,
      );
      canvas.drawRRect(
        rrect,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2,
      );
    } else if (pointerListenable.value != null) {
      final pt = pointerListenable.value!;
      canvas.drawCircle(
        pt,
        14,
        Paint()
          ..color = color.withValues(alpha: 0.16)
          ..style = PaintingStyle.fill,
      );
      canvas.drawCircle(
        pt,
        5,
        Paint()
          ..color = color
          ..style = PaintingStyle.fill,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ExternalDropTargetPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.nodeRects != nodeRects;
  }
}

/// 右下角可折叠实时画布小地图（Minimap）：展示全图节点缩略分布与当前视口框，支持点击/拖动直达任意位置。
class _CanvasMinimapCard extends StatelessWidget {
  const _CanvasMinimapCard({
    super.key,
    required this.camera,
    required this.viewportSize,
    required this.layout,
    required this.rootNodeId,
    required this.selectedNodeIds,
    required this.accentColor,
    required this.isDark,
    required this.onJumpCameraPan,
  });

  static const double _width = 196.0;
  static const double _height = 128.0;
  static const double _pad = 10.0;

  final CanvasCameraNotifier camera;
  final Size viewportSize;
  final LayoutResult layout;
  final String rootNodeId;
  final Set<String> selectedNodeIds;
  final Color accentColor;
  final bool isDark;
  final ValueChanged<Offset> onJumpCameraPan;

  ({Rect worldBounds, double scale, Offset origin}) _computeMapping() {
    final wb = layout.bounds.inflate(80);
    final innerW = _width - _pad * 2;
    final innerH = _height - _pad * 2;
    final sx = innerW / math.max(1.0, wb.width);
    final sy = innerH / math.max(1.0, wb.height);
    final s = math.min(sx, sy);
    final drawnW = wb.width * s;
    final drawnH = wb.height * s;
    final ox = _pad + (innerW - drawnW) * 0.5 - wb.left * s;
    final oy = _pad + (innerH - drawnH) * 0.5 - wb.top * s;
    return (worldBounds: wb, scale: s, origin: Offset(ox, oy));
  }

  void _jumpToLocal(Offset localPos) {
    final m = _computeMapping();
    final worldPt = Offset(
      (localPos.dx - m.origin.dx) / m.scale,
      (localPos.dy - m.origin.dy) / m.scale,
    );
    final nextPan = Offset(
      viewportSize.width * 0.5 - worldPt.dx * camera.scale,
      viewportSize.height * 0.5 - worldPt.dy * camera.scale,
    );
    onJumpCameraPan(nextPan);
  }

  @override
  Widget build(BuildContext context) {
    final m = _computeMapping();
    return Container(
      width: _width,
      height: _height,
      decoration: BoxDecoration(
        color: isDark
            ? const Color(0xFF1A1E28).withValues(alpha: 0.90)
            : Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.10),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.36 : 0.10),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(11),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _jumpToLocal(d.localPosition),
          onPanStart: (d) => _jumpToLocal(d.localPosition),
          onPanUpdate: (d) => _jumpToLocal(d.localPosition),
          child: CustomPaint(
            painter: _MinimapPainter(
              camera: camera,
              viewportSize: viewportSize,
              layout: layout,
              rootNodeId: rootNodeId,
              selectedNodeIds: selectedNodeIds,
              accentColor: accentColor,
              isDark: isDark,
              mapScale: m.scale,
              mapOrigin: m.origin,
            ),
          ),
        ),
      ),
    );
  }
}

class _MinimapPainter extends CustomPainter {
  _MinimapPainter({
    required this.camera,
    required this.viewportSize,
    required this.layout,
    required this.rootNodeId,
    required this.selectedNodeIds,
    required this.accentColor,
    required this.isDark,
    required this.mapScale,
    required this.mapOrigin,
  }) : super(repaint: camera);

  final CanvasCameraNotifier camera;
  final Size viewportSize;
  final LayoutResult layout;
  final String rootNodeId;
  final Set<String> selectedNodeIds;
  final Color accentColor;
  final bool isDark;
  final double mapScale;
  final Offset mapOrigin;

  @override
  void paint(Canvas canvas, Size size) {
    final nodePaint = Paint()
      ..color = (isDark ? Colors.white : const Color(0xFF334155))
          .withValues(alpha: 0.36)
      ..style = PaintingStyle.fill;
    final rootPaint = Paint()
      ..color = accentColor.withValues(alpha: 0.92)
      ..style = PaintingStyle.fill;
    final selectedPaint = Paint()
      ..color = accentColor.withValues(alpha: 0.72)
      ..style = PaintingStyle.fill;
    final edgePaint = Paint()
      ..color = (isDark ? Colors.white : Colors.black).withValues(alpha: 0.16)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;

    for (final edge in layout.edges) {
      if (edge.style == EdgeStyle.none) continue;
      canvas.drawLine(
        Offset(edge.start.dx * mapScale + mapOrigin.dx,
            edge.start.dy * mapScale + mapOrigin.dy),
        Offset(edge.end.dx * mapScale + mapOrigin.dx,
            edge.end.dy * mapScale + mapOrigin.dy),
        edgePaint,
      );
    }

    for (final entry in layout.nodeRects.entries) {
      final r = entry.value;
      final mr = Rect.fromLTRB(
        r.left * mapScale + mapOrigin.dx,
        r.top * mapScale + mapOrigin.dy,
        math.max(r.left * mapScale + mapOrigin.dx + 2.5,
            r.right * mapScale + mapOrigin.dx),
        math.max(r.top * mapScale + mapOrigin.dy + 1.8,
            r.bottom * mapScale + mapOrigin.dy),
      );
      final paint = entry.key == rootNodeId
          ? rootPaint
          : (selectedNodeIds.contains(entry.key) ? selectedPaint : nodePaint);
      canvas.drawRRect(
        RRect.fromRectAndRadius(mr, const Radius.circular(1.5)),
        paint,
      );
    }

    // 当前可见相机视口在世界坐标中的矩形
    final camScale = camera.scale;
    final camPan = camera.pan;
    final vpWorldLeft = -camPan.dx / camScale;
    final vpWorldTop = -camPan.dy / camScale;
    final vpWorldRight = (viewportSize.width - camPan.dx) / camScale;
    final vpWorldBottom = (viewportSize.height - camPan.dy) / camScale;

    final vpMiniRect = Rect.fromLTRB(
      vpWorldLeft * mapScale + mapOrigin.dx,
      vpWorldTop * mapScale + mapOrigin.dy,
      vpWorldRight * mapScale + mapOrigin.dx,
      vpWorldBottom * mapScale + mapOrigin.dy,
    );
    final vpRRect = RRect.fromRectAndRadius(vpMiniRect, const Radius.circular(3));
    canvas.drawRRect(
      vpRRect,
      Paint()
        ..color = accentColor.withValues(alpha: 0.12)
        ..style = PaintingStyle.fill,
    );
    canvas.drawRRect(
      vpRRect,
      Paint()
        ..color = accentColor.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3,
    );
  }

  @override
  bool shouldRepaint(covariant _MinimapPainter oldDelegate) {
    return oldDelegate.layout != layout ||
        oldDelegate.selectedNodeIds != selectedNodeIds ||
        oldDelegate.viewportSize != viewportSize ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.isDark != isDark;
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
    return ExMindTooltip(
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
              child: const AetherIcon(
                AetherIcons.add,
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

/// 自由节点选中时出现在入边侧的悬浮「连接到上一级」手柄：
/// 支持单击进入点选目标父节点模式，也支持按住直接拖线到目标节点松手即连（鼠标与触控屏均适用）。
class _QuickConnectParentButton extends StatefulWidget {
  const _QuickConnectParentButton({
    super.key,
    required this.tooltip,
    required this.accentColor,
    required this.haloColor,
    required this.onTap,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
    required this.onDragCancel,
  });

  final String tooltip;
  final Color accentColor;
  final Color haloColor;
  final VoidCallback onTap;
  final ValueChanged<Offset> onDragStart;
  final ValueChanged<Offset> onDragUpdate;
  final VoidCallback onDragEnd;
  final VoidCallback onDragCancel;

  @override
  State<_QuickConnectParentButton> createState() =>
      _QuickConnectParentButtonState();
}

class _QuickConnectParentButtonState extends State<_QuickConnectParentButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return ExMindTooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onPanStart: (details) => widget.onDragStart(details.globalPosition),
          onPanUpdate: (details) => widget.onDragUpdate(details.globalPosition),
          onPanEnd: (_) => widget.onDragEnd(),
          onPanCancel: widget.onDragCancel,
          child: AnimatedScale(
            scale: _hovered ? 1.15 : 1.0,
            duration: const Duration(milliseconds: 110),
            child: Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: widget.haloColor,
                border: Border.all(color: widget.accentColor, width: 1.6),
                boxShadow: [
                  BoxShadow(
                    color: widget.accentColor.withValues(alpha: 0.24),
                    blurRadius: 5,
                    offset: const Offset(0, 1.5),
                  ),
                ],
              ),
              child: Center(
                child: ExMindGlyphIcon(
                  ExMindGlyph.connectParent,
                  size: 12,
                  color: widget.accentColor,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 自由节点连接到上一级时的实时弹性贝塞尔连线与目标节点吸附高亮框（60fps 纯绘制层）。
class _ConnectParentPreviewPainter extends CustomPainter {
  _ConnectParentPreviewPainter({
    required this.camera,
    required this.pointerListenable,
    required this.hoverTargetListenable,
    required this.sourceNodeIds,
    required this.nodeRects,
    required this.color,
    this.isRelationshipMode = false,
  }) : super(
          repaint: Listenable.merge(<Listenable>[
            camera,
            pointerListenable,
            hoverTargetListenable,
          ]),
        );

  final CanvasCameraNotifier camera;
  final ValueNotifier<Offset?> pointerListenable;
  final ValueNotifier<String?> hoverTargetListenable;
  final List<String> sourceNodeIds;
  final Map<String, Rect> nodeRects;
  final Color color;
  final bool isRelationshipMode;

  Rect _worldToViewport(Rect worldRect) {
    final s = camera.scale;
    final p = camera.pan;
    return Rect.fromLTRB(
      worldRect.left * s + p.dx,
      worldRect.top * s + p.dy,
      worldRect.right * s + p.dx,
      worldRect.bottom * s + p.dy,
    );
  }

  Offset _worldPointToViewport(Offset worldPoint) =>
      Offset(worldPoint.dx * camera.scale + camera.pan.dx,
          worldPoint.dy * camera.scale + camera.pan.dy);

  @override
  void paint(Canvas canvas, Size size) {
    final hoverId = hoverTargetListenable.value;
    final hoverWorld = hoverId == null ? null : nodeRects[hoverId];
    final hoverVp = hoverWorld == null ? null : _worldToViewport(hoverWorld);
    final pointer = pointerListenable.value;

    // 1. 高亮当前悬停的合法目标节点
    if (hoverVp != null) {
      final highlight = RRect.fromRectAndRadius(
        hoverVp.inflate(4),
        const Radius.circular(12),
      );
      canvas.drawRRect(
        highlight,
        Paint()
          ..color = color.withValues(alpha: 0.14)
          ..style = PaintingStyle.fill,
      );
      canvas.drawRRect(
        highlight,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2,
      );
    }

    // 2. 绘制实时预览连线
    final targetPointFallback = pointer;
    if (hoverVp == null && targetPointFallback == null) return;

    final linePaint = Paint()
      ..color = hoverVp != null ? color : color.withValues(alpha: 0.78)
      ..style = PaintingStyle.stroke
      ..strokeWidth = hoverVp != null ? 2.4 : 1.85
      ..strokeCap = StrokeCap.round;

    final dotPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    for (final srcId in sourceNodeIds) {
      final srcWorld = nodeRects[srcId];
      if (srcWorld == null) continue;
      final srcVp = _worldToViewport(srcWorld);

      if (isRelationshipMode) {
        final pointerWorld = pointer == null
            ? (hoverWorld?.center ?? srcWorld.center)
            : (pointer - camera.pan) / camera.scale;
        final Offset? dstAnchor = hoverWorld == null
            ? null
            : MindRelationship.normalizeAnchorOnRect(hoverWorld, pointerWorld);
        final Offset endWorld = (hoverWorld != null && dstAnchor != null)
            ? MindRelationship.resolveAnchorPoint(hoverWorld, dstAnchor)
            : pointerWorld;
        final srcAnchor =
            MindRelationship.normalizeAnchorOnRect(srcWorld, endWorld);
        final startWorld =
            MindRelationship.resolveAnchorPoint(srcWorld, srcAnchor);

        final start = _worldPointToViewport(startWorld);
        final end = _worldPointToViewport(endWorld);
        final diff = end - start;
        final dist = math.max(1.0, diff.distance);
        final handleLen = (dist * 0.34).clamp(40.0, 200.0);
        final srcNormal = MindRelationship.resolveAnchorNormal(srcAnchor);
        final dstNormal = dstAnchor != null
            ? MindRelationship.resolveAnchorNormal(dstAnchor)
            : Offset(-diff.dx / dist, -diff.dy / dist);

        final c1 = start + srcNormal * handleLen;
        final c2 = end + dstNormal * handleLen;

        final path = Path()
          ..moveTo(start.dx, start.dy)
          ..cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, end.dx, end.dy);

        // 虚线预览（与正式跨分支联系线风格一致）
        for (final metric in path.computeMetrics()) {
          var d = 0.0;
          while (d < metric.length) {
            final next = math.min(d + 7.0, metric.length);
            canvas.drawPath(metric.extractPath(d, next), linePaint);
            d = next + 4.5;
          }
        }

        // 起点端口与自定义方向箭头 + 目标吸附端口外环
        canvas.drawCircle(start, 4.2, dotPaint);
        final t = (end - c2).distance > 0.001 ? (end - c2) : diff;
        final tLen = t.distance;
        if (tLen > 0.001) {
          final u = Offset(t.dx / tLen, t.dy / tLen);
          final perp = Offset(-u.dy, u.dx);
          const arrowLen = 10.0;
          const arrowHalfW = 5.0;
          final arrow = Path()
            ..moveTo(end.dx, end.dy)
            ..lineTo(
              end.dx - u.dx * arrowLen + perp.dx * arrowHalfW,
              end.dy - u.dy * arrowLen + perp.dy * arrowHalfW,
            )
            ..lineTo(
              end.dx - u.dx * arrowLen - perp.dx * arrowHalfW,
              end.dy - u.dy * arrowLen - perp.dy * arrowHalfW,
            )
            ..close();
          canvas.drawPath(arrow, dotPaint);
        }
        if (hoverVp != null) {
          canvas.drawCircle(
            end,
            7.5,
            Paint()..color = color.withValues(alpha: 0.22),
          );
          canvas.drawCircle(
            end,
            4.5,
            Paint()
              ..color = Colors.white
              ..style = PaintingStyle.fill,
          );
          canvas.drawCircle(
            end,
            4.5,
            Paint()
              ..color = color
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.0,
          );
        }
        continue;
      }

      final destCenter = hoverVp?.center ?? targetPointFallback!;
      final targetIsLeft = destCenter.dx < srcVp.center.dx;
      final start = Offset(
        targetIsLeft ? srcVp.left : srcVp.right,
        srcVp.center.dy,
      );
      final end = hoverVp != null
          ? Offset(
              targetIsLeft ? hoverVp.right : hoverVp.left,
              hoverVp.center.dy,
            )
          : targetPointFallback!;

      final dx = (end.dx - start.dx).abs().clamp(36.0, 220.0) * 0.5;
      final c1 = Offset(start.dx + (targetIsLeft ? -dx : dx), start.dy);
      final c2 = Offset(end.dx + (targetIsLeft ? dx : -dx), end.dy);

      final path = Path()
        ..moveTo(start.dx, start.dy)
        ..cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, end.dx, end.dy);
      canvas.drawPath(path, linePaint);

      canvas.drawCircle(start, 3.5, dotPaint);
      canvas.drawCircle(end, hoverVp != null ? 5.0 : 3.5, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _ConnectParentPreviewPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.sourceNodeIds != sourceNodeIds ||
        oldDelegate.nodeRects != nodeRects ||
        oldDelegate.isRelationshipMode != isRelationshipMode;
  }
}

class _AutoDragOverlayState {
  const _AutoDragOverlayState({
    required this.pointerLocal,
    this.dropTarget,
    this.blankBranchSide,
  });

  final Offset pointerLocal;
  final DropPreviewTarget? dropTarget;
  final int? blankBranchSide;
}

/// 自动排版拖拽落点独立覆盖层（纯 CustomPaint，零 worldScene 重绘）。
class _AutoDragDropOverlayPainter extends CustomPainter {
  _AutoDragDropOverlayPainter({
    required this.camera,
    required this.dragStateListenable,
    required this.accentColor,
  }) : super(
          repaint: Listenable.merge(<Listenable>[camera, dragStateListenable]),
        );

  final CanvasCameraNotifier camera;
  final ValueListenable<_AutoDragOverlayState?> dragStateListenable;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final drop = dragStateListenable.value?.dropTarget;
    if (drop == null) return;
    canvas.save();
    canvas.translate(camera.pan.dx, camera.pan.dy);
    canvas.scale(camera.scale);
    MindMapEdgePainter.paintDropPreviewTarget(canvas, drop, accentColor);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _AutoDragDropOverlayPainter oldDelegate) {
    return oldDelegate.accentColor != accentColor ||
        oldDelegate.camera != camera ||
        oldDelegate.dragStateListenable != dragStateListenable;
  }
}

/// 自由排版拖动时的局部动态连线层（仅重绘与被拖子树相连的边，零整树重排）。
class _FreeDragLiveEdgesPainter extends CustomPainter {
  _FreeDragLiveEdgesPainter({
    required this.camera,
    required this.deltaListenable,
    required this.edges,
    required this.movingIds,
    required this.edgeColor,
    required this.activeEdgeColor,
    required this.selectedPathIds,
    required this.focusedIds,
  }) : super(
          repaint: Listenable.merge(<Listenable>[camera, deltaListenable]),
        );

  final CanvasCameraNotifier camera;
  final ValueListenable<Offset> deltaListenable;
  final List<LayoutEdge> edges;
  final Set<String> movingIds;
  final Color edgeColor;
  final Color activeEdgeColor;
  final Set<String> selectedPathIds;
  final Set<String> focusedIds;

  @override
  void paint(Canvas canvas, Size size) {
    if (edges.isEmpty) return;
    final delta = deltaListenable.value;
    final hasFocusFilter = focusedIds.isNotEmpty;
    canvas.save();
    canvas.translate(camera.pan.dx, camera.pan.dy);
    canvas.scale(camera.scale);

    for (final edge in edges) {
      if (edge.style == EdgeStyle.none) continue;
      final parentMoving = movingIds.contains(edge.parentId);
      final childMoving = movingIds.contains(edge.childId);
      final shifted = LayoutEdge(
        parentId: edge.parentId,
        childId: edge.childId,
        start: parentMoving ? edge.start + delta : edge.start,
        end: childMoving ? edge.end + delta : edge.end,
        style: edge.style,
        depth: edge.depth,
        color: edge.color,
        endpoint: edge.endpoint,
        strokeWidth: edge.strokeWidth,
        isVertical: edge.isVertical,
        isLeftward: edge.isLeftward,
      );
      final isOnSelectedPath = selectedPathIds.contains(edge.parentId) &&
          selectedPathIds.contains(edge.childId);
      final isFocused = !hasFocusFilter ||
          (focusedIds.contains(edge.parentId) &&
              focusedIds.contains(edge.childId));
      final baseColor = edge.color ?? edgeColor;
      final strokeColor =
          isOnSelectedPath ? (edge.color ?? activeEdgeColor) : baseColor;
      final effectiveWidth =
          isOnSelectedPath ? edge.strokeWidth + 0.8 : edge.strokeWidth;
      final resolvedColor = strokeColor.withValues(
        alpha: isFocused ? (isOnSelectedPath ? 0.98 : 0.72) : 0.14,
      );
      final path = MindMapEdgePainter.buildEdgePath(shifted);
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = effectiveWidth
        ..color = resolvedColor;

      if (shifted.style == EdgeStyle.dashed) {
        MindMapEdgePainter.drawDashedPath(canvas, path, paint, 6, 4);
      } else {
        canvas.drawPath(path, paint);
      }
      if (shifted.endpoint != BranchEndpointStyle.none) {
        MindMapEdgePainter.drawEndpoint(
          canvas,
          shifted.endpoint,
          shifted.end,
          shifted.isVertical
              ? const Offset(0, 1)
              : (shifted.isLeftward ? const Offset(-1, 0) : const Offset(1, 0)),
          resolvedColor,
          effectiveWidth,
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FreeDragLiveEdgesPainter oldDelegate) {
    return oldDelegate.edgeColor != edgeColor ||
        oldDelegate.activeEdgeColor != activeEdgeColor ||
        oldDelegate.edges != edges ||
        oldDelegate.movingIds != movingIds ||
        !setEquals(oldDelegate.selectedPathIds, selectedPathIds) ||
        !setEquals(oldDelegate.focusedIds, focusedIds);
  }
}

enum _PenAction { write, erase, lasso, branch, relationship }

class _PenArenaMember implements GestureArenaMember {
  const _PenArenaMember();
  @override
  void acceptGesture(int pointer) {}
  @override
  void rejectGesture(int pointer) {}
}

class _PenGesture {
  _PenGesture({
    required this.pointer,
    required this.action,
    required this.source,
    required this.start,
    required this.origin,
    required this.accent,
    required this.ink,
    required this.controller,
    required bool dark,
  }) : tool = controller?.activeTool ?? InkToolKind.pen,
       hex = controller?.activeStrokeColorHex ?? '#2563EB',
       width = controller?.activeStrokeWidth ?? 3,
       opacity = controller?.activeStrokeOpacity ?? 1 {
    color = StylusController.resolveDisplayColor(hex, isDark: dark, tool: tool);
  }
  final int pointer;
  final _PenAction action;
  final String? source;
  final Offset start, origin;
  final Color accent;
  final bool ink;
  final StylusController? controller;
  final InkToolKind tool;
  final String hex;
  final double width, opacity;
  late final Color color;
  InkStrokeScope get scope =>
      source == null ? InkStrokeScope.canvas : InkStrokeScope.node;
  final path = <Offset>[];
  final points = <InkPoint>[];
  final erased = <String>{}, deleted = <String>{};
  final paths = <String, List<Offset>>{}, curves = <String, List<Offset>>{};
}
