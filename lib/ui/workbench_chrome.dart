import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:aether_window/aether_window.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/mind_map_canvas.dart';
import '../models/mind_map_project.dart';
import '../services/app_release_update_service.dart';
import '../services/github_oauth_helper.dart';
import '../services/github_sync_service.dart';
import '../services/web_update_service.dart';
import '../state/mind_map_controller.dart';
import 'exmind_brand_mark.dart';
import 'exmind_glyphs.dart';
import 'exmind_tooltip.dart';
import 'outline_editor_view.dart';
import 'sync_conflict_audit_dialog.dart';

/// 采用 GitHub 冲突中的云端版本并弹出结果提示。
Future<void> acceptGitHubRemoteConflictWithToast(
  BuildContext context,
  MindMapController controller,
) async {
  final ok = await controller.acceptRemoteConflictVersion();
  if (!context.mounted || !ok) return;
  AetherToastManager.of(context).show(
    '已采用云端最新版本',
    tone: AetherFeedbackTone.success,
  );
}

/// 强制以本地版本覆盖 GitHub 云端冲突并弹出结果提示。
Future<void> forcePushGitHubConflictWithToast(
  BuildContext context,
  MindMapController controller,
) async {
  final res = await controller.pushActiveProjectToGitHub(forceOverwrite: true);
  if (!context.mounted) return;
  AetherToastManager.of(context).show(
    res.message,
    tone: res.outcome == GitHubPushOutcome.synced
        ? AetherFeedbackTone.success
        : AetherFeedbackTone.danger,
  );
}

/// 保留两份解决冲突（本地另存副本，原项目采用云端版本）。
Future<void> resolveGitHubConflictKeepBothWithToast(
  BuildContext context,
  MindMapController controller,
) async {
  final backupName = await controller.resolveConflictKeepBoth();
  if (!context.mounted || backupName == null) return;
  AetherToastManager.of(context).show(
    '已保留本地副本「$backupName」，原项目已更新为云端版本',
    tone: AetherFeedbackTone.success,
  );
}

/// 从 GitHub 拉取全部项目并统一处理并发保护、冲突/备份摘要与错误提示。
Future<void> pullGitHubProjectsWithToast(
  BuildContext context,
  MindMapController controller, {
  bool forceFullPull = false,
}) async {
  if (controller.isSyncingGitHub) {
    AetherToastManager.of(context).show(
      '正在同步中，请稍候',
      tone: AetherFeedbackTone.info,
    );
    return;
  }
  try {
    final count = await controller.pullProjectsFromGitHub(
      forceFullPull: forceFullPull,
    );
    if (!context.mounted) return;
    final msg = controller.githubSyncConfig.lastSyncMessage ??
        (count > 0
            ? (forceFullPull
                ? '已从 GitHub 强制全量拉取 $count 个项目'
                : '已从 GitHub 拉取 $count 个项目')
            : '云端导图已是最新状态');
    AetherToastManager.of(context).show(
      msg,
      tone: controller.hasPendingSyncConflict
          ? AetherFeedbackTone.warning
          : AetherFeedbackTone.success,
    );
  } catch (e) {
    if (!context.mounted) return;
    AetherToastManager.of(context).show(
      '拉取失败：$e',
      tone: AetherFeedbackTone.danger,
    );
  }
}

/// GitHub 同步 SHA 冲突处理提示卡片（复用在设置页宽/窄布局）。
class GitHubSyncConflictBanner extends StatelessWidget {
  const GitHubSyncConflictBanner({
    super.key,
    required this.controller,
    required this.conflict,
    required this.compact,
  });

  final MindMapController controller;
  final GitHubPushResult conflict;
  final bool compact;

  List<Widget> _buildActions(BuildContext context) {
    return <Widget>[
      AetherButton(
        key: const ValueKey('gh_inspect_conflict_btn'),
        label: '查看冲突差异',
        variant: AetherButtonVariant.filled,
        size: AetherControlSize.small,
        onPressed: () => unawaited(
          showSyncConflictAuditDialog(
            context,
            controller: controller,
            initialTab: 0,
          ),
        ),
      ),
      if (conflict.remoteProject != null)
        AetherButton(
          key: const ValueKey('gh_accept_remote_btn'),
          label: '采用云端版本',
          variant: AetherButtonVariant.tonal,
          size: AetherControlSize.small,
          onPressed: () =>
              unawaited(acceptGitHubRemoteConflictWithToast(context, controller)),
        ),
      AetherButton(
        key: const ValueKey('gh_force_push_btn'),
        label: '强制以本地覆盖云端',
        variant: AetherButtonVariant.outlined,
        tone: AetherTone.danger,
        size: AetherControlSize.small,
        onPressed: () =>
            unawaited(forcePushGitHubConflictWithToast(context, controller)),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final actions = _buildActions(context);
    if (compact) {
      return Column(
        key: const ValueKey('gh_conflict_card'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AetherInlineAlert(
            tone: AetherFeedbackTone.warning,
            title: '检测到云端版本冲突 (SHA 不一致)',
            message: conflict.message,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: actions,
          ),
        ],
      );
    }
    return AetherInlineAlert(
      key: const ValueKey('gh_conflict_card'),
      tone: AetherFeedbackTone.warning,
      title: '检测到云端版本冲突 (SHA 不一致)',
      message: conflict.message,
      action: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        spacing: 6,
        children: actions,
      ),
    );
  }
}

/// 左上角主应用级联菜单的操作回调与当前视图状态快照。
class WorkbenchMainMenuCallbacks {
  const WorkbenchMainMenuCallbacks({
    required this.immersiveMode,
    required this.showLeftSidebar,
    required this.showTodoSidebar,
    required this.showInspector,
    required this.showMinimap,
    required this.isDrilledDown,
    required this.onAddSheet,
    required this.onSplitBranchToNewSheet,
    required this.onCut,
    required this.onCopy,
    required this.onPaste,
    required this.onDuplicateSelected,
    required this.onRemoveKeepingChildren,
    required this.onDeleteSelected,
    required this.onCopyStyle,
    required this.onPasteStyle,
    required this.onResetStyle,
    required this.onCenterRoot,
    required this.onSelectAll,
    required this.onExpandAll,
    required this.onCollapseToLevelOne,
    required this.onAlignSelected,
    required this.onOpenFind,
    required this.onInsertChild,
    required this.onInsertSiblingBelow,
    required this.onInsertSiblingAbove,
    required this.onInsertParent,
    required this.onInsertFloating,
    required this.onInsertImage,
    required this.onInsertFile,
    required this.onInsertFromTemplate,
    required this.onAddRelationship,
    required this.onAddBoundary,
    required this.onAddSummary,
    required this.onZoomIn,
    required this.onZoomOut,
    required this.onResetZoom,
    required this.onFitToScreen,
    required this.onToggleImmersiveMode,
    required this.onToggleFocusBranchMode,
    required this.onToggleDrillDown,
    required this.onToggleTodoSidebar,
    required this.onToggleInspector,
    required this.onToggleMinimap,
    required this.onOpenSettings,
    required this.onSignOutCloudSync,
    required this.onCheckForUpdate,
    required this.onOpenShortcuts,
    required this.onOpenAbout,
    this.onOpenHome,
    this.onOpenOnboarding,
    this.onStartTutorialProject,
    this.onShareProject,
    this.onOpenSharedLink,
    this.onOpenShareLinksManager,
  });

  final bool immersiveMode;
  final bool showLeftSidebar;
  final bool showTodoSidebar;
  final bool showInspector;
  final bool showMinimap;
  final bool isDrilledDown;

  final VoidCallback onAddSheet;
  final VoidCallback onSplitBranchToNewSheet;
  final VoidCallback onCut;
  final VoidCallback onCopy;
  final VoidCallback onPaste;
  final VoidCallback onDuplicateSelected;
  final VoidCallback onRemoveKeepingChildren;
  final VoidCallback onDeleteSelected;
  final VoidCallback onCopyStyle;
  final VoidCallback onPasteStyle;
  final VoidCallback onResetStyle;
  final VoidCallback onCenterRoot;
  final VoidCallback onSelectAll;
  final VoidCallback onExpandAll;
  final VoidCallback onCollapseToLevelOne;
  final ValueChanged<NodeAlignment> onAlignSelected;
  final VoidCallback onOpenFind;
  final VoidCallback onInsertChild;
  final VoidCallback onInsertSiblingBelow;
  final VoidCallback onInsertSiblingAbove;
  final VoidCallback onInsertParent;
  final VoidCallback onInsertFloating;
  final VoidCallback onInsertImage;
  final VoidCallback onInsertFile;
  final VoidCallback onInsertFromTemplate;
  final VoidCallback onAddRelationship;
  final VoidCallback onAddBoundary;
  final VoidCallback onAddSummary;
  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;
  final VoidCallback onResetZoom;
  final VoidCallback onFitToScreen;
  final VoidCallback onToggleImmersiveMode;
  final VoidCallback onToggleFocusBranchMode;
  final VoidCallback onToggleDrillDown;
  final VoidCallback onToggleTodoSidebar;
  final VoidCallback onToggleInspector;
  final VoidCallback onToggleMinimap;
  final VoidCallback onOpenSettings;
  final VoidCallback onSignOutCloudSync;
  final VoidCallback onCheckForUpdate;
  final VoidCallback onOpenShortcuts;
  final VoidCallback onOpenAbout;
  final VoidCallback? onOpenHome;
  final VoidCallback? onOpenOnboarding;
  final VoidCallback? onStartTutorialProject;
  final VoidCallback? onShareProject;
  final VoidCallback? onOpenSharedLink;
  final VoidCallback? onOpenShareLinksManager;
}

/// 顶部左侧主菜单、全局导航开关、项目切换与本地保存状态胶囊。
class WorkbenchLeftHeaderPill extends StatelessWidget {
  const WorkbenchLeftHeaderPill({
    super.key,
    required this.controller,
    required this.showLeftSidebar,
    required this.runningHarnessCount,
    required this.onToggleLeftSidebar,
    required this.onProjectMenuChanged,
    required this.onCreateProject,
    required this.onAiGenerateProject,
    required this.onImportExport,
    required this.onRenameProject,
    required this.onDeleteProject,
    required this.onOpenGitHubAuth,
    required this.onOpenCloudSyncSettings,
    this.onOpenHome,
    this.onShareProject,
    this.onOpenSharedLink,
    this.onOpenShareLinksManager,
    this.homeButtonKey,
    this.mainMenu,
    this.compact = false,
    this.ultraCompact = false,
    this.hideHomeInUltraCompact = false,
  });

