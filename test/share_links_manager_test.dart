import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/models/share_link_record.dart';
import 'package:exmind/services/share_relay_service.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/share_links_manager_dialog.dart';
import 'package:exmind/ui/share_project_dialog.dart';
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


  final Map<String, SavedDeliverableReport> _reports =
      <String, SavedDeliverableReport>{};

  @override
  Future<List<SavedDeliverableReport>> loadReportHistory() async {
    final list = _reports.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  @override
  Future<void> saveReportHistory(SavedDeliverableReport report) async {
    _reports[report.id] = report;
  }

  @override
  Future<void> deleteReportHistory(String reportId) async {
    _reports.remove(reportId);
  }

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

MindMapProject _sampleProject({String id = 'proj_alpha', String name = '产品规划'}) {
  final now = DateTime.utc(2026, 12, 27, 10, 0);
  return MindMapProject(
    id: id,
    name: name,
    rootNodeId: 'root',
    nodes: <String, MindNode>{
      'root': MindNode(
        id: 'root',
        title: name,
        childrenIds: const ['c1'],
        createdAt: now,
        updatedAt: now,
      ),
      'c1': MindNode(
        id: 'c1',
        parentId: 'root',
        title: '核心模块',
        createdAt: now,
        updatedAt: now,
      ),
    },
    createdAt: now,
    updatedAt: now,
  );
}

http.Response _jsonResp(Map<String, dynamic> data, int status) {
  return http.Response.bytes(
    utf8.encode(jsonEncode(data)),
    status,
    headers: const <String, String>{
      'content-type': 'application/json; charset=utf-8',
    },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('ShareLinkRecord 模型序列化与状态计算', () {
    test('encode/decode round-trip 并跳过损坏条目', () {
      final now = DateTime(2026, 12, 27, 12, 0);
      final valid = ShareLinkRecord(
        id: 'share_abc123',
        kind: ShareLinkKind.mindMap,
        url: 'https://exmind.hljup.cn/?share=share_abc123',
        title: '架构评审',
        projectId: 'proj_1',
        projectName: '研发路线图',
        createdAt: now,
        expiresAt: now.add(const Duration(hours: 72)),
        sizeBytes: 24576,
        deleteToken: 'secret_tok_1',
        uploadedFiles: const <ShareUploadedFileRecord>[
          ShareUploadedFileRecord(
            fileId: 'file_xyz999',
            fileName: 'spec.pdf',
            deleteToken: 'file_tok_1',
          ),
        ],
      );
      final encoded = ShareLinkRecord.encodeList(<ShareLinkRecord>[valid]);
      expect(encoded, isNot(contains('secret_tok_1')));
      expect(encoded, isNot(contains('file_tok_1')));
      final rawList = jsonDecode(encoded) as List<dynamic>;
      rawList.add(<String, dynamic>{'id': '', 'url': 'bad'});
      rawList.add('not-a-map');
      final decoded = ShareLinkRecord.decodeList(jsonEncode(rawList));

      expect(decoded, hasLength(1));
      final item = decoded.first;
      expect(item.id, 'share_abc123');
      expect(item.kind, ShareLinkKind.mindMap);
      expect(item.deleteToken, isNull);
      expect(item.uploadedFiles, hasLength(1));
      expect(item.uploadedFiles.first.fileName, 'spec.pdf');
      expect(item.uploadedFiles.first.deleteToken, '');

      final encodedWithSecrets = ShareLinkRecord.encodeList(
        <ShareLinkRecord>[valid],
        includeSecrets: true,
      );
      final decodedWithSecrets = ShareLinkRecord.decodeList(encodedWithSecrets);
      expect(decodedWithSecrets.first.deleteToken, 'secret_tok_1');
      expect(decodedWithSecrets.first.uploadedFiles.first.deleteToken, 'file_tok_1');
      expect(item.isActiveAt(now), isTrue);
      expect(item.formatRemaining(now), '剩余 3 天');
      expect(item.isExpiredAt(now.add(const Duration(hours: 73))), isTrue);
      expect(
        item.copyWith(revokedAt: now).formatRemaining(now),
        '已撤销',
      );
      expect(
        item.copyWith(serverGone: true).formatRemaining(now),
        '已失效',
      );
    });
  });

  group('ShareRelayService 与控制器管理逻辑', () {
    test('HEAD 探测状态映射及 405 回退 GET', () async {
      final calls = <String>[];
      final mock = MockClient((req) async {
        calls.add('${req.method} ${req.url.path}');
        if (req.url.path == '/api/share/active123') {
          return http.Response('', 200);
        }
        if (req.url.path == '/api/share/expired123') {
          return http.Response('', 410);
        }
        if (req.url.path == '/api/share/missing123') {
          return http.Response('', 404);
        }
        if (req.url.path == '/api/share/files/fallback123') {
          if (req.method == 'HEAD') return http.Response('', 405);
          return http.Response('ok', 200);
        }
        return http.Response('', 502);
      });
      final service = ShareRelayService(
        client: mock,
        baseUrl: 'https://relay.example',
      );
      final now = DateTime.now();
      ShareLinkRecord make(String id, {ShareLinkKind kind = ShareLinkKind.mindMap}) {
        return ShareLinkRecord(
          id: id,
          kind: kind,
          url: 'https://relay.example/?share=$id',
          title: id,
          createdAt: now,
          expiresAt: now.add(const Duration(hours: 24)),
          sizeBytes: 1024,
        );
      }

      expect(
        await service.checkShareLinkStatus(make('active123')),
        ShareLinkRemoteStatus.active,
      );
      expect(
        await service.checkShareLinkStatus(make('expired123')),
        ShareLinkRemoteStatus.expired,
      );
      expect(
        await service.checkShareLinkStatus(make('missing123')),
        ShareLinkRemoteStatus.gone,
      );
      expect(
        await service.checkShareLinkStatus(
          make('fallback123', kind: ShareLinkKind.tempFile),
        ),
        ShareLinkRemoteStatus.active,
      );
      expect(
        await service.checkShareLinkStatus(make('err502123')),
        ShareLinkRemoteStatus.networkError,
      );
      expect(calls, contains('HEAD /api/share/files/fallback123'));
      expect(calls, contains('GET /api/share/files/fallback123'));
    });

    test('控制器记录持久化、隐私隔离、级联撤销与清理失效项', () async {
      final storage = _MemStorage();
      final project = _sampleProject();
      final ctrl = MindMapController(storage: storage, persistAppearance: true);
      addTearDown(ctrl.dispose);
      await ctrl.initialize();

      final now = DateTime.now();
      ctrl.recordCreatedShareLink(
        CreatedShareResult(
          shareId: 'share_ok1',
          shareUrl: 'https://relay.example/?share=share_ok1',
          title: '产品规划',
          createdAt: now,
          expiresAt: now.add(const Duration(hours: 72)),
          deleteToken: 'top_secret_delete_token',
          sizeBytes: 4096,
          uploadedFiles: <UploadedShareFileResult>[
            UploadedShareFileResult(
              fileId: 'file_att1',
              fileName: '评审文档.pdf',
              mimeType: 'application/pdf',
              sizeBytes: 2048,
              viewUrl: 'https://relay.example/api/share/files/file_att1',
              downloadUrl:
                  'https://relay.example/api/share/files/file_att1?download=1',
              deleteToken: 'file_secret_tok',
              createdAt: now,
              expiresAt: now.add(const Duration(hours: 72)),
            ),
          ],
        ),
        projectId: project.id,
        projectName: project.name,
      );
      ctrl.recordCreatedShareLink(
        CreatedShareResult(
          shareId: 'share_403',
          shareUrl: 'https://relay.example/?share=share_403',
          title: '令牌错误测试',
          createdAt: now,
          expiresAt: now.add(const Duration(hours: 72)),
          deleteToken: 'bad_token',
          sizeBytes: 512,
        ),
        projectId: 'proj_other',
        projectName: '其他项目',
      );
      ctrl.recordCreatedShareLink(
        CreatedShareResult(
          shareId: 'share_gone',
          shareUrl: 'https://relay.example/?share=share_gone',
          title: '远端已消失',
          createdAt: now,
          expiresAt: now.add(const Duration(hours: 72)),
          deleteToken: 'gone_token',
          sizeBytes: 512,
        ),
        projectId: project.id,
        projectName: project.name,
      );

      // 确认 deleteToken 不会泄漏到项目 JSON
      expect(jsonEncode(project.toJson()), isNot(contains('top_secret_delete_token')));
      expect(jsonEncode(project.toJson()), isNot(contains('file_secret_tok')));

      final deletedPaths = <String>[];
      final mock = MockClient((req) async {
        if (req.method == 'DELETE') {
          deletedPaths.add(req.url.path);
          if (req.url.path == '/api/share/share_ok1') {
            return _jsonResp({'ok': true, 'deleted': true}, 200);
          }
          if (req.url.path == '/api/share/files/file_att1') {
            return _jsonResp({'ok': true, 'deleted': true}, 200);
          }
          if (req.url.path == '/api/share/share_403') {
            return _jsonResp({'ok': false, 'message': '撤销令牌无效'}, 403);
          }
          if (req.url.path == '/api/share/share_gone') {
            return _jsonResp({'ok': false, 'message': '不存在'}, 404);
          }
        }
        return _jsonResp({'ok': false}, 404);
      });
      final service = ShareRelayService(
        client: mock,
        baseUrl: 'https://relay.example',
      );

      // 1. 级联撤销
      final recOk =
          ctrl.shareLinkRecords.firstWhere((e) => e.id == 'share_ok1');
      final resOk = await ctrl.revokeShareLinkRecord(recOk, relayService: service);
      expect(resOk.ok, isTrue);
      expect(resOk.revokedFileCount, 1);
      expect(deletedPaths, contains('/api/share/share_ok1'));
      expect(deletedPaths, contains('/api/share/files/file_att1'));
      expect(
        ctrl.shareLinkRecords.firstWhere((e) => e.id == 'share_ok1').isRevoked,
        isTrue,
      );

      // 2. 403 撤销失败不改变本地状态
      final rec403 =
          ctrl.shareLinkRecords.firstWhere((e) => e.id == 'share_403');
      final res403 =
          await ctrl.revokeShareLinkRecord(rec403, relayService: service);
      expect(res403.ok, isFalse);
      expect(
        ctrl.shareLinkRecords.firstWhere((e) => e.id == 'share_403').isActive,
        isTrue,
      );

      // 3. 404/410 标记为 serverGone
      final recGone =
          ctrl.shareLinkRecords.firstWhere((e) => e.id == 'share_gone');
      final resGone =
          await ctrl.revokeShareLinkRecord(recGone, relayService: service);
      expect(resGone.alreadyGone, isTrue);
      expect(
        ctrl.shareLinkRecords.firstWhere((e) => e.id == 'share_gone').serverGone,
        isTrue,
      );

      // 4. 按项目作用域清理已失效记录
      final removed = ctrl.clearInactiveShareLinkRecords(projectId: project.id);
      expect(removed, 2);
      expect(ctrl.shareLinkRecords.map((e) => e.id), ['share_403']);
    });
  });

  group('分享链接管理弹窗交互与响应式布局', () {
    testWidgets('筛选、复制、刷新、二次确认撤销及 390×844 无溢出', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final storage = _MemStorage();
      final ctrl = MindMapController(storage: storage, persistAppearance: true);
      addTearDown(ctrl.dispose);
      await ctrl.initialize();

      final now = DateTime.now();
      ctrl.recordCreatedShareLink(
        CreatedShareResult(
          shareId: 's_active1',
          shareUrl: 'https://relay.example/?share=s_active1',
          title: '移动端测试导图标题非常长用于验证省略号与零溢出',
          createdAt: now.subtract(const Duration(hours: 2)),
          expiresAt: now.add(const Duration(hours: 48)),
          deleteToken: 'tok_a',
          sizeBytes: 18432,
        ),
        projectId: 'proj_a',
        projectName: '项目 A',
      );
      ctrl.recordCreatedShareLink(
        CreatedShareResult(
          shareId: 's_expired1',
          shareUrl: 'https://relay.example/?share=s_expired1',
          title: '已过期导图',
          createdAt: now.subtract(const Duration(days: 5)),
          expiresAt: now.subtract(const Duration(hours: 1)),
          deleteToken: 'tok_e',
          sizeBytes: 4096,
        ),
        projectId: 'proj_b',
        projectName: '项目 B',
      );

      final mock = MockClient((req) async {
        if (req.method == 'HEAD') return http.Response('', 200);
        if (req.method == 'DELETE') {
          return _jsonResp({'ok': true, 'deleted': true}, 200);
        }
        return _jsonResp({'ok': false}, 404);
      });
      final service = ShareRelayService(
        client: mock,
        baseUrl: 'https://relay.example',
      );

      await tester.pumpWidget(
        _wrapApp(
          brightness: Brightness.light,
          child: Builder(
            builder: (context) => Center(
              child: AetherButton(
                key: const ValueKey('open_mgr_trigger'),
                label: '打开管理',
                onPressed: () => showShareLinksManagerDialog(
                  context,
                  controller: ctrl,
                  initialProjectId: 'proj_a',
                  relayService: service,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('open_mgr_trigger')));
      await tester.pumpAndSettle();

      // 初始为“仅当前项目”，只看到 s_active1
      expect(find.byKey(const ValueKey('share_link_card_s_active1')), findsOneWidget);
      expect(find.byKey(const ValueKey('share_link_card_s_expired1')), findsNothing);

      // 切换到“全部项目”
      await tester.tap(find.byKey(const ValueKey('share_links_scope_toggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('share_link_card_s_expired1')), findsOneWidget);

      // 筛选“已失效”
      await tester.tap(find.text('已失效').first);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('share_link_card_s_active1')), findsNothing);
      expect(find.byKey(const ValueKey('share_link_card_s_expired1')), findsOneWidget);

      // 切回“全部”并测试刷新与撤销二次确认
      await tester.tap(find.text('全部').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('share_links_refresh_btn')));
      await tester.pumpAndSettle();
      expect(find.textContaining('检测完成'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const ValueKey('share_link_revoke_s_active1')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('share_link_revoke_s_active1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('share_revoke_confirm_ok')));
      await tester.pumpAndSettle();
      expect(
        ctrl.shareLinkRecords.firstWhere((e) => e.id == 's_active1').isRevoked,
        isTrue,
      );

      // 清理已失效（此时 2 条均为失效状态）
      await tester.tap(find.byKey(const ValueKey('share_links_clear_inactive_btn')));
      await tester.pumpAndSettle();
      expect(ctrl.shareLinkRecords, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ShareProjectDialog 展示管理入口并触发回调', (tester) async {
      final project = _sampleProject();
      var openedManager = false;
      final mock = MockClient((req) async {
        return _jsonResp({
          'ok': true,
          'shareId': 'new_share1',
          'shareUrl': 'https://relay.example/?share=new_share1',
          'title': project.name,
          'createdAt': DateTime.now().toUtc().toIso8601String(),
          'expiresAt':
              DateTime.now().add(const Duration(hours: 72)).toUtc().toIso8601String(),
          'deleteToken': 'tok_new',
          'sizeBytes': 1024,
        }, 201);
      });
      final service = ShareRelayService(
        client: mock,
        baseUrl: 'https://relay.example',
      );

      await tester.pumpWidget(
        _wrapApp(
          brightness: Brightness.dark,
          child: Builder(
            builder: (context) => Center(
              child: AetherButton(
                key: const ValueKey('open_share_trigger'),
                label: '分享',
                onPressed: () => showShareProjectDialog(
                  context,
                  project: project,
                  service: service,
                  existingShareCount: 2,
                  onOpenShareLinksManager: () => openedManager = true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('open_share_trigger')));
      await tester.pumpAndSettle();

      expect(find.text('管理已生成链接 (2)'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('share_open_manager_btn')));
      await tester.pumpAndSettle();
      expect(openedManager, isTrue);
    });
  });

  Future<MindMapController> buildPreviewDemoCtrl() async {
    final now = DateTime.now();
    final ctrl = MindMapController(
      storage: _MemStorage(),
      persistAppearance: true,
    );
    await ctrl.initialize();
    ctrl.recordCreatedShareLink(
      CreatedShareResult(
        shareId: 'rvk_old1',
        shareUrl: 'https://exmind.hljup.cn/?share=rvk_old1',
        title: '内部原型草案',
        createdAt: now.subtract(const Duration(days: 2)),
        expiresAt: now.add(const Duration(hours: 20)),
        deleteToken: 'tok_rvk',
        sizeBytes: 38 * 1024,
      ),
      projectId: 'proj_draft',
      projectName: '探索草稿箱',
    );
    ctrl.markShareLinkRevokedLocally('rvk_old1');

    ctrl.recordCreatedShareLink(
      CreatedShareResult(
        shareId: 'exp_q401',
        shareUrl: 'https://exmind.hljup.cn/?share=exp_q401',
        title: 'Q4 研发复盘导图',
        createdAt: now.subtract(const Duration(days: 5)),
        expiresAt: now.subtract(const Duration(hours: 4)),
        deleteToken: 'tok_exp',
        sizeBytes: 64 * 1024,
      ),
      projectId: 'proj_review',
      projectName: '季度复盘',
    );

    ctrl.recordUploadedTempFileLink(
      UploadedShareFileResult(
        fileId: 'file_pdf9',
        fileName: '产品需求评审稿-v2.pdf',
        mimeType: 'application/pdf',
        sizeBytes: 2480 * 1024,
        viewUrl: 'https://exmind.hljup.cn/api/share/files/file_pdf9',
        downloadUrl:
            'https://exmind.hljup.cn/api/share/files/file_pdf9?download=1',
        deleteToken: 'tok_pdf',
        createdAt: now.subtract(const Duration(hours: 6)),
        expiresAt: now.add(const Duration(hours: 66)),
      ),
      projectId: 'proj_arch',
      projectName: 'ExMind 架构与路线图',
    );

    ctrl.recordCreatedShareLink(
      CreatedShareResult(
        shareId: 'map_arch8',
        shareUrl: 'https://exmind.hljup.cn/?share=map_arch8',
        title: 'ExMind 架构与路线图',
        createdAt: now.subtract(const Duration(hours: 3)),
        expiresAt: now.add(const Duration(hours: 69)),
        deleteToken: 'tok_arch',
        sizeBytes: 112 * 1024,
        uploadedFiles: <UploadedShareFileResult>[
          UploadedShareFileResult(
            fileId: 'att_1',
            fileName: '协议规范.pdf',
            mimeType: 'application/pdf',
            sizeBytes: 512 * 1024,
            viewUrl: 'https://exmind.hljup.cn/api/share/files/att_1',
            downloadUrl:
                'https://exmind.hljup.cn/api/share/files/att_1?download=1',
            deleteToken: 't1',
            createdAt: now,
            expiresAt: now.add(const Duration(hours: 69)),
          ),
          UploadedShareFileResult(
            fileId: 'att_2',
            fileName: '视觉规范.png',
            mimeType: 'image/png',
            sizeBytes: 340 * 1024,
            viewUrl: 'https://exmind.hljup.cn/api/share/files/att_2',
            downloadUrl:
                'https://exmind.hljup.cn/api/share/files/att_2?download=1',
            deleteToken: 't2',
            createdAt: now,
            expiresAt: now.add(const Duration(hours: 69)),
          ),
        ],
      ),
      projectId: 'proj_arch',
      projectName: 'ExMind 架构与路线图',
    );
    return ctrl;
  }

  testWidgets(
    '渲染已生成分享链接管理桌面深色 2× 预览截图',
    skip: Platform.environment['EXMIND_RENDER_SHARE_MANAGER_PREVIEWS'] != '1',
    (tester) async {
      await _loadAppFonts();
      await tester.binding.setSurfaceSize(const Size(1280, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final ctrl = await buildPreviewDemoCtrl();
      addTearDown(ctrl.dispose);
      final key = GlobalKey();
      await tester.pumpWidget(
        _wrapApp(
          brightness: Brightness.dark,
          boundaryKey: key,
          child: Builder(
            builder: (context) => Center(
              child: AetherButton(
                key: const ValueKey('preview_open_dark'),
                label: '打开分享链接管理',
                onPressed: () => showShareLinksManagerDialog(
                  context,
                  controller: ctrl,
                  onPreviewMindMapShare: (_) async {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('preview_open_dark')));
      await tester.pumpAndSettle();
      await _saveBoundaryPng(tester, key, 'preview_share_manager_dark.png');
    },
  );

  testWidgets(
    '渲染已生成分享链接管理移动端浅色 2× 预览截图',
    skip: Platform.environment['EXMIND_RENDER_SHARE_MANAGER_PREVIEWS'] != '1',
    (tester) async {
      await _loadAppFonts();
      await tester.binding.setSurfaceSize(const Size(430, 840));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final ctrl = await buildPreviewDemoCtrl();
      addTearDown(ctrl.dispose);
      final key = GlobalKey();
      await tester.pumpWidget(
        _wrapApp(
          brightness: Brightness.light,
          boundaryKey: key,
          child: Builder(
            builder: (context) => Center(
              child: AetherButton(
                key: const ValueKey('preview_open_light_mobile'),
                label: '打开分享链接管理',
                onPressed: () => showShareLinksManagerDialog(
                  context,
                  controller: ctrl,
                  initialProjectId: 'proj_arch',
                  onPreviewMindMapShare: (_) async {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('preview_open_light_mobile')));
      await tester.pumpAndSettle();
      await _saveBoundaryPng(
        tester,
        key,
        'preview_share_manager_light_mobile.png',
      );
    },
  );
}
