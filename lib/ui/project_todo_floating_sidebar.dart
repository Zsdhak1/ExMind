import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/markdown_node_content.dart';
import '../models/mind_map_project.dart';
import '../models/mind_node.dart';
import '../state/mind_map_controller.dart';
import 'exmind_tooltip.dart';

enum _TodoFilter {
  all,
  undone,
  done,
  withDue,
}

enum _TodoEntryKind {
  taskNode,
  checklistItem,
  harnessTodo,
}

class _ProjectTodoEntry {
  const _ProjectTodoEntry({
    required this.key,
    required this.kind,
    required this.nodeId,
    this.itemId,
    required this.title,
    required this.contextLabel,
    required this.isDone,
    this.dueDate,
    this.badge,
  });

  final String key;
  final _TodoEntryKind kind;
  final String nodeId;
  final String? itemId;
  final String title;
  final String contextLabel;
  final bool isDone;
  final String? dueDate;
  final String? badge;
}

/// 左侧独立悬浮项目级 Todo 侧栏：
/// - 独立悬浮于画布左缘（不替代左侧大纲导航栏，展开左侧全局栏时自动向右让位不重叠）；
/// - 实时汇总当前项目内的全部任务节点、微型清单子项与可选 AI Harness 待办；
/// - 支持勾选同步、快速新增、搜索筛选，以及点击自动展开折叠分支并定位画布节点。
class ProjectTodoFloatingSidebar extends StatefulWidget {
  const ProjectTodoFloatingSidebar({
    super.key,
    required this.controller,
    required this.expanded,
    required this.onToggleExpanded,
    required this.onFocusNode,
  });

  final MindMapController controller;
  final bool expanded;
  final VoidCallback onToggleExpanded;
  final ValueChanged<String> onFocusNode;

  @override
  State<ProjectTodoFloatingSidebar> createState() =>
      _ProjectTodoFloatingSidebarState();
}

