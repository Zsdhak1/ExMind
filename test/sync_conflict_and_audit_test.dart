import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/models/github_sync_config.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/models/sync_audit_entry.dart';
import 'package:exmind/models/sync_conflict_diff.dart';
import 'package:exmind/services/github_sync_service.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/sync_conflict_audit_dialog.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _artifactDir =
    r'C:\Users\hhh20\.gemini\antigravity\brain\a620e087-dcc1-4d47-be8c-381cea2f52ef';

class _MemStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> projects = <String, MindMapProject>{};

  @override
  Future<void> deleteProject(String projectId) async =>
      projects.remove(projectId);

  @override
  Future<String> getStorageDescription() async => '内存测试';

  @override
  Future<ProjectIndex> loadIndex() async => _index;

  @override
  Future<NodeChatHistory?> loadNodeChat(String nodeId) async => null;

  @override
  Future<MindMapProject?> loadProject(String projectId) async =>
      projects[projectId];

  @override
  Future<void> saveIndex(ProjectIndex index) async => _index = index;

  @override
  Future<void> saveNodeChat(NodeChatHistory history) async {}

  @override
  Future<void> deleteNodeChat(String chatKey) async {}

  @override
  Future<void> deleteProjectChats(
    String projectId,
    Iterable<String> nodeIds,
  ) async {}

  @override
  Future<void> saveProject(MindMapProject project) async =>
      projects[project.id] = project;
}

Future<void> _loadAppFonts() async {
  Future<void> loadFamily(String family, List<String> paths) async {
    final loader = FontLoader(family);
    var loaded = false;
    for (final p in paths) {
      final f = File(p);
      if (f.existsSync()) {
        final bytes = f.readAsBytesSync();
        loader.addFont(Future.value(ByteData.sublistView(bytes)));
        loaded = true;
      }
    }
    if (loaded) {
      await loader.load();
    }
  }

  await loadFamily('MiSans', const [
    'assets/fonts/MiSans-Regular.subset.ttf',
    'assets/fonts/MiSans-Semibold.subset.ttf',
  ]);
  await loadFamily('Segoe UI Variable Text', const [
    'assets/fonts/MiSans-Regular.subset.ttf',
    'assets/fonts/MiSans-Semibold.subset.ttf',
  ]);
  await loadFamily('Roboto', const [
    'assets/fonts/MiSans-Regular.subset.ttf',
    'assets/fonts/MiSans-Semibold.subset.ttf',
  ]);
  await loadFamily('monospace', const [
    'assets/fonts/MiSans-Regular.subset.ttf',
    'assets/fonts/MiSans-Semibold.subset.ttf',
  ]);
  const aetherOutline =
      r'G:\Projects\CodexProjects\Scompetition\AetherUI-Flutter\packages\aether_ui\assets\fonts\MaterialSymbolsRounded-Subset.ttf';
  const aetherFilled =
      r'G:\Projects\CodexProjects\Scompetition\AetherUI-Flutter\packages\aether_ui\assets\fonts\MaterialSymbolsRounded-Filled-Subset.ttf';
  await loadFamily('packages/aether_ui/AetherRounded', const [aetherOutline]);
  await loadFamily('AetherRounded', const [aetherOutline]);
  await loadFamily(
    'packages/aether_ui/AetherRoundedFilled',
    const [aetherFilled],
  );
  await loadFamily('AetherRoundedFilled', const [aetherFilled]);
}

Future<void> _saveBoundaryPng(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String fileName,
) async {
  await tester.runAsync(() async {
    final boundary = boundaryKey.currentContext!.findRenderObject()!
        as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2.0);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final file = File('$_artifactDir${Platform.pathSeparator}$fileName');
    await file.writeAsBytes(data!.buffer.asUint8List());
  });
}

Widget _wrapApp({
  required Brightness brightness,
  required Widget child,
  GlobalKey? boundaryKey,
}) {
  final aether = AppTheme.aetherData(
    brightness: brightness,
    seedColor: AppTheme.defaultSeed,
    density: AetherDensity.standard,
  );
  final app = MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.enhanceMaterialTheme(aether.toThemeData()),
    builder: (context, navChild) => AetherTheme(
      data: aether,
      child: navChild ?? const SizedBox.shrink(),
    ),
    home: AetherOverlayHost(
      child: Scaffold(
        backgroundColor: aether.colors.surfaceContainerLowest,
        body: child,
      ),
    ),
  );
  return boundaryKey != null
      ? RepaintBoundary(key: boundaryKey, child: app)
      : app;
}

