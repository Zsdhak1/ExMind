import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/sync_conflict_diff.dart';
import 'package:exmind/services/project_snapshot_service_io.dart';
import 'package:exmind/storage/local_storage_io.dart';
import 'package:flutter_test/flutter_test.dart';

MindMapProject _buildLargeProject(String id, int nodeCount) {
  final nodes = <String, MindNode>{};
  final rootChildren = <String>[];
  const branchCount = 10;
  final perBranch = (nodeCount - 1) ~/ branchCount;

  var idx = 0;
  for (var b = 0; b < branchCount; b++) {
    final branchId = 'b_$b';
    rootChildren.add(branchId);
    final branchChildren = <String>[];
    for (var i = 0; i < perBranch - 1 && idx < nodeCount - 1 - branchCount; i++) {
      final nodeId = 'n_${b}_$i';
      branchChildren.add(nodeId);
      nodes[nodeId] = MindNode(
        id: nodeId,
        parentId: branchId,
        title: '节点标题 $b-$i：思维导图性能压测与持久化隔离验证',
        note: '这是用于基准测试的详细备注文本，包含多段描述信息以模拟真实大型脑图项目的 JSON 负载 #$idx。',
        isTask: i % 3 == 0,
        isDone: i % 6 == 0,
        isDeliverable: i % 7 == 0,
        updatedAt: DateTime.utc(2026, 12, 30, 12, 0, i % 60),
      );
      idx++;
    }
    nodes[branchId] = MindNode(
      id: branchId,
      parentId: 'root',
      title: '主分支 $b',
      note: '主分支备注 $b',
      childrenIds: branchChildren,
      updatedAt: DateTime.utc(2026, 12, 30, 12, 0, b),
    );
  }
  nodes['root'] = MindNode(
    id: 'root',
    title: '大型测试项目 ($nodeCount 节点)',
    childrenIds: rootChildren,
    updatedAt: DateTime.utc(2026, 12, 30, 12, 0, 0),
  );
  return MindMapProject(
    id: id,
    name: '大型测试项目 $nodeCount',
    rootNodeId: 'root',
    updatedAt: DateTime.utc(2026, 12, 30, 12, 0, 0),
    nodes: nodes,
  );
}

Future<({double maxPauseMs, int ticks})> _measureSingleMainIsolatePause(
  Future<void> Function() action,
) async {
  var maxPauseUs = 0;
  var ticks = 0;
  final tickWatch = Stopwatch()..start();
  final timer = Timer.periodic(const Duration(milliseconds: 2), (_) {
    final elapsedUs = tickWatch.elapsedMicroseconds;
    if (elapsedUs > maxPauseUs) {
      maxPauseUs = elapsedUs;
    }
    ticks++;
    tickWatch.reset();
  });
  try {
    await action();
    await Future<void>.delayed(const Duration(milliseconds: 8));
  } finally {
    final tailUs = tickWatch.elapsedMicroseconds;
    if (tailUs > maxPauseUs) {
      maxPauseUs = tailUs;
    }
    timer.cancel();
  }
  return (maxPauseMs: maxPauseUs / 1000.0, ticks: ticks);
}

Future<({double medianMaxPauseMs, int minTicks})> _measureMainIsolatePause(
  Future<void> Function() action, {
  int runs = 3,
}) async {
  final pauses = <double>[];
  var minTicks = 1 << 30;
  for (var i = 0; i < runs; i++) {
    final sample = await _measureSingleMainIsolatePause(action);
    pauses.add(sample.maxPauseMs);
    if (sample.ticks < minTicks) {
      minTicks = sample.ticks;
    }
  }
  pauses.sort();
  return (medianMaxPauseMs: pauses[pauses.length ~/ 2], minTicks: minTicks);
}

