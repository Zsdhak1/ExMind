import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../models/project_snapshot.dart';
import '../models/sync_conflict_diff.dart';
import '../state/mind_map_controller.dart';

Future<void> showProjectHistoryDialog(
  BuildContext context, {
  required MindMapController controller,
}) async {
  final project = controller.activeProject;
  if (project == null || controller.isViewingSharedProject) return;
  await showAetherDialog<void>(
    context: context,
    width: 560,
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
  final diffs = <String, Future<SyncProjectDiff?>>{};
  bool busy = false;
  String? error;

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
      } else {
        await controller.deleteProjectSnapshot(widget.projectId, meta.id);
      }
    });
  }

  Future<SyncProjectDiff?> _diff(ProjectSnapshotMeta meta) async {
    final record = await controller.loadProjectSnapshotRecord(
      widget.projectId,
      meta.id,
    );
    final snapshot = record?.toProject();
    final current = controller.activeProject;
    if (snapshot == null || current == null || current.id != widget.projectId) {
      return null;
    }
    return computeSyncProjectDiff(current, snapshot);
  }

  Widget _summary(ProjectSnapshotMeta meta) => FutureBuilder<SyncProjectDiff?>(
    future: diffs.putIfAbsent(meta.id, () => _diff(meta)),
    builder: (context, state) {
      if (state.connectionState != ConnectionState.done) {
        return const Text('正在比较…');
      }
      final diff = state.data;
      if (diff == null) return const Text('无法读取快照');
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
    },
  );

  Widget _item(ProjectSnapshotMeta meta) => AetherCard(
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
            final actions = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AetherButton(
                  key: ValueKey('restore_snapshot_${meta.id}'),
                  label: '恢复此版本',
                  variant: AetherButtonVariant.text,
                  size: AetherControlSize.small,
                  onPressed: busy ? null : () => _confirm(meta, restore: true),
                ),
                const SizedBox(width: 4),
                AetherIconButton(
                  icon: AetherIcons.delete,
                  semanticLabel: '删除快照',
                  size: AetherControlSize.small,
                  onPressed: busy ? null : () => _confirm(meta, restore: false),
                ),
              ],
            );
            if (constraints.maxWidth < 400) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _summary(meta),
                  Align(alignment: Alignment.centerRight, child: actions),
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: _summary(meta)),
                actions,
              ],
            );
          },
        ),
      ],
    ),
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
                          final meta = await controller.createProjectSnapshot(
                            projectId: widget.projectId,
                          );
                          if (meta == null) throw StateError('项目不可用');
                        }),
                ),
              ],
            ),
            if (error != null) Text(error!),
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
