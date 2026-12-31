import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/markdown_node_content.dart';
import '../models/mind_map_project.dart';
import '../models/mind_node.dart';
import '../services/attachment_service.dart';
import '../services/harness_bridge_service.dart';
import '../state/mind_map_controller.dart';
import '../theme/contrast_colors.dart';
import '../theme/node_palette.dart';
import 'exmind_tooltip.dart';
import 'inbox_triage_tab.dart';

/// 左侧可收起全局导航栏（四标签：大纲 / AI 监视 / 资料 / 收集箱），与右侧检视器对称共享 AetherUI 视觉规范。
class LeftGlobalSidebar extends StatelessWidget {
  const LeftGlobalSidebar({
    super.key,
    required this.controller,
    required this.tabIndex,
    required this.onTabChanged,
    required this.onClose,
    required this.onFocusNode,
    required this.onStartEditNode,
    required this.onOpenNodeDetails,
    required this.onJumpBackHarness,
    required this.onOpenMcpSettings,
    required this.onOpenDeliverablesHub,
    this.onOpenQuickCapture,
    this.isMobileSheet = false,
    this.onSelectSheet,
    this.onAddSheet,
    this.onRenameSheet,
    this.onDeleteSheet,
  });

  final MindMapController controller;
  final int tabIndex;
  final ValueChanged<int> onTabChanged;
  final VoidCallback onClose;
  final ValueChanged<String> onFocusNode;
  final ValueChanged<String> onStartEditNode;
  final ValueChanged<String> onOpenNodeDetails;
  final ValueChanged<String> onJumpBackHarness;
  final VoidCallback onOpenMcpSettings;
  final VoidCallback onOpenDeliverablesHub;
  final VoidCallback? onOpenQuickCapture;
  final bool isMobileSheet;
  final ValueChanged<String>? onSelectSheet;
  final VoidCallback? onAddSheet;
  final void Function(MindCanvasSheet sheet)? onRenameSheet;
  final ValueChanged<String>? onDeleteSheet;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final project = controller.activeProject;
    final inboxCount = controller.inboxUnreadCount;

    return Material(
      type: isMobileSheet ? MaterialType.transparency : MaterialType.canvas,
      color: isMobileSheet ? null : colors.surfaceContainerLow,
      child: Column(
        children: [
          Padding(
            padding: isMobileSheet
                ? const EdgeInsets.fromLTRB(12, 2, 8, 8)
                : const EdgeInsets.fromLTRB(12, 8, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: _LeftSidebarTabSwitcher(
                    tabIndex: tabIndex,
                    inboxCount: inboxCount,
                    onTabChanged: onTabChanged,
                  ),
                ),
                const SizedBox(width: 4),
                ExMindTooltip(
                  message: '收起左侧导航栏 (Ctrl+\\)',
                  child: AetherIconButton(
                    key: const ValueKey('close_left_sidebar_btn'),
                    icon: AetherIcons.close,
                    semanticLabel: '收起左侧导航栏',
                    size: AetherControlSize.small,
                    onPressed: onClose,
                  ),
                ),
              ],
            ),
          ),
          if (isMobileSheet && onSelectSheet != null && project != null) ...[
            const AetherDivider(),
            _MobileSheetSwitcherBar(
              sheets: project.resolvedSheets,
              activeSheetId: project.activeSheetId,
              onSelectSheet: onSelectSheet!,
              onAddSheet: onAddSheet,
              onRenameSheet: onRenameSheet,
              onDeleteSheet: onDeleteSheet,
            ),
          ],
          const AetherDivider(),
          Expanded(
            child: tabIndex == 3
                ? InboxTriageTab(
                    controller: controller,
                    onOpenQuickCapture: onOpenQuickCapture,
                  )
                : (project == null
                    ? const Center(child: AetherBusyIndicator(size: 24))
                    : switch (tabIndex) {
                        1 => _AiMonitorTab(
                            controller: controller,
                            project: project,
                            onFocusNode: onFocusNode,
                            onOpenNodeDetails: onOpenNodeDetails,
                            onJumpBackHarness: onJumpBackHarness,
                            onOpenMcpSettings: onOpenMcpSettings,
                          ),
                        2 => _MaterialsTab(
                            controller: controller,
                            project: project,
                            onFocusNode: onFocusNode,
                          ),
                        _ => _OutlineTab(
                            controller: controller,
                            project: project,
                            onFocusNode: onFocusNode,
                            onStartEditNode: onStartEditNode,
                          ),
                      }),
          ),
          if (tabIndex != 3) ...[
            const AetherDivider(),
            Padding(
              padding: EdgeInsets.fromLTRB(12, 8, 12, isMobileSheet ? 10 : 12),
              child: SizedBox(
                width: double.infinity,
                child: AetherButton(
                  label: '跨项目交付物汇总',
                  leadingIcon: AetherIcons.workspacePremium,
                  variant: AetherButtonVariant.tonal,
                  size: AetherControlSize.small,
                  onPressed: onOpenDeliverablesHub,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 左侧栏四标签分段切换器（大纲 / AI 监视 / 资料 / 收集箱 + 未归档计数角标）。
class _LeftSidebarTabSwitcher extends StatelessWidget {
  const _LeftSidebarTabSwitcher({
    required this.tabIndex,
    required this.inboxCount,
    required this.onTabChanged,
  });

  final int tabIndex;
  final int inboxCount;
  final ValueChanged<int> onTabChanged;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final isDark = colors.scheme.brightness == Brightness.dark;
    const items = <({int index, String label, AetherIcons icon})>[
      (index: 0, label: '大纲', icon: AetherIcons.accountTree),
      (index: 1, label: 'AI 监视', icon: AetherIcons.monitoring),
      (index: 2, label: '资料', icon: AetherIcons.folderOpen),
      (index: 3, label: '收集箱', icon: AetherIcons.bolt),
    ];

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: isDark ? 0.5 : 0.65),
        ),
      ),
      child: Row(
        children: [
          for (final item in items)
            Expanded(
              child: _SidebarTabItem(
                key: ValueKey('left_sidebar_tab_${item.index}'),
                label: item.label,
                icon: item.icon,
                selected: tabIndex == item.index,
                badgeCount: item.index == 3 ? inboxCount : 0,
                onTap: () => onTabChanged(item.index),
              ),
            ),
        ],
      ),
    );
  }
}

class _SidebarTabItem extends StatelessWidget {
  const _SidebarTabItem({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.badgeCount,
    required this.onTap,
  });

