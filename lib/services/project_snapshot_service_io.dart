import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:path_provider/path_provider.dart';

import '../models/mind_map_project.dart';
import '../models/project_snapshot.dart';
import '../models/sync_conflict_diff.dart';
import 'project_snapshot_service.dart';

PreparedProjectSnapshot _prepareProjectSnapshotInIsolate(
  MindMapProject project,
  String? previousContentHash,
) {
  final projectJson = project.toJson();
  final contentHash = computeProjectSemanticHashFromJson(projectJson);
  if (previousContentHash != null && contentHash == previousContentHash) {
    return PreparedProjectSnapshot(contentHash: contentHash);
  }
  return PreparedProjectSnapshot(
    contentHash: contentHash,
    encodedProjectJson: jsonEncode(projectJson),
  );
}

Future<void> _writeEncodedSnapshotTempFile(
  Map<String, dynamic> metaJson,
  String encodedProjectJson,
  String tempPath,
) async {
  final payload =
      '{"meta":${jsonEncode(metaJson)},\n"projectJson":$encodedProjectJson}';
  await File(tempPath).writeAsString(payload, flush: true);
}

Future<void> _writeSnapshotRecordTempFile(
  ProjectSnapshotRecord record,
  String tempPath,
) async {
  final payload =
      '{"meta":${jsonEncode(record.meta)},\n"projectJson":${jsonEncode(record.projectJson)}}';
  await File(tempPath).writeAsString(payload, flush: true);
}

Future<ProjectSnapshotRecord?> _readAndDecodeSnapshotFile(
  String path,
  String projectId,
  String snapshotId,
) async {
  try {
    final record = ProjectSnapshotRecord.fromJson(
      jsonDecode(await File(path).readAsString()) as Map<String, dynamic>,
    );
    return record.meta.projectId == projectId && record.meta.id == snapshotId
        ? record
        : null;
  } on FileSystemException {
    rethrow;
  } catch (_) {
    return null;
  }
}

ProjectSnapshotRepository createPlatformSnapshotRepository() =>
    IoProjectSnapshotRepository();

class IoProjectSnapshotRepository extends BaseSnapshotRepository {
  IoProjectSnapshotRepository({this.rootDir});

  final Directory? rootDir;

  Future<Directory> _directory(String id) async {
    final root =
        rootDir ??
        Directory(
          '${(await getApplicationDocumentsDirectory()).path}/ExMindData/snapshots',
        );
    final safe = RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id)
        ? id
        : '~${base64Url.encode(utf8.encode(id))}';
    return Directory('${root.path}/$safe');
  }

  Future<File> _file(String projectId, String id) async {
    if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id)) {
      throw const FormatException('快照编号无效');
    }
    return File('${(await _directory(projectId)).path}/$id.json');
  }

  @override
  Future<List<ProjectSnapshotMeta>> listSnapshots(String projectId) async {
    final dir = await _directory(projectId);
    final list = <ProjectSnapshotMeta>[];
    if (!await dir.exists()) return list;
    await for (final entry in dir.list(followLinks: false)) {
      if (entry is! File || !entry.path.endsWith('.json')) continue;
      try {
        // 第一行仅含元信息，避免为时间线反序列化全部项目。
        final line = await entry
            .openRead()
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .first;
        const prefix = '{"meta":';
        if (!line.startsWith(prefix) || !line.endsWith(',')) continue;
        final meta = ProjectSnapshotMeta.fromJson(
          jsonDecode(line.substring(prefix.length, line.length - 1))
              as Map<String, dynamic>,
        );
        if (meta.projectId == projectId &&
            entry.uri.pathSegments.last == '${meta.id}.json') {
          list.add(meta);
        }
      } on FileSystemException {
        rethrow;
      } catch (_) {
        // 单个文件损坏不影响其他历史版本。
      }
    }
    return list..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  @override
  Future<PreparedProjectSnapshot> prepareSnapshot(
    MindMapProject project, {
    String? previousContentHash,
  }) => Isolate.run(
    () => _prepareProjectSnapshotInIsolate(project, previousContentHash),
  );

  @override
  Future<ProjectSnapshotRecord?> loadSnapshot(
    String projectId,
    String snapshotId,
  ) async {
    final file = await _file(projectId, snapshotId);
    if (!await file.exists()) return null;
    final path = file.path;
    return Isolate.run(
      () => _readAndDecodeSnapshotFile(path, projectId, snapshotId),
    );
  }

  @override
  Future<void> writePreparedSnapshot(
    ProjectSnapshotMeta meta,
    PreparedProjectSnapshot prepared,
    List<ProjectSnapshotMeta> expired,
  ) async {
    final encodedProjectJson = prepared.encodedProjectJson;
    if (encodedProjectJson == null) {
      return super.writePreparedSnapshot(meta, prepared, expired);
    }
    final file = await _file(meta.projectId, meta.id);
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    final metaJson = meta.toJson();
    final tempPath = temp.path;
    await Isolate.run(
      () => _writeEncodedSnapshotTempFile(metaJson, encodedProjectJson, tempPath),
    );
    await temp.rename(file.path);
    for (final old in expired) {
      await _remove(meta.projectId, old.id);
    }
  }

  @override
  Future<void> writeSnapshot(
    ProjectSnapshotRecord record,
    List<ProjectSnapshotMeta> expired,
  ) async {
    final meta = record.meta;
    final file = await _file(meta.projectId, meta.id);
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    final tempPath = temp.path;
    await Isolate.run(() => _writeSnapshotRecordTempFile(record, tempPath));
    await temp.rename(file.path);
    for (final old in expired) {
      await _remove(meta.projectId, old.id);
    }
  }

  Future<void> _remove(String projectId, String snapshotId) async {
    final file = await _file(projectId, snapshotId);
    if (await file.exists()) await file.delete();
  }

  @override
  Future<void> deleteSnapshot(String projectId, String snapshotId) =>
      serialize(() => _remove(projectId, snapshotId));

  @override
  Future<void> deleteProjectSnapshots(String projectId) => serialize(() async {
    final dir = await _directory(projectId);
    if (await dir.exists()) await dir.delete(recursive: true);
  });
}
