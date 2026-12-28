import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:aether_ui/aether_ui.dart';
import 'package:aether_window/aether_window.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/local_image_provider.dart';
import '../canvas/stylus_state.dart';
import 'floating_pdf_pip_window.dart';
import 'stylus_floating_toolbar.dart';
import '../canvas/markdown_node_content.dart';
import '../canvas/mind_map_canvas.dart';
import '../canvas/rich_node_body.dart';
import '../models/mind_map_project.dart';
import '../models/mind_node.dart';
import '../models/onboarding_state.dart';
import '../models/share_link_record.dart';
import '../models/tutorial_project_factory.dart';
import '../services/ai_service.dart';
import '../services/app_release_update_service.dart';
import '../services/attachment_service.dart';
import '../services/export_file_service.dart';
import '../services/media_preview_service.dart';
import '../services/mind_map_io_codec.dart';
import '../services/online_file_service.dart';
import '../services/share_relay_service.dart';
import '../services/share_url_bridge.dart';
import '../services/thumbnail_service.dart';
import '../services/web_boot_signal.dart';
import '../services/web_update_service.dart';
import '../state/mind_map_controller.dart';
import '../state/onboarding_controller.dart';
import '../theme/node_palette.dart';
import 'ai_assistant_widgets.dart';
import 'app_update_dialog.dart';
import 'canvas_find_bar.dart';
import 'deliverables_hub_page.dart';
import 'exmind_brand_mark.dart';
import 'exmind_dialog.dart';
import 'exmind_glyphs.dart';
import 'github_auth_dialog.dart';
import 'harness_widgets.dart';
import 'import_export_dialog.dart';
import 'left_global_sidebar.dart';
import 'mobile_workbench_hud.dart';
import 'node_inspector.dart';
import 'node_template_dialogs.dart';
import 'onboarding_guide_sheet.dart';
import 'onboarding_overlay_layer.dart';
import 'project_home_page.dart';
import 'project_todo_floating_sidebar.dart';
import 'settings_page.dart';
import 'share_links_manager_dialog.dart';
import 'share_project_dialog.dart';
import 'shortcuts_cheatsheet_sheet.dart';
import 'workbench_center_overlay.dart';
import 'workbench_chrome.dart';

enum _CenterOverlayKind {
  settings,
  deliverables,
  mediaLightbox,
  shortcuts,
  onboarding,
}

/// 全画布沉浸工作台：单层悬浮标题/工具胶囊 + 右侧图形检视器 + 底部轻量胶囊。
class WorkbenchPage extends StatefulWidget {
  const WorkbenchPage({
    super.key,
    required this.controller,
    this.windowController,
    this.enableAutoOnboarding,
    this.persistOnboarding,
    this.onboardingController,
  });

  final MindMapController controller;
  final AetherWindowController? windowController;
  final bool? enableAutoOnboarding;
  final bool? persistOnboarding;
  final OnboardingController? onboardingController;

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
  late final OnboardingController _onboardingController;
  late final bool _ownsOnboardingController;
  late final Listenable _onboardingRepaintListenable;

  // 五模式新手引导真实 UI 控件锚点 GlobalKey
  final GlobalKey _anchorCanvasKey = GlobalKey();
  final GlobalKey _anchorTopLeftHomeKey = GlobalKey();
  final GlobalKey _anchorTopCenterToolbarKey = GlobalKey();
  final GlobalKey _anchorTopCenterAddChildKey = GlobalKey();
  final GlobalKey _anchorTopRightInspectorKey = GlobalKey();
  final GlobalKey _anchorTopRightDeliverablesKey = GlobalKey();
  final GlobalKey _anchorTopRightThemeKey = GlobalKey();
  final GlobalKey _anchorTodoPillKey = GlobalKey();
  late final StylusController _stylusController = StylusController(
    persistPreferences: widget.controller.persistAppearance,
  );
  String? _pipPdfNodeId;

  void _openPdfPip(String nodeId) => setState(() => _pipPdfNodeId = nodeId);
  void _closePdfPip() => setState(() => _pipPdfNodeId = null);

  Widget _inkButton() => ListenableBuilder(
    listenable: _stylusController,
    builder: (context, _) {
      final active = _stylusController.mode == StylusInteractionMode.ink;
      return WorkbenchToolbarIconButton(
        key: const ValueKey('toggle_stylus_ink_btn'),
        iconWidget: const ExMindGlyphIcon(ExMindGlyph.stylusPen, size: 18),
        semanticLabel: '手写笔批注',
        tooltip: '手写笔批注',
        selected: active,
        onPressed: () => _stylusController.setMode(
          active ? StylusInteractionMode.navigate : StylusInteractionMode.ink,
        ),
      );
    },
  );

  Widget _inkToolbar(MindMapController ctrl) => ListenableBuilder(
    listenable: _stylusController,
    builder: (context, _) {
      if (_stylusController.mode != StylusInteractionMode.ink) {
        return const SizedBox.shrink();
      }
      return StylusFloatingToolbar(
        controller: _stylusController,
        canUndo: ctrl.canUndo,
        canRedo: ctrl.canRedo,
        onUndo: ctrl.undo,
        onRedo: ctrl.redo,
        onClearCanvasInk: () =>
            ctrl.clearInkStrokes(scope: InkStrokeScope.canvas),
        onClose: () =>
            _stylusController.setMode(StylusInteractionMode.navigate),
      );
    },
  );

  Widget _pdfWindow(MindNode node, Size size, double top, double bottom) {
    final ctrl = widget.controller;
    return FloatingPdfPipWindow(
      key: ValueKey(node.id),
      node: node,
      viewportSize: size,
      topSafeInset: top,
      bottomSafeInset: bottom,
      stylusController: _stylusController,
      pdfStrokes: [
        for (final stroke in ctrl.activeProject!.inkStrokes)
          if (stroke.scope == InkStrokeScope.pdfPage &&
              stroke.anchorNodeId == node.id)
            stroke,
      ],
      onChangePage: (page, {pageCount, aspectRatio}) =>
          ctrl.setFileNodePreviewPage(
            node.id,
            page,
            pageCount: pageCount,
            aspectRatio: aspectRatio,
          ),
      onAddStroke: ctrl.addInkStroke,
      onEraseStrokes: ctrl.removeInkStrokesByIds,
      onCreateNodeFromPage: (page) {
        final selected = ctrl.selectedNodeId;
        final parent =
            selected != null &&
                selected != node.id &&
                ctrl.activeProject?.nodes.containsKey(selected) == true
            ? selected
            : node.id;
        final id = ctrl.addChildNode(parent, startEdit: false);
        if (id == null) return;
        ctrl.renameNode(id, 'P.$page 摘录');
        ctrl.startEditing(id);
      },
      onExpandLightbox: () {
        _closePdfPip();
        _openMediaLightbox(node.id);
      },
      onClose: _closePdfPip,
      onResolveOnlineFileBytes: ctrl.resolveOnlineFileBytesForNode,
    );
  }

  final GlobalKey _anchorBottomLeftLayoutKey = GlobalKey();
  final GlobalKey _anchorBottomSheetTabsKey = GlobalKey();
  final GlobalKey _anchorBottomRightZoomKey = GlobalKey();
  final GlobalKey _anchorRightInspectorKey = GlobalKey();
  final GlobalKey _anchorHomeReturnCanvasKey = GlobalKey();
  final GlobalKey _anchorHomeProjectGridKey = GlobalKey();
  final GlobalKey _anchorCenterOverlayKey = GlobalKey();

  String? _lastOnboardingFocusNodeId;
  int _lastOnboardingToastRevision = 0;
  bool _deferredDialogOpen = false;
  OnboardingMode _lastOnboardingMode = OnboardingMode.none;
  String? _trackedAnnotationProjectId;
  String? _trackedAnnotationSheetId;
  int _trackedRelCount = 0;
  int _trackedBoundaryCount = 0;
  int _trackedSummaryCount = 0;