  final String label;
  final AetherIcons icon;
  final bool selected;
  final int badgeCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final isDark = colors.scheme.brightness == Brightness.dark;

    return Material(
      color: selected ? colors.surfaceContainerLowest : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: selected
            ? BorderSide(
                color: colors.outlineVariant.withValues(
                  alpha: isDark ? 0.55 : 0.65,
                ),
              )
            : BorderSide.none,
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AetherIcon(
                icon,
                size: 14,
                color: selected ? colors.primary : colors.onSurfaceVariant,
              ),
              const SizedBox(height: 2),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w500,
                        color:
                            selected ? colors.primary : colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (badgeCount > 0) ...[
                    const SizedBox(width: 2),
                    Container(
                      key: const ValueKey('left_sidebar_inbox_badge'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 0.5,
                      ),
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        badgeCount > 99 ? '99+' : '$badgeCount',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          color: colors.primary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 移动端底部抽屉专属的多画布横向切换条（单手切换、新建、长按或菜单重命名/删除）。
class _MobileSheetSwitcherBar extends StatelessWidget {
  const _MobileSheetSwitcherBar({
    required this.sheets,
    required this.activeSheetId,
    required this.onSelectSheet,
    this.onAddSheet,
    this.onRenameSheet,
    this.onDeleteSheet,
  });

  final List<MindCanvasSheet> sheets;
  final String activeSheetId;
  final ValueChanged<String> onSelectSheet;
  final VoidCallback? onAddSheet;
  final void Function(MindCanvasSheet sheet)? onRenameSheet;
  final ValueChanged<String>? onDeleteSheet;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final isTouch =
        AetherTheme.metricsOf(context).density == AetherDensity.touch;
    final canDelete = sheets.length > 1 && onDeleteSheet != null;
    final chipHeight = isTouch ? 34.0 : 28.0;

    return Container(
      key: const ValueKey('mobile_sidebar_sheet_bar'),
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
      child: Row(
        children: [
          AetherIcon(
            AetherIcons.layers,
            size: 14,
            color: colors.onSurfaceVariant,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var i = 0; i < sheets.length; i++) ...[
                    if (i > 0) const SizedBox(width: 6),
                    _MobileSheetChip(
                      key: ValueKey('mobile_sidebar_sheet_${sheets[i].id}'),
                      sheet: sheets[i],
                      selected: sheets[i].id == activeSheetId,
                      height: chipHeight,
                      onSelect: () => onSelectSheet(sheets[i].id),
                      onRename: onRenameSheet == null
                          ? null
                          : () => onRenameSheet!(sheets[i]),
                      onDelete: canDelete
                          ? () => onDeleteSheet!(sheets[i].id)
                          : null,
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (onAddSheet != null) ...[
            const SizedBox(width: 4),
            ExMindTooltip(
              message: '新建画布',
              child: AetherIconButton(
                key: const ValueKey('mobile_sidebar_add_sheet_btn'),
                icon: AetherIcons.add,
                semanticLabel: '新建画布',
                size: AetherControlSize.small,
                onPressed: onAddSheet,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MobileSheetChip extends StatelessWidget {
  const _MobileSheetChip({
    super.key,
    required this.sheet,
    required this.selected,
    required this.height,
    required this.onSelect,
    this.onRename,
    this.onDelete,
  });

  final MindCanvasSheet sheet;
  final bool selected;
  final double height;
  final VoidCallback onSelect;
  final VoidCallback? onRename;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final isDark = colors.scheme.brightness == Brightness.dark;
    final hasActions = onRename != null || onDelete != null;
    final bg = selected
        ? colors.primaryContainer
        : colors.scheme.onSurface.withValues(alpha: isDark ? 0.06 : 0.045);
    final border = selected
        ? colors.primary.withValues(alpha: isDark ? 0.45 : 0.35)
        : colors.scheme.onSurface.withValues(alpha: isDark ? 0.10 : 0.08);
    final fg = selected ? colors.onPrimaryContainer : colors.onSurface;
    final radius = BorderRadius.circular(height / 2);

    Widget buildChip(VoidCallback? openMenu) {
      return Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: radius,
          onTap: onSelect,
          onLongPress: openMenu,
          child: Container(
            height: height,
            padding: EdgeInsets.only(
              left: 10,
              right: (selected && openMenu != null) ? 4 : 10,
            ),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: radius,
              border: Border.all(color: border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 132),
                  child: Text(
                    sheet.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: fg,
                    ),
                  ),
                ),
                if (selected && openMenu != null) ...[
                  const SizedBox(width: 2),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: openMenu,
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: AetherIcon(
                        AetherIcons.moreVert,
                        size: 14,
                        color: fg,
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

    if (!hasActions) {
      return buildChip(null);
    }

    return AetherMenu(
      width: 176,
      adaptToMobileSheet: true,
      items: [
        AetherMenuSectionHeader(sheet.title),
        if (onRename != null)
          AetherMenuItem(
            '重命名画布',
            icon: AetherIcons.edit,
            onPressed: onRename,
          ),
        if (onDelete != null)
          AetherMenuItem(
            '删除画布',
            icon: AetherIcons.delete,
            destructive: true,
            onPressed: onDelete,
          ),
      ],
      trigger: (_, open) => buildChip(open),
    );
  }
}

// ── 标签一：项目大纲（交互式树形视图 + 任务过滤 + 单击定位 / 双击编辑） ──

enum _OutlineFilter {
  all,
  tasks,
  undone,
  deliverables,
}

class _OutlineRowData {
  const _OutlineRowData({
    required this.node,
    required this.depth,
    required this.parentTitle,
    required this.isFloating,
  });

  final MindNode node;
  final int depth;
  final String? parentTitle;
  final bool isFloating;
}

class _OutlineTab extends StatefulWidget {
  const _OutlineTab({
    required this.controller,
    required this.project,
    required this.onFocusNode,
    required this.onStartEditNode,
  });

  final MindMapController controller;
  final MindMapProject project;
  final ValueChanged<String> onFocusNode;
  final ValueChanged<String> onStartEditNode;

  @override
  State<_OutlineTab> createState() => _OutlineTabState();
}

class _OutlineTabState extends State<_OutlineTab> {
  final TextEditingController _queryController = TextEditingController();
  String _query = '';
  _OutlineFilter _filter = _OutlineFilter.all;

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  List<_OutlineRowData> _buildRows() {
    final project = widget.project;
    final rows = <_OutlineRowData>[];
    final visited = <String>{};
    final q = _query.trim().toLowerCase();
    final isFiltering = q.isNotEmpty || _filter != _OutlineFilter.all;

    void walk(String nodeId, int depth, String? parentTitle) {
      if (!visited.add(nodeId)) return;
      final node = project.nodes[nodeId];
      if (node == null) return;

      final plainTitle = extractPlainFirstLine(node.title);
      final matchesFilter = switch (_filter) {
        _OutlineFilter.all => true,
        _OutlineFilter.tasks => node.isTask,
        _OutlineFilter.undone => node.isTask && !node.isDone,
        _OutlineFilter.deliverables => node.isDeliverable,
      };
      final matchesQuery = q.isEmpty ||
          node.title.toLowerCase().contains(q) ||
          node.note.toLowerCase().contains(q);

      if (!isFiltering || (matchesFilter && matchesQuery)) {
        rows.add(
          _OutlineRowData(
            node: node,
            depth: isFiltering ? 0 : depth,
            parentTitle: parentTitle,
            isFloating: node.style.edgeStyle == EdgeStyle.none,
          ),
        );
      }

      if (!isFiltering && node.isCollapsed) return;
      for (final cid in node.childrenIds) {
        walk(cid, depth + 1, plainTitle);
      }
    }

    walk(project.rootNodeId, 0, null);
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final isTouch =
        AetherTheme.metricsOf(context).density == AetherDensity.touch;
    final scheme = colors.scheme;
    final ctrl = widget.controller;
    final project = widget.project;
    final progressMap = project.computeAllTaskProgress();
    final rows = _buildRows();
    final isFiltering =
        _query.trim().isNotEmpty || _filter != _OutlineFilter.all;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: AetherTextField(
            key: const ValueKey('outline_search_field'),
            controller: _queryController,
            size: AetherControlSize.small,
            hintText: '筛选节点标题或备注...',
            leadingIcon: AetherIcons.search,
            clearable: true,
            textInputAction: TextInputAction.search,
            scrollPadding: const EdgeInsets.only(bottom: 96),
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      AetherTag(
                        label: '全部',
                        checked: _filter == _OutlineFilter.all,
                        onChanged: (_) =>
                            setState(() => _filter = _OutlineFilter.all),
                        showCheckmark: false,
                        size: AetherControlSize.small,
                      ),
                      const SizedBox(width: 4),
                      AetherTag(
                        label: '任务',
                        checked: _filter == _OutlineFilter.tasks,
                        onChanged: (_) =>
                            setState(() => _filter = _OutlineFilter.tasks),
                        showCheckmark: false,
                        size: AetherControlSize.small,
                      ),
                      const SizedBox(width: 4),
                      AetherTag(
                        label: '待办',
                        checked: _filter == _OutlineFilter.undone,
                        onChanged: (_) =>
                            setState(() => _filter = _OutlineFilter.undone),
                        showCheckmark: false,
                        size: AetherControlSize.small,
                      ),
                      const SizedBox(width: 4),
                      AetherTag(
                        label: '交付物',
                        checked: _filter == _OutlineFilter.deliverables,
                        onChanged: (_) => setState(
                          () => _filter = _OutlineFilter.deliverables,
                        ),
                        showCheckmark: false,
                        size: AetherControlSize.small,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 4),
              ExMindTooltip(
                message: '展开全部节点',
                child: AetherIconButton(
                  icon: AetherIcons.unfoldMore,
                  semanticLabel: '展开全部节点',
                  size: AetherControlSize.small,
                  onPressed: ctrl.expandAllNodes,
                ),
              ),
              ExMindTooltip(
                message: '折叠到一级分支',
                child: AetherIconButton(
                  icon: AetherIcons.unfoldLess,
                  semanticLabel: '折叠到一级分支',
                  size: AetherControlSize.small,
                  onPressed: ctrl.collapseToLevelOne,
                ),
              ),
            ],
          ),
        ),
        const AetherDivider(),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: AetherEmptyState(
                      illustration: AetherIcon(
                        AetherIcons.accountTree,
                        size: 30,
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.55),
                      ),
                      title: isFiltering ? '没有匹配的节点' : '暂无节点',
                      description: isFiltering
                          ? '尝试调整筛选条件或清空搜索关键词。'
                          : '在画布中添加主题节点后，大纲结构将自动同步展示。',
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 6,
                  ),
                  itemCount: rows.length,
                  itemBuilder: (context, index) {
                    final row = rows[index];
                    final node = row.node;
                    final isSelected = ctrl.isNodeSelected(node.id);
                    final accent = NodePalette.resolveBranchColor(
                      project,
                      node.id,
                      scheme.primary,
                    );
                    final progress = progressMap[node.id] ?? TaskProgress.empty;
                    final title = extractPlainFirstLine(node.title);
                    final indent =
                        (row.depth.clamp(0, 6)) * (isTouch ? 10.0 : 13.0);

                    return _OutlineNodeTile(
                      node: node,
                      title: title.isEmpty ? '未命名主题' : title,
                      parentBreadcrumb: isFiltering ? row.parentTitle : null,
                      indent: indent,
                      accent: accent,
                      isSelected: isSelected,
                      isFloating: row.isFloating,
                      showChevron: !isFiltering && node.hasChildren,
                      progress: progress,
                      onTap: () => widget.onFocusNode(node.id),
                      onDoubleTap: () => widget.onStartEditNode(node.id),
                      onToggleCollapse: () => ctrl.toggleCollapse(node.id),
                      onToggleDone: () => ctrl.toggleDone(node.id),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _OutlineNodeTile extends StatefulWidget {
  const _OutlineNodeTile({
    required this.node,
    required this.title,
    required this.parentBreadcrumb,
    required this.indent,
    required this.accent,
    required this.isSelected,
    required this.isFloating,
    required this.showChevron,
    required this.progress,
    required this.onTap,
    required this.onDoubleTap,
    required this.onToggleCollapse,
    required this.onToggleDone,
  });

  final MindNode node;
  final String title;
  final String? parentBreadcrumb;
  final double indent;
  final Color accent;
  final bool isSelected;
  final bool isFloating;
  final bool showChevron;
  final TaskProgress progress;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;
  final VoidCallback onToggleCollapse;
  final VoidCallback onToggleDone;

  @override
  State<_OutlineNodeTile> createState() => _OutlineNodeTileState();
}

class _OutlineNodeTileState extends State<_OutlineNodeTile> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isTouch =
        AetherTheme.metricsOf(context).density == AetherDensity.touch;
    final node = widget.node;
    final harness = node.harness;
    final radius = BorderRadius.circular(8);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onDoubleTap: widget.onDoubleTap,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          child: AetherStateLayer(
            hovered: _hovered,
            pressed: _pressed,
            selected: widget.isSelected,
            color: widget.isSelected ? scheme.primary : null,
            borderRadius: radius,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                6 + widget.indent,
                isTouch ? 9.5 : 5.5,
                6,
                isTouch ? 9.5 : 5.5,
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: isTouch ? 26 : 18,
                    height: isTouch ? 26 : 18,
                    child: widget.showChevron
                        ? GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: widget.onToggleCollapse,
                            child: Center(
                              child: AetherIcon(
                                node.isCollapsed
                                    ? AetherIcons.chevronRight
                                    : AetherIcons.expandMore,
                                size: isTouch ? 16 : 14,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          )
                        : null,
                  ),
                  if (node.isTask)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: widget.onToggleDone,
                      child: Padding(
                        padding: const EdgeInsets.only(right: 5),
                        child: AetherIcon(
                          node.isDone
                              ? AetherIcons.checkBox
                              : AetherIcons.checkBoxOutlineBlank,
                          size: 14,
                          color: node.isDone
                              ? widget.accent
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  else
                    Container(
                      width: 6.5,
                      height: 6.5,
                      margin: const EdgeInsets.only(left: 2, right: 7),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: widget.isFloating
                            ? scheme.onSurfaceVariant.withValues(alpha: 0.45)
                            : widget.accent,
                      ),
                    ),
                  if (node.isDeliverable)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: AetherIcon(
                        AetherIcons.workspacePremium,
                        size: 12.5,
                        color: scheme.primary,
                      ),
                    ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.2,
                            fontWeight: node.isRoot || widget.isSelected
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: node.isDone
                                ? scheme.onSurfaceVariant
                                : (widget.isSelected
                                    ? scheme.primary
                                    : scheme.onSurface),
                            decoration: node.isDone
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                        if (widget.parentBreadcrumb != null &&
                            widget.parentBreadcrumb!.isNotEmpty)
                          Text(
                            widget.parentBreadcrumb!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (widget.isFloating)
                    Container(
                      margin: const EdgeInsets.only(left: 4),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        '自由',
                        style: TextStyle(
                          fontSize: 9.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  if (harness != null)
                    Container(
                      width: 7,
                      height: 7,
                      margin: const EdgeInsets.only(left: 5),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _harnessStatusBadge(context, harness.status).fg,
                      ),
                    ),
                  if (node.attachments.isNotEmpty) ...[
                    const SizedBox(width: 4),
                    AetherIcon(
                      AetherIcons.attachFile,
                      size: 11.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                  if (widget.progress.hasTasks) ...[
                    const SizedBox(width: 4),
                    Text(
                      '${widget.progress.done}/${widget.progress.total}',
                      style: TextStyle(
                        fontSize: 10,
                        color: scheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── 标签二：AI 监视（实时汇总项目内全部外部 Harness 会话进度 + 一键定位/跳回） ──

class _AiMonitorTab extends StatefulWidget {
  const _AiMonitorTab({
    required this.controller,
    required this.project,
    required this.onFocusNode,
    required this.onOpenNodeDetails,
    required this.onJumpBackHarness,
    required this.onOpenMcpSettings,
  });

  final MindMapController controller;
  final MindMapProject project;
  final ValueChanged<String> onFocusNode;
  final ValueChanged<String> onOpenNodeDetails;
  final ValueChanged<String> onJumpBackHarness;
  final VoidCallback onOpenMcpSettings;

  @override
  State<_AiMonitorTab> createState() => _AiMonitorTabState();
}

class _AiMonitorTabState extends State<_AiMonitorTab> {
  String _statusFilter = 'all';

  int _statusOrder(String status) => switch (status.toLowerCase()) {
        'running' => 0,
        'waiting' => 1,
        'error' => 2,
        'done' => 3,
        _ => 4,
      };

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final scheme = Theme.of(context).colorScheme;
    final allBound = widget.project.nodes.values
        .where((n) => n.harness != null)
        .toList()
      ..sort((a, b) {
        final sa = _statusOrder(a.harness!.status);
        final sb = _statusOrder(b.harness!.status);
        if (sa != sb) return sa.compareTo(sb);
        return b.harness!.updatedAt.compareTo(a.harness!.updatedAt);
      });

    final runningCount =
        allBound.where((n) => n.harness!.status == 'running').length;
    final waitingCount =
        allBound.where((n) => n.harness!.status == 'waiting').length;
    final doneCount = allBound.where((n) => n.harness!.status == 'done').length;

    final filtered = _statusFilter == 'all'
        ? allBound
        : allBound.where((n) => n.harness!.status == _statusFilter).toList();

    final mcpRunning = ctrl.mcpServerState == HarnessServerState.running;

    return Column(
      children: [
        // 本地 MCP 状态紧凑条
        Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest.withValues(alpha: 0.28),
            border: Border(
              bottom: BorderSide(
                color: scheme.outlineVariant.withValues(alpha: 0.45),
              ),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 7.5,
                height: 7.5,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: mcpRunning
                      ? const Color(0xFF10B981)
                      : (ctrl.mcpServerState == HarnessServerState.error
                          ? scheme.error
                          : scheme.outline),
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      mcpRunning
                          ? '本地 MCP · 127.0.0.1:${ctrl.mcpActivePort}'
                          : (ctrl.supportsLocalMcpServer
                              ? '本地 MCP 服务未运行'
                              : '网页端只读展示模式'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '运行中 $runningCount · 待确认 $waitingCount · 已完成 $doneCount',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: scheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              ExMindTooltip(
                message: '配置本地 MCP 与接入方式',
                child: AetherIconButton(
                  icon: AetherIcons.settings,
                  semanticLabel: '配置本地 MCP',
                  size: AetherControlSize.small,
                  onPressed: widget.onOpenMcpSettings,
                ),
              ),
            ],
          ),
        ),
        if (allBound.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  AetherTag(
                    label: '全部 (${allBound.length})',
                    checked: _statusFilter == 'all',
                    onChanged: (_) => setState(() => _statusFilter = 'all'),
                    showCheckmark: false,
                    size: AetherControlSize.small,
                  ),
                  const SizedBox(width: 4),
                  AetherTag(
                    label: '运行中',
                    checked: _statusFilter == 'running',
                    onChanged: (_) => setState(() => _statusFilter = 'running'),
                    showCheckmark: false,
                    size: AetherControlSize.small,
                  ),
                  const SizedBox(width: 4),
                  AetherTag(
                    label: '等待',
                    checked: _statusFilter == 'waiting',
                    onChanged: (_) => setState(() => _statusFilter = 'waiting'),
                    showCheckmark: false,
                    size: AetherControlSize.small,
                  ),
                  const SizedBox(width: 4),
                  AetherTag(
                    label: '已完成',
                    checked: _statusFilter == 'done',
                    onChanged: (_) => setState(() => _statusFilter = 'done'),
                    showCheckmark: false,
                    size: AetherControlSize.small,
                  ),
                  const SizedBox(width: 4),
                  AetherTag(
                    label: '异常',
                    checked: _statusFilter == 'error',
                    onChanged: (_) => setState(() => _statusFilter = 'error'),
                    showCheckmark: false,
                    size: AetherControlSize.small,
                  ),
                ],
              ),
            ),
          ),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: AetherEmptyState(
                      illustration: AetherIcon(
                        AetherIcons.smartToy,
                        size: 30,
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
                      ),
                      title: allBound.isEmpty
                          ? '当前项目暂无正在联动的外部 AI 会话'
                          : '该状态下暂无外部 AI 会话',
                      description:
                          '接入 Antigravity / Codex / DeepSeek Harness 后，节点执行进度会实时汇总在此处。',
                      primaryAction: allBound.isEmpty
                          ? AetherButton(
                              label: '查看 MCP 接入配置',
                              leadingIcon: AetherIcons.settings,
                              variant: AetherButtonVariant.tonal,
                              size: AetherControlSize.small,
                              onPressed: widget.onOpenMcpSettings,
                            )
                          : null,
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(10, 6, 10, 16),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final node = filtered[index];
                    final binding = node.harness!;
                    return _HarnessMonitorCard(
                      controller: ctrl,
                      node: node,
                      binding: binding,
                      onFocusNode: () => widget.onFocusNode(node.id),
                      onOpenDetails: () => widget.onOpenNodeDetails(node.id),
                      onJumpBack: () => widget.onJumpBackHarness(node.id),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _HarnessMonitorCard extends StatelessWidget {
  const _HarnessMonitorCard({
    required this.controller,
    required this.node,
    required this.binding,
    required this.onFocusNode,
    required this.onOpenDetails,
    required this.onJumpBack,
  });

  final MindMapController controller;
  final MindNode node;
  final HarnessBinding binding;
  final VoidCallback onFocusNode;
  final VoidCallback onOpenDetails;
  final VoidCallback onJumpBack;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final statusTone = _harnessStatusBadge(context, binding.status);
    final doneTone = _harnessStatusBadge(context, 'done');
    final nodeTitle = extractPlainFirstLine(node.title);
    final sessionLabel = (binding.sessionTitle ?? '').trim().isNotEmpty
        ? binding.sessionTitle!.trim()
        : binding.sessionId;
    final hasWorkspace = (binding.workspacePath ?? '').trim().isNotEmpty;
    final previewTodos = binding.todos.take(3).toList();

    return AetherCard(
      variant: AetherCardVariant.outlined,
      magneticHover: false,
      elevateOnHover: false,
      padding: const EdgeInsets.all(12),
      borderRadius: BorderRadius.circular(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: statusTone.fg,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  binding.harnessName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: statusTone.bg,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  _harnessStatusLabel(binding.status),
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: statusTone.fg,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            sessionLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 3),
          _StateLayerLink(
            onTap: onFocusNode,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
              child: Row(
                children: [
                  AetherIcon(
                    AetherIcons.accountTree,
                    size: 11.5,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      nodeTitle.isEmpty ? node.id : nodeTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if ((binding.summary ?? '').trim().isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              binding.summary!.trim(),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: scheme.onSurfaceVariant,
                height: 1.35,
              ),
            ),
          ],
          if (binding.totalTodoCount > 0) ...[
            const SizedBox(height: 7),
            Row(
              children: [
                Expanded(
                  child: AetherProgressBar(
                    value: binding.doneTodoCount / binding.totalTodoCount,
                    color: statusTone.fg,
                    trackColor: scheme.outlineVariant.withValues(alpha: 0.35),
                    height: 4,
                    showStopIndicator: false,
                  ),
                ),
                const SizedBox(width: 6),
                AetherBadge(
                  label: '${binding.doneTodoCount}/${binding.totalTodoCount}',
                  tone: AetherTone.neutral,
                  bordered: false,
                ),
              ],
            ),
            const SizedBox(height: 6),
            for (final todo in previewTodos)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Row(
                  children: [
                    AetherIcon(
                      todo.isDone || todo.status == 'done'
                          ? AetherIcons.checkCircle
                          : (todo.status == 'in_progress'
                              ? AetherIcons.playArrow
                              : AetherIcons.radioButtonUnchecked),
                      size: 11.5,
                      color: todo.isDone || todo.status == 'done'
                          ? doneTone.fg
                          : (todo.status == 'in_progress'
                              ? scheme.primary
                              : scheme.onSurfaceVariant),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        todo.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: todo.isDone || todo.status == 'done'
                              ? scheme.onSurfaceVariant
                              : scheme.onSurface,
                          decoration: todo.isDone || todo.status == 'done'
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 6,
              children: [
                AetherButton(
                  label: '详情',
                  variant: AetherButtonVariant.text,
                  tone: AetherTone.neutral,
                  size: AetherControlSize.small,
                  onPressed: onOpenDetails,
                ),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (hasWorkspace && controller.supportsHarnessJumpBack)
                      ExMindTooltip(
                        message: '打开工作目录',
                        child: AetherIconButton(
                          icon: AetherIcons.folderOpen,
                          semanticLabel: '打开工作目录',
                          size: AetherControlSize.small,
                          onPressed: () async {
                            final res = await controller
                                .openNodeHarnessWorkspace(node.id);
                            if (!context.mounted) return;
                            AetherToastManager.of(context).show(
                              res.message,
                              tone: res.success
                                  ? AetherFeedbackTone.info
                                  : AetherFeedbackTone.warning,
                            );
                          },
                        ),
                      ),
                    if (controller.supportsHarnessJumpBack)
                      AetherButton(
                        label: '跳回现场',
                        leadingIcon: AetherIcons.openInNew,
                        variant: AetherButtonVariant.tonal,
                        size: AetherControlSize.small,
                        onPressed: onJumpBack,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── 标签三：资料库（聚合全项目节点附件与参考链接，支持直开、定位与跳转来源节点） ──

enum _MaterialFilter {
  all,
  local,
  web,
}

class _MaterialItem {
  const _MaterialItem({
    required this.node,
    required this.attachment,
  });

  final MindNode node;
  final AttachmentRef attachment;
}

class _MaterialsTab extends StatefulWidget {
  const _MaterialsTab({
    required this.controller,
    required this.project,
    required this.onFocusNode,
  });

  final MindMapController controller;
  final MindMapProject project;
  final ValueChanged<String> onFocusNode;

  @override
  State<_MaterialsTab> createState() => _MaterialsTabState();
}

class _MaterialsTabState extends State<_MaterialsTab> {
  final AttachmentService _attachmentService = createAttachmentService();
  final TextEditingController _queryController = TextEditingController();
  String _query = '';
  _MaterialFilter _filter = _MaterialFilter.all;

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  List<_MaterialItem> _collectMaterials() {
    final project = widget.project;
    final items = <_MaterialItem>[];
    final visited = <String>{};

    void walk(String nodeId) {
      if (!visited.add(nodeId)) return;
      final node = project.nodes[nodeId];
      if (node == null) return;
      for (final att in node.attachments) {
        items.add(_MaterialItem(node: node, attachment: att));
      }
      for (final cid in node.childrenIds) {
        walk(cid);
      }
    }

    walk(project.rootNodeId);
    // 补充任何未从根节点遍历到的孤立节点
    for (final node in project.nodes.values) {
      if (visited.add(node.id)) {
        for (final att in node.attachments) {
          items.add(_MaterialItem(node: node, attachment: att));
        }
      }
    }
    return items;
  }

  Future<void> _openAttachment(AttachmentRef ref) async {
    final res = await _attachmentService.openAttachment(ref);
    if (!mounted) return;
    if (res.message != null) {
      AetherToastManager.of(context).show(
        res.message!,
        tone: res.ok ? AetherFeedbackTone.info : AetherFeedbackTone.warning,
      );
    }
  }

  Future<void> _revealAttachment(String localPath) async {
    final res = await _attachmentService.revealInFolder(localPath);
    if (!mounted) return;
    if (!res.ok && res.message != null) {
      AetherToastManager.of(context).show(
        res.message!,
        tone: AetherFeedbackTone.warning,
      );
    }
  }

  AetherIconName _iconForAttachment(AttachmentRef ref) {
    if (ref.localPath == null && ref.webFallbackUrl != null) {
      return AetherIcons.link;
    }
    final mime = ref.mimeType ?? inferMimeFromName(ref.name);
    if (mime == 'text/code') return AetherIcons.code;
    if (mime == 'text/markdown' || mime == 'text/plain') {
      return AetherIcons.article;
    }
    return AetherIcons.attachFile;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final allItems = _collectMaterials();
    final q = _query.trim().toLowerCase();

    final filtered = allItems.where((item) {
      final att = item.attachment;
      final isLocal = (att.localPath ?? '').trim().isNotEmpty;
      final typeOk = switch (_filter) {
        _MaterialFilter.all => true,
        _MaterialFilter.local => isLocal,
        _MaterialFilter.web => !isLocal && (att.webFallbackUrl ?? '').isNotEmpty,
      };
      if (!typeOk) return false;
      if (q.isEmpty) return true;
      return att.name.toLowerCase().contains(q) ||
          (att.localPath ?? '').toLowerCase().contains(q) ||
          (att.webFallbackUrl ?? '').toLowerCase().contains(q) ||
          item.node.title.toLowerCase().contains(q);
    }).toList();

    final distinctNodes = allItems.map((e) => e.node.id).toSet().length;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
          child: AetherTextField(
            key: const ValueKey('materials_search_field'),
            controller: _queryController,
            size: AetherControlSize.small,
            hintText: '搜索文件名、路径或所属节点...',
            leadingIcon: AetherIcons.search,
            clearable: true,
            textInputAction: TextInputAction.search,
            scrollPadding: const EdgeInsets.only(bottom: 96),
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      AetherTag(
                        label: '全部',
                        checked: _filter == _MaterialFilter.all,
                        onChanged: (_) =>
                            setState(() => _filter = _MaterialFilter.all),
                        showCheckmark: false,
                        size: AetherControlSize.small,
                      ),
                      const SizedBox(width: 4),
                      AetherTag(
                        label: '本地',
                        checked: _filter == _MaterialFilter.local,
                        onChanged: (_) =>
                            setState(() => _filter = _MaterialFilter.local),
                        showCheckmark: false,
                        size: AetherControlSize.small,
                      ),
                      const SizedBox(width: 4),
                      AetherTag(
                        label: '链接',
                        checked: _filter == _MaterialFilter.web,
                        onChanged: (_) =>
                            setState(() => _filter = _MaterialFilter.web),
                        showCheckmark: false,
                        size: AetherControlSize.small,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '${allItems.length} 份 / $distinctNodes 节点',
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  color: scheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
        const AetherDivider(),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: AetherEmptyState(
                      illustration: AetherIcon(
                        AetherIcons.folderOpen,
                        size: 30,
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
                      ),
                      title: allItems.isEmpty ? '当前项目还没有挂载资料' : '没有匹配的资料附件',
                      description:
                          '在任意节点的右侧「详情 → 文件附件」中添加本地文件或网址后，会自动汇总到这里。',
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(6, 6, 6, 16),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) =>
                      const AetherDivider(insetStart: 12, insetEnd: 12),
                  itemBuilder: (context, index) {
                    final item = filtered[index];
                    final att = item.attachment;
                    final nodeTitle = extractPlainFirstLine(item.node.title);
                    final sourceLabel =
                        nodeTitle.isEmpty ? item.node.id : nodeTitle;
                    final targetText =
                        att.localPath ?? att.webFallbackUrl ?? '';
                    final subtitle = targetText.isNotEmpty
                        ? '$sourceLabel · $targetText'
                        : sourceLabel;
                    final hasLocalFile =
                        _attachmentService.supportsLocalFiles &&
                            (att.localPath ?? '').isNotEmpty;

                    return AetherListItem(
                      title: att.name,
                      subtitle: subtitle,
                      leading: AetherIcon(
                        _iconForAttachment(att),
                        size: 16,
                        color: scheme.primary,
                      ),
                      onPressed: () => unawaited(_openAttachment(att)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ExMindTooltip(
                            message: '定位所属节点：$sourceLabel',
                            child: AetherIconButton(
                              icon: AetherIcons.myLocation,
                              semanticLabel: '定位所属节点',
                              size: AetherControlSize.small,
                              onPressed: () =>
                                  widget.onFocusNode(item.node.id),
                            ),
                          ),
                          if (hasLocalFile)
                            ExMindTooltip(
                              message: '在文件夹中定位',
                              child: AetherIconButton(
                                icon: AetherIcons.folderOpen,
                                semanticLabel: '在文件夹中定位',
                                size: AetherControlSize.small,
                                onPressed: () => unawaited(
                                  _revealAttachment(att.localPath!),
                                ),
                              ),
                            ),
                          ExMindTooltip(
                            message: '移除附件',
                            child: AetherIconButton(
                              icon: AetherIcons.close,
                              semanticLabel: '移除附件',
                              size: AetherControlSize.small,
                              onPressed: () {
                                widget.controller.removeNodeAttachment(
                                  item.node.id,
                                  att.id,
                                );
                                AetherToastManager.of(context).show(
                                  '已移除附件「${att.name}」（Ctrl+Z 可撤销）',
                                  tone: AetherFeedbackTone.info,
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _StateLayerLink extends StatefulWidget {
  const _StateLayerLink({
    required this.onTap,
    required this.child,
  });

  final VoidCallback onTap;
  final Widget child;

  @override
  State<_StateLayerLink> createState() => _StateLayerLinkState();
}

class _StateLayerLinkState extends State<_StateLayerLink> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        child: AetherStateLayer(
          hovered: _hovered,
          pressed: _pressed,
          color: scheme.primary,
          borderRadius: BorderRadius.circular(6),
          child: widget.child,
        ),
      ),
    );
  }
}

({Color fg, Color bg, Color effectiveBg}) _harnessStatusBadge(
  BuildContext context,
  String status,
) {
  final colors = AetherTheme.colorsOf(context);
  return ExMindContrast.harnessStatusBadge(
    status,
    colors: colors,
    brightness: Theme.of(context).brightness,
    surface: colors.surface,
  );
}

String _harnessStatusLabel(String status) => switch (status.toLowerCase()) {
      'running' => '运行中',
      'waiting' => '待确认',
      'error' => '异常',
      'done' => '已完成',
      _ => '空闲',
    };