http.Response _jsonResp(Object data, int status) {
  return http.Response.bytes(
    utf8.encode(jsonEncode(data)),
    status,
    headers: const <String, String>{
      'content-type': 'application/json; charset=utf-8',
    },
  );
}

MindMapProject _buildBaseProject() {
  final t1 = DateTime.utc(2026, 12, 27, 10, 0);
  return MindMapProject(
    id: 'proj_sync_demo',
    name: 'ExMind 同步审计路线图',
    rootNodeId: 'root',
    createdAt: t1,
    updatedAt: t1,
    nodes: <String, MindNode>{
      'root': MindNode(
        id: 'root',
        title: 'ExMind 同步审计路线图',
        childrenIds: const ['n1', 'n2'],
        createdAt: t1,
        updatedAt: t1,
      ),
      'n1': MindNode(
        id: 'n1',
        parentId: 'root',
        title: '启动与前台自动拉取',
        note: '切回前台 20 秒节流拉取',
        isTask: true,
        isDone: false,
        createdAt: t1,
        updatedAt: t1,
      ),
      'n2': MindNode(
        id: 'n2',
        parentId: 'root',
        title: '语义哈希校准',
        note: '忽略 updatedAt 时间戳差异',
        createdAt: t1,
        updatedAt: t1,
      ),
    },
  );
}

MindMapProject _buildDivergedRemote(MindMapProject base) {
  final t2 = DateTime.utc(2026, 12, 27, 12, 30);
  final nodes = Map<String, MindNode>.from(base.nodes);
  nodes['n1'] = nodes['n1']!.copyWith(
    title: '启动、切项目与前台自动拉取',
    isDone: true,
    note: '桌面端与安卓端切回前台均自动检查远端最新版本',
    updatedAt: t2,
  );
  nodes['root'] = nodes['root']!.copyWith(
    childrenIds: const ['n1', 'n2', 'n_remote'],
    updatedAt: t2,
  );
  nodes['n_remote'] = MindNode(
    id: 'n_remote',
    parentId: 'root',
    title: '保留两份无损解决冲突',
    note: '自动克隆本地副本，原项目快进为云端版',
    createdAt: t2,
    updatedAt: t2,
  );
  return base.copyWith(nodes: nodes, updatedAt: t2);
}

