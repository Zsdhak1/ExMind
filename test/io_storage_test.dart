import 'dart:io';

import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/storage/local_storage_io.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory tempDir;
  late IoProjectStorageRepository repo;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('exmind_io_test_');
    repo = IoProjectStorageRepository(rootDir: tempDir);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('真实磁盘保存与读取索引及项目文件', () async {
    final project = MindMapProject.createStarter(id: 'proj_disk');
    final index = ProjectIndex(
      lastActiveProjectId: project.id,
      projects: [
        ProjectSummary(
          id: project.id,
          name: project.name,
          updatedAt: project.updatedAt,
          nodeCount: project.nodes.length,
        ),
      ],
    );

    await repo.saveProject(project);
    await repo.saveIndex(index);

    final loadedIndex = await repo.loadIndex();
    final loadedProject = await repo.loadProject(project.id);

    expect(loadedIndex.lastActiveProjectId, project.id);
    expect(loadedIndex.projects.single.name, project.name);
    expect(loadedProject, isNotNull);
    expect(loadedProject!.nodes.length, project.nodes.length);
  });

  test('连续多次覆盖写盘不残留临时文件且保留最新内容', () async {
    final base = MindMapProject.createEmpty(id: 'proj_rapid', name: '初始名');
    for (var i = 1; i <= 5; i++) {
      await repo.saveProject(base.copyWith(name: '版本 $i'));
    }

    final loaded = await repo.loadProject('proj_rapid');
    expect(loaded?.name, '版本 5');

    final projectsDir = Directory('${tempDir.path}${Platform.pathSeparator}projects');
    final fileNames = projectsDir
        .listSync()
        .map((e) => e.path.split(Platform.pathSeparator).last)
        .toList();
    expect(fileNames, ['proj_rapid.json']);
  });

  test('JSON 文件损坏时安全兜底不抛异常，删除项目会移除文件', () async {
    await Directory('${tempDir.path}${Platform.pathSeparator}projects')
        .create(recursive: true);
    final badIndex = File('${tempDir.path}${Platform.pathSeparator}index.json');
    await badIndex.writeAsString('{broken json');

    final badProject = File(
      '${tempDir.path}${Platform.pathSeparator}projects${Platform.pathSeparator}bad.json',
    );
    await badProject.writeAsString('not json at all');

    expect((await repo.loadIndex()).projects, isEmpty);
    expect(await repo.loadProject('bad'), isNull);

    await repo.deleteProject('bad');
    expect(await badProject.exists(), false);
  });

  test('projectExists 轻量校验支持区分存在、缺失与空文件', () async {
    expect(await repo.projectExists('missing_proj'), isFalse);

    final project = MindMapProject.createEmpty(id: 'proj_exists', name: '存在校验');
    await repo.saveProject(project);
    expect(await repo.projectExists('proj_exists'), isTrue);

    final emptyFile = File(
      '${tempDir.path}${Platform.pathSeparator}projects${Platform.pathSeparator}empty_proj.json',
    );
    await emptyFile.writeAsString('');
    expect(await repo.projectExists('empty_proj'), isFalse);

    final brokenFile = File(
      '${tempDir.path}${Platform.pathSeparator}projects${Platform.pathSeparator}broken_proj.json',
    );
    await brokenFile.writeAsString('{broken');
    expect(await repo.projectExists('broken_proj'), isFalse);

    await brokenFile.writeAsString('  not-json}  ');
    expect(await repo.projectExists('broken_proj'), isFalse);

    await brokenFile.writeAsString('   \n\t  ');
    expect(await repo.projectExists('broken_proj'), isFalse);

    await repo.deleteProject('proj_exists');
    expect(await repo.projectExists('proj_exists'), isFalse);
  });
}
