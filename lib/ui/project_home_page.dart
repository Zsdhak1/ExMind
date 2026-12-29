import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/mind_map_project.dart';
import '../models/project_index.dart';
import '../state/mind_map_controller.dart';
import 'exmind_brand_mark.dart';
import 'exmind_dialog.dart';
import 'exmind_tooltip.dart';
import 'project_preview_painter.dart';

/// 主页左侧导航分类。
enum ProjectHomeSection {
  recent,
  all,
  starred,
  trash,
}

/// 项目网格排序方式。
enum ProjectSortOrder {
  updatedDesc,
  nameAsc,
  nodeCountDesc,
}

/// ExMind 统一项目管理主页（双栏桌面工作空间 + 移动端自适应抽屉）。
///
/// 叠加于画布工作台之上而不卸载底层画布，用户可在此集中浏览实时微缩预览卡片、
/// 新建/AI 生成/导入项目、收藏星标、复制重命名、管理回收站并一键返回当前画布。
class ProjectHomePage extends StatefulWidget {
  const ProjectHomePage({
    super.key,
    required this.controller,
    required this.onOpenProject,
    this.onOpenGlobalSearch,
    required this.onReturnToCanvas,
    required this.onCreateProject,
    required this.onAiGenerateProject,
    required this.onImportLocalFile,
    required this.onExportProject,
    this.onShareProject,
    this.onOpenSharedLink,
    this.onOpenShareLinksManager,
    required this.onOpenDeliverablesHub,
    required this.onOpenSettings,
    required this.onOpenAiSettings,
    required this.onOpenCloudSyncSettings,
    required this.onOpenGitHubAuth,
    required this.onCheckForUpdate,
    required this.onOpenAbout,
    this.onStartTutorialProject,
    this.returnToCanvasButtonKey,
    this.projectGridKey,
    this.hasCustomWindowControls = false,
    this.interactiveWindowChrome = true,
  });

  final MindMapController controller;
  final Future<void> Function(String projectId) onOpenProject;
  final ValueChanged<String>? onOpenGlobalSearch;
  final VoidCallback onReturnToCanvas;
  final Future<void> Function() onCreateProject;
  final Future<void> Function() onAiGenerateProject;
  final Future<void> Function() onImportLocalFile;
  final Future<void> Function(String projectId) onExportProject;
  final Future<void> Function(String projectId)? onShareProject;
  final Future<void> Function()? onOpenSharedLink;
  final VoidCallback? onOpenShareLinksManager;
  final VoidCallback onOpenDeliverablesHub;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenAiSettings;
  final VoidCallback onOpenCloudSyncSettings;
  final VoidCallback onOpenGitHubAuth;
  final VoidCallback onCheckForUpdate;
  final VoidCallback onOpenAbout;
  final VoidCallback? onStartTutorialProject;
  final GlobalKey? returnToCanvasButtonKey;
  final GlobalKey? projectGridKey;
  final bool hasCustomWindowControls;
  final bool interactiveWindowChrome;

  @override
  State<ProjectHomePage> createState() => _ProjectHomePageState();
}

class _ProjectHomePageState extends State<ProjectHomePage> {
  ProjectHomeSection _section = ProjectHomeSection.recent;
  ProjectSortOrder _sortOrder = ProjectSortOrder.updatedDesc;
  bool _workspaceExpanded = true;
  bool _searchExpanded = false;
  bool _mobileDrawerOpen = false;
  static final ValueNotifier<double> _zeroScrim = ValueNotifier<double>(0.0);
  final AetherOverlayController _drawerOverlayController =
      AetherOverlayController();
  bool _drawerSyncScheduled = false;
  bool _targetDrawerOpen = false;

