import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/canvas_quick_bars.dart';
import '../canvas/markdown_node_content.dart';
import '../canvas/mind_map_canvas.dart';
import '../models/mind_map_project.dart';
import '../models/mind_node.dart';
import '../services/github_sync_service.dart';
import '../state/mind_map_controller.dart';
import 'exmind_glyphs.dart';
import 'outline_editor_view.dart';
import 'sync_conflict_audit_dialog.dart';
import 'workbench_chrome.dart';

/// 手机竖屏（`< 600dp`）极简单行顶栏（48dp）：
/// 左侧为返回主页 + 项目名称/云同步状态点，右侧为撤销/重做/查找与自适应底部菜单，
/// 最大化画布可视面积，彻底替代桌面端双层顶栏。
class MobileWorkbenchTopBar extends StatelessWidget {
  const MobileWorkbenchTopBar({
    super.key,
    required this.controller,
    required this.mainMenu,
    required this.onOpenHome,
    required this.onOpenSearch,
    required this.onOpenSettings,
    required this.onCreateProject,
    required this.onImportExport,
    required this.onOpenGitHubAuth,
    required this.onOpenCloudSyncSettings,
    this.onOpenOutlineSheet,
    this.onOpenTodoSheet,
    this.viewMode = WorkbenchViewMode.canvas,
    this.onToggleOutlineMode,
    this.onShareProject,
    this.onOpenSharedLink,
    this.onOpenShareLinksManager,
    this.homeButtonKey,
  });

  final MindMapController controller;
  final WorkbenchMainMenuCallbacks mainMenu;
  final VoidCallback onOpenHome;
  final VoidCallback onOpenSearch;
  final VoidCallback onOpenSettings;
  final VoidCallback onCreateProject;
  final VoidCallback onImportExport;
  final VoidCallback onOpenGitHubAuth;
  final VoidCallback onOpenCloudSyncSettings;
  final VoidCallback? onOpenOutlineSheet;
  final VoidCallback? onOpenTodoSheet;
  final WorkbenchViewMode viewMode;
  final VoidCallback? onToggleOutlineMode;
  final VoidCallback? onShareProject;
  final VoidCallback? onOpenSharedLink;
  final VoidCallback? onOpenShareLinksManager;
  final GlobalKey? homeButtonKey;

