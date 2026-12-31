import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/markdown_node_content.dart';
import '../models/mind_map_project.dart';
import '../models/mind_node.dart';
import '../state/mind_map_controller.dart';
import '../theme/node_palette.dart';
import 'exmind_tooltip.dart';

/// 工作台主编辑区视图模式：画布 / 分栏 / 全屏大纲。
enum WorkbenchViewMode {
  canvas,
  split,
  outline,
}

/// 允许启用分栏模式的最小工作区宽度（dp），窄屏自动隐藏分栏以避免列宽拥挤。
const double kMinSplitWorkbenchWidth = 760.0;

enum _OutlineEditorFilter {
  all,
  tasks,
  undone,
  deliverables,
}

class _OutlineEditorRowData {
  const _OutlineEditorRowData({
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

/// 全屏 / 分栏双向大纲编辑器：
/// 直接绑定 `MindMapController` 作为唯一数据源，支持键盘优先大纲起草、
/// 内联标题/备注编辑、任务清单切换、拖拽排序与重挂父节点，并与画布实时双向同步。
class BidirectionalOutlineEditor extends StatefulWidget {
  const BidirectionalOutlineEditor({
    super.key,
    required this.controller,
    required this.focusScopeNode,
    required this.scrollController,
    this.isSplitPane = false,
    this.topClearance = 56.0,
    this.bottomClearance = 64.0,
    this.onRevealOnCanvas,
    @visibleForTesting this.onDebugBuild,
  });

  final MindMapController controller;
  final FocusScopeNode focusScopeNode;
  final ScrollController scrollController;
  final bool isSplitPane;
  final double topClearance;
  final double bottomClearance;
  final ValueChanged<String>? onRevealOnCanvas;
  @visibleForTesting
  final VoidCallback? onDebugBuild;

  @override
  State<BidirectionalOutlineEditor> createState() =>
      _BidirectionalOutlineEditorState();
}

class _BidirectionalOutlineEditorState
    extends State<BidirectionalOutlineEditor> {
  final TextEditingController _queryController = TextEditingController();
  final Map<String, ({BuildContext context, int index})> _mountedRows =
      <String, ({BuildContext context, int index})>{};
  final Set<String> _expandedNoteNodeIds = <String>{};

  String _query = '';
  _OutlineEditorFilter _filter = _OutlineEditorFilter.all;
  String? _pendingFocusNodeId;
  bool _pendingSelectAll = false;
  int _focusRequestEpoch = 0;
  int _scrollRequestEpoch = 0;

  MindMapProject? _lastProject;
  String? _lastSelectedNodeId;
  Set<String> _lastSelectedNodeIds = <String>{};

  String? _cachedProjectId;
  String? _cachedSheetId;
  Map<String, MindNode>? _cachedNodes;
  String? _cachedQuery;
  _OutlineEditorFilter? _cachedFilter;
  List<_OutlineEditorRowData> _cachedRows = const <_OutlineEditorRowData>[];
  Map<String, TaskProgress> _cachedProgressMap = const <String, TaskProgress>{};

  @override
  void initState() {
    super.initState();
    _syncControllerSnapshot(widget.controller);
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant BidirectionalOutlineEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      _syncControllerSnapshot(widget.controller);
      _invalidateRowCache();
      widget.controller.addListener(_onControllerChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _mountedRows.clear();
    _queryController.dispose();
    super.dispose();
  }

  void _syncControllerSnapshot(MindMapController ctrl) {
    _lastProject = ctrl.activeProject;
    _lastSelectedNodeId = ctrl.selectedNodeId;
    _lastSelectedNodeIds = Set<String>.from(ctrl.selectedNodeIds);
  }

  void _invalidateRowCache() {
    _cachedProjectId = null;
    _cachedSheetId = null;
    _cachedNodes = null;
    _cachedQuery = null;
    _cachedFilter = null;
  }

  void _registerMountedRow(String nodeId, BuildContext rowContext, int index) {
    _mountedRows[nodeId] = (context: rowContext, index: index);
  }

  void _unregisterMountedRow(String nodeId, BuildContext rowContext) {
    final existing = _mountedRows[nodeId];
    if (existing != null && identical(existing.context, rowContext)) {
      _mountedRows.remove(nodeId);
    }
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final ctrl = widget.controller;
    final project = ctrl.activeProject;
    final selectedId = ctrl.selectedNodeId;
    final selectedIds = ctrl.selectedNodeIds;

    final projectChanged = !identical(project, _lastProject);
    final primarySelectionChanged = selectedId != _lastSelectedNodeId;
    final multiSelectionChanged =
        selectedIds.length != _lastSelectedNodeIds.length ||
            !selectedIds.containsAll(_lastSelectedNodeIds);

    if (!projectChanged &&
        !primarySelectionChanged &&
        !multiSelectionChanged) {
      return;
    }

    final canvasSwitched = project?.id != _lastProject?.id ||
        project?.activeSheetId != _lastProject?.activeSheetId;

    _lastProject = project;
    _lastSelectedNodeId = selectedId;
    _lastSelectedNodeIds = Set<String>.from(selectedIds);

    if (canvasSwitched) {
      _expandedNoteNodeIds.clear();
      _pendingFocusNodeId = null;
      _pendingSelectAll = false;
      _scrollRequestEpoch++;
    } else if (projectChanged && project != null) {
      _expandedNoteNodeIds.removeWhere((id) => !project.nodes.containsKey(id));
    }

    setState(() {});
    if (primarySelectionChanged &&
        selectedId != null &&
        !widget.focusScopeNode.hasFocus) {
      _scrollRowIntoView(selectedId);
    }
  }

  List<_OutlineEditorRowData> _ensureRowsCache(MindMapProject project) {
    final nodesChanged = _cachedProjectId != project.id ||
        _cachedSheetId != project.activeSheetId ||
        !identical(_cachedNodes, project.nodes);
    final filterChanged = _cachedQuery != _query || _cachedFilter != _filter;
    if (nodesChanged) {
      _cachedProgressMap = project.computeAllTaskProgress();
    }
    if (nodesChanged || filterChanged) {
      _cachedRows = _buildRows(project);
      _cachedProjectId = project.id;
      _cachedSheetId = project.activeSheetId;
      _cachedNodes = project.nodes;
      _cachedQuery = _query;
      _cachedFilter = _filter;
    }
    return _cachedRows;
  }

  double _estimateRowTopOffset(
    List<_OutlineEditorRowData> rows,
    int targetIndex, {
    required bool isTouch,
    required bool isFiltering,
  }) {
    var offset = 10.0; // ListView top padding
    final baseHeight = isTouch ? 46.0 : 36.0;
    for (var i = 0; i < targetIndex; i++) {
      final row = rows[i];
      var h = row.node.isRoot ? baseHeight + 6.0 : baseHeight;
      if (isFiltering &&
          row.parentTitle != null &&
          row.parentTitle!.isNotEmpty) {
        h += 16.0;
      }
      final expanded = _expandedNoteNodeIds.contains(row.node.id);
      if (expanded) {
        h += 88.0;
      } else if (row.node.hasNote) {
        h += 20.0;
      }
      offset += h;
    }
    return offset;
  }

  void _scrollRowIntoView(String nodeId) {
    final epoch = ++_scrollRequestEpoch;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _performScrollRowIntoView(nodeId, epoch, remainingRefinements: 3);
    });
  }

  void _performScrollRowIntoView(
    String nodeId,
    int epoch, {
    required int remainingRefinements,
  }) {
    if (!mounted || epoch != _scrollRequestEpoch) return;

    final mountedEntry = _mountedRows[nodeId];
    if (mountedEntry != null && mountedEntry.context.mounted) {
      unawaited(
        Scrollable.ensureVisible(
          mountedEntry.context,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ),
      );
      return;
    }

    if (!widget.scrollController.hasClients) return;
    final project = widget.controller.activeProject;
    if (project == null) return;
    final rows = _ensureRowsCache(project);
    final targetIndex = rows.indexWhere((r) => r.node.id == nodeId);
    if (targetIndex < 0) return;

    final position = widget.scrollController.position;
    final isTouch =
        AetherTheme.metricsOf(context).density == AetherDensity.touch;
    final isFiltering =
        _query.trim().isNotEmpty || _filter != _OutlineEditorFilter.all;

    double targetOffset;
    if (remainingRefinements == 3 || _mountedRows.isEmpty) {
      final estimatedTop = _estimateRowTopOffset(
        rows,
        targetIndex,
        isTouch: isTouch,
        isFiltering: isFiltering,
      );
      targetOffset = estimatedTop - position.viewportDimension * 0.35;
    } else {
      var minIdx = rows.length;
      var maxIdx = -1;
      for (final entry in _mountedRows.values) {
        if (!entry.context.mounted) continue;
        if (entry.index < minIdx) minIdx = entry.index;
        if (entry.index > maxIdx) maxIdx = entry.index;
      }
      final avgRowHeight = isTouch ? 46.0 : 36.0;
      if (maxIdx >= 0 && targetIndex > maxIdx) {
        targetOffset = position.pixels +
            (targetIndex - maxIdx) * avgRowHeight +
            position.viewportDimension * 0.25;
      } else if (minIdx < rows.length && targetIndex < minIdx) {
        targetOffset = position.pixels -
            (minIdx - targetIndex) * avgRowHeight -
            position.viewportDimension * 0.25;
      } else {
        return;
      }
    }

    final clamped = targetOffset.clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if ((clamped - position.pixels).abs() > 0.5) {
      widget.scrollController.jumpTo(clamped);
    } else if (remainingRefinements <= 0) {
      return;
    }

    if (remainingRefinements > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _performScrollRowIntoView(
          nodeId,
          epoch,
          remainingRefinements: remainingRefinements - 1,
        );
      });
    }
  }

