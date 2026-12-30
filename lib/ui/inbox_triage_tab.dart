import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/markdown_node_content.dart';
import '../models/mind_map_project.dart';
import '../models/mind_node.dart';
import '../state/mind_map_controller.dart';
import 'exmind_tooltip.dart';

/// 从收集箱卡片拖放到画布目标分支时携带的轻量载荷。
class InboxDragData {
  const InboxDragData({
    required this.inboxNodeId,
    required this.title,
    required this.kind,
  });

  final String inboxNodeId;
  final String title;
  final NodeKind kind;
}

/// 左侧导航栏「收集箱」整理标签页：
/// 支持搜索、按 `NodeKind` 过滤、拖拽或弹窗归档至任意项目分支、删除以及 AI / MCP 批量归档预览确认。
class InboxTriageTab extends StatefulWidget {
  const InboxTriageTab({
    super.key,
    required this.controller,
    this.onOpenQuickCapture,
  });

  final MindMapController controller;
  final VoidCallback? onOpenQuickCapture;

  @override
  State<InboxTriageTab> createState() => _InboxTriageTabState();
}

class _InboxTriageTabState extends State<InboxTriageTab> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  NodeKind? _kindFilter;
  bool _loadingBatch = false;

  static const List<NodeKind?> _filterChoices = <NodeKind?>[
    null,
    NodeKind.link,
    NodeKind.checklist,
    NodeKind.code,
    NodeKind.image,
    NodeKind.file,
    NodeKind.topic,
  ];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  static String _kindChipLabel(NodeKind? kind) => switch (kind) {
        null => '全部',
        NodeKind.link => '书签',
        NodeKind.checklist => '清单',
        NodeKind.code => '代码',
        NodeKind.image => '图片',
        NodeKind.file => '文件',
        NodeKind.topic => '主题',
        NodeKind.metric => '指标',
        NodeKind.callout => '标注',
      };

  static String _sourceLabel(String raw) => switch (raw.toLowerCase()) {
        'windows' => 'Windows',
        'android' => 'Android',
        _ => '工作台',
      };

  static String _relativeTime(DateTime createdAt) {
    final diff = DateTime.now().toUtc().difference(createdAt.toUtc());
    if (diff.inSeconds < 60) return '刚刚';
    if (diff.inMinutes < 60) return '${diff.inMinutes}分钟前';
    if (diff.inHours < 24) return '${diff.inHours}小时前';
    return '${diff.inDays}天前';
  }

  List<MindNode> _filteredItems(List<MindNode> all) {
    final q = _query.trim().toLowerCase();
    return all.where((item) {
      if (_kindFilter != null && item.kind != _kindFilter) return false;
      if (q.isEmpty) return true;
      final haystack = <String>[
        item.title,
        item.note,
        item.payload?.linkUrl ?? '',
        item.payload?.codeContent ?? '',
        item.payload?.fileRef?.name ?? '',
      ].join(' ').toLowerCase();
      return haystack.contains(q);
    }).toList(growable: false);
  }

  Future<void> _openMoveToBranchDialog(MindNode item) async {
    final result = await showAetherDialog<
        ({String projectId, String sheetId, String parentNodeId})>(
      context: context,
      width: 440,
      adaptToBottomSheet: true,
      builder: (_) => _MoveToBranchDialog(
        controller: widget.controller,
        inboxNode: item,
      ),
    );
    if (result == null || !mounted) return;
    final createdId = await widget.controller.moveInboxItemToProject(
      inboxNodeId: item.id,
      targetProjectId: result.projectId,
      targetSheetId: result.sheetId,
      targetParentNodeId: result.parentNodeId,
    );
    if (!mounted) return;
    if (createdId != null) {
      AetherToastManager.of(context).show(
        '已将「${item.title}」归档到目标分支',
        tone: AetherFeedbackTone.success,
      );
    }
  }

  Future<void> _openAiBatchFileDialog() async {
    if (_loadingBatch) return;
    setState(() => _loadingBatch = true);
    try {
      final suggestions = await widget.controller.previewAiBatchFileInbox();
      if (!mounted) return;
      if (suggestions.isEmpty) {
        AetherToastManager.of(context).show(
          '收集箱暂无可归档的条目',
          tone: AetherFeedbackTone.info,
        );
        return;
      }
      final confirmed = await showAetherDialog<List<InboxFilingSuggestion>>(
        context: context,
        width: 520,
        adaptToBottomSheet: true,
        builder: (_) => _AiBatchFilePreviewDialog(suggestions: suggestions),
      );
      if (confirmed == null || confirmed.isEmpty || !mounted) return;
      final moved = await widget.controller.applyInboxBatchFiling(confirmed);
      if (!mounted) return;
      AetherToastManager.of(context).show(
        '已完成批量归档，共移动 $moved 条内容',
        tone: AetherFeedbackTone.success,
      );
    } finally {
      if (mounted) {
        setState(() => _loadingBatch = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final allItems = widget.controller.inboxItems;
    final filtered = _filteredItems(allItems);

    return Column(
      key: const ValueKey('inbox_triage_tab'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: AetherTextField(
                  key: const ValueKey('inbox_search_field'),
                  controller: _searchController,
                  hintText: '搜索收集箱...',
                  leadingIcon: AetherIcons.search,
                  size: AetherControlSize.small,
                  onChanged: (val) => setState(() => _query = val),
                ),
              ),
              if (widget.onOpenQuickCapture != null) ...[
                const SizedBox(width: 6),
                ExMindTooltip(
                  message: '快速捕获 (Ctrl+Alt+N)',
                  child: AetherIconButton(
                    key: const ValueKey('inbox_quick_capture_trigger_btn'),
                    icon: AetherIcons.bolt,
                    semanticLabel: '快速捕获',
                    size: AetherControlSize.small,
                    onPressed: widget.onOpenQuickCapture,
                  ),
                ),
              ],
            ],
          ),
        ),
        SizedBox(
          height: 32,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: _filterChoices.length,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (context, index) {
              final kind = _filterChoices[index];
              final selected = _kindFilter == kind;
              return _FilterChipPill(
                key: ValueKey('inbox_filter_${kind?.name ?? 'all'}'),
                label: _kindChipLabel(kind),
                selected: selected,
                onTap: () => setState(() => _kindFilter = kind),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AetherIcon(
                          AetherIcons.bolt,
                          size: 28,
                          color: colors.onSurfaceVariant.withValues(alpha: 0.55),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          allItems.isEmpty
                              ? '收集箱为空'
                              : '没有匹配的捕获条目',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: colors.onSurface,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          allItems.isEmpty
                              ? '按 Ctrl+Alt+N 或通过手机系统分享即可随时捕获灵感'
                              : '尝试清除搜索关键词或切换类型筛选',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final item = filtered[index];
                    final source = widget.controller.inboxItemSource(item);
                    final card = _InboxCaptureCard(
                      key: ValueKey('inbox_card_${item.id}'),
                      node: item,
                      sourceLabel: _sourceLabel(source),
                      kindLabel: _kindChipLabel(item.kind),
                      timeLabel: _relativeTime(item.createdAt),
                      onMoveToBranch: () =>
                          unawaited(_openMoveToBranchDialog(item)),
                      onDelete: () => unawaited(
                        widget.controller.deleteInboxItem(item.id),
                      ),
                    );
                    return Draggable<InboxDragData>(
                      data: InboxDragData(
                        inboxNodeId: item.id,
                        title: item.title,
                        kind: item.kind,
                      ),
                      feedback: Material(
                        elevation: 6,
                        borderRadius: BorderRadius.circular(12),
                        color: colors.surfaceContainerLowest,
                        child: Container(
                          width: 240,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: colors.primary),
                          ),
                          child: Text(
                            item.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: colors.onSurface,
                            ),
                          ),
                        ),
                      ),
                      childWhenDragging: Opacity(opacity: 0.45, child: card),
                      child: card,
                    );
                  },
                ),
        ),
        if (allItems.isNotEmpty) ...[
          const AetherDivider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: SizedBox(
              width: double.infinity,
              child: AetherButton(
                key: const ValueKey('inbox_ai_batch_file_btn'),
                label: _loadingBatch
                    ? '生成归档方案中...'
                    : 'AI 批量归档 (${allItems.length})',
                leadingIcon: AetherIcons.autoAwesome,
                variant: AetherButtonVariant.filled,
                size: AetherControlSize.small,
                onPressed:
                    _loadingBatch ? null : () => unawaited(_openAiBatchFileDialog()),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _FilterChipPill extends StatelessWidget {
  const _FilterChipPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final isDark = colors.scheme.brightness == Brightness.dark;
    return Material(
      color: selected
          ? colors.primaryContainer.withValues(alpha: isDark ? 0.5 : 0.85)
          : colors.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(
          color: selected
              ? colors.primary.withValues(alpha: 0.45)
              : colors.outlineVariant.withValues(alpha: 0.8),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? colors.primary : colors.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InboxCaptureCard extends StatelessWidget {
  const _InboxCaptureCard({
    super.key,
    required this.node,
    required this.sourceLabel,
    required this.kindLabel,
    required this.timeLabel,
    required this.onMoveToBranch,
    required this.onDelete,
  });

  final MindNode node;
  final String sourceLabel;
  final String kindLabel;
  final String timeLabel;
  final VoidCallback onMoveToBranch;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final isDark = colors.scheme.brightness == Brightness.dark;
    final subtitle = node.payload?.linkDomain?.trim().isNotEmpty == true
        ? node.payload!.linkDomain!
        : (node.note.trim().isNotEmpty ? node.note.trim() : null);

    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: isDark ? 0.55 : 0.8),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: colors.surfaceContainer,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  sourceLabel,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: colors.primaryContainer.withValues(
                    alpha: isDark ? 0.45 : 0.75,
                  ),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  kindLabel,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: colors.primary,
                  ),
                ),
              ),
              const Spacer(),
              Text(
                timeLabel,
                style: TextStyle(
                  fontSize: 10.5,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 2),
              AetherIconButton(
                key: ValueKey('inbox_delete_${node.id}'),
                icon: AetherIcons.delete,
                semanticLabel: '删除收集箱条目',
                size: AetherControlSize.small,
                onPressed: onDelete,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            node.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              height: 1.35,
              color: colors.onSurface,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 3),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: AetherButton(
              key: ValueKey('inbox_move_btn_${node.id}'),
              label: '归档到分支',
              leadingIcon: AetherIcons.subdirectoryArrowRight,
              variant: AetherButtonVariant.tonal,
              size: AetherControlSize.small,
              onPressed: onMoveToBranch,
            ),
          ),
        ],
      ),
    );
  }
}