  List<AetherMenuEntry> _buildMoreEntries(
    BuildContext context,
    MindMapProject? project,
  ) {
    final gh = controller.githubSyncConfig;
    final cloudConnected = gh.enabled && gh.isConfigured;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return <AetherMenuEntry>[
      AetherMenuItem(
        '查找与筛选',
        icon: AetherIcons.search,
        onPressed: onOpenSearch,
      ),
      AetherMenuItem(
        '视图与画布',
        icon: AetherIcons.visibility,
        submenu: <AetherMenuEntry>[
          if (onToggleOutlineMode != null)
            AetherMenuItem(
              viewMode == WorkbenchViewMode.outline ? '切回导图视图' : '切换全屏大纲编辑',
              icon: viewMode == WorkbenchViewMode.outline
                  ? AetherIcons.hub
                  : AetherIcons.viewList,
              onPressed: onToggleOutlineMode,
            ),
          if (onOpenOutlineSheet != null)
            AetherMenuItem(
              '大纲与画布标签页',
              icon: AetherIcons.viewSidebar,
              onPressed: onOpenOutlineSheet,
            ),
          if (onOpenTodoSheet != null)
            AetherMenuItem(
              '项目待办清单',
              icon: AetherIcons.taskAlt,
              onPressed: onOpenTodoSheet,
            ),
          AetherMenuItem(
            '居中适配画布',
            icon: AetherIcons.fitScreen,
            onPressed: mainMenu.onFitToScreen,
          ),
          AetherMenuItem(
            '定位中心主题',
            icon: AetherIcons.centerFocusStrong,
            onPressed: mainMenu.onCenterRoot,
          ),
          AetherMenuItem(
            mainMenu.immersiveMode ? '退出沉浸画布' : '沉浸画布模式',
            icon: mainMenu.immersiveMode
                ? AetherIcons.fullscreenExit
                : AetherIcons.fullscreen,
            onPressed: mainMenu.onToggleImmersiveMode,
          ),
          AetherMenuItem(
            controller.layoutMode == LayoutMode.free
                ? '切回自动排版'
                : '切换自由拖动模式',
            iconWidget: ExMindGlyphIcon(
              controller.layoutMode == LayoutMode.free
                  ? ExMindGlyph.layoutAuto
                  : ExMindGlyph.layoutFree,
            ),
            onPressed: () => controller.setLayoutMode(
              controller.layoutMode == LayoutMode.free
                  ? LayoutMode.auto
                  : LayoutMode.free,
            ),
          ),
          if (controller.hasAnyFreePositionedNodes)
            AetherMenuItem(
              '自由节点全部归位',
              icon: AetherIcons.restartAlt,
              onPressed: controller.resetFreePositions,
            ),
        ],
      ),
      AetherMenuItem(
        '项目与分享',
        icon: AetherIcons.folder,
        submenu: <AetherMenuEntry>[
          AetherMenuItem(
            '新建项目',
            icon: AetherIcons.createNewFolder,
            onPressed: onCreateProject,
          ),
          AetherMenuItem(
            '新建画布标签页',
            icon: AetherIcons.add,
            onPressed: mainMenu.onAddSheet,
          ),
          AetherMenuItem(
            '导入与导出...',
            icon: AetherIcons.importExport,
            onPressed: onImportExport,
          ),
          if (onShareProject != null)
            AetherMenuItem(
              '在线分享导图...',
              icon: AetherIcons.link,
              onPressed: project != null ? onShareProject : null,
            ),
          if (onOpenSharedLink != null)
            AetherMenuItem(
              '打开分享链接...',
              icon: AetherIcons.openInNew,
              onPressed: onOpenSharedLink,
            ),
          if (onOpenShareLinksManager != null)
            AetherMenuItem(
              controller.activeShareLinkCount > 0
                  ? '管理已生成链接 (${controller.activeShareLinkCount})...'
                  : '管理已生成链接...',
              icon: AetherIcons.history,
              onPressed: onOpenShareLinksManager,
            ),
        ],
      ),
      AetherMenuItem(
        cloudConnected ? '立即推送云端同步' : '登录 GitHub 云同步',
        icon: cloudConnected ? AetherIcons.cloudDone : AetherIcons.cloudUpload,
        onPressed: cloudConnected
            ? () async {
                final res = await controller.pushActiveProjectToGitHub();
                if (!context.mounted) return;
                AetherToastManager.of(context).show(
                  res.message,
                  tone: switch (res.outcome) {
                    GitHubPushOutcome.synced => AetherFeedbackTone.success,
                    GitHubPushOutcome.conflict => AetherFeedbackTone.warning,
                    GitHubPushOutcome.failed => AetherFeedbackTone.danger,
                  },
                );
              }
            : onOpenGitHubAuth,
      ),
      if (cloudConnected && controller.hasPendingSyncConflict)
        AetherMenuItem(
          '查看云端冲突差异...',
          icon: AetherIcons.warning,
          onPressed: () => unawaited(
            showSyncConflictAuditDialog(
              context,
              controller: controller,
              initialTab: 0,
            ),
          ),
        ),
      if (cloudConnected)
        AetherMenuItem(
          '同步审计日志...',
          icon: AetherIcons.history,
          onPressed: () => unawaited(
            showSyncConflictAuditDialog(
              context,
              controller: controller,
              initialTab: 1,
            ),
          ),
        ),
      const AetherMenuSeparator(),
      AetherMenuItem(
        isDark ? '切换为浅色外观' : '切换为深色外观',
        icon: isDark ? AetherIcons.lightMode : AetherIcons.darkMode,
        onPressed: () => controller.setThemeMode(
          isDark ? ThemeMode.light : ThemeMode.dark,
        ),
      ),
      AetherMenuItem(
        '偏好设置',
        icon: AetherIcons.settings,
        onPressed: onOpenSettings,
      ),
      AetherMenuItem(
        '帮助与关于',
        icon: AetherIcons.info,
        submenu: <AetherMenuEntry>[
          if (cloudConnected)
            AetherMenuItem(
              '云端同步设置',
              icon: AetherIcons.cloudSync,
              onPressed: onOpenCloudSyncSettings,
            ),
          if (mainMenu.onStartTutorialProject != null)
            AetherMenuItem(
              '交互式上手指南',
              icon: AetherIcons.help,
              onPressed: mainMenu.onStartTutorialProject,
            ),
          AetherMenuItem(
            '检查更新',
            icon: AetherIcons.refresh,
            onPressed: mainMenu.onCheckForUpdate,
          ),
          AetherMenuItem(
            '关于 ExMind',
            icon: AetherIcons.info,
            onPressed: mainMenu.onOpenAbout,
          ),
        ],
      ),
    ];
  }