  void _requestFocusForNode(String nodeId, {bool selectAll = false}) {
    setState(() {
      _pendingFocusNodeId = nodeId;
      _pendingSelectAll = selectAll;
      _focusRequestEpoch++;
    });
    _scrollRowIntoView(nodeId);
  }

  List<_OutlineEditorRowData> _buildRows(MindMapProject project) {
    final rows = <_OutlineEditorRowData>[];
    final visited = <String>{};
    final q = _query.trim().toLowerCase();
    final isFiltering = q.isNotEmpty || _filter != _OutlineEditorFilter.all;

    void walk(String nodeId, int depth, String? parentTitle) {
      if (!visited.add(nodeId)) return;
      final node = project.nodes[nodeId];
      if (node == null) return;

      final plainTitle = extractPlainFirstLine(node.title);
      final matchesFilter = switch (_filter) {
        _OutlineEditorFilter.all => true,
        _OutlineEditorFilter.tasks => node.isTask,
        _OutlineEditorFilter.undone => node.isTask && !node.isDone,
        _OutlineEditorFilter.deliverables => node.isDeliverable,
      };
      final matchesQuery = q.isEmpty ||
          node.title.toLowerCase().contains(q) ||
          node.note.toLowerCase().contains(q);

      if (!isFiltering || (matchesFilter && matchesQuery)) {
        rows.add(
          _OutlineEditorRowData(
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

  void _selectAndSyncNode(String nodeId) {
    final ctrl = widget.controller;
    if (ctrl.selectedNodeId != nodeId || ctrl.selectedNodeIds.length > 1) {
      ctrl.selectNode(nodeId);
    }
    if (widget.isSplitPane) {
      widget.onRevealOnCanvas?.call(nodeId);
    }
  }

  void _handleAddSibling(String nodeId) {
    final ctrl = widget.controller;
    final newId = ctrl.addSiblingNode(nodeId, startEdit: false);
    if (newId != null) {
      _requestFocusForNode(newId, selectAll: true);
      if (widget.isSplitPane) {
        widget.onRevealOnCanvas?.call(newId);
      }
    }
  }

  void _handleAddChild(String nodeId) {
    final ctrl = widget.controller;
    final newId = ctrl.addChildNode(nodeId, startEdit: false);
    if (newId != null) {
      _requestFocusForNode(newId, selectAll: true);
      if (widget.isSplitPane) {
        widget.onRevealOnCanvas?.call(newId);
      }
    }
  }

  bool _handleIndentNode(String nodeId) {
    final ctrl = widget.controller;
    final project = ctrl.activeProject;
    if (project == null) return false;
    final node = project.nodes[nodeId];
    if (node == null || node.isRoot || node.parentId == null) return false;
    final parent = project.nodes[node.parentId!];
    if (parent == null) return false;
    final idx = parent.childrenIds.indexOf(nodeId);
    if (idx <= 0) return false;
    final prevSiblingId = parent.childrenIds[idx - 1];
    final moved = ctrl.moveNode(nodeId, prevSiblingId, DropZone.inside);
    if (moved) {
      _requestFocusForNode(nodeId);
      if (widget.isSplitPane) {
        widget.onRevealOnCanvas?.call(nodeId);
      }
    }
    return moved;
  }

  bool _handleOutdentNode(String nodeId) {
    final ctrl = widget.controller;
    final project = ctrl.activeProject;
    if (project == null) return false;
    final node = project.nodes[nodeId];
    if (node == null || node.isRoot || node.parentId == null) return false;
    final parentId = node.parentId!;
    if (parentId == project.rootNodeId) return false;
    final moved = ctrl.moveNode(nodeId, parentId, DropZone.below);
    if (moved) {
      _requestFocusForNode(nodeId);
      if (widget.isSplitPane) {
        widget.onRevealOnCanvas?.call(nodeId);
      }
    }
    return moved;
  }

  bool _handleReorderNode(String nodeId, int delta) {
    final ctrl = widget.controller;
    final moved = ctrl.reorderNode(nodeId, delta);
    if (moved) {
      _requestFocusForNode(nodeId);
      if (widget.isSplitPane) {
        widget.onRevealOnCanvas?.call(nodeId);
      }
    }
    return moved;
  }

  void _handleMoveFocusVertical(
    List<_OutlineEditorRowData> rows,
    String currentNodeId,
    int delta,
  ) {
    final idx = rows.indexWhere((r) => r.node.id == currentNodeId);
    if (idx < 0) return;
    final nextIdx = (idx + delta).clamp(0, rows.length - 1);
    if (nextIdx == idx) return;
    final targetId = rows[nextIdx].node.id;
    _selectAndSyncNode(targetId);
    _requestFocusForNode(targetId);
  }

  void _toggleInlineNote(String nodeId) {
    setState(() {
      if (_expandedNoteNodeIds.contains(nodeId)) {
        _expandedNoteNodeIds.remove(nodeId);
      } else {
        _expandedNoteNodeIds.add(nodeId);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    widget.onDebugBuild?.call();
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final ctrl = widget.controller;
    final project = ctrl.activeProject;
    if (project == null) {
      return ColoredBox(
        color: colors.surface,
        child: const Center(child: AetherBusyIndicator(size: 24)),
      );
    }

    final rows = _ensureRowsCache(project);
    final progressMap = _cachedProgressMap;
    final isFiltering =
        _query.trim().isNotEmpty || _filter != _OutlineEditorFilter.all;
    final isTouch =
        AetherTheme.metricsOf(context).density == AetherDensity.touch;

    return FocusScope(
      node: widget.focusScopeNode,
      child: ColoredBox(
        key: const ValueKey('bidirectional_outline_editor'),
        color: colors.surface,
        child: Padding(
          padding: EdgeInsets.only(
            top: widget.topClearance,
            bottom: widget.bottomClearance,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: widget.isSplitPane ? double.infinity : 880.0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeader(
                    context: context,
                    scheme: scheme,
                    ctrl: ctrl,
                    rowCount: rows.length,
                    isFiltering: isFiltering,
                  ),
                  const AetherDivider(),
                  Expanded(
                    child: rows.isEmpty
                        ? Center(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.all(24),
                              child: AetherEmptyState(
                                illustration: AetherIcon(
                                  AetherIcons.accountTree,
                                  size: 32,
                                  color: scheme.onSurfaceVariant
                                      .withValues(alpha: 0.55),
                                ),
                                title: isFiltering ? '没有匹配的节点' : '暂无大纲节点',
                                description: isFiltering
                                    ? '尝试调整筛选条件或清空搜索关键词。'
                                    : '按 Enter 新建主题，Tab 缩进层级，Shift+Tab 提升层级。',
                              ),
                            ),
                          )
                        : ListView.builder(
                            key: PageStorageKey<String>(
                              'outline_editor_list_${project.id}_${project.activeSheetId}',
                            ),
                            controller: widget.scrollController,
                            padding: EdgeInsets.fromLTRB(
                              widget.isSplitPane ? 10 : 20,
                              10,
                              widget.isSplitPane ? 10 : 20,
                              28,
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
                              final progress =
                                  progressMap[node.id] ?? TaskProgress.empty;
                              final indent = (row.depth.clamp(0, 7)) *
                                  (isTouch ? 14.0 : 20.0);
                              final isNoteExpanded =
                                  _expandedNoteNodeIds.contains(node.id);
                              final focusEpoch = _pendingFocusNodeId == node.id
                                  ? _focusRequestEpoch
                                  : 0;

                              return _BidirectionalOutlineRow(
                                key: ValueKey('outline_row_${node.id}'),
                                controller: ctrl,
                                project: project,
                                node: node,
                                rowIndex: index,
                                depth: row.depth,
                                indent: indent,
                                accent: accent,
                                isSelected: isSelected,
                                isFloating: row.isFloating,
                                isFiltering: isFiltering,
                                parentBreadcrumb:
                                    isFiltering ? row.parentTitle : null,
                                progress: progress,
                                isNoteExpanded: isNoteExpanded,
                                focusEpoch: focusEpoch,
                                selectAllOnFocus: _pendingSelectAll,
                                onRowMounted: _registerMountedRow,
                                onRowUnmounted: _unregisterMountedRow,
                                onFocusConsumed: () {
                                  if (_pendingFocusNodeId == node.id) {
                                    _pendingFocusNodeId = null;
                                    _pendingSelectAll = false;
                                  }
                                },
                                onSelect: () => _selectAndSyncNode(node.id),
                                onAddSibling: () =>
                                    _handleAddSibling(node.id),
                                onAddChild: () => _handleAddChild(node.id),
                                onIndent: () => _handleIndentNode(node.id),
                                onOutdent: () => _handleOutdentNode(node.id),
                                onReorder: (delta) =>
                                    _handleReorderNode(node.id, delta),
                                onMoveVertical: (delta) =>
                                    _handleMoveFocusVertical(
                                  rows,
                                  node.id,
                                  delta,
                                ),
                                onToggleNoteExpanded: () =>
                                    _toggleInlineNote(node.id),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader({
    required BuildContext context,
    required ColorScheme scheme,
    required MindMapController ctrl,
    required int rowCount,
    required bool isFiltering,
  }) {
    final horizontalPad = widget.isSplitPane ? 12.0 : 20.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(horizontalPad, 10, horizontalPad, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: AetherTextField(
                  key: const ValueKey('outline_editor_search_field'),
                  controller: _queryController,
                  size: AetherControlSize.small,
                  hintText: '搜索节点标题或备注...',
                  leadingIcon: AetherIcons.search,
                  clearable: true,
                  textInputAction: TextInputAction.search,
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              const SizedBox(width: 6),
              ExMindTooltip(
                message: '展开全部节点',
                child: AetherIconButton(
                  key: const ValueKey('outline_expand_all_btn'),
                  icon: AetherIcons.unfoldMore,
                  semanticLabel: '展开全部节点',
                  size: AetherControlSize.small,
                  onPressed: ctrl.expandAllNodes,
                ),
              ),
              ExMindTooltip(
                message: '折叠到一级分支',
                child: AetherIconButton(
                  key: const ValueKey('outline_collapse_l1_btn'),
                  icon: AetherIcons.unfoldLess,
                  semanticLabel: '折叠到一级分支',
                  size: AetherControlSize.small,
                  onPressed: ctrl.collapseToLevelOne,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      AetherTag(
                        key: const ValueKey('outline_filter_all'),
                        label: '全部',
                        checked: _filter == _OutlineEditorFilter.all,
                        onChanged: (_) => setState(
                          () => _filter = _OutlineEditorFilter.all,
                        ),
                        showCheckmark: false,
                        size: AetherControlSize.small,
                      ),
                      const SizedBox(width: 4),
                      AetherTag(
                        key: const ValueKey('outline_filter_tasks'),
                        label: '任务',
                        checked: _filter == _OutlineEditorFilter.tasks,
                        onChanged: (_) => setState(
                          () => _filter = _OutlineEditorFilter.tasks,
                        ),
                        showCheckmark: false,
                        size: AetherControlSize.small,
                      ),
                      const SizedBox(width: 4),
                      AetherTag(
                        key: const ValueKey('outline_filter_undone'),
                        label: '待办',
                        checked: _filter == _OutlineEditorFilter.undone,
                        onChanged: (_) => setState(
                          () => _filter = _OutlineEditorFilter.undone,
                        ),
                        showCheckmark: false,
                        size: AetherControlSize.small,
                      ),
                      const SizedBox(width: 4),
                      AetherTag(
                        key: const ValueKey('outline_filter_deliverables'),
                        label: '交付物',
                        checked: _filter == _OutlineEditorFilter.deliverables,
                        onChanged: (_) => setState(
                          () => _filter = _OutlineEditorFilter.deliverables,
                        ),
                        showCheckmark: false,
                        size: AetherControlSize.small,
                      ),
                    ],
                  ),
                ),
              ),
              if (!widget.isSplitPane) ...[
                const SizedBox(width: 8),
                Text(
                  isFiltering ? '匹配 $rowCount 项' : 'Enter 同级 · Tab 缩进 · Alt+↑↓ 排序',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _BidirectionalOutlineRow extends StatefulWidget {
  const _BidirectionalOutlineRow({
    super.key,
    required this.controller,
    required this.project,
    required this.node,
    required this.rowIndex,
    required this.depth,
    required this.indent,
    required this.accent,
    required this.isSelected,
    required this.isFloating,
    required this.isFiltering,
    required this.parentBreadcrumb,
    required this.progress,
    required this.isNoteExpanded,
    required this.focusEpoch,
    required this.selectAllOnFocus,
    required this.onRowMounted,
    required this.onRowUnmounted,
    required this.onFocusConsumed,
    required this.onSelect,
    required this.onAddSibling,
    required this.onAddChild,
    required this.onIndent,
    required this.onOutdent,
    required this.onReorder,
    required this.onMoveVertical,
    required this.onToggleNoteExpanded,
  });

  final MindMapController controller;
  final MindMapProject project;
  final MindNode node;
  final int rowIndex;
  final int depth;
  final double indent;
  final Color accent;
  final bool isSelected;
  final bool isFloating;
  final bool isFiltering;
  final String? parentBreadcrumb;
  final TaskProgress progress;
  final bool isNoteExpanded;
  final int focusEpoch;
  final bool selectAllOnFocus;
  final void Function(String nodeId, BuildContext context, int index)
      onRowMounted;
  final void Function(String nodeId, BuildContext context) onRowUnmounted;
  final VoidCallback onFocusConsumed;
  final VoidCallback onSelect;
  final VoidCallback onAddSibling;
  final VoidCallback onAddChild;
  final VoidCallback onIndent;
  final VoidCallback onOutdent;
  final ValueChanged<int> onReorder;
  final ValueChanged<int> onMoveVertical;
  final VoidCallback onToggleNoteExpanded;

  @override
  State<_BidirectionalOutlineRow> createState() =>
      _BidirectionalOutlineRowState();
}

class _BidirectionalOutlineRowState extends State<_BidirectionalOutlineRow>
    with AutomaticKeepAliveClientMixin<_BidirectionalOutlineRow> {
  late final TextEditingController _titleController;
  late final FocusNode _titleFocusNode;
  late final TextEditingController _noteController;
  late final FocusNode _noteFocusNode;

  late String _boundProjectId;
  late String _boundSheetId;
  late String _boundNodeId;
  late String _lastSyncedTitle;
  late String _lastSyncedNote;
  int _lastHandledFocusEpoch = 0;
  bool _keepAlive = false;
  bool _hovered = false;
  DropZone? _activeDropZone;

  @override
  bool get wantKeepAlive => _keepAlive;

  @override
  void initState() {
    super.initState();
    _boundProjectId = widget.project.id;
    _boundSheetId = widget.project.activeSheetId;
    _boundNodeId = widget.node.id;
    _lastSyncedTitle = widget.node.title;
    _lastSyncedNote = widget.node.note;
    _titleController = TextEditingController(text: widget.node.title);
    _titleFocusNode = FocusNode(
      debugLabel: 'outline_title_${widget.node.id}',
      onKeyEvent: _handleTitleKeyEvent,
    )..addListener(_onTitleFocusChanged);
    _noteController = TextEditingController(text: widget.node.note);
    _noteFocusNode = FocusNode(
      debugLabel: 'outline_note_${widget.node.id}',
      onKeyEvent: _handleNoteKeyEvent,
    )..addListener(_onNoteFocusChanged);

    widget.onRowMounted(_boundNodeId, context, widget.rowIndex);
    _maybeConsumeFocusRequest();
  }

  @override
  void didUpdateWidget(covariant _BidirectionalOutlineRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    final canvasOrNodeChanged = widget.project.id != _boundProjectId ||
        widget.project.activeSheetId != _boundSheetId ||
        widget.node.id != _boundNodeId;
    if (canvasOrNodeChanged) {
      if (_boundNodeId != widget.node.id) {
        widget.onRowUnmounted(_boundNodeId, context);
      }
      _boundProjectId = widget.project.id;
      _boundSheetId = widget.project.activeSheetId;
      _boundNodeId = widget.node.id;
      _lastSyncedTitle = widget.node.title;
      _lastSyncedNote = widget.node.note;
      _titleController.value = TextEditingValue(
        text: widget.node.title,
        selection: TextSelection.collapsed(offset: widget.node.title.length),
      );
      _noteController.value = TextEditingValue(
        text: widget.node.note,
        selection: TextSelection.collapsed(offset: widget.node.note.length),
      );
    } else {
      if (widget.node.title != _lastSyncedTitle) {
        _lastSyncedTitle = widget.node.title;
        if (_titleController.text != widget.node.title) {
          _titleController.value = TextEditingValue(
            text: widget.node.title,
            selection:
                TextSelection.collapsed(offset: widget.node.title.length),
          );
        }
      }
      if (widget.node.note != _lastSyncedNote) {
        _lastSyncedNote = widget.node.note;
        if (_noteController.text != widget.node.note) {
          _noteController.value = TextEditingValue(
            text: widget.node.note,
            selection: TextSelection.collapsed(offset: widget.node.note.length),
          );
        }
      }
    }
    widget.onRowMounted(_boundNodeId, context, widget.rowIndex);
    _maybeConsumeFocusRequest();
  }

  void _maybeConsumeFocusRequest() {
    if (widget.focusEpoch > 0 && widget.focusEpoch != _lastHandledFocusEpoch) {
      _lastHandledFocusEpoch = widget.focusEpoch;
      final selectAll = widget.selectAllOnFocus;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        widget.onFocusConsumed();
        _titleFocusNode.requestFocus();
        if (selectAll) {
          _titleController.selection = TextSelection(
            baseOffset: 0,
            extentOffset: _titleController.text.length,
          );
        } else {
          _titleController.selection = TextSelection.collapsed(
            offset: _titleController.text.length,
          );
        }
      });
    }
  }

  @override
  void dispose() {
    widget.onRowUnmounted(_boundNodeId, context);
    _titleFocusNode.removeListener(_onTitleFocusChanged);
    _noteFocusNode.removeListener(_onNoteFocusChanged);
    _titleFocusNode.dispose();
    _noteFocusNode.dispose();
    _titleController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _syncKeepAlive() {
    final next = _titleFocusNode.hasFocus || _noteFocusNode.hasFocus;
    if (next != _keepAlive) {
      _keepAlive = next;
      updateKeepAlive();
    }
  }

  void _onTitleFocusChanged() {
    if (!mounted) return;
    if (_titleFocusNode.hasFocus) {
      widget.onSelect();
    } else {
      _commitTitleIfDirty();
    }
    _syncKeepAlive();
    if (mounted) setState(() {});
  }

  void _onNoteFocusChanged() {
    if (!mounted) return;
    if (_noteFocusNode.hasFocus) {
      widget.onSelect();
    } else {
      _commitNoteIfDirty();
    }
    _syncKeepAlive();
    if (mounted) setState(() {});
  }

  bool get _canWriteToBoundNode {
    if (!mounted) return false;
    final active = widget.controller.activeProject;
    if (active == null) return false;
    return active.id == _boundProjectId &&
        active.activeSheetId == _boundSheetId &&
        active.nodes.containsKey(_boundNodeId);
  }

  void _commitTitleIfDirty() {
    if (!_canWriteToBoundNode) return;
    final currentNode = widget.controller.activeProject!.nodes[_boundNodeId]!;
    final raw = _titleController.text;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      if (_titleController.text != currentNode.title) {
        _titleController.text = currentNode.title;
      }
      return;
    }
    if (trimmed == currentNode.title) return;
    _lastSyncedTitle = trimmed;
    widget.controller.renameNode(_boundNodeId, trimmed);
  }

  void _commitNoteIfDirty() {
    if (!_canWriteToBoundNode) return;
    final currentNode = widget.controller.activeProject!.nodes[_boundNodeId]!;
    final nextNote = _noteController.text;
    if (nextNote == currentNode.note) return;
    _lastSyncedNote = nextNote;
    widget.controller.updateNodeDetails(
      nodeId: _boundNodeId,
      note: nextNote,
      dueDate: currentNode.dueDate,
    );
  }

  void _syncTextControllersFromActiveNode() {
    final active = widget.controller.activeProject;
    if (active == null ||
        active.id != _boundProjectId ||
        active.activeSheetId != _boundSheetId) {
      return;
    }
    final latest = active.nodes[_boundNodeId];
    if (latest == null) return;
    _lastSyncedTitle = latest.title;
    if (_titleController.text != latest.title) {
      _titleController.value = TextEditingValue(
        text: latest.title,
        selection: TextSelection.collapsed(offset: latest.title.length),
      );
    }
    _lastSyncedNote = latest.note;
    if (_noteController.text != latest.note) {
      _noteController.value = TextEditingValue(
        text: latest.note,
        selection: TextSelection.collapsed(offset: latest.note.length),
      );
    }
  }

  void _performRedo() {
    if (!widget.controller.canRedo) return;
    widget.controller.redo();
    _syncTextControllersFromActiveNode();
  }

  bool get _isComposingTitle {
    final composing = _titleController.value.composing;
    return composing.isValid && !composing.isCollapsed;
  }

  KeyEventResult _handleTitleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (_isComposingTitle) return KeyEventResult.ignored;

    final hw = HardwareKeyboard.instance;
    final key = event.logicalKey;
    final isPrimaryMod = hw.isControlPressed || hw.isMetaPressed;
    final isShift = hw.isShiftPressed;
    final isAlt = hw.isAltPressed;

    // Ctrl+Z / Cmd+Z 撤销，Ctrl+Shift+Z / Ctrl+Y 重做
    if (isPrimaryMod && !isAlt) {
      if (key == LogicalKeyboardKey.keyZ) {
        if (isShift) {
          _performRedo();
        } else {
          _commitTitleIfDirty();
          if (widget.controller.canUndo) {
            widget.controller.undo();
            _syncTextControllersFromActiveNode();
          }
        }
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyY) {
        _performRedo();
        return KeyEventResult.handled;
      }
    }

    // Alt+Up / Alt+Down 同级重排
    if (isAlt && !isPrimaryMod) {
      if (key == LogicalKeyboardKey.arrowUp) {
        _commitTitleIfDirty();
        widget.onReorder(-1);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowDown) {
        _commitTitleIfDirty();
        widget.onReorder(1);
        return KeyEventResult.handled;
      }
    }

    // Tab 缩进为上一兄弟子节点，Shift+Tab 提升至祖父节点
    if (key == LogicalKeyboardKey.tab && !isPrimaryMod && !isAlt) {
      _commitTitleIfDirty();
      if (isShift) {
        widget.onOutdent();
      } else {
        widget.onIndent();
      }
      return KeyEventResult.handled;
    }

    // Enter 新增同级节点（根节点自动新增子节点）
    if ((key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter) &&
        !isShift &&
        !isPrimaryMod &&
        !isAlt) {
      _commitTitleIfDirty();
      widget.onAddSibling();
      return KeyEventResult.handled;
    }

    // 上下方向键在可见大纲行之间快速移动焦点
    if (!isAlt && !isPrimaryMod && !isShift) {
      if (key == LogicalKeyboardKey.arrowUp) {
        _commitTitleIfDirty();
        widget.onMoveVertical(-1);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowDown) {
        _commitTitleIfDirty();
        widget.onMoveVertical(1);
        return KeyEventResult.handled;
      }
    }

    if (key == LogicalKeyboardKey.escape) {
      _commitTitleIfDirty();
      _titleFocusNode.unfocus();
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  KeyEventResult _handleNoteKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final hw = HardwareKeyboard.instance;
    final isPrimaryMod = hw.isControlPressed || hw.isMetaPressed;
    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.escape) {
      _commitNoteIfDirty();
      _titleFocusNode.requestFocus();
      return KeyEventResult.handled;
    }
    if (isPrimaryMod &&
        (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter)) {
      _commitNoteIfDirty();
      _titleFocusNode.requestFocus();
      return KeyEventResult.handled;
    }
    if (isPrimaryMod && !hw.isAltPressed) {
      if (key == LogicalKeyboardKey.keyZ) {
        if (hw.isShiftPressed) {
          _performRedo();
        } else {
          _commitNoteIfDirty();
          if (widget.controller.canUndo) {
            widget.controller.undo();
            _syncTextControllersFromActiveNode();
          }
        }
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyY) {
        _performRedo();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  bool _canAcceptDraggedNode(String? draggedId) {
    if (draggedId == null) return false;
    if (widget.isFiltering) return false;
    final project = widget.project;
    if (draggedId == project.rootNodeId || draggedId == widget.node.id) {
      return false;
    }
    if (widget.controller.isDescendant(draggedId, widget.node.id)) {
      return false;
    }
    return project.nodes.containsKey(draggedId);
  }

  DropZone _resolveDropZone(Offset globalOffset) {
    if (widget.node.isRoot) return DropZone.inside;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || box.size.height <= 0) {
      return DropZone.inside;
    }
    final localY = box.globalToLocal(globalOffset).dy;
    final ratio = (localY / box.size.height).clamp(0.0, 1.0);
    if (ratio < 0.28) return DropZone.above;
    if (ratio > 0.72) return DropZone.below;
    return DropZone.inside;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final isTouch =
        AetherTheme.metricsOf(context).density == AetherDensity.touch;
    final node = widget.node;
    final ctrl = widget.controller;
    final showChevron = !widget.isFiltering && node.hasChildren;
    final canDrag = !widget.isFiltering && !node.isRoot;
    final showActions = _hovered ||
        widget.isSelected ||
        _titleFocusNode.hasFocus ||
        _noteFocusNode.hasFocus ||
        isTouch;
    final isRoot = node.isRoot;
    final titleFontSize = isRoot ? 17.0 : (widget.depth == 1 ? 14.5 : 13.5);
    final titleWeight =
        isRoot ? FontWeight.w700 : (widget.depth == 1 ? FontWeight.w600 : FontWeight.w400);
    final radius = BorderRadius.circular(8);

    Widget dragHandle = canDrag
        ? Draggable<String>(
            key: ValueKey('outline_drag_handle_${node.id}'),
            data: node.id,
            maxSimultaneousDrags: 1,
            feedback: Material(
              color: Colors.transparent,
              child: Container(
                constraints: const BoxConstraints(maxWidth: 260),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: scheme.primary.withValues(alpha: 0.5)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.14),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: widget.accent,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        extractPlainFirstLine(node.title).isEmpty
                            ? '未命名主题'
                            : extractPlainFirstLine(node.title),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            childWhenDragging: SizedBox(
              width: isTouch ? 24 : 18,
              height: isTouch ? 24 : 18,
              child: Center(
                child: AetherIcon(
                  AetherIcons.dragIndicator,
                  size: 14,
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.25),
                ),
              ),
            ),
            child: MouseRegion(
              cursor: SystemMouseCursors.grab,
              child: SizedBox(
                width: isTouch ? 24 : 18,
                height: isTouch ? 24 : 18,
                child: Center(
                  child: AetherIcon(
                    AetherIcons.dragIndicator,
                    size: 14,
                    color: showActions
                        ? scheme.onSurfaceVariant.withValues(alpha: 0.7)
                        : Colors.transparent,
                  ),
                ),
              ),
            ),
          )
        : SizedBox(width: isTouch ? 24 : 18);

    return DragTarget<String>(
      onWillAcceptWithDetails: (details) {
        final ok = _canAcceptDraggedNode(details.data);
        if (!ok) {
          if (_activeDropZone != null) setState(() => _activeDropZone = null);
          return false;
        }
        final zone = _resolveDropZone(details.offset);
        if (_activeDropZone != zone) {
          setState(() => _activeDropZone = zone);
        }
        return true;
      },
      onMove: (details) {
        if (!_canAcceptDraggedNode(details.data)) return;
        final zone = _resolveDropZone(details.offset);
        if (_activeDropZone != zone) {
          setState(() => _activeDropZone = zone);
        }
      },
      onLeave: (_) {
        if (_activeDropZone != null) {
          setState(() => _activeDropZone = null);
        }
      },
      onAcceptWithDetails: (details) {
        final zone = _activeDropZone ?? _resolveDropZone(details.offset);
        setState(() => _activeDropZone = null);
        _commitTitleIfDirty();
        _commitNoteIfDirty();
        ctrl.moveNode(details.data, node.id, zone);
      },
      builder: (context, candidateData, rejectedData) {
        final dropZone = candidateData.isNotEmpty ? _activeDropZone : null;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (dropZone == DropZone.above)
              Container(
                height: 2.5,
                margin: EdgeInsets.only(left: 16 + widget.indent, right: 8),
                decoration: BoxDecoration(
                  color: scheme.primary,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            MouseRegion(
              onEnter: (_) => setState(() => _hovered = true),
              onExit: (_) => setState(() => _hovered = false),
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () {
                  widget.onSelect();
                  if (!_titleFocusNode.hasFocus && !_noteFocusNode.hasFocus) {
                    _titleFocusNode.requestFocus();
                  }
                },
                child: Container(
                  decoration: dropZone == DropZone.inside
                      ? BoxDecoration(
                          borderRadius: radius,
                          border: Border.all(color: scheme.primary, width: 1.5),
                          color: scheme.primary.withValues(alpha: 0.08),
                        )
                      : null,
                  child: AetherStateLayer(
                    hovered: _hovered,
                    selected: widget.isSelected,
                    color: widget.isSelected ? scheme.primary : null,
                    borderRadius: radius,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        4 + widget.indent,
                        isTouch ? 8 : 4,
                        6,
                        isTouch ? 8 : 4,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              dragHandle,
                              SizedBox(
                                width: isTouch ? 24 : 20,
                                height: isTouch ? 24 : 20,
                                child: showChevron
                                    ? GestureDetector(
                                        key: ValueKey(
                                          'outline_collapse_${node.id}',
                                        ),
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () =>
                                            ctrl.toggleCollapse(node.id),
                                        child: Center(
                                          child: AetherIcon(
                                            node.isCollapsed
                                                ? AetherIcons.chevronRight
                                                : AetherIcons.expandMore,
                                            size: isTouch ? 16 : 15,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ),
                                      )
                                    : null,
                              ),
                              if (node.isTask)
                                GestureDetector(
                                  key: ValueKey('outline_done_${node.id}'),
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => ctrl.toggleDone(node.id),
                                  child: Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: AetherIcon(
                                      node.isDone
                                          ? AetherIcons.checkBox
                                          : AetherIcons.checkBoxOutlineBlank,
                                      size: 16,
                                      color: node.isDone
                                          ? widget.accent
                                          : scheme.onSurfaceVariant,
                                    ),
                                  ),
                                )
                              else
                                Container(
                                  width: isRoot ? 8.5 : 7.0,
                                  height: isRoot ? 8.5 : 7.0,
                                  margin:
                                      const EdgeInsets.only(left: 2, right: 8),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: widget.isFloating
                                        ? scheme.onSurfaceVariant
                                            .withValues(alpha: 0.45)
                                        : widget.accent,
                                  ),
                                ),
                              if (node.isDeliverable)
                                Padding(
                                  padding: const EdgeInsets.only(right: 4),
                                  child: AetherIcon(
                                    AetherIcons.workspacePremium,
                                    size: 13.5,
                                    color: scheme.primary,
                                  ),
                                ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    TextField(
                                      key: ValueKey('outline_title_${node.id}'),
                                      controller: _titleController,
                                      focusNode: _titleFocusNode,
                                      minLines: 1,
                                      maxLines: 1,
                                      textInputAction: TextInputAction.next,
                                      style: TextStyle(
                                        fontSize: titleFontSize,
                                        fontWeight: titleWeight,
                                        height: 1.35,
                                        color: node.isDone
                                            ? scheme.onSurfaceVariant
                                            : scheme.onSurface,
                                        decoration: node.isDone
                                            ? TextDecoration.lineThrough
                                            : null,
                                      ),
                                      decoration: InputDecoration(
                                        isDense: true,
                                        border: InputBorder.none,
                                        enabledBorder: InputBorder.none,
                                        focusedBorder: InputBorder.none,
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                          vertical: 4,
                                        ),
                                        hintText: '未命名主题',
                                        hintStyle: TextStyle(
                                          color: scheme.onSurfaceVariant
                                              .withValues(alpha: 0.5),
                                        ),
                                      ),
                                    ),
                                    if (widget.parentBreadcrumb != null &&
                                        widget.parentBreadcrumb!.isNotEmpty)
                                      Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 2),
                                        child: Text(
                                          widget.parentBreadcrumb!,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              if (widget.progress.total > 0)
                                Padding(
                                  padding: const EdgeInsets.only(left: 6),
                                  child: Text(
                                    '${widget.progress.done}/${widget.progress.total}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: scheme.onSurfaceVariant,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                              if (showActions || node.hasNote) ...[
                                const SizedBox(width: 4),
                                ExMindTooltip(
                                  message: node.isTask ? '取消任务项' : '转为任务项',
                                  child: AetherIconButton(
                                    key: ValueKey(
                                      'outline_toggle_task_${node.id}',
                                    ),
                                    icon: AetherIcons.taskAlt,
                                    semanticLabel:
                                        node.isTask ? '取消任务项' : '转为任务项',
                                    size: AetherControlSize.small,
                                    selected: node.isTask,
                                    onPressed: () {
                                      _commitTitleIfDirty();
                                      ctrl.toggleTask(node.id);
                                    },
                                  ),
                                ),
                                ExMindTooltip(
                                  message: widget.isNoteExpanded
                                      ? '收起内联备注'
                                      : (node.hasNote ? '展开内联备注' : '添加内联备注'),
                                  child: AetherIconButton(
                                    key: ValueKey(
                                      'outline_toggle_note_${node.id}',
                                    ),
                                    icon: AetherIcons.stickyNote2,
                                    semanticLabel: widget.isNoteExpanded
                                        ? '收起内联备注'
                                        : '展开内联备注',
                                    size: AetherControlSize.small,
                                    selected:
                                        widget.isNoteExpanded || node.hasNote,
                                    onPressed: widget.onToggleNoteExpanded,
                                  ),
                                ),
                                if (showActions)
                                  ExMindTooltip(
                                    message: '添加子节点',
                                    child: AetherIconButton(
                                      key: ValueKey(
                                        'outline_add_child_${node.id}',
                                      ),
                                      icon: AetherIcons.subdirectoryArrowRight,
                                      semanticLabel: '添加子节点',
                                      size: AetherControlSize.small,
                                      onPressed: () {
                                        _commitTitleIfDirty();
                                        widget.onAddChild();
                                      },
                                    ),
                                  ),
                              ],
                            ],
                          ),
                          if (!widget.isNoteExpanded && node.hasNote)
                            Padding(
                              padding: const EdgeInsets.only(
                                left: 46,
                                right: 8,
                                bottom: 3,
                              ),
                              child: GestureDetector(
                                onTap: widget.onToggleNoteExpanded,
                                child: Text(
                                  extractPlainFirstLine(node.note),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ),
                          if (widget.isNoteExpanded)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(44, 4, 8, 6),
                              child: AetherTextField(
                                key: ValueKey('outline_note_field_${node.id}'),
                                controller: _noteController,
                                focusNode: _noteFocusNode,
                                size: AetherControlSize.small,
                                minLines: 2,
                                maxLines: 6,
                                hintText: '输入节点备注（失焦或 Ctrl+Enter 保存）...',
                                clearOnEscape: false,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (dropZone == DropZone.below)
              Container(
                height: 2.5,
                margin: EdgeInsets.only(left: 16 + widget.indent, right: 8),
                decoration: BoxDecoration(
                  color: scheme.primary,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
          ],
        );
      },
    );
  }
}
