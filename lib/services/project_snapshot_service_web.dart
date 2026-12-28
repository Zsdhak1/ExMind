import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/project_snapshot.dart';
import 'project_snapshot_service.dart';

ProjectSnapshotRepository createPlatformSnapshotRepository() =>
    WebProjectSnapshotRepository();

class WebProjectSnapshotRepository extends InMemoryProjectSnapshotRepository {
  String _key(String id) => 'exmind:snapshots:$id';

  @override
  Future<List<ProjectSnapshotRecord>> readRecords(String id) async {
    final prefs = await SharedPreferences.getInstance();
    final records = <ProjectSnapshotRecord>[];
    for (final value in prefs.getStringList(_key(id)) ?? <String>[]) {
      try {
        final record = ProjectSnapshotRecord.fromJson(
          jsonDecode(value) as Map<String, dynamic>,
        );
        if (record.meta.projectId == id) records.add(record);
      } catch (_) {
        // 跳过损坏的单条记录。
      }
    }
    return records
      ..sort((a, b) => b.meta.createdAt.compareTo(a.meta.createdAt));
  }

  @override
  Future<void> replaceRecords(
    String id,
    List<ProjectSnapshotRecord> records,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final ok = records.isEmpty
        ? await prefs.remove(_key(id))
        : await prefs.setStringList(
            _key(id),
            records.take(10).map(jsonEncode).toList(),
          );
    if (!ok) throw StateError('浏览器无法保存快照，请检查存储空间');
  }
}