  final MindMapController controller;
  final bool showLeftSidebar;
  final int runningHarnessCount;
  final VoidCallback onToggleLeftSidebar;
  final ValueChanged<bool> onProjectMenuChanged;
  final VoidCallback onCreateProject;
  final VoidCallback onAiGenerateProject;
  final VoidCallback onImportExport;
  final VoidCallback onRenameProject;
  final VoidCallback onDeleteProject;
  final VoidCallback onOpenGitHubAuth;
  final VoidCallback onOpenCloudSyncSettings;
  final VoidCallback? onOpenHome;
  final VoidCallback? onShareProject;
  final VoidCallback? onOpenSharedLink;
  final VoidCallback? onOpenShareLinksManager;
  final GlobalKey? homeButtonKey;
  final WorkbenchMainMenuCallbacks? mainMenu;
  final bool compact;
  final bool ultraCompact;
  final bool hideHomeInUltraCompact;

  List<AetherMenuEntry> _buildMainMenuEntries(
    WorkbenchMainMenuCallbacks menu,
    MindMapProject? activeProject,
  ) {
    final selected = controller.selectedNode;
    final hasSelection = selected != null;
    final isNonRoot = hasSelection && !selected.isRoot;
    final selectedCount = controller.selectedCount;
    final canAlign = selectedCount >= 2;
    final canDistribute = selectedCount >= 3;
    final gh = controller.githubSyncConfig;
    final cloudConnected = gh.enabled && gh.isConfigured;

    return <AetherMenuEntry>[
      AetherMenuItem(
        '撤销',
        icon: AetherIcons.undo,
        shortcut: 'Ctrl+Z',
        onPressed: controller.canUndo ? controller.undo : null,
      ),
      AetherMenuItem(
        '重做',
        icon: AetherIcons.redo,
        shortcut: 'Ctrl+Y',
        onPressed: controller.canRedo ? controller.redo : null,
      ),
      const AetherMenuSeparator(),
      if (menu.onOpenHome != null)
        AetherMenuItem(
          '打开主页',
          icon: AetherIcons.home,
          shortcut: 'Ctrl+H',
          onPressed: menu.onOpenHome,
        ),
      AetherMenuItem(
        '新建项目',
        icon: AetherIcons.createNewFolder,
        shortcut: 'Ctrl+N',
        onPressed: onCreateProject,
      ),
      AetherMenuItem(
        '导入与导出...',
        icon: AetherIcons.importExport,
        shortcut: 'Ctrl+Shift+E',
        onPressed: onImportExport,
      ),
      if (menu.onShareProject != null)
        AetherMenuItem(
          '在线分享导图...',
          icon: AetherIcons.link,
          onPressed: activeProject != null ? menu.onShareProject : null,
        ),
      if (menu.onOpenSharedLink != null)
        AetherMenuItem(
          '打开分享链接...',
          icon: AetherIcons.openInNew,
          onPressed: menu.onOpenSharedLink,
        ),
      if (menu.onOpenShareLinksManager != null)
        AetherMenuItem(
          controller.activeShareLinkCount > 0
              ? '管理已生成链接 (${controller.activeShareLinkCount})...'
              : '管理已生成链接...',
          icon: AetherIcons.history,
          onPressed: menu.onOpenShareLinksManager,
        ),
      AetherMenuItem(
        '偏好设置',
        icon: AetherIcons.settings,
        shortcut: 'Ctrl+,',
        onPressed: menu.onOpenSettings,
      ),
      const AetherMenuSeparator(),
      AetherMenuItem(
        '项目',
        icon: AetherIcons.folder,
        submenu: <AetherMenuEntry>[
          if (menu.onOpenHome != null)
            AetherMenuItem(
              '项目管理主页',
              icon: AetherIcons.home,
              shortcut: 'Ctrl+H',
              onPressed: menu.onOpenHome,
            ),
          AetherMenuItem(
            '新建项目',
            icon: AetherIcons.createNewFolder,
            shortcut: 'Ctrl+N',
            onPressed: onCreateProject,
          ),
          AetherMenuItem(
            'AI 一句话生成导图',
            icon: AetherIcons.autoAwesome,
            onPressed: onAiGenerateProject,
          ),
          AetherMenuItem(
            '新建子画布',
            icon: AetherIcons.add,
            onPressed: activeProject != null ? menu.onAddSheet : null,
          ),
          const AetherMenuSeparator(),
          AetherMenuItem(
            '最近打开',
            icon: AetherIcons.history,
            submenu: <AetherMenuEntry>[
              for (final p in controller.projects)
                AetherMenuItem(
                  '${p.name} (${p.nodeCount})',
                  checked: activeProject?.id == p.id,
                  onPressed: () => controller.switchProject(p.id),
                ),
            ],
          ),
          const AetherMenuSeparator(),
          AetherMenuItem(
            '导入导出...',
            icon: AetherIcons.importExport,
            shortcut: 'Ctrl+Shift+E',
            onPressed: onImportExport,
          ),
          AetherMenuItem(
            '重命名当前项目',
            icon: AetherIcons.edit,
            onPressed: activeProject != null ? onRenameProject : null,
          ),
          AetherMenuItem(
            '删除当前项目',
            icon: AetherIcons.delete,
            destructive: true,
            onPressed: activeProject != null ? onDeleteProject : null,
          ),
        ],
      ),
      AetherMenuItem(
        '编辑',
        icon: AetherIcons.edit,
        submenu: <AetherMenuEntry>[
          AetherMenuItem(
            '撤销',
            icon: AetherIcons.undo,
            shortcut: 'Ctrl+Z',
            onPressed: controller.canUndo ? controller.undo : null,
          ),
          AetherMenuItem(
            '重做',
            icon: AetherIcons.redo,
            shortcut: 'Ctrl+Y',
            onPressed: controller.canRedo ? controller.redo : null,
          ),
          const AetherMenuSeparator(),
          AetherMenuItem(
            '剪切',
            icon: AetherIcons.contentCut,
            shortcut: 'Ctrl+X',
            onPressed: isNonRoot ? menu.onCut : null,
          ),
          AetherMenuItem(
            '复制',
            icon: AetherIcons.contentCopy,
            shortcut: 'Ctrl+C',
            onPressed: hasSelection ? menu.onCopy : null,
          ),
          AetherMenuItem(
            '粘贴',
            icon: AetherIcons.contentPaste,
            shortcut: 'Ctrl+V',
            onPressed: menu.onPaste,
          ),
          AetherMenuItem(
            '克隆副本',
            icon: AetherIcons.contentCopy,
            shortcut: 'Ctrl+D',
            onPressed: isNonRoot ? menu.onDuplicateSelected : null,
          ),
          AetherMenuItem(
            '仅移除当前节点',
            iconWidget: const ExMindGlyphIcon(ExMindGlyph.removeKeepChildren),
            shortcut: 'Ctrl+Backspace',
            destructive: true,
            onPressed: isNonRoot ? menu.onRemoveKeepingChildren : null,
          ),
          AetherMenuItem(
            '删除节点及分支',
            icon: AetherIcons.delete,
            shortcut: 'Del',
            destructive: true,
            onPressed: isNonRoot ? menu.onDeleteSelected : null,
          ),
          const AetherMenuSeparator(),
          AetherMenuItem(
            '复制样式',
            icon: AetherIcons.formatPaint,
            shortcut: 'Ctrl+Alt+C',
            onPressed: hasSelection ? menu.onCopyStyle : null,
          ),
          AetherMenuItem(
            '粘贴样式',
            icon: AetherIcons.contentPaste,
            shortcut: 'Ctrl+Alt+V',
            onPressed: hasSelection && controller.hasCopiedNodeStyle
                ? menu.onPasteStyle
                : null,
          ),
          AetherMenuItem(
            '重设样式',
            icon: AetherIcons.restartAlt,
            shortcut: 'Ctrl+Shift+Space',
            onPressed: hasSelection ? menu.onResetStyle : null,
          ),
          const AetherMenuSeparator(),
          AetherMenuItem(
            '回到核心节点',
            icon: AetherIcons.myLocation,
            shortcut: 'Ctrl+R',
            onPressed: activeProject != null ? menu.onCenterRoot : null,
          ),
          AetherMenuItem(
            '全选可见节点',
            icon: AetherIcons.selectAll,
            shortcut: 'Ctrl+A',
            onPressed: activeProject != null ? menu.onSelectAll : null,
          ),
          AetherMenuItem(
            '展开全部分支',
            icon: AetherIcons.unfoldMore,
            shortcut: 'Alt+Shift+A',
            onPressed: activeProject != null ? menu.onExpandAll : null,
          ),
          AetherMenuItem(
            '收起全部二级分支',
            icon: AetherIcons.unfoldLess,
            shortcut: 'Ctrl+Alt+/',
            onPressed: activeProject != null ? menu.onCollapseToLevelOne : null,
          ),
          const AetherMenuSeparator(),
          AetherMenuItem(
            '对齐与分布',
            icon: AetherIcons.alignHorizontalLeft,
            submenu: <AetherMenuEntry>[
              AetherMenuItem(
                '左对齐',
                icon: AetherIcons.alignHorizontalLeft,
                onPressed: canAlign
                    ? () => menu.onAlignSelected(NodeAlignment.left)
                    : null,
              ),
              AetherMenuItem(
                '水平居中',
                icon: AetherIcons.alignHorizontalCenter,
                onPressed: canAlign
                    ? () => menu.onAlignSelected(NodeAlignment.centerX)
                    : null,
              ),
              AetherMenuItem(
                '右对齐',
                icon: AetherIcons.alignHorizontalRight,
                onPressed: canAlign
                    ? () => menu.onAlignSelected(NodeAlignment.right)
                    : null,
              ),
              const AetherMenuSeparator(),
              AetherMenuItem(
                '顶对齐',
                icon: AetherIcons.alignVerticalTop,
                onPressed: canAlign
                    ? () => menu.onAlignSelected(NodeAlignment.top)
                    : null,
              ),
              AetherMenuItem(
                '垂直居中',
                icon: AetherIcons.alignVerticalCenter,
                onPressed: canAlign
                    ? () => menu.onAlignSelected(NodeAlignment.centerY)
                    : null,
              ),
              AetherMenuItem(
                '底对齐',
                icon: AetherIcons.alignVerticalBottom,
                onPressed: canAlign
                    ? () => menu.onAlignSelected(NodeAlignment.bottom)
                    : null,
              ),
              const AetherMenuSeparator(),
              AetherMenuItem(
                '水平等距分布',
                icon: AetherIcons.horizontalDistribute,
                onPressed: canDistribute
                    ? () =>
                        menu.onAlignSelected(NodeAlignment.distributeHorizontal)
                    : null,
              ),
              AetherMenuItem(
                '垂直等距分布',
                icon: AetherIcons.verticalDistribute,
                onPressed: canDistribute
                    ? () =>
                        menu.onAlignSelected(NodeAlignment.distributeVertical)
                    : null,
              ),
            ],
          ),
          AetherMenuItem(
            '查找与替换',
            icon: AetherIcons.findReplace,
            shortcut: 'Ctrl+F',
            onPressed: menu.onOpenFind,
          ),
        ],
      ),
      AetherMenuItem(
        '插入',
        icon: AetherIcons.addBox,
        submenu: <AetherMenuEntry>[
          AetherMenuItem(
            '新增子节点',
            iconWidget: const ExMindGlyphIcon(ExMindGlyph.addChildNode),
            shortcut: 'Tab',
            onPressed: hasSelection ? menu.onInsertChild : null,
          ),
          AetherMenuItem(
            '下方新增同级节点',
            iconWidget: const ExMindGlyphIcon(ExMindGlyph.addSiblingBelow),
            shortcut: 'Enter',
            onPressed: isNonRoot ? menu.onInsertSiblingBelow : null,
          ),
          AetherMenuItem(
            '上方新增同级节点',
            iconWidget: const ExMindGlyphIcon(ExMindGlyph.addSiblingAbove),
            shortcut: 'Shift+Enter',
            onPressed: isNonRoot ? menu.onInsertSiblingAbove : null,
          ),
          AetherMenuItem(
            '包裹父节点',
            iconWidget: const ExMindGlyphIcon(ExMindGlyph.insertParentNode),
            shortcut: 'Shift+Tab',
            onPressed: isNonRoot ? menu.onInsertParent : null,
          ),
          AetherMenuItem(
            '新建自由节点',
            iconWidget: const ExMindGlyphIcon(ExMindGlyph.addFloatingNode),
            onPressed: activeProject != null ? menu.onInsertFloating : null,
          ),
          const AetherMenuSeparator(),
          AetherMenuItem(
            '插入图片节点...',
            icon: AetherIcons.image,
            onPressed: activeProject != null ? menu.onInsertImage : null,
          ),
          AetherMenuItem(
            '插入文件节点...',
            icon: AetherIcons.attachFile,
            onPressed: activeProject != null ? menu.onInsertFile : null,
          ),
          AetherMenuItem(
            '从模板插入...',
            icon: AetherIcons.dashboardCustomize,
            shortcut: 'Ctrl+Shift+N',
            onPressed: activeProject != null ? menu.onInsertFromTemplate : null,
          ),
          const AetherMenuSeparator(),
          AetherMenuItem(
            '添加跨分支联系',
            iconWidget: const ExMindGlyphIcon(ExMindGlyph.nodeRelationship),
            shortcut: 'Ctrl+Shift+R',
            onPressed: hasSelection ? menu.onAddRelationship : null,
          ),
          AetherMenuItem(
            '添加外框分组',
            iconWidget: const ExMindGlyphIcon(ExMindGlyph.nodeBoundary),
            shortcut: 'Ctrl+Shift+B',
            onPressed: hasSelection ? menu.onAddBoundary : null,
          ),
          AetherMenuItem(
            '添加分支概要',
            iconWidget: const ExMindGlyphIcon(ExMindGlyph.branchSummary),
            shortcut: 'Ctrl+Shift+S',
            onPressed: isNonRoot ? menu.onAddSummary : null,
          ),
          const AetherMenuSeparator(),
          AetherMenuItem(
            '新建子画布',
            icon: AetherIcons.add,
            onPressed: activeProject != null ? menu.onAddSheet : null,
          ),
          AetherMenuItem(
            '拆分为独立子图',
            iconWidget: const ExMindGlyphIcon(ExMindGlyph.splitBranchSheet),
            onPressed: isNonRoot ? menu.onSplitBranchToNewSheet : null,
          ),
        ],
      ),
      AetherMenuItem(
        '视图',
        icon: AetherIcons.visibility,
        submenu: <AetherMenuEntry>[
          AetherMenuItem(
            '放大视图',
            icon: AetherIcons.zoomIn,
            shortcut: 'Ctrl++',
            onPressed: menu.onZoomIn,
          ),
          AetherMenuItem(
            '缩小视图',
            icon: AetherIcons.zoomOut,
            shortcut: 'Ctrl+-',
            onPressed: menu.onZoomOut,
          ),
          AetherMenuItem(
            '恢复 100% 视图',
            icon: AetherIcons.restartAlt,
            shortcut: 'Ctrl+1',
            onPressed: menu.onResetZoom,
          ),
          AetherMenuItem(
            '适应屏幕居中',
            icon: AetherIcons.fitScreen,
            shortcut: 'Ctrl+0',
            onPressed: menu.onFitToScreen,
          ),
          const AetherMenuSeparator(),
          AetherMenuItem(
            '沉浸画布模式',
            icon: AetherIcons.fullscreen,
            shortcut: 'Ctrl+Alt+F',
            checked: menu.immersiveMode,
            onPressed: menu.onToggleImmersiveMode,
          ),
          AetherMenuItem(
            '分支专注模式',
            iconWidget: const ExMindGlyphIcon(ExMindGlyph.focusBranch),
            checked: controller.isFocusBranchMode,
            onPressed: menu.onToggleFocusBranchMode,
          ),
          AetherMenuItem(
            menu.isDrilledDown ? '退出分支聚焦' : '仅聚焦当前分支',
            iconWidget: const ExMindGlyphIcon(ExMindGlyph.drillDownBranch),
            shortcut: 'Ctrl+Shift+F',
            checked: menu.isDrilledDown,
            onPressed: (menu.isDrilledDown || isNonRoot)
                ? menu.onToggleDrillDown
                : null,
          ),
          const AetherMenuSeparator(),
          AetherMenuItem(
            '左侧全局导航栏',
            icon: AetherIcons.dockToLeft,
            shortcut: 'Ctrl+\\',
            checked: menu.showLeftSidebar,
            onPressed: onToggleLeftSidebar,
          ),
          AetherMenuItem(
            '项目待办悬浮栏',
            icon: AetherIcons.taskAlt,
            shortcut: 'Ctrl+Shift+T',
            checked: menu.showTodoSidebar,
            onPressed: menu.onToggleTodoSidebar,
          ),
          AetherMenuItem(
            '右侧检视面板',
            icon: AetherIcons.dockToRight,
            shortcut: 'Ctrl+Shift+\\',
            checked: menu.showInspector,
            onPressed: menu.onToggleInspector,
          ),
          AetherMenuItem(
            '画布小地图',
            iconWidget: const ExMindGlyphIcon(ExMindGlyph.canvasMinimap),
            shortcut: 'Ctrl+M',
            checked: menu.showMinimap,
            onPressed: menu.onToggleMinimap,
          ),
        ],
      ),
      AetherMenuItem(
        '帮助',
        icon: AetherIcons.help,
        submenu: <AetherMenuEntry>[
          if (cloudConnected) ...[
            AetherMenuSectionHeader('云账号 · ${gh.repoFullName}'),
            AetherMenuItem(
              '云端同步设置...',
              icon: AetherIcons.cloudSync,
              onPressed: onOpenCloudSyncSettings,
            ),
            AetherMenuItem(
              '退出云同步账号',
              icon: AetherIcons.logout,
              destructive: true,
              onPressed: menu.onSignOutCloudSync,
            ),
          ] else
            AetherMenuItem(
              '登录 GitHub 云同步...',
              icon: AetherIcons.login,
              onPressed: onOpenGitHubAuth,
            ),
          const AetherMenuSeparator(),
          AetherMenuItem(
            '检查版本更新',
            icon: AetherIcons.refresh,
            onPressed: menu.onCheckForUpdate,
          ),
          if (menu.onStartTutorialProject != null)
            AetherMenuItem(
              '打开上手示例导图',
              icon: AetherIcons.lightbulb,
              onPressed: menu.onStartTutorialProject,
            ),
          if (menu.onOpenOnboarding != null)
            AetherMenuItem(
              '新手引导与 AI 接入',
              icon: AetherIcons.help,
              onPressed: menu.onOpenOnboarding,
            ),
          AetherMenuItem(
            '快捷键一览',
            icon: AetherIcons.keyboard,
            shortcut: 'Ctrl+Shift+/',
            onPressed: menu.onOpenShortcuts,
          ),
          const AetherMenuSeparator(),
          AetherMenuItem(
            '关于 ExMind',
            icon: AetherIcons.info,
            onPressed: menu.onOpenAbout,
          ),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final activeProject = controller.activeProject;
    final m = AetherTheme.metricsOf(context);
    final isTouch = m.density == AetherDensity.touch;
    final isCompactDensity = m.density == AetherDensity.compact;

    return AetherFloatingBar(
      pill: false,
      elevation: 1,
      spacing: 0,
      padding: EdgeInsets.symmetric(horizontal: ultraCompact ? 4 : 6),
      children: [
        if (mainMenu != null) ...[
          _WorkbenchBrandMenu(
            items: _buildMainMenuEntries(mainMenu!, activeProject),
            showWordmark: !compact && !ultraCompact,
            onChanged: onProjectMenuChanged,
          ),
          if (ultraCompact)
            const SizedBox(width: 2)
          else
            const WorkbenchToolbarDivider(horizontalPadding: 4),
        ] else if (!ultraCompact) ...[
          const SizedBox(width: 4),
          ExMindBrandMark(size: isTouch ? 20 : (isCompactDensity ? 15 : 17)),
          if (!compact) ...[
            const SizedBox(width: 6),
            Text(
              'ExMind',
              style: TextStyle(
                fontSize: isTouch ? 13.5 : 12.5,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
                color: AetherTheme.colorsOf(context).onSurface,
              ),
            ),
          ],
          const SizedBox(width: 4),
        ],
        if (onOpenHome != null && !(ultraCompact && hideHomeInUltraCompact)) ...[
          KeyedSubtree(
            key: homeButtonKey,
            child: WorkbenchToolbarIconButton(
              key: const ValueKey('open_home_page_btn'),
              icon: AetherIcons.home,
              semanticLabel: '项目主页',
              tooltip: '打开项目主页 (Ctrl+H)',
              onPressed: onOpenHome!,
            ),
          ),
          const SizedBox(width: 2),
        ],
        Stack(
          clipBehavior: Clip.none,
          children: [
            WorkbenchToolbarIconButton(
              key: const ValueKey('toggle_left_sidebar_btn'),
              icon: AetherIcons.dockToLeft,
              semanticLabel:
                  showLeftSidebar ? '收起左侧全局导航栏' : '展开左侧全局导航栏',
              tooltip: showLeftSidebar
                  ? '收起左侧全局导航栏 (Ctrl+\\)'
                  : '展开左侧全局导航栏：大纲 / AI 监视 / 资料 (Ctrl+\\)',
              selected: showLeftSidebar,
              onPressed: onToggleLeftSidebar,
            ),
            if (runningHarnessCount > 0 && !showLeftSidebar)
              Positioned(
                right: 2,
                top: 2,
                child: IgnorePointer(
                  child: Container(
                    width: 6.5,
                    height: 6.5,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color(0xFF10B981),
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (activeProject != null && !ultraCompact) ...[
          const WorkbenchToolbarDivider(),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: compact
                  ? (isTouch ? 108 : 104)
                  : (isTouch ? 124 : 116),
            ),
            child: AetherMenu(
              onChanged: onProjectMenuChanged,
              width: 256,
              adaptToMobileSheet: true,
              items: [
                if (onOpenHome != null) ...[
                  AetherMenuItem(
                    '全部项目（打开主页）',
                    icon: AetherIcons.home,
                    shortcut: 'Ctrl+H',
                    onPressed: onOpenHome,
                  ),
                  const AetherMenuSeparator(),
                ],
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
                  '导入 / 导出...',
                  icon: AetherIcons.importExport,
                  shortcut: 'Ctrl+Shift+E',
                  onPressed: onImportExport,
                ),
                if (onShareProject != null)
                  AetherMenuItem(
                    '在线分享当前导图...',
                    icon: AetherIcons.link,
                    onPressed: onShareProject,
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
        if (!ultraCompact) const SizedBox(width: 2),
        ExMindTooltip(
          message: controller.lastSaveError != null
              ? '保存失败：${controller.lastSaveError}\n点击重试保存'
              : (controller.storageDescription.isEmpty
                  ? '本地自动保存中'
                  : '纯本地模式（${controller.storageDescription}）'),
          child: controller.lastSaveError != null
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(left: 5),
                      child: AetherBadge(
                        dot: true,
                        bordered: false,
                        tone: AetherTone.danger,
                      ),
                    ),
                    AetherButton(
                      label: '重试',
                      variant: AetherButtonVariant.text,
                      tone: AetherTone.danger,
                      size: AetherControlSize.small,
                      pill: false,
                      magneticHover: false,
                      onPressed: () async {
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
                      },
                    ),
                  ],
                )
              : Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 4,
                  ),
                  child: ValueListenableBuilder<bool>(
                    valueListenable: controller.isSavingListenable,
                    builder: (context, isSaving, _) => AetherBadge(
                      dot: true,
                      bordered: false,
                      tone: isSaving
                          ? AetherTone.warning
                          : AetherTone.success,
                    ),
                  ),
                ),
        ),
        WorkbenchToolbarDivider(horizontalPadding: ultraCompact ? 2 : 5),
        _TopBarGitHubSyncBadge(
          controller: controller,
          compact: compact || ultraCompact,
          onMenuChanged: onProjectMenuChanged,
          onOpenGitHubAuth: onOpenGitHubAuth,
          onOpenCloudSyncSettings: onOpenCloudSyncSettings,
        ),
      ],
    );
  }
}

/// 顶部栏右侧的 GitHub 云端同步状态胶囊：
/// - 未登录/未配置：展示紧凑云图标，点击直接弹出 GitHub OAuth 登录与自动建库向导；
/// - 同步中：展示 AetherBusyIndicator；
/// - 存在冲突：展示警示徽标，点击一键选择采用云端或覆盖云端；
/// - 已连接：展示同步状态，点击弹出推送/拉取/打开仓库/切换账号菜单。
class _TopBarGitHubSyncBadge extends StatefulWidget {
  const _TopBarGitHubSyncBadge({
    required this.controller,
    required this.onMenuChanged,
    required this.onOpenGitHubAuth,
    required this.onOpenCloudSyncSettings,
    this.compact = false,
  });

  final MindMapController controller;
  final ValueChanged<bool> onMenuChanged;
  final VoidCallback onOpenGitHubAuth;
  final VoidCallback onOpenCloudSyncSettings;
  final bool compact;

  @override
  State<_TopBarGitHubSyncBadge> createState() => _TopBarGitHubSyncBadgeState();
}

class _TopBarGitHubSyncBadgeState extends State<_TopBarGitHubSyncBadge> {
  late Listenable _statusListenable;

  @override
  void initState() {
    super.initState();
    _statusListenable = Listenable.merge(<Listenable>[
      widget.controller.isSyncingGitHubListenable,
      widget.controller.isSavingListenable,
    ]);
  }

  @override
  void didUpdateWidget(covariant _TopBarGitHubSyncBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _statusListenable = Listenable.merge(<Listenable>[
        widget.controller.isSyncingGitHubListenable,
        widget.controller.isSavingListenable,
      ]);
    }
  }

  String _formatLastSynced(DateTime? dt) {
    if (dt == null) return '尚未同步';
    final local = dt.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '上次同步 $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final compact = widget.compact;
    final onMenuChanged = widget.onMenuChanged;
    final onOpenGitHubAuth = widget.onOpenGitHubAuth;
    final onOpenCloudSyncSettings = widget.onOpenCloudSyncSettings;
    return ListenableBuilder(
      listenable: _statusListenable,
      builder: (context, _) {
        final syncing = controller.isSyncingGitHub;
        final colors = AetherTheme.colorsOf(context);
        final gh = controller.githubSyncConfig;
        final conflict = controller.pendingSyncConflict;
        final connected = gh.enabled && gh.isConfigured;

        if (syncing) {
      if (compact) {
        return ExMindTooltip(
          message: '正在与 GitHub 私有库同步...',
          child: SizedBox.square(
            key: const ValueKey('topbar_github_sync_btn'),
            dimension: AetherTheme.metricsOf(context).smallControlHeight,
            child: Center(
              child: AetherBusyIndicator(size: 13, color: colors.primary),
            ),
          ),
        );
      }
      return ExMindTooltip(
        message: '正在与 GitHub 私有库同步...',
        child: Padding(
          key: const ValueKey('topbar_github_sync_btn'),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AetherBusyIndicator(size: 11.5, color: colors.primary),
              const SizedBox(width: 5),
              Text(
                '同步中',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: colors.primary,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (!connected) {
      return WorkbenchToolbarIconButton(
        key: const ValueKey('topbar_github_sync_btn'),
        icon: AetherIcons.cloudOff,
        semanticLabel: 'GitHub 云端同步',
        tooltip: gh.isConfigured
            ? 'GitHub 云端同步已暂停（点击打开同步设置）'
            : '登录 GitHub 账号自动建私有库同步',
        onPressed:
            gh.isConfigured ? onOpenCloudSyncSettings : onOpenGitHubAuth,
      );
    }

    final hasUnpushed =
        conflict == null && controller.hasUnpushedActiveProjectChanges;
    final tooltipMsg = conflict != null
        ? 'GitHub 同步冲突（${gh.repoFullName}）\n点击查看冲突差异并处理'
        : hasUnpushed
            ? '本地有未同步改动（${gh.repoFullName}）\n将自动防抖推送，也可点击立即同步'
            : 'GitHub 已连接：${gh.repoFullName}\n${_formatLastSynced(gh.lastSyncedAt)}（点击管理同步）';

    return AetherMenu(
      onChanged: onMenuChanged,
      width: 248,
      adaptToMobileSheet: true,
      items: [
        AetherMenuSectionHeader(
          '${gh.repoFullName} · ${_formatLastSynced(gh.lastSyncedAt)}',
        ),
        if (conflict != null) ...[
          AetherMenuItem(
            '查看冲突差异与处理...',
            icon: AetherIcons.warning,
            onPressed: () => unawaited(
              showSyncConflictAuditDialog(
                context,
                controller: controller,
                initialTab: 0,
              ),
            ),
          ),
          if (conflict.remoteProject != null)
            AetherMenuItem(
              '保留两份（推荐）',
              icon: AetherIcons.contentCopy,
              onPressed: () => unawaited(
                resolveGitHubConflictKeepBothWithToast(context, controller),
              ),
            ),
          if (conflict.remoteProject != null)
            AetherMenuItem(
              '采用云端版本（覆盖本地）',
              icon: AetherIcons.cloudDownload,
              onPressed: () => unawaited(
                acceptGitHubRemoteConflictWithToast(context, controller),
              ),
            ),
          AetherMenuItem(
            '覆盖云端版本（保留本地）',
            icon: AetherIcons.cloudUpload,
            destructive: true,
            onPressed: () => unawaited(
              forcePushGitHubConflictWithToast(context, controller),
            ),
          ),
          const AetherMenuSeparator(),
        ],
        AetherMenuItem(
          '立即推送当前项目',
          icon: AetherIcons.cloudUpload,
          onPressed: () async {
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
          },
        ),
        AetherMenuItem(
          '从云端拉取全部项目',
          icon: AetherIcons.cloudDownload,
          onPressed: () =>
              unawaited(pullGitHubProjectsWithToast(context, controller)),
        ),
        AetherMenuItem(
          '强制从云端全量拉取',
          icon: AetherIcons.refresh,
          onPressed: () => unawaited(
            pullGitHubProjectsWithToast(
              context,
              controller,
              forceFullPull: true,
            ),
          ),
        ),
        if (gh.repoWebUri != null &&
            GitHubOAuthHelper.instance.supportsSystemBrowser)
          AetherMenuItem(
            '在浏览器打开 GitHub 仓库',
            icon: AetherIcons.openInNew,
            onPressed: () {
              unawaited(GitHubOAuthHelper.instance.openUrlInBrowser(gh.repoWebUri!));
            },
          ),
        const AetherMenuSeparator(),
        AetherMenuItem(
          '同步审计日志...',
          icon: AetherIcons.history,
          onPressed: () => unawaited(
            showSyncConflictAuditDialog(
              context,
              controller: controller,
              initialTab: conflict != null ? 0 : 1,
            ),
          ),
        ),
        AetherMenuItem(
          '云端同步设置 / 切换账号...',
          icon: AetherIcons.settings,
          onPressed: onOpenCloudSyncSettings,
        ),
      ],
      trigger: (_, open) => compact
          ? WorkbenchToolbarIconButton(
              key: const ValueKey('topbar_github_sync_btn'),
              icon: conflict != null
                  ? AetherIcons.warning
                  : (hasUnpushed
                      ? AetherIcons.cloudUpload
                      : AetherIcons.cloudDone),
              semanticLabel: conflict != null
                  ? 'GitHub 同步冲突'
                  : (hasUnpushed ? '本地有未同步改动' : 'GitHub 已同步'),
              tooltip: tooltipMsg,
              onPressed: open,
            )
          : ExMindTooltip(
              message: tooltipMsg,
              child: AetherTag(
                key: const ValueKey('topbar_github_sync_btn'),
                label: conflict != null
                    ? '冲突'
                    : (hasUnpushed ? '待同步' : '已同步'),
                leadingIcon: conflict != null
                    ? AetherIcons.warning
                    : (hasUnpushed
                        ? AetherIcons.cloudUpload
                        : AetherIcons.cloudDone),
                tone: conflict != null
                    ? AetherTone.warning
                    : (hasUnpushed ? AetherTone.neutral : AetherTone.success),
                size: AetherControlSize.small,
                outlined: conflict == null,
                onPressed: open,
              ),
            ),
    );
      },
    );
  }
}

/// 顶部居中高频导图工具条：使用 AetherFloatingBar 与同心圆角扁平激活态图标按钮。
class WorkbenchCenterToolbarPill extends StatelessWidget {
  const WorkbenchCenterToolbarPill({
    super.key,
    required this.controller,
    required this.onSearch,
    required this.onOpenDetails,
    required this.onOpenAi,
    this.viewMode = WorkbenchViewMode.canvas,
    this.canSplit = true,
    this.compactViewModeSwitcher = false,
    this.onViewModeChanged,
    this.addChildButtonKey,
    this.compact = false,
    this.ultraCompact = false,
  });

  final MindMapController controller;
  final VoidCallback onSearch;
  final VoidCallback onOpenDetails;
  final VoidCallback onOpenAi;
  final WorkbenchViewMode viewMode;
  final bool canSplit;
  final bool compactViewModeSwitcher;
  final ValueChanged<WorkbenchViewMode>? onViewModeChanged;
  final GlobalKey? addChildButtonKey;
  final bool compact;
  final bool ultraCompact;

  Widget _buildViewModeSwitcher() {
    final effectiveMode = (!canSplit && viewMode == WorkbenchViewMode.split)
        ? WorkbenchViewMode.canvas
        : viewMode;
    if (compactViewModeSwitcher) {
      final modeIcon = switch (effectiveMode) {
        WorkbenchViewMode.canvas => AetherIcons.hub,
        WorkbenchViewMode.split => AetherIcons.splitscreen,
        WorkbenchViewMode.outline => AetherIcons.viewList,
      };
      final modeLabel = switch (effectiveMode) {
        WorkbenchViewMode.canvas => '导图视图',
        WorkbenchViewMode.split => '分栏视图',
        WorkbenchViewMode.outline => '大纲视图',
      };
      return AetherMenu(
        width: 176,
        adaptToMobileSheet: true,
        items: [
          const AetherMenuSectionHeader('视图模式'),
          AetherMenuItem(
            '导图视图',
            icon: AetherIcons.hub,
            checked: effectiveMode == WorkbenchViewMode.canvas,
            onPressed: () =>
                onViewModeChanged?.call(WorkbenchViewMode.canvas),
          ),
          if (canSplit)
            AetherMenuItem(
              '分栏视图',
              icon: AetherIcons.splitscreen,
              checked: effectiveMode == WorkbenchViewMode.split,
              onPressed: () =>
                  onViewModeChanged?.call(WorkbenchViewMode.split),
            ),
          AetherMenuItem(
            '大纲视图',
            icon: AetherIcons.viewList,
            checked: effectiveMode == WorkbenchViewMode.outline,
            onPressed: () =>
                onViewModeChanged?.call(WorkbenchViewMode.outline),
          ),
        ],
        trigger: (_, open) => WorkbenchToolbarIconButton(
          key: const ValueKey('view_mode_switcher'),
          icon: modeIcon,
          semanticLabel: '切换视图模式（当前：$modeLabel）',
          tooltip: '视图模式：$modeLabel',
          selected: effectiveMode != WorkbenchViewMode.canvas,
          onPressed: open,
        ),
      );
    }
    return Row(
      key: const ValueKey('view_mode_switcher'),
      mainAxisSize: MainAxisSize.min,
      children: [
        WorkbenchToolbarIconButton(
          key: const ValueKey('view_mode_canvas_btn'),
          icon: AetherIcons.hub,
          semanticLabel: '导图视图',
          tooltip: '导图视图',
          selected: effectiveMode == WorkbenchViewMode.canvas,
          onPressed: () =>
              onViewModeChanged?.call(WorkbenchViewMode.canvas),
        ),
        if (canSplit)
          WorkbenchToolbarIconButton(
            key: const ValueKey('view_mode_split_btn'),
            icon: AetherIcons.splitscreen,
            semanticLabel: '分栏视图',
            tooltip: '分栏视图（大纲 + 导图）',
            selected: effectiveMode == WorkbenchViewMode.split,
            onPressed: () =>
                onViewModeChanged?.call(WorkbenchViewMode.split),
          ),
        WorkbenchToolbarIconButton(
          key: const ValueKey('view_mode_outline_btn'),
          icon: AetherIcons.viewList,
          semanticLabel: '大纲视图',
          tooltip: '全屏大纲视图',
          selected: effectiveMode == WorkbenchViewMode.outline,
          onPressed: () =>
              onViewModeChanged?.call(WorkbenchViewMode.outline),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final selectedNode = controller.selectedNode;
    final hasSelection = selectedNode != null;
    final isNonRoot = hasSelection && !selectedNode.isRoot;
    final hasChildren = hasSelection && selectedNode.hasChildren;
    final hasMeta = hasSelection &&
        (selectedNode.hasNote || selectedNode.attachments.isNotEmpty);
    final isCompactLayout = compact || ultraCompact;

    return AetherFloatingBar(
      pill: false,
      elevation: 1,
      spacing: isCompactLayout ? 1 : 2,
      padding: EdgeInsets.symmetric(horizontal: isCompactLayout ? 3 : 4),
      children: [
        WorkbenchToolbarIconButton(
          icon: AetherIcons.undo,
          semanticLabel: '撤销 (Ctrl+Z)',
          tooltip: '撤销 (Ctrl+Z)',
          disabledTooltip: '撤销 (Ctrl+Z) · 当前无可撤销操作',
          onPressed: controller.canUndo ? controller.undo : null,
        ),
        WorkbenchToolbarIconButton(
          icon: AetherIcons.redo,
          semanticLabel: '重做 (Ctrl+Y)',
          tooltip: '重做 (Ctrl+Y)',
          disabledTooltip: '重做 (Ctrl+Y) · 当前无可重做操作',
          onPressed: controller.canRedo ? controller.redo : null,
        ),
        WorkbenchToolbarDivider(horizontalPadding: isCompactLayout ? 2 : 5),
        KeyedSubtree(
          key: addChildButtonKey,
          child: WorkbenchToolbarIconButton(
            iconWidget: const ExMindGlyphIcon(ExMindGlyph.addChildNode),
            semanticLabel: '新建子节点 (Tab)',
            tooltip: '新建子节点 (Tab)',
            disabledTooltip: '新建子节点 (Tab) · 请先选中一个节点',
            onPressed: hasSelection
                ? () => controller.addChildNode(selectedNode.id)
                : null,
          ),
        ),
        if (!isCompactLayout) ...[
          WorkbenchToolbarIconButton(
            iconWidget: const ExMindGlyphIcon(ExMindGlyph.addSiblingBelow),
            semanticLabel: '新建同级主题 (Enter)',
            tooltip: '新建同级主题 (Enter)',
            disabledTooltip: hasSelection
                ? '新建同级主题 (Enter) · 核心根节点不支持同级主题'
                : '新建同级主题 (Enter) · 请先选中一个分支节点',
            onPressed: isNonRoot
                ? () => controller.addSiblingNode(selectedNode.id)
                : null,
          ),
          WorkbenchToolbarIconButton(
            icon: AetherIcons.stickyNote2,
            semanticLabel: '节点备注与文件附件',
            tooltip: '节点备注与文件附件',
            disabledTooltip: '节点备注与文件附件 · 请先选中一个节点',
            selected: hasMeta,
            onPressed: hasSelection ? onOpenDetails : null,
          ),
          WorkbenchToolbarIconButton(
            icon: selectedNode?.isCollapsed == true
                ? AetherIcons.unfoldMore
                : AetherIcons.unfoldLess,
            semanticLabel:
                selectedNode?.isCollapsed == true ? '展开当前分支' : '折叠当前分支',
            tooltip: selectedNode?.isCollapsed == true ? '展开当前分支' : '折叠当前分支',
            disabledTooltip: hasSelection
                ? '展开 / 折叠分支 · 当前节点尚无子节点'
                : '展开 / 折叠分支 · 请先选中含子节点的分支',
            onPressed: hasChildren
                ? () => controller.toggleCollapse(selectedNode.id)
                : null,
          ),
        ],
        if (!ultraCompact) ...[
          WorkbenchToolbarDivider(horizontalPadding: isCompactLayout ? 2 : 5),
          WorkbenchToolbarIconButton(
            icon: AetherIcons.autoAwesome,
            semanticLabel: 'AI 助手与节点对话',
            tooltip: 'AI 助手：拆解子任务与节点上下文对话',
            disabledTooltip: 'AI 助手 · 请先选中一个节点',
            onPressed: hasSelection ? onOpenAi : null,
          ),
          WorkbenchToolbarIconButton(
            icon: AetherIcons.search,
            semanticLabel: '快捷搜索定位 (Ctrl+K)',
            tooltip: '快捷搜索定位 (Ctrl+K)',
            onPressed: onSearch,
          ),
        ],
        if (onViewModeChanged != null && !isCompactLayout) ...[
          WorkbenchToolbarDivider(
            horizontalPadding: compactViewModeSwitcher ? 2 : 5,
          ),
          _buildViewModeSwitcher(),
        ],
        if (isCompactLayout)
          AetherMenu(
            width: 216,
            adaptToMobileSheet: true,
            items: [
              if (onViewModeChanged != null) ...[
                const AetherMenuSectionHeader('视图模式'),
                AetherMenuItem(
                  '导图视图',
                  icon: AetherIcons.hub,
                  checked: (!canSplit && viewMode == WorkbenchViewMode.split) ||
                      viewMode == WorkbenchViewMode.canvas,
                  onPressed: () =>
                      onViewModeChanged?.call(WorkbenchViewMode.canvas),
                ),
                if (canSplit)
                  AetherMenuItem(
                    '分栏视图',
                    icon: AetherIcons.splitscreen,
                    checked: viewMode == WorkbenchViewMode.split,
                    onPressed: () =>
                        onViewModeChanged?.call(WorkbenchViewMode.split),
                  ),
                AetherMenuItem(
                  '大纲视图',
                  icon: AetherIcons.viewList,
                  checked: viewMode == WorkbenchViewMode.outline,
                  onPressed: () =>
                      onViewModeChanged?.call(WorkbenchViewMode.outline),
                ),
                const AetherMenuSeparator(),
              ],
              AetherMenuItem(
                '新建同级主题',
                icon: AetherIcons.add,
                shortcut: 'Enter',
                onPressed: isNonRoot
                    ? () => controller.addSiblingNode(selectedNode.id)
                    : null,
              ),
              AetherMenuItem(
                '节点备注与文件附件',
                icon: AetherIcons.stickyNote2,
                checked: hasMeta,
                onPressed: hasSelection ? onOpenDetails : null,
              ),
              AetherMenuItem(
                selectedNode?.isCollapsed == true ? '展开当前分支' : '折叠当前分支',
                icon: selectedNode?.isCollapsed == true
                    ? AetherIcons.unfoldMore
                    : AetherIcons.unfoldLess,
                onPressed: hasChildren
                    ? () => controller.toggleCollapse(selectedNode.id)
                    : null,
              ),
              if (ultraCompact) ...[
                const AetherMenuSeparator(),
                AetherMenuItem(
                  'AI 助手与节点对话',
                  icon: AetherIcons.autoAwesome,
                  onPressed: hasSelection ? onOpenAi : null,
                ),
                AetherMenuItem(
                  '快捷搜索定位',
                  icon: AetherIcons.search,
                  shortcut: 'Ctrl+K',
                  onPressed: onSearch,
                ),
              ],
            ],
            trigger: (_, open) => WorkbenchToolbarIconButton(
              key: const ValueKey('center_toolbar_more_btn'),
              icon: AetherIcons.moreHoriz,
              semanticLabel: '更多节点操作',
              tooltip: ultraCompact
                  ? '更多节点操作：同级 / 备注 / 折叠 / AI / 搜索'
                  : '更多节点操作：同级主题 / 备注附件 / 展开折叠',
              onPressed: open,
            ),
          ),
      ],
    );
  }
}

/// 顶部右侧成果汇总、专注模式、主题、设置与检视面板圆形操作按钮组（与主页搜索圆形按钮风格统一）。
class WorkbenchRightHeaderPill extends StatelessWidget {
  const WorkbenchRightHeaderPill({
    super.key,
    required this.controller,
    required this.showInspector,
    required this.onToggleInspector,
    required this.onOpenDeliverablesHub,
    required this.onOpenSettings,
    this.updateService,
    this.onApplyWebUpdate,
    this.compact = false,
    this.ultraCompact = false,
    this.deliverablesButtonKey,
    this.themeButtonKey,
    this.inspectorButtonKey,
  });

  final MindMapController controller;
  final bool showInspector;
  final VoidCallback onToggleInspector;
  final VoidCallback onOpenDeliverablesHub;
  final VoidCallback onOpenSettings;
  final WebUpdateService? updateService;
  final VoidCallback? onApplyWebUpdate;
  final bool compact;
  final bool ultraCompact;
  final GlobalKey? deliverablesButtonKey;
  final GlobalKey? themeButtonKey;
  final GlobalKey? inspectorButtonKey;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final resolvedUpdateService = updateService ?? WebUpdateService.instance;
    final nativeUpdateService = AppReleaseUpdateService.instance;
    final combinedUpdateListenable = Listenable.merge(<Listenable>[
      resolvedUpdateService,
      nativeUpdateService,
    ]);
    return ListenableBuilder(
      listenable: combinedUpdateListenable,
      builder: (context, _) {
        final webUpdate = resolvedUpdateService.availableUpdate;
        final nativeRelease = nativeUpdateService.availableRelease;
        final hasWebUpdate = webUpdate != null && onApplyWebUpdate != null;
        final hasNativeUpdate =
            !hasWebUpdate && nativeRelease != null && onApplyWebUpdate != null;
        final hasUpdate = hasWebUpdate || hasNativeUpdate;
        final updateIsBeta = hasNativeUpdate && nativeRelease.isPrerelease;
        final updateDisabled = hasWebUpdate
            ? resolvedUpdateService.isApplying
            : (hasNativeUpdate && nativeUpdateService.isInstalling);
        final updateIcon =
            hasWebUpdate ? AetherIcons.refresh : AetherIcons.download;
        final updateLabel = hasWebUpdate
            ? (resolvedUpdateService.isApplying ? '更新中...' : '有新版本')
            : (hasNativeUpdate
                ? (nativeUpdateService.isDownloading
                    ? '下载 ${(nativeUpdateService.downloadProgress * 100).round()}%'
                    : (nativeUpdateService.isReadyToInstall
                        ? '重启更新'
                        : (nativeUpdateService.isInstalling
                            ? '安装中...'
                            : (updateIsBeta ? '有测试版' : '有新版本'))))
                : '');
        final updateTooltip = hasWebUpdate
            ? '发现新版本 ${webUpdate.displayLabel}（当前 ${resolvedUpdateService.currentVersion.displayLabel}）\n点击先保存当前更改并平滑更新'
            : (hasNativeUpdate
                ? '发现${updateIsBeta ? '测试版 (Beta) ' : '新'}版本 ${nativeRelease.displayLabel}（当前 ${nativeUpdateService.currentVersion.displayLabel}）\n点击查看更新说明并一键升级'
                : '');
        final updateBadgeColor = updateIsBeta
            ? AetherTheme.colorsOf(context).warning
            : AetherTheme.colorsOf(context).primary;

        Widget buildMoreButton({required bool includeSettings}) {
          final menuButton = AetherMenu(
            width: 216,
            adaptToMobileSheet: true,
            items: [
              if (hasUpdate) ...[
                AetherMenuItem(
                  updateLabel,
                  icon: updateIcon,
                  onPressed: updateDisabled ? null : onApplyWebUpdate,
                ),
                const AetherMenuSeparator(),
              ],
              AetherMenuItem(
                '跨项目成果汇总',
                icon: AetherIcons.workspacePremium,
                onPressed: onOpenDeliverablesHub,
              ),
              AetherMenuItem(
                '分支专注模式',
                iconWidget: const ExMindGlyphIcon(ExMindGlyph.focusBranch),
                checked: controller.isFocusBranchMode,
                onPressed: controller.toggleFocusBranchMode,
              ),
              AetherMenuItem(
                isDark ? '切换为浅色主题' : '切换为深色主题',
                icon: isDark ? AetherIcons.lightMode : AetherIcons.darkMode,
                onPressed: () => controller.setThemeMode(
                  isDark ? ThemeMode.light : ThemeMode.dark,
                ),
              ),
              if (includeSettings) ...[
                const AetherMenuSeparator(),
                AetherMenuItem(
                  '外观与光影设置',
                  icon: AetherIcons.settings,
                  onPressed: onOpenSettings,
                ),
              ],
            ],
            trigger: (_, open) => _WorkbenchCircularHeaderButton(
              key: const ValueKey('right_header_more_btn'),
              icon: AetherIcons.moreHoriz,
              semanticLabel: includeSettings ? '更多操作与设置' : '更多视图与主题操作',
              tooltip: includeSettings
                  ? '更新 / 成果汇总 / 分支专注 / 主题 / 设置'
                  : '成果汇总 / 分支专注 / 主题切换',
              onPressed: open,
            ),
          );
          if (!hasUpdate) return menuButton;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              menuButton,
              Positioned(
                right: 2,
                top: 2,
                child: IgnorePointer(
                  child: Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: updateBadgeColor,
                    ),
                  ),
                ),
              ),
            ],
          );
        }

        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!compact && !ultraCompact) ...[
              if (hasUpdate)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ExMindTooltip(
                    message: updateTooltip,
                    child: AetherTag(
                      key: ValueKey(
                        hasWebUpdate
                            ? 'web_update_available_btn'
                            : 'native_update_available_btn',
                      ),
                      label: updateLabel,
                      leadingIcon: updateIcon,
                      tone: updateIsBeta
                          ? AetherTone.warning
                          : AetherTone.primary,
                      size: AetherControlSize.small,
                      outlined: false,
                      onPressed: updateDisabled ? null : onApplyWebUpdate,
                    ),
                  ),
                ),
              KeyedSubtree(
                key: deliverablesButtonKey,
                child: _WorkbenchCircularHeaderButton(
                  key: const ValueKey('open_deliverables_hub_btn'),
                  icon: AetherIcons.workspacePremium,
                  semanticLabel: '跨项目成果汇总与 AI STAR 总结',
                  tooltip: '跨项目核心交付物汇总与 STAR 总结',
                  onPressed: onOpenDeliverablesHub,
                ),
              ),
              const SizedBox(width: 6),
              _WorkbenchCircularHeaderButton(
                iconWidget: const ExMindGlyphIcon(ExMindGlyph.focusBranch),
                semanticLabel: '分支专注模式',
                tooltip: '分支专注：高亮选中节点所在链路，淡化无关分支',
                selected: controller.isFocusBranchMode,
                onPressed: controller.toggleFocusBranchMode,
              ),
              const SizedBox(width: 6),
              KeyedSubtree(
                key: themeButtonKey,
                child: _WorkbenchCircularHeaderButton(
                  icon: isDark ? AetherIcons.lightMode : AetherIcons.darkMode,
                  semanticLabel: isDark ? '切换为浅色主题' : '切换为深色主题',
                  tooltip: isDark ? '切换为浅色主题' : '切换为深色主题',
                  onPressed: () => controller.setThemeMode(
                    isDark ? ThemeMode.light : ThemeMode.dark,
                  ),
                ),
              ),
              const SizedBox(width: 6),
            ] else ...[
              buildMoreButton(includeSettings: ultraCompact),
              const SizedBox(width: 6),
            ],
            if (!ultraCompact) ...[
              _WorkbenchCircularHeaderButton(
                icon: AetherIcons.settings,
                semanticLabel: '外观与光影设置',
                tooltip: '外观与光影设置',
                onPressed: onOpenSettings,
              ),
              const SizedBox(width: 6),
            ],
            KeyedSubtree(
              key: inspectorButtonKey,
              child: _WorkbenchCircularHeaderButton(
                icon: AetherIcons.dockToRight,
                semanticLabel:
                    showInspector ? '收起右侧样式与详情面板' : '展开右侧样式与详情面板',
                tooltip: showInspector
                    ? '收起右侧样式与详情面板 (Ctrl+Shift+\\)'
                    : '展开右侧样式与详情面板 (Ctrl+Shift+\\)',
                selected: showInspector,
                onPressed: onToggleInspector,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 顶栏右上角独立圆形质感图标按钮（与主页搜索圆形按钮一致，采用 AUI 原生 tonal/filled 圆形形态）。
class _WorkbenchCircularHeaderButton extends StatelessWidget {
  const _WorkbenchCircularHeaderButton({
    super.key,
    this.icon,
    this.iconWidget,
    required this.semanticLabel,
    required this.tooltip,
    this.selected = false,
    this.onPressed,
  }) : assert(icon != null || iconWidget != null);

  final AetherIconName? icon;
  final Widget? iconWidget;
  final String semanticLabel;
  final String tooltip;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final disabled = onPressed == null;
    final btn = AetherIconButton(
      icon: icon,
      iconWidget: iconWidget,
      semanticLabel: semanticLabel,
      size: AetherControlSize.standard,
      variant: selected
          ? AetherIconButtonVariant.filled
          : AetherIconButtonVariant.tonal,
      tone: selected ? AetherTone.primary : AetherTone.neutral,
      selected: selected,
      onPressed: onPressed,
    );
    return ExMindTooltip(
      message: disabled ? '$tooltip（当前不可用）' : tooltip,
      child: disabled
          ? MouseRegion(
              cursor: SystemMouseCursors.forbidden,
              child: Opacity(opacity: 0.32, child: btn),
            )
          : btn,
    );
  }
}

/// 底部右下角节点计数与缩放控制胶囊。
class WorkbenchBottomStatusPill extends StatelessWidget {
  const WorkbenchBottomStatusPill({
    super.key,
    required this.totalCount,
    required this.selectedIndex,
    required this.selectedCount,
    required this.viewportController,
    required this.showMinimap,
    required this.onToggleMinimap,
    this.compact = false,
  });

  final int totalCount;
  final int selectedIndex;
  final int selectedCount;
  final CanvasViewportController viewportController;
  final bool showMinimap;
  final VoidCallback onToggleMinimap;
  final bool compact;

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
      elevation: 1,
      spacing: 2,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      children: [
        if (!compact) ...[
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
          const WorkbenchToolbarDivider(),
        ],
        WorkbenchToolbarIconButton(
          icon: AetherIcons.zoomOut,
          semanticLabel: '缩小',
          tooltip: '缩小',
          onPressed: viewportController.zoomOut,
        ),
        ListenableBuilder(
          listenable: viewportController,
          builder: (context, _) {
            final percent = (viewportController.scale * 100).round();
            return ExMindTooltip(
              message: '点击恢复 100% 缩放',
              child: AetherButton(
                label: '$percent%',
                variant: AetherButtonVariant.text,
                tone: AetherTone.neutral,
                size: AetherControlSize.small,
                pill: false,
                magneticHover: false,
                onPressed: viewportController.resetZoom,
              ),
            );
          },
        ),
        WorkbenchToolbarIconButton(
          icon: AetherIcons.zoomIn,
          semanticLabel: '放大',
          tooltip: '放大',
          onPressed: viewportController.zoomIn,
        ),
        WorkbenchToolbarIconButton(
          icon: AetherIcons.fitScreen,
          semanticLabel: '适应屏幕居中 (Ctrl+0)',
          tooltip: '适应屏幕居中 (Ctrl+0)',
          onPressed: viewportController.fitToScreen,
        ),
        WorkbenchToolbarIconButton(
          key: const ValueKey('toggle_minimap_btn'),
          iconWidget: const ExMindGlyphIcon(ExMindGlyph.canvasMinimap),
          semanticLabel: showMinimap ? '隐藏小地图' : '显示画布小地图',
          tooltip: showMinimap ? '隐藏画布小地图 (Ctrl+M)' : '显示画布小地图 (Ctrl+M)',
          selected: showMinimap,
          onPressed: onToggleMinimap,
        ),
      ],
    );
  }
}

/// 底部左下角多画布标签页胶囊（基于 AUI 原生 `AetherTabBar`：
/// 支持弹簧滑块切换、悬停跟随高光、按住拖动滑块切换、双击重命名、中键/按钮关闭与新增画布）。
class WorkbenchSheetTabsPill extends StatelessWidget {
  const WorkbenchSheetTabsPill({
    super.key,
    required this.sheets,
    required this.activeSheetId,
    required this.onSelectSheet,
    required this.onAddSheet,
    required this.onRenameSheet,
    required this.onDeleteSheet,
    this.maxTabBarWidth = 440,
  });

  final List<MindCanvasSheet> sheets;
  final String activeSheetId;
  final ValueChanged<String> onSelectSheet;
  final VoidCallback onAddSheet;
  final void Function(MindCanvasSheet sheet) onRenameSheet;
  final ValueChanged<String> onDeleteSheet;
  final double maxTabBarWidth;

  @override
  Widget build(BuildContext context) {
    final activeIdx = sheets.indexWhere((s) => s.id == activeSheetId);
    final selectedIndex = activeIdx >= 0 ? activeIdx : 0;
    final canDelete = sheets.length > 1;

    return AetherFloatingBar(
      key: const ValueKey('sheet_tabs_pill'),
      pill: false,
      elevation: 1,
      spacing: 2,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      children: [
        if (sheets.isNotEmpty)
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxTabBarWidth),
            child: AetherTabBar(
              size: AetherControlSize.small,
              maxTabWidth: 148,
              selectedIndex: selectedIndex,
              onChanged: (index) {
                if (index >= 0 && index < sheets.length) {
                  onSelectSheet(sheets[index].id);
                }
              },
              tabs: [
                for (var i = 0; i < sheets.length; i++)
                  AetherTabButton(
                    sheets[i].title,
                    key: ValueKey('sheet_tab_${sheets[i].id}'),
                    onDoubleTap: () => onRenameSheet(sheets[i]),
                    onClose: (canDelete && i == selectedIndex)
                        ? () => onDeleteSheet(sheets[i].id)
                        : null,
                  ),
              ],
            ),
          ),
        const WorkbenchToolbarDivider(),
        WorkbenchToolbarIconButton(
          key: const ValueKey('add_sheet_btn'),
          icon: AetherIcons.add,
          semanticLabel: '新建画布标签页',
          tooltip: '在当前项目新建独立画布标签页',
          onPressed: onAddSheet,
        ),
      ],
    );
  }
}

/// 融合了 ExMind 品牌标识与应用主菜单触发器的顶栏按钮（取代独立三横线按钮与游离彩色 Logo）。
/// 支持鼠标悬停、菜单展开指示及键盘 Tab 聚焦 + Enter/Space/ArrowDown 展开。
class _WorkbenchBrandMenu extends StatefulWidget {
  const _WorkbenchBrandMenu({
    required this.items,
    required this.showWordmark,
    required this.onChanged,
  });

  final List<AetherMenuEntry> items;
  final bool showWordmark;
  final ValueChanged<bool> onChanged;

  @override
  State<_WorkbenchBrandMenu> createState() => _WorkbenchBrandMenuState();
}

class _WorkbenchBrandMenuState extends State<_WorkbenchBrandMenu> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    return AetherMenu(
      width: 256,
      adaptToMobileSheet: true,
      items: widget.items,
      onChanged: (open) {
        if (_open != open && mounted) {
          setState(() => _open = open);
        }
        widget.onChanged(open);
      },
      trigger: (_, open) => _WorkbenchBrandMenuButton(
        key: const ValueKey('app_main_menu_btn'),
        menuOpen: _open,
        showWordmark: widget.showWordmark,
        onTap: open,
      ),
    );
  }
}

class _WorkbenchBrandMenuButton extends StatefulWidget {
  const _WorkbenchBrandMenuButton({
    super.key,
    required this.menuOpen,
    required this.showWordmark,
    required this.onTap,
  });

  final bool menuOpen;
  final bool showWordmark;
  final VoidCallback onTap;

  @override
  State<_WorkbenchBrandMenuButton> createState() =>
      _WorkbenchBrandMenuButtonState();
}

class _WorkbenchBrandMenuButtonState extends State<_WorkbenchBrandMenuButton> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final m = AetherTheme.metricsOf(context);
    final isTouch = m.density == AetherDensity.touch;
    final isCompact = m.density == AetherDensity.compact;
    final bgColor = widget.menuOpen
        ? colors.primary.withValues(alpha: 0.14)
        : (_hovered ? colors.onSurface.withValues(alpha: 0.08) : Colors.transparent);

    return ExMindTooltip(
      message: '主菜单：项目 / 编辑 / 插入 / 视图 / 帮助',
      child: Semantics(
        button: true,
        label: '应用主菜单',
        expanded: widget.menuOpen,
        child: Focus(
          onFocusChange: (v) => setState(() => _focused = v),
          onKeyEvent: (_, event) {
            if (event is KeyDownEvent &&
                (event.logicalKey == LogicalKeyboardKey.enter ||
                    event.logicalKey == LogicalKeyboardKey.numpadEnter ||
                    event.logicalKey == LogicalKeyboardKey.space ||
                    (event.logicalKey == LogicalKeyboardKey.arrowDown &&
                        !widget.menuOpen))) {
              widget.onTap();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _hovered = true),
            onExit: (_) => setState(() => _hovered = false),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                height: m.smallControlHeight,
                padding: widget.showWordmark
                    ? const EdgeInsets.fromLTRB(7, 0, 5, 0)
                    : const EdgeInsets.fromLTRB(6, 0, 3, 0),
                decoration: BoxDecoration(
                  color: bgColor,
                  borderRadius: BorderRadius.circular(isTouch ? 9 : 7),
                  border: _focused
                      ? Border.all(
                          color: colors.primary.withValues(alpha: 0.72),
                          width: 1.5,
                        )
                      : null,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ExMindBrandMark(size: isTouch ? 20 : (isCompact ? 15 : 17)),
                    if (widget.showWordmark) ...[
                      const SizedBox(width: 6),
                      Text(
                        'ExMind',
                        style: TextStyle(
                          fontSize: isTouch ? 13.5 : 12.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                          color: colors.onSurface,
                        ),
                      ),
                    ],
                    SizedBox(width: widget.showWordmark ? 3 : 2),
                    AnimatedRotation(
                      turns: widget.menuOpen ? 0.5 : 0.0,
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      child: AetherIcon(
                        AetherIcons.expandMore,
                        size: isTouch ? 15 : 13,
                        color: widget.menuOpen
                            ? colors.primary
                            : colors.onSurfaceVariant.withValues(alpha: 0.72),
                      ),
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
}

/// 不可点击态（`onPressed == null`）明确降不透明度并切换为 `forbidden` 光标与说明文案。
class WorkbenchToolbarIconButton extends StatelessWidget {
  const WorkbenchToolbarIconButton({
    super.key,
    this.icon,
    this.iconWidget,
    required this.semanticLabel,
    required this.tooltip,
    this.disabledTooltip,
    this.selected = false,
    this.onPressed,
  }) : assert(icon != null || iconWidget != null);

  final AetherIconName? icon;
  final Widget? iconWidget;
  final String semanticLabel;
  final String tooltip;
  final String? disabledTooltip;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final disabled = onPressed == null;
    final button = AetherIconButton(
      icon: icon,
      iconWidget: iconWidget,
      semanticLabel: semanticLabel,
      size: AetherControlSize.small,
      flat: true,
      magneticHover: false,
      selected: selected && !disabled,
      tone: (selected && !disabled) ? AetherTone.primary : AetherTone.neutral,
      onPressed: onPressed,
    );
    return ExMindTooltip(
      message: disabled ? (disabledTooltip ?? '$tooltip · 当前不可用') : tooltip,
      child: disabled
          ? MouseRegion(
              cursor: SystemMouseCursors.forbidden,
              child: Opacity(
                opacity: 0.30,
                child: button,
              ),
            )
          : button,
    );
  }
}

/// 透明窗口拖拽与双击最大化响应条（委托给 AUI `AetherWindowDragArea`）。
class WorkbenchWindowDragStrip extends StatelessWidget {
  const WorkbenchWindowDragStrip({super.key, required this.window});

  final AetherWindowController window;

  @override
  Widget build(BuildContext context) {
    return AetherWindowDragArea(
      onStartDrag: () => unawaited(window.startDrag()),
      onToggleMaximize: () => unawaited(window.toggleMaximize()),
      child: const SizedBox.expand(),
    );
  }
}

/// Windows 11 原生风格右上角最小化 / 最大化 / 关闭按钮组。
/// 通过 `AetherWindowInteractive` 与 `AetherWindowInteractive.maximizeButton`
/// 向 `AetherWindowHitScope` 声明热区并原生启用 Windows 11 Snap Layouts。
class WorkbenchWindowCaptionButtons extends StatelessWidget {
  const WorkbenchWindowCaptionButtons({
    super.key,
    required this.maximized,
    this.minKey,
    this.maxKey,
    this.closeKey,
    required this.onMinimize,
    required this.onToggleMaximize,
    required this.onClose,
  });

  final bool maximized;
  final GlobalKey? minKey;
  final GlobalKey? maxKey;
  final GlobalKey? closeKey;
  final VoidCallback onMinimize;
  final VoidCallback onToggleMaximize;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: AetherWindowInteractive(
            child: _CaptionBtn(
              key: minKey,
              kind: 'Minimize',
              onPressed: onMinimize,
            ),
          ),
        ),
        Expanded(
          child: AetherWindowInteractive.maximizeButton(
            child: _CaptionBtn(
              key: maxKey,
              kind: maximized ? 'Restore' : 'Maximize',
              onPressed: onToggleMaximize,
            ),
          ),
        ),
        Expanded(
          child: AetherWindowInteractive(
            child: _CaptionBtn(
              key: closeKey,
              kind: 'Close',
              onPressed: onClose,
            ),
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
    final fg = isClose && (_hover || _pressed) ? Colors.white : c.onSurface;
    final glyph = Center(
      child: CustomPaint(
        size: const Size.square(10),
        painter: _CaptionGlyphPainter(widget.kind, fg),
      ),
    );
    final Widget surface = isClose
        ? ColoredBox(
            color: (_hover || _pressed)
                ? const Color(0xFFC42B1C).withValues(
                    alpha: _pressed ? 0.85 : 1.0,
                  )
                : Colors.transparent,
            child: glyph,
          )
        : AetherStateLayer(
            hovered: _hover,
            pressed: _pressed,
            color: c.onSurface,
            child: glyph,
          );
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
          child: surface,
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

/// 悬浮工具栏内部分隔细线（基于 AUI `AetherDivider`）。
class WorkbenchToolbarDivider extends StatelessWidget {
  const WorkbenchToolbarDivider({super.key, this.horizontalPadding = 5});

  final double horizontalPadding;

  @override
  Widget build(BuildContext context) {
    final isTouch =
        AetherTheme.metricsOf(context).density == AetherDensity.touch;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
      child: SizedBox(
        height: isTouch ? 18 : 15,
        child: const AetherDivider(axis: Axis.vertical),
      ),
    );
  }
}

/// 多行 Markdown 剪贴板粘贴模式。
enum MarkdownPasteMode {
  split,
  raw,
}

/// 弹出多行 Markdown 剪贴板拆分 / 原文选择对话框（官方 `showAetherDialog`）。
Future<MarkdownPasteMode?> showMarkdownPasteChoiceDialog(
  BuildContext context, {
  required String rawText,
  required int splitNodeCount,
}) {
  return showAetherDialog<MarkdownPasteMode>(
    context: context,
    width: 460,
    adaptToBottomSheet: true,
    header: const Text('选择 Markdown 粘贴方式'),
    builder: (dialogCtx) => MarkdownPasteChoiceDialog(
      rawText: rawText,
      splitNodeCount: splitNodeCount,
    ),
  );
}

/// 粘贴多行 Markdown 时的拆分 / 原文选择对话框主体。
class MarkdownPasteChoiceDialog extends StatelessWidget {
  const MarkdownPasteChoiceDialog({
    super.key,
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

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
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
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          spacing: 8,
          children: [
            AetherButton(
              label: '取消',
              variant: AetherButtonVariant.text,
              tone: AetherTone.neutral,
              size: AetherControlSize.small,
              onPressed: () => Navigator.of(context).pop(),
            ),
            AetherButton(
              key: const ValueKey('paste_markdown_raw_btn'),
              label: '按原文粘贴',
              variant: AetherButtonVariant.outlined,
              tone: AetherTone.neutral,
              size: AetherControlSize.small,
              onPressed: () =>
                  Navigator.of(context).pop(MarkdownPasteMode.raw),
            ),
            AetherButton(
              key: const ValueKey('paste_markdown_split_btn'),
              label: '自动分段粘贴（$splitNodeCount 个节点）',
              variant: AetherButtonVariant.filled,
              size: AetherControlSize.small,
              onPressed: () =>
                  Navigator.of(context).pop(MarkdownPasteMode.split),
            ),
          ],
        ),
      ],
    );
  }
}
