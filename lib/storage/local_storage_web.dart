import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/mind_map_project.dart';
import '../models/node_chat.dart';
import '../models/project_index.dart';
import '../models/saved_deliverable_report.dart';
import 'storage_repository.dart';

ProjectStorageRepository createPlatformStorageRepository() =>
    WebProjectStorageRepository();

/// 网页端本地存储实现：使用浏览器 LocalStorage（SharedPreferences）。
class WebProjectStorageRepository
    implements ProjectStorageRepository, ProjectExistenceStorage {
  static const String _indexKey = 'exmind:index';
  static const String _projectPrefix = 'exmind:project:';
  static const String _chatPrefix = 'exmind:chat:';
  static const String _reportPrefix = 'exmind:report:';

  Future<SharedPreferences> _prefs() => SharedPreferences.getInstance();

  Map<String, dynamic>? _decodeMap(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<ProjectIndex> loadIndex() async {
    final prefs = await _prefs();
    final json = _decodeMap(prefs.getString(_indexKey));
    if (json == null) return ProjectIndex();
    return ProjectIndex.fromJson(json);
  }

  @override
  Future<void> saveIndex(ProjectIndex index) async {
    final prefs = await _prefs();
    await prefs.setString(_indexKey, jsonEncode(index.toJson()));
  }

  @override
  Future<bool> projectExists(String projectId) async {
    final prefs = await _prefs();
    final trimmed = prefs.getString('$_projectPrefix$projectId')?.trim();
    return trimmed != null &&
        trimmed.length >= 2 &&
        trimmed.startsWith('{') &&
        trimmed.endsWith('}');
  }

  @override
  Future<MindMapProject?> loadProject(String projectId) async {
    final prefs = await _prefs();
    final json = _decodeMap(prefs.getString('$_projectPrefix$projectId'));
    if (json == null) return null;
    return MindMapProject.fromJson(json);
  }

  @override
  Future<void> saveProject(MindMapProject project) async {
    final prefs = await _prefs();
    await prefs.setString(
      '$_projectPrefix${project.id}',
      jsonEncode(project.toJson()),
    );
  }

  @override
  Future<void> deleteProject(String projectId) async {
    final prefs = await _prefs();
    await prefs.remove('$_projectPrefix$projectId');
  }

  @override
  Future<NodeChatHistory?> loadNodeChat(String nodeId) async {
    final prefs = await _prefs();
    final json = _decodeMap(prefs.getString('$_chatPrefix$nodeId'));
    if (json == null) return null;
    return NodeChatHistory.fromJson(json);
  }

  @override
  Future<void> saveNodeChat(NodeChatHistory history) async {
    final prefs = await _prefs();
    await prefs.setString(
      '$_chatPrefix${history.nodeId}',
      jsonEncode(history.toJson()),
    );
  }

  @override
  Future<void> deleteNodeChat(String chatKey) async {
    final prefs = await _prefs();
    await prefs.remove('$_chatPrefix$chatKey');
  }

  @override
  Future<void> deleteProjectChats(
    String projectId,
    Iterable<String> nodeIds,
  ) async {
    final prefs = await _prefs();
    final scopedPrefix = '$_chatPrefix${projectId}__';
    final keysToRemove = <String>{
      for (final key in prefs.getKeys())
        if (key.startsWith(scopedPrefix)) key,
      for (final id in nodeIds)
        if (id != 'root' && id.isNotEmpty) '$_chatPrefix$id',
    };
    for (final key in keysToRemove) {
      await prefs.remove(key);
    }
  }

  @override
  Future<List<SavedDeliverableReport>> loadReportHistory() async {
    final prefs = await _prefs();
    final reports = <SavedDeliverableReport>[];
    for (final key in prefs.getKeys()) {
      if (!key.startsWith(_reportPrefix)) continue;
      final json = _decodeMap(prefs.getString(key));
      if (json == null) continue;
      try {
        final parsed = SavedDeliverableReport.fromJson(json);
        if (parsed.id.trim().isNotEmpty) {
          reports.add(parsed);
        }
      } catch (_) {
        // 跳过损坏的历史报告条目
      }
    }
    reports.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return reports;
  }

  @override
  Future<void> saveReportHistory(SavedDeliverableReport report) async {
    final prefs = await _prefs();
    await prefs.setString(
      '$_reportPrefix${report.id}',
      jsonEncode(report.toJson()),
    );
  }

  @override
  Future<void> deleteReportHistory(String reportId) async {
    final prefs = await _prefs();
    await prefs.remove('$_reportPrefix$reportId');
  }

  @override
  Future<String> getStorageDescription() async {
    return '浏览器本地存储 (LocalStorage)';
  }
}
