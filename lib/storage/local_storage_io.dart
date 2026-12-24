import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../models/mind_map_project.dart';
import '../models/node_chat.dart';
import '../models/project_index.dart';
import 'storage_repository.dart';

ProjectStorageRepository createPlatformStorageRepository() =>
    IoProjectStorageRepository();

/// 桌面端本地文件存储：以易读的纯文本 JSON 分册存放在文档目录下 `ExMindData/`。
class IoProjectStorageRepository implements ProjectStorageRepository {
  IoProjectStorageRepository({this._rootDir});

  static const JsonEncoder _prettyJson = JsonEncoder.withIndent('  ');

  Directory? _rootDir;
  int _writeSeq = 0;

  Future<Directory> _ensureRootDir() async {
    if (_rootDir != null) {
      if (!await _rootDir!.exists()) {
        await _rootDir!.create(recursive: true);
      }
      return _rootDir!;
    }
    final docsDir = await getApplicationDocumentsDirectory();
    final sep = Platform.pathSeparator;
    final dir = Directory('${docsDir.path}${sep}ExMindData');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _rootDir = dir;
    return dir;
  }

  Future<Directory> _ensureSubDir(String name) async {
    final root = await _ensureRootDir();
    final dir = Directory('${root.path}${Platform.pathSeparator}$name');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  String _safeFileName(String rawId) {
    return rawId.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
  }

  Future<Map<String, dynamic>?> _readJsonFile(File file) async {
    if (!await file.exists()) return null;
    try {
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeJsonFile(File file, Map<String, dynamic> data) async {
    final content = _prettyJson.convert(data);
    final seq = ++_writeSeq;
    final stamp = '${DateTime.now().microsecondsSinceEpoch}.$seq';
    final tempFile = File('${file.path}.$stamp.tmp');
    await tempFile.writeAsString(content, flush: true);

    try {
      try {
        await tempFile.rename(file.path);
      } on FileSystemException {
        if (!await file.exists()) rethrow;
        final backupFile = File('${file.path}.$stamp.bak');
        await file.rename(backupFile.path);
        try {
          await tempFile.rename(file.path);
          await backupFile.delete();
        } catch (_) {
          if (await backupFile.exists() && !await file.exists()) {
            await backupFile.rename(file.path);
          }
          rethrow;
        }
      }
    } catch (_) {
      if (await tempFile.exists()) {
        try {
          await tempFile.delete();
        } catch (_) {}
      }
      rethrow;
    }
  }

  @override
  Future<ProjectIndex> loadIndex() async {
    final root = await _ensureRootDir();
    final file = File('${root.path}${Platform.pathSeparator}index.json');
    final json = await _readJsonFile(file);
    if (json == null) return ProjectIndex();
    return ProjectIndex.fromJson(json);
  }

  @override
  Future<void> saveIndex(ProjectIndex index) async {
    final root = await _ensureRootDir();
    final file = File('${root.path}${Platform.pathSeparator}index.json');
    await _writeJsonFile(file, index.toJson());
  }

  @override
  Future<MindMapProject?> loadProject(String projectId) async {
    final dir = await _ensureSubDir('projects');
    final file = File(
      '${dir.path}${Platform.pathSeparator}${_safeFileName(projectId)}.json',
    );
    final json = await _readJsonFile(file);
    if (json == null) return null;
    return MindMapProject.fromJson(json);
  }

  @override
  Future<void> saveProject(MindMapProject project) async {
    final dir = await _ensureSubDir('projects');
    final file = File(
      '${dir.path}${Platform.pathSeparator}${_safeFileName(project.id)}.json',
    );
    await _writeJsonFile(file, project.toJson());
  }

  @override
  Future<void> deleteProject(String projectId) async {
    final dir = await _ensureSubDir('projects');
    final file = File(
      '${dir.path}${Platform.pathSeparator}${_safeFileName(projectId)}.json',
    );
    if (await file.exists()) {
      await file.delete();
    }
  }

  @override
  Future<NodeChatHistory?> loadNodeChat(String nodeId) async {
    final dir = await _ensureSubDir('chats');
    final file = File(
      '${dir.path}${Platform.pathSeparator}${_safeFileName(nodeId)}.json',
    );
    final json = await _readJsonFile(file);
    if (json == null) return null;
    return NodeChatHistory.fromJson(json);
  }

  @override
  Future<void> saveNodeChat(NodeChatHistory history) async {
    final dir = await _ensureSubDir('chats');
    final file = File(
      '${dir.path}${Platform.pathSeparator}${_safeFileName(history.nodeId)}.json',
    );
    await _writeJsonFile(file, history.toJson());
  }

  @override
  Future<String> getStorageDescription() async {
    final root = await _ensureRootDir();
    return '本机文件夹：${root.path}';
  }
}
