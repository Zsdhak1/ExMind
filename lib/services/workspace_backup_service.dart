import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:uuid/uuid.dart';

import '../models/mind_map_project.dart';
import '../models/node_chat.dart';
import '../models/project_index.dart';
import '../state/mind_map_controller.dart';
import 'bounded_zip_reader.dart';
import 'file_path_security.dart';

enum WorkspaceRestoreMode { merge, overwriteMatching }

class WorkspaceBackupPreview {
  const WorkspaceBackupPreview({
    required this.exportedAt,
    required this.formatVersion,
    required this.projectCount,
    required this.chatCount,
    required this.includesChats,
    required this.projectNames,
  });

  final DateTime? exportedAt;
  final int formatVersion;
  final int projectCount;
  final int chatCount;
  final bool includesChats;
  final List<String> projectNames;
}

class WorkspaceRestoreResult {
  const WorkspaceRestoreResult({
    required this.importedProjects,
    required this.overwrittenProjects,
    required this.importedChats,
    required this.skippedEntries,
  });

  final int importedProjects;
  final int overwrittenProjects;
  final int importedChats;
  final int skippedEntries;
}

class _Backup {
  final projects = <String, MindMapProject>{};
  final chats = <String, NodeChatHistory>{};
  ProjectIndex index = ProjectIndex();
  Map<String, dynamic>? manifest;
  int skipped = 0;

  WorkspaceBackupPreview get preview => WorkspaceBackupPreview(
    exportedAt: DateTime.tryParse(manifest?['exportedAt'] as String? ?? '')
        ?.toUtc(),
    formatVersion: 1,
    projectCount: projects.length,
    chatCount: chats.length,
    includesChats: manifest?['includesChats'] as bool? ?? chats.isNotEmpty,
    projectNames: projects.values.map((p) => p.name).toList(),
  );
}

abstract final class WorkspaceBackupService {
  static String _safe(String id) =>
      id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');

  static Set<String> _nodes(MindMapProject p) => {
    for (final sheet in p.resolvedSheets) ...sheet.nodes.keys,
  };

  static Future<Uint8List> exportWorkspaceBackupBytes({
    required MindMapController controller,
    bool includeChats = true,
  }) async {
    final archive = Archive();
    final index = controller.projectIndex;
    final budget = ZipBudgetTracker();
    final paths = <String>{};
    void add(String path, Object value) {
      final bytes = utf8.encode(jsonEncode(value));
      if (!paths.add(path) ||
          paths.length > defaultMaxZipEntries ||
          bytes.length > defaultMaxZipEntryBytes) {
        throw FormatException('备份条目重名或超限 $path');
      }
      budget.consume(bytes.length);
      archive.addFile(ArchiveFile.bytes(path, bytes));
    }

    add('index.json', index);
    final seen = <String>{};
    var count = 0;
    for (final item in index.projects) {
      final project = await controller.loadProjectSnapshot(item.id);
      if (project == null || project.id != item.id) {
        throw StateError('无法读取项目「${item.name}」');
      }
      add('projects/${_safe(project.id)}.json', project);
      if (!includeChats) continue;
      for (final node in _nodes(project)) {
        final key = MindMapController.chatStorageKey(project.id, node);
        for (final candidate in [key, if (node != 'root') node]) {
          if (!seen.add(candidate)) continue;
          final history = await controller.storage.loadNodeChat(candidate);
          if (history == null || history.messages.isEmpty) continue;
          // 旧版无项目范围的键统一转为所属项目的键，避免导入时覆盖其他项目。
          add('chats/${_safe(key)}.json', {...history.toJson(), 'nodeId': key});
          count++;
          break;
        }
      }
    }
    add('manifest.json', {
      'formatVersion': 1,
      'app': 'ExMind',
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'projectCount': index.projects.length,
      'chatCount': count,
      'includesChats': includeChats,
    });
    final bytes = Uint8List.fromList(ZipEncoder().encode(archive));
    if (bytes.length > defaultMaxZipCompressedBytes) {
      throw const FormatException('整库备份超过压缩包大小上限');
    }
    return bytes;
  }