  List<AetherMenuEntry> _buildProjectSwitchEntries() {
    final activeId = controller.activeProject?.id;
    return <AetherMenuEntry>[
      const AetherMenuSectionHeader('切换项目'),
      for (final item in controller.projects)
        AetherMenuItem(
          item.name,
          icon: AetherIcons.folder,
          checked: item.id == activeId,
          onPressed: item.id == activeId
              ? null
              : () => unawaited(controller.switchProject(item.id)),
        ),
      const AetherMenuSeparator(),
      AetherMenuItem(
        '前往项目管理主页',
        icon: AetherIcons.home,
        onPressed: onOpenHome,
      ),
      AetherMenuItem(
        '新建项目...',
        icon: AetherIcons.add,
        onPressed: onCreateProject,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final project = controller.activeProject;
    final title = project?.name.trim().isNotEmpty == true
        ? project!.name.trim()
        : 'ExMind';
    final gh = controller.githubSyncConfig;

    return AetherFloatingBar(
      key: const ValueKey('mobile_workbench_top_bar'),
      pill: true,
      height: 48,
      elevation: 2,
      spacing: 2,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      children: [
        KeyedSubtree(
          key: homeButtonKey,
          child: AetherIconButton(
            key: const ValueKey('open_home_page_btn'),
            icon: AetherIcons.home,
            semanticLabel: '项目主页',
            size: AetherControlSize.small,
            onPressed: onOpenHome,
          ),
        ),
        if (onOpenOutlineSheet != null)
          AetherIconButton(
            key: const ValueKey('toggle_left_sidebar_btn'),
            icon: AetherIcons.viewSidebar,
            semanticLabel: '大纲与画布列表',
            size: AetherControlSize.small,
            onPressed: onOpenOutlineSheet,
          ),
        Expanded(
          child: AetherMenu(
            adaptToMobileSheet: true,
            width: 248,
            items: _buildProjectSwitchEntries(),
            trigger: (_, open) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: open,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ValueListenableBuilder<bool>(
                      valueListenable: controller.isSyncingGitHubListenable,
                      builder: (context, isSyncing, _) {
                        final dotColor = isSyncing
                            ? colors.primary
                            : (controller.pendingSyncConflict != null ||
                                    controller.lastSaveError != null)
                                ? colors.danger
                                : (gh.enabled && gh.isConfigured)
                                    ? colors.success
                                    : colors.outlineVariant;
                        return Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: dotColor,
                            shape: BoxShape.circle,
                          ),
                        );
                      },
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    AetherIcon(
                      AetherIcons.expandMore,
                      size: 16,
                      color: colors.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (onToggleOutlineMode != null)
          AetherIconButton(
            key: const ValueKey('mobile_view_mode_toggle_btn'),
            icon: viewMode == WorkbenchViewMode.outline
                ? AetherIcons.hub
                : AetherIcons.viewList,
            semanticLabel:
                viewMode == WorkbenchViewMode.outline ? '切回导图视图' : '切换大纲视图',
            size: AetherControlSize.small,
            selected: viewMode == WorkbenchViewMode.outline,
            onPressed: onToggleOutlineMode,
          ),
        AetherIconButton(
          key: const ValueKey('mobile_undo_btn'),
          icon: AetherIcons.undo,
          semanticLabel: '撤销',
          size: AetherControlSize.small,
          onPressed: controller.canUndo ? controller.undo : null,
        ),
        AetherIconButton(
          key: const ValueKey('mobile_redo_btn'),
          icon: AetherIcons.redo,
          semanticLabel: '重做',
          size: AetherControlSize.small,
          onPressed: controller.canRedo ? controller.redo : null,
        ),
        AetherMenu(
          adaptToMobileSheet: true,
          width: 256,
          items: _buildMoreEntries(context, project),
          trigger: (_, open) => AetherIconButton(
            key: const ValueKey('mobile_more_menu_btn'),
            icon: AetherIcons.moreHoriz,
            semanticLabel: '更多操作与设置',
            size: AetherControlSize.small,
            onPressed: open,
          ),
        ),
      ],
    );
  }
}

/// 手机竖屏（`< 600dp`）底部上下文拇指操作栏：
/// - 软键盘编辑节点态：紧贴键盘顶部的格式与完成辅助条；
/// - 选中分支连线态：连线样式与断连调节条；
/// - 选中节点态：单手拇指主操作（+子主题 / +同级 / 编辑 / 样式 / 详情 / 更多 ActionSheet）；
/// - 画布浏览态：大纲与画布 / 待办 / 居中适配 / AI / 画布样式 + 右侧悬浮 `AetherFabMenu`。
class MobileWorkbenchBottomBar extends StatelessWidget {
  const MobileWorkbenchBottomBar({
    super.key,
    required this.controller,
    required this.viewportController,
    this.inkButton,
    required this.selectedEdgeChildId,
    required this.keyboardOpen,
    required this.undoneTodoCount,
    required this.onOpenOutlineSheet,
    required this.onOpenTodoSheet,
    required this.onOpenStyleSheet,
    required this.onOpenCanvasStyleSheet,
    required this.onOpenDetailsSheet,
    required this.onOpenAiSheet,
    required this.onAddChild,
    required this.onAddSibling,
    required this.onAddFloating,
    required this.onInsertImage,
    required this.onInsertFile,
    required this.onInsertFromTemplate,
    required this.onAddRelationship,
    required this.onAddBoundary,
    required this.onAiDecompose,
    required this.onCopyNodes,
    required this.onPasteNodes,
  });

  final MindMapController controller;
  final CanvasViewportController viewportController;
  final Widget? inkButton;
  final String? selectedEdgeChildId;
  final bool keyboardOpen;
  final int undoneTodoCount;
  final VoidCallback onOpenOutlineSheet;
  final VoidCallback onOpenTodoSheet;
  final ValueChanged<String> onOpenStyleSheet;
  final VoidCallback onOpenCanvasStyleSheet;
  final ValueChanged<String> onOpenDetailsSheet;
  final ValueChanged<String?> onOpenAiSheet;
  final ValueChanged<String> onAddChild;
  final ValueChanged<String> onAddSibling;
  final VoidCallback onAddFloating;
  final VoidCallback onInsertImage;
  final VoidCallback onInsertFile;
  final VoidCallback onInsertFromTemplate;
  final ValueChanged<String> onAddRelationship;
  final VoidCallback onAddBoundary;
  final ValueChanged<String> onAiDecompose;
  final VoidCallback onCopyNodes;
  final VoidCallback onPasteNodes;

  Future<void> _showNodeMoreActions(BuildContext context, MindNode node) async {
    final isRoot = node.isRoot;
    final title = extractPlainFirstLine(node.title).trim();
    await showAetherActionSheet<void>(
      context: context,
      title: title.isEmpty ? '节点操作' : title,
      cancelLabel: '取消',
      items: <AetherActionSheetItem>[
        AetherActionSheetItem(
          node.isTask ? (node.isDone ? '标记为未完成' : '标记任务已完成') : '转为可勾选任务',
          icon: node.isTask ? AetherIcons.taskAlt : AetherIcons.checkBox,
          onPressed: () {
            if (node.isTask) {
              controller.toggleDone(node.id);
            } else {
              controller.toggleTask(node.id);
            }
          },
        ),
        if (node.hasNote)
          AetherActionSheetItem(
            node.isNoteExpanded ? '收起节点内备注' : '节点内展开 Markdown 备注',
            icon: AetherIcons.stickyNote2,
            onPressed: () => controller.toggleNodeNoteExpanded(node.id),
          ),
        AetherActionSheetItem(
          node.isDeliverable ? '取消星标交付物' : '标记为核心交付物',
          icon: AetherIcons.workspacePremium,
          onPressed: () => controller.toggleDeliverable(node.id),
        ),
        AetherActionSheetItem(
          'AI 拆解子分支',
          icon: AetherIcons.autoAwesome,
          onPressed: () => onAiDecompose(node.id),
        ),
        AetherActionSheetItem(
          '围绕节点 AI 对话',
          icon: AetherIcons.chatBubble,
          onPressed: () => onOpenAiSheet(node.id),
        ),
        AetherActionSheetItem(
          '添加跨分支联系线',
          icon: AetherIcons.link,
          onPressed: () => onAddRelationship(node.id),
        ),
        AetherActionSheetItem(
          '添加节点外框',
          icon: AetherIcons.selectAll,
          onPressed: onAddBoundary,
        ),
        AetherActionSheetItem(
          '复制节点',
          icon: AetherIcons.contentCopy,
          onPressed: onCopyNodes,
        ),
        AetherActionSheetItem(
          '粘贴为子节点',
          icon: AetherIcons.contentPaste,
          onPressed: onPasteNodes,
        ),
        if (node.hasChildren)
          AetherActionSheetItem(
            node.isCollapsed ? '展开子分支' : '折叠子分支',
            icon: node.isCollapsed
                ? AetherIcons.unfoldMore
                : AetherIcons.unfoldLess,
            onPressed: () => controller.toggleCollapse(node.id),
          ),
        if (!isRoot)
          AetherActionSheetItem(
            '删除节点',
            icon: AetherIcons.delete,
            destructive: true,
            onPressed: () => controller.deleteNode(node.id),
          ),
      ],
    );
  }

  Widget _buildKeyboardAccessoryBar(BuildContext context, MindNode editingNode) {
    final colors = AetherTheme.colorsOf(context);
    return Container(
      key: const ValueKey('mobile_keyboard_accessory_bar'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        border: Border(
          top: BorderSide(
            color: colors.outlineVariant.withValues(alpha: 0.6),
            width: 0.8,
          ),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: 4,
                children: [
                  AetherIconButton(
                    icon: AetherIcons.formatBold,
                    semanticLabel: '加粗',
                    size: AetherControlSize.small,
                    canRequestFocus: false,
                    onPressed: () {
                      if (!viewportController.applyInlineFormatToActiveEditor(
                        MdInlineFormat.bold,
                      )) {
                        controller.toggleNodeMarkdownFormat(
                          editingNode.id,
                          MdInlineFormat.bold,
                        );
                      }
                    },
                  ),
                  AetherIconButton(
                    icon: AetherIcons.formatStrikethrough,
                    semanticLabel: '删除线',
                    size: AetherControlSize.small,
                    canRequestFocus: false,
                    onPressed: () {
                      if (!viewportController.applyInlineFormatToActiveEditor(
                        MdInlineFormat.strikethrough,
                      )) {
                        controller.toggleNodeMarkdownFormat(
                          editingNode.id,
                          MdInlineFormat.strikethrough,
                        );
                      }
                    },
                  ),
                  AetherIconButton(
                    icon: AetherIcons.code,
                    semanticLabel: '行内代码',
                    size: AetherControlSize.small,
                    canRequestFocus: false,
                    onPressed: () {
                      if (!viewportController.applyInlineFormatToActiveEditor(
                        MdInlineFormat.code,
                      )) {
                        controller.toggleNodeMarkdownFormat(
                          editingNode.id,
                          MdInlineFormat.code,
                        );
                      }
                    },
                  ),
                  AetherButton(
                    label: '+ 子主题',
                    variant: AetherButtonVariant.tonal,
                    size: AetherControlSize.small,
                    canRequestFocus: false,
                    onPressed: () {
                      if (!viewportController.commitActiveEditAndAddChild()) {
                        FocusManager.instance.primaryFocus?.unfocus();
                        onAddChild(editingNode.id);
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          AetherButton(
            key: const ValueKey('mobile_edit_done_btn'),
            label: '完成',
            variant: AetherButtonVariant.filled,
            size: AetherControlSize.small,
            canRequestFocus: false,
            onPressed: () {
              final primary = FocusManager.instance.primaryFocus;
              if (primary != null && primary.hasFocus) {
                primary.unfocus();
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (controller.editingNodeId == editingNode.id) {
                    controller.stopEditing();
                  }
                });
              } else {
                controller.stopEditing();
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _buildEdgeContextBar(
    BuildContext context,
    MindMapProject project,
    MindNode edgeChild,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Center(
        child: CanvasEdgeQuickBar(
          childNode: edgeChild,
          canvasStyle: project.canvasStyle,
          onChangeEdgeStyle: (style) => controller.updateNodeStyle(
            edgeChild.id,
            (s) => s.copyWith(edgeStyle: style),
          ),
          onChangeWeight: (weight) => controller.updateNodeStyle(
            edgeChild.id,
            (s) => s.copyWith(branchLineWeight: weight),
          ),
          onChangeEndpoint: (ep) => controller.updateNodeStyle(
            edgeChild.id,
            (s) => s.copyWith(branchEndpoint: ep),
          ),
          onChangeColor: (hex) => controller.updateNodeStyle(
            edgeChild.id,
            (s) => s.copyWith(branchColorHex: hex),
          ),
          onDetach: () => viewportController.detachSelectedEdge(),
          onResetEdgeStyle: () => controller.updateNodeStyle(
            edgeChild.id,
            (s) => s.copyWith(
              edgeStyle: null,
              branchLineWeight: null,
              branchEndpoint: null,
              branchColorHex: null,
            ),
          ),
          onClose: () => viewportController.clearEdgeSelection(),
        ),
      ),
    );
  }

  Widget _buildNodeThumbBar(BuildContext context, MindNode node) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: AetherFloatingBar(
        key: const ValueKey('mobile_node_thumb_bar'),
        pill: true,
        height: 54,
        elevation: 3,
        spacing: 2,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 2,
                children: [
                  _ThumbActionChip(
                    key: const ValueKey('mobile_add_child_btn'),
                    iconWidget: const ExMindGlyphIcon(
                      ExMindGlyph.addChildNode,
                      size: 18,
                    ),
                    label: '子主题',
                    primary: true,
                    onTap: () => onAddChild(node.id),
                  ),
                  if (!node.isRoot)
                    _ThumbActionChip(
                      key: const ValueKey('mobile_add_sibling_btn'),
                      iconWidget: const ExMindGlyphIcon(
                        ExMindGlyph.addSiblingBelow,
                        size: 18,
                      ),
                      label: '同级',
                      onTap: () => onAddSibling(node.id),
                    ),
                  _ThumbActionChip(
                    key: const ValueKey('mobile_edit_node_btn'),
                    icon: AetherIcons.edit,
                    label: '编辑',
                    onTap: () => controller.startEditing(node.id),
                  ),
                  _ThumbActionChip(
                    key: const ValueKey('mobile_node_style_btn'),
                    icon: AetherIcons.palette,
                    label: '样式',
                    onTap: () => onOpenStyleSheet(node.id),
                  ),
                  _ThumbActionChip(
                    key: const ValueKey('mobile_node_details_btn'),
                    icon: AetherIcons.stickyNote2,
                    label: '详情',
                    badgeDot: node.hasNote || node.attachments.isNotEmpty,
                    onTap: () => onOpenDetailsSheet(node.id),
                  ),
                  _ThumbActionChip(
                    key: const ValueKey('mobile_node_more_btn'),
                    icon: AetherIcons.moreHoriz,
                    label: '更多',
                    onTap: () => unawaited(_showNodeMoreActions(context, node)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBrowseThumbBar(BuildContext context, MindMapProject? project) {
    final sheets = project?.resolvedSheets ?? const <MindCanvasSheet>[];
    final activeSheetTitle = sheets.isEmpty
        ? '画布 1'
        : sheets
            .firstWhere(
              (s) => s.id == project!.activeSheetId,
              orElse: () => sheets.first,
            )
            .title;
    final rootId = project?.rootNodeId;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: AetherFloatingBar(
              key: const ValueKey('mobile_canvas_thumb_bar'),
              pill: true,
              height: 54,
              elevation: 3,
              spacing: 2,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 2,
                      children: [
                        _ThumbActionChip(
                          key: const ValueKey('mobile_sheets_btn'),
                          icon: AetherIcons.viewSidebar,
                          label: activeSheetTitle,
                          onTap: onOpenOutlineSheet,
                        ),
                        _ThumbActionChip(
                          key: const ValueKey('mobile_todo_btn'),
                          icon: AetherIcons.taskAlt,
                          label: undoneTodoCount > 0
                              ? '待办 $undoneTodoCount'
                              : '待办',
                          badgeDot: undoneTodoCount > 0,
                          onTap: onOpenTodoSheet,
                        ),
                        ?inkButton,
                        _ThumbActionChip(
                          key: const ValueKey('mobile_fit_screen_btn'),
                          icon: AetherIcons.fitScreen,
                          label: '适配',
                          onTap: viewportController.fitToScreen,
                        ),
                        _ThumbActionChip(
                          key: const ValueKey('mobile_ai_btn'),
                          icon: AetherIcons.autoAwesome,
                          label: 'AI',
                          onTap: () => onOpenAiSheet(
                            controller.selectedNodeId ?? rootId,
                          ),
                        ),
                        _ThumbActionChip(
                          key: const ValueKey('mobile_canvas_style_btn'),
                          icon: AetherIcons.palette,
                          label: '画布',
                          onTap: onOpenCanvasStyleSheet,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          AetherFabMenu(
            key: const ValueKey('mobile_canvas_fab_menu'),
            variant: AetherButtonVariant.filled,
            tone: AetherTone.primary,
            items: <AetherFabMenuItem>[
              AetherFabMenuItem(
                '新增子主题',
                icon: AetherIcons.add,
                onPressed: () {
                  final target = controller.selectedNodeId ?? rootId;
                  if (target != null) onAddChild(target);
                },
              ),
              AetherFabMenuItem(
                '自由主题',
                icon: AetherIcons.stickyNote2,
                onPressed: onAddFloating,
              ),
              AetherFabMenuItem(
                '插入图片',
                icon: AetherIcons.image,
                onPressed: onInsertImage,
              ),
              AetherFabMenuItem(
                '插入文件',
                icon: AetherIcons.attachFile,
                onPressed: onInsertFile,
              ),
              AetherFabMenuItem(
                '从模板插入',
                icon: AetherIcons.dashboardCustomize,
                onPressed: onInsertFromTemplate,
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final project = controller.activeProject;
    final editingNode = controller.editingNodeId == null
        ? null
        : project?.nodes[controller.editingNodeId!];
    if (keyboardOpen && editingNode != null) {
      return _buildKeyboardAccessoryBar(context, editingNode);
    }
    if (keyboardOpen) {
      return const SizedBox.shrink();
    }

    final edgeChild = (project != null && selectedEdgeChildId != null)
        ? project.nodes[selectedEdgeChildId!]
        : null;
    if (project != null && edgeChild != null) {
      return _buildEdgeContextBar(context, project, edgeChild);
    }

    final selectedNode = controller.selectedNode;
    if (selectedNode != null) {
      return _buildNodeThumbBar(context, selectedNode);
    }
    return _buildBrowseThumbBar(context, project);
  }
}

class _ThumbActionChip extends StatelessWidget {
  const _ThumbActionChip({
    super.key,
    this.icon,
    this.iconWidget,
    required this.label,
    required this.onTap,
    this.primary = false,
    this.badgeDot = false,
  }) : assert(icon != null || iconWidget != null);

  final AetherIconName? icon;
  final Widget? iconWidget;
  final String label;
  final VoidCallback onTap;
  final bool primary;
  final bool badgeDot;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final fg = primary ? colors.primary : colors.onSurface;
    final bg = primary
        ? colors.primaryContainer.withValues(alpha: 0.72)
        : Colors.transparent;

    return Semantics(
      button: true,
      label: label,
      child: AetherTouchHitArea(
        minHitSize: 44,
        hapticStyle: AetherHapticStyle.selection,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minWidth: 52, minHeight: 42),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  iconWidget ?? AetherIcon(icon, size: 18, color: fg),
                  if (badgeDot)
                    Positioned(
                      right: -4,
                      top: -2,
                      child: Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: colors.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: primary ? FontWeight.w600 : FontWeight.w500,
                  color: primary ? colors.onPrimaryContainer : colors.onSurfaceVariant,
                  height: 1.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
