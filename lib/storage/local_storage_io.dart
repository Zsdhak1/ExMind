import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:path_provider/path_provider.dart';

import '../models/mind_map_project.dart';
import '../models/node_chat.dart';
import '../models/project_index.dart';
import 'storage_repository.dart';

const JsonEncoder _prettyJsonEncoder = JsonEncoder.withIndent('  ');

Future<void> _encodeAndWriteProjectTempFile(
  MindMapProject project,
  String tempPath,
) async {
  final content = _prettyJsonEncoder.convert(project.toJson());
  await File(tempPath).writeAsString(content, flush: true);
}

Future<void> _encodeAndWriteJsonMapTempFile(
  Map<String, dynamic> data,
  String tempPath,
) async {
  final content = _prettyJsonEncoder.convert(data);
  await File(tempPath).writeAsString(content, flush: true);
}

Future<Map<String, dynamic>?> _readAndDecodeJsonMapFile(String path) async {
  try {
    final raw = await File(path).readAsString();
    if (raw.trim().isEmpty) return null;
    final decoded = jsonDecode(raw);
    return decoded is Map<String, dynamic> ? decoded : null;
  } catch (_) {
    return null;
  }
}

Future<MindMapProject?> _readAndDecodeProjectFile(String path) async {
  try {
    final raw = await File(path).readAsString();
    if (raw.trim().isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) return null;
    return MindMapProject.fromJson(decoded);
  } catch (_) {
    return null;
  }
}

Future<List<ProjectSummary>> _readProjectSummariesFromPaths(
  List<String> paths,
) async {
  final summaries = <ProjectSummary>[];
  for (final path in paths) {
    final decoded = await _readAndDecodeJsonMapFile(path);
    if (decoded == null) continue;
    if (decoded['id'] is! String ||
        (decoded['id'] as String).trim().isEmpty ||
        decoded['nodes'] is! Map) {
      continue;
    }
    try {
      final project = MindMapProject.fromJson(decoded);
      summaries.add(
        ProjectSummary(
          id: project.id,
          name: project.name,
          updatedAt: project.updatedAt,
          nodeCount: project.nodes.length,
        ),
      );
    } catch (_) {
      // 跳过结构损坏的项目文件
    }
  }
  return summaries;
}

ProjectStorageRepository createPlatformStorageRepository() =>
    IoProjectStorageRepository();