  static WorkspaceBackupPreview inspectBackupZip(Uint8List bytes) =>
      _decode(bytes).preview;

  /// 预览和恢复共用同一解析过程。所有路径、数据及预算在任何写入前校验。
  static _Backup _decode(Uint8List bytes) {
    try {
      final archive = decodeZipArchiveBounded(bytes);
      final budget = ZipBudgetTracker();
      final backup = _Backup();
      final paths = <String>{};
      final files = <String>{};
      for (final entry in archive.files) {
        final path = entry.name;
        if (path.contains('..') ||
            path.contains(':') ||
            path.contains('\\') ||
            path.startsWith('/') ||
            path.contains('\x00') ||
            entry.isSymbolicLink ||
            !paths.add(path)) {
          throw FormatException('备份路径无效 $path');
        }
        if (!entry.isFile) continue;
        if (path != 'manifest.json' &&
            path != 'index.json' &&
            !RegExp(r'^(projects|chats)/[^/]+\.json$').hasMatch(path)) {
          backup.skipped++;
          continue;
        }
        final data = readZipEntryBytesBounded(entry, budget: budget);
        final json = jsonDecode(utf8.decode(data)) as Map<String, dynamic>;
        if (path == 'manifest.json') {
          if (json['formatVersion'] != 1 || json['app'] != 'ExMind') {
            throw const FormatException('备份版本或来源无效');
          }
          backup.manifest = json;
        } else if (path == 'index.json') {
          backup.index = ProjectIndex.fromJson(json);
        } else if (path.startsWith('projects/')) {
          final sanitized =
              FilePathSecurity.sanitizeProjectJsonForUntrustedInput(json);
          final project = MindMapProject.fromJson(sanitized);
          if (json['id'] == null ||
              project.id.isEmpty ||
              project.rootNode == null ||
              !files.add(_safe(project.id).toLowerCase())) {
            throw FormatException('项目无效或重复 $path');
          }
          backup.projects[project.id] = project;
        } else {
          final history = NodeChatHistory.fromJson(json);
          if (history.messages.isEmpty ||
              backup.chats.containsKey(history.nodeId)) {
            backup.skipped++;
          } else {
            backup.chats[history.nodeId] = history;
          }
        }
      }
      final manifest = backup.manifest;
      if (manifest == null && backup.projects.isEmpty) {
        throw const FormatException('未找到整库备份');
      }
      if (manifest != null &&
          (manifest['projectCount'] != backup.projects.length ||
              manifest['chatCount'] != backup.chats.length)) {
        throw const FormatException('备份清单与内容不一致');
      }
      return backup;
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException('无法读取整库备份，文件可能损坏');
    }
  }