class _MoveToBranchDialog extends StatefulWidget {
  const _MoveToBranchDialog({
    required this.controller,
    required this.inboxNode,
  });

  final MindMapController controller;
  final MindNode inboxNode;

  @override
  State<_MoveToBranchDialog> createState() => _MoveToBranchDialogState();
}

class _MoveToBranchDialogState extends State<_MoveToBranchDialog> {
  String? _selectedProjectId;
  MindMapProject? _loadedProject;
  String? _selectedParentId;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    final initialId = widget.controller.activeProject?.id ??
        widget.controller.projects.firstOrNull?.id;
    if (initialId != null) {
      unawaited(_selectProject(initialId));
    }
  }

  Future<void> _selectProject(String projectId) async {
    setState(() {
      _selectedProjectId = projectId;
      _loading = true;
    });
    final project = await widget.controller.loadProjectSnapshot(projectId);
    if (!mounted) return;
    setState(() {
      _loadedProject = project;
      _selectedParentId = project?.rootNodeId;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final projectList = widget.controller.projects;
    final sheet = _loadedProject?.resolvedSheets.first;
    final branchNodes = <MindNode>[];
    if (sheet != null) {
      final root = sheet.nodes[sheet.rootNodeId];
      if (root != null) {
        branchNodes.add(root);
        for (final cid in root.childrenIds) {
          final child = sheet.nodes[cid];
          if (child != null) branchNodes.add(child);
        }
      }
    }

    return AlertDialog(
      title: const Text('归档到项目分支'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '条目：${widget.inboxNode.title}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            Text(
              '目标项目',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colors.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final p in projectList)
                  _FilterChipPill(
                    key: ValueKey('inbox_target_project_${p.id}'),
                    label: p.name,
                    selected: _selectedProjectId == p.id,
                    onTap: () => unawaited(_selectProject(p.id)),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              '目标父分支',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colors.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: AetherBusyIndicator(size: 20)),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 200),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: branchNodes.length,
                  itemBuilder: (context, index) {
                    final node = branchNodes[index];
                    final isRoot = node.id == sheet?.rootNodeId;
                    final selected = _selectedParentId == node.id;
                    return ListTile(
                      key: ValueKey('inbox_target_parent_${node.id}'),
                      dense: true,
                      selected: selected,
                      leading: AetherIcon(
                        isRoot
                            ? AetherIcons.hub
                            : AetherIcons.subdirectoryArrowRight,
                        size: 16,
                        color:
                            selected ? colors.primary : colors.onSurfaceVariant,
                      ),
                      title: Text(
                        extractPlainFirstLine(node.title),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => setState(() => _selectedParentId = node.id),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
      actions: [
        AetherButton(
          label: '取消',
          variant: AetherButtonVariant.text,
          size: AetherControlSize.small,
          onPressed: () => Navigator.of(context).pop(),
        ),
        AetherButton(
          key: const ValueKey('inbox_confirm_move_btn'),
          label: '确认归档',
          variant: AetherButtonVariant.filled,
          size: AetherControlSize.small,
          onPressed: (_selectedProjectId == null ||
                  sheet == null ||
                  _selectedParentId == null)
              ? null
              : () => Navigator.of(context).pop((
                    projectId: _selectedProjectId!,
                    sheetId: sheet.id,
                    parentNodeId: _selectedParentId!,
                  )),
        ),
      ],
    );
  }
}

class _AiBatchFilePreviewDialog extends StatefulWidget {
  const _AiBatchFilePreviewDialog({required this.suggestions});

  final List<InboxFilingSuggestion> suggestions;

  @override
  State<_AiBatchFilePreviewDialog> createState() =>
      _AiBatchFilePreviewDialogState();
}

class _AiBatchFilePreviewDialogState extends State<_AiBatchFilePreviewDialog> {
  late final Set<String> _selectedIds =
      widget.suggestions.map((s) => s.inboxNodeId).toSet();

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    return AlertDialog(
      title: const Text('AI 批量归档预览'),
      content: SizedBox(
        width: 460,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 340),
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: widget.suggestions.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final s = widget.suggestions[index];
              final checked = _selectedIds.contains(s.inboxNodeId);
              return CheckboxListTile(
                key: ValueKey('inbox_batch_item_${s.inboxNodeId}'),
                dense: true,
                value: checked,
                onChanged: (val) => setState(() {
                  if (val == true) {
                    _selectedIds.add(s.inboxNodeId);
                  } else {
                    _selectedIds.remove(s.inboxNodeId);
                  }
                }),
                title: Text(
                  s.inboxTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface,
                  ),
                ),
                subtitle: Text(
                  '→ ${s.targetProjectName} / ${s.targetParentTitle}（${s.reason}）',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              );
            },
          ),
        ),
      ),
      actions: [
        AetherButton(
          label: '取消',
          variant: AetherButtonVariant.text,
          size: AetherControlSize.small,
          onPressed: () => Navigator.of(context).pop(),
        ),
        AetherButton(
          key: const ValueKey('inbox_confirm_batch_file_btn'),
          label: '确认归档 (${_selectedIds.length})',
          variant: AetherButtonVariant.filled,
          size: AetherControlSize.small,
          onPressed: _selectedIds.isEmpty
              ? null
              : () => Navigator.of(context).pop(
                    widget.suggestions
                        .where((s) => _selectedIds.contains(s.inboxNodeId))
                        .toList(growable: false),
                  ),
        ),
      ],
    );
  }
}
