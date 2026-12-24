import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:aether_ui/aether_ui.dart';
import 'package:aether_window/aether_window.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/markdown_node_content.dart';
import '../canvas/mind_map_canvas.dart';
import '../canvas/rich_node_body.dart';
import '../models/mind_map_project.dart';
import '../models/mind_node.dart';
import '../models/node_template.dart';
import '../services/ai_service.dart';
import '../services/attachment_service.dart';
import '../services/export_file_service.dart';
import '../services/media_preview_service.dart';
import '../services/mind_map_io_codec.dart';
import '../state/mind_map_controller.dart';
import '../theme/node_palette.dart';
import 'ai_assistant_widgets.dart';
import 'canvas_find_bar.dart';
import 'deliverables_hub_page.dart';
import 'exmind_dialog.dart';
import 'github_auth_dialog.dart';
import 'harness_widgets.dart';
import 'import_export_dialog.dart';
import 'left_global_sidebar.dart';
import 'node_inspector.dart';
import 'node_template_dialogs.dart';
import 'project_todo_floating_sidebar.dart';
import 'settings_page.dart';
import 'shortcuts_cheatsheet_sheet.dart';
import 'workbench_center_overlay.dart';
import 'workbench_chrome.dart';

enum _CenterOverlayKind {
  settings,
  deliverables,
  mediaLightbox,
  shortcuts,
}

/// XMind 风格全画布沉浸工作台：单层悬浮标题/工具胶囊 + 右侧图形检视器 + 底部轻量胶囊。
class WorkbenchPage extends StatefulWidget {
  const WorkbenchPage({
    super.key,
    required this.controller,
    this.windowController,
  });

  final MindMapController controller;
  final AetherWindowController? windowController;

  @override
  State<WorkbenchPage> createState() => _WorkbenchPageState();
}