  bool get _allowAutoOnboarding =>
      widget.enableAutoOnboarding ?? widget.controller.persistAppearance;
  final AetherOverlayController _paletteController = AetherOverlayController();
  final FocusNode _shortcutFocusNode = FocusNode(debugLabel: 'workbench');
  final AetherSidePanelController _rightPanelController =
      AetherSidePanelController(initialWidth: _defaultInspectorWidth);
  final AetherSidePanelController _leftPanelController =
      AetherSidePanelController(initialWidth: _defaultLeftSidebarWidth);
  final ValueNotifier<int> _hitRegionNotifier = ValueNotifier<int>(0);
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
    duration: const Duration(milliseconds: 230),
  );
  late final AnimationController _homeTransitionAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 210),
    reverseDuration: const Duration(milliseconds: 160),
  );
  late final CurvedAnimation _homeTransitionCurve = CurvedAnimation(
    parent: _homeTransitionAnim,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );
  double _sheetTransitionDirection = 1.0;

  /// 将小地图开关与右边距通过轻量 ValueNotifier 注入画布，
  /// 使打开设置页/成果页/侧栏/查找条等 UI 状态切换完全不触发 MindMapCanvas 重建。
  final ValueNotifier<({bool show, double rightInset})> _minimapNotifier =
      ValueNotifier<({bool show, double rightInset})>(
        (show: false, rightInset: 16.0),
      );

  /// 将动态顶部/底部悬浮栏安全留白（单行/双行顶底栏、软键盘弹起、沉浸模式、手机上下文底栏）同步给画布，
  /// 避免移动端快捷编辑栏与顶/底悬浮栏重叠，同时保持画布零多余重建。
  final ValueNotifier<({double top, double bottom, bool hideFloatingQuickBars})>
      _canvasClearanceNotifier = ValueNotifier<
          ({double top, double bottom, bool hideFloatingQuickBars})>(
    (top: 56.0, bottom: 68.0, hideFloatingQuickBars: false),
  );

  final AetherSheetController _inspectorSheetController =
      AetherSheetController(initialDetent: AetherSheetDetent.half);
  final AetherSheetController _leftSheetController =
      AetherSheetController(initialDetent: AetherSheetDetent.half);
  final AetherSheetController _todoSheetController =
      AetherSheetController(initialDetent: AetherSheetDetent.half);

  late final Listenable _canvasRebuildListenable = Listenable.merge(<Listenable>[
    widget.controller,
    _minimapNotifier,
    _canvasClearanceNotifier,
  ]);
  late final Widget _stableCanvas;

  // 命令面板模型缓存：避免任意 UI 重建时都遍历全图节点执行正则提取
  AetherCommandModel? _cachedCommandModel;
  MindMapProject? _cmdCacheProject;
  String? _cmdCacheSelectedId;
  bool? _cmdCacheIsDark;
  bool? _cmdCacheFocusMode;
  bool? _cmdCacheLighting;
  double? _cmdCacheUiScale;
  AetherDensity? _cmdCacheDensity;
  bool? _cmdCacheLeftSidebar;
  bool? _cmdCacheFloatingTodo;
  bool? _cmdCacheMinimap;
  bool? _cmdCacheImmersiveMode;
  late final Listenable _sidebarsListenable = Listenable.merge(<Listenable>[
    _rightPanelController,
    _leftPanelController,
  ]);
  String? _lastReportedProjectName;
  Timer? _resizeHitReportTimer;
  bool _isProjectMenuOpen = false;
  bool _isCanvasContextMenuOpen = false;
  bool _showInspector = false;
  int _inspectorTabIndex = 0;
  int _focusNoteRequestToken = 0;
  bool _showLeftSidebar = false;
  int _leftTabIndex = 0;
  bool _showFloatingTodoSidebar = false;
  bool _showFindBar = false;
  bool _showMinimap = false;
  bool _immersiveMode = false;
  bool _reduceMotion = false;
  bool _showHomePage = false;
  bool _renderedHomePage = false;
  double _lastWorkbenchWidth = 1280.0;
  bool _wasKeyboardOpen = false;

  _CenterOverlayKind? _activeCenterOverlay;
  _CenterOverlayKind? _renderedCenterOverlay;
  bool _settingsFocusAi = false;
  bool _settingsFocusMcp = false;
  bool _settingsFocusCloudSync = false;
  int _settingsOverlayEpoch = 0;
  bool _returnToDeliverablesAfterSettings = false;
  bool _autoOnboardingTriggered = false;
  bool _checkedInitialShareUrl = false;
  bool _savingSharedPreview = false;
  String? _lightboxNodeId;

  @override
  void initState() {
    super.initState();
    _stableCanvas = RepaintBoundary(
      child: ListenableBuilder(
        listenable: _canvasRebuildListenable,
        builder: (context, _) {
          final mini = _minimapNotifier.value;
          final clearance = _canvasClearanceNotifier.value;
          return MindMapCanvas(
            stylusController: _stylusController,
            onOpenPdfPip: _openPdfPip,
            controller: widget.controller,
            viewportController: _viewportController,
            showMinimap: mini.show,
            minimapRightInset: mini.rightInset,
            topSafeClearance: clearance.top,
            bottomSafeClearance: clearance.bottom,
            hideFloatingQuickBars: clearance.hideFloatingQuickBars,
            onContextMenuOpenChanged: (open) =>
                _isCanvasContextMenuOpen = open,
            onEditNote: (id) => _openInspectorFor(id, tabIndex: 2),
            onEditStyle: (id) => _openInspectorFor(id, tabIndex: 0),
            onAiDecompose: (id) => unawaited(_runAiDecomposeFor(id)),
            onAiExtractDocument: (id) =>
                unawaited(_runAiExtractDocumentFor(id)),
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
                AetherToastManager.of(this.context).show(
              count > 1
                  ? '已将 $count 个节点连接到「$targetTitle」'
                  : '已连接到「$targetTitle」',
              tone: AetherFeedbackTone.success,
            ),
            onNodesDetached: (count) => AetherToastManager.of(this.context).show(
              count > 1
                  ? '已断开 $count 个节点的上级连线（转为自由节点）'
                  : '已断开与上一级连接（转为自由节点）',
              tone: AetherFeedbackTone.info,
            ),
            onStyleCopied: () => AetherToastManager.of(this.context).show(
              '已复制节点样式，选中其他节点按 Ctrl+Alt+V 粘贴',
              tone: AetherFeedbackTone.info,
            ),
            onStylePasted: (count) => AetherToastManager.of(this.context).show(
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
            onCodeCopied: () => AetherToastManager.of(this.context).show(
              '已复制代码片段到剪贴板',
              tone: AetherFeedbackTone.success,
            ),
            onOpenMediaLightbox: _openMediaLightbox,
            onOpenFileNodeExternal: (id) =>
                unawaited(_handleOpenFileNodeExternal(id)),
            onRelocateNodeMedia: (id) =>
                unawaited(_handleRelocateNodeMedia(id)),
            onAiGenerateProject: _promptAiGenerateProject,
          );
        },
      ),
    );
    if (widget.onboardingController != null) {
      _onboardingController = widget.onboardingController!;
      _ownsOnboardingController = false;
    } else {
      _onboardingController = OnboardingController(
        mindMapController: widget.controller,
        persist:
            widget.persistOnboarding ?? widget.controller.persistAppearance,
      );
      _ownsOnboardingController = true;
    }
    _onboardingRepaintListenable = Listenable.merge(<Listenable>[
      widget.controller,
      _viewportController.cameraListenable,
      _sidebarsListenable,
    ]);
    _onboardingController.addListener(_onOnboardingChanged);
    widget.controller.addListener(_onControllerChangedForDeferred);
    if (!_onboardingController.isInitialized) {
      unawaited(_onboardingController.initialize());
    }
    HardwareKeyboard.instance.addHandler(_handleGlobalKeyEvent);
    _rightPanelController.addListener(_onRightPanelTick);
    _leftPanelController.addListener(_onLeftPanelTick);
    _centerOverlayAnim.addStatusListener(_onCenterOverlayAnimStatus);
    _homeTransitionAnim.addStatusListener(_onHomeTransitionAnimStatus);
    widget.controller.uiScaleListenable.addListener(_onUiScaleChanged);
    widget.windowController?.addListener(_onWindowStateChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AetherTheme.motionOf(context).reduceMotion;
    _scheduleHitRegionsReport();
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleGlobalKeyEvent);
    _onboardingController.removeListener(_onOnboardingChanged);
    widget.controller.removeListener(_onControllerChangedForDeferred);
    if (_ownsOnboardingController) {
      _onboardingController.dispose();
    }
    widget.controller.uiScaleListenable.removeListener(_onUiScaleChanged);
    widget.windowController?.removeListener(_onWindowStateChanged);
    _resizeHitReportTimer?.cancel();
    _rightPanelController
      ..removeListener(_onRightPanelTick)
      ..dispose();
    _leftPanelController
      ..removeListener(_onLeftPanelTick)
      ..dispose();
    _hitRegionNotifier.dispose();
    _centerOverlayAnim.removeStatusListener(_onCenterOverlayAnimStatus);
    _centerOverlayCurve.dispose();
    _centerOverlayAnim.dispose();
    _homeTransitionAnim.removeStatusListener(_onHomeTransitionAnimStatus);
    _homeTransitionCurve.dispose();
    _homeTransitionAnim.dispose();
    _sheetTransitionAnim.dispose();
    _minimapNotifier.dispose();
    _canvasClearanceNotifier.dispose();
    _inspectorSheetController.dispose();
    _leftSheetController.dispose();
    _todoSheetController.dispose();
    _stylusController.dispose();
    _viewportController.dispose();
    _shortcutFocusNode.dispose();
    super.dispose();
  }

  void _syncMinimapState() {
    final next = (
      show: _showMinimap,
      rightInset: _showMinimap
          ? (_showInspector ? _rightPanelController.width + 16.0 : 16.0)
          : 16.0,
    );
    if (_minimapNotifier.value != next) {
      _minimapNotifier.value = next;
    }
  }

  void _toggleMinimap() {
    setState(() => _showMinimap = !_showMinimap);
    _syncMinimapState();
  }

  /// 零主线程阻塞切页动效：不调用同步 toImageSync GPU 回读，
  /// 直接在预缓存 RepaintBoundary 上驱动方向感知左右滑动 + 轻量化横向高斯动态模糊。
  void _performAnimatedSheetSwitch({
    required double direction,
    required VoidCallback action,
  }) {
    if (_reduceMotion) {
      action();
      return;
    }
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
    _maybePromptDeferredFeature(DeferredFeatureKind.multiSheetTabs);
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

  void _onRightPanelTick() {
    if (!mounted) return;
    // 仅在侧栏弹簧着陆静止时触发 AetherWindowHitScope 刷新，彻底避免动画期间每帧 FFI 上报
    if (!_rightPanelController.isAnimating) {
      _scheduleHitRegionsReport();
    }
  }

  void _onLeftPanelTick() {
    if (!mounted) return;
    if (!_leftPanelController.isAnimating) {
      _scheduleHitRegionsReport();
    }
  }

  void _onHomeTransitionAnimStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && !_showHomePage && mounted) {
      setState(() => _renderedHomePage = false);
      _scheduleHitRegionsReport();
    }
  }

  void _setHomePageVisible(bool visible) {
    if (_showHomePage == visible) return;
    FocusManager.instance.primaryFocus?.unfocus();
    if (visible) {
      widget.controller.stopEditing();
      unawaited(widget.controller.flushSave());
      setState(() {
        _showHomePage = true;
        _renderedHomePage = true;
      });
      if (_reduceMotion) {
        _homeTransitionAnim.value = 1.0;
      } else {
        _homeTransitionAnim.forward();
      }
      _scheduleHitRegionsReport();
      _maybePromptDeferredFeature(DeferredFeatureKind.projectHome);
      _onboardingController.markChecklistCompleted(
        OnboardingChecklistIds.projectHome,
      );
    } else {
      setState(() => _showHomePage = false);
      if (_reduceMotion) {
        _homeTransitionAnim.value = 0.0;
        setState(() => _renderedHomePage = false);
        _scheduleHitRegionsReport();
      } else {
        _homeTransitionAnim.reverse();
      }
    }
  }

  Future<void> _openProjectFromHome(String projectId) async {
    if (widget.controller.activeProject?.id != projectId) {
      await widget.controller.switchProject(projectId);
    }
    if (!mounted) return;
    _setHomePageVisible(false);
  }

  Future<void> _exportProjectFromHome(String projectId) async {
    if (widget.controller.activeProject?.id != projectId) {
      await widget.controller.switchProject(projectId);
    }
    if (!mounted) return;
    await _openImportExportHub();
  }

  bool get _isMobileDrawerViewport => _lastWorkbenchWidth < 680.0;
  bool get _isMobilePhoneViewport => _lastWorkbenchWidth < 600.0;

  void _syncMobileInspectorDetentForTab(int tabIndex) {
    if (!_isMobilePhoneViewport) return;
    final target = (tabIndex == 2 || tabIndex == 3)
        ? AetherSheetDetent.full
        : AetherSheetDetent.half;
    if (!_inspectorSheetController.isAttached) {
      _inspectorSheetController.jumpTo(target);
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _showInspector && _inspectorSheetController.isAttached) {
        _inspectorSheetController.animateTo(target);
      }
    });
  }

  void _setInspectorVisible(bool visible, {int? tabIndex}) {
    final tabChanged = tabIndex != null && tabIndex != _inspectorTabIndex;
    if (_showInspector == visible && !tabChanged) return;
    final mobile = _isMobileDrawerViewport;
    final nextTab = tabIndex ?? _inspectorTabIndex;
    setState(() {
      _showInspector = visible;
      if (tabIndex != null) _inspectorTabIndex = tabIndex;
      if (visible && mobile) {
        _showLeftSidebar = false;
        _showFloatingTodoSidebar = false;
        _showFindBar = false;
      }
    });
    if (visible && mobile) {
      widget.controller.clearSearchHighlights();
      _syncMobileInspectorDetentForTab(nextTab);
    }
    _syncMinimapState();
    _scheduleHitRegionsReport();
  }

  void _setLeftSidebarVisible(bool visible, {int? tabIndex}) {
    final tabChanged = tabIndex != null && tabIndex != _leftTabIndex;
    if (_showLeftSidebar == visible && !tabChanged) return;
    final mobile = _isMobileDrawerViewport;
    setState(() {
      _showLeftSidebar = visible;
      if (tabIndex != null) _leftTabIndex = tabIndex;
      if (visible && mobile) {
        _showInspector = false;
        _showFloatingTodoSidebar = false;
        _showFindBar = false;
      }
    });
    if (visible && mobile) {
      widget.controller.clearSearchHighlights();
      _syncMinimapState();
    }
    _scheduleHitRegionsReport();
    if (visible && (tabIndex ?? _leftTabIndex) == 1) {
      _maybePromptDeferredFeature(DeferredFeatureKind.localMcpHarness);
    }
  }

  void _setFloatingTodoVisible(bool visible) {
    if (_showFloatingTodoSidebar == visible) return;
    final mobile = _isMobileDrawerViewport;
    setState(() {
      _showFloatingTodoSidebar = visible;
      if (visible && mobile) {
        _showLeftSidebar = false;
        _showInspector = false;
        _showFindBar = false;
      }
    });
    if (visible && mobile) {
      widget.controller.clearSearchHighlights();
      _syncMinimapState();
    }
  }

  void _setFindBarVisible(bool visible) {
    if (_showFindBar == visible) return;
    final mobile = _isMobileDrawerViewport;
    setState(() {
      _showFindBar = visible;
      if (visible && mobile) {
        _showLeftSidebar = false;
        _showInspector = false;
        _showFloatingTodoSidebar = false;
      }
    });
    if (!visible) {
      widget.controller.clearSearchHighlights();
    } else if (mobile) {
      _syncMinimapState();
    }
  }

  void _scheduleHitRegionsReport() {
    if (widget.windowController == null || !mounted || _hasModalAbove) return;
    _hitRegionNotifier.value++;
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

    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (_onboardingController.activeMode == OnboardingMode.featureSpotlight) {
        _onboardingController.dismissSpotlight();
        return true;
      }
      if (_onboardingController.activeMode == OnboardingMode.productTour) {
        _onboardingController.skipProductTour(enterWalkthrough: false);
        return true;
      }
      if (_onboardingController.activeMode == OnboardingMode.coachMark) {
        _onboardingController.dismissCoachMark();
        return true;
      }
    }

    if (_activeCenterOverlay != null) {
      if (event.logicalKey == LogicalKeyboardKey.escape) {
        _closeCenterOverlay();
        return true;
      }
      return false;
    }

    if (_showHomePage) {
      final hw = HardwareKeyboard.instance;
      final isPrimaryMod = hw.isControlPressed || hw.isMetaPressed;
      if (!_isTextInputFocused()) {
        if (event.logicalKey == LogicalKeyboardKey.escape &&
            widget.controller.activeProject != null) {
          _setHomePageVisible(false);
          return true;
        }
        if (isPrimaryMod &&
            !hw.isShiftPressed &&
            !hw.isAltPressed &&
            event.logicalKey == LogicalKeyboardKey.keyH) {
          _setHomePageVisible(false);
          return true;
        }
        if (isPrimaryMod &&
            !hw.isShiftPressed &&
            !hw.isAltPressed &&
            event.logicalKey == LogicalKeyboardKey.keyN) {
          unawaited(_promptCreateProject(exitHomeOnCreate: true));
          return true;
        }
        if (isPrimaryMod &&
            !hw.isShiftPressed &&
            !hw.isAltPressed &&
            event.logicalKey == LogicalKeyboardKey.comma) {
          _openSettings();
          return true;
        }
      }
      return false;
    }

    if (_isProjectMenuOpen ||
        _isCanvasContextMenuOpen ||
        _paletteController.isOpen ||
        widget.controller.isEditing ||
        _isTextInputFocused()) {
      return false;
    }

    final ctrl = widget.controller;
    final key = event.logicalKey;
    final phys = event.physicalKey;
    final hw = HardwareKeyboard.instance;
    final isPrimaryMod = hw.isControlPressed || hw.isMetaPressed;
    final isShift = hw.isShiftPressed;
    final isAlt = hw.isAltPressed;

    if (isPrimaryMod && isAlt) {
      final selectedId = ctrl.selectedNodeId;
      if (key == LogicalKeyboardKey.keyM && selectedId != null) {
        _openInspectorAndFocusNote(selectedId);
        return true;
      }
      if (key == LogicalKeyboardKey.keyF) {
        _toggleImmersiveMode();
        return true;
      }
      if (key == LogicalKeyboardKey.slash ||
          key == LogicalKeyboardKey.numpadDivide) {
        ctrl.collapseToLevelOne();
        AetherToastManager.of(context).show(
          '已收起全部二级分支',
          tone: AetherFeedbackTone.info,
        );
        return true;
      }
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
      final activeTargetId = ctrl.selectedNodeId ??
          (ctrl.selectedNodeIds.isNotEmpty ? ctrl.selectedNodeIds.first : null);
      if (!isShift && key == LogicalKeyboardKey.keyB && activeTargetId != null) {
        ctrl.toggleNodeMarkdownFormat(activeTargetId, MdInlineFormat.bold);
        return true;
      }
      if (!isShift && key == LogicalKeyboardKey.keyI && activeTargetId != null) {
        ctrl.toggleNodeMarkdownFormat(activeTargetId, MdInlineFormat.italic);
        return true;
      }
      if (!isShift && key == LogicalKeyboardKey.keyU && activeTargetId != null) {
        ctrl.toggleNodeMarkdownFormat(activeTargetId, MdInlineFormat.underline);
        return true;
      }
      if (isShift && key == LogicalKeyboardKey.keyX && activeTargetId != null) {
        ctrl.toggleNodeMarkdownFormat(
          activeTargetId,
          MdInlineFormat.strikethrough,
        );
        return true;
      }
      if (!isShift &&
          (key == LogicalKeyboardKey.backquote ||
              phys == PhysicalKeyboardKey.backquote) &&
          activeTargetId != null) {
        ctrl.toggleNodeMarkdownFormat(activeTargetId, MdInlineFormat.code);
        return true;
      }
      if (((!isShift &&
                  (key == LogicalKeyboardKey.bracketLeft ||
                      phys == PhysicalKeyboardKey.bracketLeft)) ||
              (isShift &&
                  (key == LogicalKeyboardKey.comma ||
                      phys == PhysicalKeyboardKey.comma))) &&
          activeTargetId != null) {
        ctrl.adjustNodeFontSize(activeTargetId, -1);
        return true;
      }
      if (((!isShift &&
                  (key == LogicalKeyboardKey.bracketRight ||
                      phys == PhysicalKeyboardKey.bracketRight)) ||
              (isShift &&
                  (key == LogicalKeyboardKey.period ||
                      phys == PhysicalKeyboardKey.period))) &&
          activeTargetId != null) {
        ctrl.adjustNodeFontSize(activeTargetId, 1);
        return true;
      }
      if (isShift && key == LogicalKeyboardKey.space && activeTargetId != null) {
        ctrl.resetNodeStyle(activeTargetId);
        AetherToastManager.of(context).show(
          '已清除节点外观样式（Ctrl+Z 可撤销）',
          tone: AetherFeedbackTone.info,
        );
        return true;
      }
      if (isShift &&
          (key == LogicalKeyboardKey.digit9 ||
              key == LogicalKeyboardKey.numpad9 ||
              phys == PhysicalKeyboardKey.digit9 ||
              phys == PhysicalKeyboardKey.numpad9) &&
          activeTargetId != null) {
        ctrl.toggleTask(activeTargetId);
        return true;
      }
      if (key == LogicalKeyboardKey.backspace && ctrl.selectedNodeId != null) {
        final removed = ctrl.removeNodeKeepingChildren(ctrl.selectedNodeId!);
        if (removed) {
          AetherToastManager.of(context).show(
            '已移除当前节点并保留子分支（Ctrl+Z 可撤销）',
            tone: AetherFeedbackTone.info,
          );
          return true;
        }
        return false;
      }
      if (!isShift && key == LogicalKeyboardKey.keyD && ctrl.selectedCount > 0) {
        final cloned = ctrl.duplicateSelectedNodes();
        if (cloned.isNotEmpty) {
          AetherToastManager.of(context).show(
            cloned.length > 1
                ? '已克隆 ${cloned.length} 个节点副本'
                : '已克隆当前节点副本',
            tone: AetherFeedbackTone.success,
          );
          return true;
        }
        return false;
      }
      if (!isShift && key == LogicalKeyboardKey.keyR) {
        _centerOnRootNode();
        return true;
      }
      if (!isShift && key == LogicalKeyboardKey.keyH) {
        _setHomePageVisible(!_showHomePage);
        return true;
      }
      if (!isShift && key == LogicalKeyboardKey.keyN) {
        unawaited(_promptCreateProject());
        return true;
      }
      if (!isShift && key == LogicalKeyboardKey.comma) {
        _openSettings();
        return true;
      }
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
      if (key == LogicalKeyboardKey.backslash ||
          phys == PhysicalKeyboardKey.backslash) {
        if (isShift) {
          _setInspectorVisible(!_showInspector);
        } else {
          _setLeftSidebarVisible(!_showLeftSidebar);
        }
        return true;
      }
      if (isShift && key == LogicalKeyboardKey.keyT) {
        _setFloatingTodoVisible(!_showFloatingTodoSidebar);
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
        final started =
            _viewportController.startAddRelationship(ctrl.selectedNodeId!);
        if (started) {
          _maybePromptDeferredFeature(
            DeferredFeatureKind.relationshipAndAnnotations,
          );
        }
        return started;
      }
      if (isShift && key == LogicalKeyboardKey.keyB && ctrl.selectedCount > 0) {
        final id = ctrl.addBoundaryForNodes(ctrl.selectedNodeIds);
        if (id != null) {
          AetherToastManager.of(context).show(
            '已添加外框分组（点击标题可编辑或删除）',
            tone: AetherFeedbackTone.success,
          );
          _maybePromptDeferredFeature(
            DeferredFeatureKind.relationshipAndAnnotations,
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
          _maybePromptDeferredFeature(
            DeferredFeatureKind.relationshipAndAnnotations,
          );
          return true;
        }
      }
      if (isShift && key == LogicalKeyboardKey.keyE) {
        unawaited(_openImportExportHub());
        return true;
      }
      if (!isShift && key == LogicalKeyboardKey.keyM) {
        _toggleMinimap();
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
        _setFindBarVisible(true);
        return true;
      }
      return false;
    }

    if (isAlt && !isPrimaryMod) {
      if (isShift && key == LogicalKeyboardKey.keyA) {
        ctrl.expandAllNodes();
        return true;
      }
      if (isShift) {
        final level = _resolveOutlineLevelKey(key, phys);
        if (level != null) {
          ctrl.expandToLevel(level);
          return true;
        }
      }
      final selectedId = ctrl.selectedNodeId;
      if (selectedId != null) {
        if (isShift && key == LogicalKeyboardKey.arrowLeft) {
          return ctrl.promoteNode(selectedId);
        }
        if (isShift && key == LogicalKeyboardKey.arrowRight) {
          return ctrl.demoteNode(selectedId);
        }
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
      if (_immersiveMode) {
        _toggleImmersiveMode(forceValue: false);
        return true;
      }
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

    if (isShift &&
        !isPrimaryMod &&
        !isAlt &&
        (key == LogicalKeyboardKey.arrowUp ||
            key == LogicalKeyboardKey.arrowDown)) {
      return ctrl.extendSiblingSelection(
        key == LogicalKeyboardKey.arrowUp ? -1 : 1,
      );
    }

    if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight) {
      return _viewportController.navigateDirection(key);
    }

    if (key == LogicalKeyboardKey.delete ||
        key == LogicalKeyboardKey.backspace) {
      if (_viewportController.detachSelectedEdge()) {
        return true;
      }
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
    if (!isPrimaryMod && !isAlt && ctrl.selectedCount == 1) {
      if (key == LogicalKeyboardKey.process) {
        ctrl.startEditing(selectedId, replaceInitialText: '');
        return true;
      }
      final ch = event.character;
      if (ch != null &&
          ch.isNotEmpty &&
          ch != ' ' &&
          ch.codeUnits.every((c) => c >= 0x20 && c != 0x7F)) {
        ctrl.startEditing(selectedId, replaceInitialText: ch);
        return true;
      }
    }
    return false;
  }

  int? _resolveOutlineLevelKey(
    LogicalKeyboardKey key,
    PhysicalKeyboardKey phys,
  ) {
    if (key == LogicalKeyboardKey.digit1 ||
        key == LogicalKeyboardKey.numpad1 ||
        phys == PhysicalKeyboardKey.digit1 ||
        phys == PhysicalKeyboardKey.numpad1) {
      return 1;
    }
    if (key == LogicalKeyboardKey.digit2 ||
        key == LogicalKeyboardKey.numpad2 ||
        phys == PhysicalKeyboardKey.digit2 ||
        phys == PhysicalKeyboardKey.numpad2) {
      return 2;
    }
    if (key == LogicalKeyboardKey.digit3 ||
        key == LogicalKeyboardKey.numpad3 ||
        phys == PhysicalKeyboardKey.digit3 ||
        phys == PhysicalKeyboardKey.numpad3) {
      return 3;
    }
    if (key == LogicalKeyboardKey.digit4 ||
        key == LogicalKeyboardKey.numpad4 ||
        phys == PhysicalKeyboardKey.digit4 ||
        phys == PhysicalKeyboardKey.numpad4) {
      return 4;
    }
    if (key == LogicalKeyboardKey.digit5 ||
        key == LogicalKeyboardKey.numpad5 ||
        phys == PhysicalKeyboardKey.digit5 ||
        phys == PhysicalKeyboardKey.numpad5) {
      return 5;
    }
    if (key == LogicalKeyboardKey.digit6 ||
        key == LogicalKeyboardKey.numpad6 ||
        phys == PhysicalKeyboardKey.digit6 ||
        phys == PhysicalKeyboardKey.numpad6) {
      return 6;
    }
    if (key == LogicalKeyboardKey.digit7 ||
        key == LogicalKeyboardKey.numpad7 ||
        phys == PhysicalKeyboardKey.digit7 ||
        phys == PhysicalKeyboardKey.numpad7) {
      return 7;
    }
    if (key == LogicalKeyboardKey.digit8 ||
        key == LogicalKeyboardKey.numpad8 ||
        phys == PhysicalKeyboardKey.digit8 ||
        phys == PhysicalKeyboardKey.numpad8) {
      return 8;
    }
    if (key == LogicalKeyboardKey.digit9 ||
        key == LogicalKeyboardKey.numpad9 ||
        phys == PhysicalKeyboardKey.digit9 ||
        phys == PhysicalKeyboardKey.numpad9) {
      return 9;
    }
    return null;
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
        final createdId = ctrl.addRichNode(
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
            thumbnailBase64: pastedImg.thumbnailBase64,
            thumbnailMime: pastedImg.thumbnailMime,
            thumbnailWidth: pastedImg.thumbnailWidth,
            thumbnailHeight: pastedImg.thumbnailHeight,
            thumbnailSourceKey: pastedImg.thumbnailSourceKey,
          ),
        );
        if (createdId != null &&
            pastedImg.thumbnailBase64 == null &&
            pastedImg.localPath != null) {
          unawaited(
            _attachThumbnailInBackground(
              createdId,
              localPath: pastedImg.localPath!,
              fileName: pastedImg.name,
              mimeType: 'image/png',
            ),
          );
        }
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

      final choice = await showMarkdownPasteChoiceDialog(
        context,
        rawText: clipText,
        splitNodeCount: splitCount,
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
    if (focusMcpSection) {
      _maybePromptDeferredFeature(DeferredFeatureKind.localMcpHarness);
    }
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
    _maybePromptDeferredFeature(DeferredFeatureKind.deliverablesHub);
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

  void _openOnboarding() {
    if (_hasModalAbove) return;
    if (widget.controller.isEditing) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    setState(() {
      _returnToDeliverablesAfterSettings = false;
      _activeCenterOverlay = _CenterOverlayKind.onboarding;
      _renderedCenterOverlay = _CenterOverlayKind.onboarding;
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

  void _maybeAutoStartFirstRunOnboarding() {
    if (!mounted ||
        !_allowAutoOnboarding ||
        _autoOnboardingTriggered ||
        widget.controller.isLoading ||
        !_onboardingController.isInitialized ||
        widget.controller.hasCompletedOnboarding ||
        _onboardingController.hasStartedFirstRun ||
        _activeCenterOverlay != null ||
        _showHomePage ||
        _hasModalAbove) {
      return;
    }
    _autoOnboardingTriggered = true;
    unawaited(
      _startInteractiveTutorial(
        resetProject: false,
        startWithTour: true,
      ),
    );
  }

  void _onOnboardingChanged() {
    if (!mounted) return;
    _maybeAutoStartFirstRunOnboarding();

    final prevMode = _lastOnboardingMode;
    final nextMode = _onboardingController.activeMode;
    if (nextMode != prevMode) {
      _lastOnboardingMode = nextMode;
      _scheduleHitRegionsReport();
      final wasBlockingPop = prevMode == OnboardingMode.productTour ||
          prevMode == OnboardingMode.featureSpotlight;
      final isBlockingPop = nextMode == OnboardingMode.productTour ||
          nextMode == OnboardingMode.featureSpotlight;
      if (wasBlockingPop != isBlockingPop) {
        setState(() {});
      }
    }

    if (_onboardingController.completionToastRevision !=
        _lastOnboardingToastRevision) {
      _lastOnboardingToastRevision =
          _onboardingController.completionToastRevision;
      final msg = _onboardingController.lastCompletionToast;
      if (msg != null && msg.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          try {
            AetherToastManager.of(context).show(
              msg,
              tone: AetherFeedbackTone.success,
            );
          } catch (_) {
            // 允许在无 overlay host 环境下安全跳过 toast。
          }
        });
      }
    }

    final focusId = _onboardingController.activeFocusNodeId;
    if (focusId != _lastOnboardingFocusNodeId) {
      _lastOnboardingFocusNodeId = focusId;
      if (focusId != null && widget.controller.isActiveProjectTutorial) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (_onboardingController.activeFocusNodeId == focusId) {
            _focusAndRevealNode(focusId);
          }
        });
      }
    }

    if (_onboardingController.pendingDeferredPrompt != null &&
        !_deferredDialogOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_presentPendingDeferredDialog());
      });
    }
  }

  Future<void> _presentPendingDeferredDialog() async {
    if (!mounted || _deferredDialogOpen || _hasModalAbove) return;
    final kind = _onboardingController.pendingDeferredPrompt;
    final lesson = _onboardingController.pendingDeferredLesson;
    if (kind == null || lesson == null) return;
    _deferredDialogOpen = true;
    try {
      await showDeferredFeatureTeachingDialog(
        context,
        lesson: lesson,
        onAccept: () => _onboardingController.acceptDeferredPrompt(kind),
        onDecline: ({required bool neverAskAgain}) => _onboardingController
            .declineDeferredPrompt(kind, neverAskAgain: neverAskAgain),
      );
    } finally {
      _deferredDialogOpen = false;
      if (mounted) _scheduleHitRegionsReport();
    }
  }

  void _onControllerChangedForDeferred() {
    final project = widget.controller.activeProject;
    if (project == null) return;
    final relCount = project.relationships.length;
    final boundaryCount = project.boundaries.length;
    final summaryCount = project.summaries.length;

    final sameContext = _trackedAnnotationProjectId == project.id &&
        _trackedAnnotationSheetId == project.activeSheetId;
    final increased = sameContext &&
        (relCount > _trackedRelCount ||
            boundaryCount > _trackedBoundaryCount ||
            summaryCount > _trackedSummaryCount);

    _trackedAnnotationProjectId = project.id;
    _trackedAnnotationSheetId = project.activeSheetId;
    _trackedRelCount = relCount;
    _trackedBoundaryCount = boundaryCount;
    _trackedSummaryCount = summaryCount;

    if (increased) {
      _maybePromptDeferredFeature(
        DeferredFeatureKind.relationshipAndAnnotations,
      );
    }
  }

  void _maybePromptDeferredFeature(DeferredFeatureKind kind) {
    if (!_allowAutoOnboarding) return;
    _onboardingController.maybePromptDeferredFeature(kind);
  }

  Future<void> _startInteractiveTutorial({
    bool resetProject = false,
    bool startWithTour = true,
    bool resetProgress = false,
  }) async {
    if (_showHomePage) _setHomePageVisible(false);
    if (_activeCenterOverlay != null) {
      _closeCenterOverlay(forceDismissAll: true);
    }
    if (_immersiveMode) _toggleImmersiveMode(forceValue: false);

    await _onboardingController.startTutorialExperience(
      resetProject: resetProject,
      startWithTour: startWithTour,
      resetProgress: resetProgress,
    );
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final focusId = _onboardingController.activeFocusNodeId ??
          TutorialProjectFactory.rootNodeId;
      _focusAndRevealNode(focusId);
      _scheduleHitRegionsReport();
    });
  }

  Future<void> _handleJumpToChecklistItem(String itemId) async {
    final item = OnboardingCatalog.checklistItemById(itemId);
    if (item == null) return;
    if (item.isWalkthroughTask && !widget.controller.isActiveProjectTutorial) {
      await widget.controller.openOrResetTutorialProject(reset: false);
      if (!mounted) return;
    }
    _onboardingController.jumpToChecklistItem(itemId);
    final focusId = _onboardingController.activeFocusNodeId;
    if (focusId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusAndRevealNode(focusId);
      });
    }
  }

  void _handleSpotlightPrimaryAction(SpotlightLesson lesson) {
    final actionId = lesson.primaryActionId;
    _onboardingController.nextSpotlightStep();
    if (actionId == 'open_project_home') {
      _setHomePageVisible(true);
    } else if (actionId == 'open_ai_harness_setup') {
      _openSettings(focusMcpSection: true);
    }
  }

  Rect? _rectOfGlobalKey(GlobalKey key) {
    final renderObj = key.currentContext?.findRenderObject();
    if (renderObj is! RenderBox || !renderObj.hasSize) return null;
    final size = renderObj.size;
    if (size.isEmpty) return null;
    final topLeft = renderObj.localToGlobal(Offset.zero);
    final bottomRight = renderObj.localToGlobal(
      size.bottomRight(Offset.zero),
    );
    return Rect.fromPoints(topLeft, bottomRight);
  }

  Rect? _resolveOnboardingAnchorGlobalRect(
    OnboardingAnchorId anchor,
    String? focusNodeId,
  ) {
    if (_showHomePage) {
      return switch (anchor) {
        OnboardingAnchorId.topLeftHomeButton =>
          _rectOfGlobalKey(_anchorHomeReturnCanvasKey) ??
              _rectOfGlobalKey(_anchorHomeProjectGridKey),
        _ => _rectOfGlobalKey(_anchorHomeProjectGridKey) ??
            _rectOfGlobalKey(_anchorHomeReturnCanvasKey),
      };
    }

    if (_renderedCenterOverlay != null) {
      return _rectOfGlobalKey(_anchorCenterOverlayKey);
    }

    return switch (anchor) {
      OnboardingAnchorId.canvasWorkspace => (focusNodeId != null
              ? _viewportController.getNodeGlobalRect(focusNodeId)
              : null) ??
          _rectOfGlobalKey(_anchorCanvasKey),
      OnboardingAnchorId.nodeQuickBar =>
        _viewportController.getQuickBarGlobalRect() ??
            (focusNodeId != null
                ? _viewportController.getNodeGlobalRect(focusNodeId)
                : null) ??
            _rectOfGlobalKey(_anchorTopCenterToolbarKey),
      OnboardingAnchorId.topLeftHomeButton =>
        _rectOfGlobalKey(_anchorTopLeftHomeKey),
      OnboardingAnchorId.topCenterToolbar =>
        _rectOfGlobalKey(_anchorTopCenterToolbarKey),
      OnboardingAnchorId.topCenterAddChild =>
        _rectOfGlobalKey(_anchorTopCenterAddChildKey) ??
            _rectOfGlobalKey(_anchorTopCenterToolbarKey),
      OnboardingAnchorId.topRightInspectorToggle =>
        _rectOfGlobalKey(_anchorTopRightInspectorKey),
      OnboardingAnchorId.topRightDeliverablesButton =>
        _rectOfGlobalKey(_anchorTopRightDeliverablesKey) ??
            _rectOfGlobalKey(_anchorTopRightInspectorKey),
      OnboardingAnchorId.topRightThemeToggle =>
        _rectOfGlobalKey(_anchorTopRightThemeKey) ??
            _rectOfGlobalKey(_anchorTopRightInspectorKey),
      OnboardingAnchorId.todoFloatingPill =>
        _rectOfGlobalKey(_anchorTodoPillKey),
      OnboardingAnchorId.bottomLeftLayoutToggle =>
        _rectOfGlobalKey(_anchorBottomLeftLayoutKey),
      OnboardingAnchorId.bottomSheetTabs =>
        _rectOfGlobalKey(_anchorBottomSheetTabsKey) ??
            _rectOfGlobalKey(_anchorBottomLeftLayoutKey),
      OnboardingAnchorId.bottomRightZoomPill =>
        _rectOfGlobalKey(_anchorBottomRightZoomKey),
      OnboardingAnchorId.rightInspectorPanel => _showInspector
          ? (_rectOfGlobalKey(_anchorRightInspectorKey) ??
              _rectOfGlobalKey(_anchorTopRightInspectorKey))
          : _rectOfGlobalKey(_anchorTopRightInspectorKey),
    };
  }

  Future<void> _attachThumbnailInBackground(
    String nodeId, {
    required String localPath,
    required String fileName,
    String? mimeType,
  }) async {
    final thumb = await ThumbnailService.instance.generateThumbnailForLocalPath(
      localPath,
      fileName: fileName,
      mimeType: mimeType,
    );
    if (!mounted || thumb == null) return;
    final node = widget.controller.activeProject?.nodes[nodeId];
    if (node == null) return;
    final currentPayload = node.payload ?? NodePayload();
    if (currentPayload.thumbnailSourceKey == thumb.sourceKey &&
        currentPayload.hasThumbnail) {
      return;
    }
    widget.controller.updateNodePayload(
      nodeId,
      currentPayload.copyWith(
        thumbnailBase64: thumb.base64Data,
        thumbnailMime: thumb.mimeType,
        thumbnailWidth: thumb.width,
        thumbnailHeight: thumb.height,
        thumbnailSourceKey: thumb.sourceKey,
        previewAspectRatio: currentPayload.previewAspectRatio ??
            (thumb.height > 0 ? thumb.width / thumb.height : null),
      ),
      recordUndo: false,
    );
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
      final createdId = ctrl.addRichNode(
        parentId: targetParentId,
        floatingRelativeToRoot: pos,
        kind: NodeKind.image,
        title: item.name,
        payload: NodePayload(
          imageLocalPath: item.localPath,
          imageManagedPath: item.managedPath,
          imageWebUrl: item.webUrl,
          imageNaturalWidth: item.naturalWidth ?? item.thumbnailWidth,
          imageNaturalHeight: item.naturalHeight ?? item.thumbnailHeight,
          displayWidth: 248.0,
          thumbnailBase64: item.thumbnailBase64,
          thumbnailMime: item.thumbnailMime,
          thumbnailWidth: item.thumbnailWidth,
          thumbnailHeight: item.thumbnailHeight,
          thumbnailSourceKey: item.thumbnailSourceKey,
        ),
      );
      if (createdId != null &&
          item.thumbnailBase64 == null &&
          item.localPath != null &&
          item.localPath!.trim().isNotEmpty) {
        unawaited(
          _attachThumbnailInBackground(
            createdId,
            localPath: item.localPath!,
            fileName: item.name,
            mimeType: inferMimeFromName(item.name),
          ),
        );
      }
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
    return showAetherDialog<FileNodeDisplayMode>(
      context: context,
      width: 440,
      adaptToBottomSheet: true,
      header: const Text('选择文件节点呈现方式'),
      builder: (dialogCtx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          Text(
            '文件：$fileName（${badge.shortLabel}）\n插入后仍可随时按 Alt+P 或点击节点按钮切换形态。',
            style: const TextStyle(fontSize: 13, height: 1.45),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            spacing: 8,
            children: [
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
                onPressed: () => Navigator.of(dialogCtx)
                    .pop(FileNodeDisplayMode.inlinePreview),
              ),
            ],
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
      final stat = item.path.trim().isNotEmpty
          ? await MediaPreviewService.instance.statLocalFile(item.path)
          : const LocalFileStatInfo(exists: false);
      final badge = describeFileType(item.name, item.mimeType);
      final pos = floatingRelativeToRoot == null
          ? null
          : floatingRelativeToRoot + Offset(0, i * 160.0);
      final thumbAspect = (item.thumbnailWidth != null &&
              item.thumbnailHeight != null &&
              item.thumbnailHeight! > 0)
          ? (item.thumbnailWidth! / item.thumbnailHeight!).clamp(0.45, 2.4)
          : null;
      final refId = 'file_${DateTime.now().microsecondsSinceEpoch}_$i';
      if (item.webMemoryKey != null && item.webMemoryKey!.isNotEmpty) {
        ctrl.registerWebFileMemoryKey(refId, item.webMemoryKey!);
      }
      final createdId = ctrl.addRichNode(
        parentId: targetParentId,
        floatingRelativeToRoot: pos,
        kind: NodeKind.file,
        title: item.name,
        payload: NodePayload(
          fileRef: AttachmentRef(
            id: refId,
            name: item.name,
            localPath: item.path.trim().isEmpty ? null : item.path,
            mimeType: item.mimeType,
          ),
          fileDisplayMode: chosenMode,
          fileSizeBytes: item.sizeBytes ?? stat.sizeBytes,
          previewAspectRatio: thumbAspect ?? badge.defaultAspectRatio,
          displayWidth:
              chosenMode == FileNodeDisplayMode.inlinePreview ? 280.0 : null,
          thumbnailBase64: item.thumbnailBase64,
          thumbnailMime: item.thumbnailMime,
          thumbnailWidth: item.thumbnailWidth,
          thumbnailHeight: item.thumbnailHeight,
          thumbnailSourceKey: item.thumbnailSourceKey,
        ),
      );
      if (createdId != null &&
          item.thumbnailBase64 == null &&
          item.path.trim().isNotEmpty &&
          badge.supportsInlinePreview) {
        unawaited(
          _attachThumbnailInBackground(
            createdId,
            localPath: item.path,
            fileName: item.name,
            mimeType: item.mimeType,
          ),
        );
      }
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
        final createdId = ctrl.addRichNode(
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
        if (createdId != null) {
          unawaited(
            _attachThumbnailInBackground(
              createdId,
              localPath: path,
              fileName: name,
              mimeType: inferMimeFromName(name),
            ),
          );
        }
        imgCount++;
      } else {
        final stat = await MediaPreviewService.instance.statLocalFile(path);
        if (!mounted) return;
        final badge = describeFileType(name);
        final createdId = ctrl.addRichNode(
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
        if (createdId != null && badge.supportsInlinePreview) {
          unawaited(
            _attachThumbnailInBackground(
              createdId,
              localPath: path,
              fileName: name,
              mimeType: inferMimeFromName(name),
            ),
          );
        }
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
      final payload = node.payload!;
      final localPath = ref.localPath?.trim();
      final hasLocal = localPath != null &&
          localPath.isNotEmpty &&
          MediaPreviewService.instance.supportsLocalMedia &&
          localFileExistsSync(localPath);
      if (!hasLocal && payload.onlineViewable && payload.hasOnlineSource) {
        final directUrl = payload.effectiveOnlineViewUrl;
        final isRelayDirect =
            directUrl != null && directUrl.contains('/api/share/files/');
        Uint8List? bytes;
        if (!isRelayDirect && (kIsWeb || directUrl == null || directUrl.isEmpty)) {
          bytes = await widget.controller.resolveOnlineFileBytesForNode(node);
        }
        final ok = await OnlineFileService.instance.openOnlineFileInBrowser(
          onlineUrl: (bytes != null && !isRelayDirect) ? null : directUrl,
          bytes: bytes,
          fileName: ref.name,
          mimeType: ref.mimeType,
        );
        if (!mounted) return;
        AetherToastManager.of(context).show(
          ok ? '已在浏览器中打开「${ref.name}」' : '无法打开在线文件，请稍后重试',
          tone: ok ? AetherFeedbackTone.info : AetherFeedbackTone.warning,
        );
        return;
      }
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
          imageLocalPath: item.localPath ?? p.imageLocalPath,
          imageManagedPath: item.managedPath ?? p.imageManagedPath,
          imageWebUrl: item.webUrl ?? p.imageWebUrl,
          imageNaturalWidth:
              item.naturalWidth ?? item.thumbnailWidth ?? p.imageNaturalWidth,
          imageNaturalHeight:
              item.naturalHeight ?? item.thumbnailHeight ?? p.imageNaturalHeight,
          thumbnailBase64: item.thumbnailBase64,
          thumbnailMime: item.thumbnailMime,
          thumbnailWidth: item.thumbnailWidth,
          thumbnailHeight: item.thumbnailHeight,
          thumbnailSourceKey: item.thumbnailSourceKey,
        ),
        title: item.name,
      );
      if (item.thumbnailBase64 == null &&
          item.localPath != null &&
          item.localPath!.trim().isNotEmpty) {
        unawaited(
          _attachThumbnailInBackground(
            nodeId,
            localPath: item.localPath!,
            fileName: item.name,
            mimeType: inferMimeFromName(item.name),
          ),
        );
      }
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
      final stat = item.path.trim().isNotEmpty
          ? await MediaPreviewService.instance.statLocalFile(item.path)
          : const LocalFileStatInfo(exists: false);
      final badge = describeFileType(item.name, item.mimeType);
      final p = node.payload ?? NodePayload();
      final oldRef = p.fileRef;
      final resolvedRef = (oldRef ?? AttachmentRef(id: node.id, name: item.name))
          .copyWith(
        name: item.name,
        localPath: item.path.trim().isEmpty ? oldRef?.localPath : item.path,
        mimeType: item.mimeType,
      );
      if (item.webMemoryKey != null && item.webMemoryKey!.isNotEmpty) {
        widget.controller
            .registerWebFileMemoryKey(resolvedRef.id, item.webMemoryKey!);
      }
      final thumbAspect = (item.thumbnailWidth != null &&
              item.thumbnailHeight != null &&
              item.thumbnailHeight! > 0)
          ? (item.thumbnailWidth! / item.thumbnailHeight!).clamp(0.45, 2.4)
          : null;
      widget.controller.updateNodePayload(
        nodeId,
        p.copyWith(
          fileRef: resolvedRef,
          fileSizeBytes: item.sizeBytes ?? stat.sizeBytes,
          previewAspectRatio: thumbAspect ?? p.previewAspectRatio,
          previewPage: 1,
          thumbnailBase64: item.thumbnailBase64,
          thumbnailMime: item.thumbnailMime,
          thumbnailWidth: item.thumbnailWidth,
          thumbnailHeight: item.thumbnailHeight,
          thumbnailSourceKey: item.thumbnailSourceKey,
        ),
        title: item.name,
      );
      if (item.thumbnailBase64 == null &&
          item.path.trim().isNotEmpty &&
          badge.supportsInlinePreview) {
        unawaited(
          _attachThumbnailInBackground(
            nodeId,
            localPath: item.path,
            fileName: item.name,
            mimeType: item.mimeType,
          ),
        );
      }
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
    final tpl = await showNodeTemplatePickerDialog(
      context,
      customTemplates: ctrl.customTemplates,
      onDeleteCustomTemplate: ctrl.deleteCustomTemplate,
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
    final target = await showConvertNodeKindDialog(
      context,
      currentKind: node.kind,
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
    final edited = await showRichNodeEditorDialog(
      context,
      node: node,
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
    if (_showHomePage) {
      _setHomePageVisible(false);
    }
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
    final createdName = await showAiGenerateProjectDialog(
      context,
      controller: widget.controller,
      onOpenAiSettings: () => _openSettings(focusAiSection: true),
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
        added > 0 ? '已拆解并添加 $added 个可执行子任务（可在画布底栏审阅保留）' : '未生成新的子任务',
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

  Future<void> _runAiExtractDocumentFor(String nodeId) async {
    final ctrl = widget.controller;
    ctrl.selectNode(nodeId);
    if (!ctrl.isAiConfigured) {
      AetherToastManager.of(context).show(
        '请先配置 AI 供应商密钥后再使用文档/图片提炼',
        tone: AetherFeedbackTone.warning,
      );
      _openSettings(focusAiSection: true);
      return;
    }
    AetherToastManager.of(context).show(
      'AI 正在读取节点内容并提炼分支，请稍候...',
      tone: AetherFeedbackTone.info,
    );
    try {
      final added = await ctrl.extractBranchFromNodeDocument(nodeId);
      if (!mounted) return;
      AetherToastManager.of(context).show(
        added > 0 ? '已从节点内容提炼 $added 个分支（可在画布底栏审阅保留）' : '未能从节点内容提炼出新分支',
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

  Future<void> _openShareCurrentProject() async {
    final project = widget.controller.activeProject;
    if (project == null || _hasModalAbove) return;
    final existingCount =
        widget.controller.shareLinkRecordsForProject(project.id).length;
    await showShareProjectDialog(
      context,
      project: project,
      resolveOnlineFileBytes: widget.controller.resolveOnlineFileBytesForNode,
      existingShareCount: existingCount,
      onShareCreated: (res) => widget.controller.recordCreatedShareLink(
        res,
        projectId: project.id,
        projectName: project.name,
      ),
      onShareRevoked: (shareId) =>
          widget.controller.markShareLinkRevokedLocally(shareId),
      onOpenShareLinksManager: () =>
          _openShareLinksManager(initialProjectId: project.id),
    );
  }

  Future<void> _shareProjectFromHome(String projectId) async {
    final snap = await widget.controller.loadProjectSnapshot(projectId);
    if (!mounted || snap == null || _hasModalAbove) return;
    final existingCount =
        widget.controller.shareLinkRecordsForProject(snap.id).length;
    await showShareProjectDialog(
      context,
      project: snap,
      resolveOnlineFileBytes: widget.controller.resolveOnlineFileBytesForNode,
      existingShareCount: existingCount,
      onShareCreated: (res) => widget.controller.recordCreatedShareLink(
        res,
        projectId: snap.id,
        projectName: snap.name,
      ),
      onShareRevoked: (shareId) =>
          widget.controller.markShareLinkRevokedLocally(shareId),
      onOpenShareLinksManager: () =>
          _openShareLinksManager(initialProjectId: snap.id),
    );
  }

  void _openShareLinksManager({String? initialProjectId}) {
    if (!mounted || _hasModalAbove) return;
    unawaited(
      showShareLinksManagerDialog(
        context,
        controller: widget.controller,
        initialProjectId: initialProjectId,
        onPreviewMindMapShare: _previewSharedRecordFromManager,
      ),
    );
  }

  Future<void> _previewSharedRecordFromManager(ShareLinkRecord record) async {
    try {
      final fetched = await ShareRelayService().fetchShare(record.id);
      if (!mounted) return;
      _enterFetchedSharedProject(fetched);
    } catch (error) {
      if (!mounted) return;
      AetherToastManager.of(context).show(
        error.toString(),
        tone: AetherFeedbackTone.danger,
      );
    }
  }

  Future<void> _openSharedLinkFromDialog() async {
    if (_hasModalAbove) return;
    final fetched = await showOpenSharedLinkDialog(context);
    if (!mounted || fetched == null) return;
    _enterFetchedSharedProject(fetched);
  }

  void _enterFetchedSharedProject(FetchedShareResult fetched) {
    if (_showHomePage) {
      _setHomePageVisible(false);
    }
    if (_activeCenterOverlay != null) {
      _closeCenterOverlay(forceDismissAll: true);
    }
    widget.controller.enterSharedPreviewMode(
      sharedProject: fetched.project,
      shareId: fetched.shareId,
      expiresAt: fetched.expiresAt,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _viewportController.fitToScreen();
      }
    });
    AetherToastManager.of(context).show(
      '已打开分享导图「${fetched.project.name}」，可随时点击顶部按钮保存到你的 ExMind',
      tone: AetherFeedbackTone.info,
    );
  }

  void _maybeLoadInitialSharedUrl() {
    if (_checkedInitialShareUrl) return;
    _checkedInitialShareUrl = true;
    final shareId = readInitialShareIdFromBrowserUrl();
    if (shareId == null || shareId.isEmpty) return;
    unawaited(_fetchInitialShareById(shareId));
  }

  Future<void> _fetchInitialShareById(String shareId) async {
    final service = ShareRelayService();
    try {
      final fetched = await service.fetchShare(shareId);
      if (!mounted) return;
      _enterFetchedSharedProject(fetched);
    } catch (error) {
      if (!mounted) return;
      AetherToastManager.of(context).show(
        error.toString(),
        tone: AetherFeedbackTone.danger,
      );
    }
  }

  Future<void> _handleSaveSharedPreview() async {
    if (_savingSharedPreview || !widget.controller.isViewingSharedProject) {
      return;
    }
    setState(() => _savingSharedPreview = true);
    try {
      final saved = await widget.controller.saveSharedPreviewToMyExMind();
      clearShareParamFromBrowserUrl();
      if (!mounted || saved == null) return;
      AetherToastManager.of(context).show(
        '已将「${saved.name}」保存到你的 ExMind！',
        tone: AetherFeedbackTone.success,
      );
    } catch (error) {
      if (!mounted) return;
      AetherToastManager.of(context).show(
        '保存分享导图失败：$error',
        tone: AetherFeedbackTone.danger,
      );
    } finally {
      if (mounted) setState(() => _savingSharedPreview = false);
    }
  }

  void _handleExitSharedPreview() {
    widget.controller.exitSharedPreviewMode();
    clearShareParamFromBrowserUrl();
    if (mounted) {
      AetherToastManager.of(context).show(
        '已退出分享预览并回到原工作空间',
        tone: AetherFeedbackTone.info,
      );
    }
  }

  AetherCommandModel _buildCommandModel(MindMapController ctrl) {
    final project = ctrl.activeProject;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (_cachedCommandModel != null &&
        identical(_cmdCacheProject, project) &&
        _cmdCacheSelectedId == ctrl.selectedNodeId &&
        _cmdCacheIsDark == isDark &&
        _cmdCacheFocusMode == ctrl.isFocusBranchMode &&
        _cmdCacheLighting == ctrl.surfaceLightingEnabled &&
        _cmdCacheUiScale == ctrl.uiScale &&
        _cmdCacheDensity == ctrl.density &&
        _cmdCacheLeftSidebar == _showLeftSidebar &&
        _cmdCacheFloatingTodo == _showFloatingTodoSidebar &&
        _cmdCacheMinimap == _showMinimap &&
        _cmdCacheImmersiveMode == _immersiveMode) {
      return _cachedCommandModel!;
    }
    _cmdCacheProject = project;
    _cmdCacheSelectedId = ctrl.selectedNodeId;
    _cmdCacheIsDark = isDark;
    _cmdCacheFocusMode = ctrl.isFocusBranchMode;
    _cmdCacheLighting = ctrl.surfaceLightingEnabled;
    _cmdCacheUiScale = ctrl.uiScale;
    _cmdCacheDensity = ctrl.density;
    _cmdCacheLeftSidebar = _showLeftSidebar;
    _cmdCacheFloatingTodo = _showFloatingTodoSidebar;
    _cmdCacheMinimap = _showMinimap;
    _cmdCacheImmersiveMode = _immersiveMode;
    final model = AetherCommandModel([
      if (project != null)
        for (final node in project.nodes.values)
          AetherCommandItem(
            extractPlainFirstLine(node.title),
            group: '节点定位',
            subtitle: node.hasNote ? stripMarkdownToPlainText(node.note) : '',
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
        icon: AetherIcons.workspacePremium,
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
          icon: AetherIcons.chatBubble,
          onPressed: () =>
              _openInspectorFor(ctrl.selectedNodeId!, tabIndex: 3),
        ),
      ],
      AetherCommandItem(
        'AI 模型配置',
        group: 'AI 助手',
        subtitle: '配置 DeepSeek / OpenAI / 硅基流动 / 本地 Ollama 接口与密钥',
        keywords: 'ai config api key model deepseek openai ollama 模型 密钥',
        icon: AetherIcons.smartToy,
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
        onPressed: () => ctrl.setThemeMode(
          isDark ? ThemeMode.light : ThemeMode.dark,
        ),
      ),
      AetherCommandItem(
        ctrl.layoutMode == LayoutMode.auto ? '切换到自由拖动模式' : '切换到自动排版模式',
        group: '快捷操作',
        keywords: 'layout auto free 排版 自由 自动',
        icon: ctrl.layoutMode == LayoutMode.auto
            ? AetherIcons.openWith
            : AetherIcons.accountTree,
        onPressed: () {
          final nextMode = ctrl.layoutMode == LayoutMode.auto
              ? LayoutMode.free
              : LayoutMode.auto;
          ctrl.setLayoutMode(nextMode);
          if (nextMode == LayoutMode.free) {
            _maybePromptDeferredFeature(DeferredFeatureKind.freeLayoutMode);
          }
        },
      ),
      AetherCommandItem(
        '在线分享当前导图...',
        group: '快捷操作',
        subtitle: '生成临时分享链接，他人打开后可直接保存到自己的 ExMind',
        keywords: 'share link online relay 分享 链接 在线',
        icon: AetherIcons.link,
        onPressed: () => unawaited(_openShareCurrentProject()),
      ),
      AetherCommandItem(
        '打开在线分享链接...',
        group: '快捷操作',
        subtitle: '粘贴他人分享的 ExMind 链接，预览或保存到本地',
        keywords: 'open share link import 打开 分享 链接',
        icon: AetherIcons.openInNew,
        onPressed: () => unawaited(_openSharedLinkFromDialog()),
      ),
      AetherCommandItem(
        '适应屏幕居中',
        group: '快捷操作',
        keywords: 'fit zoom center 居中 适应 缩放',
        icon: AetherIcons.fitScreen,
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
        '收起全部二级分支',
        group: '快捷操作',
        keywords: 'collapse fold level 折叠 收起 一级 二级',
        icon: AetherIcons.unfoldLess,
        shortcut: 'Ctrl+Alt+/',
        onPressed: ctrl.collapseToLevelOne,
      ),
      AetherCommandItem(
        '回到核心节点',
        group: '快捷操作',
        keywords: 'center root home 回到 核心 居中 根',
        icon: AetherIcons.myLocation,
        shortcut: 'Ctrl+R',
        onPressed: _centerOnRootNode,
      ),
      AetherCommandItem(
        _immersiveMode ? '退出沉浸画布模式' : '进入沉浸画布模式',
        group: '快捷操作',
        subtitle: '隐藏工具栏与双侧栏，专注导图创作（按 Esc 退出）',
        keywords: 'immersive focus canvas fullscreen 沉浸 画布 全屏 专注',
        icon: _immersiveMode ? AetherIcons.fullscreenExit : AetherIcons.fullscreen,
        shortcut: 'Ctrl+Alt+F',
        onPressed: _toggleImmersiveMode,
      ),
      if (ctrl.selectedNode != null && !ctrl.selectedNode!.isRoot) ...[
        AetherCommandItem(
          '克隆所选节点副本',
          group: '快捷操作',
          keywords: 'duplicate clone copy 克隆 副本',
          icon: AetherIcons.contentCopy,
          shortcut: 'Ctrl+D',
          onPressed: () {
            final cloned = ctrl.duplicateSelectedNodes();
            if (cloned.isNotEmpty) {
              AetherToastManager.of(context).show(
                cloned.length > 1
                    ? '已克隆 ${cloned.length} 个节点副本'
                    : '已克隆当前节点副本',
                tone: AetherFeedbackTone.success,
              );
            }
          },
        ),
        AetherCommandItem(
          '仅移除当前节点（子分支自动上提）',
          group: '快捷操作',
          keywords: 'remove node keep children promote 移除 节点 保留 子节点 上提',
          icon: AetherIcons.backspace,
          shortcut: 'Ctrl+Backspace',
          onPressed: () {
            if (ctrl.removeNodeKeepingChildren(ctrl.selectedNodeId!)) {
              AetherToastManager.of(context).show(
                '已移除当前节点并保留子分支（Ctrl+Z 可撤销）',
                tone: AetherFeedbackTone.info,
              );
            }
          },
        ),
        AetherCommandItem(
          '将当前分支拆分为独立子图',
          group: '快捷操作',
          subtitle: '提取所选分支及其子层级到同项目新画布标签页',
          keywords: 'split branch sheet submap 拆分 独立 子图 新画布',
          icon: AetherIcons.splitscreen,
          onPressed: () {
            final newSheetId = ctrl.splitBranchToNewSheet(ctrl.selectedNodeId!);
            if (newSheetId != null) {
              AetherToastManager.of(context).show(
                '已将当前分支拆分为独立子图（Ctrl+Z 可撤销）',
                tone: AetherFeedbackTone.success,
              );
              _maybePromptDeferredFeature(DeferredFeatureKind.multiSheetTabs);
            }
          },
        ),
      ],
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
        onPressed: () => _setFloatingTodoVisible(!_showFloatingTodoSidebar),
      ),
      AetherCommandItem(
        '打开上手示例导图',
        group: '快捷操作',
        subtitle: '在示例导图上按导览与清单完成 5 项核心编辑练习',
        keywords: 'tutorial walkthrough tour spotlight checklist 示例 教学 导览 清单',
        icon: AetherIcons.lightbulb,
        onPressed: () =>
            unawaited(_startInteractiveTutorial(startWithTour: true)),
      ),
      AetherCommandItem(
        '重置上手示例导图',
        group: '快捷操作',
        subtitle: '将示例项目恢复到初始状态并重新开始练习',
        keywords: 'reset tutorial practice 重置 示例 导图 重新 练习',
        icon: AetherIcons.restartAlt,
        onPressed: () => unawaited(
          _startInteractiveTutorial(
            resetProject: true,
            startWithTour: false,
            resetProgress: true,
          ),
        ),
      ),
      AetherCommandItem(
        '显示 / 隐藏上手清单',
        group: '快捷操作',
        subtitle: '切换画布右下角的上手任务清单',
        keywords: 'checklist onboarding progress 清单 进度 新手',
        icon: AetherIcons.taskAlt,
        onPressed: () => _onboardingController.setChecklistVisible(
          !_onboardingController.checklistVisible,
        ),
      ),
      AetherCommandItem(
        '新手引导与本地 Harness 接入',
        group: '快捷操作',
        subtitle: '30 秒上手画布操作、AI 预设配置与一键复制本地 Agent 自接入提示词',
        keywords: 'onboarding guide tutorial harness mcp prompt 新手 引导 教程 接入 提示词',
        icon: AetherIcons.help,
        onPressed: _openOnboarding,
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
        icon: AetherIcons.monitorHeart,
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
        icon: AetherIcons.selectAll,
        shortcut: 'Ctrl+A',
        onPressed: ctrl.selectAllVisibleNodes,
      ),
      AetherCommandItem(
        '从模板插入节点...',
        group: '节点内容',
        subtitle: '选择单节点形态（清单 / 代码 / 书签 / 指标 / 标注）或常用子树结构模板',
        keywords: 'template insert checklist code link metric callout 模板 插入 清单 代码 书签 指标 决策',
        icon: AetherIcons.dashboardCustomize,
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
        icon: AetherIcons.image,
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
        '打开项目主页',
        group: '快捷操作',
        subtitle: '浏览全部项目预览卡片、星标收藏、导入文件与回收站',
        keywords: 'home workspace projects hub 主页 项目 管理 全部 回收站 收藏',
        icon: AetherIcons.home,
        shortcut: 'Ctrl+H',
        onPressed: () => _setHomePageVisible(true),
      ),
      AetherCommandItem(
        '新建项目',
        group: '快捷操作',
        keywords: 'new project 新建 项目',
        icon: AetherIcons.createNewFolder,
        onPressed: _promptCreateProject,
      ),
    ]);
    _cachedCommandModel = model;
    return model;
  }

  void _openInspectorFor(String nodeId, {required int tabIndex}) {
    widget.controller.selectNode(nodeId);
    final mobile = _isMobileDrawerViewport;
    setState(() {
      _showInspector = true;
      _inspectorTabIndex = tabIndex;
      if (mobile) {
        _showLeftSidebar = false;
        _showFloatingTodoSidebar = false;
        _showFindBar = false;
      }
    });
    if (mobile) {
      widget.controller.clearSearchHighlights();
      _syncMobileInspectorDetentForTab(tabIndex);
    }
    _syncMinimapState();
    _scheduleHitRegionsReport();
  }

  void _openInspectorAndFocusNote(String nodeId) {
    if (widget.controller.selectedNodeId != nodeId) {
      widget.controller.selectNode(nodeId);
    }
    final mobile = _isMobileDrawerViewport;
    setState(() {
      _showInspector = true;
      _inspectorTabIndex = 2;
      _focusNoteRequestToken++;
      if (mobile) {
        _showLeftSidebar = false;
        _showFloatingTodoSidebar = false;
        _showFindBar = false;
      }
    });
    if (mobile) {
      widget.controller.clearSearchHighlights();
      _syncMobileInspectorDetentForTab(2);
    }
    _syncMinimapState();
    _scheduleHitRegionsReport();
  }

  void _toggleImmersiveMode({bool? forceValue}) {
    final next = forceValue ?? !_immersiveMode;
    if (_immersiveMode == next) return;
    setState(() => _immersiveMode = next);
    _scheduleHitRegionsReport();
  }

  void _centerOnRootNode() {
    final project = widget.controller.activeProject;
    if (project == null) return;
    widget.controller.selectNode(project.rootNodeId);
    _viewportController.centerOnNode(project.rootNodeId);
  }

  Future<void> _handleCheckForUpdate() async {
    final webUpdater = WebUpdateService.instance;
    if (webUpdater.isSupported) {
      final found = await webUpdater.checkForUpdate(forceCheckDev: true);
      if (!mounted) return;
      final toast = AetherToastManager.of(context);
      if (found && webUpdater.availableUpdate != null) {
        toast.show(
          '发现新版本 ${webUpdater.availableUpdate!.displayLabel}，可点击右上角「有新版本」平滑更新',
          tone: AetherFeedbackTone.info,
        );
      } else if (webUpdater.lastError != null) {
        toast.show(webUpdater.lastError!, tone: AetherFeedbackTone.warning);
      } else {
        toast.show(
          '当前已是最新版本（${AppVersionInfo.current.displayLabel}）',
          tone: AetherFeedbackTone.success,
        );
      }
      return;
    }

    final nativeUpdater = AppReleaseUpdateService.instance;
    if (!nativeUpdater.isSupported) {
      AetherToastManager.of(context).show(
        '当前版本 ${AppVersionInfo.current.displayLabel}',
        tone: AetherFeedbackTone.info,
      );
      return;
    }

    final found = await nativeUpdater.checkForUpdate(silent: false);
    if (!mounted) return;
    final toast = AetherToastManager.of(context);
    if (found && nativeUpdater.availableRelease != null) {
      await _showNativeUpdateDialog();
    } else if (nativeUpdater.lastError != null) {
      toast.show(nativeUpdater.lastError!, tone: AetherFeedbackTone.warning);
    } else {
      toast.show(
        nativeUpdater.statusMessage ??
            '当前已是最新版本（${AppVersionInfo.current.displayLabel}）',
        tone: AetherFeedbackTone.success,
      );
    }
  }

  Future<void> _handleApplyWebUpdate() async {
    if (WebUpdateService.instance.availableUpdate != null) {
      await WebUpdateService.instance.applyUpdate(
        beforeReload: widget.controller.flushSave,
      );
      return;
    }
    if (AppReleaseUpdateService.instance.availableRelease != null) {
      await _showNativeUpdateDialog();
    }
  }

  Future<void> _showNativeUpdateDialog() async {
    await showAppReleaseUpdateDialog(
      context,
      updater: AppReleaseUpdateService.instance,
      beforeInstall: widget.controller.flushSave,
    );
  }

  Future<void> _signOutCloudSync() async {
    widget.controller.signOutGitHubSync();
    if (!mounted) return;
    AetherToastManager.of(context).show(
      '已退出 GitHub 云端同步账号',
      tone: AetherFeedbackTone.info,
    );
  }

  ({
    bool isPhoneMode,
    bool isOverlayDrawerMode,
    double leftOffset,
    double rightOffset,
    double topRightInset,
    double availTopW,
    double availBottomW,
    bool isTopCentered,
    bool isTopLeftCompact,
    bool isTopLeftUltraCompact,
    bool isTopLeftHideHome,
    bool isTopCenterCompact,
    bool isTopCenterUltraCompact,
    bool isTopRightCompact,
    bool isTopRightUltraCompact,
    bool isBottomStacked,
    bool isBottomCompactRight,
  }) _computeSidebarInsets({
    required BoxConstraints box,
    required EdgeInsets safePad,
    required bool hasWindow,
    required bool isTouch,
  }) {
    final isPhoneMode = box.maxWidth < 600.0 && box.maxHeight >= 160.0;
    final isOverlayDrawerMode = box.maxWidth < 680.0;
    final rt = isOverlayDrawerMode
        ? 0.0
        : _rightPanelController.value.clamp(0.0, 1.0);
    final lt = isOverlayDrawerMode
        ? 0.0
        : _leftPanelController.value.clamp(0.0, 1.0);
    final rightOffset = _rightPanelController.width * rt;
    final leftOffset = _leftPanelController.width * lt;
    final minTopRight = hasWindow ? 148.0 : (safePad.right + 16.0);
    final candidateTopRight = rightOffset + safePad.right + 16.0;
    final topRightInset =
        candidateTopRight > minTopRight ? candidateTopRight : minTopRight;
    final availTopW =
        (box.maxWidth - (leftOffset + safePad.left + 16.0) - topRightInset)
            .clamp(0.0, double.infinity);
    final availBottomW = (box.maxWidth -
            (leftOffset + safePad.left + 16.0) -
            (rightOffset + safePad.right + 16.0))
        .clamp(0.0, double.infinity);
    return (
      isPhoneMode: isPhoneMode,
      isOverlayDrawerMode: isOverlayDrawerMode,
      leftOffset: leftOffset,
      rightOffset: rightOffset,
      topRightInset: topRightInset,
      availTopW: availTopW,
      availBottomW: availBottomW,
      isTopCentered: availTopW >= (isTouch ? 1320.0 : 1120.0),
      isTopLeftCompact: availTopW < (isTouch ? 1100.0 : 940.0),
      isTopLeftUltraCompact: availTopW < (isTouch ? 850.0 : 700.0),
      isTopLeftHideHome: isTouch && availTopW < 515.0,
      isTopCenterCompact: availTopW < (isTouch ? 710.0 : 580.0),
      isTopCenterUltraCompact: isTouch && availTopW < 555.0,
      isTopRightCompact: availTopW < (isTouch ? 960.0 : 795.0),
      isTopRightUltraCompact: availTopW < (isTouch ? 615.0 : 515.0),
      isBottomStacked: availBottomW < (isTouch ? 540.0 : 450.0),
      isBottomCompactRight: availBottomW < (isTouch ? 760.0 : 640.0),
    );
  }

  Future<void> _showAboutExMindDialog() async {
    if (_hasModalAbove) return;
    final info = AppVersionInfo.current;
    final webUpdater = WebUpdateService.instance;
    final nativeUpdater = AppReleaseUpdateService.instance;
    final combined = Listenable.merge(<Listenable>[webUpdater, nativeUpdater]);
    await showAetherDialog<void>(
      context: context,
      width: 420,
      adaptToBottomSheet: true,
      header: const Row(
        children: [
          ExMindBrandMark(size: 22),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              '关于 ExMind',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      builder: (dialogCtx) => ListenableBuilder(
        listenable: combined,
        builder: (_, _) {
          final colors = AetherTheme.colorsOf(dialogCtx);
          final webAvailable = webUpdater.availableUpdate;
          final nativeAvailable = nativeUpdater.availableRelease;
          final hasAnyUpdate = webAvailable != null || nativeAvailable != null;
          final anySupported =
              webUpdater.isSupported || nativeUpdater.isSupported;
          final anyChecking = webUpdater.isChecking || nativeUpdater.isChecking;
          final anyBusy = webUpdater.isApplying ||
              nativeUpdater.isDownloading ||
              nativeUpdater.isInstalling;
          final platformText = kIsWeb
              ? '网页版 (Web)'
              : nativeUpdater.platformLabel;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Text(
                '个人 AI 协作思维导图与项目管理工作台。',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.45,
                  color: colors.onSurface,
                ),
              ),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: colors.scheme.outlineVariant.withValues(alpha: 0.45),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    Text(
                      '当前版本：${info.displayLabel}',
                      key: const ValueKey('about_version_text'),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: colors.onSurface,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      '运行平台：$platformText',
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    if (!kIsWeb)
                      Text(
                        '更新通道：${nativeUpdater.updateChannel.label}',
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    if (info.builtAt.isNotEmpty)
                      Text(
                        '构建时间：${info.builtAt}',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    if (webAvailable != null)
                      Text(
                        '可更新版本：${webAvailable.displayLabel}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colors.primary,
                        ),
                      )
                    else if (nativeAvailable != null)
                      Text(
                        '${nativeAvailable.isPrerelease ? '可更新测试版' : '可更新版本'}：${nativeAvailable.displayLabel}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: nativeAvailable.isPrerelease
                              ? colors.warning
                              : colors.primary,
                        ),
                      ),
                  ],
                ),
              ),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (nativeAvailable != null &&
                      nativeAvailable.notes.isNotEmpty)
                    AetherButton(
                      label: '查看更新日志',
                      variant: AetherButtonVariant.text,
                      tone: AetherTone.neutral,
                      size: AetherControlSize.small,
                      onPressed: () {
                        Navigator.of(dialogCtx).pop();
                        unawaited(_showNativeUpdateDialog());
                      },
                    ),
                  if (hasAnyUpdate)
                    AetherButton(
                      label: anyBusy ? '更新中...' : '立即更新',
                      leadingIcon: AetherIcons.refresh,
                      variant: AetherButtonVariant.filled,
                      size: AetherControlSize.small,
                      onPressed: anyBusy
                          ? null
                          : () {
                              Navigator.of(dialogCtx).pop();
                              unawaited(_handleApplyWebUpdate());
                            },
                    )
                  else if (anySupported)
                    AetherButton(
                      label: anyChecking ? '检查中...' : '检查更新',
                      variant: AetherButtonVariant.outlined,
                      tone: AetherTone.neutral,
                      size: AetherControlSize.small,
                      onPressed: anyChecking
                          ? null
                          : () => unawaited(_handleCheckForUpdate()),
                    ),
                  AetherButton(
                    label: '关闭',
                    variant: AetherButtonVariant.tonal,
                    tone: AetherTone.neutral,
                    size: AetherControlSize.small,
                    onPressed: () => Navigator.of(dialogCtx).pop(),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _promptCreateProject({bool exitHomeOnCreate = false}) async {
    if (_hasModalAbove) return;
    final name = await showExMindPromptDialog(
      context: context,
      title: '新建项目',
      hintText: '项目名称（例如：个人知识库规划）',
      confirmLabel: '创建',
    );
    if (name != null && name.trim().isNotEmpty && mounted) {
      await widget.controller.createProject(name);
      if (exitHomeOnCreate && mounted && _showHomePage) {
        _setHomePageVisible(false);
      }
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
            _lastReportedProjectName != project?.name) {
          _lastReportedProjectName = project?.name;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _scheduleHitRegionsReport();
          });
        }

        if (!ctrl.isLoading) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            notifyWebFirstFrameReady();
            _maybeLoadInitialSharedUrl();
            if (!ctrl.isViewingSharedProject) {
              _maybeAutoStartFirstRunOnboarding();
            }
          });
        }

        final runningHarnessCount = project == null
            ? 0
            : project.nodes.values
                .where((n) => n.harness?.status == 'running')
                .length;

        final topPillsInteractive =
            !_renderedHomePage &&
            _renderedCenterOverlay == null &&
            !_immersiveMode;
        final mainMenuCallbacks = WorkbenchMainMenuCallbacks(
          immersiveMode: _immersiveMode,
          showLeftSidebar: _showLeftSidebar,
          showTodoSidebar: _showFloatingTodoSidebar,
          showInspector: _showInspector,
          showMinimap: _showMinimap,
          isDrilledDown: ctrl.isDrilledDown,
          onAddSheet: _handleAddSheet,
          onSplitBranchToNewSheet: () {
            final id = ctrl.selectedNodeId;
            if (id == null) return;
            final newSheetId = ctrl.splitBranchToNewSheet(id);
            if (newSheetId != null) {
              AetherToastManager.of(context).show(
                '已将当前分支拆分为独立子图（Ctrl+Z 可撤销）',
                tone: AetherFeedbackTone.success,
              );
              _maybePromptDeferredFeature(DeferredFeatureKind.multiSheetTabs);
            }
          },
          onCut: () => unawaited(_handleCutNodes()),
          onCopy: () => unawaited(_handleCopyNodes()),
          onPaste: () => unawaited(_handlePasteNodes()),
          onDuplicateSelected: () {
            final cloned = ctrl.duplicateSelectedNodes();
            if (cloned.isNotEmpty) {
              AetherToastManager.of(context).show(
                cloned.length > 1
                    ? '已克隆 ${cloned.length} 个节点副本'
                    : '已克隆当前节点副本',
                tone: AetherFeedbackTone.success,
              );
            }
          },
          onRemoveKeepingChildren: () {
            final id = ctrl.selectedNodeId;
            if (id != null && ctrl.removeNodeKeepingChildren(id)) {
              AetherToastManager.of(context).show(
                '已移除当前节点并保留子分支（Ctrl+Z 可撤销）',
                tone: AetherFeedbackTone.info,
              );
            }
          },
          onDeleteSelected: ctrl.deleteSelectedNodes,
          onCopyStyle: () {
            final id = ctrl.selectedNodeId;
            if (id != null && ctrl.copyNodeStyle(id)) {
              AetherToastManager.of(context).show(
                '已复制节点样式，选中其他节点按 Ctrl+Alt+V 粘贴',
                tone: AetherFeedbackTone.info,
              );
            }
          },
          onPasteStyle: () {
            final pasted = ctrl.pasteNodeStyleToNodes(ctrl.selectedNodeIds);
            if (pasted > 0) {
              AetherToastManager.of(context).show(
                pasted > 1 ? '已将样式粘贴到 $pasted 个节点' : '已粘贴节点样式',
                tone: AetherFeedbackTone.success,
              );
            }
          },
          onResetStyle: () {
            final id = ctrl.selectedNodeId;
            if (id != null) ctrl.resetNodeStyle(id);
          },
          onCenterRoot: _centerOnRootNode,
          onSelectAll: ctrl.selectAllVisibleNodes,
          onExpandAll: ctrl.expandAllNodes,
          onCollapseToLevelOne: () {
            ctrl.collapseToLevelOne();
            AetherToastManager.of(context).show(
              '已收起全部二级分支',
              tone: AetherFeedbackTone.info,
            );
          },
          onAlignSelected: (alignment) {
            if (ctrl.alignSelectedNodes(alignment)) {
              AetherToastManager.of(context).show(
                '已对齐所选节点（Ctrl+Z 可撤销）',
                tone: AetherFeedbackTone.success,
              );
            }
          },
          onOpenFind: () => _setFindBarVisible(true),
          onInsertChild: () {
            final id = ctrl.selectedNodeId;
            if (id != null) ctrl.addChildNode(id);
          },
          onInsertSiblingBelow: () {
            final id = ctrl.selectedNodeId;
            if (id != null) ctrl.addSiblingNode(id);
          },
          onInsertSiblingAbove: () {
            final id = ctrl.selectedNodeId;
            if (id != null) ctrl.addSiblingNode(id, insertBefore: true);
          },
          onInsertParent: () {
            final id = ctrl.selectedNodeId;
            if (id != null) ctrl.insertParentNode(id);
          },
          onInsertFloating: () => ctrl.addFloatingNodeAt(
            _viewportController.viewportCenterRelativeToRoot(),
          ),
          onInsertImage: () => unawaited(
            _handleInsertImageNode(
              targetParentId: ctrl.selectedNodeId,
              floatingRelativeToRoot: ctrl.selectedNodeId == null
                  ? _viewportController.viewportCenterRelativeToRoot()
                  : null,
            ),
          ),
          onInsertFile: () => unawaited(
            _handleInsertFileNode(
              targetParentId: ctrl.selectedNodeId,
              floatingRelativeToRoot: ctrl.selectedNodeId == null
                  ? _viewportController.viewportCenterRelativeToRoot()
                  : null,
            ),
          ),
          onInsertFromTemplate: () => unawaited(
            _handleInsertFromTemplate(
              targetParentId: ctrl.selectedNodeId,
              floatingRelativeToRoot: ctrl.selectedNodeId == null
                  ? _viewportController.viewportCenterRelativeToRoot()
                  : null,
            ),
          ),
          onAddRelationship: () {
            final id = ctrl.selectedNodeId;
            if (id != null && _viewportController.startAddRelationship(id)) {
              _maybePromptDeferredFeature(
                DeferredFeatureKind.relationshipAndAnnotations,
              );
            }
          },
          onAddBoundary: () {
            if (ctrl.selectedCount > 0 &&
                ctrl.addBoundaryForNodes(ctrl.selectedNodeIds) != null) {
              _maybePromptDeferredFeature(
                DeferredFeatureKind.relationshipAndAnnotations,
              );
            }
          },
          onAddSummary: () {
            if (ctrl.selectedCount > 0 &&
                ctrl.addSummaryForNodes(ctrl.selectedNodeIds) != null) {
              _maybePromptDeferredFeature(
                DeferredFeatureKind.relationshipAndAnnotations,
              );
            }
          },
          onZoomIn: _viewportController.zoomIn,
          onZoomOut: _viewportController.zoomOut,
          onResetZoom: _viewportController.resetZoom,
          onFitToScreen: _viewportController.fitToScreen,
          onToggleImmersiveMode: _toggleImmersiveMode,
          onToggleFocusBranchMode: ctrl.toggleFocusBranchMode,
          onToggleDrillDown: () {
            if (ctrl.isDrilledDown) {
              ctrl.exitDrillDown();
            } else if (ctrl.selectedNodeId != null) {
              ctrl.enterDrillDown(ctrl.selectedNodeId!);
            }
          },
          onToggleTodoSidebar: () =>
              _setFloatingTodoVisible(!_showFloatingTodoSidebar),
          onToggleInspector: () => _setInspectorVisible(!_showInspector),
          onToggleMinimap: _toggleMinimap,
          onOpenSettings: _openSettings,
          onSignOutCloudSync: () => unawaited(_signOutCloudSync()),
          onCheckForUpdate: () => unawaited(_handleCheckForUpdate()),
          onOpenShortcuts: _openShortcutsCheatsheet,
          onOpenAbout: () => unawaited(_showAboutExMindDialog()),
          onOpenHome: () => _setHomePageVisible(true),
          onOpenOnboarding: _openOnboarding,
          onStartTutorialProject: () =>
              unawaited(_startInteractiveTutorial(startWithTour: true)),
          onShareProject: () => unawaited(_openShareCurrentProject()),
          onOpenSharedLink: () => unawaited(_openSharedLinkFromDialog()),
          onOpenShareLinksManager: () => _openShareLinksManager(),
        );
        Widget buildLeftPill({
          bool compact = false,
          bool ultraCompact = false,
          bool hideHomeInUltraCompact = false,
        }) {
          return AetherWindowInteractive(
            enabled: topPillsInteractive,
            child: RepaintBoundary(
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
                onOpenHome: () => _setHomePageVisible(true),
                onShareProject: () => unawaited(_openShareCurrentProject()),
                onOpenSharedLink: () => unawaited(_openSharedLinkFromDialog()),
                onOpenShareLinksManager: () => _openShareLinksManager(),
                homeButtonKey: _anchorTopLeftHomeKey,
                mainMenu: mainMenuCallbacks,
                compact: compact,
                ultraCompact: ultraCompact,
                hideHomeInUltraCompact: hideHomeInUltraCompact,
              ),
            ),
          );
        }

        Widget buildCenterPill({
          bool compact = false,
          bool ultraCompact = false,
        }) {
          return AetherWindowInteractive(
            enabled: topPillsInteractive,
            child: KeyedSubtree(
              key: _anchorTopCenterToolbarKey,
              child: RepaintBoundary(
                child: WorkbenchCenterToolbarPill(
                  controller: ctrl,
                  addChildButtonKey: _anchorTopCenterAddChildKey,
                  compact: compact,
                  ultraCompact: ultraCompact,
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
            ),
          );
        }

        Widget buildRightPill({
          bool compact = false,
          bool ultraCompact = false,
        }) {
          return AetherWindowInteractive(
            enabled: topPillsInteractive,
            child: RepaintBoundary(
              child: WorkbenchRightHeaderPill(
                controller: ctrl,
                showInspector: _showInspector,
                onToggleInspector: () => _setInspectorVisible(!_showInspector),
                onOpenDeliverablesHub: _openDeliverablesHub,
                onOpenSettings: _openSettings,
                onApplyWebUpdate: () => unawaited(_handleApplyWebUpdate()),
                compact: compact,
                ultraCompact: ultraCompact,
                deliverablesButtonKey: _anchorTopRightDeliverablesKey,
                themeButtonKey: _anchorTopRightThemeKey,
                inspectorButtonKey: _anchorTopRightInspectorKey,
              ),
            ),
          );
        }

        final bottomLeftPill = KeyedSubtree(
          key: _anchorBottomLeftLayoutKey,
          child: RepaintBoundary(
            child: AetherFloatingBar(
              pill: false,
              elevation: 1,
              spacing: 2,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              children: [
                _inkButton(),
                WorkbenchToolbarIconButton(
                  key: const ValueKey('layout_auto_btn'),
                  iconWidget: const ExMindGlyphIcon(ExMindGlyph.layoutAuto),
                  semanticLabel: '自动排版',
                  tooltip: '自动排版：节点按树形结构整齐排布，自动避让已固定的自由节点',
                  selected: ctrl.layoutMode == LayoutMode.auto,
                  onPressed: () => ctrl.setLayoutMode(LayoutMode.auto),
                ),
                WorkbenchToolbarIconButton(
                  key: const ValueKey('layout_free_btn'),
                  iconWidget: const ExMindGlyphIcon(ExMindGlyph.layoutFree),
                  semanticLabel: '自由拖动',
                  tooltip: '自由拖动：按住卡片可拖到任意位置固定（切回自动排版也不弹回）',
                  selected: ctrl.layoutMode == LayoutMode.free,
                  onPressed: () {
                    ctrl.setLayoutMode(LayoutMode.free);
                    _maybePromptDeferredFeature(
                      DeferredFeatureKind.freeLayoutMode,
                    );
                  },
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
          ),
        );

        Widget buildBottomRightPill({bool compact = false}) {
          return KeyedSubtree(
            key: _anchorBottomRightZoomKey,
            child: RepaintBoundary(
              child: WorkbenchBottomStatusPill(
                totalCount: totalCount,
                selectedIndex: selectedIndex,
                selectedCount: ctrl.selectedCount,
                viewportController: _viewportController,
                showMinimap: _showMinimap,
                onToggleMinimap: _toggleMinimap,
                compact: compact,
              ),
            ),
          );
        }

        final safePad = MediaQuery.paddingOf(context);
        final viewInsets = MediaQuery.viewInsetsOf(context);
        final keyboardOpen = viewInsets.bottom > 80.0;
        if (keyboardOpen && !_wasKeyboardOpen && _isMobilePhoneViewport) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            if (_showInspector &&
                _inspectorSheetController.isAttached &&
                _inspectorSheetController.currentDetent !=
                    AetherSheetDetent.full) {
              _inspectorSheetController.animateTo(AetherSheetDetent.full);
            } else if (_showLeftSidebar &&
                _leftSheetController.isAttached &&
                _leftSheetController.currentDetent != AetherSheetDetent.full) {
              _leftSheetController.animateTo(AetherSheetDetent.full);
            } else if (_showFloatingTodoSidebar &&
                _todoSheetController.isAttached &&
                _todoSheetController.currentDetent != AetherSheetDetent.full) {
              _todoSheetController.animateTo(AetherSheetDetent.full);
            }
          });
        }
        _wasKeyboardOpen = keyboardOpen;

        Widget buildLeftSidebarContent({required bool isMobileSheet}) =>
            SafeArea(
              top: !isMobileSheet && window == null,
              bottom: !isMobileSheet && window == null,
              left: window == null,
              right: isMobileSheet && window == null,
              child: Column(
                children: [
                  if (!isMobileSheet && window != null)
                    SizedBox(
                      height: 40,
                      child: WorkbenchWindowDragStrip(window: window),
                    ),
                  Expanded(
                    child: LeftGlobalSidebar(
                      controller: ctrl,
                      tabIndex: _leftTabIndex,
                      isMobileSheet: isMobileSheet,
                      onSelectSheet: isMobileSheet ? _handleSelectSheet : null,
                      onAddSheet: isMobileSheet ? _handleAddSheet : null,
                      onRenameSheet: isMobileSheet
                          ? (sheet) => unawaited(_promptRenameSheet(sheet))
                          : null,
                      onDeleteSheet: isMobileSheet ? _handleDeleteSheet : null,
                      onTabChanged: (index) {
                        setState(() => _leftTabIndex = index);
                        if (index == 1) {
                          _maybePromptDeferredFeature(
                            DeferredFeatureKind.localMcpHarness,
                          );
                        }
                      },
                      onClose: () => _setLeftSidebarVisible(false),
                      onFocusNode: _focusAndRevealNode,
                      onStartEditNode: (nodeId) {
                        if (isMobileSheet) _setLeftSidebarVisible(false);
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
            );

        Widget buildRightPanelContent({required bool isMobileSheet}) =>
            SafeArea(
              top: !isMobileSheet && window == null,
              bottom: !isMobileSheet && window == null,
              left: isMobileSheet && window == null,
              right: window == null,
              child: Column(
                children: [
                  if (!isMobileSheet && window != null)
                    SizedBox(
                      height: 40,
                      child: WorkbenchWindowDragStrip(window: window),
                    ),
                  Expanded(
                    child: isMobileSheet
                        ? ListenableBuilder(
                            listenable: _inspectorSheetController,
                            builder: (_, _) {
                              final isFull =
                                  _inspectorSheetController.currentDetent ==
                                      AetherSheetDetent.full;
                              return NodeInspector(
                                controller: ctrl,
                                tabIndex: _inspectorTabIndex,
                                focusNoteRequestToken: _focusNoteRequestToken,
                                isMobileSheet: true,
                                isSheetFull: isFull,
                                onToggleSheetDetent: () {
                                  if (_inspectorSheetController.isAttached) {
                                    _inspectorSheetController.animateTo(
                                      isFull
                                          ? AetherSheetDetent.half
                                          : AetherSheetDetent.full,
                                    );
                                  }
                                },
                                onTabChanged: (index) {
                                  setState(() => _inspectorTabIndex = index);
                                  _syncMobileInspectorDetentForTab(index);
                                },
                                onClose: () => _setInspectorVisible(false),
                                onOpenAiSettings: () =>
                                    _openSettings(focusAiSection: true),
                                onOpenMcpSettings: () =>
                                    _openSettings(focusMcpSection: true),
                                onFocusNode: _focusAndRevealNode,
                              );
                            },
                          )
                        : NodeInspector(
                            controller: ctrl,
                            tabIndex: _inspectorTabIndex,
                            focusNoteRequestToken: _focusNoteRequestToken,
                            onTabChanged: (index) {
                              setState(() => _inspectorTabIndex = index);
                              _syncMobileInspectorDetentForTab(index);
                            },
                            onClose: () => _setInspectorVisible(false),
                            onOpenAiSettings: () =>
                                _openSettings(focusAiSection: true),
                            onOpenMcpSettings: () =>
                                _openSettings(focusMcpSection: true),
                            onFocusNode: _focusAndRevealNode,
                          ),
                  ),
                ],
              ),
            );

        final isTouchDensity =
            AetherTheme.metricsOf(context).density == AetherDensity.touch;
        final rootSize = MediaQuery.sizeOf(context);
        final rootIsPhone =
            rootSize.width < 600.0 && rootSize.height >= 160.0;
        final canPopNow = _activeCenterOverlay == null &&
            !ctrl.isViewingSharedProject &&
            !_showHomePage &&
            !_showFindBar &&
            !_showInspector &&
            !_showLeftSidebar &&
            !_showFloatingTodoSidebar &&
            !ctrl.isDrilledDown &&
            _onboardingController.activeMode != OnboardingMode.productTour &&
            _onboardingController.activeMode != OnboardingMode.featureSpotlight;

        return PopScope(
          canPop: canPopNow,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (_onboardingController.activeMode ==
                OnboardingMode.featureSpotlight) {
              _onboardingController.dismissSpotlight();
            } else if (_onboardingController.activeMode ==
                OnboardingMode.productTour) {
              _onboardingController.skipProductTour(enterWalkthrough: false);
            } else if (_activeCenterOverlay != null) {
              _closeCenterOverlay();
            } else if (_showHomePage) {
              _setHomePageVisible(false);
            } else if (_showFindBar) {
              _setFindBarVisible(false);
            } else if (_showInspector) {
              _setInspectorVisible(false);
            } else if (_showLeftSidebar) {
              _setLeftSidebarVisible(false);
            } else if (_showFloatingTodoSidebar) {
              _setFloatingTodoVisible(false);
            } else if (ctrl.isDrilledDown) {
              ctrl.exitDrillDown();
            } else if (ctrl.isViewingSharedProject) {
              _handleExitSharedPreview();
            }
          },
          child: AetherCommandPalette(
            controller: _paletteController,
            model: _buildCommandModel(ctrl),
            enableShortcut: true,
            child: Focus(
              focusNode: _shortcutFocusNode,
              autofocus: true,
              child: Scaffold(
                body: AetherWindowHitScope(
                  enabled: window != null && !ctrl.isLoading,
                  titleBarHeight:
                      (!rootIsPhone && isTouchDensity) ? 58.0 : 48.0,
                  repaints: _hitRegionNotifier,
                  onHitRegionsChanged: (titleBarHeight, maxRect, rects, dpr) {
                    if (window == null) return;
                    unawaited(
                      window.setHitRegions(
                        AetherWindowHitGeometry(
                          titleBarHeight: titleBarHeight,
                          maximizeButtonRect: maxRect,
                          interactiveRects: rects,
                          dpr: dpr,
                        ),
                      ),
                    );
                  },
                  child: ctrl.isLoading
                      ? const Center(child: AetherBusyIndicator(size: 28))
                      : LayoutBuilder(
                          builder: (context, rootBox) {
                            final rootW = rootBox.maxWidth;
                            _lastWorkbenchWidth = rootW;
                            final isMobilePhoneScreen =
                                rootW < 600.0 && rootBox.maxHeight >= 160.0;
                            final isMobileDrawerScreen =
                                rootW < 680.0 && !isMobilePhoneScreen;
                            final mobileDrawerMaxW =
                                (rootW * 0.86).clamp(240.0, 340.0).toDouble();
                            final leftPanelWidth = isMobileDrawerScreen
                                ? math.min(
                                    _defaultLeftSidebarWidth,
                                    mobileDrawerMaxW,
                                  )
                                : _defaultLeftSidebarWidth;
                            final rightPanelWidth = isMobileDrawerScreen
                                ? math.min(
                                    _defaultInspectorWidth,
                                    mobileDrawerMaxW,
                                  )
                                : _defaultInspectorWidth;
                            final isTouch =
                                AetherTheme.metricsOf(context).density ==
                                    AetherDensity.touch;
                            final undoneTodoCount = project == null
                                ? 0
                                : project.nodes.values.fold<int>(0, (sum, n) {
                                    var count = sum;
                                    if (n.isTask && !n.isDone) count++;
                                    if (n.kind == NodeKind.checklist) {
                                      final items = n.payload?.checklistItems ??
                                          const <NodeChecklistItem>[];
                                      count += items
                                          .where((item) => !item.isDone)
                                          .length;
                                    }
                                    return count;
                                  });
                            final hasMobileBottomSheetOpen =
                                isMobilePhoneScreen &&
                                    (_showInspector ||
                                        _showLeftSidebar ||
                                        _showFloatingTodoSidebar);
                            final hoistedCanvas = Builder(
                              builder: (ctx) {
                                final isDark =
                                    Theme.of(ctx).brightness == Brightness.dark;
                                final cs = project?.canvasStyle;
                                final schemePalette = cs == null
                                    ? null
                                    : NodePalette.schemeById(cs.colorSchemeId);
                                final backdropBg = (cs == null
                                        ? null
                                        : NodePalette.parseHex(
                                            cs.backgroundColorHex,
                                          )) ??
                                    (schemePalette == null
                                        ? colors.surface
                                        : (isDark
                                            ? schemePalette.canvasBgDark
                                            : schemePalette.canvasBgLight));

                                return AnimatedBuilder(
                                  animation: _sheetTransitionAnim,
                                  child: _stableCanvas,
                                  builder: (context, canvasChild) {
                                    final active =
                                        _sheetTransitionAnim.isAnimating;
                                    final t = active
                                        ? _sheetTransitionAnim.value
                                            .clamp(0.0, 1.0)
                                        : 1.0;
                                    final slideT =
                                        Curves.easeOutCubic.transform(t);
                                    const travel = 54.0;
                                    final dir = _sheetTransitionDirection;

                                    // 单层轻量化横向动感高斯模糊：仅前 ~135ms 生效，后段彻底关闭滤镜锐利着陆
                                    final blurPhase = active
                                        ? (1.0 - (t / 0.62)).clamp(0.0, 1.0)
                                        : 0.0;
                                    final blurCurve = blurPhase * blurPhase;
                                    final inSigmaX = 4.5 * blurCurve;
                                    final inSigmaY = 1.4 * blurCurve;
                                    final inOpacity =
                                        active ? (0.24 + 0.76 * slideT) : 1.0;

                                    return ClipRect(
                                      child: ColoredBox(
                                        color: backdropBg,
                                        child: Transform.translate(
                                          offset: active
                                              ? Offset(
                                                  dir * travel * (1.0 - slideT),
                                                  0,
                                                )
                                              : Offset.zero,
                                          child: Opacity(
                                            opacity: inOpacity,
                                            child: ImageFiltered(
                                              enabled: inSigmaX > 0.15,
                                              imageFilter: ui.ImageFilter.blur(
                                                sigmaX: inSigmaX,
                                                sigmaY: inSigmaY,
                                                tileMode: ui.TileMode.clamp,
                                              ),
                                              child: canvasChild!,
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                );
                              },
                            );
                            return Stack(
                          children: [
                            // 1–5. 随左右侧栏平移让位的无限画布与全部浮岛（手机端 < 600dp 采用极简单行顶栏 + 底部上下文拇指栏 + 非模态持久化底部面板）
                            Positioned.fill(
                              child: LayoutBuilder(
                                builder: (context, viewportBox) =>
                                    ListenableBuilder(
                                  listenable: _sidebarsListenable,
                                  child: hoistedCanvas,
                                  builder: (context, canvasChild) {
                                    final insets = _computeSidebarInsets(
                                      box: viewportBox,
                                      safePad: safePad,
                                      hasWindow: window != null,
                                      isTouch: isTouch,
                                    );
                                    final isPhoneMode = insets.isPhoneMode;
                                    final isOverlayDrawerMode =
                                        insets.isOverlayDrawerMode;
                                    final rightOffset = insets.rightOffset;
                                    final leftOffset = insets.leftOffset;
                                    final topSafe = safePad.top;
                                    final bottomSafe = safePad.bottom;
                                    final leftSafe = safePad.left;
                                    final rightSafe = safePad.right;
                                    final topRightInset = insets.topRightInset;
                                    final availBottomW = insets.availBottomW;
                                    final isTopCentered = insets.isTopCentered;
                                    final isTopLeftCompact =
                                        insets.isTopLeftCompact;
                                    final isTopLeftUltraCompact =
                                        insets.isTopLeftUltraCompact;
                                    final isTopLeftHideHome =
                                        insets.isTopLeftHideHome;
                                    final isTopCenterCompact =
                                        insets.isTopCenterCompact;
                                    final isTopCenterUltraCompact =
                                        insets.isTopCenterUltraCompact;
                                    final isTopRightCompact =
                                        insets.isTopRightCompact;
                                    final isTopRightUltraCompact =
                                        insets.isTopRightUltraCompact;
                                    final phoneWindowCaptionH =
                                        (window != null && isPhoneMode)
                                            ? 40.0
                                            : 0.0;
                                    final topOverlaysY = isPhoneMode
                                        ? (topSafe +
                                            phoneWindowCaptionH +
                                            60.0)
                                        : (topSafe + (isTouch ? 66.0 : 56.0));
                                    final isBottomStacked =
                                        insets.isBottomStacked;
                                    final isBottomCompactRight =
                                        insets.isBottomCompactRight;
                                    final bottomReserveForTodo = isPhoneMode
                                        ? (bottomSafe + 74.0)
                                        : bottomSafe +
                                            (isBottomStacked
                                                ? (isTouch ? 128.0 : 108.0)
                                                : (isTouch ? 76.0 : 64.0));
                                    final hideBottomBarsForKeyboard =
                                        keyboardOpen && isOverlayDrawerMode;
                                    final hideCollapsedTodoForKeyboard =
                                        (keyboardOpen &&
                                            isOverlayDrawerMode &&
                                            !_showFloatingTodoSidebar) ||
                                        (isOverlayDrawerMode &&
                                            _showFindBar &&
                                            !_showFloatingTodoSidebar);
                                    final nextClearance = (
                                      top: _immersiveMode
                                          ? (topSafe + 48.0)
                                          : topOverlaysY,
                                      bottom: (_immersiveMode ||
                                              hideBottomBarsForKeyboard)
                                          ? (bottomSafe + 16.0)
                                          : bottomReserveForTodo,
                                      hideFloatingQuickBars: isPhoneMode,
                                    );
                                    if (_canvasClearanceNotifier.value !=
                                        nextClearance) {
                                      WidgetsBinding.instance
                                          .addPostFrameCallback((_) {
                                        if (mounted &&
                                            _canvasClearanceNotifier.value !=
                                                nextClearance) {
                                          _canvasClearanceNotifier.value =
                                              nextClearance;
                                        }
                                      });
                                    }
                                    final floatingOverlayMaxW = (viewportBox
                                                .maxWidth -
                                            leftOffset -
                                            rightOffset -
                                            leftSafe -
                                            rightSafe -
                                            32.0)
                                        .clamp(220.0, 344.0)
                                        .toDouble();

                                  return Stack(
                                  children: [
                                    // 1. 无限画布层：保持固定子树结构（永不触发 GlobalKey 重挂），切画布时执行方向感知左右滑动 + 光学横向高斯模糊
                                    Positioned.fill(
                                      child: KeyedSubtree(
                                        key: _anchorCanvasKey,
                                        child: Transform.translate(
                                          offset: Offset(
                                            (leftOffset - rightOffset) * 0.5,
                                            0,
                                          ),
                                          child: canvasChild!,
                                        ),
                                      ),
                                    ),
                                    Positioned(
                                      bottom: nextClearance.bottom + 10,
                                      left: leftOffset + leftSafe,
                                      right: rightOffset + rightSafe,
                                      child: Center(child: _inkToolbar(ctrl)),
                                    ),
                                    if (project?.nodes[_pipPdfNodeId] case final MindNode pipNode)
                                      _pdfWindow(
                                        pipNode,
                                        viewportBox.biggest,
                                        nextClearance.top,
                                        nextClearance.bottom,
                                      ),
                                    // 2. Windows 顶部透明拖拽/双击最大化带（位于浮岛下方、画布上方；窄窗手机布局下仅占顶部 40px 窗控带）
                                    if (window != null)
                                      Positioned(
                                        top: 0,
                                        left: leftOffset,
                                        right: rightOffset,
                                        height: isPhoneMode
                                            ? 40.0
                                            : (isTouch ? 60.0 : 52.0),
                                        child: WorkbenchWindowDragStrip(
                                          window: window,
                                        ),
                                      ),
                                    // 3. 画布顶部浮栏：手机端（< 600dp）采用极简单行 48dp 顶栏释放画布面积；平板/桌面保留三组浮岛
                                    if (!_immersiveMode && isPhoneMode)
                                      Positioned(
                                        top: topSafe +
                                            (phoneWindowCaptionH > 0
                                                ? phoneWindowCaptionH + 4.0
                                                : 6.0),
                                        left: leftSafe + 10,
                                        right: rightSafe + 10,
                                        child: AetherWindowInteractive(
                                          enabled: topPillsInteractive,
                                          child: MobileWorkbenchTopBar(
                                            controller: ctrl,
                                            mainMenu: mainMenuCallbacks,
                                            onOpenHome: () =>
                                                _setHomePageVisible(true),
                                            onOpenSearch: () =>
                                                _setFindBarVisible(
                                              !_showFindBar,
                                            ),
                                            onOpenSettings: _openSettings,
                                            onCreateProject:
                                                _promptCreateProject,
                                            onImportExport: () => unawaited(
                                              _openImportExportHub(),
                                            ),
                                            onOpenGitHubAuth: () => unawaited(
                                              _openGitHubAuthWizard(),
                                            ),
                                            onOpenCloudSyncSettings: () =>
                                                _openSettings(
                                              focusCloudSyncSection: true,
                                            ),
                                            onOpenOutlineSheet: () =>
                                                _setLeftSidebarVisible(
                                              !_showLeftSidebar,
                                              tabIndex: 0,
                                            ),
                                            onOpenTodoSheet: () =>
                                                _setFloatingTodoVisible(
                                              !_showFloatingTodoSidebar,
                                            ),
                                            onShareProject: () => unawaited(
                                              _openShareCurrentProject(),
                                            ),
                                            onOpenSharedLink: () => unawaited(
                                              _openSharedLinkFromDialog(),
                                            ),
                                            onOpenShareLinksManager: () =>
                                                _openShareLinksManager(),
                                            homeButtonKey:
                                                _anchorTopLeftHomeKey,
                                          ),
                                        ),
                                      )
                                    else if (!_immersiveMode)
                                      Positioned(
                                        top: topSafe + 4,
                                        left: leftOffset + leftSafe + 16,
                                        right: topRightInset,
                                        height: isTouch ? 52.0 : 44.0,
                                        child: isTopCentered
                                            ? Row(
                                                children: [
                                                  Flexible(
                                                    child: Align(
                                                      alignment:
                                                          Alignment.centerLeft,
                                                      child:
                                                          SingleChildScrollView(
                                                        scrollDirection:
                                                            Axis.horizontal,
                                                        clipBehavior:
                                                            Clip.hardEdge,
                                                        padding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                          vertical: 2,
                                                        ),
                                                        child: buildLeftPill(),
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  buildCenterPill(),
                                                  const SizedBox(width: 8),
                                                  Flexible(
                                                    child: Align(
                                                      alignment:
                                                          Alignment.centerRight,
                                                      child:
                                                          SingleChildScrollView(
                                                        scrollDirection:
                                                            Axis.horizontal,
                                                        clipBehavior:
                                                            Clip.hardEdge,
                                                        padding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                          vertical: 2,
                                                        ),
                                                        child: buildRightPill(),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              )
                                            : (insets.availTopW <
                                                    (isTouch ? 430.0 : 450.0)
                                                ? SingleChildScrollView(
                                                    scrollDirection:
                                                        Axis.horizontal,
                                                    clipBehavior: Clip.hardEdge,
                                                    padding: const EdgeInsets
                                                        .symmetric(vertical: 2),
                                                    child: Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        buildLeftPill(
                                                          ultraCompact: true,
                                                          hideHomeInUltraCompact:
                                                              isTouch,
                                                        ),
                                                        const SizedBox(
                                                          width: 8,
                                                        ),
                                                        buildCenterPill(
                                                          compact: true,
                                                          ultraCompact: isTouch,
                                                        ),
                                                        const SizedBox(
                                                          width: 8,
                                                        ),
                                                        buildRightPill(
                                                          ultraCompact: true,
                                                        ),
                                                      ],
                                                    ),
                                                  )
                                                : Row(
                                                    mainAxisAlignment:
                                                        MainAxisAlignment
                                                            .spaceBetween,
                                                    children: [
                                                      Flexible(
                                                        child:
                                                            SingleChildScrollView(
                                                          scrollDirection:
                                                              Axis.horizontal,
                                                          clipBehavior:
                                                              Clip.hardEdge,
                                                          padding:
                                                              const EdgeInsets
                                                                  .symmetric(
                                                            vertical: 2,
                                                          ),
                                                          child: buildLeftPill(
                                                            compact:
                                                                isTopLeftCompact &&
                                                                    !isTopLeftUltraCompact,
                                                            ultraCompact:
                                                                isTopLeftUltraCompact,
                                                            hideHomeInUltraCompact:
                                                                isTopLeftHideHome,
                                                          ),
                                                        ),
                                                      ),
                                                      const SizedBox(width: 8),
                                                      buildCenterPill(
                                                        compact:
                                                            isTopCenterCompact,
                                                        ultraCompact:
                                                            isTopCenterUltraCompact,
                                                      ),
                                                      const SizedBox(width: 8),
                                                      buildRightPill(
                                                        compact: isTopRightCompact &&
                                                            !isTopRightUltraCompact,
                                                        ultraCompact:
                                                            isTopRightUltraCompact,
                                                      ),
                                                    ],
                                                  )),
                                      )
                                    else
                                      Positioned(
                                        top: topSafe + 10,
                                        left: leftSafe + 16,
                                        right: window != null
                                            ? 148.0
                                            : rightSafe + 16.0,
                                        child: Center(
                                          child: AetherWindowInteractive(
                                            enabled:
                                                _renderedCenterOverlay == null,
                                            child: AetherFloatingBar(
                                              key: const ValueKey(
                                                'immersive_exit_pill',
                                              ),
                                              pill: true,
                                              height: isTouch ? 40 : 32,
                                              elevation: 1,
                                              spacing: 6,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 10,
                                              ),
                                              children: [
                                                AetherIcon(
                                                  AetherIcons.fullscreenExit,
                                                  size: 14,
                                                  color: colors.primary,
                                                ),
                                                Text(
                                                  '沉浸画布模式',
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w600,
                                                    color: colors.onSurface,
                                                  ),
                                                ),
                                                AetherButton(
                                                  key: const ValueKey(
                                                    'exit_immersive_mode_btn',
                                                  ),
                                                  label: '退出 (Esc)',
                                                  variant:
                                                      AetherButtonVariant.text,
                                                  tone: AetherTone.primary,
                                                  size: AetherControlSize.small,
                                                  pill: true,
                                                  onPressed: () =>
                                                      _toggleImmersiveMode(
                                                    forceValue: false,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    // 4. 画布底栏：手机端改为单行上下文拇指栏（含软键盘输入辅助条）；平板/桌面保留原有双侧浮岛
                                    if (!_immersiveMode &&
                                        isPhoneMode &&
                                        !hasMobileBottomSheetOpen)
                                      Positioned(
                                        left: leftSafe,
                                        right: rightSafe,
                                        bottom: keyboardOpen
                                            ? viewInsets.bottom
                                            : (bottomSafe + 10),
                                        child: ValueListenableBuilder<String?>(
                                          valueListenable: _viewportController
                                              .selectedEdgeChildIdListenable,
                                          builder: (_, edgeChildId, _) =>
                                              MobileWorkbenchBottomBar(
                                            inkButton: _inkButton(),
                                            controller: ctrl,
                                            viewportController:
                                                _viewportController,
                                            selectedEdgeChildId: edgeChildId,
                                            keyboardOpen: keyboardOpen,
                                            undoneTodoCount: undoneTodoCount,
                                            onOpenOutlineSheet: () =>
                                                _setLeftSidebarVisible(
                                              !_showLeftSidebar,
                                              tabIndex: 0,
                                            ),
                                            onOpenTodoSheet: () =>
                                                _setFloatingTodoVisible(
                                              !_showFloatingTodoSidebar,
                                            ),
                                            onOpenStyleSheet: (id) =>
                                                _openInspectorFor(
                                              id,
                                              tabIndex: 0,
                                            ),
                                            onOpenCanvasStyleSheet: () =>
                                                _setInspectorVisible(
                                              true,
                                              tabIndex: 1,
                                            ),
                                            onOpenDetailsSheet: (id) =>
                                                _openInspectorFor(
                                              id,
                                              tabIndex: 2,
                                            ),
                                            onOpenAiSheet: (id) {
                                              if (id != null) {
                                                _openInspectorFor(
                                                  id,
                                                  tabIndex: 3,
                                                );
                                              } else {
                                                _setInspectorVisible(
                                                  true,
                                                  tabIndex: 3,
                                                );
                                              }
                                            },
                                            onAddChild: ctrl.addChildNode,
                                            onAddSibling: ctrl.addSiblingNode,
                                            onAddFloating: () =>
                                                ctrl.addFloatingNodeAt(
                                              _viewportController
                                                  .viewportCenterRelativeToRoot(),
                                            ),
                                            onInsertImage: () => unawaited(
                                              _handleInsertImageNode(
                                                targetParentId:
                                                    ctrl.selectedNodeId,
                                                floatingRelativeToRoot: ctrl
                                                            .selectedNodeId ==
                                                        null
                                                    ? _viewportController
                                                        .viewportCenterRelativeToRoot()
                                                    : null,
                                              ),
                                            ),
                                            onInsertFile: () => unawaited(
                                              _handleInsertFileNode(
                                                targetParentId:
                                                    ctrl.selectedNodeId,
                                                floatingRelativeToRoot: ctrl
                                                            .selectedNodeId ==
                                                        null
                                                    ? _viewportController
                                                        .viewportCenterRelativeToRoot()
                                                    : null,
                                              ),
                                            ),
                                            onInsertFromTemplate: () =>
                                                unawaited(
                                              _handleInsertFromTemplate(
                                                targetParentId:
                                                    ctrl.selectedNodeId,
                                                floatingRelativeToRoot: ctrl
                                                            .selectedNodeId ==
                                                        null
                                                    ? _viewportController
                                                        .viewportCenterRelativeToRoot()
                                                    : null,
                                              ),
                                            ),
                                            onAddRelationship: (id) =>
                                                _viewportController
                                                    .startAddRelationship(id),
                                            onAddBoundary: () {
                                              if (ctrl.selectedCount > 0) {
                                                ctrl.addBoundaryForNodes(
                                                  ctrl.selectedNodeIds,
                                                );
                                              }
                                            },
                                            onAiDecompose: (id) => unawaited(
                                              _runAiDecomposeFor(id),
                                            ),
                                            onCopyNodes: () =>
                                                unawaited(_handleCopyNodes()),
                                            onPasteNodes: () =>
                                                unawaited(_handlePasteNodes()),
                                          ),
                                        ),
                                      )
                                    else if (!_immersiveMode &&
                                        !isPhoneMode &&
                                        !hideBottomBarsForKeyboard)
                                      Positioned(
                                        left: leftOffset + leftSafe + 16,
                                        right: rightOffset + rightSafe + 16,
                                        bottom: bottomSafe + 16,
                                        child: isBottomStacked
                                            ? Column(
                                                mainAxisSize: MainAxisSize.min,
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.stretch,
                                                spacing: 8,
                                                children: [
                                                  Row(
                                                    children: [
                                                      bottomLeftPill,
                                                      if (project != null) ...[
                                                        const SizedBox(width: 8),
                                                        Flexible(
                                                          child: KeyedSubtree(
                                                            key:
                                                                _anchorBottomSheetTabsKey,
                                                            child:
                                                                WorkbenchSheetTabsPill(
                                                              sheets: project
                                                                  .resolvedSheets,
                                                              activeSheetId:
                                                                  project
                                                                      .activeSheetId,
                                                              onSelectSheet:
                                                                  _handleSelectSheet,
                                                              onAddSheet:
                                                                  _handleAddSheet,
                                                              onRenameSheet:
                                                                  (sheet) =>
                                                                      unawaited(
                                                                _promptRenameSheet(
                                                                  sheet,
                                                                ),
                                                              ),
                                                              onDeleteSheet:
                                                                  _handleDeleteSheet,
                                                              maxTabBarWidth:
                                                                  (availBottomW -
                                                                          150.0)
                                                                      .clamp(
                                                                80.0,
                                                                260.0,
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    ],
                                                  ),
                                                  Align(
                                                    alignment:
                                                        Alignment.centerRight,
                                                    child:
                                                        SingleChildScrollView(
                                                      scrollDirection:
                                                          Axis.horizontal,
                                                      child:
                                                          buildBottomRightPill(
                                                        compact: true,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              )
                                            : Row(
                                                children: [
                                                  Expanded(
                                                    child: Row(
                                                      children: [
                                                        bottomLeftPill,
                                                        if (project != null) ...[
                                                          const SizedBox(
                                                            width: 8,
                                                          ),
                                                          Flexible(
                                                            child: KeyedSubtree(
                                                              key:
                                                                  _anchorBottomSheetTabsKey,
                                                              child:
                                                                  WorkbenchSheetTabsPill(
                                                                sheets: project
                                                                    .resolvedSheets,
                                                                activeSheetId:
                                                                    project
                                                                        .activeSheetId,
                                                                onSelectSheet:
                                                                    _handleSelectSheet,
                                                                onAddSheet:
                                                                    _handleAddSheet,
                                                                onRenameSheet:
                                                                    (sheet) =>
                                                                        unawaited(
                                                                  _promptRenameSheet(
                                                                    sheet,
                                                                  ),
                                                                ),
                                                                onDeleteSheet:
                                                                    _handleDeleteSheet,
                                                                maxTabBarWidth:
                                                                    isBottomCompactRight
                                                                        ? (availBottomW -
                                                                                (isTouch ? 380.0 : 320.0))
                                                                            .clamp(
                                                                            90.0,
                                                                            240.0,
                                                                          )
                                                                        : 440.0,
                                                              ),
                                                            ),
                                                          ),
                                                        ],
                                                      ],
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  buildBottomRightPill(
                                                    compact:
                                                        isBottomCompactRight,
                                                  ),
                                                ],
                                              ),
                                      ),
                                    // 4.5 左侧独立项目级 Todo 悬浮侧栏（仅平板/桌面保留左上角悬浮胶囊；手机端改由底栏「待办」弹底部抽屉）
                                    if (!_immersiveMode &&
                                        !isPhoneMode &&
                                        !hideCollapsedTodoForKeyboard)
                                      Positioned(
                                        left: leftOffset + leftSafe + 16,
                                        top: topOverlaysY,
                                        child: KeyedSubtree(
                                          key: _anchorTodoPillKey,
                                          child: ProjectTodoFloatingSidebar(
                                            controller: ctrl,
                                            expanded: _showFloatingTodoSidebar,
                                            maxExpandedWidth: math.min(
                                              280.0,
                                              floatingOverlayMaxW,
                                            ),
                                            maxExpandedHeight: math.max(
                                              180.0,
                                              viewportBox.maxHeight -
                                                  topOverlaysY -
                                                  (hideBottomBarsForKeyboard
                                                      ? 12.0
                                                      : bottomReserveForTodo),
                                            ),
                                            onToggleExpanded: () =>
                                                _setFloatingTodoVisible(
                                              !_showFloatingTodoSidebar,
                                            ),
                                            onFocusNode: _focusAndRevealNode,
                                          ),
                                        ),
                                      ),
                                    // 4.55 在线分享临时预览横幅（顶部居中，支持一键保存到本地 ExMind 或退出预览）
                                    if (ctrl.isViewingSharedProject &&
                                        !_immersiveMode)
                                      Positioned(
                                        top: topOverlaysY,
                                        left: leftOffset + leftSafe + 16,
                                        right: rightOffset + rightSafe + 16,
                                        child: Center(
                                          child: ConstrainedBox(
                                            constraints: const BoxConstraints(
                                              maxWidth: 640,
                                            ),
                                            child: AetherCard(
                                              key: const ValueKey(
                                                'shared_preview_banner',
                                              ),
                                              variant: AetherCardVariant.elevated,
                                              compact: true,
                                              magneticHover: false,
                                              elevateOnHover: false,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 14,
                                                vertical: 8,
                                              ),
                                              child: Wrap(
                                                spacing: 10,
                                                runSpacing: 6,
                                                alignment:
                                                    WrapAlignment.spaceBetween,
                                                crossAxisAlignment:
                                                    WrapCrossAlignment.center,
                                                children: [
                                                  Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    spacing: 8,
                                                    children: [
                                                      AetherIcon(
                                                        AetherIcons.link,
                                                        size: 15,
                                                        color: colors.primary,
                                                      ),
                                                      Flexible(
                                                        child: Text(
                                                          '正在预览分享导图「${project?.name ?? ''}」（临时中转 · 未保存到本地）',
                                                          maxLines: 2,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: TextStyle(
                                                            fontSize: 12.5,
                                                            fontWeight:
                                                                FontWeight.w600,
                                                            color: colors
                                                                .onSurface,
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                  Wrap(
                                                    spacing: 6,
                                                    runSpacing: 6,
                                                    crossAxisAlignment:
                                                        WrapCrossAlignment
                                                            .center,
                                                    children: [
                                                      AetherButton(
                                                        key: const ValueKey(
                                                          'save_shared_to_exmind_btn',
                                                        ),
                                                        label: _savingSharedPreview
                                                            ? '保存中...'
                                                            : '保存到我的 ExMind',
                                                        leadingIcon:
                                                            AetherIcons.download,
                                                        variant:
                                                            AetherButtonVariant
                                                                .filled,
                                                        size: AetherControlSize
                                                            .small,
                                                        onPressed:
                                                            _savingSharedPreview
                                                                ? null
                                                                : () => unawaited(
                                                                    _handleSaveSharedPreview(),
                                                                  ),
                                                      ),
                                                      AetherButton(
                                                        key: const ValueKey(
                                                          'exit_shared_preview_btn',
                                                        ),
                                                        label: '退出预览',
                                                        variant:
                                                            AetherButtonVariant
                                                                .text,
                                                        tone:
                                                            AetherTone.neutral,
                                                        size: AetherControlSize
                                                            .small,
                                                        onPressed:
                                                            _handleExitSharedPreview,
                                                      ),
                                                    ],
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    // 4.6 专注当前分支（Drill Down）顶部居中面包屑导航条
                                    if (ctrl.isDrilledDown)
                                      Positioned(
                                        top: topOverlaysY,
                                        left: leftOffset + leftSafe + 16,
                                        right: rightOffset + rightSafe + 16,
                                        child: Center(
                                          child: DrillDownBreadcrumbBar(
                                            breadcrumb:
                                                ctrl.drillDownBreadcrumb(),
                                            onSelectAncestor: (id) => ctrl
                                                .exitDrillDown(
                                                    toAncestorId: id),
                                            onExit: ctrl.exitDrillDown,
                                          ),
                                        ),
                                      ),
                                    // 4.7 画布右上角轻量查找、筛选与批量替换条（Ctrl+F）
                                    if (_showFindBar)
                                      Positioned(
                                        top: topOverlaysY,
                                        right: rightOffset + rightSafe + 16,
                                        child: CanvasFindBar(
                                          controller: ctrl,
                                          maxWidth: floatingOverlayMaxW,
                                          onJumpToNode: _focusAndRevealNode,
                                          onClose: () =>
                                              _setFindBarVisible(false),
                                          onReplacedToast: (msg) =>
                                              AetherToastManager.of(context)
                                                  .show(
                                            msg,
                                            tone: AetherFeedbackTone.success,
                                          ),
                                        ),
                                      ),
                                  ],
                                );
                                },
                              ),
                            ),
                          ),
                          // 5.5 窄屏移动端侧栏半透明点击收起遮罩（覆盖式抽屉模式下轻触画布空白自动收起侧栏）
                          if (isMobileDrawerScreen &&
                              !_immersiveMode &&
                              (_showLeftSidebar || _showInspector))
                            Positioned.fill(
                              child: GestureDetector(
                                key: const ValueKey('mobile_side_panel_scrim'),
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  if (_showInspector) {
                                    _setInspectorVisible(false);
                                  }
                                  if (_showLeftSidebar) {
                                    _setLeftSidebarVisible(false);
                                  }
                                },
                                child: ColoredBox(
                                  color: Colors.black.withValues(alpha: 0.34),
                                ),
                              ),
                            ),
                          // 6. 左侧滑入全局导航栏（平板/桌面走 AetherSidePanel；手机端 < 600dp 走 AetherPersistentBottomSheet 非模态底部抽屉）
                          if (!isMobilePhoneScreen)
                            Positioned(
                              top: 0,
                              bottom: 0,
                              left: 0,
                              child: AetherSidePanel(
                                open: _showLeftSidebar && !_immersiveMode,
                                edge: AetherSidePanelEdge.left,
                                width: leftPanelWidth,
                                resizable: !isMobileDrawerScreen,
                                minWidth: _minLeftSidebarWidth,
                                maxWidth: _maxLeftSidebarWidth,
                                minContentHeight: 96,
                                slideOnly: true,
                                controller: _leftPanelController,
                                onWidthChanged: (_) =>
                                    _scheduleDebouncedHitRegionsReport(),
                                child: buildLeftSidebarContent(
                                  isMobileSheet: false,
                                ),
                              ),
                            )
                          else
                            Positioned.fill(
                              child: AetherPersistentBottomSheet(
                                key: const ValueKey('mobile_left_bottom_sheet'),
                                visible: _showLeftSidebar && !_immersiveMode,
                                controller: _leftSheetController,
                                initialDetent: AetherSheetDetent.half,
                                detentRatios: (
                                  peek: 0.36,
                                  half: 0.58,
                                  full: 0.90,
                                ),
                                onDismissed: () =>
                                    _setLeftSidebarVisible(false),
                                child: buildLeftSidebarContent(
                                  isMobileSheet: true,
                                ),
                              ),
                            ),
                          // 7. 右侧滑入检视面板（平板/桌面走 AetherSidePanel；手机端 < 600dp 走 AetherPersistentBottomSheet 非模态三段底栏，样式/画布半屏可穿透点画布，详情/AI 自动全屏）
                          if (!isMobilePhoneScreen)
                            Positioned(
                              top: 0,
                              bottom: 0,
                              right: 0,
                              child: AetherSidePanel(
                                open: _showInspector && !_immersiveMode,
                                edge: AetherSidePanelEdge.right,
                                width: rightPanelWidth,
                                resizable: !isMobileDrawerScreen,
                                minWidth: _minInspectorWidth,
                                maxWidth: _maxInspectorWidth,
                                minContentHeight: 96,
                                slideOnly: true,
                                controller: _rightPanelController,
                                onWidthChanged: (_) {
                                  _syncMinimapState();
                                  _scheduleDebouncedHitRegionsReport();
                                },
                                child: KeyedSubtree(
                                  key: _anchorRightInspectorKey,
                                  child: buildRightPanelContent(
                                    isMobileSheet: false,
                                  ),
                                ),
                              ),
                            )
                          else
                            Positioned.fill(
                              child: AetherPersistentBottomSheet(
                                key: const ValueKey(
                                  'mobile_inspector_bottom_sheet',
                                ),
                                visible: _showInspector && !_immersiveMode,
                                controller: _inspectorSheetController,
                                initialDetent: (_inspectorTabIndex == 2 ||
                                        _inspectorTabIndex == 3)
                                    ? AetherSheetDetent.full
                                    : AetherSheetDetent.half,
                                detentRatios: (
                                  peek: 0.34,
                                  half: 0.54,
                                  full: 0.92,
                                ),
                                onDismissed: () => _setInspectorVisible(false),
                                child: KeyedSubtree(
                                  key: _anchorRightInspectorKey,
                                  child: buildRightPanelContent(
                                    isMobileSheet: true,
                                  ),
                                ),
                              ),
                            ),
                          // 7.2 手机端项目待办非模态底部抽屉
                          if (isMobilePhoneScreen)
                            Positioned.fill(
                              child: AetherPersistentBottomSheet(
                                key: const ValueKey('mobile_todo_bottom_sheet'),
                                visible:
                                    _showFloatingTodoSidebar && !_immersiveMode,
                                controller: _todoSheetController,
                                initialDetent: AetherSheetDetent.half,
                                detentRatios: (
                                  peek: 0.34,
                                  half: 0.56,
                                  full: 0.88,
                                ),
                                onDismissed: () =>
                                    _setFloatingTodoVisible(false),
                                child: LayoutBuilder(
                                  builder: (sheetCtx, sheetBox) =>
                                      ProjectTodoFloatingSidebar(
                                    controller: ctrl,
                                    expanded: true,
                                    isMobileSheet: true,
                                    maxExpandedWidth: sheetBox.maxWidth,
                                    maxExpandedHeight: sheetBox.maxHeight,
                                    onToggleExpanded: () =>
                                        _setFloatingTodoVisible(false),
                                    onFocusNode: (nodeId) {
                                      _setFloatingTodoVisible(false);
                                      _focusAndRevealNode(nodeId);
                                    },
                                  ),
                                ),
                              ),
                            ),
                          // 7.5 项目统一管理主页层（保留底层画布状态不卸载，切回零重置）
                          if (_renderedHomePage)
                            Positioned.fill(
                              child: IgnorePointer(
                                ignoring: !_showHomePage,
                                child: FadeTransition(
                                  opacity: _homeTransitionCurve,
                                  child: ScaleTransition(
                                    scale: Tween<double>(
                                      begin: 0.985,
                                      end: 1.0,
                                    ).animate(_homeTransitionCurve),
                                    child: ProjectHomePage(
                                      controller: ctrl,
                                      hasCustomWindowControls: window != null,
                                      interactiveWindowChrome:
                                          _showHomePage &&
                                          _renderedCenterOverlay == null,
                                      onOpenProject: _openProjectFromHome,
                                      onReturnToCanvas: () =>
                                          _setHomePageVisible(false),
                                      onCreateProject: () =>
                                          _promptCreateProject(
                                        exitHomeOnCreate: true,
                                      ),
                                      onAiGenerateProject: () async {
                                        final prevId = ctrl.activeProject?.id;
                                        await _promptAiGenerateProject();
                                        if (mounted &&
                                            _showHomePage &&
                                            ctrl.activeProject?.id != prevId) {
                                          _setHomePageVisible(false);
                                        }
                                      },
                                      onImportLocalFile: () async {
                                        final prevId = ctrl.activeProject?.id;
                                        await _runImportExportAction(
                                          ImportExportAction.importFile,
                                        );
                                        if (mounted &&
                                            _showHomePage &&
                                            ctrl.activeProject?.id != prevId) {
                                          _setHomePageVisible(false);
                                        }
                                      },
                                      onExportProject: _exportProjectFromHome,
                                      onShareProject: _shareProjectFromHome,
                                      onOpenSharedLink:
                                          _openSharedLinkFromDialog,
                                      onOpenShareLinksManager: () =>
                                          _openShareLinksManager(),
                                      onOpenDeliverablesHub:
                                          _openDeliverablesHub,
                                      onOpenSettings: _openSettings,
                                      onOpenAiSettings: () => _openSettings(
                                        focusAiSection: true,
                                      ),
                                      onOpenCloudSyncSettings: () =>
                                          _openSettings(
                                        focusCloudSyncSection: true,
                                      ),
                                      onOpenGitHubAuth: () =>
                                          unawaited(_openGitHubAuthWizard()),
                                      onCheckForUpdate: () =>
                                          unawaited(_handleCheckForUpdate()),
                                      onOpenAbout: () =>
                                          unawaited(_showAboutExMindDialog()),
                                      onStartTutorialProject: () => unawaited(
                                        _startInteractiveTutorial(
                                          startWithTour: true,
                                        ),
                                      ),
                                      returnToCanvasButtonKey:
                                          _anchorHomeReturnCanvasKey,
                                      projectGridKey: _anchorHomeProjectGridKey,
                                    ),
                                  ),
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
                                    : (_renderedCenterOverlay ==
                                            _CenterOverlayKind.onboarding
                                        ? 840.0
                                        : 880.0),
                                maxHeight: _renderedCenterOverlay ==
                                        _CenterOverlayKind.deliverables
                                    ? 820.0
                                    : (_renderedCenterOverlay ==
                                            _CenterOverlayKind.onboarding
                                        ? 660.0
                                        : 780.0),
                                topClearance: window != null ? 52.0 : 28.0,
                                onDismiss: () => _closeCenterOverlay(
                                  forceDismissAll: true,
                                ),
                                child: KeyedSubtree(
                                  key: _anchorCenterOverlayKey,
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
                                        onOpenAiSettings: () => _openSettings(
                                          focusAiSection: true,
                                          returnToDeliverables: true,
                                        ),
                                        onClose: _closeCenterOverlay,
                                        onJumpToDeliverable: (jump) =>
                                            unawaited(
                                          _handleDeliverableJump(jump),
                                        ),
                                      ),
                                    _CenterOverlayKind.mediaLightbox => () {
                                        final target = _lightboxNodeId == null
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
                                          onResolveOnlineFileBytes:
                                              ctrl.resolveOnlineFileBytesForNode,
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
                                    _CenterOverlayKind.onboarding =>
                                      OnboardingGuideSheet(
                                        key: const ValueKey(
                                          'center_overlay_onboarding',
                                        ),
                                        controller: ctrl,
                                        onClose: _closeCenterOverlay,
                                        onComplete: ctrl.markOnboardingCompleted,
                                        onOpenGitHubAuth: () {
                                          _closeCenterOverlay(
                                            forceDismissAll: true,
                                          );
                                          unawaited(_openGitHubAuthWizard());
                                        },
                                        onOpenAiSettings: () => _openSettings(
                                          focusAiSection: true,
                                        ),
                                        onOpenMcpSettings: () => _openSettings(
                                          focusMcpSection: true,
                                        ),
                                        onStartInteractiveTutorial: () =>
                                            unawaited(
                                          _startInteractiveTutorial(
                                            startWithTour: true,
                                          ),
                                        ),
                                      ),
                                    _CenterOverlayKind.settings => SettingsPage(
                                        key: ValueKey(
                                          'center_overlay_settings_$_settingsOverlayEpoch',
                                        ),
                                        controller: ctrl,
                                        focusAiSection: _settingsFocusAi,
                                        focusMcpSection: _settingsFocusMcp,
                                        focusCloudSyncSection:
                                            _settingsFocusCloudSync,
                                        onClose: _closeCenterOverlay,
                                      ),
                                  },
                                ),
                                ),
                              ),
                            ),
                          // 8.5 五模式交互式新手引导浮层（Product Tour / Walkthrough / Coach Marks / Feature Spotlight / Checklist）
                          Positioned.fill(
                            child: LayoutBuilder(
                              builder: (context, overlayBox) =>
                                  ListenableBuilder(
                                listenable: _sidebarsListenable,
                                builder: (context, _) {
                                  final insets = _computeSidebarInsets(
                                    box: overlayBox,
                                    safePad: safePad,
                                    hasWindow: window != null,
                                    isTouch: isTouch,
                                  );
                                  return OnboardingOverlayLayer(
                                    controller: _onboardingController,
                                    resolveAnchorGlobalRect:
                                        _resolveOnboardingAnchorGlobalRect,
                                    repaintListenable:
                                        _onboardingRepaintListenable,
                                    onFocusNode: _focusAndRevealNode,
                                    onJumpToChecklistItem: (itemId) =>
                                        unawaited(
                                      _handleJumpToChecklistItem(itemId),
                                    ),
                                    onResetTutorialProject: () => unawaited(
                                      _startInteractiveTutorial(
                                        resetProject: true,
                                        startWithTour: false,
                                        resetProgress: true,
                                      ),
                                    ),
                                    onSpotlightPrimaryAction:
                                        _handleSpotlightPrimaryAction,
                                    onOpenGuideSheet: _openOnboarding,
                                    onOpenProjectHome: () =>
                                        _setHomePageVisible(true),
                                    topSafe: safePad.top,
                                    bottomSafe: safePad.bottom,
                                    leftSafe: safePad.left,
                                    rightSafe: safePad.right,
                                    topToolbarReserve: insets.isPhoneMode
                                        ? ((window != null ? 40.0 : 0.0) + 60.0)
                                        : (isTouch ? 66.0 : 56.0),
                                    leftReserve: insets.leftOffset,
                                    rightReserve: insets.rightOffset,
                                    bottomRightPillReserve:
                                        insets.isBottomStacked ? 104.0 : 56.0,
                                    suppressOverlays: _showHomePage ||
                                        _renderedCenterOverlay != null ||
                                        (keyboardOpen &&
                                            insets.isOverlayDrawerMode) ||
                                        (insets.isOverlayDrawerMode &&
                                            (_showLeftSidebar ||
                                                _showInspector)) ||
                                        (isMobilePhoneScreen &&
                                            _showFloatingTodoSidebar),
                                  );
                                },
                              ),
                            ),
                          ),
                          // 9. 浮层开启时保留 Windows 顶部窗口拖拽带，方便直接移动或最大化窗口
                          if (window != null && _renderedCenterOverlay != null)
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
                                  onMinimize: window.minimize,
                                  onToggleMaximize: window.toggleMaximize,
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
