import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/selective_diff_merge.dart';
import '../models/sync_audit_entry.dart';
import '../models/sync_conflict_diff.dart';
import '../services/github_sync_service.dart';
import '../state/mind_map_controller.dart';

enum _SyncAuditTab {
  diff,
  audit,
}

enum _SyncDiffFilter {
  all,
  modified,
  localOnly,
  remoteOnly,
}

enum _SyncAuditFilter {
  all,
  problemsOnly,
}

const List<FontFeature> _tabular = <FontFeature>[FontFeature.tabularFigures()];

/// 弹出「云端同步冲突与审计」弹窗（桌面居中对话框，移动端自适应底部面板）。
Future<void> showSyncConflictAuditDialog(
  BuildContext context, {
  required MindMapController controller,
  int initialTab = 0,
}) {
  return showAetherDialog<void>(
    context: context,
    width: 640,
    adaptToBottomSheet: true,
    header: ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final hasConflict = controller.hasPendingSyncConflict;
        final colors = AetherTheme.colorsOf(context);
        return Row(
          children: [
            AetherIcon(
              hasConflict ? AetherIcons.warning : AetherIcons.history,
              size: 18,
              color: hasConflict ? colors.warning : colors.onSurface,
            ),
            const SizedBox(width: 8),
            const Flexible(
              child: Text(
                '云端同步冲突与审计',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (hasConflict) ...[
              const SizedBox(width: 8),
              const AetherTag(
                label: '待处理',
                dot: true,
                tone: AetherTone.warning,
                size: AetherControlSize.small,
              ),
            ],
          ],
        );
      },
    ),
    builder: (_) => _SyncConflictAuditBody(
      controller: controller,
      initialTab: initialTab == 1 ? _SyncAuditTab.audit : _SyncAuditTab.diff,
    ),
  );
}

String _fmtTs(DateTime value) {
  final local = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
}

String _fmtShortTs(DateTime value) {
  final local = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}';
}

Color? _tryParseHexColor(String? raw) {
  if (raw == null) return null;
  var cleaned = raw.trim().replaceFirst('#', '');
  if (cleaned.length == 6) cleaned = 'FF$cleaned';
  if (cleaned.length != 8) return null;
  final parsed = int.tryParse(cleaned, radix: 16);
  return parsed == null ? null : Color(parsed);
}

class _SyncConflictAuditBody extends StatefulWidget {
  const _SyncConflictAuditBody({
    required this.controller,
    required this.initialTab,
  });

  final MindMapController controller;
  final _SyncAuditTab initialTab;

  @override
  State<_SyncConflictAuditBody> createState() => _SyncConflictAuditBodyState();
}

class _SyncConflictAuditBodyState extends State<_SyncConflictAuditBody> {
  late Listenable _listenable;
  late _SyncAuditTab _tab = widget.initialTab;
  _SyncDiffFilter _diffFilter = _SyncDiffFilter.all;
  _SyncAuditFilter _auditFilter = _SyncAuditFilter.all;
  final Map<SelectiveNodeRef, SelectiveMergeSource> _nodeChoices =
      <SelectiveNodeRef, SelectiveMergeSource>{};
  SelectiveMergeSource _projectNameChoice = SelectiveMergeSource.base;
  SelectiveMergeSource _layoutModeChoice = SelectiveMergeSource.base;
  final Map<String, SelectiveMergeSource> _sheetTitleChoices =
      <String, SelectiveMergeSource>{};
  final Map<String, SelectiveMergeSource> _sheetStyleChoices =
      <String, SelectiveMergeSource>{};
  final Map<String, SelectiveMergeSource> _sheetAnnotationChoices =
      <String, SelectiveMergeSource>{};
  String? _choicesConflictKey;
  bool _busy = false;
  String? _feedbackText;
  AetherFeedbackTone _feedbackTone = AetherFeedbackTone.info;

  @override
  void initState() {
    super.initState();
    _listenable = Listenable.merge(<Listenable>[
      widget.controller,
      widget.controller.isSyncingGitHubListenable,
    ]);
  }

