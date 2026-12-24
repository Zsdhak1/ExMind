import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/markdown_node_content.dart';
import '../models/mind_map_project.dart';
import '../models/mind_node.dart';
import '../services/attachment_service.dart';
import '../services/harness_bridge_service.dart';
import '../state/mind_map_controller.dart';
import '../theme/node_palette.dart';
import 'exmind_tooltip.dart';

/// 左侧可收起全局导航栏（三标签：大纲 / AI 监视 / 资料），与右侧检视器对称共享 AetherUI 视觉规范。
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

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final project = controller.activeProject;

    return Material(
      color: colors.surfaceContainerLow,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: AetherSegmentedControl<int>(
                    size: AetherControlSize.small,
                    dynamicLift: true,
                    value: tabIndex,
                    onChanged: onTabChanged,
                    segments: const [
                      AetherSegment<int>(value: 0, label: '大纲'),
                      AetherSegment<int>(value: 1, label: 'AI 监视'),
                      AetherSegment<int>(value: 2, label: '资料'),
                    ],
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
          Divider(
            height: 1,
            color: colors.onSurface.withValues(alpha: 0.06),
          ),
          Expanded(
            child: project == null
                ? const Center(child: CircularProgressIndicator())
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
                  },
          ),
          Divider(
            height: 1,
            color: colors.onSurface.withValues(alpha: 0.06),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: SizedBox(
              width: double.infinity,
              child: AetherButton(
                label: '跨项目交付物汇总',
                leadingIcon: AetherIcons.star,
                variant: AetherButtonVariant.tonal,
                size: AetherControlSize.small,
                onPressed: onOpenDeliverablesHub,
              ),
            ),
          ),
        ],
      ),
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
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 8, 8),
          child: Row(
            children: [
              _MiniFilterChip(
                label: '全部',
                selected: _filter == _OutlineFilter.all,
                onTap: () => setState(() => _filter = _OutlineFilter.all),
              ),
              const SizedBox(width: 4),
              _MiniFilterChip(
                label: '任务',
                selected: _filter == _OutlineFilter.tasks,
                onTap: () => setState(() => _filter = _OutlineFilter.tasks),
              ),
              const SizedBox(width: 4),
              _MiniFilterChip(
                label: '待办',
                selected: _filter == _OutlineFilter.undone,
                onTap: () => setState(() => _filter = _OutlineFilter.undone),
              ),
              const SizedBox(width: 4),
              _MiniFilterChip(
                label: '交付物',
                selected: _filter == _OutlineFilter.deliverables,
                onTap: () =>
                    setState(() => _filter = _OutlineFilter.deliverables),
              ),
              const Spacer(),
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
        const Divider(height: 1),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      isFiltering ? '没有匹配的节点' : '暂无节点',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: scheme.onSurfaceVariant,
                      ),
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
                    final indent = (row.depth.clamp(0, 6)) * 13.0;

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

class _OutlineNodeTile extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final harness = node.harness;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: isSelected
            ? scheme.primary.withValues(alpha: 0.13)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          onDoubleTap: onDoubleTap,
          child: Padding(
            padding: EdgeInsets.fromLTRB(6 + indent, 5.5, 6, 5.5),
            child: Row(
              children: [
                SizedBox(
                  width: 18,
                  height: 18,
                  child: showChevron
                      ? GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: onToggleCollapse,
                          child: Center(
                            child: AetherIcon(
                              node.isCollapsed
                                  ? AetherIcons.chevronRight
                                  : AetherIcons.expandMore,
                              size: 14,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        )
                      : null,
                ),
                if (node.isTask)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onToggleDone,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 5),
                      child: AetherIcon(
                        node.isDone
                            ? AetherIcons.checkBox
                            : AetherIcons.checkBoxOutlineBlank,
                        size: 14,
                        color: node.isDone ? accent : scheme.onSurfaceVariant,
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
                      color: isFloating
                          ? scheme.onSurfaceVariant.withValues(alpha: 0.45)
                          : accent,
                    ),
                  ),
                if (node.isDeliverable)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: AetherIcon(
                      AetherIcons.star,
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
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.2,
                          fontWeight: node.isRoot || isSelected
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: node.isDone
                              ? scheme.onSurfaceVariant
                              : (isSelected
                                  ? scheme.primary
                                  : scheme.onSurface),
                          decoration: node.isDone
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                      if (parentBreadcrumb != null &&
                          parentBreadcrumb!.isNotEmpty)
                        Text(
                          parentBreadcrumb!,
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
                if (isFloating)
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
                      color: _harnessStatusColor(harness.status),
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
                if (progress.hasTasks) ...[
                  const SizedBox(width: 4),
                  Text(
                    '${progress.done}/${progress.total}',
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
                  _MiniFilterChip(
                    label: '全部 (${allBound.length})',
                    selected: _statusFilter == 'all',
                    onTap: () => setState(() => _statusFilter = 'all'),
                  ),
                  const SizedBox(width: 4),
                  _MiniFilterChip(
                    label: '运行中',
                    selected: _statusFilter == 'running',
                    onTap: () => setState(() => _statusFilter = 'running'),
                  ),
                  const SizedBox(width: 4),
                  _MiniFilterChip(
                    label: '等待',
                    selected: _statusFilter == 'waiting',
                    onTap: () => setState(() => _statusFilter = 'waiting'),
                  ),
                  const SizedBox(width: 4),
                  _MiniFilterChip(
                    label: '已完成',
                    selected: _statusFilter == 'done',
                    onTap: () => setState(() => _statusFilter = 'done'),
                  ),
                  const SizedBox(width: 4),
                  _MiniFilterChip(
                    label: '异常',
                    selected: _statusFilter == 'error',
                    onTap: () => setState(() => _statusFilter = 'error'),
                  ),
                ],
              ),
            ),
          ),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AetherIcon(
                          AetherIcons.hub,
                          size: 28,
                          color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          allBound.isEmpty
                              ? '当前项目暂无正在联动的外部 AI 会话'
                              : '该状态下暂无外部 AI 会话',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '接入 Antigravity / Codex / DeepSeek Harness 后，节点执行进度会实时汇总在此处。',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: scheme.onSurfaceVariant,
                            height: 1.4,
                          ),
                        ),
                        if (allBound.isEmpty) ...[
                          const SizedBox(height: 12),
                          AetherButton(
                            label: '查看 MCP 接入配置',
                            leadingIcon: AetherIcons.settings,
                            variant: AetherButtonVariant.tonal,
                            size: AetherControlSize.small,
                            onPressed: widget.onOpenMcpSettings,
                          ),
                        ],
                      ],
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
    final statusColor = _harnessStatusColor(binding.status);
    final nodeTitle = extractPlainFirstLine(node.title);
    final sessionLabel = (binding.sessionTitle ?? '').trim().isNotEmpty
        ? binding.sessionTitle!.trim()
        : binding.sessionId;
    final hasWorkspace = (binding.workspacePath ?? '').trim().isNotEmpty;
    final previewTodos = binding.todos.take(3).toList();

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.36),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: scheme.onSurface.withValues(alpha: 0.06),
        ),
      ),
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
                  color: statusColor,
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
                  color: statusColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  _harnessStatusLabel(binding.status),
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: statusColor,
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
          InkWell(
            borderRadius: BorderRadius.circular(4),
            onTap: onFocusNode,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 1),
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
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: binding.doneTodoCount / binding.totalTodoCount,
                      minHeight: 4,
                      backgroundColor:
                          scheme.outlineVariant.withValues(alpha: 0.35),
                      valueColor: AlwaysStoppedAnimation<Color>(statusColor),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '${binding.doneTodoCount}/${binding.totalTodoCount}',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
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
                          ? _harnessStatusColor('done')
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
          Row(
            children: [
              AetherButton(
                label: '详情',
                variant: AetherButtonVariant.text,
                tone: AetherTone.neutral,
                size: AetherControlSize.small,
                onPressed: onOpenDetails,
              ),
              const Spacer(),
              if (hasWorkspace && controller.supportsHarnessJumpBack)
                ExMindTooltip(
                  message: '打开工作目录',
                  child: AetherIconButton(
                    icon: AetherIcons.folderOpen,
                    semanticLabel: '打开工作目录',
                    size: AetherControlSize.small,
                    onPressed: () async {
                      final res =
                          await controller.openNodeHarnessWorkspace(node.id);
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
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
          child: Row(
            children: [
              _MiniFilterChip(
                label: '全部',
                selected: _filter == _MaterialFilter.all,
                onTap: () => setState(() => _filter = _MaterialFilter.all),
              ),
              const SizedBox(width: 4),
              _MiniFilterChip(
                label: '本地',
                selected: _filter == _MaterialFilter.local,
                onTap: () => setState(() => _filter = _MaterialFilter.local),
              ),
              const SizedBox(width: 4),
              _MiniFilterChip(
                label: '链接',
                selected: _filter == _MaterialFilter.web,
                onTap: () => setState(() => _filter = _MaterialFilter.web),
              ),
              const Spacer(),
              Text(
                '${allItems.length} 份 / $distinctNodes 节点',
                style: TextStyle(
                  fontSize: 10.5,
                  color: scheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AetherIcon(
                          AetherIcons.folderOpen,
                          size: 28,
                          color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          allItems.isEmpty ? '当前项目还没有挂载资料' : '没有匹配的资料附件',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '在任意节点的右侧「详情 → 文件附件」中添加本地文件或网址后，会自动汇总到这里。',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: scheme.onSurfaceVariant,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 16),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (context, index) {
                    final item = filtered[index];
                    final att = item.attachment;
                    final nodeTitle = extractPlainFirstLine(item.node.title);
                    final targetText =
                        att.localPath ?? att.webFallbackUrl ?? '';

                    return Material(
                      color: scheme.surfaceContainerHighest
                          .withValues(alpha: 0.36),
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => unawaited(_openAttachment(att)),
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color:
                                  scheme.onSurface.withValues(alpha: 0.06),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  AetherIcon(
                                    _iconForAttachment(att),
                                    size: 15,
                                    color: scheme.primary,
                                  ),
                                  const SizedBox(width: 7),
                                  Expanded(
                                    child: Text(
                                      att.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  if (_attachmentService.supportsLocalFiles &&
                                      (att.localPath ?? '').isNotEmpty)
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
                              if (targetText.isNotEmpty) ...[
                                const SizedBox(height: 3),
                                Text(
                                  targetText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10.2,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 5),
                              InkWell(
                                borderRadius: BorderRadius.circular(4),
                                onTap: () => widget.onFocusNode(item.node.id),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 1,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      AetherIcon(
                                        AetherIcons.accountTree,
                                        size: 11,
                                        color: scheme.primary,
                                      ),
                                      const SizedBox(width: 4),
                                      Flexible(
                                        child: Text(
                                          nodeTitle.isEmpty
                                              ? item.node.id
                                              : nodeTitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 10.8,
                                            color: scheme.primary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _MiniFilterChip extends StatelessWidget {
  const _MiniFilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    return Material(
      color: selected
          ? scheme.primary.withValues(alpha: isDark ? 0.18 : 0.12)
          : scheme.surfaceContainerHighest.withValues(alpha: 0.45),
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? scheme.primary : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

Color _harnessStatusColor(String status) => switch (status.toLowerCase()) {
      'running' => const Color(0xFF10B981),
      'waiting' => const Color(0xFFD97706),
      'error' => const Color(0xFFDC2626),
      'done' => const Color(0xFF2563EB),
      _ => const Color(0xFF64748B),
    };

String _harnessStatusLabel(String status) => switch (status.toLowerCase()) {
      'running' => '运行中',
      'waiting' => '待确认',
      'error' => '异常',
      'done' => '已完成',
      _ => '空闲',
    };