class _ProjectTodoFloatingSidebarState
    extends State<ProjectTodoFloatingSidebar> {
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _quickAddCtrl = TextEditingController();
  String _query = '';
  _TodoFilter _filter = _TodoFilter.all;
  bool _includeHarness = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    _quickAddCtrl.dispose();
    super.dispose();
  }

  List<_ProjectTodoEntry> _collectTodos(MindMapProject project) {
    final out = <_ProjectTodoEntry>[];
    final visited = <String>{};

    void walk(String nodeId, String? parentTitle) {
      if (!visited.add(nodeId)) return;
      final node = project.nodes[nodeId];
      if (node == null) return;
      final plainTitle = extractPlainFirstLine(node.title);

      if (node.isTask) {
        out.add(
          _ProjectTodoEntry(
            key: 'task_${node.id}',
            kind: _TodoEntryKind.taskNode,
            nodeId: node.id,
            title: plainTitle,
            contextLabel: parentTitle ?? project.name,
            isDone: node.isDone,
            dueDate: node.dueDate,
          ),
        );
      }

      if (node.kind == NodeKind.checklist) {
        final items =
            node.payload?.checklistItems ?? const <NodeChecklistItem>[];
        for (final item in items) {
          out.add(
            _ProjectTodoEntry(
              key: 'chk_${node.id}_${item.id}',
              kind: _TodoEntryKind.checklistItem,
              nodeId: node.id,
              itemId: item.id,
              title: item.text,
              contextLabel: plainTitle,
              isDone: item.isDone,
              dueDate: node.dueDate,
              badge: '清单',
            ),
          );
        }
      }

      if (_includeHarness && node.harness != null) {
        final h = node.harness!;
        for (var i = 0; i < h.todos.length; i++) {
          final t = h.todos[i];
          out.add(
            _ProjectTodoEntry(
              key: 'harness_${node.id}_${t.id}_$i',
              kind: _TodoEntryKind.harnessTodo,
              nodeId: node.id,
              title: t.title,
              contextLabel: plainTitle,
              isDone: t.isDone || t.status == 'done',
              badge: h.harnessName,
            ),
          );
        }
      }

      for (final cid in node.childrenIds) {
        walk(cid, plainTitle);
      }
    }

    walk(project.rootNodeId, null);
    return out;
  }

  void _handleQuickAdd() {
    final text = _quickAddCtrl.text.trim();
    if (text.isEmpty) return;
    final ctrl = widget.controller;
    final project = ctrl.activeProject;
    if (project == null) return;
    final parentId = ctrl.selectedNodeId ?? project.rootNodeId;
    final createdId = ctrl.addChildNode(parentId, startEdit: false);
    if (createdId != null) {
      ctrl.renameNode(createdId, text);
      ctrl.toggleTask(createdId);
      _quickAddCtrl.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final project = widget.controller.activeProject;
    if (project == null) return const SizedBox.shrink();

    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final isDark = scheme.brightness == Brightness.dark;
    final allEntries = _collectTodos(project);
    final doneCount = allEntries.where((e) => e.isDone).length;
    final totalCount = allEntries.length;
    final ratio = totalCount == 0 ? 0.0 : doneCount / totalCount;

    final hairline = scheme.onSurface.withValues(alpha: isDark ? 0.08 : 0.08);
    final surfaceBg = isDark ? colors.surfaceContainerLow : Colors.white;

    if (!widget.expanded) {
      return ExMindTooltip(
        message: '展开项目待办悬浮侧栏 (Ctrl+Shift+T)',
        child: Material(
          color: surfaceBg.withValues(alpha: isDark ? 0.94 : 0.96),
          borderRadius: BorderRadius.circular(10),
          elevation: 0,
          child: InkWell(
            key: const ValueKey('project_todo_floating_pill'),
            onTap: widget.onToggleExpanded,
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: hairline),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.07),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AetherIcon(
                    AetherIcons.taskAlt,
                    size: 14,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '待办',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurface,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '$doneCount/$totalCount',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final q = _query.trim().toLowerCase();
    final filtered = allEntries.where((e) {
      final matchesFilter = switch (_filter) {
        _TodoFilter.all => true,
        _TodoFilter.undone => !e.isDone,
        _TodoFilter.done => e.isDone,
        _TodoFilter.withDue => (e.dueDate?.trim().isNotEmpty ?? false),
      };
      if (!matchesFilter) return false;
      if (q.isEmpty) return true;
      return e.title.toLowerCase().contains(q) ||
          e.contextLabel.toLowerCase().contains(q);
    }).toList();

    return Container(
      key: const ValueKey('project_todo_floating_panel'),
      width: 280,
      decoration: BoxDecoration(
        color: surfaceBg.withValues(alpha: isDark ? 0.96 : 0.98),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: hairline),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.36 : 0.10),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Material(
          color: Colors.transparent,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 顶部标题 + 进度统计 + 收起
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
                child: Row(
                  children: [
                    AetherIcon(
                      AetherIcons.taskAlt,
                      size: 15,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '项目待办',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: colors.onSurface,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '$doneCount/$totalCount',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const Spacer(),
                    ExMindTooltip(
                      message: '收起待办侧栏 (Ctrl+Shift+T)',
                      child: AetherIconButton(
                        key: const ValueKey('close_todo_floating_btn'),
                        icon: AetherIcons.close,
                        semanticLabel: '收起待办侧栏',
                        size: AetherControlSize.small,
                        onPressed: widget.onToggleExpanded,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: ratio,
                    minHeight: 3,
                    backgroundColor: scheme.onSurface.withValues(alpha: 0.08),
                    valueColor: AlwaysStoppedAnimation<Color>(scheme.primary),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              // 搜索 + 筛选条
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: AetherTextField(
                  key: const ValueKey('todo_floating_search_field'),
                  controller: _searchCtrl,
                  size: AetherControlSize.small,
                  hintText: '搜索待办或所属分支...',
                  leadingIcon: AetherIcons.search,
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _TodoFilterPill(
                      label: '全部',
                      selected: _filter == _TodoFilter.all,
                      onTap: () => setState(() => _filter = _TodoFilter.all),
                    ),
                    _TodoFilterPill(
                      label: '未完成',
                      selected: _filter == _TodoFilter.undone,
                      onTap: () => setState(() => _filter = _TodoFilter.undone),
                    ),
                    _TodoFilterPill(
                      label: '已完成',
                      selected: _filter == _TodoFilter.done,
                      onTap: () => setState(() => _filter = _TodoFilter.done),
                    ),
                    _TodoFilterPill(
                      label: '截止日',
                      selected: _filter == _TodoFilter.withDue,
                      onTap: () =>
                          setState(() => _filter = _TodoFilter.withDue),
                    ),
                    _TodoFilterPill(
                      label: '含 AI',
                      selected: _includeHarness,
                      onTap: () =>
                          setState(() => _includeHarness = !_includeHarness),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: hairline),
              // 待办列表
              Expanded(
                child: filtered.isEmpty
                    ? Center(
                        child: Text(
                          totalCount == 0 ? '当前项目暂无待办' : '没有符合条件的待办',
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 8,
                        ),
                        itemCount: filtered.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 2),
                        itemBuilder: (ctx, idx) {
                          final item = filtered[idx];
                          final isSelected =
                              widget.controller.selectedNodeId == item.nodeId;
                          return Material(
                            color: isSelected
                                ? scheme.primary
                                    .withValues(alpha: isDark ? 0.14 : 0.08)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                            child: InkWell(
                              key: ValueKey('todo_row_${item.key}'),
                              borderRadius: BorderRadius.circular(8),
                              onTap: () => widget.onFocusNode(item.nodeId),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 7,
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () {
                                        if (item.kind ==
                                            _TodoEntryKind.taskNode) {
                                          widget.controller
                                              .toggleDone(item.nodeId);
                                        } else if (item.kind ==
                                                _TodoEntryKind.checklistItem &&
                                            item.itemId != null) {
                                          widget.controller.toggleChecklistItem(
                                            item.nodeId,
                                            item.itemId!,
                                          );
                                        }
                                      },
                                      child: Padding(
                                        padding: const EdgeInsets.only(
                                          top: 1,
                                          right: 8,
                                        ),
                                        child: Container(
                                          key: ValueKey(
                                            'todo_check_${item.key}',
                                          ),
                                          width: 15,
                                          height: 15,
                                          decoration: BoxDecoration(
                                            color: item.isDone
                                                ? scheme.primary
                                                : Colors.transparent,
                                            borderRadius:
                                                BorderRadius.circular(4),
                                            border: Border.all(
                                              color: item.isDone
                                                  ? scheme.primary
                                                  : scheme.onSurfaceVariant
                                                      .withValues(alpha: 0.65),
                                              width: 1.3,
                                            ),
                                          ),
                                          child: item.isDone
                                              ? const Icon(
                                                  Icons.check,
                                                  size: 11,
                                                  color: Colors.white,
                                                )
                                              : null,
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            item.title,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              height: 1.32,
                                              fontWeight: FontWeight.w500,
                                              color: item.isDone
                                                  ? scheme.onSurfaceVariant
                                                      .withValues(alpha: 0.65)
                                                  : colors.onSurface,
                                              decoration: item.isDone
                                                  ? TextDecoration.lineThrough
                                                  : null,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Row(
                                            children: [
                                              if (item.badge != null) ...[
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 4,
                                                    vertical: 1,
                                                  ),
                                                  margin: const EdgeInsets.only(
                                                    right: 5,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: scheme.onSurface
                                                        .withValues(
                                                      alpha: 0.07,
                                                    ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                      4,
                                                    ),
                                                  ),
                                                  child: Text(
                                                    item.badge!,
                                                    style: TextStyle(
                                                      fontSize: 9.5,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: scheme
                                                          .onSurfaceVariant,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                              Expanded(
                                                child: Text(
                                                  item.contextLabel,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 10.5,
                                                    color: scheme
                                                        .onSurfaceVariant
                                                        .withValues(
                                                      alpha: 0.8,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              if (item.dueDate != null &&
                                                  item.dueDate!.isNotEmpty)
                                                Text(
                                                  item.dueDate!,
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    color: scheme.primary,
                                                    fontFeatures: const [
                                                      FontFeature
                                                          .tabularFigures(),
                                                    ],
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ],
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
              Divider(height: 1, color: hairline),
              // 底部快速新增待办
              Padding(
                padding: const EdgeInsets.all(8),
                child: Row(
                  children: [
                    Expanded(
                      child: AetherTextField(
                        key: const ValueKey('todo_floating_quick_add'),
                        controller: _quickAddCtrl,
                        size: AetherControlSize.small,
                        hintText: '快速添加待办，回车提交...',
                        onSubmitted: (_) => _handleQuickAdd(),
                      ),
                    ),
                    const SizedBox(width: 6),
                    AetherIconButton(
                      icon: AetherIcons.add,
                      semanticLabel: '添加待办',
                      size: AetherControlSize.small,
                      onPressed: _handleQuickAdd,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TodoFilterPill extends StatelessWidget {
  const _TodoFilterPill({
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
          : scheme.onSurface.withValues(alpha: isDark ? 0.06 : 0.05),
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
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