  @override
  void didUpdateWidget(covariant _SyncConflictAuditBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _listenable = Listenable.merge(<Listenable>[
        widget.controller,
        widget.controller.isSyncingGitHubListenable,
      ]);
    }
  }

  void _setFeedback(String message, AetherFeedbackTone tone) {
    if (!mounted) return;
    setState(() {
      _feedbackText = message;
      _feedbackTone = tone;
    });
  }

  void _syncChoicesForConflict(
    GitHubPushResult conflict,
    SyncProjectDiff? diff,
  ) {
    final key = '${conflict.projectId ?? ''}::${conflict.remoteSha ?? ''}';
    if (_choicesConflictKey != key) {
      _choicesConflictKey = key;
      _nodeChoices.clear();
      _projectNameChoice = SelectiveMergeSource.base;
      _layoutModeChoice = SelectiveMergeSource.base;
      _sheetTitleChoices.clear();
      _sheetStyleChoices.clear();
      _sheetAnnotationChoices.clear();
    }
    if (diff == null) return;
    final validRefs = <SelectiveNodeRef>{};
    for (final item in diff.nodeChanges) {
      final ref = SelectiveNodeRef(sheetId: item.sheetId, nodeId: item.nodeId);
      validRefs.add(ref);
      _nodeChoices.putIfAbsent(ref, () => SelectiveMergeSource.base);
    }
    _nodeChoices.removeWhere((ref, _) => !validRefs.contains(ref));

    final validTitleSheets = <String>{};
    final validStyleSheets = <String>{};
    final validAnnotationSheets = <String>{};
    for (final meta in diff.sheetMetaChanges) {
      if (meta.titleChanged) {
        validTitleSheets.add(meta.sheetId);
        _sheetTitleChoices.putIfAbsent(
          meta.sheetId,
          () => SelectiveMergeSource.base,
        );
      }
      if (meta.canvasStyleChanged || meta.layoutModeChanged) {
        validStyleSheets.add(meta.sheetId);
        _sheetStyleChoices.putIfAbsent(
          meta.sheetId,
          () => SelectiveMergeSource.base,
        );
      }
      if (meta.annotationsChanged || meta.inkStrokesChanged) {
        validAnnotationSheets.add(meta.sheetId);
        _sheetAnnotationChoices.putIfAbsent(
          meta.sheetId,
          () => SelectiveMergeSource.base,
        );
      }
    }
    _sheetTitleChoices.removeWhere((id, _) => !validTitleSheets.contains(id));
    _sheetStyleChoices.removeWhere((id, _) => !validStyleSheets.contains(id));
    _sheetAnnotationChoices
        .removeWhere((id, _) => !validAnnotationSheets.contains(id));
  }

  SelectiveMergeSource _choiceForItem(SyncNodeDiffItem item) {
    final ref = SelectiveNodeRef(sheetId: item.sheetId, nodeId: item.nodeId);
    return _nodeChoices[ref] ?? SelectiveMergeSource.base;
  }

  void _setChoiceForItem(SyncNodeDiffItem item, SelectiveMergeSource source) {
    final ref = SelectiveNodeRef(sheetId: item.sheetId, nodeId: item.nodeId);
    setState(() {
      _nodeChoices[ref] = source;
      _feedbackText = null;
    });
  }

  void _setBulkChoice(
    Iterable<SyncNodeDiffItem> items,
    SelectiveMergeSource source, {
    String? sheetId,
  }) {
    setState(() {
      for (final item in items) {
        _nodeChoices[SelectiveNodeRef(
          sheetId: item.sheetId,
          nodeId: item.nodeId,
        )] = source;
      }
      if (sheetId != null) {
        if (_sheetTitleChoices.containsKey(sheetId)) {
          _sheetTitleChoices[sheetId] = source;
        }
        if (_sheetStyleChoices.containsKey(sheetId)) {
          _sheetStyleChoices[sheetId] = source;
        }
        if (_sheetAnnotationChoices.containsKey(sheetId)) {
          _sheetAnnotationChoices[sheetId] = source;
        }
      }
      _feedbackText = null;
    });
  }

  Future<void> _handleSelectiveMerge(SyncProjectDiff diff) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _feedbackText = null;
    });
    final choices = <SelectiveNodeRef, SelectiveMergeSource>{
      for (final item in diff.nodeChanges)
        SelectiveNodeRef(sheetId: item.sheetId, nodeId: item.nodeId):
            _choiceForItem(item),
    };
    final hasSheetLayoutChoice =
        diff.sheetMetaChanges.any((m) => m.layoutModeChanged);
    final res = await widget.controller.resolveConflictSelectively(
      SelectiveMergeSelection(
        defaultSource: SelectiveMergeSource.base,
        nodeChoices: choices,
        projectNameSource: diff.nameChanged ? _projectNameChoice : null,
        layoutModeSource:
            diff.layoutModeChanged && !hasSheetLayoutChoice
                ? _layoutModeChoice
                : null,
        sheetTitleChoices: Map<String, SelectiveMergeSource>.of(
          _sheetTitleChoices,
        ),
        sheetStyleChoices: Map<String, SelectiveMergeSource>.of(
          _sheetStyleChoices,
        ),
        sheetAnnotationChoices: Map<String, SelectiveMergeSource>.of(
          _sheetAnnotationChoices,
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    final tone = !res.applied
        ? AetherFeedbackTone.danger
        : (res.pushResult == null ||
                res.pushResult!.outcome == GitHubPushOutcome.synced
            ? AetherFeedbackTone.success
            : AetherFeedbackTone.warning);
    _setFeedback(res.message, tone);
  }

  Future<void> _handleKeepBoth() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _feedbackText = null;
    });
    final backupName = await widget.controller.resolveConflictKeepBoth();
    if (!mounted) return;
    setState(() => _busy = false);
    if (backupName != null) {
      _setFeedback(
        '已另存本地副本「$backupName」，原项目已更新为云端版本',
        AetherFeedbackTone.success,
      );
    } else {
      _setFeedback(
        '当前冲突缺少云端快照，请先尝试重新拉取或覆盖云端',
        AetherFeedbackTone.warning,
      );
    }
  }

  Future<void> _handleAcceptRemote() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _feedbackText = null;
    });
    final ok = await widget.controller.acceptRemoteConflictVersion();
    if (!mounted) return;
    setState(() => _busy = false);
    _setFeedback(
      ok ? '已采用云端最新版本' : '当前无可采用的云端版本快照',
      ok ? AetherFeedbackTone.success : AetherFeedbackTone.warning,
    );
  }

  Future<void> _handleForcePushLocal() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _feedbackText = null;
    });
    final res = await widget.controller.pushActiveProjectToGitHub(
      forceOverwrite: true,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    _setFeedback(
      res.message,
      res.outcome == GitHubPushOutcome.synced
          ? AetherFeedbackTone.success
          : AetherFeedbackTone.danger,
    );
  }

  Future<void> _copyDiagnostics() async {
    final text = widget.controller.buildSyncAuditDiagnosticText();
    await Clipboard.setData(ClipboardData(text: text));
    _setFeedback('已复制脱敏同步诊断摘要（不含 Token）', AetherFeedbackTone.success);
  }

  @override
  Widget build(BuildContext context) {
    final maxListHeight =
        (MediaQuery.sizeOf(context).height * 0.56).clamp(240.0, 440.0);

    return ListenableBuilder(
      listenable: _listenable,
      builder: (context, _) {
        final ctrl = widget.controller;
        final conflict = ctrl.pendingSyncConflict;

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            AetherSegmentedControl<_SyncAuditTab>(
              key: const ValueKey('sync_audit_tab_segment'),
              size: AetherControlSize.small,
              value: _tab,
              onChanged: (v) => setState(() {
                _tab = v;
                _feedbackText = null;
              }),
              segments: [
                AetherSegment<_SyncAuditTab>(
                  value: _SyncAuditTab.diff,
                  label: conflict != null ? '冲突差异 (1)' : '冲突差异',
                ),
                AetherSegment<_SyncAuditTab>(
                  value: _SyncAuditTab.audit,
                  label: ctrl.syncAuditLog.isNotEmpty
                      ? '同步审计 (${ctrl.syncAuditLog.length})'
                      : '同步审计',
                ),
              ],
            ),
            if (_feedbackText != null)
              AetherInlineAlert(
                key: const ValueKey('sync_audit_feedback'),
                tone: _feedbackTone,
                compact: true,
                message: _feedbackText!,
              ),
            if (_tab == _SyncAuditTab.diff)
              _buildDiffTab(context, ctrl, conflict, maxListHeight)
            else
              _buildAuditTab(context, ctrl, maxListHeight),
          ],
        );
      },
    );
  }

  Widget _buildDiffTab(
    BuildContext context,
    MindMapController ctrl,
    GitHubPushResult? conflict,
    double maxListHeight,
  ) {
    final colors = AetherTheme.colorsOf(context);
    if (conflict == null) {
      final gh = ctrl.githubSyncConfig;
      return AetherEmptyState(
        illustration: AetherIcon(
          AetherIcons.cloudDone,
          size: 28,
          color: colors.success,
        ),
        title: '当前没有待处理的云端冲突',
        description: gh.isConfigured
            ? '同步仓库：${gh.repoFullName}，上次同步 ${gh.lastSyncedAt == null ? '暂无' : _fmtShortTs(gh.lastSyncedAt!)}'
            : '尚未连接 GitHub 同步仓库',
      );
    }

    final localProject = ctrl.activeProject;
    final remoteProject = conflict.remoteProject;
    final hasBothProjects = localProject != null &&
        remoteProject != null &&
        localProject.id == remoteProject.id;
    final diff = hasBothProjects
        ? computeSyncProjectDiff(localProject, remoteProject)
        : null;
    _syncChoicesForConflict(conflict, diff);

    final filteredItems = diff == null
        ? const <SyncNodeDiffItem>[]
        : switch (_diffFilter) {
            _SyncDiffFilter.all => diff.nodeChanges,
            _SyncDiffFilter.modified => diff.nodeChanges
                .where((e) => e.kind == SyncNodeChangeKind.modified)
                .toList(growable: false),
            _SyncDiffFilter.localOnly => diff.nodeChanges
                .where((e) => e.kind == SyncNodeChangeKind.addedLocal)
                .toList(growable: false),
            _SyncDiffFilter.remoteOnly => diff.nodeChanges
                .where((e) => e.kind == SyncNodeChangeKind.addedRemote)
                .toList(growable: false),
          };

    final sheetGroups = <String, ({String title, List<SyncNodeDiffItem> items})>{};
    if (diff != null) {
      for (final item in diff.nodeChanges) {
        sheetGroups
            .putIfAbsent(
              item.sheetId,
              () => (title: item.sheetTitle, items: <SyncNodeDiffItem>[]),
            )
            .items
            .add(item);
      }
    }
    var selectedLocalCount = 0;
    var selectedRemoteCount = 0;
    void tallyChoice(SelectiveMergeSource source) {
      if (source == SelectiveMergeSource.incoming) {
        selectedRemoteCount++;
      } else {
        selectedLocalCount++;
      }
    }

    final hasSheetLayoutChoice =
        diff != null && diff.sheetMetaChanges.any((m) => m.layoutModeChanged);
    final hasMetaChanges = diff != null &&
        (diff.nameChanged ||
            diff.layoutModeChanged ||
            diff.sheetMetaChanges.isNotEmpty);
    final hasMergeableChanges =
        diff != null && (diff.nodeChanges.isNotEmpty || hasMetaChanges);

    if (diff != null) {
      for (final item in diff.nodeChanges) {
        tallyChoice(_choiceForItem(item));
      }
      if (diff.nameChanged) tallyChoice(_projectNameChoice);
      if (diff.layoutModeChanged && !hasSheetLayoutChoice) {
        tallyChoice(_layoutModeChoice);
      }
      for (final s in _sheetTitleChoices.values) {
        tallyChoice(s);
      }
      for (final s in _sheetStyleChoices.values) {
        tallyChoice(s);
      }
      for (final s in _sheetAnnotationChoices.values) {
        tallyChoice(s);
      }
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        AetherInlineAlert(
          tone: AetherFeedbackTone.warning,
          compact: true,
          message: conflict.conflictCause ?? '远端与本地版本出现分歧',
        ),
        if (diff != null)
          LayoutBuilder(
            builder: (context, constraints) {
              final localCard = _VersionSummaryCard(
                icon: AetherIcons.edit,
                label: '本地版本',
                sha: SyncAuditEntry.shortSha(conflict.knownRemoteSha),
                nodeCount: diff.localNodeCount,
                sheetCount: diff.localSheetCount,
                timestamp: diff.localUpdatedAt,
                accent: colors.primary,
              );
              final remoteCard = _VersionSummaryCard(
                icon: AetherIcons.cloudDone,
                label: '云端版本',
                sha: SyncAuditEntry.shortSha(conflict.remoteSha),
                nodeCount: diff.remoteNodeCount,
                sheetCount: diff.remoteSheetCount,
                timestamp: diff.remoteUpdatedAt,
                accent: colors.success,
              );
              if (constraints.maxWidth >= 340) {
                return Row(
                  children: [
                    Expanded(child: localCard),
                    const SizedBox(width: 8),
                    Expanded(child: remoteCard),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [localCard, remoteCard],
              );
            },
          ),
        if (diff != null && hasMetaChanges)
          _buildMetaDiffSection(context, diff, hasSheetLayoutChoice),
        if (diff != null && diff.nodeChanges.isNotEmpty) ...[
          AetherSegmentedControl<_SyncDiffFilter>(
            key: const ValueKey('sync_diff_filter_segment'),
            size: AetherControlSize.small,
            value: _diffFilter,
            onChanged: (v) => setState(() => _diffFilter = v),
            segments: [
              AetherSegment<_SyncDiffFilter>(
                value: _SyncDiffFilter.all,
                label: '全部 (${diff.nodeChanges.length})',
              ),
              AetherSegment<_SyncDiffFilter>(
                value: _SyncDiffFilter.modified,
                label: '修改 (${diff.modifiedCount})',
              ),
              AetherSegment<_SyncDiffFilter>(
                value: _SyncDiffFilter.localOnly,
                label: '仅本地 (${diff.localOnlyCount})',
              ),
              AetherSegment<_SyncDiffFilter>(
                value: _SyncDiffFilter.remoteOnly,
                label: '仅云端 (${diff.remoteOnlyCount})',
              ),
            ],
          ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              AetherTag(
                label: '已选：本地 $selectedLocalCount · 云端 $selectedRemoteCount',
                outlined: true,
                size: AetherControlSize.small,
              ),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  AetherButton(
                    key: const ValueKey('sync_diff_bulk_local_btn'),
                    label: '当前筛选选本地',
                    variant: AetherButtonVariant.text,
                    tone: AetherTone.primary,
                    size: AetherControlSize.small,
                    onPressed: _busy || filteredItems.isEmpty
                        ? null
                        : () => _setBulkChoice(
                              filteredItems,
                              SelectiveMergeSource.base,
                            ),
                  ),
                  AetherButton(
                    key: const ValueKey('sync_diff_bulk_remote_btn'),
                    label: '当前筛选选云端',
                    variant: AetherButtonVariant.text,
                    tone: AetherTone.success,
                    size: AetherControlSize.small,
                    onPressed: _busy || filteredItems.isEmpty
                        ? null
                        : () => _setBulkChoice(
                              filteredItems,
                              SelectiveMergeSource.incoming,
                            ),
                  ),
                ],
              ),
            ],
          ),
          if (sheetGroups.length > 1)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final entry in sheetGroups.entries)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 4,
                      children: [
                        Text(
                          entry.value.title,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        AetherButton(
                          key: ValueKey('sync_diff_sheet_local_${entry.key}'),
                          label: '本地',
                          variant: AetherButtonVariant.text,
                          tone: AetherTone.primary,
                          size: AetherControlSize.small,
                          onPressed: _busy
                              ? null
                              : () => _setBulkChoice(
                                    entry.value.items,
                                    SelectiveMergeSource.base,
                                    sheetId: entry.key,
                                  ),
                        ),
                        AetherButton(
                          key: ValueKey('sync_diff_sheet_remote_${entry.key}'),
                          label: '云端',
                          variant: AetherButtonVariant.text,
                          tone: AetherTone.success,
                          size: AetherControlSize.small,
                          onPressed: _busy
                              ? null
                              : () => _setBulkChoice(
                                    entry.value.items,
                                    SelectiveMergeSource.incoming,
                                    sheetId: entry.key,
                                  ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: (MediaQuery.sizeOf(context).height *
                      (hasMetaChanges ? 0.26 : 0.40))
                  .clamp(160.0, hasMetaChanges ? 220.0 : 360.0),
            ),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: filteredItems.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, idx) => _SyncDiffItemCard(
                key: ValueKey(
                  'sync_diff_item_${filteredItems[idx].sheetId}_${filteredItems[idx].nodeId}',
                ),
                item: filteredItems[idx],
                choice: _choiceForItem(filteredItems[idx]),
                onChoiceChanged: _busy
                    ? null
                    : (source) => _setChoiceForItem(filteredItems[idx], source),
              ),
            ),
          ),
        ] else if (remoteProject == null)
          const AetherInlineAlert(
            tone: AetherFeedbackTone.info,
            compact: true,
            message: '未能读取远端项目详情（文件可能超过大小限制或暂不可达），建议点击「覆盖云端」前先核对仓库历史。',
          ),
        const AetherDivider(thickness: 0.6),
        Wrap(
          alignment: WrapAlignment.end,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            AetherButton(
              key: const ValueKey('sync_conflict_force_local_btn'),
              label: '覆盖云端',
              variant: AetherButtonVariant.outlined,
              tone: AetherTone.danger,
              size: AetherControlSize.small,
              loading: _busy,
              onPressed: _busy ? null : _handleForcePushLocal,
            ),
            if (remoteProject != null)
              AetherButton(
                key: const ValueKey('sync_conflict_accept_remote_btn'),
                label: '采用云端',
                variant: AetherButtonVariant.tonal,
                tone: AetherTone.neutral,
                size: AetherControlSize.small,
                loading: _busy,
                onPressed: _busy ? null : _handleAcceptRemote,
              ),
            if (hasBothProjects)
              AetherButton(
                key: const ValueKey('sync_conflict_keep_both_btn'),
                label: '保留两份（推荐）',
                variant: hasMergeableChanges
                    ? AetherButtonVariant.tonal
                    : AetherButtonVariant.filled,
                tone: AetherTone.primary,
                size: AetherControlSize.small,
                loading: _busy,
                onPressed: _busy ? null : _handleKeepBoth,
              ),
            if (hasBothProjects && hasMergeableChanges)
              AetherButton(
                key: const ValueKey('sync_conflict_selective_merge_btn'),
                label: '应用合并',
                variant: AetherButtonVariant.filled,
                tone: AetherTone.primary,
                size: AetherControlSize.small,
                loading: _busy,
                onPressed: _busy ? null : () => _handleSelectiveMerge(diff),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildMetaDiffSection(
    BuildContext context,
    SyncProjectDiff diff,
    bool hasSheetLayoutChoice,
  ) {
    final colors = AetherTheme.colorsOf(context);
    final rows = <Widget>[];

    Widget buildChoiceRow({
      required Key controlKey,
      required String label,
      required String detail,
      required SelectiveMergeSource value,
      required ValueChanged<SelectiveMergeSource> onChanged,
    }) {
      return Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              AetherTag(
                label: label,
                tone: AetherTone.warning,
                size: AetherControlSize.small,
              ),
              Flexible(
                child: Text(
                  detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onSurface,
                  ),
                ),
              ),
            ],
          ),
          AetherSegmentedControl<SelectiveMergeSource>(
            key: controlKey,
            size: AetherControlSize.small,
            value: value,
            onChanged: _busy ? null : onChanged,
            segments: const [
              AetherSegment<SelectiveMergeSource>(
                value: SelectiveMergeSource.base,
                label: '本地',
              ),
              AetherSegment<SelectiveMergeSource>(
                value: SelectiveMergeSource.incoming,
                label: '云端',
              ),
            ],
          ),
        ],
      );
    }

    if (diff.nameChanged) {
      rows.add(
        buildChoiceRow(
          controlKey: const ValueKey('sync_diff_meta_project_name'),
          label: '项目名称',
          detail: '${diff.localName} → ${diff.remoteName}',
          value: _projectNameChoice,
          onChanged: (v) => setState(() {
            _projectNameChoice = v;
            _feedbackText = null;
          }),
        ),
      );
    }
    if (diff.layoutModeChanged && !hasSheetLayoutChoice) {
      rows.add(
        buildChoiceRow(
          controlKey: const ValueKey('sync_diff_meta_layout_mode'),
          label: '排版模式',
          detail: '本地与云端排版模式不同',
          value: _layoutModeChoice,
          onChanged: (v) => setState(() {
            _layoutModeChoice = v;
            _feedbackText = null;
          }),
        ),
      );
    }
    for (final meta in diff.sheetMetaChanges) {
      if (meta.titleChanged) {
        rows.add(
          buildChoiceRow(
            controlKey: ValueKey('sync_diff_meta_title_${meta.sheetId}'),
            label: '画布标题',
            detail: '${meta.localTitle} → ${meta.remoteTitle}',
            value:
                _sheetTitleChoices[meta.sheetId] ?? SelectiveMergeSource.base,
            onChanged: (v) => setState(() {
              _sheetTitleChoices[meta.sheetId] = v;
              _feedbackText = null;
            }),
          ),
        );
      }
      if (meta.canvasStyleChanged || meta.layoutModeChanged) {
        final kind = meta.canvasStyleChanged && meta.layoutModeChanged
            ? '样式与排版'
            : (meta.canvasStyleChanged ? '画布样式' : '排版模式');
        rows.add(
          buildChoiceRow(
            controlKey: ValueKey('sync_diff_meta_style_${meta.sheetId}'),
            label: kind,
            detail: '画布「${meta.displayTitle}」',
            value:
                _sheetStyleChoices[meta.sheetId] ?? SelectiveMergeSource.base,
            onChanged: (v) => setState(() {
              _sheetStyleChoices[meta.sheetId] = v;
              _feedbackText = null;
            }),
          ),
        );
      }
      if (meta.annotationsChanged || meta.inkStrokesChanged) {
        final kind = meta.annotationsChanged && meta.inkStrokesChanged
            ? '标注与墨迹'
            : (meta.annotationsChanged ? '画布标注' : '画布墨迹');
        rows.add(
          buildChoiceRow(
            controlKey: ValueKey('sync_diff_meta_annotations_${meta.sheetId}'),
            label: kind,
            detail: '画布「${meta.displayTitle}」',
            value: _sheetAnnotationChoices[meta.sheetId] ??
                SelectiveMergeSource.base,
            onChanged: (v) => setState(() {
              _sheetAnnotationChoices[meta.sheetId] = v;
              _feedbackText = null;
            }),
          ),
        );
      }
    }

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 136),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: rows,
          ),
        ),
      ),
    );
  }

  Widget _buildAuditTab(
    BuildContext context,
    MindMapController ctrl,
    double maxListHeight,
  ) {
    final colors = AetherTheme.colorsOf(context);
    final entries = _auditFilter == _SyncAuditFilter.all
        ? ctrl.syncAuditLog
        : ctrl.syncAuditLog.where((e) => e.isProblem).toList(growable: false);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            AetherSegmentedControl<_SyncAuditFilter>(
              key: const ValueKey('sync_audit_filter_segment'),
              size: AetherControlSize.small,
              value: _auditFilter,
              onChanged: (v) => setState(() => _auditFilter = v),
              segments: const [
                AetherSegment<_SyncAuditFilter>(
                  value: _SyncAuditFilter.all,
                  label: '全部事件',
                ),
                AetherSegment<_SyncAuditFilter>(
                  value: _SyncAuditFilter.problemsOnly,
                  label: '冲突与异常',
                ),
              ],
            ),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                AetherButton(
                  key: const ValueKey('sync_audit_copy_btn'),
                  label: '复制诊断',
                  leadingIcon: AetherIcons.contentCopy,
                  variant: AetherButtonVariant.text,
                  tone: AetherTone.neutral,
                  size: AetherControlSize.small,
                  onPressed: _copyDiagnostics,
                ),
                AetherButton(
                  key: const ValueKey('sync_audit_clear_btn'),
                  label: '清空日志',
                  variant: AetherButtonVariant.text,
                  tone: ctrl.syncAuditLog.isNotEmpty
                      ? AetherTone.danger
                      : AetherTone.neutral,
                  size: AetherControlSize.small,
                  onPressed: ctrl.syncAuditLog.isNotEmpty
                      ? () {
                          ctrl.clearSyncAuditLog();
                          _setFeedback('已清空本机同步审计日志', AetherFeedbackTone.success);
                        }
                      : null,
                ),
              ],
            ),
          ],
        ),
        if (entries.isEmpty)
          AetherEmptyState(
            illustration: AetherIcon(
              AetherIcons.history,
              size: 28,
              color: colors.onSurfaceVariant,
            ),
            title: '暂无同步审计记录',
            description: '后续推送、自动快进拉取、版本号校准与冲突处置都会记录在此',
          )
        else
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxListHeight),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: entries.length,
              itemBuilder: (context, idx) => _SyncAuditTimelineItem(
                key: ValueKey('sync_audit_entry_${entries[idx].id}'),
                entry: entries[idx],
                isFirst: idx == 0,
                isLast: idx == entries.length - 1,
              ),
            ),
          ),
      ],
    );
  }
}