MindMapProject _buildDivergedLocal(MindMapProject base) {
  final t3 = DateTime.utc(2026, 12, 27, 12, 18);
  final nodes = Map<String, MindNode>.from(base.nodes);
  nodes['n1'] = nodes['n1']!.copyWith(
    note: '增加退出前冲刷 6 秒防抖推送逻辑',
    updatedAt: t3,
  );
  nodes['n2'] = nodes['n2']!.copyWith(
    style: const NodeStyle(fillColorHex: '#2563EB'),
    attachments: const <AttachmentRef>[
      AttachmentRef(id: 'att_1', name: 'sync_spec.md'),
    ],
    updatedAt: t3,
  );
  nodes['root'] = nodes['root']!.copyWith(
    childrenIds: const ['n1', 'n2', 'n_local'],
    updatedAt: t3,
  );
  nodes['n_local'] = MindNode(
    id: 'n_local',
    parentId: 'root',
    title: '同步审计日志时间线',
    note: '支持复制脱敏诊断摘要',
    createdAt: t3,
    updatedAt: t3,
  );
  return base.copyWith(nodes: nodes, updatedAt: t3);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('语义哈希与冲突差异引擎', () {
    test('computeProjectSemanticHash 忽略易变 updatedAt 并敏感识别真实改动', () {
      final base = _buildBaseProject();
      final onlyTimeChanged = base.copyWith(
        updatedAt: DateTime.utc(2026, 12, 27, 23, 59),
        nodes: <String, MindNode>{
          for (final entry in base.nodes.entries)
            entry.key: entry.value.copyWith(
              updatedAt: DateTime.utc(2026, 12, 27, 23, 59),
            ),
        },
      );
      expect(
        computeProjectSemanticHash(base),
        equals(computeProjectSemanticHash(onlyTimeChanged)),
      );

      final titleChanged = base.copyWith(
        nodes: <String, MindNode>{
          ...base.nodes,
          'n1': base.nodes['n1']!.copyWith(title: '修改后的标题'),
        },
      );
      expect(
        computeProjectSemanticHash(base),
        isNot(equals(computeProjectSemanticHash(titleChanged))),
      );
    });

    test('computeSyncProjectDiff 准确分类修改、仅本地、仅云端及多画布差异', () {
      final base = _buildBaseProject();
      final local = _buildDivergedLocal(base);
      final remote = _buildDivergedRemote(base);
      final diff = computeSyncProjectDiff(local, remote);

      expect(diff.hasSemanticChanges, isTrue);
      expect(diff.localOnlyCount, 1);
      expect(diff.remoteOnlyCount, 1);
      expect(diff.modifiedCount, 3); // root childrenIds, n1, n2
      final n2Item = diff.nodeChanges.firstWhere((e) => e.nodeId == 'n2');
      expect(n2Item.changedFields, containsAll(<String>['样式', '附件']));
      final n1Item = diff.nodeChanges.firstWhere((e) => e.nodeId == 'n1');
      expect(n1Item.changedFields, containsAll(<String>['标题', '备注', '任务状态']));
      expect(diff.humanSummary, contains('节点'));
    });
  });

  group('多端防误报冲突、保留两份与退出冲刷', () {
    test('相同内容但 SHA 过期或缺失时自动校准，不误报冲突', () async {
      final base = _buildBaseProject();
      final remoteSame = base.copyWith(
        updatedAt: DateTime.utc(2026, 12, 27, 20, 0),
      );
      final storage = _MemStorage()..projects[base.id] = base;
      await storage.saveIndex(
        ProjectIndex(
          lastActiveProjectId: base.id,
          projects: <ProjectSummary>[
            ProjectSummary(
              id: base.id,
              name: base.name,
              updatedAt: base.updatedAt,
              nodeCount: base.nodes.length,
            ),
          ],
        ),
      );

      final mock = MockClient((req) async {
        if (req.method == 'GET') {
          return _jsonResp({
            'sha': 'sha_remote_reconciled',
            'content': base64Encode(utf8.encode(jsonEncode(remoteSame.toJson()))),
          }, 200);
        }
        if (req.method == 'PUT') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          if (body['sha'] != 'sha_remote_reconciled') {
            return _jsonResp({'message': 'Conflict'}, 409);
          }
          return _jsonResp({'message': 'should not overwrite on matched sha'}, 500);
        }
        return _jsonResp({'message': 'unexpected'}, 500);
      });

      final ctrl = MindMapController(
        storage: storage,
        githubSyncService: GitHubSyncService(client: mock),
        persistAppearance: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);
      ctrl.updateGitHubSyncConfig(
        const GitHubSyncConfig(
          enabled: true,
          owner: 'alice',
          repo: 'exmind-vault',
          token: 'ghp_secret_tok',
          remoteShas: <String, String>{'proj_sync_demo': 'sha_stale_old'},
        ),
      );

      final res = await ctrl.pushActiveProjectToGitHub();
      expect(res.outcome, GitHubPushOutcome.synced);
      expect(res.shaReconciled, isTrue);
      expect(ctrl.hasPendingSyncConflict, isFalse);
      expect(
        ctrl.githubSyncConfig.remoteShas[base.id],
        'sha_remote_reconciled',
      );
      expect(
        ctrl.syncAuditLog.first.action,
        SyncAuditAction.shaReconciled,
      );
      expect(
        ctrl.buildSyncAuditDiagnosticText(),
        isNot(contains('ghp_secret_tok')),
      );
    });

    test('设备 B 本地干净时自动快进拉取，零冲突更新并记录审计日志', () async {
      final base = _buildBaseProject();
      final remoteNewer = _buildDivergedRemote(base);
      final storage = _MemStorage()..projects[base.id] = base;
      await storage.saveIndex(
        ProjectIndex(
          lastActiveProjectId: base.id,
          projects: <ProjectSummary>[
            ProjectSummary(
              id: base.id,
              name: base.name,
              updatedAt: base.updatedAt,
              nodeCount: base.nodes.length,
            ),
          ],
        ),
      );

      final mock = MockClient((req) async {
        return _jsonResp({
          'sha': 'sha_device_a_v2',
          'content': base64Encode(utf8.encode(jsonEncode(remoteNewer.toJson()))),
        }, 200);
      });

      final ctrl = MindMapController(
        storage: storage,
        githubSyncService: GitHubSyncService(client: mock),
        persistAppearance: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);
      ctrl.updateGitHubSyncConfig(
        GitHubSyncConfig(
          enabled: true,
          owner: 'alice',
          repo: 'exmind-vault',
          token: 'ghp_tok',
          remoteShas: <String, String>{base.id: 'sha_v1'},
          syncedContentHashes: <String, String>{
            base.id: computeProjectSemanticHash(base),
          },
        ),
      );

      final pulled = await ctrl.syncActiveProjectFromGitHubIfClean();
      expect(pulled, isTrue);
      expect(ctrl.hasPendingSyncConflict, isFalse);
      expect(ctrl.activeProject!.nodes.containsKey('n_remote'), isTrue);
      expect(ctrl.githubSyncConfig.remoteShas[base.id], 'sha_device_a_v2');
      expect(
        ctrl.syncAuditLog.first.action,
        SyncAuditAction.autoPullFastForward,
      );
    });

    test('自动拉取请求期间用户继续编辑本地时绝不覆盖，转为冲突保护', () async {
      final base = _buildBaseProject();
      final remoteNewer = _buildDivergedRemote(base);
      final storage = _MemStorage()..projects[base.id] = base;
      await storage.saveIndex(
        ProjectIndex(
          lastActiveProjectId: base.id,
          projects: <ProjectSummary>[
            ProjectSummary(
              id: base.id,
              name: base.name,
              updatedAt: base.updatedAt,
              nodeCount: base.nodes.length,
            ),
          ],
        ),
      );

      final gate = Completer<void>();
      final mock = MockClient((req) async {
        await gate.future;
        return _jsonResp({
          'sha': 'sha_remote_v2',
          'content': base64Encode(utf8.encode(jsonEncode(remoteNewer.toJson()))),
        }, 200);
      });

      final ctrl = MindMapController(
        storage: storage,
        githubSyncService: GitHubSyncService(client: mock),
        persistAppearance: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);
      ctrl.updateGitHubSyncConfig(
        GitHubSyncConfig(
          enabled: true,
          owner: 'alice',
          repo: 'exmind-vault',
          token: 'ghp_tok',
          remoteShas: <String, String>{base.id: 'sha_v1'},
          syncedContentHashes: <String, String>{
            base.id: computeProjectSemanticHash(base),
          },
        ),
      );

      final pullFuture = ctrl.syncActiveProjectFromGitHubIfClean();
      // 模拟网络往返期间用户在本地修改了节点
      ctrl.renameNode('n2', '拉取期间刚刚本地编辑');
      gate.complete();

      final fastForwarded = await pullFuture;
      expect(fastForwarded, isFalse);
      expect(ctrl.hasPendingSyncConflict, isTrue);
      expect(ctrl.activeProject!.nodes['n2']!.title, '拉取期间刚刚本地编辑');
      expect(
        ctrl.syncAuditLog.first.action,
        SyncAuditAction.conflictDetected,
      );
    });

    test('真实冲突支持「保留两份」无损另存本地副本并更新云端版', () async {
      final base = _buildBaseProject();
      final local = _buildDivergedLocal(base);
      final remote = _buildDivergedRemote(base);
      final storage = _MemStorage()..projects[base.id] = local;
      await storage.saveIndex(
        ProjectIndex(
          lastActiveProjectId: base.id,
          projects: <ProjectSummary>[
            ProjectSummary(
              id: base.id,
              name: local.name,
              updatedAt: local.updatedAt,
              nodeCount: local.nodes.length,
            ),
          ],
        ),
      );

      final mock = MockClient((req) async {
        if (req.method == 'PUT') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          if (body['sha'] != 'sha_remote_conflict') {
            return _jsonResp({'message': 'Conflict'}, 409);
          }
        }
        return _jsonResp({
          'sha': 'sha_remote_conflict',
          'content': base64Encode(utf8.encode(jsonEncode(remote.toJson()))),
        }, 200);
      });

      final ctrl = MindMapController(
        storage: storage,
        githubSyncService: GitHubSyncService(client: mock),
        persistAppearance: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);
      ctrl.updateGitHubSyncConfig(
        GitHubSyncConfig(
          enabled: true,
          owner: 'alice',
          repo: 'exmind-vault',
          token: 'ghp_tok',
          remoteShas: <String, String>{base.id: 'sha_v1'},
          syncedContentHashes: <String, String>{
            base.id: computeProjectSemanticHash(base),
          },
        ),
      );

      final pushRes = await ctrl.pushActiveProjectToGitHub();
      expect(pushRes.outcome, GitHubPushOutcome.conflict);
      expect(ctrl.hasPendingSyncConflict, isTrue);

      final backupName = await ctrl.resolveConflictKeepBoth();
      expect(backupName, isNotNull);
      expect(backupName, contains('本地冲突副本'));
      expect(ctrl.hasPendingSyncConflict, isFalse);
      expect(ctrl.activeProject!.nodes.containsKey('n_remote'), isTrue);
      expect(ctrl.activeProject!.nodes.containsKey('n_local'), isFalse);
      expect(ctrl.projects, hasLength(2));
      expect(
        storage.projects.values.any((p) => p.name == backupName && p.nodes.containsKey('n_local')),
        isTrue,
      );
      expect(
        ctrl.syncAuditLog.first.action,
        SyncAuditAction.conflictResolvedKeepBoth,
      );
    });

    test('flushPendingGitHubSync 立即冲刷挂起的自动同步推送', () async {
      var putCount = 0;
      final storage = _MemStorage();
      final mock = MockClient((req) async {
        if (req.method == 'GET') {
          return _jsonResp({'message': 'Not Found'}, 404);
        }
        if (req.method == 'PUT') {
          putCount++;
          return _jsonResp({
            'content': {'sha': 'sha_flushed_$putCount'},
          }, 201);
        }
        return _jsonResp({'ok': false}, 500);
      });

      final ctrl = MindMapController(
        storage: storage,
        githubSyncService: GitHubSyncService(client: mock),
        persistAppearance: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);
      ctrl.updateGitHubSyncConfig(
        const GitHubSyncConfig(
          enabled: true,
          owner: 'alice',
          repo: 'exmind-vault',
          token: 'ghp_tok',
          autoPushOnSave: true,
        ),
      );

      ctrl.renameNode(ctrl.activeProject!.rootNodeId, '刚改完准备关闭');
      await ctrl.flushSave(scheduleAutoSync: true);
      expect(ctrl.hasPendingAutoSyncPush, isTrue);
      expect(putCount, 0);

      await ctrl.flushPendingGitHubSync();
      expect(putCount, 1);
      expect(ctrl.hasPendingAutoSyncPush, isFalse);
      expect(
        ctrl.githubSyncConfig.remoteShas[ctrl.activeProject!.id],
        'sha_flushed_1',
      );
    });

    test('离线编辑活动项目且远端 SHA 变更时普通拉取转为冲突并保留撤销栈，forceFullPull 仍可强制恢复', () async {
      final base = _buildBaseProject();
      final remoteNewer = _buildDivergedRemote(base);
      final storage = _MemStorage()..projects[base.id] = base;
      await storage.saveIndex(
        ProjectIndex(
          lastActiveProjectId: base.id,
          projects: <ProjectSummary>[
            ProjectSummary(
              id: base.id,
              name: base.name,
              updatedAt: base.updatedAt,
              nodeCount: base.nodes.length,
            ),
          ],
        ),
      );

      final mock = MockClient((req) async {
        if (req.method == 'GET' &&
            req.url.path.endsWith('/contents/exmind-data/projects')) {
          return _jsonResp([
            {
              'name': '${base.id}.json',
              'path': 'exmind-data/projects/${base.id}.json',
              'sha': 'sha_remote_v2',
            },
          ], 200);
        }
        return _jsonResp({
          'sha': 'sha_remote_v2',
          'content': base64Encode(utf8.encode(jsonEncode(remoteNewer.toJson()))),
        }, 200);
      });

      final ctrl = MindMapController(
        storage: storage,
        githubSyncService: GitHubSyncService(client: mock),
        persistAppearance: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);
      ctrl.updateGitHubSyncConfig(
        GitHubSyncConfig(
          enabled: true,
          owner: 'alice',
          repo: 'exmind-vault',
          token: 'ghp_tok',
          remoteShas: <String, String>{base.id: 'sha_v1'},
          syncedContentHashes: <String, String>{
            base.id: computeProjectSemanticHash(base),
          },
        ),
      );

      ctrl.renameNode('n2', '离线本地改动');
      await ctrl.flushSave(scheduleAutoSync: false);
      expect(ctrl.canUndo, isTrue);

      await ctrl.pullProjectsFromGitHub();
      expect(ctrl.hasPendingSyncConflict, isTrue);
      expect(ctrl.pendingSyncConflict?.projectId, base.id);
      expect(ctrl.activeProject!.nodes['n2']!.title, '离线本地改动');
      expect(ctrl.canUndo, isTrue);

      await ctrl.pullProjectsFromGitHub(forceFullPull: true);
      expect(ctrl.hasPendingSyncConflict, isFalse);
      expect(ctrl.activeProject!.nodes.containsKey('n_remote'), isTrue);
      expect(ctrl.activeProject!.nodes['n2']!.title, base.nodes['n2']!.title);
    });

    test('拉取期间并发新建的项目不会被陈旧索引快照抹除，并会清理已删项目的 SHA 记录', () async {
      final base = _buildBaseProject();
      final remoteUpdated = _buildDivergedRemote(base);
      final storage = _MemStorage()..projects[base.id] = base;
      await storage.saveIndex(
        ProjectIndex(
          lastActiveProjectId: base.id,
          projects: <ProjectSummary>[
            ProjectSummary(
              id: base.id,
              name: base.name,
              updatedAt: base.updatedAt,
              nodeCount: base.nodes.length,
            ),
          ],
        ),
      );

      final gate = Completer<void>();
      final mock = MockClient((req) async {
        if (req.method == 'GET' &&
            req.url.path.endsWith('/contents/exmind-data/projects')) {
          return _jsonResp([
            {
              'name': '${base.id}.json',
              'path': 'exmind-data/projects/${base.id}.json',
              'sha': 'sha_v2',
            },
          ], 200);
        }
        await gate.future;
        return _jsonResp({
          'sha': 'sha_v2',
          'content': base64Encode(utf8.encode(jsonEncode(remoteUpdated.toJson()))),
        }, 200);
      });

      final ctrl = MindMapController(
        storage: storage,
        githubSyncService: GitHubSyncService(client: mock),
        persistAppearance: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);
      ctrl.updateGitHubSyncConfig(
        GitHubSyncConfig(
          enabled: true,
          owner: 'alice',
          repo: 'exmind-vault',
          token: 'ghp_tok',
          remoteShas: <String, String>{
            base.id: 'sha_v1',
            'proj_deleted_stale': 'sha_ghost',
          },
          syncedContentHashes: <String, String>{
            base.id: computeProjectSemanticHash(base),
            'proj_deleted_stale': 'hash_ghost',
          },
        ),
      );

      final pullFuture = ctrl.pullProjectsFromGitHub();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await ctrl.createProject('并发新建项目');
      final concurrentId = ctrl.activeProject!.id;
      gate.complete();

      await pullFuture;
      expect(ctrl.projects.any((p) => p.id == concurrentId), isTrue);
      expect(ctrl.projects.any((p) => p.id == base.id), isTrue);
      expect(
        (await storage.loadIndex()).projects.any((p) => p.id == concurrentId),
        isTrue,
      );
      expect(
        ctrl.githubSyncConfig.remoteShas.containsKey('proj_deleted_stale'),
        isFalse,
      );
      expect(
        ctrl.githubSyncConfig.syncedContentHashes
            .containsKey('proj_deleted_stale'),
        isFalse,
      );
    });

    test('推送项目 B 成功时不会清除项目 A 的待处理冲突，且全新项目首次推送失败后显示未同步', () async {
      final base = _buildBaseProject();
      final remoteA = _buildDivergedRemote(base);
      final storage = _MemStorage()..projects[base.id] = base;
      await storage.saveIndex(
        ProjectIndex(
          lastActiveProjectId: base.id,
          projects: <ProjectSummary>[
            ProjectSummary(
              id: base.id,
              name: base.name,
              updatedAt: base.updatedAt,
              nodeCount: base.nodes.length,
            ),
          ],
        ),
      );

      var failNextPut = false;
      final mock = MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/${base.id}.json') && req.method == 'GET') {
          return _jsonResp({
            'sha': 'sha_conflict_a',
            'content': base64Encode(utf8.encode(jsonEncode(remoteA.toJson()))),
          }, 200);
        }
        if (req.method == 'GET') {
          return _jsonResp({'message': 'Not Found'}, 404);
        }
        if (req.method == 'PUT') {
          if (path.endsWith('/${base.id}.json')) {
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            if (body['sha'] != 'sha_conflict_a') {
              return _jsonResp({'message': 'Conflict'}, 409);
            }
          }
          if (failNextPut) {
            return _jsonResp({'message': 'Server Error'}, 500);
          }
          return _jsonResp({
            'content': {'sha': 'sha_b_synced'},
          }, 201);
        }
        return _jsonResp({'message': 'unexpected'}, 500);
      });

      final ctrl = MindMapController(
        storage: storage,
        githubSyncService: GitHubSyncService(client: mock),
        persistAppearance: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);
      ctrl.updateGitHubSyncConfig(
        GitHubSyncConfig(
          enabled: true,
          owner: 'alice',
          repo: 'exmind-vault',
          token: 'ghp_tok',
          remoteShas: <String, String>{base.id: 'sha_v1'},
        ),
      );

      // 项目 A 触发冲突
      final conflictRes = await ctrl.pushActiveProjectToGitHub();
      expect(conflictRes.outcome, GitHubPushOutcome.conflict);
      expect(ctrl.pendingSyncConflict?.projectId, base.id);

      // 创建全新项目 B：首次推送失败 -> hasUnpushedActiveProjectChanges 必须为 true
      await ctrl.createProject('项目 B');
      failNextPut = true;
      final failedB = await ctrl.pushActiveProjectToGitHub();
      expect(failedB.outcome, GitHubPushOutcome.failed);
      expect(ctrl.hasUnpushedActiveProjectChanges, isTrue);

      // 再次推送项目 B 成功 -> 不得清除项目 A 的 _pendingSyncConflict
      failNextPut = false;
      final syncedB = await ctrl.pushActiveProjectToGitHub();
      expect(syncedB.outcome, GitHubPushOutcome.synced);
      expect(ctrl.hasUnpushedActiveProjectChanges, isFalse);
      expect(ctrl.hasPendingSyncConflict, isTrue);
      expect(ctrl.pendingSyncConflict?.projectId, base.id);
    });
  });

  group('冲突差异与审计弹窗 UI 测试', () {
    testWidgets('差异筛选、切换审计日志标签、复制诊断与 390×844 零溢出', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final base = _buildBaseProject();
      final local = _buildDivergedLocal(base);
      final remote = _buildDivergedRemote(base);
      final storage = _MemStorage()..projects[base.id] = local;
      await storage.saveIndex(
        ProjectIndex(
          lastActiveProjectId: base.id,
          projects: <ProjectSummary>[
            ProjectSummary(
              id: base.id,
              name: local.name,
              updatedAt: local.updatedAt,
              nodeCount: local.nodes.length,
            ),
          ],
        ),
      );
      final mock = MockClient((req) async {
        if (req.method == 'PUT') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          if (body['sha'] != 'sha_remote_ui') {
            return _jsonResp({'message': 'Conflict'}, 409);
          }
        }
        return _jsonResp({
          'sha': 'sha_remote_ui',
          'content': base64Encode(utf8.encode(jsonEncode(remote.toJson()))),
        }, 200);
      });
      final ctrl = MindMapController(
        storage: storage,
        githubSyncService: GitHubSyncService(client: mock),
        persistAppearance: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);
      ctrl.updateGitHubSyncConfig(
        GitHubSyncConfig(
          enabled: true,
          owner: 'alice',
          repo: 'exmind-vault',
          token: 'ghp_tok',
          remoteShas: <String, String>{base.id: 'sha_v1'},
        ),
      );
      await ctrl.pushActiveProjectToGitHub();

      await tester.pumpWidget(
        _wrapApp(
          brightness: Brightness.light,
          child: Builder(
            builder: (ctx) => Center(
              child: AetherButton(
                key: const ValueKey('open_audit_btn'),
                label: '打开审计',
                onPressed: () => showSyncConflictAuditDialog(
                  ctx,
                  controller: ctrl,
                  initialTab: 0,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('open_audit_btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('sync_conflict_keep_both_btn')), findsOneWidget);
      expect(find.byKey(const ValueKey('sync_diff_item_sheet_1_n1')), findsOneWidget);

      await tester.tap(find.textContaining('仅本地'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('sync_diff_item_sheet_1_n_local')), findsOneWidget);
      expect(find.byKey(const ValueKey('sync_diff_item_sheet_1_n_remote')), findsNothing);

      await tester.tap(find.text('同步审计 (1)'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('sync_audit_copy_btn')), findsOneWidget);
      expect(find.text('检测到冲突'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  Future<MindMapController> buildPreviewController() async {
    final base = _buildBaseProject();
    final local = _buildDivergedLocal(base);
    final remote = _buildDivergedRemote(base);
    final storage = _MemStorage()..projects[base.id] = local;
    await storage.saveIndex(
      ProjectIndex(
        lastActiveProjectId: base.id,
        projects: <ProjectSummary>[
          ProjectSummary(
            id: base.id,
            name: local.name,
            updatedAt: local.updatedAt,
            nodeCount: local.nodes.length,
          ),
        ],
      ),
    );
    var getIdx = 0;
    final mock = MockClient((req) async {
      if (req.method == 'PUT') {
        return _jsonResp({'message': 'Conflict'}, 409);
      }
      getIdx++;
      if (getIdx == 1) {
        return _jsonResp({
          'sha': 'sha_9a8b7c6',
          'content': base64Encode(utf8.encode(jsonEncode(local.toJson()))),
        }, 200);
      }
      return _jsonResp({
        'sha': 'sha_f1e2d3c',
        'content': base64Encode(utf8.encode(jsonEncode(remote.toJson()))),
      }, 200);
    });
    final ctrl = MindMapController(
      storage: storage,
      githubSyncService: GitHubSyncService(client: mock),
      persistAppearance: false,
    );
    await ctrl.initialize();
    ctrl.updateGitHubSyncConfig(
      const GitHubSyncConfig(
        enabled: true,
        owner: 'Zsdhak1',
        repo: 'exmind-vault',
        token: 'ghp_preview_tok',
        remoteShas: <String, String>{'proj_sync_demo': 'sha_1234abc'},
      ),
    );
    // 生成一条自动校准记录与一条真实冲突记录用于预览时间线
    await ctrl.pushActiveProjectToGitHub();
    ctrl.updateGitHubSyncConfig(
      ctrl.githubSyncConfig.copyWith(
        remoteShas: const <String, String>{'proj_sync_demo': 'sha_1234abc'},
      ),
    );
    await ctrl.pushActiveProjectToGitHub();
    return ctrl;
  }

  testWidgets(
    '渲染冲突差异桌面深色 2× 预览截图',
    skip: Platform.environment['EXMIND_RENDER_SYNC_AUDIT_PREVIEWS'] != '1',
    (tester) async {
      await _loadAppFonts();
      await tester.binding.setSurfaceSize(const Size(1280, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final ctrl = await buildPreviewController();
      addTearDown(ctrl.dispose);
      final key = GlobalKey();
      await tester.pumpWidget(
        _wrapApp(
          brightness: Brightness.dark,
          boundaryKey: key,
          child: Builder(
            builder: (ctx) => Center(
              child: AetherButton(
                key: const ValueKey('preview_diff_dark'),
                label: '打开冲突差异',
                onPressed: () => showSyncConflictAuditDialog(
                  ctx,
                  controller: ctrl,
                  initialTab: 0,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('preview_diff_dark')));
      await tester.pumpAndSettle();
      await _saveBoundaryPng(tester, key, 'preview_sync_conflict_diff_dark.png');
    },
  );

  testWidgets(
    '渲染同步审计日志移动端浅色 2× 预览截图',
    skip: Platform.environment['EXMIND_RENDER_SYNC_AUDIT_PREVIEWS'] != '1',
    (tester) async {
      await _loadAppFonts();
      await tester.binding.setSurfaceSize(const Size(430, 840));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final ctrl = await buildPreviewController();
      addTearDown(ctrl.dispose);
      final key = GlobalKey();
      await tester.pumpWidget(
        _wrapApp(
          brightness: Brightness.light,
          boundaryKey: key,
          child: Builder(
            builder: (ctx) => Center(
              child: AetherButton(
                key: const ValueKey('preview_audit_mobile'),
                label: '打开审计日志',
                onPressed: () => showSyncConflictAuditDialog(
                  ctx,
                  controller: ctrl,
                  initialTab: 1,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('preview_audit_mobile')));
      await tester.pumpAndSettle();
      await _saveBoundaryPng(
        tester,
        key,
        'preview_sync_audit_log_light_mobile.png',
      );
    },
  );
}
