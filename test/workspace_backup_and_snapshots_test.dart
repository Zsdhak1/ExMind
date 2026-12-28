import 'dart:typed_data';
import 'dart:io';

import 'package:aether_ui/aether_ui.dart';
import 'package:archive/archive.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/services/project_snapshot_service_io.dart';
import 'package:exmind/services/workspace_backup_service.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/project_history_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'models_and_controller_test.dart' show InMemoryStorageRepository;

void main() {
  late MindMapController controller;
  late InMemoryStorageRepository storage;
  late String id;

  setUp(() async {
    storage = InMemoryStorageRepository();
    controller = MindMapController(storage: storage, persistAppearance: false);
    await controller.initialize();
    id = controller.activeProject!.id;
  });

  tearDown(() => controller.dispose());

  Future<void> chat(String key) => storage.saveNodeChat(
    NodeChatHistory(
      nodeId: key,
      messages: [
        ChatMessage(
          id: 'msg',
          role: 'user',
          content: '测试消息',
          createdAt: DateTime.now(),
        ),
      ],
    ),
  );

  test('导出与预览包含回收站项目及可选对话', () async {
    await chat('${id}__root');
    await controller.createProject('第二个项目');
    await controller.moveProjectToTrash(id);
    final bytes = await WorkspaceBackupService.exportWorkspaceBackupBytes(
      controller: controller,
    );
    final preview = WorkspaceBackupService.inspectBackupZip(bytes);
    expect(preview.exportedAt!.isUtc, isTrue);
    expect(preview.formatVersion, 1);
    expect(preview.projectNames, contains('第二个项目'));
    expect(preview.projectCount, 2);
    expect(preview.chatCount, 1);
    expect(preview.includesChats, isTrue);
    final without = WorkspaceBackupService.inspectBackupZip(
      await WorkspaceBackupService.exportWorkspaceBackupBytes(
        controller: controller,
        includeChats: false,
      ),
    );
    expect(without.chatCount, 0);
    expect(without.includesChats, isFalse);
    await WorkspaceBackupService.restoreWorkspaceBackup(
      controller: controller,
      bytes: bytes,
    );
    expect(controller.trashedProjects, hasLength(2));
  });

  test('合并保留原项目并重映射新旧对话键', () async {
    await chat('${id}__root');
    final child = controller.activeProject!.rootNode!.childrenIds.first;
    await chat(child);
    controller.renameNode('root', '备份内容');
    final bytes = await WorkspaceBackupService.exportWorkspaceBackupBytes(
      controller: controller,
    );
    controller.renameNode('root', '保留本地');
    final result = await WorkspaceBackupService.restoreWorkspaceBackup(
      controller: controller,
      bytes: bytes,
    );
    expect(result.importedProjects, 1);
    expect(result.overwrittenProjects, 0);
    expect(result.importedChats, 2);
    expect(controller.activeProject!.rootNode!.title, '保留本地');
    final copy = controller.projects.singleWhere((p) => p.id != id);
    expect(copy.name, endsWith('（备份恢复）'));
    expect((await storage.loadProject(copy.id))!.rootNode!.title, '备份内容');
    for (final node in ['root', child]) {
      final history = await storage.loadNodeChat('${copy.id}__$node');
      expect(history!.messages.single.content, '测试消息');
    }
  });

  test('合并中途写入失败时回滚新项目', () async {
    await controller.createProject('第二个项目');
    final bytes = await WorkspaceBackupService.exportWorkspaceBackupBytes(
      controller: controller,
    );
    final original = await storage.loadIndex();
    final written = <String>[];
    storage.onBeforeSaveProject = (project) async {
      if (written.isNotEmpty) throw StateError('写入失败');
      written.add(project.id);
    };
    await expectLater(
      WorkspaceBackupService.restoreWorkspaceBackup(
        controller: controller,
        bytes: bytes,
      ),
      throwsStateError,
    );
    expect(await storage.loadProject(written.single), isNull);
    expect(await storage.loadIndex(), same(original));
  });

  test('覆盖先保存原版本', () async {
    final original = controller.activeProject!.rootNode!.title;
    final bytes = await WorkspaceBackupService.exportWorkspaceBackupBytes(
      controller: controller,
    );
    controller.renameNode('root', '覆盖之前');
    final result = await WorkspaceBackupService.restoreWorkspaceBackup(
      controller: controller,
      bytes: bytes,
      mode: WorkspaceRestoreMode.overwriteMatching,
    );
    expect(result.overwrittenProjects, 1);
    expect(controller.activeProject!.rootNode!.title, original);
    final meta = (await controller.listProjectSnapshots(id)).first;
    expect(meta.reason, '恢复备份前兜底');
    expect(
      (await controller.loadProjectSnapshotRecord(
        id,
        meta.id,
      ))!.toProject()!.rootNode!.title,
      '覆盖之前',
    );
  });

  test('预览和恢复均拒绝危险路径且不落盘', () async {
    final valid = await WorkspaceBackupService.exportWorkspaceBackupBytes(
      controller: controller,
    );
    for (final path in [
      '../evil.json',
      'C:/evil.json',
      '/evil.json',
      r'..\evil.json',
    ]) {
      final archive = ZipDecoder().decodeBytes(valid)
        ..addFile(ArchiveFile.string(path, '{}'));
      final bytes = Uint8List.fromList(ZipEncoder().encode(archive));
      expect(
        () => WorkspaceBackupService.inspectBackupZip(bytes),
        throwsFormatException,
      );
      await expectLater(
        WorkspaceBackupService.restoreWorkspaceBackup(
          controller: controller,
          bytes: bytes,
        ),
        throwsFormatException,
      );
      expect(controller.projects, hasLength(1));
    }
  });

  test('磁盘快照去重、淘汰、重新加载及清理', () async {
    final dir = await Directory.systemTemp.createTemp('exmind-history-');
    addTearDown(() => dir.delete(recursive: true));
    final repo = IoProjectSnapshotRepository(rootDir: dir);
    final project = controller.activeProject!;
    final first = await repo.saveSnapshot(project, reason: '自动快照');
    expect(await repo.saveSnapshot(project, reason: '自动快照'), isNull);
    for (var i = 0; i < 15; i++) {
      await repo.saveSnapshot(project, reason: '手动快照', skipIfSameHash: false);
    }
    final reopened = IoProjectSnapshotRepository(rootDir: dir);
    final list = await reopened.listSnapshots(id);
    expect(list, hasLength(15));
    expect(list.first.createdAt.isAfter(list.last.createdAt), isTrue);
    expect(await reopened.loadSnapshot(id, first!.id), isNull);
    expect(
      (await reopened.loadSnapshot(id, list.first.id))!.toProject()!.id,
      id,
    );
    await repo.deleteSnapshot(id, list.first.id);
    expect(await repo.listSnapshots(id), hasLength(14));
    await repo.deleteProjectSnapshots(id);
    expect(await repo.listSnapshots(id), isEmpty);
  });

  test('回溯还原节点并强制保留恢复前版本', () async {
    final meta = await controller.createProjectSnapshot();
    final before = controller.activeProject!;
    controller.addChildNode('root', startEdit: false);
    expect(await controller.restoreProjectSnapshot(meta!.id), isTrue);
    expect((await storage.loadProject(id))!.nodes.keys, before.nodes.keys);
    final fallback = (await controller.listProjectSnapshots(id))
        .singleWhere((m) => m.reason == '恢复前兜底');
    expect(fallback.nodeCount, before.nodes.length + 1);
  });

  testWidgets('历史时间线显示差异，可手动保存且布局无溢出', (tester) async {
    final localStorage = InMemoryStorageRepository();
    final localController = MindMapController(
      storage: localStorage,
      persistAppearance: false,
      enableLocalBridge: false,
    );
    await localController.initialize();
    addTearDown(localController.dispose);
    final localId = localController.activeProject!.id;

    await localController.createProjectSnapshot();
    localController.renameNode('root', '新标题');
    await localController.flushSave();
    final theme = AppTheme.aetherData(brightness: Brightness.light);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.enhanceMaterialTheme(theme.toThemeData()),
        builder: (context, child) => AetherTheme(
          data: theme,
          child: AetherOverlayHost(child: child!),
        ),
        home: Scaffold(
          body: Builder(
            builder: (ctx) => AetherButton(
              label: '打开',
              onPressed: () =>
                  showProjectHistoryDialog(ctx, controller: localController),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('project_history_dialog')),
      findsOneWidget,
    );
    expect(find.text('修改 1'), findsOneWidget);
    expect(find.text('与当前一致'), findsWidgets);
    final count = (await localController.listProjectSnapshots(localId)).length;
    await tester.tap(find.byKey(const ValueKey('create_snapshot_btn')));
    await tester.pumpAndSettle();
    expect(
      await localController.listProjectSnapshots(localId),
      hasLength(count + 1),
    );
    await tester.binding.setSurfaceSize(const Size(360, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