class _VersionSummaryCard extends StatelessWidget {
  const _VersionSummaryCard({
    required this.icon,
    required this.label,
    required this.sha,
    required this.nodeCount,
    required this.sheetCount,
    required this.timestamp,
    required this.accent,
  });

  final AetherIconName icon;
  final String label;
  final String sha;
  final int nodeCount;
  final int sheetCount;
  final DateTime timestamp;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    return AetherCard(
      variant: AetherCardVariant.filled,
      compact: true,
      magneticHover: false,
      elevateOnHover: false,
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Row(
            children: [
              AetherIcon(icon, size: 14, color: accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface,
                  ),
                ),
              ),
              AetherKbd(sha, small: true),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '$nodeCount 节点',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  fontFeatures: _tabular,
                  color: colors.onSurface,
                ),
              ),
              Text(
                '$sheetCount 画布',
                style: TextStyle(
                  fontSize: 11.5,
                  fontFeatures: _tabular,
                  color: colors.onSurfaceVariant,
                ),
              ),
              Text(
                _fmtShortTs(timestamp),
                style: TextStyle(
                  fontSize: 11.5,
                  fontFeatures: _tabular,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SyncDiffItemCard extends StatelessWidget {
  const _SyncDiffItemCard({
    super.key,
    required this.item,
    required this.choice,
    required this.onChoiceChanged,
  });

  final SyncNodeDiffItem item;
  final SelectiveMergeSource choice;
  final ValueChanged<SelectiveMergeSource>? onChoiceChanged;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final (badgeLabel, badgeTone) = switch (item.kind) {
      SyncNodeChangeKind.modified => ('修改', AetherTone.warning),
      SyncNodeChangeKind.addedLocal => ('仅本地', AetherTone.primary),
      SyncNodeChangeKind.addedRemote => ('仅云端', AetherTone.success),
    };
    final choiceHint = switch ((item.kind, choice)) {
      (SyncNodeChangeKind.addedLocal, SelectiveMergeSource.base) => '保留本地新增',
      (SyncNodeChangeKind.addedLocal, SelectiveMergeSource.incoming) =>
        '按云端移除',
      (SyncNodeChangeKind.addedRemote, SelectiveMergeSource.base) => '忽略云端新增',
      (SyncNodeChangeKind.addedRemote, SelectiveMergeSource.incoming) =>
        '并入云端节点',
      (SyncNodeChangeKind.modified, SelectiveMergeSource.base) => '保留本地修改',
      (SyncNodeChangeKind.modified, SelectiveMergeSource.incoming) => '采用云端修改',
    };

    return AetherCard(
      variant: AetherCardVariant.filled,
      compact: true,
      magneticHover: false,
      elevateOnHover: false,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Row(
            children: [
              AetherTag(
                label: badgeLabel,
                tone: badgeTone,
                size: AetherControlSize.small,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  item.displayTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              AetherTag(
                label: item.sheetTitle,
                outlined: true,
                size: AetherControlSize.small,
              ),
            ],
          ),
          if (item.kind == SyncNodeChangeKind.modified &&
              item.fieldDiffs.isNotEmpty)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [
                for (final fd in item.fieldDiffs) _FieldDiffRow(diff: fd),
              ],
            )
          else if ((item.localDetail ?? item.remoteDetail) != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: colors.surfaceContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                item.localDetail ?? item.remoteDetail!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.35,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Text(
                choiceHint,
                style: TextStyle(
                  fontSize: 11.5,
                  color: choice == SelectiveMergeSource.incoming
                      ? colors.success
                      : colors.primary,
                  fontWeight: FontWeight.w500,
                ),
              ),
              AetherSegmentedControl<SelectiveMergeSource>(
                key: ValueKey('sync_diff_choice_${item.sheetId}_${item.nodeId}'),
                size: AetherControlSize.small,
                value: choice,
                onChanged: onChoiceChanged == null
                    ? null
                    : (v) => onChoiceChanged!(v),
                segments: const [
                  AetherSegment<SelectiveMergeSource>(
                    value: SelectiveMergeSource.base,
                    label: '本地',
                  ),
                  AetherSegment<SelectiveMergeSource>(
                    value: SelectiveMergeSource.incoming,
                    label: '云端',
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FieldDiffRow extends StatelessWidget {
  const _FieldDiffRow({required this.diff});

  final SyncFieldDiff diff;

  Widget _fieldLabel(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    return SizedBox(
      width: 44,
      child: Text(
        diff.field,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w500,
          color: colors.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _colorChip(BuildContext context, String? hex) {
    final colors = AetherTheme.colorsOf(context);
    final parsed = _tryParseHexColor(hex);
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        Container(
          width: 11,
          height: 11,
          decoration: BoxDecoration(
            color: parsed ?? colors.surfaceContainerHighest,
            shape: BoxShape.circle,
            border: Border.all(
              color: colors.outlineVariant.withValues(alpha: 0.65),
              width: 0.7,
            ),
          ),
        ),
        if (hex != null && hex.trim().isNotEmpty)
          AetherKbd(hex.toUpperCase(), small: true)
        else
          Text(
            '默认',
            style: TextStyle(fontSize: 11.5, color: colors.onSurfaceVariant),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final arrow = AetherIcon(
      AetherIcons.chevronRight,
      size: 14,
      color: colors.onSurfaceVariant,
    );

    switch (diff.kind) {
      case SyncFieldDiffKind.taskStatus:
      case SyncFieldDiffKind.flag:
        final localDone = diff.localBool == true;
        final remoteDone = diff.remoteBool == true;
        return Row(
          children: [
            _fieldLabel(context),
            Expanded(
              child: Wrap(
                spacing: 4,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  AetherTag(
                    label: diff.localText ?? '否',
                    leadingIcon: localDone
                        ? AetherIcons.checkCircle
                        : AetherIcons.checkBox,
                    tone: localDone ? AetherTone.success : AetherTone.neutral,
                    size: AetherControlSize.small,
                  ),
                  arrow,
                  AetherTag(
                    label: diff.remoteText ?? '否',
                    leadingIcon: remoteDone
                        ? AetherIcons.checkCircle
                        : AetherIcons.checkBox,
                    tone: remoteDone ? AetherTone.success : AetherTone.neutral,
                    size: AetherControlSize.small,
                  ),
                ],
              ),
            ),
          ],
        );

      case SyncFieldDiffKind.styleColor:
        return Row(
          children: [
            _fieldLabel(context),
            Expanded(
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _colorChip(context, diff.localColorHex),
                  arrow,
                  _colorChip(context, diff.remoteColorHex),
                ],
              ),
            ),
          ],
        );

      case SyncFieldDiffKind.attachmentCount:
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: _fieldLabel(context),
            ),
            Expanded(
              child: Wrap(
                spacing: 4,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (diff.localItems.isNotEmpty)
                    for (final name in diff.localItems.take(2))
                      AetherTag(
                        label: name,
                        leadingIcon: AetherIcons.description,
                        tone: AetherTone.primary,
                        size: AetherControlSize.small,
                      )
                  else
                    AetherTag(
                      label: diff.localText ?? '0 项',
                      outlined: true,
                      size: AetherControlSize.small,
                    ),
                  arrow,
                  if (diff.remoteItems.isNotEmpty)
                    for (final name in diff.remoteItems.take(2))
                      AetherTag(
                        label: name,
                        leadingIcon: AetherIcons.description,
                        tone: AetherTone.success,
                        size: AetherControlSize.small,
                      )
                  else
                    AetherTag(
                      label: diff.remoteText ?? '0 项',
                      outlined: true,
                      size: AetherControlSize.small,
                    ),
                ],
              ),
            ),
          ],
        );

      case SyncFieldDiffKind.children:
        if (diff.localItems.isEmpty && diff.remoteItems.isEmpty) {
          return Row(
            children: [
              _fieldLabel(context),
              const AetherTag(
                label: '顺序已调整',
                outlined: true,
                size: AetherControlSize.small,
              ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [
            if (diff.localItems.isNotEmpty)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 44,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        '本地+',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: colors.primary,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        for (final childTitle in diff.localItems.take(3))
                          AetherTag(
                            label: childTitle,
                            tone: AetherTone.primary,
                            size: AetherControlSize.small,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            if (diff.remoteItems.isNotEmpty)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 44,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        '云端+',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: colors.success,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        for (final childTitle in diff.remoteItems.take(3))
                          AetherTag(
                            label: childTitle,
                            tone: AetherTone.success,
                            size: AetherControlSize.small,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
          ],
        );

      case SyncFieldDiffKind.text:
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 7),
              child: _fieldLabel(context),
            ),
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: colors.surfaceContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 4,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const AetherTag(
                          label: '本地',
                          tone: AetherTone.primary,
                          size: AetherControlSize.small,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              diff.localText ?? '（空）',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.3,
                                color: colors.onSurface,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const AetherTag(
                          label: '云端',
                          tone: AetherTone.success,
                          size: AetherControlSize.small,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              diff.remoteText ?? '（空）',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.3,
                                color: colors.onSurface,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
    }
  }
}

class _SyncAuditTimelineItem extends StatelessWidget {
  const _SyncAuditTimelineItem({
    super.key,
    required this.entry,
    required this.isFirst,
    required this.isLast,
  });

  final SyncAuditEntry entry;
  final bool isFirst;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final (tone, dotColor) = switch (entry.action) {
      SyncAuditAction.conflictDetected => (AetherTone.warning, colors.warning),
      SyncAuditAction.pushFailed ||
      SyncAuditAction.pullFailed =>
        (AetherTone.danger, colors.danger),
      SyncAuditAction.autoPullFastForward ||
      SyncAuditAction.shaReconciled ||
      SyncAuditAction.conflictResolvedKeepBoth ||
      SyncAuditAction.conflictResolvedSelectiveMerge ||
      SyncAuditAction.conflictResolvedRemote =>
        (AetherTone.success, colors.success),
      _ => (AetherTone.primary, colors.primary),
    };
    final lineColor = colors.outlineVariant.withValues(alpha: 0.45);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 18,
            child: Column(
              children: [
                Container(
                  width: 1,
                  height: 16,
                  color: isFirst ? Colors.transparent : lineColor,
                ),
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                Expanded(
                  child: Container(
                    width: 1,
                    color: isLast ? Colors.transparent : lineColor,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 8),
              child: AetherCard(
                variant: AetherCardVariant.filled,
                compact: true,
                magneticHover: false,
                elevateOnHover: false,
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 6,
                  children: [
                    Row(
                      children: [
                        AetherTag(
                          label: entry.actionLabel,
                          tone: tone,
                          size: AetherControlSize.small,
                        ),
                        if (entry.projectName != null) ...[
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              entry.projectName!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: colors.onSurface,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    Text(
                      entry.summary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        color: colors.onSurface,
                      ),
                    ),
                    if (entry.diffSummary != null)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: AetherTag(
                          label: entry.diffSummary!,
                          outlined: true,
                          size: AetherControlSize.small,
                        ),
                      ),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (entry.localShaBefore != null ||
                            entry.remoteSha != null)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 4,
                            children: [
                              AetherKbd(
                                SyncAuditEntry.shortSha(entry.localShaBefore),
                                small: true,
                              ),
                              AetherIcon(
                                AetherIcons.chevronRight,
                                size: 13,
                                color: colors.onSurfaceVariant,
                              ),
                              AetherKbd(
                                SyncAuditEntry.shortSha(entry.remoteSha),
                                small: true,
                              ),
                            ],
                          )
                        else
                          const SizedBox.shrink(),
                        Text(
                          _fmtTs(entry.timestamp),
                          style: TextStyle(
                            fontSize: 11,
                            fontFeatures: _tabular,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