void main() {
  group('Isolate.run 存储与快照编解码隔离测试', () {
    late Directory tempDir;
    late IoProjectStorageRepository storage;
    late IoProjectSnapshotRepository snapshots;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('exmind_isolate_test_');
      storage = IoProjectStorageRepository(rootDir: tempDir);
      snapshots = IoProjectSnapshotRepository(
        rootDir: Directory('${tempDir.path}${Platform.pathSeparator}snapshots'),
      );
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('computeProjectSemanticHashFromJson 与 computeProjectSemanticHash 完全一致且忽略 updatedAt', () {
      final project = MindMapProject.createStarter(id: 'hash_parity');
      final sameContentLater = project.copyWith(
        updatedAt: project.updatedAt.add(const Duration(hours: 2)),
      );
      final modified = project.copyWith(name: '已修改名称');

      final directHash = computeProjectSemanticHash(project);
      final fromJsonHash = computeProjectSemanticHashFromJson(project.toJson());
      final laterFromJsonHash = computeProjectSemanticHashFromJson(
        sameContentLater.toJson(),
      );
      final modifiedFromJsonHash = computeProjectSemanticHashFromJson(
        modified.toJson(),
      );

      expect(fromJsonHash, equals(directHash));
      expect(laterFromJsonHash, equals(directHash));
      expect(modifiedFromJsonHash, isNot(equals(directHash)));
    });

    test('IoProjectStorageRepository 保持 2 空格缩进格式并支持大图读写与索引重建', () async {
      final project = _buildLargeProject('proj_pretty_500', 500);
      await storage.saveProject(project);

      final file = File(
        '${tempDir.path}${Platform.pathSeparator}projects${Platform.pathSeparator}proj_pretty_500.json',
      );
      expect(await file.exists(), isTrue);
      final raw = await file.readAsString();
      expect(raw, contains('\n  "id": "proj_pretty_500"'));

      final loaded = await storage.loadProject(project.id);
      expect(loaded, isNotNull);
      expect(loaded!.id, project.id);
      expect(loaded.nodes.length, project.nodes.length);

      final rebuilt = await storage.loadIndex();
      expect(rebuilt.projects, hasLength(1));
      expect(rebuilt.projects.single.id, project.id);
      expect(rebuilt.projects.single.nodeCount, project.nodes.length);
    });

    test('IoProjectSnapshotRepository 保持双行快照格式、语义去重并可无损读取', () async {
      final project = _buildLargeProject('proj_snap_format', 200);
      final meta = await snapshots.saveSnapshot(project, reason: '自动快照');
      expect(meta, isNotNull);
      expect(meta!.contentHash, computeProjectSemanticHash(project));

      final duplicate = await snapshots.saveSnapshot(project, reason: '自动快照');
      expect(duplicate, isNull);

      final snapFile = File(
        '${tempDir.path}${Platform.pathSeparator}snapshots'
        '${Platform.pathSeparator}${project.id}'
        '${Platform.pathSeparator}${meta.id}.json',
      );
      expect(await snapFile.exists(), isTrue);
      final lines = const LineSplitter().convert(await snapFile.readAsString());
      expect(lines, hasLength(2));
      expect(lines.first, startsWith('{"meta":'));
      expect(lines.first, endsWith(','));
      expect(lines.last, startsWith('"projectJson":'));
      expect(lines.last, endsWith('}'));

      final listed = await snapshots.listSnapshots(project.id);
      expect(listed, hasLength(1));
      expect(listed.single.id, meta.id);

      final loaded = await snapshots.loadSnapshot(project.id, meta.id);
      expect(loaded, isNotNull);
      expect(loaded!.meta.id, meta.id);
      expect(loaded.toProject()!.nodes.length, project.nodes.length);
    });

    test('大图 saveProject、loadProject 与 saveSnapshot 不阻塞主 Isolate 事件循环（< 16.67 ms）', () async {
      const frameBudgetMs = 16.67;

      // 预热 Isolate 与编解码 JIT，避免冷启动干扰事件循环停顿测量。
      final warmup = _buildLargeProject('warmup_50', 50);
      await storage.saveProject(warmup);
      await storage.loadProject(warmup.id);
      await snapshots.saveSnapshot(warmup, reason: 'warmup');

      for (final nodeCount in const <int>[500, 1500]) {
        final project = _buildLargeProject('perf_$nodeCount', nodeCount);

        final saveResult = await _measureMainIsolatePause(
          () => storage.saveProject(project),
        );
        expect(saveResult.minTicks, greaterThan(0));
        expect(
          saveResult.medianMaxPauseMs,
          lessThan(frameBudgetMs),
          reason:
              'saveProject ($nodeCount nodes) median max pause was ${saveResult.medianMaxPauseMs.toStringAsFixed(2)} ms',
        );

        final loadResult = await _measureMainIsolatePause(
          () => storage.loadProject(project.id),
        );
        expect(loadResult.minTicks, greaterThan(0));
        expect(
          loadResult.medianMaxPauseMs,
          lessThan(frameBudgetMs),
          reason:
              'loadProject ($nodeCount nodes) median max pause was ${loadResult.medianMaxPauseMs.toStringAsFixed(2)} ms',
        );

        final snapshotResult = await _measureMainIsolatePause(
          () => snapshots.saveSnapshot(
            project,
            reason: '自动快照',
            skipIfSameHash: false,
          ),
        );
        expect(snapshotResult.minTicks, greaterThan(0));
        expect(
          snapshotResult.medianMaxPauseMs,
          lessThan(frameBudgetMs),
          reason:
              'saveSnapshot ($nodeCount nodes) median max pause was ${snapshotResult.medianMaxPauseMs.toStringAsFixed(2)} ms',
        );
      }
    });
  });
}
