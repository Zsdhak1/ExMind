import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../models/mind_map_project.dart';
import '../models/project_snapshot.dart';
import '../models/selective_diff_merge.dart';
import '../models/sync_conflict_diff.dart';
import '../state/mind_map_controller.dart';

class _SnapshotDiffBundle {
  const _SnapshotDiffBundle({
    required this.snapshot,
    required this.diff,
  });

  final MindMapProject snapshot;
  final SyncProjectDiff diff;
}

Future<void> showProjectHistoryDialog(
  BuildContext context, {
  required MindMapController controller,
}) async {
  final project = controller.activeProject;
  if (project == null || controller.isViewingSharedProject) return;
  await showAetherDialog<void>(
    context: context,
    width: 600,
    adaptToBottomSheet: true,
    header: const Text('项目历史快照'),
    builder: (_) => ProjectHistoryDialog(
      key: const ValueKey('project_history_dialog'),
      controller: controller,
      projectId: project.id,
    ),
    footer: Builder(
      builder: (ctx) => Align(
        alignment: Alignment.centerRight,
        child: AetherButton(
          label: '关闭',
          variant: AetherButtonVariant.text,
          onPressed: () => Navigator.of(ctx).pop(),
        ),
      ),
    ),
  );
}

class ProjectHistoryDialog extends StatefulWidget {
  const ProjectHistoryDialog({
    super.key,
    required this.controller,
    required this.projectId,
  });

  final MindMapController controller;
  final String projectId;

  @override
  State<ProjectHistoryDialog> createState() => _ProjectHistoryDialogState();
}

class _ProjectHistoryDialogState extends State<ProjectHistoryDialog> {
  MindMapController get controller => widget.controller;
  List<ProjectSnapshotMeta> items = [];
  final diffs = <String, Future<_SnapshotDiffBundle?>>{};
  final _expandedIds = <String>{};
  final _selectedSheets = <String, Set<String>>{};
  final _selectedBranches = <String, Set<SelectiveNodeRef>>{};
  final _selectedNodes = <String, Set<SelectiveNodeRef>>{};
  bool busy = false;
  String? error;
  String? _feedbackText;
  AetherFeedbackTone _feedbackTone = AetherFeedbackTone.info;

  @override
  void initState() {
    super.initState();
    _run(() async {});
  }

