import 'package:uuid/uuid.dart';

import '../models/mind_map_project.dart';
import '../models/project_snapshot.dart';
import '../models/sync_conflict_diff.dart';

export 'project_snapshot_service_web.dart'
    if (dart.library.io) 'project_snapshot_service_io.dart';

abstract class ProjectSnapshotRepository {
  Future<List<ProjectSnapshotMeta>> listSnapshots(String projectId);
  Future<ProjectSnapshotRecord?> loadSnapshot(
    String projectId,
    String snapshotId,
  );
  Future<ProjectSnapshotMeta?> saveSnapshot(
    MindMapProject project, {
    required String reason,
    int maxPerProject = 15,
    bool skipIfSameHash = true,
  });
  Future<void> deleteSnapshot(String projectId, String snapshotId);
  Future<void> deleteProjectSnapshots(String projectId);
}

class PreparedProjectSnapshot {
  const PreparedProjectSnapshot({
    required this.contentHash,
    this.projectJson,
    this.encodedProjectJson,
  });

  final String contentHash;
  final Map<String, dynamic>? projectJson;
  final String? encodedProjectJson;
}

/// 串行处理写入和清理，避免自动保存与手动快照同时读到旧列表。
abstract class BaseSnapshotRepository implements ProjectSnapshotRepository {
  Future<void>? _pending;

  Future<T> serialize<T>(Future<T> Function() action) {
    final prev = _pending;
    final result = prev == null ? action() : prev.then((_) => action());
    final done = result.then<void>((_) {}, onError: (Object _) {});
    _pending = done;
    done.whenComplete(() {
      if (identical(_pending, done)) _pending = null;
    });
    return result;
  }

  Future<PreparedProjectSnapshot> prepareSnapshot(
    MindMapProject project, {
    String? previousContentHash,
  }) async {
    final projectJson = project.toJson();
    final hash = computeProjectSemanticHashFromJson(projectJson);
    return PreparedProjectSnapshot(
      contentHash: hash,
      projectJson: projectJson,
    );
  }

  Future<void> writePreparedSnapshot(
    ProjectSnapshotMeta meta,
    PreparedProjectSnapshot prepared,
    List<ProjectSnapshotMeta> expired,
  ) => writeSnapshot(
    ProjectSnapshotRecord(meta: meta, projectJson: prepared.projectJson!),
    expired,
  );

  Future<void> writeSnapshot(
    ProjectSnapshotRecord record,
    List<ProjectSnapshotMeta> expired,
  );

  @override
  Future<ProjectSnapshotMeta?> saveSnapshot(
    MindMapProject project, {
    required String reason,
    int maxPerProject = 15,
    bool skipIfSameHash = true,
  }) => serialize(() async {
    if (maxPerProject < 1) throw ArgumentError.value(maxPerProject);
    final list = await listSnapshots(project.id);
    final prepared = await prepareSnapshot(
      project,
      previousContentHash: skipIfSameHash ? list.firstOrNull?.contentHash : null,
    );
    final hash = prepared.contentHash;
    if (skipIfSameHash && list.firstOrNull?.contentHash == hash) return null;
    final now = DateTime.now().toUtc();
    final meta = ProjectSnapshotMeta(
      id: const Uuid().v4(),
      projectId: project.id,
      projectName: project.name,
      createdAt: list.isEmpty || now.isAfter(list.first.createdAt)
          ? now
          : list.first.createdAt.add(const Duration(microseconds: 1)),
      reason: reason,
      nodeCount: project.nodes.length,
      contentHash: hash,
    );
    await writePreparedSnapshot(
      meta,
      prepared,
      list.skip(maxPerProject - 1).toList(),
    );
    return meta;
  });
}

/// 内存与浏览器共用按项目分组的有序列表。
class InMemoryProjectSnapshotRepository extends BaseSnapshotRepository {
  final _records = <String, List<ProjectSnapshotRecord>>{};

  Future<List<ProjectSnapshotRecord>> readRecords(String id) async =>
      _records[id] ?? [];
  Future<void> replaceRecords(
    String id,
    List<ProjectSnapshotRecord> records,
  ) async {
    if (records.isEmpty) {
      _records.remove(id);
    } else {
      _records[id] = records;
    }
  }

  @override
  Future<List<ProjectSnapshotMeta>> listSnapshots(String projectId) async =>
      (await readRecords(projectId)).map((r) => r.meta).toList();

  @override
  Future<ProjectSnapshotRecord?> loadSnapshot(
    String projectId,
    String snapshotId,
  ) async =>
      (await readRecords(projectId))
          .where((r) => r.meta.id == snapshotId)
          .firstOrNull;

  @override
  Future<void> writeSnapshot(
    ProjectSnapshotRecord record,
    List<ProjectSnapshotMeta> expired,
  ) async {
    final id = record.meta.projectId;
    final records = await readRecords(id);
    await replaceRecords(id, [
      record,
      ...records.take(records.length - expired.length),
    ]);
  }

  @override
  Future<void> deleteSnapshot(String projectId, String snapshotId) =>
      serialize(() async {
        final records = await readRecords(projectId);
        await replaceRecords(
          projectId,
          records.where((r) => r.meta.id != snapshotId).toList(),
        );
      });

  @override
  Future<void> deleteProjectSnapshots(String projectId) =>
      serialize(() => replaceRecords(projectId, []));
}
