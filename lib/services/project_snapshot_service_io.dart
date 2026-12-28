import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../models/project_snapshot.dart';
import 'project_snapshot_service.dart';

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
  Future<ProjectSnapshotRecord?> loadSnapshot(
    String projectId,
    String snapshotId,
  ) async {
    final file = await _file(projectId, snapshotId);
    if (!await file.exists()) return null;
    try {
      final record = ProjectSnapshotRecord.fromJson(
        jsonDecode(await file.readAsString()) as Map<String, dynamic>,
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

  @override
  Future<void> writeSnapshot(
    ProjectSnapshotRecord record,
    List<ProjectSnapshotMeta> expired,
  ) async {
    final meta = record.meta;
    final file = await _file(meta.projectId, meta.id);
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(
      '{"meta":${jsonEncode(meta)},\n"projectJson":${jsonEncode(record.projectJson)}}',
      flush: true,
    );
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