  static Future<WorkspaceRestoreResult> restoreWorkspaceBackup({
    required MindMapController controller,
    required Uint8List bytes,
    WorkspaceRestoreMode mode = WorkspaceRestoreMode.merge,
  }) async {
    final backup = _decode(bytes);
    await controller.prepareWorkspaceRestore();
    final storage = controller.storage;
    final current = controller.projectIndex;
    final summaries = {for (final item in current.projects) item.id: item};
    final source = {for (final item in backup.index.projects) item.id: item};
    final occupied = summaries.keys
        .map((id) => _safe(id).toLowerCase())
        .toSet();
    final reserved = backup.projects.keys
        .map((id) => _safe(id).toLowerCase())
        .toSet();
    final projects = <MindMapProject>[];
    final originals = <String, MindMapProject>{};
    final previousChats = <String, NodeChatHistory?>{};
    final chats = <NodeChatHistory>[];
    final chatFiles = <String>{};
    for (final project in backup.projects.values) {
      final old = project.id;
      final file = _safe(old).toLowerCase();
      var target = project;
      final existing = await controller.loadProjectSnapshot(old);
      if (occupied.contains(file) || existing != null) {
        if (mode == WorkspaceRestoreMode.overwriteMatching &&
            summaries.containsKey(old)) {
          if (existing == null || existing.id != old) {
            throw StateError('无法为「${project.name}」留底');
          }
          originals[old] = existing;
        } else {
          String id;
          do {
            id = 'proj_${const Uuid().v4().substring(0, 8)}';
          } while (occupied.contains(id) ||
              reserved.contains(id) ||
              await storage.loadProject(id) != null);
          target = project.copyWith(id: id, name: '${project.name}（备份恢复）');
        }
      }
      occupied.add(_safe(target.id).toLowerCase());
      projects.add(target);
      summaries[target.id] = ProjectSummary(
        id: target.id,
        name: target.name,
        updatedAt: target.updatedAt,
        nodeCount: target.nodes.length,
        isStarred: source[old]?.isStarred ?? false,
        trashedAt: source[old]?.trashedAt,
      );
      // 仅为包内项目实际存在的节点写入对话，绝不直接信任外部存储键。
      for (final node in _nodes(project)) {
        final history =
            backup.chats.remove(MindMapController.chatStorageKey(old, node)) ??
            (node == 'root' ? null : backup.chats.remove(node));
        if (history == null) continue;
        final key = MindMapController.chatStorageKey(target.id, node);
        if (!chatFiles.add(_safe(key).toLowerCase())) {
          throw const FormatException('备份对话键冲突');
        }
        final previous = await storage.loadNodeChat(key);
        if (previous != null &&
            (!originals.containsKey(old) || previous.nodeId != key)) {
          backup.skipped++;
          continue;
        }
        previousChats[key] = previous;
        chats.add(
          NodeChatHistory(
            nodeId: key,
            messages: history.messages,
            updatedAt: history.updatedAt,
          ),
        );
      }
    }
    for (final original in originals.values) {
      final meta = await controller.recordProjectSnapshot(
        original,
        reason: '恢复备份前兜底',
        skipIfSameHash: false,
      );
      if (meta == null) throw StateError('无法为「${original.name}」留底');
    }
    if (!identical(current, controller.projectIndex)) {
      throw StateError('项目已更改，请重新恢复');
    }
    final preferred = controller.activeProject?.id;
    // 存储接口没有跨文件事务，按写入顺序记录反向操作，索引最后发布。
    final rollback = <Future<void> Function()>[];
    final active = summaries.values.where((s) => s.isActive);
    final id =
        active.where((s) => s.id == preferred).firstOrNull?.id ??
        active.firstOrNull?.id;
    try {
      for (final project in projects) {
        final original = originals[project.id];
        await storage.saveProject(project);
        rollback.add(
          () => original == null
              ? storage.deleteProject(project.id)
              : storage.saveProject(original),
        );
      }
      for (final chat in chats) {
        final previous = previousChats[chat.nodeId];
        await storage.saveNodeChat(chat);
        rollback.add(
          () => previous == null
              ? storage.deleteNodeChat(chat.nodeId)
              : storage.saveNodeChat(previous),
        );
      }
      if (!identical(current, controller.projectIndex)) {
        throw StateError('恢复期间项目发生变更');
      }
      await storage.saveIndex(
        ProjectIndex(
          schemaVersion: current.schemaVersion,
          lastActiveProjectId: id,
          projects: summaries.values.toList(),
        ),
      );
    } catch (error) {
      var failures = 0;
      for (final undo in rollback.reversed) {
        try {
          await undo();
        } catch (_) {
          failures++;
        }
      }
      if (failures > 0) {
        throw StateError('恢复失败，另有 $failures 项未能回滚，请检查存储空间及兜底快照。$error');
      }
      rethrow;
    }
    await controller.reloadWorkspaceFromStorage(preferredProjectId: id);
    return WorkspaceRestoreResult(
      importedProjects: projects.length - originals.length,
      overwrittenProjects: originals.length,
      importedChats: chats.length,
      skippedEntries: backup.skipped + backup.chats.length,
    );
  }
}
