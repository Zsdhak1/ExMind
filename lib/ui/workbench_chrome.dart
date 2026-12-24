import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:aether_window/aether_window.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/mind_map_canvas.dart';
import '../models/mind_map_project.dart';
import '../services/github_oauth_helper.dart';
import '../services/github_sync_service.dart';
import '../state/mind_map_controller.dart';
import 'exmind_dialog.dart';
import 'exmind_tooltip.dart';

/// 顶部左侧全局导航开关、项目切换与本地保存状态胶囊。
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
      padding: const EdgeInsets.symmetric(horizontal: 6),
      children: [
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
        const SizedBox(width: 4),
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
          const WorkbenchToolbarDivider(),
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
                  '导入 / 导出...',
                  icon: AetherIcons.download,
                  shortcut: 'Ctrl+Shift+E',
                  onPressed: onImportExport,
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
        ExMindTooltip(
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
        const WorkbenchToolbarDivider(),
        _TopBarGitHubSyncBadge(
          controller: controller,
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
class _TopBarGitHubSyncBadge extends StatelessWidget {
  const _TopBarGitHubSyncBadge({
    required this.controller,
    required this.onMenuChanged,
    required this.onOpenGitHubAuth,
    required this.onOpenCloudSyncSettings,
  });

  final MindMapController controller;
  final ValueChanged<bool> onMenuChanged;
  final VoidCallback onOpenGitHubAuth;
  final VoidCallback onOpenCloudSyncSettings;

  String _formatLastSynced(DateTime? dt) {
    if (dt == null) return '尚未同步';
    final local = dt.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '上次同步 $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final isDark = scheme.brightness == Brightness.dark;
    final gh = controller.githubSyncConfig;
    final syncing = controller.isSyncingGitHub;
    final conflict = controller.pendingSyncConflict;
    final connected = gh.enabled && gh.isConfigured;

    final Color positive =
        isDark ? const Color(0xFF34D399) : const Color(0xFF047857);
    final Color warning =
        isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309);

    if (syncing) {
      return ExMindTooltip(
        message: '正在与 GitHub 私有库同步...',
        child: Padding(
          key: const ValueKey('topbar_github_sync_btn'),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AetherBusyIndicator(size: 11.5, color: scheme.primary),
              const SizedBox(width: 5),
              Text(
                '同步中',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: scheme.primary,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (!connected) {
      return ExMindTooltip(
        message: gh.isConfigured
            ? 'GitHub 云端同步已暂停（点击打开同步设置）'
            : '登录 GitHub 账号自动建私有库同步',
        child: InkWell(
          key: const ValueKey('topbar_github_sync_btn'),
          borderRadius: BorderRadius.circular(8),
          onTap: gh.isConfigured ? onOpenCloudSyncSettings : onOpenGitHubAuth,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AetherIcon(
                  AetherIcons.cloudOff,
                  size: 14,
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.72),
                ),
                const SizedBox(width: 4),
                Text(
                  '云同步',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final tooltipMsg = conflict != null
        ? 'GitHub 同步冲突（${gh.repoFullName}）\n点击处理版本冲突'
        : 'GitHub 已连接：${gh.repoFullName}\n${_formatLastSynced(gh.lastSyncedAt)}（点击管理同步）';

    return AetherMenu(
      onChanged: onMenuChanged,
      width: 248,
      items: [
        AetherMenuSectionHeader(
          '${gh.repoFullName} · ${_formatLastSynced(gh.lastSyncedAt)}',
        ),
        if (conflict != null) ...[
          if (conflict.remoteProject != null)
            AetherMenuItem(
              '采用云端版本（覆盖本地）',
              icon: AetherIcons.cloudDownload,
              onPressed: () async {
                final ok = await controller.acceptRemoteConflictVersion();
                if (!context.mounted || !ok) return;
                AetherToastManager.of(context).show(
                  '已采用云端最新版本',
                  tone: AetherFeedbackTone.success,
                );
              },
            ),
          AetherMenuItem(
            '覆盖云端版本（保留本地）',
            icon: AetherIcons.cloudUpload,
            destructive: true,
            onPressed: () async {
              final res = await controller.pushActiveProjectToGitHub(
                forceOverwrite: true,
              );
              if (!context.mounted) return;
              AetherToastManager.of(context).show(
                res.message,
                tone: res.outcome == GitHubPushOutcome.synced
                    ? AetherFeedbackTone.success
                    : AetherFeedbackTone.danger,
              );
            },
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
          onPressed: () async {
            try {
              final count = await controller.pullProjectsFromGitHub();
              if (!context.mounted) return;
              AetherToastManager.of(context).show(
                '已从 GitHub 拉取 $count 个项目',
                tone: AetherFeedbackTone.success,
              );
            } catch (e) {
              if (!context.mounted) return;
              AetherToastManager.of(context).show(
                '拉取失败：$e',
                tone: AetherFeedbackTone.danger,
              );
            }
          },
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
          '云端同步设置 / 切换账号...',
          icon: AetherIcons.settings,
          onPressed: onOpenCloudSyncSettings,
        ),
      ],
      trigger: (_, open) => ExMindTooltip(
        message: tooltipMsg,
        child: InkWell(
          key: const ValueKey('topbar_github_sync_btn'),
          borderRadius: BorderRadius.circular(8),
          onTap: open,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            decoration: conflict != null
                ? BoxDecoration(
                    color: warning.withValues(alpha: isDark ? 0.18 : 0.12),
                    borderRadius: BorderRadius.circular(7),
                  )
                : null,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AetherIcon(
                  conflict != null
                      ? AetherIcons.warning
                      : AetherIcons.cloudDone,
                  size: 14,
                  color: conflict != null ? warning : positive,
                ),
                const SizedBox(width: 4),
                Text(
                  conflict != null ? '冲突' : '已同步',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: conflict != null ? warning : positive,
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

/// 顶部居中高频导图工具条：使用 AetherFloatingBar 与同心圆角扁平激活态图标按钮。
class WorkbenchCenterToolbarPill extends StatelessWidget {
  const WorkbenchCenterToolbarPill({
    super.key,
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
        WorkbenchToolbarIconButton(
          icon: AetherIcons.undo,
          semanticLabel: '撤销 (Ctrl+Z)',
          tooltip: '撤销 (Ctrl+Z)',
          onPressed: controller.canUndo ? controller.undo : null,
        ),
        WorkbenchToolbarIconButton(
          icon: AetherIcons.redo,
          semanticLabel: '重做 (Ctrl+Y)',
          tooltip: '重做 (Ctrl+Y)',
          onPressed: controller.canRedo ? controller.redo : null,
        ),
        const WorkbenchToolbarDivider(),
        WorkbenchToolbarIconButton(
          icon: AetherIcons.subdirectoryArrowRight,
          semanticLabel: '新建子节点 (Tab)',
          tooltip: '新建子节点 (Tab)',
          onPressed: hasSelection
              ? () => controller.addChildNode(selectedNode.id)
              : null,
        ),
        WorkbenchToolbarIconButton(
          icon: AetherIcons.addBox,
          semanticLabel: '新建同级主题 (Enter)',
          tooltip: '新建同级主题 (Enter)',
          onPressed: isNonRoot
              ? () => controller.addSiblingNode(selectedNode.id)
              : null,
        ),
        WorkbenchToolbarIconButton(
          icon: AetherIcons.stickyNote2,
          semanticLabel: '节点备注与文件附件',
          tooltip: '节点备注与文件附件',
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
          onPressed: hasChildren
              ? () => controller.toggleCollapse(selectedNode.id)
              : null,
        ),
        const WorkbenchToolbarDivider(),
        WorkbenchToolbarIconButton(
          icon: AetherIcons.autoAwesome,
          semanticLabel: 'AI 助手与节点对话',
          tooltip: 'AI 助手：拆解子任务与节点上下文对话',
          onPressed: hasSelection ? onOpenAi : null,
        ),
        WorkbenchToolbarIconButton(
          icon: AetherIcons.search,
          semanticLabel: '快捷搜索定位 (Ctrl+K)',
          tooltip: '快捷搜索定位 (Ctrl+K)',
          onPressed: onSearch,
        ),
      ],
    );
  }
}

/// 顶部右侧成果汇总、专注模式、主题、设置与检视面板开关胶囊。
class WorkbenchRightHeaderPill extends StatelessWidget {
  const WorkbenchRightHeaderPill({
    super.key,
    required this.controller,
    required this.showInspector,
    required this.onToggleInspector,
    required this.onOpenDeliverablesHub,
    required this.onOpenSettings,
  });

  final MindMapController controller;
  final bool showInspector;
  final VoidCallback onToggleInspector;
  final VoidCallback onOpenDeliverablesHub;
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
        WorkbenchToolbarIconButton(
          key: const ValueKey('open_deliverables_hub_btn'),
          icon: AetherIcons.star,
          semanticLabel: '跨项目成果汇总与 AI STAR 总结',
          tooltip: '跨项目核心交付物汇总与 STAR 总结',
          onPressed: onOpenDeliverablesHub,
        ),
        WorkbenchToolbarIconButton(
          icon: AetherIcons.centerFocusStrong,
          semanticLabel: '分支专注模式',
          tooltip: '分支专注：高亮选中节点所在链路，淡化无关分支',
          selected: controller.isFocusBranchMode,
          onPressed: controller.toggleFocusBranchMode,
        ),
        WorkbenchToolbarIconButton(
          icon: isDark ? AetherIcons.lightMode : AetherIcons.darkMode,
          semanticLabel: isDark ? '切换为浅色主题' : '切换为深色主题',
          tooltip: isDark ? '切换为浅色主题' : '切换为深色主题',
          onPressed: controller.toggleThemeMode,
        ),
        WorkbenchToolbarIconButton(
          icon: AetherIcons.settings,
          semanticLabel: '外观与光影设置',
          tooltip: '外观与光影设置',
          onPressed: onOpenSettings,
        ),
        WorkbenchToolbarIconButton(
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
  });

  final int totalCount;
  final int selectedIndex;
  final int selectedCount;
  final CanvasViewportController viewportController;
  final bool showMinimap;
  final VoidCallback onToggleMinimap;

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
        const WorkbenchToolbarDivider(),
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
          icon: AetherIcons.gridView,
          semanticLabel: showMinimap ? '隐藏小地图' : '显示画布小地图',
          tooltip: showMinimap ? '隐藏画布小地图 (Ctrl+M)' : '显示画布小地图 (Ctrl+M)',
          selected: showMinimap,
          onPressed: onToggleMinimap,
        ),
      ],
    );
  }
}

/// 底部左下角 XMind 风格多画布标签页胶囊（支持一键切换、双击改名、删除与新增画布）。
class WorkbenchSheetTabsPill extends StatelessWidget {
  const WorkbenchSheetTabsPill({
    super.key,
    required this.sheets,
    required this.activeSheetId,
    required this.onSelectSheet,
    required this.onAddSheet,
    required this.onRenameSheet,
    required this.onDeleteSheet,
  });

  final List<MindCanvasSheet> sheets;
  final String activeSheetId;
  final ValueChanged<String> onSelectSheet;
  final VoidCallback onAddSheet;
  final void Function(MindCanvasSheet sheet) onRenameSheet;
  final ValueChanged<String> onDeleteSheet;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final isDark = scheme.brightness == Brightness.dark;

    return AetherFloatingBar(
      key: const ValueKey('sheet_tabs_pill'),
      pill: false,
      height: 36,
      elevation: 1,
      spacing: 2,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final sheet in sheets) ...[
                  _SheetTabChip(
                    key: ValueKey('sheet_tab_${sheet.id}'),
                    sheet: sheet,
                    active: sheet.id == activeSheetId,
                    canDelete: sheets.length > 1,
                    isDark: isDark,
                    accentColor: colors.primary,
                    onTap: () => onSelectSheet(sheet.id),
                    onDoubleTap: () => onRenameSheet(sheet),
                    onDelete: () => onDeleteSheet(sheet.id),
                  ),
                ],
              ],
            ),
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

class _SheetTabChip extends StatelessWidget {
  const _SheetTabChip({
    super.key,
    required this.sheet,
    required this.active,
    required this.canDelete,
    required this.isDark,
    required this.accentColor,
    required this.onTap,
    required this.onDoubleTap,
    required this.onDelete,
  });

  final MindCanvasSheet sheet;
  final bool active;
  final bool canDelete;
  final bool isDark;
  final Color accentColor;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ExMindTooltip(
      message: active ? '双击重命名画布' : '切换到「${sheet.title}」',
      delay: const Duration(milliseconds: 600),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onDoubleTap: active ? onDoubleTap : null,
        child: Container(
          height: 28,
          margin: const EdgeInsets.symmetric(horizontal: 1),
          padding: EdgeInsets.only(left: 9, right: (active && canDelete) ? 4 : 9),
          decoration: BoxDecoration(
            color: active
                ? accentColor.withValues(alpha: isDark ? 0.22 : 0.12)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 112),
                child: Text(
                  sheet.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    color: active ? accentColor : scheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (active && canDelete) ...[
                const SizedBox(width: 4),
                InkWell(
                  key: ValueKey('delete_sheet_${sheet.id}'),
                  borderRadius: BorderRadius.circular(6),
                  onTap: onDelete,
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: AetherIcon(
                      AetherIcons.close,
                      size: 12,
                      color: accentColor.withValues(alpha: 0.78),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 专用于悬浮工具栏内部的同心圆角（8px）克制图标按钮：
/// 避免在浮岛内叠加立体阴影或方形变形，激活态使用柔和单主色背景 + 实心主色图标。
class WorkbenchToolbarIconButton extends StatefulWidget {
  const WorkbenchToolbarIconButton({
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
  State<WorkbenchToolbarIconButton> createState() =>
      _WorkbenchToolbarIconButtonState();
}

class _WorkbenchToolbarIconButtonState
    extends State<WorkbenchToolbarIconButton> {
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

    return ExMindTooltip(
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
class WorkbenchWindowDragStrip extends StatefulWidget {
  const WorkbenchWindowDragStrip({super.key, required this.window});

  final AetherWindowController window;

  @override
  State<WorkbenchWindowDragStrip> createState() =>
      _WorkbenchWindowDragStripState();
}

class _WorkbenchWindowDragStripState extends State<WorkbenchWindowDragStrip> {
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
class WorkbenchWindowCaptionButtons extends StatelessWidget {
  const WorkbenchWindowCaptionButtons({
    super.key,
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

/// 悬浮工具栏内部分隔细线。
class WorkbenchToolbarDivider extends StatelessWidget {
  const WorkbenchToolbarDivider({super.key});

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

/// 多行 Markdown 剪贴板粘贴模式。
enum MarkdownPasteMode {
  split,
  raw,
}

/// 粘贴多行 Markdown 时的拆分 / 原文选择对话框。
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

    return ExMindDialog(
      titleText: '选择 Markdown 粘贴方式',
      width: 460,
      content: Column(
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
      actions: [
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
          onPressed: () => Navigator.of(context).pop(MarkdownPasteMode.raw),
        ),
        AetherButton(
          key: const ValueKey('paste_markdown_split_btn'),
          label: '自动分段粘贴（$splitNodeCount 个节点）',
          variant: AetherButtonVariant.filled,
          size: AetherControlSize.small,
          onPressed: () => Navigator.of(context).pop(MarkdownPasteMode.split),
        ),
      ],
    );
  }
}
