import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:aether_window/aether_window.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/markdown_node_content.dart';
import '../canvas/mind_map_canvas.dart';
import '../models/mind_map_project.dart';
import '../services/ai_service.dart';
import '../state/mind_map_controller.dart';
import 'ai_assistant_widgets.dart';
import 'node_inspector.dart';
import 'settings_page.dart';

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

class _WorkbenchPageState extends State<WorkbenchPage> {
  static const double _defaultInspectorWidth = 288.0;
  static const double _minInspectorWidth = 252.0;
  static const double _maxInspectorWidth = 400.0;

  final CanvasViewportController _viewportController =
      CanvasViewportController();
  final AetherOverlayController _paletteController = AetherOverlayController();
  final FocusNode _shortcutFocusNode = FocusNode(debugLabel: 'workbench');
  late final AetherSpringController _panelSpring = AetherSpringController(
    spec: AetherMotionTokens.sheetSmooth,
    value: 0.0,
  );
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

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleGlobalKeyEvent);
    _panelSpring.addListener(_onPanelSpringTick);
    widget.controller.uiScaleListenable.addListener(_onUiScaleChanged);
    widget.windowController?.addListener(_onWindowStateChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _panelSpring.reduceMotion = AetherTheme.motionOf(context).reduceMotion;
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
    _viewportController.dispose();
    _shortcutFocusNode.dispose();
    super.dispose();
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

  void _setInspectorVisible(bool visible) {
    if (_showInspector == visible) return;
    setState(() => _showInspector = visible);
    _panelSpring.animateTo(visible ? 1.0 : 0.0);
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
      for (final key in [
        _leftPillKey,
        _centerPillKey,
        _rightPillKey,
        _minBtnKey,
        _maxBtnKey,
        _closeBtnKey,
      ]) {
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
    if (_hasModalAbove ||
        _isProjectMenuOpen ||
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
      if ((key == LogicalKeyboardKey.slash ||
              key == LogicalKeyboardKey.numpadDivide) &&
          ctrl.selectedNodeId != null) {
        ctrl.toggleCollapse(ctrl.selectedNodeId!);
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
      }
      return false;
    }

    if (key == LogicalKeyboardKey.escape && ctrl.selectedCount > 0) {
      ctrl.clearSelection();
      return true;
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

    if (shouldPromptMarkdownPasteChoice(clipText)) {
      final drafts = parseMarkdownOutlineForPaste(clipText);
      final splitCount = countDraftNodes(drafts);
      if (splitCount <= 0) return;

      final choice = await showDialog<_MarkdownPasteMode>(
        context: context,
        builder: (_) => _MarkdownPasteChoiceDialog(
          rawText: clipText,
          splitNodeCount: splitCount,
        ),
      );
      if (choice == null || !mounted) return;

      if (choice == _MarkdownPasteMode.split) {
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
    if (_hasModalAbove || widget.controller.activeProject == null) return;
    _paletteController.open();
  }

  Future<void> _openSettings({
    bool focusAiSection = false,
    bool focusMcpSection = false,
  }) async {
    if (_hasModalAbove) return;
    final window = widget.windowController;
    if (window != null) {
      // 进入二级设置页时清空工作台标题栏热区，避免顶部返回/恢复默认按钮被窗口拖拽或最大化热区拦截
      unawaited(
        window.setHitRegions(
          AetherWindowHitGeometry(
            titleBarHeight: 0,
            maximizeButtonRect: Rect.zero,
            interactiveRects: const <Rect>[],
            dpr: View.of(context).devicePixelRatio,
          ),
        ),
      );
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SettingsPage(
          controller: widget.controller,
          focusAiSection: focusAiSection,
          focusMcpSection: focusMcpSection,
        ),
      ),
    );
    if (!mounted) return;
    _scheduleHitRegionsReport();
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
    final lowerName = binding?.harnessName.toLowerCase() ?? '';
    final hasJumpTarget = binding != null &&
        ctrl.supportsHarnessJumpBack &&
        ((binding.resumeCommand ?? '').trim().isNotEmpty ||
            (binding.workspacePath ?? '').trim().isNotEmpty ||
            lowerName.contains('codex') ||
            lowerName.contains('antigravity'));
    if (!hasJumpTarget) return;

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
    final createdName = await showDialog<String>(
      context: context,
      builder: (_) => AiGenerateProjectDialog(
        controller: widget.controller,
        onOpenAiSettings: () => unawaited(_openSettings(focusAiSection: true)),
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
      await _openSettings(focusAiSection: true);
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
        onPressed: () => unawaited(_openSettings(focusAiSection: true)),
      ),
      AetherCommandItem(
        '本地 MCP 与 Hook 服务设置',
        group: 'AI 助手',
        subtitle: '查看 127.0.0.1 本地 MCP 地址并一键复制 Antigravity / Codex 接入配置',
        keywords: 'mcp hook harness antigravity codex deepseek 本地 服务 联动',
        icon: AetherIcons.hub,
        onPressed: () => unawaited(_openSettings(focusMcpSection: true)),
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
        '全选当前可见节点',
        group: '快捷操作',
        keywords: 'select all 全选 节点',
        icon: AetherIcons.checkCircle,
        shortcut: 'Ctrl+A',
        onPressed: ctrl.selectAllVisibleNodes,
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
    final textController = TextEditingController();
    try {
      final name = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('新建项目'),
          content: TextField(
            controller: textController,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: '项目名称',
              hintText: '例如：个人知识库规划',
            ),
            onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(textController.text),
              child: const Text('创建'),
            ),
          ],
        ),
      );
      if (name != null && name.trim().isNotEmpty && mounted) {
        await widget.controller.createProject(name);
      }
    } finally {
      textController.dispose();
    }
  }

  Future<void> _promptRenameCurrentProject() async {
    final project = widget.controller.activeProject;
    if (project == null || _hasModalAbove) return;
    final textController = TextEditingController(text: project.name);
    try {
      final name = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('重命名项目'),
          content: TextField(
            controller: textController,
            autofocus: true,
            decoration: const InputDecoration(labelText: '新名称'),
            onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(textController.text),
              child: const Text('保存'),
            ),
          ],
        ),
      );
      if (name != null && name.trim().isNotEmpty && mounted) {
        await widget.controller.renameProject(project.id, name);
      }
    } finally {
      textController.dispose();
    }
  }

  Future<void> _confirmDeleteCurrentProject() async {
    final project = widget.controller.activeProject;
    if (project == null || _hasModalAbove) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除项目？'),
        content: Text('确定要删除“${project.name}”吗？删除后本地文件也会一并移除。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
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

        final leftPill = RepaintBoundary(
          child: KeyedSubtree(
            key: _leftPillKey,
            child: _LeftHeaderPill(
              controller: ctrl,
              onProjectMenuChanged: (open) => _isProjectMenuOpen = open,
              onCreateProject: _promptCreateProject,
              onAiGenerateProject: _promptAiGenerateProject,
              onRenameProject: _promptRenameCurrentProject,
              onDeleteProject: _confirmDeleteCurrentProject,
            ),
          ),
        );
        final centerPill = RepaintBoundary(
          child: KeyedSubtree(
            key: _centerPillKey,
            child: _CenterToolbarPill(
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
            child: _RightHeaderPill(
              controller: ctrl,
              showInspector: _showInspector,
              onToggleInspector: () => _setInspectorVisible(!_showInspector),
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
              _ToolbarIconButton(
                key: const ValueKey('layout_auto_btn'),
                icon: AetherIcons.accountTree,
                semanticLabel: '自动排版',
                tooltip: '自动排版：节点按树形结构整齐排布，自动避让已固定的自由节点',
                selected: ctrl.layoutMode == LayoutMode.auto,
                onPressed: () => ctrl.setLayoutMode(LayoutMode.auto),
              ),
              _ToolbarIconButton(
                key: const ValueKey('layout_free_btn'),
                icon: AetherIcons.openWith,
                semanticLabel: '自由拖动',
                tooltip: '自由拖动：按住卡片可拖到任意位置固定（切回自动排版也不弹回）',
                selected: ctrl.layoutMode == LayoutMode.free,
                onPressed: () => ctrl.setLayoutMode(LayoutMode.free),
              ),
              if (ctrl.hasAnyFreePositionedNodes) ...[
                const _ToolbarDivider(),
                _ToolbarIconButton(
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
          child: _BottomStatusPill(
            totalCount: totalCount,
            selectedIndex: selectedIndex,
            selectedCount: ctrl.selectedCount,
            viewportController: _viewportController,
          ),
        );

        // 将画布包进 RepaintBoundary：侧栏滑入/滑出全程仅做 GPU 平移，画布与节点卡片零重排零重绘
        final cachedCanvas = RepaintBoundary(
          child: MindMapCanvas(
            controller: ctrl,
            viewportController: _viewportController,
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
            onAiGenerateProject: _promptAiGenerateProject,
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
                            child: _WindowDragStrip(window: window),
                          ),
                        Expanded(
                          child: NodeInspector(
                            controller: ctrl,
                            tabIndex: _inspectorTabIndex,
                            onTabChanged: (index) =>
                                setState(() => _inspectorTabIndex = index),
                            onClose: () => _setInspectorVisible(false),
                            onOpenAiSettings: () =>
                                unawaited(_openSettings(focusAiSection: true)),
                            onOpenMcpSettings: () =>
                                unawaited(_openSettings(focusMcpSection: true)),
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
                      ? const Center(child: CircularProgressIndicator())
                      : ListenableBuilder(
                          listenable: _panelSpring,
                          builder: (context, _) {
                            final t = _panelSpring.value.clamp(0.0, 1.0);
                            final panelVisible = _showInspector ||
                                _panelSpring.isAnimating ||
                                t > 0.001;
                            final panelOffset = _inspectorWidth * t;
                            final minTopRight = window != null ? 148.0 : 16.0;
                            final topRightInset = panelOffset + 16.0 >
                                    minTopRight
                                ? panelOffset + 16.0
                                : minTopRight;

                            return Stack(
                              children: [
                                // 1. 无限画布层：仅通过 GPU Transform 平移左移，展开/收回零重排
                                Positioned.fill(
                                  child: Transform.translate(
                                    offset: Offset(-panelOffset * 0.5, 0),
                                    child: cachedCanvas,
                                  ),
                                ),
                                // 2. Windows 顶部 52px 透明拖拽/双击最大化带（位于浮岛下方、画布上方）
                                if (window != null)
                                  Positioned(
                                    top: 0,
                                    left: 0,
                                    right: panelOffset,
                                    height: 52,
                                    child: _WindowDragStrip(window: window),
                                  ),
                                // 3. 画布顶部三组浮岛（随画布一起平滑左移，严格留在侧栏左侧）
                                Positioned(
                                  top: 8,
                                  left: 16,
                                  right: topRightInset,
                                  height: 36,
                                  child: Row(
                                    children: [
                                      Flexible(
                                        child: Align(
                                          alignment: Alignment.centerLeft,
                                          child: leftPill,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      centerPill,
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: Align(
                                          alignment: Alignment.centerRight,
                                          child: rightPill,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                // 4. 画布左下角极简排布胶囊
                                Positioned(
                                  left: 16,
                                  bottom: 16,
                                  child: bottomLeftPill,
                                ),
                                // 5. 画布右下角主题计数 + 缩放胶囊（随侧栏同步左移）
                                Positioned(
                                  right: panelOffset + 16,
                                  bottom: 16,
                                  child: bottomRightPill,
                                ),
                                // 6. 右侧滑入检视面板：纯 GPU Transform.translate 滑入/滑出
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
                                          _inspectorWidth * (1 - t),
                                          0,
                                        ),
                                        child: cachedPanel,
                                      ),
                                    ),
                                  ),
                                // 7. Windows 原生右上角窗口控制键（最小化 / 最大化 / 关闭）
                                if (window != null)
                                  Positioned(
                                    top: 0,
                                    right: 0,
                                    width: 138,
                                    height: 40,
                                    child: ListenableBuilder(
                                      listenable: window,
                                      builder: (_, _) => _WindowCaptionButtons(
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

class _LeftHeaderPill extends StatelessWidget {
  const _LeftHeaderPill({
    required this.controller,
    required this.onProjectMenuChanged,
    required this.onCreateProject,
    required this.onAiGenerateProject,
    required this.onRenameProject,
    required this.onDeleteProject,
  });

  final MindMapController controller;
  final ValueChanged<bool> onProjectMenuChanged;
  final VoidCallback onCreateProject;
  final VoidCallback onAiGenerateProject;
  final VoidCallback onRenameProject;
  final VoidCallback onDeleteProject;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final activeProject = controller.activeProject;

    return AetherFloatingBar(
      pill: false,
      height: 36,
      elevation: 1,
      spacing: 0,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      children: [
        Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            color: colors.primary,
            borderRadius: BorderRadius.circular(6),
          ),
          child: AetherIcon(
            AetherIcons.hub,
            size: 13,
            color: colors.onPrimary,
          ),
        ),
        const SizedBox(width: 7),
        const Text(
          'ExMind',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.2,
          ),
        ),
        if (activeProject != null) ...[
          const _ToolbarDivider(),
          Flexible(
            child: AetherMenu(
              onChanged: onProjectMenuChanged,
              width: 256,
              items: [
                for (final project in controller.projects)
                  AetherMenuItem(
                    '${project.name} (${project.nodeCount})',
                    icon: project.id == activeProject.id
                        ? AetherIcons.folderOpen
                        : AetherIcons.folder,
                    checked: project.id == activeProject.id,
                    onPressed: () => controller.switchProject(project.id),
                  ),
                const AetherMenuSeparator(),
                AetherMenuItem(
                  'AI 一句话生成导图',
                  icon: AetherIcons.autoAwesome,
                  onPressed: onAiGenerateProject,
                ),
                AetherMenuItem(
                  '新建项目',
                  icon: AetherIcons.createNewFolder,
                  onPressed: onCreateProject,
                ),
                AetherMenuItem(
                  '重命名当前项目',
                  icon: AetherIcons.edit,
                  onPressed: onRenameProject,
                ),
                AetherMenuItem(
                  '删除当前项目',
                  icon: AetherIcons.delete,
                  destructive: true,
                  onPressed: onDeleteProject,
                ),
              ],
              trigger: (_, open) => AetherButton(
                label: activeProject.name,
                trailingIcon: AetherIcons.expandMore,
                variant: AetherButtonVariant.text,
                tone: AetherTone.neutral,
                size: AetherControlSize.small,
                pill: false,
                onPressed: open,
              ),
            ),
          ),
        ],
        const SizedBox(width: 2),
        Tooltip(
          message: controller.lastSaveError != null
              ? '保存失败：${controller.lastSaveError}\n点击重试保存'
              : (controller.storageDescription.isEmpty
                  ? '本地自动保存中'
                  : '纯本地模式（${controller.storageDescription}）'),
          child: InkWell(
            borderRadius: BorderRadius.circular(99),
            onTap: controller.lastSaveError != null
                ? () async {
                    await controller.flushSave();
                    if (!context.mounted) return;
                    final toast = AetherToastManager.of(context);
                    if (controller.lastSaveError == null) {
                      toast.show(
                        '已重新保存到本地',
                        tone: AetherFeedbackTone.success,
                      );
                    } else {
                      toast.show(
                        '重试保存失败：${controller.lastSaveError}',
                        tone: AetherFeedbackTone.danger,
                      );
                    }
                  }
                : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: controller.lastSaveError != null
                          ? scheme.error
                          : (controller.isSaving
                              ? const Color(0xFFF59E0B)
                              : const Color(0xFF10B981)),
                    ),
                  ),
                  if (controller.lastSaveError != null) ...[
                    const SizedBox(width: 4),
                    Text(
                      '重试',
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 顶部居中高频导图工具条：使用 AetherFloatingBar 与同心圆角扁平激活态图标按钮。
class _CenterToolbarPill extends StatelessWidget {
  const _CenterToolbarPill({
    required this.controller,
    required this.onSearch,
    required this.onOpenDetails,
    required this.onOpenAi,
  });

  final MindMapController controller;
  final VoidCallback onSearch;
  final VoidCallback onOpenDetails;
  final VoidCallback onOpenAi;

  @override
  Widget build(BuildContext context) {
    final selectedNode = controller.selectedNode;
    final hasSelection = selectedNode != null;
    final isNonRoot = hasSelection && !selectedNode.isRoot;
    final hasChildren = hasSelection && selectedNode.hasChildren;
    final hasMeta = hasSelection &&
        (selectedNode.hasNote || selectedNode.attachments.isNotEmpty);

    return AetherFloatingBar(
      pill: false,
      height: 36,
      elevation: 1,
      spacing: 2,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      children: [
        _ToolbarIconButton(
          icon: AetherIcons.undo,
          semanticLabel: '撤销 (Ctrl+Z)',
          tooltip: '撤销 (Ctrl+Z)',
          onPressed: controller.canUndo ? controller.undo : null,
        ),
        _ToolbarIconButton(
          icon: AetherIcons.redo,
          semanticLabel: '重做 (Ctrl+Y)',
          tooltip: '重做 (Ctrl+Y)',
          onPressed: controller.canRedo ? controller.redo : null,
        ),
        const _ToolbarDivider(),
        _ToolbarIconButton(
          icon: AetherIcons.subdirectoryArrowRight,
          semanticLabel: '新建子节点 (Tab)',
          tooltip: '新建子节点 (Tab)',
          onPressed: hasSelection
              ? () => controller.addChildNode(selectedNode.id)
              : null,
        ),
        _ToolbarIconButton(
          icon: AetherIcons.addBox,
          semanticLabel: '新建同级主题 (Enter)',
          tooltip: '新建同级主题 (Enter)',
          onPressed: isNonRoot
              ? () => controller.addSiblingNode(selectedNode.id)
              : null,
        ),
        _ToolbarIconButton(
          icon: AetherIcons.stickyNote2,
          semanticLabel: '节点备注与文件附件',
          tooltip: '节点备注与文件附件',
          selected: hasMeta,
          onPressed: hasSelection ? onOpenDetails : null,
        ),
        _ToolbarIconButton(
          icon: selectedNode?.isCollapsed == true
              ? AetherIcons.unfoldMore
              : AetherIcons.unfoldLess,
          semanticLabel:
              selectedNode?.isCollapsed == true ? '展开当前分支' : '折叠当前分支',
          tooltip: selectedNode?.isCollapsed == true ? '展开当前分支' : '折叠当前分支',
          onPressed: hasChildren
              ? () => controller.toggleCollapse(selectedNode.id)
              : null,
        ),
        const _ToolbarDivider(),
        _ToolbarIconButton(
          icon: AetherIcons.autoAwesome,
          semanticLabel: 'AI 助手与节点对话',
          tooltip: 'AI 助手：拆解子任务与节点上下文对话',
          onPressed: hasSelection ? onOpenAi : null,
        ),
        _ToolbarIconButton(
          icon: AetherIcons.search,
          semanticLabel: '快捷搜索定位 (Ctrl+K)',
          tooltip: '快捷搜索定位 (Ctrl+K)',
          onPressed: onSearch,
        ),
      ],
    );
  }
}

class _RightHeaderPill extends StatelessWidget {
  const _RightHeaderPill({
    required this.controller,
    required this.showInspector,
    required this.onToggleInspector,
    required this.onOpenSettings,
  });

  final MindMapController controller;
  final bool showInspector;
  final VoidCallback onToggleInspector;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AetherFloatingBar(
      pill: false,
      height: 36,
      elevation: 1,
      spacing: 2,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      children: [
        _ToolbarIconButton(
          icon: AetherIcons.centerFocusStrong,
          semanticLabel: '分支专注模式',
          tooltip: '分支专注：高亮选中节点所在链路，淡化无关分支',
          selected: controller.isFocusBranchMode,
          onPressed: controller.toggleFocusBranchMode,
        ),
        _ToolbarIconButton(
          icon: isDark ? AetherIcons.lightMode : AetherIcons.darkMode,
          semanticLabel: isDark ? '切换为浅色主题' : '切换为深色主题',
          tooltip: isDark ? '切换为浅色主题' : '切换为深色主题',
          onPressed: controller.toggleThemeMode,
        ),
        _ToolbarIconButton(
          icon: AetherIcons.settings,
          semanticLabel: '外观与光影设置',
          tooltip: '外观与光影设置',
          onPressed: onOpenSettings,
        ),
        _ToolbarIconButton(
          icon: AetherIcons.tune,
          semanticLabel: showInspector ? '收起右侧样式与详情面板' : '展开右侧样式与详情面板',
          tooltip: showInspector ? '收起右侧样式与详情面板' : '展开右侧样式与详情面板',
          selected: showInspector,
          onPressed: onToggleInspector,
        ),
      ],
    );
  }
}

class _BottomStatusPill extends StatelessWidget {
  const _BottomStatusPill({
    required this.totalCount,
    required this.selectedIndex,
    required this.selectedCount,
    required this.viewportController,
  });

  final int totalCount;
  final int selectedIndex;
  final int selectedCount;
  final CanvasViewportController viewportController;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final topicText = selectedCount > 1
        ? '已选: $selectedCount / $totalCount'
        : (selectedIndex > 0
            ? '主题: $selectedIndex / $totalCount'
            : '主题: $totalCount');

    return AetherFloatingBar(
      pill: false,
      height: 36,
      elevation: 1,
      spacing: 2,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            topicText,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const _ToolbarDivider(),
        _ToolbarIconButton(
          icon: AetherIcons.zoomOut,
          semanticLabel: '缩小',
          tooltip: '缩小',
          onPressed: viewportController.zoomOut,
        ),
        ListenableBuilder(
          listenable: viewportController,
          builder: (context, _) {
            final percent = (viewportController.scale * 100).round();
            return Tooltip(
              message: '点击恢复 100% 缩放',
              child: InkWell(
                onTap: viewportController.resetZoom,
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 40,
                  height: 28,
                  child: Center(
                    child: Text(
                      '$percent%',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        _ToolbarIconButton(
          icon: AetherIcons.zoomIn,
          semanticLabel: '放大',
          tooltip: '放大',
          onPressed: viewportController.zoomIn,
        ),
        _ToolbarIconButton(
          icon: AetherIcons.fitScreen,
          semanticLabel: '适应屏幕居中 (Ctrl+0)',
          tooltip: '适应屏幕居中 (Ctrl+0)',
          onPressed: viewportController.fitToScreen,
        ),
      ],
    );
  }
}

/// 专用于悬浮工具栏内部的同心圆角（8px）克制图标按钮：
/// 避免在浮岛内叠加立体阴影或方形变形，激活态使用柔和单主色背景 + 实心主色图标。
class _ToolbarIconButton extends StatefulWidget {
  const _ToolbarIconButton({
    super.key,
    required this.icon,
    required this.semanticLabel,
    required this.tooltip,
    this.selected = false,
    this.onPressed,
  });

  final AetherIconName icon;
  final String semanticLabel;
  final String tooltip;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  State<_ToolbarIconButton> createState() => _ToolbarIconButtonState();
}

class _ToolbarIconButtonState extends State<_ToolbarIconButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final isDark = colors.scheme.brightness == Brightness.dark;
    final enabled = widget.onPressed != null;

    final Color bgColor;
    if (!enabled) {
      bgColor = Colors.transparent;
    } else if (widget.selected) {
      bgColor = colors.primary.withValues(
        alpha: _pressed
            ? (isDark ? 0.28 : 0.20)
            : (_hovered ? (isDark ? 0.24 : 0.16) : (isDark ? 0.18 : 0.12)),
      );
    } else if (_pressed) {
      bgColor = colors.onSurface.withValues(alpha: 0.11);
    } else if (_hovered) {
      bgColor = colors.onSurface.withValues(alpha: 0.07);
    } else {
      bgColor = Colors.transparent;
    }

    final Color fgColor = !enabled
        ? colors.onSurfaceVariant.withValues(alpha: 0.36)
        : (widget.selected
            ? colors.primary
            : (_hovered ? colors.onSurface : colors.onSurfaceVariant));

    return Tooltip(
      message: widget.tooltip,
      child: Semantics(
        button: true,
        enabled: enabled,
        selected: widget.selected,
        label: widget.semanticLabel,
        child: MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() {
            _hovered = false;
            _pressed = false;
          }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onPressed,
            onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
            onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
            onTapCancel: () => setState(() => _pressed = false),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 110),
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(8),
              ),
              child: AetherIcon(
                widget.icon,
                size: 16.5,
                filled: widget.selected,
                color: fgColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 透明窗口拖拽与双击最大化响应条。
class _WindowDragStrip extends StatefulWidget {
  const _WindowDragStrip({required this.window});

  final AetherWindowController window;

  @override
  State<_WindowDragStrip> createState() => _WindowDragStripState();
}

class _WindowDragStripState extends State<_WindowDragStrip> {
  Offset? _origin;
  int? _pointer;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) {
        if (e.buttons == 1) {
          _origin = e.position;
          _pointer = e.pointer;
        }
      },
      onPointerMove: (e) {
        if (e.pointer == _pointer &&
            _origin != null &&
            (e.position - _origin!).distance >= 4) {
          _origin = null;
          unawaited(widget.window.startDrag());
        }
      },
      onPointerUp: (_) => _origin = null,
      onPointerCancel: (_) => _origin = null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTap: () => unawaited(widget.window.toggleMaximize()),
      ),
    );
  }
}

/// Windows 11 原生风格右上角最小化 / 最大化 / 关闭按钮组。
class _WindowCaptionButtons extends StatelessWidget {
  const _WindowCaptionButtons({
    required this.maximized,
    required this.minKey,
    required this.maxKey,
    required this.closeKey,
    required this.onMinimize,
    required this.onToggleMaximize,
    required this.onClose,
  });

  final bool maximized;
  final GlobalKey minKey;
  final GlobalKey maxKey;
  final GlobalKey closeKey;
  final VoidCallback onMinimize;
  final VoidCallback onToggleMaximize;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: _CaptionBtn(
            key: minKey,
            kind: 'Minimize',
            onPressed: onMinimize,
          ),
        ),
        Expanded(
          child: _CaptionBtn(
            key: maxKey,
            kind: maximized ? 'Restore' : 'Maximize',
            onPressed: onToggleMaximize,
          ),
        ),
        Expanded(
          child: _CaptionBtn(
            key: closeKey,
            kind: 'Close',
            onPressed: onClose,
          ),
        ),
      ],
    );
  }
}

class _CaptionBtn extends StatefulWidget {
  const _CaptionBtn({
    super.key,
    required this.kind,
    required this.onPressed,
  });

  final String kind;
  final VoidCallback onPressed;

  @override
  State<_CaptionBtn> createState() => _CaptionBtnState();
}

class _CaptionBtnState extends State<_CaptionBtn> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final isClose = widget.kind == 'Close';
    final bg = isClose && (_hover || _pressed)
        ? const Color(0xFFC42B1C).withValues(alpha: _pressed ? 0.85 : 1.0)
        : c.onSurface.withValues(
            alpha: _pressed ? 0.12 : (_hover ? 0.08 : 0.0),
          );
    final fg = isClose && (_hover || _pressed) ? Colors.white : c.onSurface;
    return Semantics(
      button: true,
      label: widget.kind,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() {
          _hover = false;
          _pressed = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          child: ColoredBox(
            color: bg,
            child: Center(
              child: CustomPaint(
                size: const Size.square(10),
                painter: _CaptionGlyphPainter(widget.kind, fg),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CaptionGlyphPainter extends CustomPainter {
  const _CaptionGlyphPainter(this.kind, this.color);

  final String kind;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    switch (kind) {
      case 'Minimize':
        canvas.drawLine(const Offset(0, 5.5), const Offset(10, 5.5), p);
      case 'Maximize':
        canvas.drawRect(const Rect.fromLTRB(0.5, 0.5, 9.5, 9.5), p);
      case 'Restore':
        canvas.drawRect(const Rect.fromLTRB(0.5, 2.5, 7.5, 9.5), p);
        canvas.drawPath(
          Path()
            ..moveTo(2.5, 2.5)
            ..lineTo(2.5, 0.5)
            ..lineTo(9.5, 0.5)
            ..lineTo(9.5, 7.5)
            ..lineTo(7.5, 7.5),
          p,
        );
      case 'Close':
        canvas.drawLine(const Offset(0.5, 0.5), const Offset(9.5, 9.5), p);
        canvas.drawLine(const Offset(0.5, 9.5), const Offset(9.5, 0.5), p);
    }
  }

  @override
  bool shouldRepaint(covariant _CaptionGlyphPainter old) =>
      old.kind != kind || old.color != color;
}

class _ToolbarDivider extends StatelessWidget {
  const _ToolbarDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 15,
      margin: const EdgeInsets.symmetric(horizontal: 5),
      color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.6),
    );
  }
}

enum _MarkdownPasteMode {
  split,
  raw,
}

class _MarkdownPasteChoiceDialog extends StatelessWidget {
  const _MarkdownPasteChoiceDialog({
    required this.rawText,
    required this.splitNodeCount,
  });

  final String rawText;
  final int splitNodeCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final previewLines = rawText
        .replaceAll('\r\n', '\n')
        .trim()
        .split('\n')
        .take(6)
        .join('\n');

    return AlertDialog(
      title: const Text('选择 Markdown 粘贴方式'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '检测到剪贴板包含多行文本或 Markdown 结构，请选择粘贴方式：',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: scheme.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
              child: Text(
                previewLines,
                maxLines: 6,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                  height: 1.4,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '• 自动分段粘贴：按标题与缩进层级拆分为 $splitNodeCount 个节点\n'
              '• 按原文粘贴：将完整 Markdown 保留在单个节点内渲染',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        OutlinedButton(
          key: const ValueKey('paste_markdown_raw_btn'),
          onPressed: () => Navigator.of(context).pop(_MarkdownPasteMode.raw),
          child: const Text('按原文粘贴'),
        ),
        FilledButton(
          key: const ValueKey('paste_markdown_split_btn'),
          onPressed: () => Navigator.of(context).pop(_MarkdownPasteMode.split),
          child: Text('自动分段粘贴（$splitNodeCount 个节点）'),
        ),
      ],
    );
  }
}