  void _scheduleDrawerOverlaySync(bool shouldOpen) {
    _targetDrawerOpen = shouldOpen;
    if (_drawerOverlayController.isOpen == shouldOpen || _drawerSyncScheduled) {
      return;
    }
    _drawerSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _drawerSyncScheduled = false;
      if (!mounted) return;
      if (_targetDrawerOpen && !_drawerOverlayController.isOpen) {
        _drawerOverlayController.open();
      } else if (!_targetDrawerOpen && _drawerOverlayController.isOpen) {
        _drawerOverlayController.close();
      }
    });
  }
  String _searchQuery = '';

  final AetherTextFieldController _searchController =
      AetherTextFieldController();
  final FocusNode _searchFocusNode = FocusNode(debugLabel: 'home_search');
  final ScrollController _mobileScrollController = ScrollController();

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    _mobileScrollController.dispose();
    super.dispose();
  }

  String _sectionTitle(ProjectHomeSection section) => switch (section) {
        ProjectHomeSection.recent => '最近打开',
        ProjectHomeSection.all => '全部项目',
        ProjectHomeSection.starred => '星标项目',
        ProjectHomeSection.trash => '回收站',
      };

  String _mobileSectionTitle(ProjectHomeSection section) => switch (section) {
        ProjectHomeSection.recent => '最近',
        ProjectHomeSection.all => '全部导图',
        ProjectHomeSection.starred => '收藏',
        ProjectHomeSection.trash => '回收站',
      };

  void _scrollMobileToTop() {
    if (!_mobileScrollController.hasClients) return;
    if (_mobileScrollController.offset <= 0) return;
    unawaited(
      _mobileScrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  Future<void> _handleMobilePullRefresh(MindMapController ctrl) async {
    final gh = ctrl.githubSyncConfig;
    final cloudConnected = gh.enabled && gh.isConfigured;
    if (cloudConnected) {
      try {
        final count = await ctrl.pullProjectsFromGitHub();
        if (!mounted) return;
        AetherToastManager.of(context).show(
          count > 0 ? '已从 GitHub 同步 $count 个项目' : '云端导图已是最新状态',
          tone: AetherFeedbackTone.success,
        );
      } catch (e) {
        if (!mounted) return;
        AetherToastManager.of(context).show(
          '云端同步失败：$e',
          tone: AetherFeedbackTone.danger,
        );
      }
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 220));
    if (!mounted) return;
    setState(() {});
    AetherToastManager.of(context).show(
      '已刷新本地项目索引',
      tone: AetherFeedbackTone.info,
    );
  }

  List<ProjectSummary> _resolveProjects(MindMapController ctrl) {
    final base = switch (_section) {
      ProjectHomeSection.recent => ctrl.projects,
      ProjectHomeSection.all => ctrl.projects,
      ProjectHomeSection.starred => ctrl.starredProjects,
      ProjectHomeSection.trash => ctrl.trashedProjects,
    };

    final q = _searchQuery.trim().toLowerCase();
    final filtered = q.isEmpty
        ? List<ProjectSummary>.from(base)
        : base.where((p) => p.name.toLowerCase().contains(q)).toList();

    if (_section == ProjectHomeSection.trash) {
      filtered.sort(
        (a, b) => (b.trashedAt ?? b.updatedAt)
            .compareTo(a.trashedAt ?? a.updatedAt),
      );
      return filtered;
    }

    switch (_sortOrder) {
      case ProjectSortOrder.updatedDesc:
        filtered.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      case ProjectSortOrder.nameAsc:
        filtered.sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
      case ProjectSortOrder.nodeCountDesc:
        filtered.sort((a, b) {
          final cmp = b.nodeCount.compareTo(a.nodeCount);
          return cmp != 0 ? cmp : b.updatedAt.compareTo(a.updatedAt);
        });
    }
    return filtered;
  }

  void _selectSection(ProjectHomeSection next) {
    setState(() {
      _section = next;
      _mobileDrawerOpen = false;
    });
    if (_mobileScrollController.hasClients &&
        _mobileScrollController.offset > 0) {
      _mobileScrollController.jumpTo(0);
    }
  }

  void _openSearch() {
    setState(() => _searchExpanded = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocusNode.requestFocus();
    });
  }

  Widget _globalSearchButton() {
    return AetherButton(
      key: const ValueKey('home_global_search_btn'),
      label: '搜全库内容',
      variant: AetherButtonVariant.text,
      size: AetherControlSize.small,
      onPressed: () => widget.onOpenGlobalSearch?.call(_searchController.text),
    );
  }

  void _closeSearch() {
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _searchExpanded = false;
    });
  }

  Future<void> _handleRenameProject(ProjectSummary summary) async {
    final next = await showExMindPromptDialog(
      context: context,
      title: '重命名项目',
      initialValue: summary.name,
      hintText: '输入新的项目名称',
      confirmLabel: '保存',
    );
    if (!mounted || next == null || next.trim().isEmpty) return;
    await widget.controller.renameProject(summary.id, next);
    if (!mounted) return;
    AetherToastManager.of(context).show(
      '已重命名为“${next.trim()}”',
      tone: AetherFeedbackTone.success,
    );
  }

  Future<void> _handleDuplicateProject(ProjectSummary summary) async {
    final cloned = await widget.controller.duplicateProject(summary.id);
    if (!mounted || cloned == null) return;
    AetherToastManager.of(context).show(
      '已创建项目副本“${cloned.name}”',
      tone: AetherFeedbackTone.success,
    );
  }

  Future<void> _handleMoveToTrash(ProjectSummary summary) async {
    await widget.controller.moveProjectToTrash(summary.id);
    if (!mounted) return;
    AetherToastManager.of(context).show(
      '已将“${summary.name}”移入回收站，可随时恢复',
      tone: AetherFeedbackTone.info,
    );
  }

  Future<void> _handleRestoreFromTrash(ProjectSummary summary) async {
    await widget.controller.restoreProjectFromTrash(summary.id);
    if (!mounted) return;
    AetherToastManager.of(context).show(
      '已恢复项目“${summary.name}”',
      tone: AetherFeedbackTone.success,
    );
  }

  Future<void> _handlePermanentDelete(ProjectSummary summary) async {
    final confirmed = await showExMindConfirmDialog(
      context: context,
      title: '彻底删除项目？',
      content: Text('确定要彻底删除“${summary.name}”吗？此操作不可撤销，本地存档及节点对话记录将一并清除。'),
      confirmLabel: '彻底删除',
      destructive: true,
      width: 420,
    );
    if (!confirmed || !mounted) return;
    await widget.controller.deleteProject(summary.id);
    if (!mounted) return;
    AetherToastManager.of(context).show(
      '已彻底删除“${summary.name}”',
      tone: AetherFeedbackTone.info,
    );
  }

  Future<void> _handleEmptyTrash() async {
    final count = widget.controller.trashedProjects.length;
    if (count == 0) return;
    final confirmed = await showExMindConfirmDialog(
      context: context,
      title: '清空回收站？',
      content: Text('确定要彻底清除回收站中的全部 $count 个项目吗？此操作不可撤销。'),
      confirmLabel: '清空回收站',
      destructive: true,
      width: 420,
    );
    if (!confirmed || !mounted) return;
    final removed = await widget.controller.emptyTrash();
    if (!mounted) return;
    AetherToastManager.of(context).show(
      '已清空回收站（共清除 $removed 个项目）',
      tone: AetherFeedbackTone.info,
    );
  }

  Future<void> _handleTapProjectCard(ProjectSummary summary) async {
    if (summary.isTrashed) {
      final confirmed = await showExMindConfirmDialog(
        context: context,
        title: '恢复并打开项目？',
        content: Text('“${summary.name}”当前位于回收站中，是否恢复并立即打开？'),
        confirmLabel: '恢复并打开',
        width: 390,
      );
      if (!confirmed || !mounted) return;
      await widget.controller.restoreProjectFromTrash(summary.id);
    }
    if (!mounted) return;
    await widget.onOpenProject(summary.id);
  }

  String _formatRelativeTime(DateTime utcTime) {
    final local = utcTime.toLocal();
    final diff = DateTime.now().difference(local);
    if (diff.inSeconds < 45) return '刚刚';
    if (diff.inMinutes < 60) return '${diff.inMinutes} 分钟前';
    if (diff.inHours < 24) return '${diff.inHours} 小时前';
    if (diff.inDays < 7) return '${diff.inDays} 天前';
    final y = local.year;
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Widget _buildSidebar(
    BuildContext context,
    MindMapController ctrl, {
    bool isDrawer = false,
  }) {
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final isDark = scheme.brightness == Brightness.dark;
    final gh = ctrl.githubSyncConfig;
    final cloudConnected = gh.enabled && gh.isConfigured;
    final ai = ctrl.aiConfig;
    final activeCount = ctrl.projects.length;
    final starredCount = ctrl.starredProjects.length;
    final trashCount = ctrl.trashedProjects.length;
    final isDarkMode = ctrl.themeMode == ThemeMode.dark ||
        (ctrl.themeMode == ThemeMode.system && isDark);

    final panel = Container(
      width: isDrawer ? 268 : 238,
      margin: isDrawer
          ? EdgeInsets.zero
          : const EdgeInsets.fromLTRB(12, 12, 0, 12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: isDrawer
            ? const BorderRadius.horizontal(right: Radius.circular(16))
            : BorderRadius.circular(14),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: isDark ? 0.34 : 0.48),
        ),
        boxShadow: isDrawer
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.16),
                  blurRadius: 28,
                  offset: const Offset(4, 0),
                ),
              ]
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. 顶部品牌行 + 快捷溢出菜单
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 10, 8),
            child: AetherWindowInteractive(
              enabled: widget.interactiveWindowChrome && !isDrawer,
              child: Row(
                children: [
                  const ExMindBrandMark(size: 24),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      'ExMind',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  if (isDrawer)
                    AetherIconButton(
                      icon: AetherIcons.close,
                      semanticLabel: '关闭侧边导航',
                      size: AetherControlSize.small,
                      variant: AetherIconButtonVariant.standard,
                      onPressed: () =>
                          setState(() => _mobileDrawerOpen = false),
                    )
                  else
                    AetherMenu(
                      width: 210,
                      adaptToMobileSheet: true,
                      items: <AetherMenuEntry>[
                        if (ctrl.activeProject != null)
                          AetherMenuItem(
                            '返回当前画布',
                            icon: AetherIcons.arrowBack,
                            shortcut: 'Esc',
                            onPressed: widget.onReturnToCanvas,
                          ),
                        AetherMenuItem(
                          isDarkMode ? '切换为浅色外观' : '切换为深色外观',
                          icon: isDarkMode
                              ? AetherIcons.lightMode
                              : AetherIcons.darkMode,
                          onPressed: () => ctrl.setThemeMode(
                            isDarkMode ? ThemeMode.light : ThemeMode.dark,
                          ),
                        ),
                        const AetherMenuSeparator(),
                        AetherMenuItem(
                          '检查版本更新',
                          icon: AetherIcons.refresh,
                          onPressed: widget.onCheckForUpdate,
                        ),
                        AetherMenuItem(
                          '关于 ExMind',
                          icon: AetherIcons.info,
                          onPressed: widget.onOpenAbout,
                        ),
                      ],
                      trigger: (_, open) => AetherIconButton(
                        key: const ValueKey('home_brand_more_btn'),
                        icon: AetherIcons.moreHoriz,
                        semanticLabel: '更多选项',
                        size: AetherControlSize.small,
                        variant: AetherIconButtonVariant.standard,
                        onPressed: open,
                      ),
                    ),
                ],
              ),
            ),
          ),

          // 2. 账号与云同步状态行
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 2, 10, 10),
            child: _HomeAccountTile(
              connected: cloudConnected,
              accountLabel: cloudConnected
                  ? '@${gh.displayAccountLogin}'
                  : '本地工作空间',
              subtitle: cloudConnected
                  ? gh.repoFullName
                  : '连接 GitHub 云同步',
              onPressed: () {
                if (isDrawer) setState(() => _mobileDrawerOpen = false);
                if (cloudConnected) {
                  widget.onOpenCloudSyncSettings();
                } else {
                  widget.onOpenGitHubAuth();
                }
              },
            ),
          ),

          // 3. 主操作 CTA：AI 生成项目
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: SizedBox(
              width: double.infinity,
              child: AetherButton(
                key: const ValueKey('home_ai_generate_btn'),
                label: 'AI 生成项目',
                leadingIcon: AetherIcons.autoAwesome,
                variant: AetherButtonVariant.filled,
                tone: AetherTone.primary,
                size: AetherControlSize.standard,
                pill: false,
                onPressed: () {
                  if (isDrawer) setState(() => _mobileDrawerOpen = false);
                  unawaited(widget.onAiGenerateProject());
                },
              ),
            ),
          ),

          // 4. 中部滚动导航列表
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _HomeNavTile(
                    key: const ValueKey('home_nav_recent'),
                    icon: AetherIcons.history,
                    label: '最近打开',
                    selected: _section == ProjectHomeSection.recent,
                    onPressed: () => _selectSection(ProjectHomeSection.recent),
                  ),
                  const SizedBox(height: 2),
                  _HomeNavTile(
                    key: const ValueKey('home_nav_import'),
                    icon: AetherIcons.fileOpen,
                    label: '导入本地文件',
                    selected: false,
                    onPressed: () {
                      if (isDrawer) setState(() => _mobileDrawerOpen = false);
                      unawaited(widget.onImportLocalFile());
                    },
                  ),
                  if (widget.onOpenSharedLink != null) ...[
                    const SizedBox(height: 2),
                    _HomeNavTile(
                      key: const ValueKey('home_nav_open_share'),
                      icon: AetherIcons.link,
                      label: '打开分享链接',
                      selected: false,
                      onPressed: () {
                        if (isDrawer) setState(() => _mobileDrawerOpen = false);
                        unawaited(widget.onOpenSharedLink!());
                      },
                    ),
                  ],
                  if (widget.onOpenShareLinksManager != null) ...[
                    const SizedBox(height: 2),
                    _HomeNavTile(
                      key: const ValueKey('home_nav_manage_shares'),
                      icon: AetherIcons.history,
                      label: '管理分享链接',
                      count: ctrl.activeShareLinkCount > 0
                          ? ctrl.activeShareLinkCount
                          : null,
                      selected: false,
                      onPressed: () {
                        if (isDrawer) setState(() => _mobileDrawerOpen = false);
                        widget.onOpenShareLinksManager!();
                      },
                    ),
                  ],
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                    child: AetherDivider(thickness: 0.7),
                  ),
                  // 可折叠「工作空间」分组
                  _HomeNavTile(
                    key: const ValueKey('home_nav_workspace_group'),
                    icon: AetherIcons.dashboard,
                    label: '工作空间',
                    selected: false,
                    trailing: AetherIcon(
                      _workspaceExpanded
                          ? AetherIcons.expandMore
                          : AetherIcons.chevronRight,
                      size: 16,
                      color: colors.onSurfaceVariant,
                    ),
                    onPressed: () => setState(
                      () => _workspaceExpanded = !_workspaceExpanded,
                    ),
                  ),
                  if (_workspaceExpanded) ...[
                    const SizedBox(height: 2),
                    _HomeNavTile(
                      key: const ValueKey('home_nav_all'),
                      icon: AetherIcons.home,
                      label: '全部项目',
                      indent: 10,
                      count: activeCount,
                      selected: _section == ProjectHomeSection.all,
                      onPressed: () => _selectSection(ProjectHomeSection.all),
                    ),
                    const SizedBox(height: 2),
                    _HomeNavTile(
                      key: const ValueKey('home_nav_starred'),
                      icon: AetherIcons.star,
                      label: '星标项目',
                      indent: 10,
                      count: starredCount > 0 ? starredCount : null,
                      selected: _section == ProjectHomeSection.starred,
                      onPressed: () =>
                          _selectSection(ProjectHomeSection.starred),
                    ),
                  ],
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                    child: AetherDivider(thickness: 0.7),
                  ),
                  if (widget.onStartTutorialProject != null) ...[
                    _HomeNavTile(
                      key: const ValueKey('home_nav_tutorial'),
                      icon: AetherIcons.lightbulb,
                      label: '上手示例',
                      selected: false,
                      onPressed: () {
                        if (isDrawer) setState(() => _mobileDrawerOpen = false);
                        widget.onStartTutorialProject!();
                      },
                    ),
                    const SizedBox(height: 2),
                  ],
                  _HomeNavTile(
                    key: const ValueKey('home_nav_deliverables'),
                    icon: AetherIcons.workspacePremium,
                    label: '核心交付',
                    selected: false,
                    onPressed: () {
                      if (isDrawer) setState(() => _mobileDrawerOpen = false);
                      widget.onOpenDeliverablesHub();
                    },
                  ),
                  const SizedBox(height: 2),
                  _HomeNavTile(
                    key: const ValueKey('home_nav_trash'),
                    icon: AetherIcons.delete,
                    label: '回收站',
                    count: trashCount > 0 ? trashCount : null,
                    selected: _section == ProjectHomeSection.trash,
                    onPressed: () => _selectSection(ProjectHomeSection.trash),
                  ),
                ],
              ),
            ),
          ),

          // 5. 底部设置与真实 AI 模型状态
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
            child: _HomeNavTile(
              key: const ValueKey('home_nav_settings'),
              icon: AetherIcons.settings,
              label: '设置',
              selected: false,
              onPressed: () {
                if (isDrawer) setState(() => _mobileDrawerOpen = false);
                widget.onOpenSettings();
              },
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 14),
            child: AetherDivider(thickness: 0.7),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
            child: _HomeAiStatusTile(
              configured: ai.isConfigured,
              modelLabel: ai.isConfigured
                  ? (ai.model.trim().isEmpty ? '已就绪' : ai.model.trim())
                  : '去配置',
              onPressed: () {
                if (isDrawer) setState(() => _mobileDrawerOpen = false);
                widget.onOpenAiSettings();
              },
            ),
          ),
        ],
      ),
    );

    return panel;
  }

  Widget _buildHeaderBar(
    BuildContext context,
    MindMapController ctrl, {
    required bool isNarrow,
    required int visibleCount,
  }) {
    final colors = AetherTheme.colorsOf(context);
    final rightInset = widget.hasCustomWindowControls ? 152.0 : 24.0;
    final trashCount = ctrl.trashedProjects.length;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        isNarrow ? 16 : 30,
        14,
        rightInset,
        8,
      ),
      child: Row(
        children: [
          if (isNarrow) ...[
            AetherWindowInteractive(
              enabled: widget.interactiveWindowChrome,
              child: AetherIconButton(
                key: const ValueKey('home_mobile_drawer_btn'),
                icon: AetherIcons.menu,
                semanticLabel: '打开主页导航',
                size: AetherControlSize.small,
                variant: AetherIconButtonVariant.tonal,
                onPressed: () => setState(() => _mobileDrawerOpen = true),
              ),
            ),
            const SizedBox(width: 10),
          ],
          if (isNarrow && _searchExpanded)
            Expanded(
              child: AetherWindowInteractive(
                enabled: widget.interactiveWindowChrome,
                child: Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 36,
                        child: AetherTextField(
                          key: const ValueKey('home_search_field'),
                          controller: _searchController,
                          focusNode: _searchFocusNode,
                          size: AetherControlSize.small,
                          hintText: '搜索项目名称...',
                          leadingIcon: AetherIcons.search,
                          clearable: true,
                          textInputAction: TextInputAction.search,
                          onChanged: (v) => setState(() => _searchQuery = v),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    if (widget.onOpenGlobalSearch != null) _globalSearchButton(),
                    AetherIconButton(
                      key: const ValueKey('home_search_close_btn'),
                      icon: AetherIcons.close,
                      semanticLabel: '关闭搜索',
                      size: AetherControlSize.small,
                      variant: AetherIconButtonVariant.standard,
                      onPressed: _closeSearch,
                    ),
                  ],
                ),
              ),
            )
          else ...[
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      _sectionTitle(_section),
                      key: const ValueKey('home_section_title'),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: isNarrow ? 18 : 20,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  AetherTag(
                    label: '$visibleCount 项',
                    size: AetherControlSize.small,
                    tone: AetherTone.neutral,
                  ),
                ],
              ),
            ),
            AetherWindowInteractive(
              enabled: widget.interactiveWindowChrome,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_section == ProjectHomeSection.trash && trashCount > 0) ...[
                    AetherButton(
                      key: const ValueKey('home_empty_trash_btn'),
                      label: isNarrow ? '清空' : '清空回收站',
                      leadingIcon: AetherIcons.deleteForever,
                      variant: AetherButtonVariant.tonal,
                      tone: AetherTone.danger,
                      size: AetherControlSize.small,
                      pill: false,
                      onPressed: () => unawaited(_handleEmptyTrash()),
                    ),
                    const SizedBox(width: 8),
                  ],
                  if (_searchExpanded)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: widget.onOpenGlobalSearch == null ? 204 : 144,
                          height: 36,
                          child: AetherTextField(
                            key: const ValueKey('home_search_field'),
                            controller: _searchController,
                            focusNode: _searchFocusNode,
                            size: AetherControlSize.small,
                            hintText: '搜索项目名称...',
                            leadingIcon: AetherIcons.search,
                            clearable: true,
                            textInputAction: TextInputAction.search,
                            onChanged: (v) => setState(() => _searchQuery = v),
                          ),
                        ),
                        const SizedBox(width: 4),
                        if (widget.onOpenGlobalSearch != null)
                          _globalSearchButton(),
                        AetherIconButton(
                          key: const ValueKey('home_search_close_btn'),
                          icon: AetherIcons.close,
                          semanticLabel: '关闭搜索',
                          size: AetherControlSize.small,
                          variant: AetherIconButtonVariant.standard,
                          onPressed: _closeSearch,
                        ),
                      ],
                    )
                  else
                    ExMindTooltip(
                      message: '搜索项目',
                      child: AetherIconButton(
                        key: const ValueKey('home_search_btn'),
                        icon: AetherIcons.search,
                        semanticLabel: '搜索项目',
                        size: AetherControlSize.standard,
                        variant: AetherIconButtonVariant.tonal,
                        onPressed: _openSearch,
                      ),
                    ),
                  if (_section != ProjectHomeSection.trash) ...[
                    const SizedBox(width: 8),
                    AetherMenu(
                      width: 176,
                      adaptToMobileSheet: true,
                      items: <AetherMenuEntry>[
                        const AetherMenuSectionHeader('排序方式'),
                        AetherMenuItem(
                          '最近更新',
                          checked: _sortOrder == ProjectSortOrder.updatedDesc,
                          onPressed: () => setState(
                            () => _sortOrder = ProjectSortOrder.updatedDesc,
                          ),
                        ),
                        AetherMenuItem(
                          '按名称排序',
                          checked: _sortOrder == ProjectSortOrder.nameAsc,
                          onPressed: () => setState(
                            () => _sortOrder = ProjectSortOrder.nameAsc,
                          ),
                        ),
                        AetherMenuItem(
                          '按节点数量',
                          checked: _sortOrder == ProjectSortOrder.nodeCountDesc,
                          onPressed: () => setState(
                            () => _sortOrder = ProjectSortOrder.nodeCountDesc,
                          ),
                        ),
                      ],
                      trigger: (_, open) => ExMindTooltip(
                        message: '排序方式',
                        child: AetherIconButton(
                          key: const ValueKey('home_sort_btn'),
                          icon: AetherIcons.sort,
                          semanticLabel: '排序方式',
                          size: AetherControlSize.standard,
                          variant: AetherIconButtonVariant.standard,
                          onPressed: open,
                        ),
                      ),
                    ),
                  ],
                  if (ctrl.activeProject != null && !isNarrow) ...[
                    const SizedBox(width: 8),
                    KeyedSubtree(
                      key: widget.returnToCanvasButtonKey,
                      child: AetherButton(
                        key: const ValueKey('home_return_canvas_btn'),
                        label: '返回画布',
                        leadingIcon: AetherIcons.arrowBack,
                        variant: AetherButtonVariant.tonal,
                        tone: AetherTone.neutral,
                        size: AetherControlSize.small,
                        pill: false,
                        onPressed: widget.onReturnToCanvas,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMobileQuickBar(BuildContext context, MindMapController ctrl) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var i = 0; i < ProjectHomeSection.values.length; i++) ...[
                    if (i > 0) const SizedBox(width: 4),
                    AetherButton(
                      label: _sectionTitle(ProjectHomeSection.values[i]),
                      variant: _section == ProjectHomeSection.values[i]
                          ? AetherButtonVariant.tonal
                          : AetherButtonVariant.text,
                      tone: _section == ProjectHomeSection.values[i]
                          ? AetherTone.primary
                          : AetherTone.neutral,
                      size: AetherControlSize.small,
                      onPressed: () =>
                          _selectSection(ProjectHomeSection.values[i]),
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (ctrl.activeProject != null) ...[
            const SizedBox(width: 8),
            KeyedSubtree(
              key: widget.returnToCanvasButtonKey,
              child: AetherButton(
                key: const ValueKey('home_return_canvas_btn'),
                label: '返回画布',
                leadingIcon: AetherIcons.arrowBack,
                variant: AetherButtonVariant.outlined,
                tone: AetherTone.neutral,
                size: AetherControlSize.small,
                onPressed: widget.onReturnToCanvas,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildProjectGrid(
    BuildContext context,
    MindMapController ctrl,
    List<ProjectSummary> items, {
    required bool isNarrow,
  }) {
    final colors = AetherTheme.colorsOf(context);
    final showCreateCard = _searchQuery.trim().isEmpty &&
        (_section == ProjectHomeSection.recent ||
            _section == ProjectHomeSection.all);

    if (items.isEmpty && !showCreateCard) {
      final (title, desc, action) = switch (_section) {
        ProjectHomeSection.starred => (
            '还没有星标项目',
            '将鼠标悬停在项目卡片上并点击星标，即可把重要项目置顶收藏。',
            AetherButton(
              label: '浏览全部项目',
              variant: AetherButtonVariant.tonal,
              onPressed: () => _selectSection(ProjectHomeSection.all),
            ),
          ),
        ProjectHomeSection.trash => (
            '回收站为空',
            '移入回收站的项目会暂存于此，随时可一键恢复或彻底清理。',
            null,
          ),
        _ => (
            '未找到匹配的项目',
            '没有名称包含“${_searchQuery.trim()}”的项目，可以换个关键词试试。',
            AetherButton(
              label: '清除搜索',
              variant: AetherButtonVariant.tonal,
              onPressed: _closeSearch,
            ),
          ),
      };
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: AetherEmptyState(
            title: title,
            description: desc,
            primaryAction: action,
          ),
        ),
      );
    }

    final totalTiles = items.length + (showCreateCard ? 1 : 0);

    return LayoutBuilder(
      builder: (context, constraints) {
        final hPad = isNarrow ? 16.0 : 30.0;
        final availW = (constraints.maxWidth - hPad * 2).clamp(200.0, 4000.0);
        const spacing = 22.0;
        final cols = ((availW + spacing) / 248.0).floor().clamp(1, 6);
        final cardW = (availW - spacing * (cols - 1)) / cols;
        final thumbH = cardW / 1.62;
        const captionH = 54.0;
        final childAspect = cardW / (thumbH + captionH);

        return GridView.builder(
          padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 32),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            crossAxisSpacing: spacing,
            mainAxisSpacing: 24,
            childAspectRatio: childAspect,
          ),
          itemCount: totalTiles,
          itemBuilder: (context, index) {
            if (showCreateCard && index == 0) {
              return _NewProjectCard(
                key: const ValueKey('home_create_project_card'),
                onPressed: () => unawaited(widget.onCreateProject()),
              );
            }
            final summary = items[showCreateCard ? index - 1 : index];
            final isActive =
                !summary.isTrashed && ctrl.activeProject?.id == summary.id;
            final isCloudSynced =
                ctrl.githubSyncConfig.remoteShas.containsKey(summary.id);
            final subtitle = summary.isTrashed
                ? '已移入回收站 · ${_formatRelativeTime(summary.trashedAt ?? summary.updatedAt)}'
                : '${summary.nodeCount} 节点 · ${_formatRelativeTime(summary.updatedAt)}';

            return _ProjectGridCard(
              key: ValueKey('home_project_card_${summary.id}'),
              controller: ctrl,
              summary: summary,
              accentColor: colors.primary,
              isActive: isActive,
              isCloudSynced: isCloudSynced,
              subtitle: subtitle,
              onOpen: () => unawaited(_handleTapProjectCard(summary)),
              onToggleStar: () =>
                  unawaited(ctrl.toggleProjectStarred(summary.id)),
              onRename: () => unawaited(_handleRenameProject(summary)),
              onDuplicate: () => unawaited(_handleDuplicateProject(summary)),
              onExport: () => unawaited(widget.onExportProject(summary.id)),
              onShare: widget.onShareProject == null
                  ? null
                  : () => unawaited(widget.onShareProject!(summary.id)),
              onMoveToTrash: () => unawaited(_handleMoveToTrash(summary)),
              onRestore: () => unawaited(_handleRestoreFromTrash(summary)),
              onPermanentDelete: () =>
                  unawaited(_handlePermanentDelete(summary)),
            );
          },
        );
      },
    );
  }

  List<AetherMenuEntry> _buildMobileOverflowMenuEntries(
    BuildContext context,
    MindMapController ctrl,
  ) {
    final scheme = AetherTheme.colorsOf(context).scheme;
    final isDark = scheme.brightness == Brightness.dark;
    final gh = ctrl.githubSyncConfig;
    final cloudConnected = gh.enabled && gh.isConfigured;
    final ai = ctrl.aiConfig;
    final isDarkMode = ctrl.themeMode == ThemeMode.dark ||
        (ctrl.themeMode == ThemeMode.system && isDark);

    return <AetherMenuEntry>[
      AetherMenuSectionHeader(
        cloudConnected ? '云同步 · @${gh.displayAccountLogin}' : '工作空间',
      ),
      AetherMenuItem(
        cloudConnected ? '账号与云同步 (${gh.repoFullName})' : '账号与云同步',
        icon: cloudConnected
            ? AetherIcons.cloudDone
            : AetherIcons.accountCircle,
        onPressed: cloudConnected
            ? widget.onOpenCloudSyncSettings
            : widget.onOpenGitHubAuth,
      ),
      AetherMenuItem(
        ai.isConfigured
            ? 'AI 助手 (${ai.model.trim().isEmpty ? '已就绪' : ai.model.trim()})'
            : '配置 AI 助手',
        icon: AetherIcons.autoAwesome,
        onPressed: widget.onOpenAiSettings,
      ),
      if (_section != ProjectHomeSection.trash)
        AetherMenuItem(
          '排序方式',
          icon: AetherIcons.sort,
          submenu: <AetherMenuEntry>[
            AetherMenuItem(
              '最近更新',
              checked: _sortOrder == ProjectSortOrder.updatedDesc,
              onPressed: () => setState(
                () => _sortOrder = ProjectSortOrder.updatedDesc,
              ),
            ),
            AetherMenuItem(
              '按名称排序',
              checked: _sortOrder == ProjectSortOrder.nameAsc,
              onPressed: () => setState(
                () => _sortOrder = ProjectSortOrder.nameAsc,
              ),
            ),
            AetherMenuItem(
              '按节点数量',
              checked: _sortOrder == ProjectSortOrder.nodeCountDesc,
              onPressed: () => setState(
                () => _sortOrder = ProjectSortOrder.nodeCountDesc,
              ),
            ),
          ],
        ),
      const AetherMenuSeparator(),
      AetherMenuItem(
        '核心交付物汇总',
        icon: AetherIcons.workspacePremium,
        onPressed: widget.onOpenDeliverablesHub,
      ),
      if (widget.onStartTutorialProject != null)
        AetherMenuItem(
          '新手上手指南',
          icon: AetherIcons.lightbulb,
          onPressed: widget.onStartTutorialProject,
        ),
      AetherMenuItem(
        isDarkMode ? '切换为浅色外观' : '切换为深色外观',
        icon: isDarkMode ? AetherIcons.lightMode : AetherIcons.darkMode,
        onPressed: () => ctrl.setThemeMode(
          isDarkMode ? ThemeMode.light : ThemeMode.dark,
        ),
      ),
      AetherMenuItem(
        '偏好设置',
        icon: AetherIcons.settings,
        onPressed: widget.onOpenSettings,
      ),
      const AetherMenuSeparator(),
      AetherMenuItem(
        '检查更新',
        icon: AetherIcons.refresh,
        onPressed: widget.onCheckForUpdate,
      ),
      AetherMenuItem(
        '关于 ExMind',
        icon: AetherIcons.info,
        onPressed: widget.onOpenAbout,
      ),
    ];
  }

  Widget _buildMobilePhoneList(
    BuildContext context,
    MindMapController ctrl,
    List<ProjectSummary> items,
  ) {
    final colors = AetherTheme.colorsOf(context);
    final showCreateBanner = _searchQuery.trim().isEmpty &&
        (_section == ProjectHomeSection.recent ||
            _section == ProjectHomeSection.all);

    if (items.isEmpty) {
      final (title, desc, action) = switch (_section) {
        ProjectHomeSection.starred => (
            '还没有收藏导图',
            '向右滑动任意导图卡片，即可快捷加入星标收藏。',
            AetherButton(
              label: '浏览全部导图',
              variant: AetherButtonVariant.tonal,
              onPressed: () => _selectSection(ProjectHomeSection.all),
            ),
          ),
        ProjectHomeSection.trash => (
            '回收站为空',
            '向左滑动移入回收站的导图会暂存于此，右滑即可一键恢复。',
            null,
          ),
        _ when _searchQuery.trim().isNotEmpty => (
            '未找到匹配的导图',
            '没有名称包含“${_searchQuery.trim()}”的导图，可以换个关键词试试。',
            AetherButton(
              label: '清除搜索',
              variant: AetherButtonVariant.tonal,
              onPressed: _closeSearch,
            ),
          ),
        _ => (
            '还没有导图项目',
            '点击下方按钮新建空白导图，或用 AI 一键生成思维结构。',
            AetherButton(
              key: const ValueKey('home_create_project_card'),
              label: '新建导图',
              leadingIcon: AetherIcons.add,
              variant: AetherButtonVariant.filled,
              onPressed: () => unawaited(widget.onCreateProject()),
            ),
          ),
      };
      return ListView(
        controller: _mobileScrollController,
        padding: const EdgeInsets.fromLTRB(24, 56, 24, 108),
        children: [
          AetherEmptyState(
            title: title,
            description: desc,
            primaryAction: action,
          ),
        ],
      );
    }

    final totalCount = items.length + (showCreateBanner ? 1 : 0);
    return ListView.separated(
      controller: _mobileScrollController,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 104),
      itemCount: totalCount,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        if (showCreateBanner && index == 0) {
          return _MobileQuickCreateCard(
            key: const ValueKey('home_create_project_card'),
            onCreate: () => unawaited(widget.onCreateProject()),
          );
        }
        final summary = items[showCreateBanner ? index - 1 : index];
        final isActive =
            !summary.isTrashed && ctrl.activeProject?.id == summary.id;
        final isCloudSynced =
            ctrl.githubSyncConfig.remoteShas.containsKey(summary.id);
        final subtitle = summary.isTrashed
            ? '回收站 · ${_formatRelativeTime(summary.trashedAt ?? summary.updatedAt)}'
            : '${summary.nodeCount} 节点 · ${_formatRelativeTime(summary.updatedAt)}';

        return _MobileProjectListCard(
          key: ValueKey('home_project_card_${summary.id}'),
          controller: ctrl,
          summary: summary,
          accentColor: colors.primary,
          isActive: isActive,
          isCloudSynced: isCloudSynced,
          subtitle: subtitle,
          onOpen: () => unawaited(_handleTapProjectCard(summary)),
          onToggleStar: () =>
              unawaited(ctrl.toggleProjectStarred(summary.id)),
          onRename: () => unawaited(_handleRenameProject(summary)),
          onDuplicate: () => unawaited(_handleDuplicateProject(summary)),
          onExport: () => unawaited(widget.onExportProject(summary.id)),
          onShare: widget.onShareProject == null
              ? null
              : () => unawaited(widget.onShareProject!(summary.id)),
          onMoveToTrash: () => unawaited(_handleMoveToTrash(summary)),
          onRestore: () => unawaited(_handleRestoreFromTrash(summary)),
          onPermanentDelete: () => unawaited(_handlePermanentDelete(summary)),
        );
      },
    );
  }

  Widget _buildMobilePhoneLayout(
    BuildContext context,
    MindMapController ctrl,
    List<ProjectSummary> visibleItems,
  ) {
    final gh = ctrl.githubSyncConfig;
    final cloudConnected = gh.enabled && gh.isConfigured;
    final trashCount = ctrl.trashedProjects.length;
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 100.0;

    final subtitle = ctrl.isSyncingGitHub
        ? '正在同步云端...'
        : ctrl.pendingSyncConflict != null
            ? '云端同步冲突 · ${visibleItems.length} 项'
            : cloudConnected
                ? '${visibleItems.length} 项 · @${gh.displayAccountLogin}'
                : _section == ProjectHomeSection.trash
                    ? '${visibleItems.length} 个待清理导图'
                    : '${visibleItems.length} 个本地导图';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.hasCustomWindowControls) const SizedBox(height: 40),
        AetherWindowInteractive(
          enabled: widget.interactiveWindowChrome,
          child: AetherTopAppBar(
            title: _mobileSectionTitle(_section),
            subtitle: subtitle,
            includeTopSafeArea: !widget.hasCustomWindowControls,
            scrollController: _mobileScrollController,
            leading: ctrl.activeProject == null
                ? null
                : KeyedSubtree(
                    key: widget.returnToCanvasButtonKey,
                    child: AetherIconButton(
                      key: const ValueKey('home_return_canvas_btn'),
                      icon: AetherIcons.arrowBack,
                      semanticLabel: '返回画布',
                      size: AetherControlSize.standard,
                      variant: AetherIconButtonVariant.standard,
                      onPressed: widget.onReturnToCanvas,
                    ),
                  ),
            actions: [
              AetherIconButton(
                key: const ValueKey('home_search_btn'),
                icon: _searchExpanded ? AetherIcons.close : AetherIcons.search,
                semanticLabel: _searchExpanded ? '关闭搜索' : '搜索项目',
                selected: _searchExpanded,
                size: AetherControlSize.standard,
                variant: _searchExpanded
                    ? AetherIconButtonVariant.tonal
                    : AetherIconButtonVariant.standard,
                onPressed: _searchExpanded ? _closeSearch : _openSearch,
              ),
              if (_section == ProjectHomeSection.trash && trashCount > 0)
                AetherIconButton(
                  key: const ValueKey('home_empty_trash_btn'),
                  icon: AetherIcons.deleteForever,
                  semanticLabel: '清空回收站',
                  tone: AetherTone.danger,
                  size: AetherControlSize.standard,
                  variant: AetherIconButtonVariant.standard,
                  onPressed: () => unawaited(_handleEmptyTrash()),
                ),
              AetherMenu(
                width: 236,
                adaptToMobileSheet: true,
                items: _buildMobileOverflowMenuEntries(context, ctrl),
                trigger: (_, open) => AetherIconButton(
                  key: const ValueKey('home_mobile_more_btn'),
                  icon: AetherIcons.moreVert,
                  semanticLabel: '更多与设置',
                  size: AetherControlSize.standard,
                  variant: AetherIconButtonVariant.standard,
                  onPressed: open,
                ),
              ),
            ],
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _searchExpanded
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: AetherTextField(
                          key: const ValueKey('home_search_field'),
                          controller: _searchController,
                          focusNode: _searchFocusNode,
                          hintText: '搜索导图名称...',
                          leadingIcon: AetherIcons.search,
                          pill: true,
                          clearable: true,
                          textInputAction: TextInputAction.search,
                          onChanged: (v) => setState(() => _searchQuery = v),
                          onSubmitted: (_) => _searchFocusNode.unfocus(),
                        ),
                      ),
                      const SizedBox(width: 6),
                      if (widget.onOpenGlobalSearch != null)
                        _globalSearchButton(),
                      AetherButton(
                        key: const ValueKey('home_search_close_btn'),
                        label: '取消',
                        variant: AetherButtonVariant.text,
                        tone: AetherTone.neutral,
                        size: AetherControlSize.small,
                        onPressed: _closeSearch,
                      ),
                    ],
                  ),
                )
              : const SizedBox.shrink(),
        ),
        Expanded(
          child: Stack(
            children: [
              KeyedSubtree(
                key: widget.projectGridKey,
                child: AetherPullToRefresh(
                  onRefresh: () => _handleMobilePullRefresh(ctrl),
                  child: _buildMobilePhoneList(context, ctrl, visibleItems),
                ),
              ),
              if (!keyboardOpen)
                Positioned(
                  right: 16,
                  bottom: 16,
                  child: AetherFabMenu(
                    key: const ValueKey('home_mobile_fab_menu'),
                    variant: AetherButtonVariant.filled,
                    tone: AetherTone.primary,
                    items: <AetherFabMenuItem>[
                      AetherFabMenuItem(
                        '新建导图',
                        icon: AetherIcons.add,
                        onPressed: () => unawaited(widget.onCreateProject()),
                      ),
                      AetherFabMenuItem(
                        'AI 一键生成',
                        icon: AetherIcons.autoAwesome,
                        onPressed: () =>
                            unawaited(widget.onAiGenerateProject()),
                      ),
                      AetherFabMenuItem(
                        '导入本地文件',
                        icon: AetherIcons.fileOpen,
                        onPressed: () => unawaited(widget.onImportLocalFile()),
                      ),
                      if (widget.onOpenSharedLink != null)
                        AetherFabMenuItem(
                          '打开分享链接',
                          icon: AetherIcons.link,
                          onPressed: () =>
                              unawaited(widget.onOpenSharedLink!()),
                        ),
                      if (widget.onOpenShareLinksManager != null)
                        AetherFabMenuItem(
                          ctrl.activeShareLinkCount > 0
                              ? '管理分享链接 (${ctrl.activeShareLinkCount})'
                              : '管理分享链接',
                          icon: AetherIcons.history,
                          onPressed: widget.onOpenShareLinksManager!,
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (!keyboardOpen)
          AetherNavigationBar(
            key: const ValueKey('home_mobile_nav_bar'),
            variant: AetherNavigationBarVariant.docked,
            selectedIndex: _section.index,
            onChanged: (index) =>
                _selectSection(ProjectHomeSection.values[index]),
            onReselected: (_) => _scrollMobileToTop(),
            items: [
              const AetherNavigationItem('最近', AetherIcons.history),
              const AetherNavigationItem('全部', AetherIcons.folder),
              const AetherNavigationItem('收藏', AetherIcons.star),
              AetherNavigationItem(
                '回收站',
                AetherIcons.delete,
                badge: trashCount > 0
                    ? AetherBadge(count: trashCount, tone: AetherTone.danger)
                    : null,
              ),
            ],
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final ctrl = widget.controller;
    final visibleItems = _resolveProjects(ctrl);

    return Material(
      key: const ValueKey('project_home_page'),
      color: colors.surface,
      child: AetherOverlayAnchor(
        controller: _drawerOverlayController,
        layer: AetherOverlayLayer.drawer,
        modal: true,
        dismissible: true,
        dismissOnOutsideClick: true,
        morphEnabled: false,
        scrimFactor: _zeroScrim,
        onCancel: () {
          if (_mobileDrawerOpen) {
            setState(() => _mobileDrawerOpen = false);
          }
        },
        builder: (context, anchor, viewport, controller) {
          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fromRect(
                rect: anchor,
                child: SafeArea(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Positioned.fill(
                        child: GestureDetector(
                          key: const ValueKey('project_home_drawer_scrim'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () =>
                              setState(() => _mobileDrawerOpen = false),
                          child: ColoredBox(
                            color: Colors.black.withValues(alpha: 0.36),
                          ),
                        ),
                      ),
                      Positioned(
                        top: 0,
                        bottom: 0,
                        left: 0,
                        child: _buildSidebar(context, ctrl, isDrawer: true),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isMobilePhone = constraints.maxWidth < 600.0;
            if (isMobilePhone) {
              _scheduleDrawerOverlaySync(false);
              return _buildMobilePhoneLayout(context, ctrl, visibleItems);
            }

            final isNarrow = constraints.maxWidth < 760.0;
            _scheduleDrawerOverlaySync(isNarrow && _mobileDrawerOpen);
            return SafeArea(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!isNarrow) _buildSidebar(context, ctrl),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildHeaderBar(
                          context,
                          ctrl,
                          isNarrow: isNarrow,
                          visibleCount: visibleItems.length,
                        ),
                        if (isNarrow) _buildMobileQuickBar(context, ctrl),
                        Expanded(
                          child: KeyedSubtree(
                            key: widget.projectGridKey,
                            child: _buildProjectGrid(
                              context,
                              ctrl,
                              visibleItems,
                              isNarrow: isNarrow,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _HomeAccountTile extends StatelessWidget {
  const _HomeAccountTile({
    required this.connected,
    required this.accountLabel,
    required this.subtitle,
    required this.onPressed,
  });

  final bool connected;
  final String accountLabel;
  final String subtitle;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final initial = connected && accountLabel.length > 1
        ? accountLabel.substring(1, 2).toUpperCase()
        : 'E';

    return AetherListItem(
      key: const ValueKey('home_account_tile'),
      title: accountLabel,
      subtitle: subtitle,
      leading: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: connected
              ? colors.primaryContainer
              : colors.surfaceContainerHighest,
        ),
        alignment: Alignment.center,
        child: connected
            ? Text(
                initial,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: colors.onPrimaryContainer,
                ),
              )
            : AetherIcon(
                AetherIcons.accountCircle,
                size: 16,
                color: colors.onSurfaceVariant,
              ),
      ),
      trailing: connected
          ? const AetherBadge(
              dot: true,
              bordered: false,
              tone: AetherTone.success,
            )
          : AetherIcon(
              AetherIcons.chevronRight,
              size: 16,
              color: colors.onSurfaceVariant,
            ),
      onPressed: onPressed,
    );
  }
}

class _HomeNavTile extends StatelessWidget {
  const _HomeNavTile({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onPressed,
    this.count,
    this.indent = 0,
    this.trailing,
  });

  final AetherIconName icon;
  final String label;
  final bool selected;
  final VoidCallback onPressed;
  final int? count;
  final double indent;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final content = AetherListItem(
      title: label,
      leadingIcon: icon,
      leadingIconFilled: selected,
      selected: selected,
      tone: selected ? AetherTone.primary : AetherTone.neutral,
      trailing: trailing,
      trailingText: trailing == null && count != null ? '$count' : null,
      onPressed: onPressed,
    );
    if (indent <= 0) return content;
    return Padding(
      padding: EdgeInsets.only(left: indent),
      child: content,
    );
  }
}

class _HomeAiStatusTile extends StatelessWidget {
  const _HomeAiStatusTile({
    required this.configured,
    required this.modelLabel,
    required this.onPressed,
  });

  final bool configured;
  final String modelLabel;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return AetherListItem(
      key: const ValueKey('home_ai_status_tile'),
      title: 'AI 助手',
      leadingIcon: AetherIcons.autoAwesome,
      tone: configured ? AetherTone.primary : AetherTone.neutral,
      trailingText: modelLabel,
      trailingIcon: AetherIcons.chevronRight,
      onPressed: onPressed,
    );
  }
}

class _NewProjectCard extends StatelessWidget {
  const _NewProjectCard({
    super.key,
    required this.onPressed,
  });

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: AetherCard(
            variant: AetherCardVariant.outlined,
            borderRadius: BorderRadius.circular(12),
            padding: EdgeInsets.zero,
            onPressed: onPressed,
            child: Center(
              child: AetherIcon(
                AetherIcons.add,
                size: 32,
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          '新建项目',
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: colors.onSurface,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          '空白画布快速开始',
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11.5,
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

List<AetherMenuEntry> _buildProjectCardMenuEntries({
  required ProjectSummary summary,
  required VoidCallback onOpen,
  required VoidCallback onToggleStar,
  required VoidCallback onRename,
  required VoidCallback onDuplicate,
  required VoidCallback onExport,
  required VoidCallback? onShare,
  required VoidCallback onMoveToTrash,
  required VoidCallback onRestore,
  required VoidCallback onPermanentDelete,
}) {
  if (summary.isTrashed) {
    return <AetherMenuEntry>[
      AetherMenuItem(
        '恢复项目',
        icon: AetherIcons.restoreFromTrash,
        onPressed: onRestore,
      ),
      const AetherMenuSeparator(),
      AetherMenuItem(
        '彻底删除',
        icon: AetherIcons.deleteForever,
        destructive: true,
        onPressed: onPermanentDelete,
      ),
    ];
  }
  return <AetherMenuEntry>[
    AetherMenuItem(
      '打开项目',
      icon: AetherIcons.folderOpen,
      onPressed: onOpen,
    ),
    AetherMenuItem(
      summary.isStarred ? '取消星标' : '标星收藏',
      icon: AetherIcons.star,
      onPressed: onToggleStar,
    ),
    const AetherMenuSeparator(),
    AetherMenuItem(
      '重命名',
      icon: AetherIcons.edit,
      onPressed: onRename,
    ),
    AetherMenuItem(
      '复制副本',
      icon: AetherIcons.contentCopy,
      onPressed: onDuplicate,
    ),
    AetherMenuItem(
      '导出文件...',
      icon: AetherIcons.download,
      onPressed: onExport,
    ),
    if (onShare != null)
      AetherMenuItem(
        '在线分享链接...',
        icon: AetherIcons.link,
        onPressed: onShare,
      ),
    const AetherMenuSeparator(),
    AetherMenuItem(
      '移入回收站',
      icon: AetherIcons.delete,
      destructive: true,
      onPressed: onMoveToTrash,
    ),
  ];
}

class _MobileQuickCreateCard extends StatelessWidget {
  const _MobileQuickCreateCard({
    super.key,
    required this.onCreate,
  });

  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    return AetherCard(
      variant: AetherCardVariant.outlined,
      compact: true,
      magneticHover: false,
      elevateOnHover: false,
      borderRadius: BorderRadius.circular(14),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      onPressed: onCreate,
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: colors.primaryContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: AetherIcon(
              AetherIcons.add,
              size: 22,
              color: colors.onPrimaryContainer,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '新建导图',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '空白画布快速开始，或点击右下角展开更多创建方式',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          AetherIcon(
            AetherIcons.chevronRight,
            size: 18,
            color: colors.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}

class _SwipeActionPane extends StatelessWidget {
  const _SwipeActionPane({
    required this.background,
    required this.foreground,
    required this.icon,
    required this.label,
    required this.onTap,
    this.iconFilled = false,
  });

  final Color background;
  final Color foreground;
  final AetherIconName icon;
  final String label;
  final VoidCallback onTap;
  final bool iconFilled;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ColoredBox(
          color: background,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 4,
              children: [
                AetherIcon(
                  icon,
                  filled: iconFilled,
                  size: 20,
                  color: foreground,
                ),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: foreground,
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

class _MobileProjectListCard extends StatefulWidget {
  const _MobileProjectListCard({
    super.key,
    required this.controller,
    required this.summary,
    required this.accentColor,
    required this.isActive,
    required this.isCloudSynced,
    required this.subtitle,
    required this.onOpen,
    required this.onToggleStar,
    required this.onRename,
    required this.onDuplicate,
    required this.onExport,
    this.onShare,
    required this.onMoveToTrash,
    required this.onRestore,
    required this.onPermanentDelete,
  });

  final MindMapController controller;
  final ProjectSummary summary;
  final Color accentColor;
  final bool isActive;
  final bool isCloudSynced;
  final String subtitle;
  final VoidCallback onOpen;
  final VoidCallback onToggleStar;
  final VoidCallback onRename;
  final VoidCallback onDuplicate;
  final VoidCallback onExport;
  final VoidCallback? onShare;
  final VoidCallback onMoveToTrash;
  final VoidCallback onRestore;
  final VoidCallback onPermanentDelete;

  @override
  State<_MobileProjectListCard> createState() => _MobileProjectListCardState();
}

mixin _ProjectSnapshotMixin<T extends StatefulWidget> on State<T> {
  Future<MindMapProject?>? _snapshotFuture;
  DateTime? _loadedUpdatedAt;

  MindMapController get snapshotController;
  ProjectSummary get snapshotSummary;

  @override
  void initState() {
    super.initState();
    _ensureSnapshotFuture();
  }

  void refreshSnapshotIfNeeded(ProjectSummary previousSummary) {
    if (previousSummary.id != snapshotSummary.id ||
        _loadedUpdatedAt != snapshotSummary.updatedAt) {
      _ensureSnapshotFuture();
    }
  }

  void _ensureSnapshotFuture() {
    _loadedUpdatedAt = snapshotSummary.updatedAt;
    _snapshotFuture = snapshotController.loadProjectSnapshot(snapshotSummary.id);
  }
}

class _MobileProjectListCardState extends State<_MobileProjectListCard>
    with _ProjectSnapshotMixin<_MobileProjectListCard> {
  final AetherOverlayController _menuController = AetherOverlayController();

  @override
  MindMapController get snapshotController => widget.controller;

  @override
  ProjectSummary get snapshotSummary => widget.summary;

  @override
  void didUpdateWidget(covariant _MobileProjectListCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    refreshSnapshotIfNeeded(oldWidget.summary);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final isDark = scheme.brightness == Brightness.dark;
    final summary = widget.summary;
    final activeSnap = widget.controller.activeProject?.id == summary.id
        ? widget.controller.activeProject
        : null;
    final radius = BorderRadius.circular(14);
    final cardSurface =
        isDark ? colors.surfaceContainerLow : colors.surfaceContainerLowest;
    final borderColor = widget.isActive
        ? colors.primary
        : scheme.outlineVariant.withValues(alpha: isDark ? 0.36 : 0.56);

    final leadingActions = summary.isTrashed
        ? <Widget>[
            _SwipeActionPane(
              background: colors.success,
              foreground: colors.onSuccess,
              icon: AetherIcons.restoreFromTrash,
              label: '恢复',
              onTap: widget.onRestore,
            ),
          ]
        : <Widget>[
            _SwipeActionPane(
              background: colors.warning,
              foreground: colors.onWarning,
              icon: AetherIcons.star,
              iconFilled: !summary.isStarred,
              label: summary.isStarred ? '取消收藏' : '收藏',
              onTap: widget.onToggleStar,
            ),
          ];

    final trailingActions = summary.isTrashed
        ? <Widget>[
            _SwipeActionPane(
              background: colors.danger,
              foreground: colors.onDanger,
              icon: AetherIcons.deleteForever,
              label: '永久删除',
              onTap: widget.onPermanentDelete,
            ),
          ]
        : <Widget>[
            _SwipeActionPane(
              background: colors.danger,
              foreground: colors.onDanger,
              icon: AetherIcons.delete,
              label: '回收站',
              onTap: widget.onMoveToTrash,
            ),
          ];

    final menuEntries = _buildProjectCardMenuEntries(
      summary: summary,
      onOpen: widget.onOpen,
      onToggleStar: widget.onToggleStar,
      onRename: widget.onRename,
      onDuplicate: widget.onDuplicate,
      onExport: widget.onExport,
      onShare: widget.onShare,
      onMoveToTrash: widget.onMoveToTrash,
      onRestore: widget.onRestore,
      onPermanentDelete: widget.onPermanentDelete,
    );

    return ClipRRect(
      borderRadius: radius,
      child: AetherSwipeListItem(
        actionWidth: 80,
        leadingActions: leadingActions,
        trailingActions: trailingActions,
        onFullLeading: summary.isTrashed ? widget.onRestore : widget.onToggleStar,
        onFullTrailing:
            summary.isTrashed ? widget.onPermanentDelete : widget.onMoveToTrash,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onOpen,
          onLongPressStart: (details) {
            unawaited(HapticFeedback.mediumImpact());
            _menuController.openAt(details.globalPosition);
          },
          onSecondaryTapDown: (details) {
            _menuController.openAt(details.globalPosition);
          },
          child: Container(
            decoration: BoxDecoration(
              color: cardSurface,
              borderRadius: radius,
              border: Border.all(
                color: borderColor,
                width: widget.isActive ? 1.5 : 1.0,
              ),
            ),
            padding: const EdgeInsets.fromLTRB(10, 10, 6, 10),
            child: Row(
              children: [
                // 左侧实时微缩导图预览
                SizedBox(
                  width: 92,
                  height: 66,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(9),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: scheme.outlineVariant.withValues(
                            alpha: isDark ? 0.30 : 0.42,
                          ),
                        ),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (activeSnap != null)
                            ProjectThumbnailPreview(
                              project: activeSnap,
                              accentColor: widget.accentColor,
                            )
                          else
                            FutureBuilder<MindMapProject?>(
                              future: _snapshotFuture,
                              builder: (context, snap) {
                                final proj = snap.data;
                                if (proj == null) {
                                  return ColoredBox(
                                    color: isDark
                                        ? const Color(0xFF1F2430)
                                        : colors.surfaceContainerLow,
                                    child: const Center(
                                      child: AetherBusyIndicator(size: 16),
                                    ),
                                  );
                                }
                                return ProjectThumbnailPreview(
                                  project: proj,
                                  accentColor: widget.accentColor,
                                );
                              },
                            ),
                          if (widget.isActive)
                            Positioned(
                              top: 4,
                              left: 4,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.primary.withValues(alpha: 0.92),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  '当前',
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w700,
                                    color: colors.onPrimary,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                // 中部标题、星标与元信息
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              summary.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: colors.onSurface,
                              ),
                            ),
                          ),
                          if (summary.isStarred && !summary.isTrashed) ...[
                            const SizedBox(width: 6),
                            AetherIcon(
                              AetherIcons.star,
                              filled: true,
                              size: 15,
                              color: colors.warning,
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          AetherIcon(
                            widget.isCloudSynced
                                ? AetherIcons.cloudDone
                                : AetherIcons.computer,
                            size: 13.5,
                            color: widget.isCloudSynced
                                ? colors.primary
                                : colors.onSurfaceVariant,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              widget.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.onSurfaceVariant,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 2),
                // 右侧原生底部表单菜单按钮
                AetherMenu(
                  controller: _menuController,
                  width: 210,
                  adaptToMobileSheet: true,
                  items: menuEntries,
                  trigger: (_, openMenu) => AetherIconButton(
                    key: ValueKey('home_card_menu_${summary.id}'),
                    icon: AetherIcons.moreVert,
                    semanticLabel: '更多项目操作',
                    size: AetherControlSize.small,
                    variant: AetherIconButtonVariant.standard,
                    onPressed: openMenu,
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

class _ProjectGridCard extends StatefulWidget {
  const _ProjectGridCard({
    super.key,
    required this.controller,
    required this.summary,
    required this.accentColor,
    required this.isActive,
    required this.isCloudSynced,
    required this.subtitle,
    required this.onOpen,
    required this.onToggleStar,
    required this.onRename,
    required this.onDuplicate,
    required this.onExport,
    this.onShare,
    required this.onMoveToTrash,
    required this.onRestore,
    required this.onPermanentDelete,
  });

  final MindMapController controller;
  final ProjectSummary summary;
  final Color accentColor;
  final bool isActive;
  final bool isCloudSynced;
  final String subtitle;
  final VoidCallback onOpen;
  final VoidCallback onToggleStar;
  final VoidCallback onRename;
  final VoidCallback onDuplicate;
  final VoidCallback onExport;
  final VoidCallback? onShare;
  final VoidCallback onMoveToTrash;
  final VoidCallback onRestore;
  final VoidCallback onPermanentDelete;

  @override
  State<_ProjectGridCard> createState() => _ProjectGridCardState();
}

class _ProjectGridCardState extends State<_ProjectGridCard>
    with _ProjectSnapshotMixin<_ProjectGridCard> {
  final AetherOverlayController _menuController = AetherOverlayController();
  bool _hovered = false;

  @override
  MindMapController get snapshotController => widget.controller;

  @override
  ProjectSummary get snapshotSummary => widget.summary;

  @override
  void didUpdateWidget(covariant _ProjectGridCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    refreshSnapshotIfNeeded(oldWidget.summary);
  }

  List<AetherMenuEntry> _buildCardMenuItems() => _buildProjectCardMenuEntries(
        summary: widget.summary,
        onOpen: widget.onOpen,
        onToggleStar: widget.onToggleStar,
        onRename: widget.onRename,
        onDuplicate: widget.onDuplicate,
        onExport: widget.onExport,
        onShare: widget.onShare,
        onMoveToTrash: widget.onMoveToTrash,
        onRestore: widget.onRestore,
        onPermanentDelete: widget.onPermanentDelete,
      );

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final isDark = scheme.brightness == Brightness.dark;
    final activeSnap = widget.controller.activeProject?.id == widget.summary.id
        ? widget.controller.activeProject
        : null;

    final showActions = _hovered ||
        AetherTheme.modalityOf(context).hoverSuppressed ||
        widget.summary.isStarred ||
        widget.summary.isTrashed;

    return AetherMenu(
      controller: _menuController,
      width: 196,
      adaptToMobileSheet: true,
      items: _buildCardMenuItems(),
      trigger: (_, openMenu) => MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: GestureDetector(
                onLongPressStart: (details) {
                  unawaited(HapticFeedback.mediumImpact());
                  _menuController.openAt(details.globalPosition);
                },
                child: AetherCard(
                  variant: AetherCardVariant.elevated,
                  selected: widget.isActive,
                  borderRadius: BorderRadius.circular(12),
                  padding: EdgeInsets.zero,
                  onPressed: widget.onOpen,
                  child: ClipRRect(
                  borderRadius: BorderRadius.circular(11),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (activeSnap != null)
                        ProjectThumbnailPreview(
                          project: activeSnap,
                          accentColor: widget.accentColor,
                        )
                      else
                        FutureBuilder<MindMapProject?>(
                          future: _snapshotFuture,
                          builder: (context, snap) {
                            final proj = snap.data;
                            if (proj == null) {
                              return ColoredBox(
                                color: isDark
                                    ? const Color(0xFF1F2430)
                                    : colors.surfaceContainerLow,
                                child: const Center(
                                  child: AetherBusyIndicator(size: 18),
                                ),
                              );
                            }
                            return ProjectThumbnailPreview(
                              project: proj,
                              accentColor: widget.accentColor,
                            );
                          },
                        ),
                      // 左上角：当前打开标识
                      if (widget.isActive)
                        Positioned(
                          top: 8,
                          left: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: colors.primary.withValues(alpha: 0.90),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '当前',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: colors.onPrimary,
                              ),
                            ),
                          ),
                        ),
                      // 右上角：悬浮快捷操作（标星 + 更多菜单，回收站下为恢复 + 删除）
                      Positioned(
                        top: 6,
                        right: 6,
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 140),
                          opacity: showActions ? 1.0 : 0.0,
                          child: IgnorePointer(
                            ignoring: !showActions,
                            child: Container(
                            decoration: BoxDecoration(
                              color: (isDark
                                      ? const Color(0xFF141821)
                                      : Colors.white)
                                  .withValues(alpha: 0.88),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: scheme.outlineVariant
                                    .withValues(alpha: 0.35),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: widget.summary.isTrashed
                                  ? [
                                      ExMindTooltip(
                                        message: '恢复项目',
                                        child: AetherIconButton(
                                          key: ValueKey(
                                            'home_restore_${widget.summary.id}',
                                          ),
                                          icon: AetherIcons.restoreFromTrash,
                                          semanticLabel: '恢复项目',
                                          size: AetherControlSize.small,
                                          variant:
                                              AetherIconButtonVariant.standard,
                                          onPressed: widget.onRestore,
                                        ),
                                      ),
                                      ExMindTooltip(
                                        message: '彻底删除',
                                        child: AetherIconButton(
                                          key: ValueKey(
                                            'home_perm_delete_${widget.summary.id}',
                                          ),
                                          icon: AetherIcons.deleteForever,
                                          semanticLabel: '彻底删除',
                                          size: AetherControlSize.small,
                                          tone: AetherTone.danger,
                                          variant:
                                              AetherIconButtonVariant.standard,
                                          onPressed: widget.onPermanentDelete,
                                        ),
                                      ),
                                    ]
                                  : [
                                      ExMindTooltip(
                                        message: widget.summary.isStarred
                                            ? '取消星标'
                                            : '标星收藏',
                                        child: AetherIconButton(
                                          key: ValueKey(
                                            'home_star_${widget.summary.id}',
                                          ),
                                          icon: AetherIcons.star,
                                          semanticLabel:
                                              widget.summary.isStarred
                                                  ? '取消星标'
                                                  : '标星收藏',
                                          selected: widget.summary.isStarred,
                                          tone: widget.summary.isStarred
                                              ? AetherTone.warning
                                              : AetherTone.neutral,
                                          size: AetherControlSize.small,
                                          variant:
                                              AetherIconButtonVariant.standard,
                                          onPressed: widget.onToggleStar,
                                        ),
                                      ),
                                      ExMindTooltip(
                                        message: '更多操作',
                                        child: AetherIconButton(
                                          key: ValueKey(
                                            'home_card_menu_${widget.summary.id}',
                                          ),
                                          icon: AetherIcons.moreHoriz,
                                          semanticLabel: '更多项目操作',
                                          size: AetherControlSize.small,
                                          variant:
                                              AetherIconButtonVariant.standard,
                                          onPressed: openMenu,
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
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                AetherIcon(
                  widget.isCloudSynced
                      ? AetherIcons.cloudDone
                      : AetherIcons.computer,
                  size: 14,
                  color: widget.isCloudSynced
                      ? colors.primary
                      : colors.onSurfaceVariant,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    widget.summary.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              widget.subtitle,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                color: colors.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
