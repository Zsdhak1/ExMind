import 'dart:async';
import 'dart:convert';

import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/models/github_sync_config.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/project_index.dart';

import 'package:exmind/services/github_sync_service.dart';
import 'package:exmind/services/global_search_service.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/global_search_dialog.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'models_and_controller_test.dart' show InMemoryStorageRepository;

class _CountingStorageRepository extends InMemoryStorageRepository {
  _CountingStorageRepository({
    this.loadDelay = Duration.zero,
    this.simulateJsonDecode = false,
  });

  final Duration loadDelay;
  final bool simulateJsonDecode;
  int loadCount = 0;
  int inFlightLoads = 0;
  int peakInFlightLoads = 0;
  final List<String> loadedProjectIds = <String>[];
  final Set<String> missingProjectIds = <String>{};
  Future<void> Function(String projectId)? onLoadProject;

  void resetMetrics() {
    loadCount = 0;
    inFlightLoads = 0;
    peakInFlightLoads = 0;
    loadedProjectIds.clear();
  }

  @override
  Future<MindMapProject?> loadProject(String projectId) async {
    loadCount++;
    loadedProjectIds.add(projectId);
    inFlightLoads++;
    if (inFlightLoads > peakInFlightLoads) {
      peakInFlightLoads = inFlightLoads;
    }
    try {
      final hook = onLoadProject;
      if (hook != null) {
        await hook(projectId);
      }
      if (loadDelay > Duration.zero) {
        await Future<void>.delayed(loadDelay);
      }
      if (missingProjectIds.contains(projectId)) {
        return null;
      }
      final project = await super.loadProject(projectId);
      if (project == null) return null;
      if (!simulateJsonDecode) return project;
      return MindMapProject.fromJson(
        jsonDecode(jsonEncode(project.toJson())) as Map<String, dynamic>,
      );
    } finally {
      inFlightLoads--;
    }
  }
}

Future<MindMapController> _createWorkspaceWithNonActiveProjects(
  _CountingStorageRepository storage, {
  required int nonActiveCount,
}) async {
  final now = DateTime.utc(2026, 12, 28, 12, 0);
  final summaries = <ProjectSummary>[];
  for (var i = 0; i <= nonActiveCount; i++) {
    final id = 'proj_${i.toString().padLeft(2, '0')}';
    final ts = now.add(Duration(seconds: i));
    var project = MindMapProject.createEmpty(id: id, name: 'Project $i');
    final nodes = Map<String, MindNode>.from(project.nodes);
    final root = nodes[project.rootNodeId]!;
    final childIds = <String>[];
    for (var n = 0; n < 20; n++) {
      final nid = 'n_${i}_$n';
      childIds.add(nid);
      nodes[nid] = MindNode(
        id: nid,
        parentId: root.id,
        title: 'Topic $n in Project $i ${n == 5 ? "Orbit" : ""}',
        note: 'Detailed note $n for workspace item $i',
        createdAt: ts,
        updatedAt: ts,
      );
    }
    nodes[root.id] = root.copyWith(childrenIds: childIds, updatedAt: ts);
    project = project.copyWith(
      nodes: nodes,
      updatedAt: ts,
      sheets: [project.resolvedSheets.first.copyWith(nodes: nodes)],
    );
    await storage.saveProject(project);
    summaries.add(
      ProjectSummary(
        id: id,
        name: 'Project $i',
        updatedAt: ts,
        nodeCount: nodes.length,
      ),
    );
  }
  await storage.saveIndex(
    ProjectIndex(lastActiveProjectId: 'proj_00', projects: summaries),
  );
  final controller = MindMapController(
    storage: storage,
    persistAppearance: false,
  );
  await controller.initialize();
  return controller;
}