class _WorkbenchPageState extends State<WorkbenchPage>
    with TickerProviderStateMixin {
  static const double _defaultInspectorWidth = 288.0;
  static const double _minInspectorWidth = 252.0;
  static const double _maxInspectorWidth = 400.0;
  static const double _defaultLeftSidebarWidth = 272.0;
  static const double _minLeftSidebarWidth = 224.0;
  static const double _maxLeftSidebarWidth = 380.0;

  final CanvasViewportController _viewportController =
      CanvasViewportController();
  final AetherOverlayController _paletteController = AetherOverlayController();
  final FocusNode _shortcutFocusNode = FocusNode(debugLabel: 'workbench');
  late final AetherSpringController _panelSpring = AetherSpringController(
    spec: AetherMotionTokens.sheetSmooth,
    value: 0.0,
  );
  late final AetherSpringController _leftSidebarSpring = AetherSpringController(
    spec: AetherMotionTokens.sheetSmooth,
    value: 0.0,
  );
  late final AnimationController _centerOverlayAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    reverseDuration: const Duration(milliseconds: 160),
  );
  late final CurvedAnimation _centerOverlayCurve = CurvedAnimation(
    parent: _centerOverlayAnim,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );
  late final AnimationController _sheetTransitionAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 290),
  );
  final GlobalKey _canvasBoundaryKey = GlobalKey();
  ui.Image? _outgoingSheetSnapshot;
  double _sheetTransitionDirection = 1.0;
  late final Listenable _sidebarsListenable = Listenable.merge(<Listenable>[
    _panelSpring,
    _leftSidebarSpring,
  ]);
  final GlobalKey _leftPillKey = GlobalKey();
  final GlobalKey _centerPillKey = GlobalKey();
  final GlobalKey _rightPillKey = GlobalKey();
  final GlobalKey _minBtnKey = GlobalKey();
  final GlobalKey _maxBtnKey = GlobalKey();
  final GlobalKey _closeBtnKey = GlobalKey();
  bool _hitReportPending = false;
  bool _didReportLoadedHitRegions = false;
  String? _lastReportedProjectName;
  Timer? _resizeHitReportTimer;
  bool _isProjectMenuOpen = false;
  bool _showInspector = false;
  int _inspectorTabIndex = 0;
  double _inspectorWidth = _defaultInspectorWidth;
  bool _hoverResizeHandle = false;
  bool _showLeftSidebar = false;
  int _leftTabIndex = 0;
  double _leftSidebarWidth = _defaultLeftSidebarWidth;
  bool _hoverLeftResizeHandle = false;
  bool _showFloatingTodoSidebar = false;
  bool _showFindBar = false;
  bool _showMinimap = false;
  bool _reduceMotion = false;

  _CenterOverlayKind? _activeCenterOverlay;
  _CenterOverlayKind? _renderedCenterOverlay;
  bool _settingsFocusAi = false;
  bool _settingsFocusMcp = false;
  bool _settingsFocusCloudSync = false;
  int _settingsOverlayEpoch = 0;
  bool _returnToDeliverablesAfterSettings = false;
  String? _lightboxNodeId;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleGlobalKeyEvent);
    _panelSpring.addListener(_onPanelSpringTick);
    _leftSidebarSpring.addListener(_onLeftSidebarSpringTick);
    _centerOverlayAnim.addStatusListener(_onCenterOverlayAnimStatus);
    _sheetTransitionAnim.addStatusListener(_onSheetTransitionStatus);
    widget.controller.uiScaleListenable.addListener(_onUiScaleChanged);
    widget.windowController?.addListener(_onWindowStateChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = AetherTheme.motionOf(context).reduceMotion;
    _reduceMotion = reduce;
    _panelSpring.reduceMotion = reduce;
    _leftSidebarSpring.reduceMotion = reduce;
    _scheduleHitRegionsReport();
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleGlobalKeyEvent);
    widget.controller.uiScaleListenable.removeListener(_onUiScaleChanged);
    widget.windowController?.removeListener(_onWindowStateChanged);
    _resizeHitReportTimer?.cancel();
    _panelSpring
      ..removeListener(_onPanelSpringTick)
      ..dispose();
    _leftSidebarSpring
      ..removeListener(_onLeftSidebarSpringTick)
      ..dispose();
    _centerOverlayAnim.removeStatusListener(_onCenterOverlayAnimStatus);
    _centerOverlayCurve.dispose();
    _centerOverlayAnim.dispose();
    _sheetTransitionAnim.removeStatusListener(_onSheetTransitionStatus);
    _sheetTransitionAnim.dispose();
    _outgoingSheetSnapshot?.dispose();
    _outgoingSheetSnapshot = null;
    _viewportController.dispose();
    _shortcutFocusNode.dispose();
    super.dispose();
  }

  void _onSheetTransitionStatus(AnimationStatus status) {
    if (!mounted) return;
    if (status == AnimationStatus.completed ||
        status == AnimationStatus.dismissed) {
      if (_outgoingSheetSnapshot != null) {
        _outgoingSheetSnapshot?.dispose();
        setState(() => _outgoingSheetSnapshot = null);
      }
    }
  }

  /// 捕获离场画布的零拷贝 GPU 纹理快照，并驱动方向感知的左右滑动 + 高斯模糊切页动画。
  void _performAnimatedSheetSwitch({
    required double direction,
    required VoidCallback action,
  }) {
    if (_reduceMotion) {
      action();
      return;
    }

    ui.Image? snapshot;
    final ro = _canvasBoundaryKey.currentContext?.findRenderObject();
    if (ro is RenderRepaintBoundary &&
        !ro.debugNeedsPaint &&
        ro.hasSize &&
        !ro.size.isEmpty) {
      try {
        final dpr = MediaQuery.devicePixelRatioOf(context);
        // 离场快照本身将叠加高斯动态模糊，采用 0.6x 像素比可减少 60%+ GPU 像素吞吐且观感一致
        final snapRatio = (dpr * 0.6).clamp(0.75, 1.0);
        snapshot = ro.toImageSync(pixelRatio: snapRatio);
      } catch (_) {
        snapshot = null;
      }
    }

    _outgoingSheetSnapshot?.dispose();
    _outgoingSheetSnapshot = snapshot;
    _sheetTransitionDirection = direction;

    action();
    _sheetTransitionAnim.forward(from: 0.0);
  }

  void _handleSelectSheet(String sheetId) {
    final project = widget.controller.activeProject;
    if (project == null || project.activeSheetId == sheetId) return;
    final sheets = project.resolvedSheets;
    final oldIdx = sheets.indexWhere((s) => s.id == project.activeSheetId);
    final newIdx = sheets.indexWhere((s) => s.id == sheetId);
    final dir = (oldIdx >= 0 && newIdx >= 0 && newIdx < oldIdx) ? -1.0 : 1.0;
    _performAnimatedSheetSwitch(
      direction: dir,
      action: () => widget.controller.switchSheet(sheetId),
    );
  }

  void _handleAddSheet() {
    _performAnimatedSheetSwitch(
      direction: 1.0,
      action: widget.controller.addSheet,
    );
  }

  void _handleDeleteSheet(String sheetId) {
    final project = widget.controller.activeProject;
    if (project == null || project.resolvedSheets.length <= 1) return;
    _performAnimatedSheetSwitch(
      direction: -1.0,
      action: () => widget.controller.deleteSheet(sheetId),
    );
  }

  void _onCenterOverlayAnimStatus(AnimationStatus status) {
    if (!mounted) return;
    if (status == AnimationStatus.dismissed && _activeCenterOverlay == null) {
      if (_renderedCenterOverlay != null) {
        setState(() {
          _renderedCenterOverlay = null;
          _returnToDeliverablesAfterSettings = false;
        });
      }
      _scheduleHitRegionsReport();
    }
  }

  void _onWindowStateChanged() {
    if (!mounted) return;
    _scheduleDebouncedHitRegionsReport();
  }

  void _onUiScaleChanged() {
    if (!mounted) return;
    _scheduleDebouncedHitRegionsReport();
  }

  void _scheduleDebouncedHitRegionsReport() {
    if (widget.windowController == null || _hasModalAbove) return;
    _resizeHitReportTimer?.cancel();
    _resizeHitReportTimer = Timer(const Duration(milliseconds: 64), () {
      if (mounted) _scheduleHitRegionsReport();
    });
  }

  void _onPanelSpringTick() {
    if (!mounted) return;
    // 动画每一帧都实时同步 Windows 顶部按钮坐标，保证展开/收回过程中按钮始终可点
    _scheduleHitRegionsReport();
    if (!_panelSpring.isAnimating) {
      setState(() {});
    }
  }

  void _onLeftSidebarSpringTick() {
    if (!mounted) return;
    _scheduleHitRegionsReport();
    if (!_leftSidebarSpring.isAnimating) {
      setState(() {});
    }
  }

  void _setInspectorVisible(bool visible) {
    if (_showInspector == visible) return;
    setState(() => _showInspector = visible);
    _panelSpring.animateTo(visible ? 1.0 : 0.0);
    _scheduleHitRegionsReport();
  }

  void _setLeftSidebarVisible(bool visible, {int? tabIndex}) {
    final tabChanged = tabIndex != null && tabIndex != _leftTabIndex;
    if (_showLeftSidebar == visible && !tabChanged) return;
    setState(() {
      _showLeftSidebar = visible;
      if (tabIndex != null) _leftTabIndex = tabIndex;
    });
    _leftSidebarSpring.animateTo(visible ? 1.0 : 0.0);
    _scheduleHitRegionsReport();
  }

  void _scheduleHitRegionsReport() {
    final window = widget.windowController;
    if (window == null || _hitReportPending || _hasModalAbove) return;
    _hitReportPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _hitReportPending = false;
      if (!mounted || _hasModalAbove) return;
      final dpr = View.of(context).devicePixelRatio;
      final uiScale = widget.controller.uiScale;
      final rects = <Rect>[];
      Rect maxRect = Rect.zero;
      final keysToReport = _renderedCenterOverlay != null
          ? <GlobalKey>[_minBtnKey, _maxBtnKey, _closeBtnKey]
          : <GlobalKey>[
              _leftPillKey,
              _centerPillKey,
              _rightPillKey,
              _minBtnKey,
              _maxBtnKey,
              _closeBtnKey,
            ];
      for (final key in keysToReport) {
        final box = key.currentContext?.findRenderObject() as RenderBox?;
        if (box == null || !box.hasSize) continue;
        // 通过完整变换矩阵换算到真实窗口逻辑坐标，精确兼容任意 uiScale 缩放
        final rect = MatrixUtils.transformRect(
          box.getTransformTo(null),
          Offset.zero & box.size,
        );
        if (key == _maxBtnKey) maxRect = rect;
        rects.add(rect);
      }
      if (rects.isNotEmpty) {
        _didReportLoadedHitRegions = true;
      }
      unawaited(
        window.setHitRegions(
          AetherWindowHitGeometry(
            titleBarHeight: 48.0 * uiScale,
            maximizeButtonRect: maxRect,
            interactiveRects: rects,
            dpr: dpr,
          ),
        ),
      );
    });
  }

  bool get _hasModalAbove => ModalRoute.of(context)?.isCurrent != true;

  bool _isTextInputFocused() {
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null || focus.context == null) return false;
    final ctx = focus.context!;
    if (ctx.widget is EditableText) return true;
    return ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool _handleGlobalKeyEvent(KeyEvent event) {
    if (!mounted || event is! KeyDownEvent) return false;
    if (_hasModalAbove) return false;

    if (_activeCenterOverlay != null) {
      if (event.logicalKey == LogicalKeyboardKey.escape) {
        _closeCenterOverlay();
        return true;
      }
      return false;
    }

    if (_isProjectMenuOpen ||
        _paletteController.isOpen ||
        widget.controller.isEditing ||
        _isTextInputFocused()) {
      return false;
    }

    final ctrl = widget.controller;
    final key = event.logicalKey;
    final hw = HardwareKeyboard.instance;
    final isPrimaryMod = hw.isControlPressed || hw.isMetaPressed;
    final isShift = hw.isShiftPressed;
    final isAlt = hw.isAltPressed;

    if (isPrimaryMod && isAlt) {
      final selectedId = ctrl.selectedNodeId;
      if (key == LogicalKeyboardKey.keyC && selectedId != null) {
        if (ctrl.copyNodeStyle(selectedId)) {
          AetherToastManager.of(context).show(
            '已复制节点样式，选中其他节点按 Ctrl+Alt+V 粘贴',
            tone: AetherFeedbackTone.info,
          );
          return true;
        }
      }
      if (key == LogicalKeyboardKey.keyV &&
          ctrl.hasCopiedNodeStyle &&
          ctrl.selectedCount > 0) {
        final pasted = ctrl.pasteNodeStyleToNodes(ctrl.selectedNodeIds);
        if (pasted > 0) {
          AetherToastManager.of(context).show(
            pasted > 1 ? '已将样式粘贴到 $pasted 个节点' : '已粘贴节点样式',
            tone: AetherFeedbackTone.success,
          );
          return true;
        }
      }
      return false;
    }

    if (isPrimaryMod && !isAlt) {
      if (key == LogicalKeyboardKey.keyZ) {
        if (isShift) {
          ctrl.redo();
        } else {
          ctrl.undo();
        }
        return true;
      }
      if (key == LogicalKeyboardKey.keyY) {
        ctrl.redo();
        return true;
      }
      if (key == LogicalKeyboardKey.keyA) {
        ctrl.selectAllVisibleNodes();
        return true;
      }
      if (key == LogicalKeyboardKey.keyC && ctrl.selectedCount > 0) {
        unawaited(_handleCopyNodes());
        return true;
      }
      if (key == LogicalKeyboardKey.keyX && ctrl.selectedCount > 0) {
        unawaited(_handleCutNodes());
        return true;
      }
      if (key == LogicalKeyboardKey.keyV) {
        unawaited(_handlePasteNodes());
        return true;
      }
      if (key == LogicalKeyboardKey.digit0 ||
          key == LogicalKeyboardKey.numpad0) {
        _viewportController.fitToScreen();
        return true;
      }
      if (key == LogicalKeyboardKey.digit1 ||
          key == LogicalKeyboardKey.numpad1) {
        _viewportController.resetZoom();
        return true;
      }
      if (key == LogicalKeyboardKey.equal ||
          key == LogicalKeyboardKey.add ||
          key == LogicalKeyboardKey.numpadAdd) {
        _viewportController.zoomIn();
        return true;
      }
      if (key == LogicalKeyboardKey.minus ||
          key == LogicalKeyboardKey.numpadSubtract) {
        _viewportController.zoomOut();
        return true;
      }
      if (key == LogicalKeyboardKey.slash ||
          key == LogicalKeyboardKey.numpadDivide) {
        if (isShift) {
          _openShortcutsCheatsheet();
          return true;
        }
        if (ctrl.selectedNodeId != null) {
          ctrl.toggleCollapse(ctrl.selectedNodeId!);
          return true;
        }
      }
      if (key == LogicalKeyboardKey.backslash) {
        _setLeftSidebarVisible(!_showLeftSidebar);
        return true;
      }
      if (isShift && key == LogicalKeyboardKey.keyT) {
        setState(() => _showFloatingTodoSidebar = !_showFloatingTodoSidebar);
        return true;
      }
      if (isShift && key == LogicalKeyboardKey.keyN) {
        unawaited(
          _handleInsertFromTemplate(
            targetParentId: ctrl.selectedNodeId,
            floatingRelativeToRoot: ctrl.selectedNodeId == null
                ? _viewportController.viewportCenterRelativeToRoot()
                : null,
          ),
        );
        return true;
      }
      if (isShift && key == LogicalKeyboardKey.keyR && ctrl.selectedNodeId != null) {
        return _viewportController.startAddRelationship(ctrl.selectedNodeId!);
      }
      if (isShift && key == LogicalKeyboardKey.keyB && ctrl.selectedCount > 0) {
        final id = ctrl.addBoundaryForNodes(ctrl.selectedNodeIds);
        if (id != null) {
          AetherToastManager.of(context).show(
            '已添加外框分组（点击标题可编辑或删除）',
            tone: AetherFeedbackTone.success,
          );
          return true;
        }
      }
      if (isShift && key == LogicalKeyboardKey.keyS && ctrl.selectedCount > 0) {
        final id = ctrl.addSummaryForNodes(ctrl.selectedNodeIds);
        if (id != null) {
          AetherToastManager.of(context).show(
            '已添加分支概要（点击概要卡片可编辑或删除）',
            tone: AetherFeedbackTone.success,
          );
          return true;
        }
      }
      if (isShift && key == LogicalKeyboardKey.keyE) {
        unawaited(_openImportExportHub());
        return true;
      }
      if (!isShift && key == LogicalKeyboardKey.keyM) {
        setState(() => _showMinimap = !_showMinimap);
        return true;
      }
      if (key == LogicalKeyboardKey.keyF) {
        if (isShift) {
          if (ctrl.isDrilledDown &&
              ctrl.selectedNodeId == ctrl.drillDownRootId) {
            ctrl.exitDrillDown();
            return true;
          }
          final targetId = ctrl.selectedNodeId;
          if (targetId != null && ctrl.enterDrillDown(targetId)) {
            return true;
          }
          if (ctrl.isDrilledDown) {
            ctrl.exitDrillDown();
            return true;
          }
          return false;
        }
        setState(() => _showFindBar = true);
        return true;
      }
      return false;
    }

    if (isAlt && !isPrimaryMod) {
      final selectedId = ctrl.selectedNodeId;
      if (selectedId != null) {
        if (key == LogicalKeyboardKey.arrowUp) {
          return ctrl.reorderNode(selectedId, -1);
        }
        if (key == LogicalKeyboardKey.arrowDown) {
          return ctrl.reorderNode(selectedId, 1);
        }
        if (key == LogicalKeyboardKey.keyE) {
          final node = ctrl.activeProject?.nodes[selectedId];
          if (node != null && node.supportsContentCollapse) {
            ctrl.toggleNodeContentCollapsed(selectedId);
            return true;
          }
        }
        if (key == LogicalKeyboardKey.keyP) {
          final node = ctrl.activeProject?.nodes[selectedId];
          if (node != null && node.kind == NodeKind.file) {
            final cur =
                node.payload?.fileDisplayMode ?? FileNodeDisplayMode.badgeCard;
            ctrl.setFileNodeDisplayMode(
              selectedId,
              cur == FileNodeDisplayMode.inlinePreview
                  ? FileNodeDisplayMode.badgeCard
                  : FileNodeDisplayMode.inlinePreview,
            );
            return true;
          }
        }
        if (key == LogicalKeyboardKey.keyL) {
          final project = ctrl.activeProject;
          final node = project?.nodes[selectedId];
          if (isShift) {
            final hasConnectedSelected = project != null &&
                ctrl.selectedNodeIds.any((id) {
                  final n = project.nodes[id];
                  return n != null && !n.isRoot && !n.isFloating;
                });
            if ((node != null && !node.isRoot && !node.isFloating) ||
                hasConnectedSelected) {
              return _viewportController.detachNodeFromParent(selectedId);
            }
            return false;
          }
          final hasFloatingSelected = project != null &&
              ctrl.selectedNodeIds
                  .any((id) => project.nodes[id]?.isFloating ?? false);
          if ((node?.isFloating ?? false) || hasFloatingSelected) {
            return _viewportController.startConnectToParent(selectedId);
          }
        }
      }
      return false;
    }

    if (key == LogicalKeyboardKey.escape) {
      if (_showFindBar) {
        setState(() => _showFindBar = false);
        ctrl.clearSearchHighlights();
        return true;
      }
      if (_viewportController.cancelAddRelationship()) {
        return true;
      }
      if (_viewportController.cancelConnectToParent()) {
        return true;
      }
      if (_viewportController.clearEdgeSelection()) {
        return true;
      }
      if (ctrl.exitDrillDown()) {
        return true;
      }
      if (ctrl.selectedCount > 0) {
        ctrl.clearSelection();
        return true;
      }
    }

    if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight) {
      return _viewportController.navigateDirection(key);
    }

    // 以下单键/Shift 组合操作需要有选中节点
    final selectedId = ctrl.selectedNodeId;
    if (selectedId == null && ctrl.selectedCount == 0) return false;

    if (key == LogicalKeyboardKey.delete ||
        key == LogicalKeyboardKey.backspace) {
      ctrl.deleteSelectedNodes();
      return true;
    }
    if (selectedId == null) return false;

    if (key == LogicalKeyboardKey.tab) {
      if (isShift) {
        ctrl.insertParentNode(selectedId);
      } else {
        ctrl.addChildNode(selectedId);
      }
      return true;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      ctrl.addSiblingNode(selectedId, insertBefore: isShift);
      return true;
    }
    if (key == LogicalKeyboardKey.f2) {
      ctrl.startEditing(selectedId);
      return true;
    }
    if (key == LogicalKeyboardKey.space) {
      final node = ctrl.selectedNode;
      if (node != null && node.isTask) {
        ctrl.toggleDone(selectedId);
        return true;
      }
    }
    return false;
  }

  Future<void> _handleCopyNodes() async {
    final ctrl = widget.controller;
    final count = ctrl.topLevelSelectedNodeIds().length;
    final md = ctrl.copySelectedNodes();
    if (md == null) return;
    await Clipboard.setData(ClipboardData(text: md));
    if (!mounted) return;
    AetherToastManager.of(context).show(
      count > 1 ? '已复制 $count 个节点及分支' : '已复制节点/子树',
      tone: AetherFeedbackTone.info,
    );
  }

  Future<void> _handleCutNodes() async {
    final ctrl = widget.controller;
    final count = ctrl.topLevelSelectedNodeIds(excludeRoot: true).length;
    if (count == 0) {
      if (ctrl.selectedNode?.isRoot == true && mounted) {
        AetherToastManager.of(context).show(
          '中心根节点不可剪切',
          tone: AetherFeedbackTone.warning,
        );
      }
      return;
    }
    final md = ctrl.cutSelectedNodes();
    if (md == null) return;
    await Clipboard.setData(ClipboardData(text: md));
    if (!mounted) return;
    AetherToastManager.of(context).show(
      count > 1 ? '已剪切 $count 个节点及分支（Ctrl+Z 可撤销）' : '已剪切节点/子树（Ctrl+Z 可撤销）',
      tone: AetherFeedbackTone.info,
    );
  }

  Future<void> _handlePasteNodes({
    String? targetParentId,
    Offset? floatingRelativeToRoot,
  }) async {
    final ctrl = widget.controller;
    if (ctrl.activeProject == null) return;

    final String? resolvedParentId;
    final Offset? resolvedFloatingPos;
    if (targetParentId != null) {
      resolvedParentId = targetParentId;
      resolvedFloatingPos = null;
    } else if (floatingRelativeToRoot != null) {
      resolvedParentId = null;
      resolvedFloatingPos = floatingRelativeToRoot;
    } else if (ctrl.selectedNodeId != null) {
      resolvedParentId = ctrl.selectedNodeId;
      resolvedFloatingPos = null;
    } else {
      resolvedParentId = null;
      resolvedFloatingPos = _viewportController.viewportCenterRelativeToRoot();
    }

    ClipboardData? clipData;
    try {
      clipData = await Clipboard.getData(Clipboard.kTextPlain);
    } catch (_) {
      clipData = null;
    }
    if (!mounted) return;

    final clipText = clipData?.text ?? '';
    final trimmed = clipText.trim();

    // 当剪贴板无文本时，优先探测系统剪贴板位图（截图直接粘贴为独立图片节点）
    if (trimmed.isEmpty &&
        !ctrl.hasInternalClipboard &&
        MediaPreviewService.instance.supportsLocalMedia) {
      final pastedImg = await MediaPreviewService.instance
          .readClipboardImageToFile(ctrl.activeProject!.id);
      if (!mounted) return;
      if (pastedImg != null) {
        ctrl.addRichNode(
          parentId: resolvedParentId,
          floatingRelativeToRoot: resolvedFloatingPos,
          kind: NodeKind.image,
          title: pastedImg.name,
          payload: NodePayload(
            imageLocalPath: pastedImg.localPath,
            imageManagedPath: pastedImg.managedPath,
            imageNaturalWidth: pastedImg.naturalWidth,
            imageNaturalHeight: pastedImg.naturalHeight,
            displayWidth: 248.0,
          ),
        );
        AetherToastManager.of(context).show(
          '已从剪贴板粘贴为图片节点',
          tone: AetherFeedbackTone.success,
        );
        return;
      }
    }

    if (ctrl.hasInternalClipboard &&
        (trimmed.isEmpty ||
            trimmed == ctrl.lastCopiedPlainText?.trim())) {
      final pasted = ctrl.pasteInternalSubtrees(
        targetParentId: resolvedParentId,
        floatingRelativeToRoot: resolvedFloatingPos,
      );
      if (pasted > 0 && mounted) {
        AetherToastManager.of(context).show(
          pasted > 1 ? '已粘贴 $pasted 个节点及分支' : '已粘贴节点/子树',
          tone: AetherFeedbackTone.success,
        );
      }
      return;
    }

    if (trimmed.isEmpty) return;

    // 单条 http(s) 网址直接智能生成网页书签节点
    final singleUrlUri = (!trimmed.contains('\n') && !trimmed.contains(' '))
        ? Uri.tryParse(trimmed)
        : null;
    if (singleUrlUri != null &&
        (singleUrlUri.scheme == 'http' || singleUrlUri.scheme == 'https') &&
        singleUrlUri.host.isNotEmpty) {
      ctrl.addRichNode(
        parentId: resolvedParentId,
        floatingRelativeToRoot: resolvedFloatingPos,
        kind: NodeKind.link,
        title: singleUrlUri.host,
        payload: NodePayload(
          linkUrl: trimmed,
          linkDomain: singleUrlUri.host,
        ),
      );
      if (mounted) {
        AetherToastManager.of(context).show(
          '已识别网址并创建网页书签节点',
          tone: AetherFeedbackTone.success,
        );
      }
      return;
    }

    if (shouldPromptMarkdownPasteChoice(clipText)) {
      final drafts = parseMarkdownOutlineForPaste(clipText);
      final splitCount = countDraftNodes(drafts);
      if (splitCount <= 0) return;

      final choice = await showExMindDialog<MarkdownPasteMode>(
        context: context,
        builder: (_) => MarkdownPasteChoiceDialog(
          rawText: clipText,
          splitNodeCount: splitCount,
        ),
      );
      if (choice == null || !mounted) return;

      if (choice == MarkdownPasteMode.split) {
        final added = ctrl.pasteMarkdownSplitAsNodes(
          clipText,
          targetParentId: resolvedParentId,
          floatingRelativeToRoot: resolvedFloatingPos,
        );
        if (added > 0 && mounted) {
          AetherToastManager.of(context).show(
            '已自动分段粘贴 $added 个节点（Ctrl+Z 可撤销）',
            tone: AetherFeedbackTone.success,
          );
        }
      } else {
        final id = ctrl.pasteRawTextAsNode(
          clipText,
          targetParentId: resolvedParentId,
          floatingRelativeToRoot: resolvedFloatingPos,
        );
        if (id != null && mounted) {
          AetherToastManager.of(context).show(
            '已按原文粘贴为 1 个节点',
            tone: AetherFeedbackTone.success,
          );
        }
      }
      return;
    }

    final id = ctrl.pasteRawTextAsNode(
      clipText,
      targetParentId: resolvedParentId,
      floatingRelativeToRoot: resolvedFloatingPos,
    );
    if (id != null && mounted) {
      AetherToastManager.of(context).show(
        '已粘贴为新节点',
        tone: AetherFeedbackTone.success,
      );
    }
  }

  void _openQuickSearch() {
    if (_hasModalAbove ||
        _activeCenterOverlay != null ||
        widget.controller.activeProject == null) {
      return;
    }
    _paletteController.open();
  }

  Future<void> _promptRenameSheet(MindCanvasSheet sheet) async {
    final next = await showExMindPromptDialog(
      context: context,
      title: '重命名画布',
      initialValue: sheet.title,
      hintText: '画布名称',
      confirmLabel: '保存',
    );
    if (!mounted || next == null || next.trim().isEmpty) return;
    widget.controller.renameSheet(sheet.id, next);
  }

  Future<void> _openGitHubAuthWizard() async {
    if (_hasModalAbove) return;
    final summary = await showGitHubAuthDialog(
      context,
      controller: widget.controller,
    );
    if (!mounted || summary == null) return;
    AetherToastManager.of(context).show(
      summary.repoCreated
          ? '已登录 @${summary.accountLogin} 并自动创建私有库 ${summary.repoFullName}'
          : '已登录 @${summary.accountLogin}：${summary.initialSyncMessage}',
      tone: AetherFeedbackTone.success,
    );
  }

  Future<void> _openImportExportHub() async {
    final project = widget.controller.activeProject;
    if (project == null || _hasModalAbove) return;
    final action = await showImportExportDialog(
      context,
      projectName: project.name,
    );
    if (!mounted || action == null) return;
    await _runImportExportAction(action);
  }

  Future<void> _runImportExportAction(ImportExportAction action) async {
    final ctrl = widget.controller;
    final project = ctrl.activeProject;
    if (project == null) return;

    switch (action) {
      case ImportExportAction.exportPng:
        final bytes =
            await _viewportController.captureScenePngBytes(pixelRatio: 2.0);
        if (!mounted) return;
        if (bytes == null || bytes.isEmpty) {
          AetherToastManager.of(context).show(
            '未能渲染高清导图图像',
            tone: AetherFeedbackTone.danger,
          );
          return;
        }
        final saved = await ExportFileService.instance.saveBinaryFile(
          suggestedFileName: '${project.name}.png',
          bytes: bytes,
          filterLabel: 'PNG 高清图片',
          extension: 'png',
        );
        if (!mounted || saved == null) return;
        AetherToastManager.of(context).show(
          '已导出高清 PNG：$saved',
          tone: AetherFeedbackTone.success,
        );
      case ImportExportAction.copyPng:
        final bytes =
            await _viewportController.captureScenePngBytes(pixelRatio: 2.0);
        if (!mounted) return;
        if (bytes == null || bytes.isEmpty) {
          AetherToastManager.of(context).show(
            '未能渲染高清导图图像',
            tone: AetherFeedbackTone.danger,
          );
          return;
        }
        final copied =
            await ExportFileService.instance.copyPngToClipboard(bytes);
        if (!mounted) return;
        AetherToastManager.of(context).show(
          copied ? '已复制高清导图到剪贴板，可直接粘贴发送' : '当前平台暂不支持直接复制图片到剪贴板',
          tone: copied
              ? AetherFeedbackTone.success
              : AetherFeedbackTone.warning,
        );
      case ImportExportAction.exportMarkdown:
        final md = MindMapIoCodec.exportProjectToMarkdown(project);
        final saved = await ExportFileService.instance.saveTextFile(
          suggestedFileName: '${project.name}.md',
          content: md,
          filterLabel: 'Markdown 文档',
          extension: 'md',
        );
        if (!mounted) return;
        if (saved != null) {
          AetherToastManager.of(context).show(
            '已导出 Markdown：$saved',
            tone: AetherFeedbackTone.success,
          );
        } else if (!ExportFileService.instance.supportsLocalDialogs) {
          await Clipboard.setData(ClipboardData(text: md));
          if (!mounted) return;
          AetherToastManager.of(context).show(
            '已复制导出 Markdown 到剪贴板',
            tone: AetherFeedbackTone.success,
          );
        }
      case ImportExportAction.exportJson:
        final jsonText = MindMapIoCodec.exportProjectToJson(project);
        final saved = await ExportFileService.instance.saveTextFile(
          suggestedFileName: '${project.name}.json',
          content: jsonText,
          filterLabel: 'ExMind JSON 备份',
          extension: 'json',
        );
        if (!mounted) return;
        if (saved != null) {
          AetherToastManager.of(context).show(
            '已导出 JSON 备份：$saved',
            tone: AetherFeedbackTone.success,
          );
        } else if (!ExportFileService.instance.supportsLocalDialogs) {
          await Clipboard.setData(ClipboardData(text: jsonText));
          if (!mounted) return;
          AetherToastManager.of(context).show(
            '已复制导出 JSON 到剪贴板',
            tone: AetherFeedbackTone.success,
          );
        }
      case ImportExportAction.importFile:
        final picked = await ExportFileService.instance.pickImportFile();
        if (!mounted || picked == null) return;
        try {
          final lower = picked.name.toLowerCase();
          final baseName = picked.name.replaceFirst(RegExp(r'\.[^.]+$'), '');
          final MindMapProject imported;
          if (lower.endsWith('.xmind')) {
            imported = MindMapIoCodec.importProjectFromXmindBytes(
              picked.bytes,
              fallbackName: baseName,
            );
          } else if (lower.endsWith('.json')) {
            imported = MindMapIoCodec.importProjectFromJson(
              utf8.decode(picked.bytes, allowMalformed: true),
              fallbackName: baseName,
            );
          } else {
            imported = MindMapIoCodec.importProjectFromMarkdown(
              utf8.decode(picked.bytes, allowMalformed: true),
              fallbackTitle: baseName,
            );
          }
          await ctrl.importProject(imported);
          if (!mounted) return;
          AetherToastManager.of(context).show(
            '已导入导图「${imported.name}」（共 ${imported.nodes.length} 个主题）',
            tone: AetherFeedbackTone.success,
          );
        } catch (e) {
          if (!mounted) return;
          AetherToastManager.of(context).show(
            '导入失败：$e',
            tone: AetherFeedbackTone.danger,
          );
        }
    }
  }

  void _openSettings({
    bool focusAiSection = false,
    bool focusMcpSection = false,
    bool focusCloudSyncSection = false,
    bool returnToDeliverables = false,
  }) {
    if (_hasModalAbove) return;
    if (widget.controller.isEditing) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    setState(() {
      _settingsFocusAi = focusAiSection;
      _settingsFocusMcp = focusMcpSection;
      _settingsFocusCloudSync = focusCloudSyncSection;
      _settingsOverlayEpoch++;
      _returnToDeliverablesAfterSettings = returnToDeliverables;
      _activeCenterOverlay = _CenterOverlayKind.settings;
      _renderedCenterOverlay = _CenterOverlayKind.settings;
    });
    if (_reduceMotion) {
      _centerOverlayAnim.value = 1.0;
    } else {
      _centerOverlayAnim.forward();
    }
    _scheduleHitRegionsReport();
  }

  void _openDeliverablesHub() {
    if (_hasModalAbove) return;
    if (widget.controller.isEditing) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    setState(() {
      _returnToDeliverablesAfterSettings = false;
      _activeCenterOverlay = _CenterOverlayKind.deliverables;
      _renderedCenterOverlay = _CenterOverlayKind.deliverables;
    });
    if (_reduceMotion) {
      _centerOverlayAnim.value = 1.0;
    } else {
      _centerOverlayAnim.forward();
    }
    _scheduleHitRegionsReport();
  }

  void _openMediaLightbox(String nodeId) {
    if (_hasModalAbove) return;
    if (widget.controller.isEditing) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    setState(() {
      _lightboxNodeId = nodeId;
      _returnToDeliverablesAfterSettings = false;
      _activeCenterOverlay = _CenterOverlayKind.mediaLightbox;
      _renderedCenterOverlay = _CenterOverlayKind.mediaLightbox;
    });
    if (_reduceMotion) {
      _centerOverlayAnim.value = 1.0;
    } else {
      _centerOverlayAnim.forward();
    }
    _scheduleHitRegionsReport();
  }

  void _openShortcutsCheatsheet() {
    if (_hasModalAbove) return;
    if (widget.controller.isEditing) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    setState(() {
      _returnToDeliverablesAfterSettings = false;
      _activeCenterOverlay = _CenterOverlayKind.shortcuts;
      _renderedCenterOverlay = _CenterOverlayKind.shortcuts;
    });
    if (_reduceMotion) {
      _centerOverlayAnim.value = 1.0;
    } else {
      _centerOverlayAnim.forward();
    }
    _scheduleHitRegionsReport();
  }

  void _focusAndRevealNode(String nodeId) {
    final expandedAncestors = widget.controller.revealNode(nodeId);
    if (expandedAncestors) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _viewportController.centerOnNode(nodeId);
      });
    } else {
      _viewportController.centerOnNode(nodeId);
    }
  }

  Future<void> _handleInsertImageNode({
    String? targetParentId,
    Offset? floatingRelativeToRoot,
  }) async {
    final ctrl = widget.controller;
    if (ctrl.activeProject == null) return;
    final picked = await MediaPreviewService.instance.pickImageFiles();
    if (!mounted || picked.isEmpty) return;

    for (var i = 0; i < picked.length; i++) {
      final item = picked[i];
      final pos = floatingRelativeToRoot == null
          ? null
          : floatingRelativeToRoot + Offset(0, i * 180.0);
      ctrl.addRichNode(
        parentId: targetParentId,
        floatingRelativeToRoot: pos,
        kind: NodeKind.image,
        title: item.name,
        payload: NodePayload(
          imageLocalPath: item.localPath,
          imageManagedPath: item.managedPath,
          imageWebUrl: item.webUrl,
          imageNaturalWidth: item.naturalWidth,
          imageNaturalHeight: item.naturalHeight,
          displayWidth: 248.0,
        ),
      );
    }
    AetherToastManager.of(context).show(
      picked.length > 1 ? '已插入 ${picked.length} 个图片节点' : '已插入图片节点',
      tone: AetherFeedbackTone.success,
    );
  }

  Future<FileNodeDisplayMode?> _promptFileNodeDisplayMode(
    String fileName,
  ) async {
    final badge = describeFileType(fileName);
    return showExMindDialog<FileNodeDisplayMode>(
      context: context,
      builder: (dialogCtx) => ExMindDialog(
        titleText: '选择文件节点呈现方式',
        width: 440,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '文件：$fileName（${badge.shortLabel}）\n插入后仍可随时按 Alt+P 或点击节点按钮切换形态。',
              style: const TextStyle(fontSize: 13, height: 1.45),
            ),
          ],
        ),
        actions: [
          AetherButton(
            label: '取消',
            variant: AetherButtonVariant.text,
            tone: AetherTone.neutral,
            size: AetherControlSize.small,
            onPressed: () => Navigator.of(dialogCtx).pop(),
          ),
          AetherButton(
            label: '文件类型与文件名',
            variant: AetherButtonVariant.outlined,
            tone: AetherTone.neutral,
            size: AetherControlSize.small,
            onPressed: () =>
                Navigator.of(dialogCtx).pop(FileNodeDisplayMode.badgeCard),
          ),
          AetherButton(
            label: '直接显示内容预览',
            variant: AetherButtonVariant.filled,
            size: AetherControlSize.small,
            onPressed: () =>
                Navigator.of(dialogCtx).pop(FileNodeDisplayMode.inlinePreview),
          ),
        ],
      ),
    );
  }

  Future<void> _handleInsertFileNode({
    String? targetParentId,
    Offset? floatingRelativeToRoot,
  }) async {
    final ctrl = widget.controller;
    if (ctrl.activeProject == null) return;
    final picked = await AttachmentService.instance.pickLocalFiles();
    if (!mounted || picked.isEmpty) return;

    final chosenMode = await _promptFileNodeDisplayMode(picked.first.name);
    if (!mounted || chosenMode == null) return;

    for (var i = 0; i < picked.length; i++) {
      final item = picked[i];
      final stat = await MediaPreviewService.instance.statLocalFile(item.path);
      final badge = describeFileType(item.name, item.mimeType);
      final pos = floatingRelativeToRoot == null
          ? null
          : floatingRelativeToRoot + Offset(0, i * 160.0);
      ctrl.addRichNode(
        parentId: targetParentId,
        floatingRelativeToRoot: pos,
        kind: NodeKind.file,
        title: item.name,
        payload: NodePayload(
          fileRef: AttachmentRef(
            id: 'file_${DateTime.now().microsecondsSinceEpoch}_$i',
            name: item.name,
            localPath: item.path,
            mimeType: item.mimeType,
          ),
          fileDisplayMode: chosenMode,
          fileSizeBytes: stat.sizeBytes,
          previewAspectRatio: badge.defaultAspectRatio,
          displayWidth:
              chosenMode == FileNodeDisplayMode.inlinePreview ? 280.0 : null,
        ),
      );
    }
    if (!mounted) return;
    AetherToastManager.of(context).show(
      chosenMode == FileNodeDisplayMode.inlinePreview
          ? '已插入文件预览节点'
          : '已插入文件卡片节点',
      tone: AetherFeedbackTone.success,
    );
  }

  static const Set<String> _droppedImageExts = <String>{
    'png',
    'jpg',
    'jpeg',
    'webp',
    'gif',
    'bmp',
  };

  Future<void> _handleExternalFilesDropped(
    List<String> filePaths, {
    String? targetParentId,
    Offset? floatingRelativeToRoot,
  }) async {
    final ctrl = widget.controller;
    if (ctrl.activeProject == null || filePaths.isEmpty) return;

    var imgCount = 0;
    var fileCount = 0;
    for (var i = 0; i < filePaths.length; i++) {
      final path = filePaths[i].trim();
      if (path.isEmpty) continue;
      final normalized = path.replaceAll('\\', '/');
      final name = normalized.contains('/')
          ? normalized.substring(normalized.lastIndexOf('/') + 1)
          : normalized;
      if (name.isEmpty) continue;
      final dotIdx = name.lastIndexOf('.');
      final ext = dotIdx >= 0 ? name.substring(dotIdx + 1).toLowerCase() : '';
      final pos = floatingRelativeToRoot == null
          ? null
          : floatingRelativeToRoot + Offset(0, i * 165.0);

      if (_droppedImageExts.contains(ext)) {
        final dims =
            await MediaPreviewService.instance.probeImageFileDimensions(path);
        if (!mounted) return;
        ctrl.addRichNode(
          parentId: targetParentId,
          floatingRelativeToRoot: pos,
          kind: NodeKind.image,
          title: name,
          payload: NodePayload(
            imageLocalPath: path,
            imageNaturalWidth: dims?.width,
            imageNaturalHeight: dims?.height,
            displayWidth: 260.0,
          ),
        );
        imgCount++;
      } else {
        final stat = await MediaPreviewService.instance.statLocalFile(path);
        if (!mounted) return;
        final badge = describeFileType(name);
        ctrl.addRichNode(
          parentId: targetParentId,
          floatingRelativeToRoot: pos,
          kind: NodeKind.file,
          title: name,
          payload: NodePayload(
            fileRef: AttachmentRef(
              id: 'drop_${DateTime.now().microsecondsSinceEpoch}_$i',
              name: name,
              localPath: path,
            ),
            fileDisplayMode: FileNodeDisplayMode.badgeCard,
            fileSizeBytes: stat.sizeBytes,
            previewAspectRatio: badge.defaultAspectRatio,
          ),
        );
        fileCount++;
      }
    }

    final total = imgCount + fileCount;
    if (total == 0 || !mounted) return;
    final msg = imgCount > 0 && fileCount == 0
        ? (imgCount > 1 ? '已拖入 $imgCount 个图片节点' : '已拖入图片节点')
        : (fileCount > 0 && imgCount == 0
            ? (fileCount > 1
                ? '已拖入 $fileCount 个文件节点（按 Alt+P 可切换内容预览）'
                : '已拖入文件节点（按 Alt+P 可切换内容预览）')
            : '已拖入 $imgCount 张图片与 $fileCount 个文件');
    AetherToastManager.of(context).show(msg, tone: AetherFeedbackTone.success);
  }

  Future<void> _handleOpenFileNodeExternal(String nodeId) async {
    final node = widget.controller.activeProject?.nodes[nodeId];
    if (node == null) return;
    final AttachmentRef ref;
    if (node.kind == NodeKind.file && node.payload?.fileRef != null) {
      ref = node.payload!.fileRef!;
    } else if (node.kind == NodeKind.image) {
      ref = AttachmentRef(
        id: node.id,
        name: node.title,
        localPath: node.payload?.effectiveImageLocalPath,
        webFallbackUrl: node.payload?.imageWebUrl,
      );
    } else {
      return;
    }
    final res = await AttachmentService.instance.openAttachment(ref);
    if (!mounted) return;
    AetherToastManager.of(context).show(
      res.message ?? (res.ok ? '已打开文件' : '打开文件失败'),
      tone: res.ok ? AetherFeedbackTone.info : AetherFeedbackTone.warning,
    );
  }

  Future<void> _handleRelocateNodeMedia(String nodeId) async {
    final node = widget.controller.activeProject?.nodes[nodeId];
    if (node == null) return;
    if (node.kind == NodeKind.image) {
      final picked = await MediaPreviewService.instance.pickImageFiles();
      if (!mounted || picked.isEmpty) return;
      final item = picked.first;
      final p = node.payload ?? NodePayload();
      widget.controller.updateNodePayload(
        nodeId,
        p.copyWith(
          imageLocalPath: item.localPath,
          imageNaturalWidth: item.naturalWidth ?? p.imageNaturalWidth,
          imageNaturalHeight: item.naturalHeight ?? p.imageNaturalHeight,
        ),
      );
      AetherToastManager.of(context).show(
        '已重新定位图片：${item.name}',
        tone: AetherFeedbackTone.success,
      );
      return;
    }
    if (node.kind == NodeKind.file) {
      final picked = await AttachmentService.instance.pickLocalFiles();
      if (!mounted || picked.isEmpty) return;
      final item = picked.first;
      final stat = await MediaPreviewService.instance.statLocalFile(item.path);
      final p = node.payload ?? NodePayload();
      final oldRef = p.fileRef;
      widget.controller.updateNodePayload(
        nodeId,
        p.copyWith(
          fileRef: (oldRef ?? AttachmentRef(id: node.id, name: item.name))
              .copyWith(
            name: item.name,
            localPath: item.path,
            mimeType: item.mimeType,
          ),
          fileSizeBytes: stat.sizeBytes,
          previewPage: 1,
        ),
        title: item.name,
      );
      if (!mounted) return;
      AetherToastManager.of(context).show(
        '已重新定位文件：${item.name}',
        tone: AetherFeedbackTone.success,
      );
    }
  }

  Future<void> _handleInsertFromTemplate({
    String? targetParentId,
    Offset? floatingRelativeToRoot,
  }) async {
    final ctrl = widget.controller;
    if (ctrl.activeProject == null || _hasModalAbove) return;
    final tpl = await showExMindDialog<NodeTemplate>(
      context: context,
      builder: (_) => NodeTemplatePickerDialog(
        customTemplates: ctrl.customTemplates,
        onDeleteCustomTemplate: ctrl.deleteCustomTemplate,
      ),
    );
    if (!mounted || tpl == null) return;
    if (tpl.requiresImagePicker) {
      await _handleInsertImageNode(
        targetParentId: targetParentId,
        floatingRelativeToRoot: floatingRelativeToRoot,
      );
      return;
    }
    if (tpl.requiresFilePicker) {
      await _handleInsertFileNode(
        targetParentId: targetParentId,
        floatingRelativeToRoot: floatingRelativeToRoot,
      );
      return;
    }
    final createdId = ctrl.insertNodeTemplate(
      tpl,
      parentId: targetParentId,
      floatingRelativeToRoot: floatingRelativeToRoot,
    );
    if (createdId != null && mounted) {
      AetherToastManager.of(context).show(
        '已从模板插入「${tpl.name}」',
        tone: AetherFeedbackTone.success,
      );
    }
  }

  Future<void> _handleConvertNodeKind(String nodeId) async {
    final ctrl = widget.controller;
    final node = ctrl.activeProject?.nodes[nodeId];
    if (node == null || _hasModalAbove) return;
    final target = await showExMindDialog<NodeKind>(
      context: context,
      builder: (_) => ConvertNodeKindDialog(currentKind: node.kind),
    );
    if (!mounted || target == null) return;
    final ok = ctrl.convertNodeKind(nodeId, target);
    if (ok && mounted) {
      AetherToastManager.of(context).show(
        '已转换为${target.label}（Ctrl+Z 可撤销）',
        tone: AetherFeedbackTone.success,
      );
    }
  }

  Future<void> _handleSaveNodeAsTemplate(String nodeId) async {
    final ctrl = widget.controller;
    final node = ctrl.activeProject?.nodes[nodeId];
    if (node == null || _hasModalAbove) return;
    final name = await showExMindPromptDialog(
      context: context,
      title: '保存为我的模板',
      initialValue: extractPlainFirstLine(node.title),
      hintText: '模板名称',
      confirmLabel: '保存',
    );
    if (!mounted || name == null || name.trim().isEmpty) return;
    ctrl.saveNodeAsCustomTemplate(nodeId, name);
    AetherToastManager.of(context).show(
      '已保存自定义模板「${name.trim()}」',
      tone: AetherFeedbackTone.success,
    );
  }

  Future<void> _handleEditRichNodeContent(String nodeId) async {
    final ctrl = widget.controller;
    final node = ctrl.activeProject?.nodes[nodeId];
    if (node == null || _hasModalAbove) return;
    final edited = await showExMindDialog<RichNodeEditResult>(
      context: context,
      builder: (_) => RichNodeEditorDialog(node: node),
    );
    if (!mounted || edited == null) return;
    ctrl.updateNodePayload(
      nodeId,
      edited.payload,
      title: edited.title,
      note: edited.note,
      recordUndo: true,
    );
  }

  Future<void> _handleOpenLinkNodeExternal(String nodeId) async {
    final node = widget.controller.activeProject?.nodes[nodeId];
    final url = node?.payload?.linkUrl?.trim() ?? '';
    if (url.isEmpty) {
      await _handleEditRichNodeContent(nodeId);
      return;
    }
    final res = await AttachmentService.instance.openAttachment(
      AttachmentRef(id: node!.id, name: node.title, webFallbackUrl: url),
    );
    if (!mounted) return;
    AetherToastManager.of(context).show(
      res.message ?? (res.ok ? '已在浏览器打开链接' : '打开链接失败'),
      tone: res.ok ? AetherFeedbackTone.info : AetherFeedbackTone.warning,
    );
  }

  void _closeCenterOverlay({bool forceDismissAll = false}) {
    if (_activeCenterOverlay == null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    if (!forceDismissAll &&
        _activeCenterOverlay == _CenterOverlayKind.settings &&
        _returnToDeliverablesAfterSettings) {
      setState(() {
        _returnToDeliverablesAfterSettings = false;
        _activeCenterOverlay = _CenterOverlayKind.deliverables;
        _renderedCenterOverlay = _CenterOverlayKind.deliverables;
      });
      return;
    }
    setState(() {
      _activeCenterOverlay = null;
      _returnToDeliverablesAfterSettings = false;
    });
    if (_reduceMotion) {
      _centerOverlayAnim.value = 0.0;
      setState(() => _renderedCenterOverlay = null);
      _scheduleHitRegionsReport();
    } else {
      _centerOverlayAnim.reverse();
    }
  }

  Future<void> _handleDeliverableJump(DeliverableJumpTarget jump) async {
    _closeCenterOverlay(forceDismissAll: true);
    if (widget.controller.activeProject?.id != jump.projectId) {
      await widget.controller.switchProject(jump.projectId);
    }
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _viewportController.centerOnNode(jump.nodeId);
      }
    });
  }

  Future<void> _copyNodeIdToClipboard(String nodeId) async {
    await Clipboard.setData(ClipboardData(text: nodeId));
    if (!mounted) return;
    AetherToastManager.of(context).show(
      '已复制节点 ID：$nodeId',
      tone: AetherFeedbackTone.info,
    );
  }

  Future<void> _handleTapHarnessChip(String nodeId) async {
    final ctrl = widget.controller;
    _openInspectorFor(nodeId, tabIndex: 2);
    final binding = ctrl.activeProject?.nodes[nodeId]?.harness;
    if (binding == null || !ctrl.supportsHarnessJumpBack) return;
    final lowerName = binding.harnessName.toLowerCase();
    final hasJumpTarget = (binding.resumeCommand ?? '').trim().isNotEmpty ||
        (binding.workspacePath ?? '').trim().isNotEmpty ||
        lowerName.contains('codex') ||
        lowerName.contains('antigravity');
    if (!hasJumpTarget) return;

    if (!await confirmHarnessTerminalCommand(context, binding)) return;
    if (!mounted) return;

    final res = await ctrl.jumpBackToNodeHarness(nodeId);
    if (res.copiedText != null && res.copiedText!.isNotEmpty) {
      await Clipboard.setData(ClipboardData(text: res.copiedText!));
    }
    if (!mounted) return;
    AetherToastManager.of(context).show(
      res.message,
      tone: res.success
          ? AetherFeedbackTone.success
          : AetherFeedbackTone.warning,
    );
  }

  Future<void> _promptAiGenerateProject() async {
    if (_hasModalAbove) return;
    final createdName = await showExMindDialog<String>(
      context: context,
      builder: (_) => AiGenerateProjectDialog(
        controller: widget.controller,
        onOpenAiSettings: () => _openSettings(focusAiSection: true),
      ),
    );
    if (createdName != null && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _viewportController.fitToScreen();
      });
      AetherToastManager.of(context).show(
        '已用 AI 生成新项目「$createdName」',
        tone: AetherFeedbackTone.success,
      );
    }
  }

  Future<void> _runAiDecomposeFor(String nodeId) async {
    final ctrl = widget.controller;
    ctrl.selectNode(nodeId);
    if (!ctrl.isAiConfigured) {
      AetherToastManager.of(context).show(
        '请先配置 AI 接口密钥后再使用任务拆解',
        tone: AetherFeedbackTone.warning,
      );
      _openSettings(focusAiSection: true);
      return;
    }
    AetherToastManager.of(context).show(
      'AI 正在拆解当前节点，请稍候...',
      tone: AetherFeedbackTone.info,
    );
    try {
      final added = await ctrl.decomposeNodeWithAi(nodeId);
      if (!mounted) return;
      AetherToastManager.of(context).show(
        added > 0 ? '已拆解并添加 $added 个可执行子任务（Ctrl+Z 可撤销）' : '未生成新的子任务',
        tone: added > 0 ? AetherFeedbackTone.success : AetherFeedbackTone.info,
      );
    } catch (error) {
      if (!mounted) return;
      AetherToastManager.of(context).show(
        error.toString(),
        tone: AetherFeedbackTone.danger,
      );
    }
  }

  AetherCommandModel _buildCommandModel(MindMapController ctrl) {
    final project = ctrl.activeProject;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AetherCommandModel([
      if (project != null)
        for (final node in project.nodes.values)
          AetherCommandItem(
            extractPlainFirstLine(node.title),
            group: '节点定位',
            subtitle: node.hasNote ? node.note.replaceAll('\n', ' ') : '',
            keywords: node.title,
            icon: node.isRoot
                ? AetherIcons.hub
                : (node.isTask ? AetherIcons.taskAlt : AetherIcons.label),
            onPressed: () {
              ctrl.selectNode(node.id);
              _viewportController.centerOnNode(node.id);
            },
          ),
      AetherCommandItem(
        '跨项目核心交付物汇总与 STAR 总结',
        group: 'AI 助手',
        subtitle: '汇总所有项目的核心交付物与自定义属性，生成 STAR 复盘或离线 Markdown',
        keywords: 'deliverables star summary portfolio 交付物 成果 汇总 总结 简历',
        icon: AetherIcons.star,
        onPressed: _openDeliverablesHub,
      ),
      AetherCommandItem(
        'AI 一句话生成项目导图',
        group: 'AI 助手',
        subtitle: '根据一句话目标自动生成多级项目框架与可执行任务',
        keywords: 'ai generate mindmap outline 生成 导图 框架',
        icon: AetherIcons.autoAwesome,
        onPressed: _promptAiGenerateProject,
      ),
      if (ctrl.selectedNodeId != null) ...[
        AetherCommandItem(
          'AI 拆解当前节点为子任务',
          group: 'AI 助手',
          subtitle: '结合父级路径与备注，一键生成 3~6 个可执行子任务',
          keywords: 'ai decompose split tasks 拆解 子任务',
          icon: AetherIcons.accountTree,
          onPressed: () => unawaited(_runAiDecomposeFor(ctrl.selectedNodeId!)),
        ),
        AetherCommandItem(
          '围绕当前节点进行 AI 对话',
          group: 'AI 助手',
          subtitle: '在右侧 AI 页围绕节点上下文讨论，并一键转为子节点',
          keywords: 'ai chat assistant 对话 问答 助手',
          icon: AetherIcons.autoAwesome,
          onPressed: () =>
              _openInspectorFor(ctrl.selectedNodeId!, tabIndex: 3),
        ),
      ],
      AetherCommandItem(
        'AI 模型配置',
        group: 'AI 助手',
        subtitle: '配置 DeepSeek / OpenAI / 硅基流动 / 本地 Ollama 接口与密钥',
        keywords: 'ai config api key model deepseek openai ollama 模型 密钥',
        icon: AetherIcons.key,
        onPressed: () => _openSettings(focusAiSection: true),
      ),
      AetherCommandItem(
        '本地 MCP 与 Hook 服务设置',
        group: 'AI 助手',
        subtitle: '查看 127.0.0.1 本地 MCP 地址并一键复制 Antigravity / Codex 接入配置',
        keywords: 'mcp hook harness antigravity codex deepseek 本地 服务 联动',
        icon: AetherIcons.hub,
        onPressed: () => _openSettings(focusMcpSection: true),
      ),
      AetherCommandItem(
        '外观与光影设置',
        group: '快捷操作',
        subtitle: '开关立体光影、材质模式、阻尼手感、界面缩放与强调色',
        keywords: 'settings appearance lighting scale zoom 主题 光影 设置 缩放',
        icon: AetherIcons.settings,
        onPressed: _openSettings,
      ),
      AetherCommandItem(
        '放大界面整体缩放 (+10%)',
        group: '快捷操作',
        keywords: 'ui scale zoom in 界面 放大 缩放',
        icon: AetherIcons.zoomIn,
        onPressed: () => ctrl.setUiScale(ctrl.uiScale + 0.10),
      ),
      AetherCommandItem(
        '缩小界面整体缩放 (-10%)',
        group: '快捷操作',
        keywords: 'ui scale zoom out 界面 缩小 缩放',
        icon: AetherIcons.zoomOut,
        onPressed: () => ctrl.setUiScale(ctrl.uiScale - 0.10),
      ),
      AetherCommandItem(
        '恢复界面整体缩放为 100%',
        group: '快捷操作',
        keywords: 'ui scale reset 100 界面 缩放 重置',
        icon: AetherIcons.restartAlt,
        onPressed: () => ctrl.setUiScale(1.0),
      ),
      AetherCommandItem(
        isDark ? '切换为浅色主题' : '切换为深色主题',
        group: '快捷操作',
        keywords: 'theme dark light 深色 浅色 主题',
        icon: isDark ? AetherIcons.lightMode : AetherIcons.darkMode,
        onPressed: ctrl.toggleThemeMode,
      ),
      AetherCommandItem(
        ctrl.layoutMode == LayoutMode.auto ? '切换到自由拖动模式' : '切换到自动排版模式',
        group: '快捷操作',
        keywords: 'layout auto free 排版 自由 自动',
        icon: ctrl.layoutMode == LayoutMode.auto
            ? AetherIcons.dragIndicator
            : AetherIcons.lan,
        onPressed: () => ctrl.setLayoutMode(
          ctrl.layoutMode == LayoutMode.auto
              ? LayoutMode.free
              : LayoutMode.auto,
        ),
      ),
      AetherCommandItem(
        '适应屏幕居中',
        group: '快捷操作',
        keywords: 'fit zoom center 居中 适应 缩放',
        icon: AetherIcons.fullscreen,
        shortcut: 'Ctrl+0',
        onPressed: _viewportController.fitToScreen,
      ),
      AetherCommandItem(
        '恢复 100% 画布缩放',
        group: '快捷操作',
        keywords: 'reset zoom 100 缩放 复原',
        icon: AetherIcons.restartAlt,
        shortcut: 'Ctrl+1',
        onPressed: _viewportController.resetZoom,
      ),
      AetherCommandItem(
        '展开全部节点',
        group: '快捷操作',
        keywords: 'expand all unfold 展开 全部 分支',
        icon: AetherIcons.unfoldMore,
        onPressed: ctrl.expandAllNodes,
      ),
      AetherCommandItem(
        '折叠到一级分支',
        group: '快捷操作',
        keywords: 'collapse fold level 折叠 收起 一级',
        icon: AetherIcons.unfoldLess,
        onPressed: ctrl.collapseToLevelOne,
      ),
      AetherCommandItem(
        _showLeftSidebar ? '收起左侧全局导航栏' : '展开左侧全局导航栏（大纲 / AI 监视 / 资料）',
        group: '快捷操作',
        keywords: 'sidebar outline monitor materials 左侧 导航栏 大纲 监视 资料',
        icon: AetherIcons.dockToLeft,
        shortcut: 'Ctrl+\\',
        onPressed: () => _setLeftSidebarVisible(!_showLeftSidebar),
      ),
      AetherCommandItem(
        _showFloatingTodoSidebar ? '收起左侧项目待办悬浮侧栏' : '展开左侧项目待办悬浮侧栏',
        group: '快捷操作',
        subtitle: '集中查看并勾选当前项目全部任务与微型清单项',
        keywords: 'todo task list floating 待办 任务 清单 悬浮 侧栏',
        icon: AetherIcons.taskAlt,
        shortcut: 'Ctrl+Shift+T',
        onPressed: () => setState(
          () => _showFloatingTodoSidebar = !_showFloatingTodoSidebar,
        ),
      ),
      AetherCommandItem(
        '快捷键速查表',
        group: '快捷操作',
        keywords: 'shortcut hotkey keymap help 快捷键 速查 帮助',
        icon: AetherIcons.keyboard,
        shortcut: 'Ctrl+Shift+/',
        onPressed: _openShortcutsCheatsheet,
      ),
      AetherCommandItem(
        '打开左侧「AI 监视」面板',
        group: 'AI 助手',
        subtitle: '集中查看当前项目全部外部 AI Harness 会话状态与 TodoList',
        keywords: 'ai monitor harness watch 监视 外部 会话',
        icon: AetherIcons.hub,
        onPressed: () => _setLeftSidebarVisible(true, tabIndex: 1),
      ),
      AetherCommandItem(
        '打开左侧「资料库」面板',
        group: '快捷操作',
        subtitle: '集中检索、直开与定位全项目挂载的本地文件与在线链接',
        keywords: 'materials files attachments 资料 附件 文件',
        icon: AetherIcons.folderOpen,
        onPressed: () => _setLeftSidebarVisible(true, tabIndex: 2),
      ),
      AetherCommandItem(
        '全选当前可见节点',
        group: '快捷操作',
        keywords: 'select all 全选 节点',
        icon: AetherIcons.checkCircle,
        shortcut: 'Ctrl+A',
        onPressed: ctrl.selectAllVisibleNodes,
      ),
      AetherCommandItem(
        '从模板插入节点...',
        group: '节点内容',
        subtitle: '选择单节点形态（清单 / 代码 / 书签 / 指标 / 标注）或常用子树结构模板',
        keywords: 'template insert checklist code link metric callout 模板 插入 清单 代码 书签 指标 决策',
        icon: AetherIcons.dashboard,
        shortcut: 'Ctrl+Shift+N',
        onPressed: () => unawaited(
          _handleInsertFromTemplate(
            targetParentId: ctrl.selectedNodeId,
            floatingRelativeToRoot: ctrl.selectedNodeId == null
                ? _viewportController.viewportCenterRelativeToRoot()
                : null,
          ),
        ),
      ),
      if (ctrl.selectedNodeId != null)
        AetherCommandItem(
          '转换当前节点类型...',
          group: '节点内容',
          subtitle: '无损切换为清单 / 代码 / 书签 / 指标 / 标注 / 文件 / 图片或普通主题',
          keywords: 'convert kind transform 转换 类型 格式',
          icon: AetherIcons.swapHoriz,
          onPressed: () => unawaited(_handleConvertNodeKind(ctrl.selectedNodeId!)),
        ),
      AetherCommandItem(
        '插入图片节点',
        group: '节点内容',
        subtitle: '从本地选取图片作为独立节点插入当前选中节点或画布',
        keywords: 'image photo picture 图片 插入 媒体',
        icon: AetherIcons.gridView,
        onPressed: () => unawaited(
          _handleInsertImageNode(
            targetParentId: ctrl.selectedNodeId,
            floatingRelativeToRoot: ctrl.selectedNodeId == null
                ? _viewportController.viewportCenterRelativeToRoot()
                : null,
          ),
        ),
      ),
      AetherCommandItem(
        '插入文件节点（卡片 / 内容预览）',
        group: '节点内容',
        subtitle: '选取 PDF、PPTX、文档或代码文件，自选文件卡片或内容直览形态',
        keywords: 'file pdf ppt pptx doc attachment 文件 预览 节点',
        icon: AetherIcons.attachFile,
        onPressed: () => unawaited(
          _handleInsertFileNode(
            targetParentId: ctrl.selectedNodeId,
            floatingRelativeToRoot: ctrl.selectedNodeId == null
                ? _viewportController.viewportCenterRelativeToRoot()
                : null,
          ),
        ),
      ),
      if (ctrl.selectedNode?.supportsContentCollapse == true)
        AetherCommandItem(
          ctrl.selectedNode!.isContentCollapsed ? '展开当前节点内容' : '收起收纳当前节点内容',
          group: '节点内容',
          keywords: 'collapse expand fold 收起 展开 收纳',
          icon: ctrl.selectedNode!.isContentCollapsed
              ? AetherIcons.expandMore
              : AetherIcons.expandLess,
          shortcut: 'Alt+E',
          onPressed: () =>
              ctrl.toggleNodeContentCollapsed(ctrl.selectedNodeId!),
        ),
      AetherCommandItem(
        '新建项目',
        group: '快捷操作',
        keywords: 'new project 新建 项目',
        icon: AetherIcons.createNewFolder,
        onPressed: _promptCreateProject,
      ),
    ]);
  }

  void _openInspectorFor(String nodeId, {required int tabIndex}) {
    widget.controller.selectNode(nodeId);
    setState(() {
      _showInspector = true;
      _inspectorTabIndex = tabIndex;
    });
    _panelSpring.animateTo(1.0);
    _scheduleHitRegionsReport();
  }

  Future<void> _promptCreateProject() async {
    if (_hasModalAbove) return;
    final name = await showExMindPromptDialog(
      context: context,
      title: '新建项目',
      hintText: '项目名称（例如：个人知识库规划）',
      confirmLabel: '创建',
    );
    if (name != null && name.trim().isNotEmpty && mounted) {
      await widget.controller.createProject(name);
    }
  }

  Future<void> _promptRenameCurrentProject() async {
    final project = widget.controller.activeProject;
    if (project == null || _hasModalAbove) return;
    final name = await showExMindPromptDialog(
      context: context,
      title: '重命名项目',
      initialValue: project.name,
      hintText: '新名称',
      confirmLabel: '保存',
    );
    if (name != null && name.trim().isNotEmpty && mounted) {
      await widget.controller.renameProject(project.id, name);
    }
  }

  Future<void> _confirmDeleteCurrentProject() async {
    final project = widget.controller.activeProject;
    if (project == null || _hasModalAbove) return;
    final confirmed = await showExMindConfirmDialog(
      context: context,
      title: '删除项目？',
      content: Text('确定要删除“${project.name}”吗？删除后本地文件也会一并移除。'),
      confirmLabel: '删除',
      destructive: true,
      width: 400,
    );
    if (confirmed && mounted) {
      await widget.controller.deleteProject(project.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;

        final colors = AetherTheme.colorsOf(context);
        final project = ctrl.activeProject;
        final totalCount = project?.nodes.length ?? 0;
        final selectedIndex = (project != null && ctrl.selectedNodeId != null)
            ? project.nodes.keys.toList().indexOf(ctrl.selectedNodeId!) + 1
            : 0;
        final window = widget.windowController;
        if (window != null &&
            !ctrl.isLoading &&
            (!_didReportLoadedHitRegions ||
                _lastReportedProjectName != project?.name)) {
          _lastReportedProjectName = project?.name;
          _scheduleHitRegionsReport();
        }

        final runningHarnessCount = project == null
            ? 0
            : project.nodes.values
                .where((n) => n.harness?.status == 'running')
                .length;

        final leftPill = RepaintBoundary(
          child: KeyedSubtree(
            key: _leftPillKey,
            child: WorkbenchLeftHeaderPill(
              controller: ctrl,
              showLeftSidebar: _showLeftSidebar,
              runningHarnessCount: runningHarnessCount,
              onToggleLeftSidebar: () =>
                  _setLeftSidebarVisible(!_showLeftSidebar),
              onProjectMenuChanged: (open) => _isProjectMenuOpen = open,
              onCreateProject: _promptCreateProject,
              onAiGenerateProject: _promptAiGenerateProject,
              onImportExport: () => unawaited(_openImportExportHub()),
              onRenameProject: _promptRenameCurrentProject,
              onDeleteProject: _confirmDeleteCurrentProject,
              onOpenGitHubAuth: () => unawaited(_openGitHubAuthWizard()),
              onOpenCloudSyncSettings: () =>
                  _openSettings(focusCloudSyncSection: true),
            ),
          ),
        );
        final centerPill = RepaintBoundary(
          child: KeyedSubtree(
            key: _centerPillKey,
            child: WorkbenchCenterToolbarPill(
              controller: ctrl,
              onSearch: _openQuickSearch,
              onOpenDetails: () {
                final id = ctrl.selectedNodeId;
                if (id != null) _openInspectorFor(id, tabIndex: 2);
              },
              onOpenAi: () {
                final id = ctrl.selectedNodeId;
                if (id != null) _openInspectorFor(id, tabIndex: 3);
              },
            ),
          ),
        );
        final rightPill = RepaintBoundary(
          child: KeyedSubtree(
            key: _rightPillKey,
            child: WorkbenchRightHeaderPill(
              controller: ctrl,
              showInspector: _showInspector,
              onToggleInspector: () => _setInspectorVisible(!_showInspector),
              onOpenDeliverablesHub: _openDeliverablesHub,
              onOpenSettings: _openSettings,
            ),
          ),
        );
        final bottomLeftPill = RepaintBoundary(
          child: AetherFloatingBar(
            pill: false,
            height: 36,
            elevation: 1,
            spacing: 2,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            children: [
              WorkbenchToolbarIconButton(
                key: const ValueKey('layout_auto_btn'),
                icon: AetherIcons.accountTree,
                semanticLabel: '自动排版',
                tooltip: '自动排版：节点按树形结构整齐排布，自动避让已固定的自由节点',
                selected: ctrl.layoutMode == LayoutMode.auto,
                onPressed: () => ctrl.setLayoutMode(LayoutMode.auto),
              ),
              WorkbenchToolbarIconButton(
                key: const ValueKey('layout_free_btn'),
                icon: AetherIcons.openWith,
                semanticLabel: '自由拖动',
                tooltip: '自由拖动：按住卡片可拖到任意位置固定（切回自动排版也不弹回）',
                selected: ctrl.layoutMode == LayoutMode.free,
                onPressed: () => ctrl.setLayoutMode(LayoutMode.free),
              ),
              if (ctrl.hasAnyFreePositionedNodes) ...[
                const WorkbenchToolbarDivider(),
                WorkbenchToolbarIconButton(
                  icon: AetherIcons.restartAlt,
                  semanticLabel: '全部归位',
                  tooltip: '全部归位：清除所有自由定位图钉，恢复自动树排',
                  onPressed: () {
                    ctrl.resetFreePositions();
                    AetherToastManager.of(context).show(
                      '已将所有自由定位节点恢复自动排版',
                      tone: AetherFeedbackTone.info,
                    );
                  },
                ),
              ],
            ],
          ),
        );
        final bottomRightPill = RepaintBoundary(
          child: WorkbenchBottomStatusPill(
            totalCount: totalCount,
            selectedIndex: selectedIndex,
            selectedCount: ctrl.selectedCount,
            viewportController: _viewportController,
            showMinimap: _showMinimap,
            onToggleMinimap: () => setState(() => _showMinimap = !_showMinimap),
          ),
        );

        // 将画布包进 RepaintBoundary：侧栏滑入/滑出全程仅做 GPU 平移，画布与节点卡片零重排零重绘
        final cachedCanvas = RepaintBoundary(
          key: _canvasBoundaryKey,
          child: MindMapCanvas(
            controller: ctrl,
            viewportController: _viewportController,
            showMinimap: _showMinimap,
            minimapRightInset: _showInspector ? _inspectorWidth + 16.0 : 16.0,
            onEditNote: (id) => _openInspectorFor(id, tabIndex: 2),
            onEditStyle: (id) => _openInspectorFor(id, tabIndex: 0),
            onAiDecompose: (id) => unawaited(_runAiDecomposeFor(id)),
            onAiChat: (id) => _openInspectorFor(id, tabIndex: 3),
            onOpenHarness: (id) => _openInspectorFor(id, tabIndex: 2),
            onTapHarnessChip: (id) => unawaited(_handleTapHarnessChip(id)),
            onCopyNodeId: (id) => unawaited(_copyNodeIdToClipboard(id)),
            onCopyNodes: () => unawaited(_handleCopyNodes()),
            onCutNodes: () => unawaited(_handleCutNodes()),
            onPasteNodes: (parentId, floatingPos) => unawaited(
              _handlePasteNodes(
                targetParentId: parentId,
                floatingRelativeToRoot: floatingPos,
              ),
            ),
            onInsertImageNode: (parentId, floatingPos) => unawaited(
              _handleInsertImageNode(
                targetParentId: parentId,
                floatingRelativeToRoot: floatingPos,
              ),
            ),
            onInsertFileNode: (parentId, floatingPos) => unawaited(
              _handleInsertFileNode(
                targetParentId: parentId,
                floatingRelativeToRoot: floatingPos,
              ),
            ),
            onInsertFromTemplate: (parentId, floatingPos) => unawaited(
              _handleInsertFromTemplate(
                targetParentId: parentId,
                floatingRelativeToRoot: floatingPos,
              ),
            ),
            onConvertNodeKind: (id) => unawaited(_handleConvertNodeKind(id)),
            onNodesConnected: (count, targetTitle) =>
                AetherToastManager.of(context).show(
              count > 1
                  ? '已将 $count 个节点连接到「$targetTitle」'
                  : '已连接到「$targetTitle」',
              tone: AetherFeedbackTone.success,
            ),
            onNodesDetached: (count) => AetherToastManager.of(context).show(
              count > 1
                  ? '已断开 $count 个节点的上级连线（转为自由节点）'
                  : '已断开与上一级连接（转为自由节点）',
              tone: AetherFeedbackTone.info,
            ),
            onStyleCopied: () => AetherToastManager.of(context).show(
              '已复制节点样式，选中其他节点按 Ctrl+Alt+V 粘贴',
              tone: AetherFeedbackTone.info,
            ),
            onStylePasted: (count) => AetherToastManager.of(context).show(
              count > 1 ? '已将样式粘贴到 $count 个节点' : '已粘贴节点样式',
              tone: AetherFeedbackTone.success,
            ),
            onExternalFilesDropped: (paths, parentId, floatingPos) =>
                unawaited(
              _handleExternalFilesDropped(
                paths,
                targetParentId: parentId,
                floatingRelativeToRoot: floatingPos,
              ),
            ),
            onSaveNodeAsTemplate: (id) =>
                unawaited(_handleSaveNodeAsTemplate(id)),
            onEditRichNodeContent: (id) =>
                unawaited(_handleEditRichNodeContent(id)),
            onOpenLinkNodeExternal: (id) =>
                unawaited(_handleOpenLinkNodeExternal(id)),
            onCodeCopied: () => AetherToastManager.of(context).show(
              '已复制代码片段到剪贴板',
              tone: AetherFeedbackTone.success,
            ),
            onOpenMediaLightbox: _openMediaLightbox,
            onOpenFileNodeExternal: (id) =>
                unawaited(_handleOpenFileNodeExternal(id)),
            onRelocateNodeMedia: (id) =>
                unawaited(_handleRelocateNodeMedia(id)),
            onAiGenerateProject: _promptAiGenerateProject,
          ),
        );

        final cachedLeftSidebar = RepaintBoundary(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              border: Border(
                right: BorderSide(
                  color: colors.outlineVariant.withValues(alpha: 0.55),
                ),
              ),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxHeight < 96) {
                  return const SizedBox.shrink();
                }
                return Stack(
                  children: [
                    Column(
                      children: [
                        if (window != null)
                          SizedBox(
                            height: 40,
                            child: WorkbenchWindowDragStrip(window: window),
                          ),
                        Expanded(
                          child: LeftGlobalSidebar(
                            controller: ctrl,
                            tabIndex: _leftTabIndex,
                            onTabChanged: (index) =>
                                setState(() => _leftTabIndex = index),
                            onClose: () => _setLeftSidebarVisible(false),
                            onFocusNode: _focusAndRevealNode,
                            onStartEditNode: (nodeId) {
                              _focusAndRevealNode(nodeId);
                              ctrl.startEditing(nodeId);
                            },
                            onOpenNodeDetails: (nodeId) {
                              _focusAndRevealNode(nodeId);
                              _openInspectorFor(nodeId, tabIndex: 2);
                            },
                            onJumpBackHarness: (nodeId) =>
                                unawaited(_handleTapHarnessChip(nodeId)),
                            onOpenMcpSettings: () =>
                                _openSettings(focusMcpSection: true),
                            onOpenDeliverablesHub: _openDeliverablesHub,
                          ),
                        ),
                      ],
                    ),
                    // 右侧边缘拖拽调宽手柄（双击恢复默认宽度）
                    Positioned(
                      right: 0,
                      top: window != null ? 40 : 0,
                      bottom: 0,
                      width: 8,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.resizeColumn,
                        onEnter: (_) =>
                            setState(() => _hoverLeftResizeHandle = true),
                        onExit: (_) =>
                            setState(() => _hoverLeftResizeHandle = false),
                        child: GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onDoubleTap: () {
                            setState(
                              () =>
                                  _leftSidebarWidth = _defaultLeftSidebarWidth,
                            );
                            _scheduleHitRegionsReport();
                          },
                          onHorizontalDragUpdate: (d) {
                            setState(() {
                              _leftSidebarWidth =
                                  (_leftSidebarWidth + d.delta.dx).clamp(
                                    _minLeftSidebarWidth,
                                    _maxLeftSidebarWidth,
                                  );
                            });
                            _scheduleHitRegionsReport();
                          },
                          onHorizontalDragEnd: (_) =>
                              _scheduleHitRegionsReport(),
                          child: Center(
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 120),
                              width: _hoverLeftResizeHandle ? 3 : 0,
                              height: _hoverLeftResizeHandle ? 40 : 0,
                              decoration: BoxDecoration(
                                color: colors.primary,
                                borderRadius: BorderRadius.circular(2),
                              ),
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
        );

        final cachedPanel = RepaintBoundary(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              border: Border(
                left: BorderSide(
                  color: colors.outlineVariant.withValues(alpha: 0.55),
                ),
              ),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                // 窗口最小化瞬间高度可能缩至几十像素，直接收起避免溢出报错
                if (constraints.maxHeight < 96) {
                  return const SizedBox.shrink();
                }
                return Stack(
                  children: [
                    Column(
                      children: [
                        if (window != null)
                          SizedBox(
                            height: 40,
                            child: WorkbenchWindowDragStrip(window: window),
                          ),
                        Expanded(
                          child: NodeInspector(
                            controller: ctrl,
                            tabIndex: _inspectorTabIndex,
                            onTabChanged: (index) =>
                                setState(() => _inspectorTabIndex = index),
                            onClose: () => _setInspectorVisible(false),
                            onOpenAiSettings: () =>
                                _openSettings(focusAiSection: true),
                            onOpenMcpSettings: () =>
                                _openSettings(focusMcpSection: true),
                          ),
                        ),
                      ],
                    ),
                    // 左侧边缘拖拽调宽手柄（双击恢复默认宽度）
                    Positioned(
                      left: 0,
                      top: window != null ? 40 : 0,
                      bottom: 0,
                      width: 8,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.resizeColumn,
                        onEnter: (_) =>
                            setState(() => _hoverResizeHandle = true),
                        onExit: (_) =>
                            setState(() => _hoverResizeHandle = false),
                        child: GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onDoubleTap: () {
                            setState(
                              () => _inspectorWidth = _defaultInspectorWidth,
                            );
                            _scheduleHitRegionsReport();
                          },
                          onHorizontalDragUpdate: (d) {
                            setState(() {
                              _inspectorWidth = (_inspectorWidth - d.delta.dx)
                                  .clamp(
                                    _minInspectorWidth,
                                    _maxInspectorWidth,
                                  );
                            });
                            _scheduleHitRegionsReport();
                          },
                          onHorizontalDragEnd: (_) =>
                              _scheduleHitRegionsReport(),
                          child: Center(
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 120),
                              width: _hoverResizeHandle ? 3 : 0,
                              height: _hoverResizeHandle ? 40 : 0,
                              decoration: BoxDecoration(
                                color: colors.primary,
                                borderRadius: BorderRadius.circular(2),
                              ),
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
        );

        return AetherCommandPalette(
          controller: _paletteController,
          model: _buildCommandModel(ctrl),
          enableShortcut: true,
          child: Focus(
            focusNode: _shortcutFocusNode,
            autofocus: true,
            child: Scaffold(
              body: NotificationListener<SizeChangedLayoutNotification>(
                onNotification: (_) {
                  _scheduleDebouncedHitRegionsReport();
                  return false;
                },
                child: SizeChangedLayoutNotifier(
                  child: ctrl.isLoading
                      ? const Center(child: AetherBusyIndicator(size: 28))
                      : ListenableBuilder(
                          listenable: _sidebarsListenable,
                          builder: (context, _) {
                            final rt = _panelSpring.value.clamp(0.0, 1.0);
                            final lt = _leftSidebarSpring.value.clamp(0.0, 1.0);
                            final panelVisible = _showInspector ||
                                _panelSpring.isAnimating ||
                                rt > 0.001;
                            final leftVisible = _showLeftSidebar ||
                                _leftSidebarSpring.isAnimating ||
                                lt > 0.001;
                            final rightOffset = _inspectorWidth * rt;
                            final leftOffset = _leftSidebarWidth * lt;
                            final minTopRight = window != null ? 148.0 : 16.0;
                            final topRightInset = rightOffset + 16.0 >
                                    minTopRight
                                ? rightOffset + 16.0
                                : minTopRight;

                            return Stack(
                              children: [
                                // 1. 无限画布层：保持固定子树结构（永不触发 GlobalKey 重挂），切画布时执行方向感知左右滑动 + 光学横向高斯模糊
                                Positioned.fill(
                                  child: Transform.translate(
                                    offset: Offset(
                                      (leftOffset - rightOffset) * 0.5,
                                      0,
                                    ),
                                    child: Builder(
                                      builder: (ctx) {
                                        final isDark =
                                            Theme.of(ctx).brightness ==
                                                Brightness.dark;
                                        final cs = project?.canvasStyle;
                                        final schemePalette = cs == null
                                            ? null
                                            : NodePalette.schemeById(
                                                cs.colorSchemeId,
                                              );
                                        final backdropBg = (cs == null
                                                ? null
                                                : NodePalette.parseHex(
                                                    cs.backgroundColorHex,
                                                  )) ??
                                            (schemePalette == null
                                                ? colors.surface
                                                : (isDark
                                                    ? schemePalette.canvasBgDark
                                                    : schemePalette
                                                        .canvasBgLight));

                                        return AnimatedBuilder(
                                          animation: _sheetTransitionAnim,
                                          child: cachedCanvas,
                                          builder: (context, canvasChild) {
                                            final animating =
                                                _sheetTransitionAnim.isAnimating;
                                            final outgoing =
                                                _outgoingSheetSnapshot;
                                            final active =
                                                animating || outgoing != null;
                                            final t = active
                                                ? _sheetTransitionAnim.value
                                                    .clamp(0.0, 1.0)
                                                : 1.0;
                                            final slideT = Curves.easeOutCubic
                                                .transform(t);
                                            final outT = Curves.easeOutQuad
                                                .transform(t);
                                            const travel = 68.0;
                                            final dir =
                                                _sheetTransitionDirection;

                                            // 入场曲线：前 75% 从轻微横向动感模糊聚焦至锐利，后 25% 彻底关闭滤镜零开销着陆
                                            final inBlurCurve = active
                                                ? ((1.0 - slideT) *
                                                        (1.0 - slideT))
                                                    .clamp(0.0, 1.0)
                                                : 0.0;
                                            final inSigmaX = 6.5 * inBlurCurve;
                                            final inSigmaY = 2.2 * inBlurCurve;
                                            final inOpacity = active
                                                ? Curves.easeOut.transform(
                                                    (t / 0.58).clamp(0.0, 1.0),
                                                  )
                                                : 1.0;

                                            final outOpacity = active
                                                ? (1.0 - t / 0.68)
                                                    .clamp(0.0, 1.0)
                                                : 0.0;
                                            final outSigmaX =
                                                active ? 7.0 * outT : 0.0;
                                            final outSigmaY =
                                                active ? 2.4 * outT : 0.0;

                                            return ClipRect(
                                              child: ColoredBox(
                                                color: backdropBg,
                                                child: Stack(
                                                  fit: StackFit.expand,
                                                  children: [
                                                    Transform.translate(
                                                      offset: active
                                                          ? Offset(
                                                              dir *
                                                                  travel *
                                                                  (1.0 -
                                                                      slideT),
                                                              0,
                                                            )
                                                          : Offset.zero,
                                                      child: Opacity(
                                                        opacity: inOpacity,
                                                        child: ImageFiltered(
                                                          enabled:
                                                              inSigmaX > 0.15,
                                                          imageFilter:
                                                              ui.ImageFilter
                                                                  .blur(
                                                            sigmaX: inSigmaX,
                                                            sigmaY: inSigmaY,
                                                            tileMode: ui
                                                                .TileMode.clamp,
                                                          ),
                                                          child: canvasChild!,
                                                        ),
                                                      ),
                                                    ),
                                                    if (outgoing != null &&
                                                        outOpacity > 0.005)
                                                      IgnorePointer(
                                                        child:
                                                            Transform.translate(
                                                          offset: Offset(
                                                            -dir *
                                                                travel *
                                                                0.75 *
                                                                outT,
                                                            0,
                                                          ),
                                                          child: Opacity(
                                                            opacity: outOpacity,
                                                            child:
                                                                ImageFiltered(
                                                              enabled:
                                                                  outSigmaX >
                                                                      0.15,
                                                              imageFilter:
                                                                  ui.ImageFilter
                                                                      .blur(
                                                                sigmaX:
                                                                    outSigmaX,
                                                                sigmaY:
                                                                    outSigmaY,
                                                                tileMode: ui
                                                                    .TileMode
                                                                    .clamp,
                                                              ),
                                                              child: RawImage(
                                                                image: outgoing,
                                                                fit:
                                                                    BoxFit.cover,
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                              ),
                                            );
                                          },
                                        );
                                      },
                                    ),
                                  ),
                                ),
                                // 2. Windows 顶部 52px 透明拖拽/双击最大化带（位于浮岛下方、画布上方）
                                if (window != null)
                                  Positioned(
                                    top: 0,
                                    left: leftOffset,
                                    right: rightOffset,
                                    height: 52,
                                    child: WorkbenchWindowDragStrip(
                                      window: window,
                                    ),
                                  ),
                                // 3. 画布顶部三组浮岛（随左右侧栏同步平滑让位，严格留在可见画布区内）
                                Positioned(
                                  top: 8,
                                  left: leftOffset + 16,
                                  right: topRightInset,
                                  height: 36,
                                  child: Row(
                                    children: [
                                      Flexible(
                                        child: Align(
                                          alignment: Alignment.centerLeft,
                                          child: SingleChildScrollView(
                                            scrollDirection: Axis.horizontal,
                                            child: leftPill,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      centerPill,
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: Align(
                                          alignment: Alignment.centerRight,
                                          child: SingleChildScrollView(
                                            scrollDirection: Axis.horizontal,
                                            child: rightPill,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                // 4. 画布左下角多画布标签条 + 极简排布胶囊（随左侧栏同步右移）
                                Positioned(
                                  left: leftOffset + 16,
                                  bottom: 16,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      bottomLeftPill,
                                      if (project != null) ...[
                                        const SizedBox(width: 8),
                                        WorkbenchSheetTabsPill(
                                          sheets: project.resolvedSheets,
                                          activeSheetId: project.activeSheetId,
                                          onSelectSheet: _handleSelectSheet,
                                          onAddSheet: _handleAddSheet,
                                          onRenameSheet: (sheet) => unawaited(
                                            _promptRenameSheet(sheet),
                                          ),
                                          onDeleteSheet: _handleDeleteSheet,
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                // 4.5 左侧独立项目级 Todo 悬浮侧栏（自动贴靠左侧全局栏外侧避让，不遮挡顶栏与底栏）
                                Positioned(
                                  left: leftOffset + 16,
                                  top: 56,
                                  bottom: _showFloatingTodoSidebar ? 64 : null,
                                  child: ProjectTodoFloatingSidebar(
                                    controller: ctrl,
                                    expanded: _showFloatingTodoSidebar,
                                    onToggleExpanded: () => setState(
                                      () => _showFloatingTodoSidebar =
                                          !_showFloatingTodoSidebar,
                                    ),
                                    onFocusNode: _focusAndRevealNode,
                                  ),
                                ),
                                // 4.6 专注当前分支（Drill Down）顶部居中面包屑导航条
                                if (ctrl.isDrilledDown)
                                  Positioned(
                                    top: 56,
                                    left: leftOffset + 16,
                                    right: rightOffset + 16,
                                    child: Center(
                                      child: DrillDownBreadcrumbBar(
                                        breadcrumb: ctrl.drillDownBreadcrumb(),
                                        onSelectAncestor: (id) =>
                                            ctrl.exitDrillDown(toAncestorId: id),
                                        onExit: ctrl.exitDrillDown,
                                      ),
                                    ),
                                  ),
                                // 4.7 画布右上角轻量查找、筛选与批量替换条（Ctrl+F）
                                if (_showFindBar)
                                  Positioned(
                                    top: 56,
                                    right: rightOffset + 16,
                                    child: CanvasFindBar(
                                      controller: ctrl,
                                      onJumpToNode: _focusAndRevealNode,
                                      onClose: () {
                                        setState(() => _showFindBar = false);
                                        ctrl.clearSearchHighlights();
                                      },
                                      onReplacedToast: (msg) =>
                                          AetherToastManager.of(context).show(
                                        msg,
                                        tone: AetherFeedbackTone.success,
                                      ),
                                    ),
                                  ),
                                // 5. 画布右下角主题计数 + 缩放胶囊（随右侧栏同步左移）
                                Positioned(
                                  right: rightOffset + 16,
                                  bottom: 16,
                                  child: bottomRightPill,
                                ),
                                // 6. 左侧滑入全局导航栏（大纲 / AI 监视 / 资料）：纯 GPU Transform.translate
                                if (leftVisible)
                                  Positioned(
                                    top: 0,
                                    bottom: 0,
                                    left: 0,
                                    width: _leftSidebarWidth,
                                    child: IgnorePointer(
                                      ignoring: !_showLeftSidebar,
                                      child: Transform.translate(
                                        offset: Offset(
                                          -_leftSidebarWidth * (1 - lt),
                                          0,
                                        ),
                                        child: cachedLeftSidebar,
                                      ),
                                    ),
                                  ),
                                // 7. 右侧滑入检视面板：纯 GPU Transform.translate 滑入/滑出
                                if (panelVisible)
                                  Positioned(
                                    top: 0,
                                    bottom: 0,
                                    right: 0,
                                    width: _inspectorWidth,
                                    child: IgnorePointer(
                                      ignoring: !_showInspector,
                                      child: Transform.translate(
                                        offset: Offset(
                                          _inspectorWidth * (1 - rt),
                                          0,
                                        ),
                                        child: cachedPanel,
                                      ),
                                    ),
                                  ),
                                // 8. 画布中央悬浮层（设置 / 跨项目成果汇总）：保留底层画布上下文不切页
                                if (_renderedCenterOverlay != null)
                                  Positioned.fill(
                                    child: WorkbenchCenterOverlay(
                                      animation: _centerOverlayCurve,
                                      isActive: _activeCenterOverlay != null,
                                      maxWidth: _renderedCenterOverlay ==
                                              _CenterOverlayKind.deliverables
                                          ? 1120.0
                                          : 880.0,
                                      maxHeight: _renderedCenterOverlay ==
                                              _CenterOverlayKind.deliverables
                                          ? 820.0
                                          : 780.0,
                                      topClearance:
                                          window != null ? 52.0 : 28.0,
                                      onDismiss: () => _closeCenterOverlay(
                                        forceDismissAll: true,
                                      ),
                                      child: AnimatedSwitcher(
                                        duration: _reduceMotion
                                            ? Duration.zero
                                            : const Duration(milliseconds: 160),
                                        switchInCurve: Curves.easeOutCubic,
                                        switchOutCurve: Curves.easeInCubic,
                                        child: switch (_renderedCenterOverlay!) {
                                          _CenterOverlayKind.deliverables =>
                                            DeliverablesHubPage(
                                              key: const ValueKey(
                                                'center_overlay_deliverables',
                                              ),
                                              controller: ctrl,
                                              onOpenAiSettings: () =>
                                                  _openSettings(
                                                focusAiSection: true,
                                                returnToDeliverables: true,
                                              ),
                                              onClose: _closeCenterOverlay,
                                              onJumpToDeliverable: (jump) =>
                                                  unawaited(
                                                _handleDeliverableJump(jump),
                                              ),
                                            ),
                                          _CenterOverlayKind.mediaLightbox =>
                                            () {
                                              final target =
                                                  _lightboxNodeId == null
                                                      ? null
                                                      : ctrl.activeProject
                                                          ?.nodes[_lightboxNodeId!];
                                              if (target == null) {
                                                return const SizedBox.shrink();
                                              }
                                              return MediaLightboxSheet(
                                                key: ValueKey(
                                                  'center_overlay_lightbox_${target.id}',
                                                ),
                                                node: target,
                                                onClose: _closeCenterOverlay,
                                                onOpenExternal: () => unawaited(
                                                  _handleOpenFileNodeExternal(
                                                    target.id,
                                                  ),
                                                ),
                                                onChangePage: (
                                                  page, {
                                                  int? pageCount,
                                                  double? aspectRatio,
                                                }) =>
                                                    ctrl.setFileNodePreviewPage(
                                                  target.id,
                                                  page,
                                                  pageCount: pageCount,
                                                  aspectRatio: aspectRatio,
                                                ),
                                              );
                                            }(),
                                          _CenterOverlayKind.shortcuts =>
                                            ShortcutsCheatsheetSheet(
                                              key: const ValueKey(
                                                'center_overlay_shortcuts',
                                              ),
                                              onClose: _closeCenterOverlay,
                                            ),
                                          _CenterOverlayKind.settings =>
                                            SettingsPage(
                                              key: ValueKey(
                                                'center_overlay_settings_$_settingsOverlayEpoch',
                                              ),
                                              controller: ctrl,
                                              focusAiSection: _settingsFocusAi,
                                              focusMcpSection:
                                                  _settingsFocusMcp,
                                              focusCloudSyncSection:
                                                  _settingsFocusCloudSync,
                                              onClose: _closeCenterOverlay,
                                            ),
                                        },
                                      ),
                                    ),
                                  ),
                                // 9. 浮层开启时保留 Windows 顶部窗口拖拽带，方便直接移动或最大化窗口
                                if (window != null &&
                                    _renderedCenterOverlay != null)
                                  Positioned(
                                    top: 0,
                                    left: 0,
                                    right: 138,
                                    height: 44,
                                    child: WorkbenchWindowDragStrip(
                                      window: window,
                                    ),
                                  ),
                                // 10. Windows 原生右上角窗口控制键（最小化 / 最大化 / 关闭）
                                if (window != null)
                                  Positioned(
                                    top: 0,
                                    right: 0,
                                    width: 138,
                                    height: 40,
                                    child: ListenableBuilder(
                                      listenable: window,
                                      builder: (_, _) =>
                                          WorkbenchWindowCaptionButtons(
                                        maximized: window.state.maximized,
                                        minKey: _minBtnKey,
                                        maxKey: _maxBtnKey,
                                        closeKey: _closeBtnKey,
                                        onMinimize: window.minimize,
                                        onToggleMaximize:
                                            window.toggleMaximize,
                                        onClose: window.close,
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