  Future<void> _run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
      items = await controller.listProjectSnapshots(widget.projectId);
      diffs.clear();
    } catch (e) {
      error = '操作失败，$e';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _confirm(
    ProjectSnapshotMeta meta, {
    required bool restore,
  }) async {
    final ok = await showAetherConfirmDialog(
      context: context,
      title: restore ? '恢复此版本？' : '删除此快照？',
      message: restore ? '将替换当前项目内容，恢复前会自动留存一份兜底快照。' : '删除后无法找回这份快照。',
      confirmText: restore ? '恢复' : '删除',
      cancelText: '取消',
      destructive: true,
      adaptToBottomSheet: true,
    );
    if (ok != true || !mounted) return;
    await _run(() async {
      if (restore) {
        if (!await controller.restoreProjectSnapshot(
          meta.id,
          projectId: widget.projectId,
        )) {
          throw StateError('无法恢复此版本，请检查快照和存储空间');
        }
        _feedbackText = '已整份恢复所选历史版本（支持 Ctrl+Z 撤销）';
        _feedbackTone = AetherFeedbackTone.success;
      } else {
        await controller.deleteProjectSnapshot(widget.projectId, meta.id);
        _expandedIds.remove(meta.id);
        _selectedSheets.remove(meta.id);
        _selectedBranches.remove(meta.id);
        _selectedNodes.remove(meta.id);
      }
    });
  }

  Future<_SnapshotDiffBundle?> _loadDiffBundle(ProjectSnapshotMeta meta) async {
    final record = await controller.loadProjectSnapshotRecord(
      widget.projectId,
      meta.id,
    );
    final snapshot = record?.toProject();
    final current = controller.activeProject;
    if (snapshot == null || current == null || current.id != widget.projectId) {
      return null;
    }
    return _SnapshotDiffBundle(
      snapshot: snapshot,
      diff: computeSyncProjectDiff(current, snapshot),
    );
  }

  Set<String> _sheetsFor(String snapshotId) =>
      _selectedSheets.putIfAbsent(snapshotId, () => <String>{});

  Set<SelectiveNodeRef> _branchesFor(String snapshotId) =>
      _selectedBranches.putIfAbsent(snapshotId, () => <SelectiveNodeRef>{});

  Set<SelectiveNodeRef> _nodesFor(String snapshotId) =>
      _selectedNodes.putIfAbsent(snapshotId, () => <SelectiveNodeRef>{});

  Set<String> _descendantIdsInSheet(MindCanvasSheet? sheet, String nodeId) {
    if (sheet == null || !sheet.nodes.containsKey(nodeId)) {
      return const <String>{};
    }
    final visited = <String>{nodeId};
    final queue = <String>[nodeId];
    final descendants = <String>{};
    while (queue.isNotEmpty) {
      final id = queue.removeLast();
      final node = sheet.nodes[id];
      if (node == null) continue;
      for (final cid in node.childrenIds) {
        if (sheet.nodes.containsKey(cid) && visited.add(cid)) {
          descendants.add(cid);
          queue.add(cid);
        }
      }
    }
    return descendants;
  }

  int _countDescendantsInSheet(MindCanvasSheet? sheet, String nodeId) =>
      _descendantIdsInSheet(sheet, nodeId).length;

  SelectiveNodeRef? _findCoveringBranchAncestor(
    String snapshotId,
    MindCanvasSheet? snapshotSheet,
    SelectiveNodeRef ref,
  ) {
    if (snapshotSheet == null) return null;
    final branches = _branchesFor(snapshotId);
    final visited = <String>{ref.nodeId};
    var cursor = snapshotSheet.nodes[ref.nodeId]?.parentId;
    while (cursor != null && visited.add(cursor)) {
      final ancestorRef = SelectiveNodeRef(sheetId: ref.sheetId, nodeId: cursor);
      if (branches.contains(ancestorRef)) {
        return ancestorRef;
      }
      cursor = snapshotSheet.nodes[cursor]?.parentId;
    }
    return null;
  }

  bool _isCoveredBySelectedBranch(
    String snapshotId,
    MindCanvasSheet? snapshotSheet,
    SelectiveNodeRef ref,
  ) {
    final branches = _branchesFor(snapshotId);
    if (branches.contains(ref)) return true;
    return _findCoveringBranchAncestor(snapshotId, snapshotSheet, ref) != null;
  }

  void _selectSubtreeInDiff({
    required String sheetId,
    required String nodeId,
    required MindCanvasSheet sheet,
    required Map<String, SyncNodeDiffItem> diffById,
    required Set<SelectiveNodeRef> branches,
    required Set<SelectiveNodeRef> nodes,
  }) {
    final diffItem = diffById[nodeId];
    final ref = SelectiveNodeRef(sheetId: sheetId, nodeId: nodeId);
    if (diffItem != null &&
        diffItem.kind == SyncNodeChangeKind.addedRemote &&
        _countDescendantsInSheet(sheet, nodeId) > 0) {
      branches.add(ref);
      nodes.remove(ref);
      return;
    }
    if (diffItem != null) {
      nodes.add(ref);
    }
    final node = sheet.nodes[nodeId];
    if (node == null) return;
    for (final cid in node.childrenIds) {
      _selectSubtreeInDiff(
        sheetId: sheetId,
        nodeId: cid,
        sheet: sheet,
        diffById: diffById,
        branches: branches,
        nodes: nodes,
      );
    }
  }

  ({int restoreCount, int deleteCount}) _selectionBreakdown(
    String snapshotId,
    _SnapshotDiffBundle bundle,
  ) {
    final snapshotSheetMap = <String, MindCanvasSheet>{
      for (final s in bundle.snapshot.resolvedSheets) s.id: s,
    };
    final selectedSheets = _sheetsFor(snapshotId);
    final selectedNodes = _nodesFor(snapshotId);
    var restoreCount = 0;
    var deleteCount = 0;
    for (final item in bundle.diff.nodeChanges) {
      final ref = SelectiveNodeRef(sheetId: item.sheetId, nodeId: item.nodeId);
      final sheetSelected = selectedSheets.contains(item.sheetId);
      final isSelected = sheetSelected ||
          _isCoveredBySelectedBranch(
            snapshotId,
            snapshotSheetMap[item.sheetId],
            ref,
          ) ||
          selectedNodes.contains(ref);
      if (!isSelected) continue;
      if (item.kind == SyncNodeChangeKind.addedLocal) {
        deleteCount++;
      } else {
        restoreCount++;
      }
    }
    return (restoreCount: restoreCount, deleteCount: deleteCount);
  }

  void _toggleSheetSelection(String snapshotId, String sheetId, bool selected) {
    setState(() {
      final sheets = _sheetsFor(snapshotId);
      if (selected) {
        sheets.add(sheetId);
      } else {
        sheets.remove(sheetId);
      }
      _feedbackText = null;
    });
  }

  void _toggleItemSelection(
    String snapshotId,
    SyncNodeDiffItem item,
    MindCanvasSheet? snapshotSheet,
    List<SyncNodeDiffItem> sheetDiffItems,
    bool selected,
  ) {
    final ref = SelectiveNodeRef(sheetId: item.sheetId, nodeId: item.nodeId);
    final descendants = item.kind == SyncNodeChangeKind.addedRemote
        ? _descendantIdsInSheet(snapshotSheet, item.nodeId)
        : const <String>{};
    final isBranchItem = descendants.isNotEmpty;
    setState(() {
      final branches = _branchesFor(snapshotId);
      final nodes = _nodesFor(snapshotId);
      if (selected) {
        if (isBranchItem) {
          branches.add(ref);
          nodes.remove(ref);
          for (final descId in descendants) {
            final descRef =
                SelectiveNodeRef(sheetId: item.sheetId, nodeId: descId);
            branches.remove(descRef);
            nodes.remove(descRef);
          }
        } else {
          nodes.add(ref);
        }
      } else {
        branches.remove(ref);
        nodes.remove(ref);
        for (final descId in descendants) {
          final descRef =
              SelectiveNodeRef(sheetId: item.sheetId, nodeId: descId);
          branches.remove(descRef);
          nodes.remove(descRef);
        }

        // 若该节点被祖先分支覆盖，则拆解祖先分支：保留路径上的祖先与其余兄弟分支，仅排除当前节点及其子树。
        if (snapshotSheet != null) {
          final diffById = <String, SyncNodeDiffItem>{
            for (final d in sheetDiffItems) d.nodeId: d,
          };
          while (true) {
            final coveringAncestor = _findCoveringBranchAncestor(
              snapshotId,
              snapshotSheet,
              ref,
            );
            if (coveringAncestor == null) break;
            branches.remove(coveringAncestor);

            final pathUp = <String>[ref.nodeId];
            var cursor = snapshotSheet.nodes[ref.nodeId]?.parentId;
            final visited = <String>{ref.nodeId};
            while (cursor != null && visited.add(cursor)) {
              pathUp.add(cursor);
              if (cursor == coveringAncestor.nodeId) break;
              cursor = snapshotSheet.nodes[cursor]?.parentId;
            }
            if (pathUp.last != coveringAncestor.nodeId) break;
            final pathDown = pathUp.reversed.toList(growable: false);
            for (var i = 0; i < pathDown.length - 1; i++) {
              final currentId = pathDown[i];
              final nextOnPathId = pathDown[i + 1];
              if (diffById.containsKey(currentId)) {
                nodes.add(
                  SelectiveNodeRef(sheetId: item.sheetId, nodeId: currentId),
                );
              }
              final currentNode = snapshotSheet.nodes[currentId];
              if (currentNode == null) continue;
              for (final cid in currentNode.childrenIds) {
                if (cid == nextOnPathId) continue;
                _selectSubtreeInDiff(
                  sheetId: item.sheetId,
                  nodeId: cid,
                  sheet: snapshotSheet,
                  diffById: diffById,
                  branches: branches,
                  nodes: nodes,
                );
              }
            }
          }
        }
      }
      _feedbackText = null;
    });
  }

  Future<void> _handleSelectiveRestore(
    ProjectSnapshotMeta meta,
    _SnapshotDiffBundle bundle,
  ) async {
    final sheets = _sheetsFor(meta.id);
    final branches = _branchesFor(meta.id);
    final nodes = _nodesFor(meta.id);
    if (sheets.isEmpty && branches.isEmpty && nodes.isEmpty) return;

    final breakdown = _selectionBreakdown(meta.id, bundle);
    if (breakdown.deleteCount > 0) {
      final ok = await showAetherConfirmDialog(
        context: context,
        title: '确认删除当前新增节点？',
        message: '所选项包含 ${breakdown.deleteCount} 个快照之后新增的节点，'
            '应用后将从当前项目中删除它们（操作前会自动留存兜底快照，支持 Ctrl+Z 撤销）。',
        confirmText: '确认应用',
        cancelText: '取消',
        destructive: true,
        adaptToBottomSheet: true,
      );
      if (ok != true || !mounted) return;
    }

    final selection = SelectiveMergeSelection(
      defaultSource: SelectiveMergeSource.base,
      sheetChoices: <String, SelectiveMergeSource>{
        for (final sid in sheets) sid: SelectiveMergeSource.incoming,
      },
      branchChoices: <SelectiveNodeRef, SelectiveMergeSource>{
        for (final ref in branches) ref: SelectiveMergeSource.incoming,
      },
      nodeChoices: <SelectiveNodeRef, SelectiveMergeSource>{
        for (final ref in nodes) ref: SelectiveMergeSource.incoming,
      },
    );

    await _run(() async {
      final res = await controller.restoreProjectSnapshotSelectively(
        meta.id,
        selection,
        projectId: widget.projectId,
      );
      if (res == null) {
        throw StateError('部分恢复失败，请检查快照与本地存储状态');
      }
      _selectedSheets.remove(meta.id);
      _selectedBranches.remove(meta.id);
      _selectedNodes.remove(meta.id);
      final repairNote = res.hasRepairs ? '（${res.repairSummary}）' : '';
      if (breakdown.deleteCount > 0 && res.adoptedIncomingNodeCount > 0) {
        _feedbackText =
            '已选择性恢复 ${res.adoptedIncomingNodeCount} 个节点并删除 ${breakdown.deleteCount} 个当前新增节点$repairNote，支持 Ctrl+Z 一步撤销';
      } else if (breakdown.deleteCount > 0) {
        _feedbackText =
            '已删除 ${breakdown.deleteCount} 个当前新增节点$repairNote，支持 Ctrl+Z 一步撤销';
      } else {
        _feedbackText =
            '已选择性恢复 ${res.adoptedIncomingNodeCount} 个节点$repairNote，支持 Ctrl+Z 一步撤销';
      }
      _feedbackTone = AetherFeedbackTone.success;
    });
  }

  Widget _summaryRow(ProjectSnapshotMeta meta, _SnapshotDiffBundle? bundle, bool loading) {
    if (loading) {
      return const Text('正在比较…');
    }
    if (bundle == null) return const Text('无法读取快照');
    final diff = bundle.diff;
    if (!diff.hasSemanticChanges) return const Text('与当前一致');
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        AetherTag(label: '新增 ${diff.remoteOnlyCount}'),
        AetherTag(label: '修改 ${diff.modifiedCount}'),
        AetherTag(label: '删除 ${diff.localOnlyCount}'),
      ],
    );
  }

  Widget _expandedDiffSection(
    BuildContext context,
    ProjectSnapshotMeta meta,
    _SnapshotDiffBundle bundle,
  ) {
    final colors = AetherTheme.colorsOf(context);
    final snapshotSheetMap = <String, MindCanvasSheet>{
      for (final s in bundle.snapshot.resolvedSheets) s.id: s,
    };
    final grouped = <String, ({String title, List<SyncNodeDiffItem> items})>{};
    for (final item in bundle.diff.nodeChanges) {
      grouped
          .putIfAbsent(
            item.sheetId,
            () => (title: item.sheetTitle, items: <SyncNodeDiffItem>[]),
          )
          .items
          .add(item);
    }

    final breakdown = _selectionBreakdown(meta.id, bundle);
    final selectedCount = breakdown.restoreCount + breakdown.deleteCount;
    final hasDeleteSelection = breakdown.deleteCount > 0;
    final selectedSheets = _sheetsFor(meta.id);
    final selectedNodes = _nodesFor(meta.id);

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          for (final entry in grouped.entries) ...[
            Builder(
              builder: (context) {
                final sheetId = entry.key;
                final sheetSelected = selectedSheets.contains(sheetId);
                final snapshotSheet = snapshotSheetMap[sheetId];
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 6,
                  children: [
                    Row(
                      children: [
                        AetherCheckBox(
                          key: ValueKey(
                            'history_select_sheet_${meta.id}_$sheetId',
                          ),
                          value: sheetSelected,
                          size: AetherControlSize.small,
                          label: '整张画布：${entry.value.title}',
                          onChanged: busy
                              ? null
                              : (v) => _toggleSheetSelection(
                                    meta.id,
                                    sheetId,
                                    v == true,
                                  ),
                        ),
                      ],
                    ),
                    for (final item in entry.value.items)
                      Builder(
                        builder: (context) {
                          final ref = SelectiveNodeRef(
                            sheetId: item.sheetId,
                            nodeId: item.nodeId,
                          );
                          final descendantCount =
                              item.kind == SyncNodeChangeKind.addedRemote
                                  ? _countDescendantsInSheet(
                                      snapshotSheet,
                                      item.nodeId,
                                    )
                                  : 0;
                          final coveredByBranch = _isCoveredBySelectedBranch(
                            meta.id,
                            snapshotSheet,
                            ref,
                          );
                          final isChecked = sheetSelected ||
                              coveredByBranch ||
                              selectedNodes.contains(ref);
                          final (kindLabel, kindTone) = switch (item.kind) {
                            SyncNodeChangeKind.addedRemote => (
                                '已删除',
                                AetherTone.success,
                              ),
                            SyncNodeChangeKind.modified => (
                                '已修改',
                                AetherTone.warning,
                              ),
                            SyncNodeChangeKind.addedLocal => (
                                '当前新增',
                                isChecked
                                    ? AetherTone.danger
                                    : AetherTone.warning,
                              ),
                          };
                          return Padding(
                            padding: const EdgeInsets.only(left: 12),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                AetherCheckBox(
                                  key: ValueKey(
                                    'history_select_node_${meta.id}_${item.sheetId}_${item.nodeId}',
                                  ),
                                  value: isChecked,
                                  size: AetherControlSize.small,
                                  onChanged: busy || sheetSelected
                                      ? null
                                      : (v) => _toggleItemSelection(
                                            meta.id,
                                            item,
                                            snapshotSheet,
                                            entry.value.items,
                                            v == true,
                                          ),
                                ),
                                const SizedBox(width: 6),
                                AetherTag(
                                  label: kindLabel,
                                  tone: kindTone,
                                  size: AetherControlSize.small,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    item.displayTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: colors.onSurface,
                                    ),
                                  ),
                                ),
                                if (item.kind ==
                                    SyncNodeChangeKind.addedLocal) ...[
                                  const SizedBox(width: 6),
                                  AetherTag(
                                    label: isChecked ? '将删除' : '勾选将删除',
                                    tone: AetherTone.danger,
                                    outlined: !isChecked,
                                    size: AetherControlSize.small,
                                  ),
                                ],
                                if (descendantCount > 0) ...[
                                  const SizedBox(width: 6),
                                  AetherTag(
                                    label: '整支 ${descendantCount + 1} 节点',
                                    outlined: true,
                                    size: AetherControlSize.small,
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
                  ],
                );
              },
            ),
          ],
          const AetherDivider(thickness: 0.6),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Text(
                hasDeleteSelection && breakdown.restoreCount > 0
                    ? '将恢复 ${breakdown.restoreCount} 项并删除 ${breakdown.deleteCount} 个当前新增节点（可按 Ctrl+Z 撤销）'
                    : hasDeleteSelection
                        ? '将删除 ${breakdown.deleteCount} 个当前新增节点（操作后可按 Ctrl+Z 撤销）'
                        : selectedCount > 0
                            ? '已勾选 $selectedCount 项（恢复后可按 Ctrl+Z 撤销）'
                            : '勾选节点、分支或整张画布进行局部恢复',
                style: TextStyle(
                  fontSize: 11.5,
                  color: hasDeleteSelection
                      ? colors.danger
                      : colors.onSurfaceVariant,
                  fontWeight:
                      hasDeleteSelection ? FontWeight.w500 : FontWeight.normal,
                ),
              ),
              AetherButton(
                key: ValueKey('selective_restore_btn_${meta.id}'),
                label: hasDeleteSelection && breakdown.restoreCount == 0
                    ? '删除所选新增 (${breakdown.deleteCount})'
                    : hasDeleteSelection
                        ? '应用变更 ($selectedCount)'
                        : (selectedCount > 0
                            ? '恢复所选项 ($selectedCount)'
                            : '恢复所选项'),
                variant: AetherButtonVariant.filled,
                tone: hasDeleteSelection
                    ? AetherTone.danger
                    : AetherTone.primary,
                size: AetherControlSize.small,
                loading: busy,
                onPressed: busy || selectedCount == 0
                    ? null
                    : () => _handleSelectiveRestore(meta, bundle),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _item(ProjectSnapshotMeta meta) => FutureBuilder<_SnapshotDiffBundle?>(
        future: diffs.putIfAbsent(meta.id, () => _loadDiffBundle(meta)),
        builder: (context, state) {
          final loading = state.connectionState != ConnectionState.done;
          final bundle = state.data;
          final canExpand =
              bundle != null && bundle.diff.nodeChanges.isNotEmpty;
          final isExpanded = _expandedIds.contains(meta.id) && canExpand;

          return AetherCard(
            key: ValueKey(meta.id),
            padding: const EdgeInsets.all(16),
            magneticHover: false,
            elevateOnHover: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      meta.createdAt.toLocal().toString().substring(0, 16),
                      style: const TextStyle(
                        fontFeatures: [FontFeature.tabularFigures()],
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    AetherTag(label: meta.reason, outlined: true),
                    Text('${meta.nodeCount} 个节点'),
                  ],
                ),
                const SizedBox(height: 8),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final actions = Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (canExpand)
                          AetherButton(
                            key: ValueKey('expand_snapshot_${meta.id}'),
                            label: isExpanded ? '收起差异' : '按分支恢复',
                            variant: AetherButtonVariant.tonal,
                            size: AetherControlSize.small,
                            onPressed: busy
                                ? null
                                : () => setState(() {
                                      if (isExpanded) {
                                        _expandedIds.remove(meta.id);
                                      } else {
                                        _expandedIds.add(meta.id);
                                      }
                                    }),
                          ),
                        AetherButton(
                          key: ValueKey('restore_snapshot_${meta.id}'),
                          label: '恢复此版本',
                          variant: AetherButtonVariant.text,
                          size: AetherControlSize.small,
                          onPressed:
                              busy ? null : () => _confirm(meta, restore: true),
                        ),
                        AetherIconButton(
                          icon: AetherIcons.delete,
                          semanticLabel: '删除快照',
                          size: AetherControlSize.small,
                          onPressed: busy
                              ? null
                              : () => _confirm(meta, restore: false),
                        ),
                      ],
                    );
                    if (constraints.maxWidth < 420) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 6,
                        children: [
                          _summaryRow(meta, bundle, loading),
                          Align(alignment: Alignment.centerRight, child: actions),
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: _summaryRow(meta, bundle, loading)),
                        const SizedBox(width: 8),
                        actions,
                      ],
                    );
                  },
                ),
                if (isExpanded) _expandedDiffSection(context, meta, bundle),
              ],
            ),
          );
        },
      );

  @override
  Widget build(BuildContext context) => SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.58,
        child: ListView.separated(
          itemCount: items.length + 1,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, i) {
            if (i > 0) return _item(items[i - 1]);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  runSpacing: 8,
                  spacing: 8,
                  children: [
                    Text(
                      controller.activeProject?.name ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: AetherTheme.of(context).colors.onSurfaceVariant,
                      ),
                    ),
                    AetherButton(
                      key: const ValueKey('create_snapshot_btn'),
                      label: '立即保存快照',
                      leadingIcon: AetherIcons.save,
                      onPressed: busy
                          ? null
                          : () => _run(() async {
                                final meta =
                                    await controller.createProjectSnapshot(
                                  projectId: widget.projectId,
                                );
                                if (meta == null) throw StateError('项目不可用');
                              }),
                    ),
                  ],
                ),
                if (_feedbackText != null)
                  AetherInlineAlert(
                    key: const ValueKey('project_history_feedback'),
                    tone: _feedbackTone,
                    compact: true,
                    message: _feedbackText!,
                  ),
                if (error != null)
                  AetherInlineAlert(
                    tone: AetherFeedbackTone.danger,
                    compact: true,
                    message: error!,
                  ),
                if (!busy && items.isEmpty && error == null)
                  const AetherEmptyState(
                    title: '暂无快照',
                    description: '保存当前版本后，可在这里比较和恢复。',
                  ),
              ],
            );
          },
        ),
      );
}