void main() {
  test('跨项目和画布搜索，区分字段、回收站与未保存编辑', () async {
    final storage = InMemoryStorageRepository();
    final controller = MindMapController(
      storage: storage,
      persistAppearance: false,
    );
    await controller.initialize();
    addTearDown(controller.dispose);

    Future<List<GlobalSearchHit>> search(
      String query, [
      GlobalSearchFilter filter = GlobalSearchFilter.all,
      int limit = 120,
    ]) => GlobalSearchService.searchAllProjects(
      controller: controller,
      query: query,
      filter: filter,
      maxResults: limit,
    );

    final first = controller.activeProject!;
    controller.renameNode(first.rootNodeId, 'Orbit 标题');
    final sheet = controller.addSheet(title: '详情');
    final id = controller.activeProject!.rootNodeId;
    controller.updateNodePayload(
      id,
      NodePayload(
        codeContent: 'codeMarker',
        linkUrl: 'https://linkMarker.example',
        linkDescription: 'descriptionMarker',
        fileRef: const AttachmentRef(id: 'doc', name: 'refMarker.pdf'),
        checklistItems: const [
          NodeChecklistItem(id: 'one', text: 'listMarker'),
        ],
      ),
      note: '前文很长' * 12 + '   说明\n  oRBit   结束',
    );
    controller.addNodeAttachment(
      id,
      name: 'photoMarker.jpg',
      localPath: '/pathMarker/a.jpg',
      webFallbackUrl: 'https://urlMarker.example',
    );
    controller.setNodeCustomProp(id, 'keyMarker', 'valueMarker');
    await controller.flushSave();
    await controller.createProject('待删除');
    final trash = controller.activeProject!;
    controller.renameNode(trash.rootNodeId, 'Orbit 已删除');
    await controller.createProject('当前');
    await controller.moveProjectToTrash(trash.id);
    final active = controller.activeProject!;
    controller.toggleTask(active.rootNodeId);
    controller.updateNodePayload(
      active.rootNodeId,
      NodePayload(),
      title: 'Orbit 未保存',
      note: 'Orbit 待办详情',
    );
    expect(
      (await storage.loadProject(active.id))!.nodes[active.rootNodeId]!.title,
      isNot(contains('未保存')),
    );

    final hits = await search('orbit');
    expect(hits.map((h) => h.fieldLabel), ['标题', '标题', '备注']);
    expect(hits.first.isActiveProject, isTrue);
    expect(hits.first.nodeTitle, 'Orbit 未保存');
    expect(hits.last.projectId, first.id);
    expect(hits.last.sheetId, sheet);
    expect(hits.last.snippet, contains('说明 oRBit 结束'));
    for (final hit in hits) {
      expect(
        hit.snippet.substring(hit.matchStart, hit.matchEnd).toLowerCase(),
        'orbit',
      );
    }
    expect(await search('  '), isEmpty);
    expect(await search('orbit', GlobalSearchFilter.all, 1), hasLength(1));
    expect(await search('orbit', GlobalSearchFilter.titles), hasLength(2));
    expect(await search('orbit', GlobalSearchFilter.notes), hasLength(2));
    expect(
      (await search('orbit', GlobalSearchFilter.tasks)).single.isTask,
      isTrue,
    );
    expect(
      (await search('待办详情', GlobalSearchFilter.tasks)).single.fieldLabel,
      '备注',
    );
    expect(await search('orbit', GlobalSearchFilter.files), isEmpty);
    expect(await search('listMarker', GlobalSearchFilter.notes), isEmpty);
    expect(
      (await search('listMarker', GlobalSearchFilter.tasks)).single.fieldLabel,
      '清单',
    );
    for (final entry in {
      'codeMarker': '代码',
      'linkMarker': '链接',
      'descriptionMarker': '链接',
      'keyMarker': '属性',
      'valueMarker': '属性',
      'refMarker': '文件',
      'photoMarker': '文件',
      'pathMarker': '文件',
      'urlMarker': '文件',
    }.entries) {
      final filter = entry.value == '文件'
          ? GlobalSearchFilter.files
          : GlobalSearchFilter.notes;
      expect((await search(entry.key, filter)).single.fieldLabel, entry.value);
      expect((await search(entry.key)).single.nodeId, id);
    }
  });

  testWidgets('窄屏对话框防抖、筛选和方向键确认', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = MindMapController(
      storage: InMemoryStorageRepository(),
      persistAppearance: false,
    );
    await controller.initialize();
    addTearDown(controller.dispose);
    final root = controller.activeProject!.rootNodeId;
    controller.renameNode(root, 'Orbit A');
    final child = controller.addChildNode(root, startEdit: false)!;
    controller.renameNode(child, 'Orbit B');
    await controller.flushSave();
    final theme = AppTheme.aetherData(brightness: Brightness.light);
    GlobalSearchHit? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.enhanceMaterialTheme(theme.toThemeData()),
        builder: (context, child) => AetherTheme(
          data: theme,
          child: AetherOverlayHost(child: child!),
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => AetherButton(
              label: '打开',
              onPressed: () async {
                result = await showGlobalSearchDialog(
                  context,
                  controller: controller,
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('global_search_dialog')), findsOneWidget);
    final input = find.byKey(const ValueKey('global_search_input'));
    await tester.enterText(
      find.descendant(of: input, matching: find.byType(EditableText)),
      'orbit',
    );
    await tester.pump(const Duration(milliseconds: 159));
    expect(find.text('Orbit A'), findsNothing);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();
    // 项目分组头（根主题同步项目名）+ 去重后的单行标题命中共 2 处。
    expect(find.text('Orbit A'), findsNWidgets(2));
    await tester.tap(find.byKey(const ValueKey('global_search_filter_files')));
    await tester.pumpAndSettle();
    expect(find.byType(AetherEmptyState), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('global_search_filter_titles')));
    await tester.pumpAndSettle();
    expect(find.text('Orbit B'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(result?.nodeId, child);
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(of: input, matching: find.byType(EditableText)),
      'orbit',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(input, findsNothing);
    expect(result, isNull);
  });

  test('超过24个非活动项目：二次搜索零读取、保护预览缓存、并发有界且排序一致', () async {
    final storage = _CountingStorageRepository(
      loadDelay: const Duration(milliseconds: 5),
      simulateJsonDecode: true,
    );
    final controller = await _createWorkspaceWithNonActiveProjects(
      storage,
      nonActiveCount: 40,
    );
    addTearDown(controller.dispose);

    // 1. 预热 24 个项目的预览缓存（恰好填满 BoundedLruCache(maxEntries: 24)）。
    final previewIds = [
      for (var i = 1; i <= 24; i++) 'proj_${i.toString().padLeft(2, '0')}',
    ];
    for (final id in previewIds) {
      expect(await controller.loadProjectSnapshot(id), isNotNull);
    }

    // 2. 冷启动全局搜索：仅需读取未在预览缓存中的 16 个非活动项目，且并发有界（2..5）。
    storage.resetMetrics();
    final coldSw = Stopwatch()..start();
    final coldHits = await GlobalSearchService.searchAllProjects(
      controller: controller,
      query: 'Orbit',
    );
    coldSw.stop();
    final coldLoads = storage.loadCount;
    final coldPeak = storage.peakInFlightLoads;
    expect(coldHits, hasLength(41));
    expect(coldLoads, 16);
    expect(coldPeak, greaterThan(1));
    expect(coldPeak, lessThanOrEqualTo(5));

    // 3. 验证 24 个预览缓存条目未被 40 项目搜索驱逐。
    storage.resetMetrics();
    for (final id in previewIds) {
      expect(await controller.loadProjectSnapshot(id), isNotNull);
    }
    expect(storage.loadCount, 0);

    // 4. 重复全局搜索（热扫描）：0 次存储读取，且命中顺序和内容完全一致。
    storage.resetMetrics();
    final warmSw = Stopwatch()..start();
    final warmHits = await GlobalSearchService.searchAllProjects(
      controller: controller,
      query: 'Orbit',
    );
    warmSw.stop();
    expect(storage.loadCount, 0);
    expect(warmHits.length, coldHits.length);
    for (var i = 0; i < coldHits.length; i++) {
      expect(warmHits[i].projectId, coldHits[i].projectId);
      expect(warmHits[i].sheetId, coldHits[i].sheetId);
      expect(warmHits[i].nodeId, coldHits[i].nodeId);
      expect(warmHits[i].fieldLabel, coldHits[i].fieldLabel);
      expect(warmHits[i].snippet, coldHits[i].snippet);
      expect(warmHits[i].matchStart, coldHits[i].matchStart);
      expect(warmHits[i].matchEnd, coldHits[i].matchEnd);
      expect(warmHits[i].score, coldHits[i].score);
    }

    // 5. 全冷扫描基准（清空搜索缓存和预览缓存后重新冷扫 40 项目 + 热扫 40 项目）。
    await controller.reloadWorkspaceFromStorage();
    storage.resetMetrics();
    final fullColdSw = Stopwatch()..start();
    final fullColdHits = await GlobalSearchService.searchAllProjects(
      controller: controller,
      query: 'Orbit',
    );
    fullColdSw.stop();
    final fullColdLoads = storage.loadCount;
    final fullColdPeak = storage.peakInFlightLoads;
    expect(fullColdHits, hasLength(41));
    expect(fullColdLoads, 40);
    expect(fullColdPeak, greaterThan(1));
    expect(fullColdPeak, lessThanOrEqualTo(5));

    storage.resetMetrics();
    final fullWarmSw = Stopwatch()..start();
    final fullWarmHits = await GlobalSearchService.searchAllProjects(
      controller: controller,
      query: 'Orbit',
    );
    fullWarmSw.stop();
    expect(storage.loadCount, 0);
    expect(fullWarmHits, hasLength(41));

    // ignore: avoid_print
    print(
      'AFTER: fullColdLoads=$fullColdLoads fullColdMs=${fullColdSw.elapsedMilliseconds} '
      'peakConcurrency=$fullColdPeak warmLoads=${storage.loadCount} '
      'warmMs=${fullWarmSw.elapsedMilliseconds}',
    );
  });

  test('损坏或缺失快照不永久缓存 null，且删除/重载/更新会失效旧缓存', () async {
    final storage = _CountingStorageRepository();
    final controller = await _createWorkspaceWithNonActiveProjects(
      storage,
      nonActiveCount: 3,
    );
    addTearDown(controller.dispose);

    storage.missingProjectIds.add('proj_02');
    final firstHits = await GlobalSearchService.searchAllProjects(
      controller: controller,
      query: 'Orbit',
    );
    expect(firstHits.any((h) => h.projectId == 'proj_02'), isFalse);

    // 恢复缺失文件后，下次搜索应能重新加载并命中 proj_02。
    storage.missingProjectIds.remove('proj_02');
    storage.resetMetrics();
    final secondHits = await GlobalSearchService.searchAllProjects(
      controller: controller,
      query: 'Orbit',
    );
    expect(secondHits.any((h) => h.projectId == 'proj_02'), isTrue);
    expect(storage.loadedProjectIds, ['proj_02']);

    // 删除 proj_03 后缓存被清理且不再出现在结果中。
    await controller.deleteProject('proj_03');
    storage.resetMetrics();
    final afterDelete = await GlobalSearchService.searchAllProjects(
      controller: controller,
      query: 'Orbit',
    );
    expect(afterDelete.any((h) => h.projectId == 'proj_03'), isFalse);
    expect(storage.loadCount, 0);
  });

  test('isCancelled 置为 true 时立即停止后续项目加载并返回空列表', () async {
    final storage = _CountingStorageRepository(
      loadDelay: const Duration(milliseconds: 2),
    );
    final controller = await _createWorkspaceWithNonActiveProjects(
      storage,
      nonActiveCount: 40,
    );
    addTearDown(controller.dispose);

    var cancelled = false;
    storage.resetMetrics();
    storage.onLoadProject = (_) async {
      if (storage.loadCount >= 3) {
        cancelled = true;
      }
    };

    final hits = await GlobalSearchService.searchAllProjects(
      controller: controller,
      query: 'Orbit',
      isCancelled: () => cancelled,
    );

    expect(hits, isEmpty);
    // 最多只有首批并发 worker（<=5）启动，后续项目不会被读取。
    expect(storage.loadCount, lessThan(15));
  });

  testWidgets('关闭搜索对话框时中止正在进行的跨项目扫描', (tester) async {
    final storage = _CountingStorageRepository();
    final controller = await _createWorkspaceWithNonActiveProjects(
      storage,
      nonActiveCount: 30,
    );
    addTearDown(controller.dispose);

    final gate = Completer<void>();
    storage.resetMetrics();
    storage.onLoadProject = (_) async {
      if (!gate.isCompleted) {
        await gate.future;
      }
    };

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
            builder: (context) => AetherButton(
              label: '打开',
              onPressed: () {
                unawaited(
                  showGlobalSearchDialog(
                    context,
                    controller: controller,
                    initialQuery: 'Orbit',
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // 首批并发 worker 正在等待 gate。
    final loadsBeforeClose = storage.loadCount;
    expect(loadsBeforeClose, greaterThan(0));
    expect(loadsBeforeClose, lessThanOrEqualTo(5));

    // 在扫描完成前关闭对话框，然后释放 gate。
    await tester.tap(find.bySemanticsLabel('关闭搜索'));
    await tester.pumpAndSettle();
    gate.complete();
    await tester.pumpAndSettle();

    // 对话框已销毁，不应继续发起剩余项目的读取，也不应抛出异常。
    expect(storage.loadCount, loadsBeforeClose);
    expect(tester.takeException(), isNull);
  });

  test('活动项目索引按引用复用，renameProject 与 pullProjectsFromGitHub 失效非活动缓存且 LRU 上限生效',
      () async {
    final storage = _CountingStorageRepository();
    final remoteUpdated = MindMapProject.createEmpty(
      id: 'proj_01',
      name: 'PulledProject',
    );
    final now = DateTime.utc(2026, 12, 29, 10, 0);
    final remoteWithMarker = remoteUpdated.copyWith(
      updatedAt: now,
      nodes: <String, MindNode>{
        remoteUpdated.rootNodeId: remoteUpdated
            .nodes[remoteUpdated.rootNodeId]!
            .copyWith(title: 'PulledMarker', updatedAt: now),
      },
    );
    final mockClient = MockClient((req) async {
      if (req.method == 'GET' &&
          req.url.path.endsWith('/contents/exmind-data/projects')) {
        return http.Response(
          jsonEncode([
            {
              'name': 'proj_01.json',
              'path': 'exmind-data/projects/proj_01.json',
              'sha': 'sha_pulled_1',
            },
          ]),
          200,
        );
      }
      return http.Response(
        jsonEncode({
          'sha': 'sha_pulled_1',
          'content': base64Encode(
            utf8.encode(jsonEncode(remoteWithMarker.toJson())),
          ),
        }),
        200,
      );
    });

    final base = await _createWorkspaceWithNonActiveProjects(
      storage,
      nonActiveCount: 52,
    );
    addTearDown(base.dispose);

    // 用带 mock GitHub 的控制器复用同一存储验证 pull 失效缓存
    final controller = MindMapController(
      storage: storage,
      githubSyncService: GitHubSyncService(client: mockClient),
      persistAppearance: false,
      enableLocalBridge: false,
    );
    await controller.initialize();
    addTearDown(controller.dispose);
    controller.updateGitHubSyncConfig(
      const GitHubSyncConfig(
        enabled: true,
        owner: 'alice',
        repo: 'exmind-vault',
        token: 'ghp_tok',
      ),
    );

    // 1. 活动项目连续搜索复用索引，修改后才重建
    GlobalSearchService.debugActiveBuildCount = 0;
    await GlobalSearchService.searchAllProjects(
      controller: controller,
      query: 'Orbit',
    );
    expect(GlobalSearchService.debugActiveBuildCount, 1);
    await GlobalSearchService.searchAllProjects(
      controller: controller,
      query: 'Topic',
    );
    expect(GlobalSearchService.debugActiveBuildCount, 1);

    // 2. 非活动项目缓存受 48 上限约束，且活动项目条目独立保留
    expect(GlobalSearchService.debugCachedEntryCount(controller), 48);
    expect(GlobalSearchService.debugHasActiveEntry(controller), isTrue);

    controller.renameNode(controller.activeProject!.rootNodeId, 'ActiveChanged');
    await GlobalSearchService.searchAllProjects(
      controller: controller,
      query: 'ActiveChanged',
    );
    expect(GlobalSearchService.debugActiveBuildCount, 2);

    // 3. renameProject（非活动）失效搜索缓存并立即搜到新标题
    await controller.renameProject('proj_02', 'RenamedMarker');
    final renameHits = await GlobalSearchService.searchAllProjects(
      controller: controller,
      query: 'RenamedMarker',
    );
    expect(renameHits.any((h) => h.projectId == 'proj_02'), isTrue);

    // 4. pullProjectsFromGitHub（非活动）失效搜索缓存并立即搜到云端新标题
    await controller.pullProjectsFromGitHub();
    final pullHits = await GlobalSearchService.searchAllProjects(
      controller: controller,
      query: 'PulledMarker',
    );
    expect(pullHits.any((h) => h.projectId == 'proj_01'), isTrue);
    expect(
      GlobalSearchService.debugCachedEntryCount(controller),
      lessThanOrEqualTo(48),
    );
  });
}