/// 桌面端本地文件存储：以易读的纯文本 JSON 分册存放在文档目录下 `ExMindData/`。
class IoProjectStorageRepository
    implements ProjectStorageRepository, ProjectExistenceStorage {
  IoProjectStorageRepository({this._rootDir});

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

  String _fileName(String path) {
    final normalized = path.replaceAll('\\', '/');
    final idx = normalized.lastIndexOf('/');
    return idx < 0 ? normalized : normalized.substring(idx + 1);
  }

  Future<Map<String, dynamic>?> _tryDecodeJsonFile(File file) {
    final path = file.path;
    return Isolate.run(() => _readAndDecodeJsonMapFile(path));
  }

  Future<MindMapProject?> _tryDecodeProjectFile(File file) {
    final path = file.path;
    return Isolate.run(() => _readAndDecodeProjectFile(path));
  }

  Future<T?> _recoverFromBackup<T>(
    File targetFile,
    Future<T?> Function(File file) decodeFile,
  ) async {
    final parent = targetFile.parent;
    if (!await parent.exists()) return null;

    final targetName = _fileName(targetFile.path);
    final prefix = '$targetName.';
    final candidates = <({File file, String name, int? stamp, DateTime modified})>[];

    await for (final entity in parent.list()) {
      if (entity is! File) continue;
      final name = _fileName(entity.path);
      if (!name.startsWith(prefix) || !name.endsWith('.bak')) continue;
      final middle = name.substring(prefix.length, name.length - 4);
      final stampPart = middle.split('.').first;
      final parsedStamp = int.tryParse(stampPart);
      try {
        final stat = await entity.stat();
        candidates.add((
          file: entity,
          name: name,
          stamp: parsedStamp,
          modified: stat.modified,
        ));
      } catch (_) {}
    }

    if (candidates.isEmpty) return null;

    candidates.sort((a, b) {
      if (a.stamp != null && b.stamp != null) {
        final byStamp = b.stamp!.compareTo(a.stamp!);
        if (byStamp != 0) return byStamp;
      }
      final byMod = b.modified.compareTo(a.modified);
      if (byMod != 0) return byMod;
      return b.name.compareTo(a.name);
    });

    for (final candidate in candidates) {
      final decoded = await decodeFile(candidate.file);
      if (decoded == null) continue;
      try {
        await candidate.file.rename(targetFile.path);
      } catch (_) {
        try {
          await candidate.file.copy(targetFile.path);
        } catch (_) {}
      }
      return decoded;
    }
    return null;
  }

  Future<Map<String, dynamic>?> _readJsonFile(File file) async {
    if (!await file.exists()) {
      return _recoverFromBackup<Map<String, dynamic>>(file, _tryDecodeJsonFile);
    }
    return _tryDecodeJsonFile(file);
  }

  Future<void> _writeAtomically(
    File file,
    Future<void> Function(String tempPath) writeTemp,
  ) async {
    final seq = ++_writeSeq;
    final stamp = '${DateTime.now().microsecondsSinceEpoch}.$seq';
    final tempFile = File('${file.path}.$stamp.tmp');

    try {
      await writeTemp(tempFile.path);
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

  Future<void> _writeJsonFile(File file, Map<String, dynamic> data) =>
      _writeAtomically(
        file,
        (tempPath) => Isolate.run(
          () => _encodeAndWriteJsonMapTempFile(data, tempPath),
        ),
      );

  Future<void> _quarantineCorruptFile(File file) async {
    if (!await file.exists()) return;
    final corruptPath =
        '${file.path}.corrupt.${DateTime.now().microsecondsSinceEpoch}';
    try {
      await file.rename(corruptPath);
    } catch (_) {
      try {
        await file.copy(corruptPath);
        await file.delete();
      } catch (_) {}
    }
  }

  Future<ProjectIndex> _rebuildIndexFromProjects() async {
    final root = await _ensureRootDir();
    final projectsDir = Directory('${root.path}${Platform.pathSeparator}projects');
    if (!await projectsDir.exists()) return ProjectIndex();

    final projectPaths = <String>[];
    await for (final entity in projectsDir.list()) {
      if (entity is! File) continue;
      final name = _fileName(entity.path);
      if (!name.endsWith('.json')) continue;
      projectPaths.add(entity.path);
    }

    if (projectPaths.isEmpty) return ProjectIndex();

    final summaries = await Isolate.run(
      () => _readProjectSummariesFromPaths(projectPaths),
    );

    if (summaries.isEmpty) return ProjectIndex();

    summaries.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final rebuilt = ProjectIndex(
      lastActiveProjectId: summaries.first.id,
      projects: summaries,
    );
    try {
      await saveIndex(rebuilt);
    } catch (_) {}
    return rebuilt;
  }

  @override
  Future<ProjectIndex> loadIndex() async {
    final root = await _ensureRootDir();
    final file = File('${root.path}${Platform.pathSeparator}index.json');
    final existedBefore = await file.exists();
    final json = await _readJsonFile(file);
    if (json != null) {
      try {
        return ProjectIndex.fromJson(json);
      } catch (_) {
        // 结构异常按损坏文件处理并自动重建
      }
    }
    if (existedBefore && await file.exists()) {
      await _quarantineCorruptFile(file);
    }
    return _rebuildIndexFromProjects();
  }

  @override
  Future<void> saveIndex(ProjectIndex index) async {
    final root = await _ensureRootDir();
    final file = File('${root.path}${Platform.pathSeparator}index.json');
    await _writeJsonFile(file, index.toJson());
  }

  @override
  Future<bool> projectExists(String projectId) async {
    final dir = await _ensureSubDir('projects');
    final file = File(
      '${dir.path}${Platform.pathSeparator}${_safeFileName(projectId)}.json',
    );
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file || stat.size < 2) {
      return false;
    }
    RandomAccessFile? raf;
    try {
      raf = await file.open(mode: FileMode.read);
      final headLen = stat.size < 64 ? stat.size : 64;
      final head = await raf.read(headLen);
      int? firstNonWs;
      for (final b in head) {
        if (b != 0x20 && b != 0x09 && b != 0x0A && b != 0x0D) {
          firstNonWs = b;
          break;
        }
      }
      if (firstNonWs != 0x7B) return false;

      final tailLen = stat.size < 64 ? stat.size : 64;
      await raf.setPosition(stat.size - tailLen);
      final tail = await raf.read(tailLen);
      int? lastNonWs;
      for (var i = tail.length - 1; i >= 0; i--) {
        final b = tail[i];
        if (b != 0x20 && b != 0x09 && b != 0x0A && b != 0x0D) {
          lastNonWs = b;
          break;
        }
      }
      return lastNonWs == 0x7D;
    } catch (_) {
      return false;
    } finally {
      await raf?.close();
    }
  }

  @override
  Future<MindMapProject?> loadProject(String projectId) async {
    final dir = await _ensureSubDir('projects');
    final file = File(
      '${dir.path}${Platform.pathSeparator}${_safeFileName(projectId)}.json',
    );
    if (!await file.exists()) {
      return _recoverFromBackup<MindMapProject>(file, _tryDecodeProjectFile);
    }
    return _tryDecodeProjectFile(file);
  }

  @override
  Future<void> saveProject(MindMapProject project) async {
    final dir = await _ensureSubDir('projects');
    final file = File(
      '${dir.path}${Platform.pathSeparator}${_safeFileName(project.id)}.json',
    );
    await _writeAtomically(
      file,
      (tempPath) => Isolate.run(
        () => _encodeAndWriteProjectTempFile(project, tempPath),
      ),
    );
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
    try {
      return NodeChatHistory.fromJson(json);
    } catch (_) {
      return null;
    }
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
  Future<void> deleteNodeChat(String chatKey) async {
    final dir = await _ensureSubDir('chats');
    final file = File(
      '${dir.path}${Platform.pathSeparator}${_safeFileName(chatKey)}.json',
    );
    if (await file.exists()) {
      await file.delete();
    }
  }

  @override
  Future<void> deleteProjectChats(
    String projectId,
    Iterable<String> nodeIds,
  ) async {
    final dir = await _ensureSubDir('chats');
    final scopedPrefix = '${_safeFileName(projectId)}__';
    final legacyNames = <String>{
      for (final id in nodeIds)
        if (id != 'root' && id.isNotEmpty) '${_safeFileName(id)}.json',
    };
    await for (final entity in dir.list()) {
      if (entity is! File) continue;
      final name = _fileName(entity.path);
      if (name.startsWith(scopedPrefix) || legacyNames.contains(name)) {
        try {
          await entity.delete();
        } catch (_) {}
      }
    }
  }

  @override
  Future<String> getStorageDescription() async {
    final root = await _ensureRootDir();
    return '本机文件夹：${root.path}';
  }
}
