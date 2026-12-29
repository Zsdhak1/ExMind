import 'dart:convert';

import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/services/share_relay_service.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/share_project_dialog.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

Widget _wrapWithAether(Widget child) {
  final aether = AppTheme.aetherLight();
  return MaterialApp(
    theme: AppTheme.enhanceMaterialTheme(aether.toThemeData()),
    builder: (context, inner) => AetherTheme(
      data: aether,
      child: AetherOverlayHost(child: inner!),
    ),
    home: Scaffold(body: child),
  );
}

MindMapProject _buildRichSampleProject() {
  final now = DateTime.utc(2026, 12, 25, 12, 0);
  final imageNode = MindNode(
    id: 'img_1',
    parentId: 'root',
    title: '架构草图',
    kind: NodeKind.image,
    note: '保留备注内容',
    payload: NodePayload(
      imageLocalPath: r'C:\Users\alice\Pictures\secret.png',
      imageManagedPath: r'C:\Users\alice\AppData\ExMind\managed\secret.png',
      imageWebUrl: 'https://cdn.example.com/diagram.png',
      imageNaturalWidth: 1200,
      imageNaturalHeight: 800,
      thumbnailBase64: 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAAB',
      thumbnailMime: 'image/png',
      thumbnailWidth: 200,
      thumbnailHeight: 133,
      thumbnailSourceKey: r'C:\Users\alice\Pictures\secret.png',
      displayWidth: 280,
    ),
    createdAt: now,
    updatedAt: now,
  );

  final fileNode = MindNode(
    id: 'file_1',
    parentId: 'root',
    title: '需求文档',
    kind: NodeKind.file,
    payload: NodePayload(
      fileRef: const AttachmentRef(
        id: 'f_1',
        name: 'PRD.pdf',
        localPath: '/Users/alice/Documents/PRD.pdf',
        webFallbackUrl: 'https://docs.example.com/prd',
        mimeType: 'application/pdf',
      ),
    ),
    attachments: const <AttachmentRef>[
      AttachmentRef(
        id: 'a_local',
        name: 'notes.txt',
        localPath: r'D:\Work\notes.txt',
        mimeType: 'text/plain',
      ),
      AttachmentRef(
        id: 'a_web',
        name: '在线白板',
        webFallbackUrl: 'https://example.com/board',
        mimeType: 'text/html',
      ),
    ],
    harness: HarnessBinding(
      harnessName: 'Antigravity',
      sessionId: 'sess_123456',
      sessionTitle: '实现分享功能',
      status: 'running',
      summary: '进行中',
      workspacePath: r'G:\Projects\SecretRepo',
      resumeCommand: r'agy --cwd G:\Projects\SecretRepo --resume sess_123456',
      updatedAt: now,
    ),
    createdAt: now,
    updatedAt: now,
  );

  final rootNode = MindNode(
    id: 'root',
    title: '秘密项目路线图',
    childrenIds: const <String>['img_1', 'file_1'],
    createdAt: now,
    updatedAt: now,
  );

  final sheet2Node = MindNode(
    id: 's2_root',
    title: '第二张画布',
    payload: NodePayload(
      imageLocalPath: '/home/alice/sheet2.png',
      thumbnailBase64: 'AAAA',
    ),
    harness: HarnessBinding(
      harnessName: 'Codex',
      sessionId: 's2_sess',
      workspacePath: '/home/alice/private',
      resumeCommand: 'codex resume s2_sess',
      updatedAt: now,
    ),
    createdAt: now,
    updatedAt: now,
  );

  final nodesMap = <String, MindNode>{
    'root': rootNode,
    'img_1': imageNode,
    'file_1': fileNode,
  };

  return MindMapProject(
    id: 'proj_share_test',
    name: '秘密项目路线图',
    rootNodeId: 'root',
    nodes: nodesMap,
    activeSheetId: 'sheet_1',
    sheets: <MindCanvasSheet>[
      MindCanvasSheet(
        id: 'sheet_1',
        title: '主画布',
        rootNodeId: 'root',
        nodes: nodesMap,
      ),
      MindCanvasSheet(
        id: 'sheet_2',
        title: '附录画布',
        rootNodeId: 's2_root',
        nodes: <String, MindNode>{'s2_root': sheet2Node},
      ),
    ],
    createdAt: now,
    updatedAt: now,
  );
}

class _ShareMemStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> projects = <String, MindMapProject>{};
  int saveProjectCalls = 0;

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
  Future<void> saveProject(MindMapProject project) async {
    saveProjectCalls++;
    projects[project.id] = project;
  }
}

void main() {
  group('ShareRelayService helpers', () {
    test('parseShareIdFromInput accepts valid URLs and raw IDs only', () {
      expect(
        ShareRelayService.parseShareIdFromInput(
          'https://exmind.hljup.cn/?share=abc123XYZ',
        ),
        'abc123XYZ',
      );
      expect(
        ShareRelayService.parseShareIdFromInput(
          '  http://localhost:8080/?foo=1&share=ab_12-CD34#section  ',
        ),
        'ab_12-CD34',
      );
      expect(
        ShareRelayService.parseShareIdFromInput('share_id-99'),
        'share_id-99',
      );

      expect(ShareRelayService.parseShareIdFromInput(''), isNull);
      expect(ShareRelayService.parseShareIdFromInput('abc'), isNull);
      expect(ShareRelayService.parseShareIdFromInput('../secret'), isNull);
      expect(
        ShareRelayService.parseShareIdFromInput('https://exmind.hljup.cn/'),
        isNull,
      );
      expect(
        ShareRelayService.parseShareIdFromInput(
          'https://exmind.hljup.cn/?share=..%2Fsecret',
        ),
        isNull,
      );
      expect(
        ShareRelayService.parseShareIdFromInput('a' * 33),
        isNull,
      );
    });

    test('sanitizeProjectForShare strips local paths across all sheets without mutating source', () {
      final project = _buildRichSampleProject();
      final sanitized = ShareRelayService.sanitizeProjectForShare(project);

      void assertSanitizedImg(Map<String, dynamic> node) {
        final payload = node['payload'] as Map<String, dynamic>;
        expect(payload.containsKey('imageLocalPath'), isFalse);
        expect(payload.containsKey('imageManagedPath'), isFalse);
        expect(payload.containsKey('thumbnailSourceKey'), isFalse);
        expect(payload['thumbnailBase64'], 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAAB');
        expect(payload['thumbnailMime'], 'image/png');
        expect(payload['thumbnailWidth'], 200);
        expect(payload['thumbnailHeight'], 133);
        expect(payload['imageWebUrl'], 'https://cdn.example.com/diagram.png');
        expect(payload['imageNaturalWidth'], 1200);
        expect(payload['imageNaturalHeight'], 800);
        expect(payload['displayWidth'], 280);
        expect(node['note'], '保留备注内容');
      }

      void assertSanitizedFile(Map<String, dynamic> node) {
        final payload = node['payload'] as Map<String, dynamic>;
        final fileRef = payload['fileRef'] as Map<String, dynamic>;
        expect(fileRef.containsKey('localPath'), isFalse);
        expect(fileRef['name'], 'PRD.pdf');
        expect(fileRef['webFallbackUrl'], 'https://docs.example.com/prd');
        expect(fileRef['mimeType'], 'application/pdf');

        final attachments = node['attachments'] as List<dynamic>;
        final attLocal = attachments[0] as Map<String, dynamic>;
        final attWeb = attachments[1] as Map<String, dynamic>;
        expect(attLocal.containsKey('localPath'), isFalse);
        expect(attLocal['name'], 'notes.txt');
        expect(attLocal['mimeType'], 'text/plain');
        expect(attWeb['webFallbackUrl'], 'https://example.com/board');

        final harness = node['harness'] as Map<String, dynamic>;
        expect(harness.containsKey('workspacePath'), isFalse);
        expect(harness.containsKey('resumeCommand'), isFalse);
        expect(harness['sessionId'], 'sess_123456');
        expect(harness['harnessName'], 'Antigravity');
      }

      final topNodes = sanitized['nodes'] as Map<String, dynamic>;
      assertSanitizedImg(topNodes['img_1'] as Map<String, dynamic>);
      assertSanitizedFile(topNodes['file_1'] as Map<String, dynamic>);

      final sheets = sanitized['sheets'] as List<dynamic>;
      final sheet1Nodes =
          (sheets[0] as Map<String, dynamic>)['nodes'] as Map<String, dynamic>;
      assertSanitizedImg(sheet1Nodes['img_1'] as Map<String, dynamic>);
      assertSanitizedFile(sheet1Nodes['file_1'] as Map<String, dynamic>);

      final sheet2Nodes =
          (sheets[1] as Map<String, dynamic>)['nodes'] as Map<String, dynamic>;
      final s2Root = sheet2Nodes['s2_root'] as Map<String, dynamic>;
      final s2Payload = s2Root['payload'] as Map<String, dynamic>;
      expect(s2Payload.containsKey('imageLocalPath'), isFalse);
      expect(s2Payload['thumbnailBase64'], 'AAAA');
      final s2Harness = s2Root['harness'] as Map<String, dynamic>;
      expect(s2Harness.containsKey('workspacePath'), isFalse);
      expect(s2Harness.containsKey('resumeCommand'), isFalse);

      // Original project remains completely untouched
      expect(
        project.nodes['img_1']!.payload!.imageLocalPath,
        r'C:\Users\alice\Pictures\secret.png',
      );
      expect(
        project.nodes['file_1']!.payload!.fileRef!.localPath,
        '/Users/alice/Documents/PRD.pdf',
      );
      expect(
        project.nodes['file_1']!.harness!.workspacePath,
        r'G:\Projects\SecretRepo',
      );
    });
  });

  group('ShareRelayService HTTP methods', () {
    test('createShare, fetchShare, and revokeShare send expected requests', () async {
      final captured = <String>[];
      final project = _buildRichSampleProject();

      final mockClient = MockClient((request) async {
        captured.add('${request.method} ${request.url.path}');
        if (request.method == 'POST' && request.url.path == '/api/share') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['ttlHours'], 72);
          final proj = body['project'] as Map<String, dynamic>;
          final img =
              (proj['nodes'] as Map<String, dynamic>)['img_1'] as Map<String, dynamic>;
          expect(
            (img['payload'] as Map<String, dynamic>).containsKey('imageLocalPath'),
            isFalse,
          );
          return http.Response(
            jsonEncode(<String, dynamic>{
              'ok': true,
              'shareId': 'ShareId_01',
              'shareUrl': 'https://exmind.hljup.cn/?share=ShareId_01',
              'title': project.name,
              'createdAt': '2026-12-25T12:00:00Z',
              'expiresAt': '2026-12-28T12:00:00Z',
              'deleteToken': 'del_tok_secret',
              'sizeBytes': 512,
            }),
            201,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (request.method == 'GET' && request.url.path == '/api/share/ShareId_01') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'ok': true,
              'shareId': 'ShareId_01',
              'title': project.name,
              'createdAt': '2026-12-25T12:00:00Z',
              'expiresAt': '2026-12-28T12:00:00Z',
              'project': ShareRelayService.sanitizeProjectForShare(project),
            }),
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (request.method == 'DELETE' &&
            request.url.path == '/api/share/ShareId_01') {
          expect(request.headers['X-Share-Delete-Token'], 'del_tok_secret');
          return http.Response('{"ok":true,"deleted":true}', 200);
        }
        return http.Response('{"ok":false}', 404);
      });

      final service = ShareRelayService(
        client: mockClient,
        baseUrl: 'https://relay.example.com/',
      );
      expect(service.baseUrl, 'https://relay.example.com');

      final created = await service.createShare(project);
      expect(created.shareId, 'ShareId_01');
      expect(created.shareUrl, 'https://exmind.hljup.cn/?share=ShareId_01');
      expect(created.deleteToken, 'del_tok_secret');

      final fetched = await service.fetchShare(created.shareUrl);
      expect(fetched.shareId, 'ShareId_01');
      expect(fetched.project.name, project.name);
      expect(fetched.project.nodes['img_1']!.payload!.thumbnailBase64,
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAAB');

      await service.revokeShare(
        shareId: created.shareId,
        deleteToken: created.deleteToken,
      );
      expect(captured, const [
        'POST /api/share',
        'GET /api/share/ShareId_01',
        'DELETE /api/share/ShareId_01',
      ]);
    });

    test('fetchShare maps 404 and 410 to Chinese ShareRelayException messages', () async {
      final mockClient = MockClient((request) async {
        if (request.url.path.endsWith('missing01')) {
          return http.Response('{"ok":false}', 404);
        }
        if (request.url.path.endsWith('expired01')) {
          return http.Response('{"ok":false}', 410);
        }
        return http.Response('{"ok":false}', 500);
      });
      final service = ShareRelayService(
        client: mockClient,
        baseUrl: 'https://relay.example.com',
      );

      await expectLater(
        () => service.fetchShare('missing01'),
        throwsA(
          isA<ShareRelayException>()
              .having((e) => e.statusCode, 'statusCode', 404)
              .having((e) => e.message, 'message', '分享链接不存在或已被撤销'),
        ),
      );
      await expectLater(
        () => service.fetchShare('expired01'),
        throwsA(
          isA<ShareRelayException>()
              .having((e) => e.statusCode, 'statusCode', 410)
              .having((e) => e.message, 'message', '分享链接已过期'),
        ),
      );
    });
  });

  group('Share dialogs widget tests', () {
    for (final size in const <Size>[Size(1280, 800), Size(360, 740)]) {
      testWidgets(
        'showShareProjectDialog flow works without overflow at ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
          await tester.binding.setSurfaceSize(size);
          addTearDown(() => tester.binding.setSurfaceSize(null));

          String? copiedText;
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              final args = call.arguments as Map<dynamic, dynamic>;
              copiedText = args['text']?.toString();
            }
            return null;
          });
          addTearDown(() {
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
                .setMockMethodCallHandler(SystemChannels.platform, null);
          });

          int? requestedTtl;
          String? revokedToken;
          final mockClient = MockClient((request) async {
            if (request.method == 'POST' && request.url.path == '/api/share') {
              final body = jsonDecode(request.body) as Map<String, dynamic>;
              requestedTtl = body['ttlHours'] as int?;
              return http.Response(
                jsonEncode(<String, dynamic>{
                  'ok': true,
                  'shareId': 'UiShare123',
                  'shareUrl': 'https://exmind.hljup.cn/?share=UiShare123',
                  'title': '测试导图',
                  'createdAt': '2026-12-25T12:00:00Z',
                  'expiresAt': '2027-01-01T12:00:00Z',
                  'deleteToken': 'tok_ui_123',
                  'sizeBytes': 128,
                }),
                201,
                headers: const {'content-type': 'application/json; charset=utf-8'},
              );
            }
            if (request.method == 'DELETE' &&
                request.url.path == '/api/share/UiShare123') {
              revokedToken = request.headers['X-Share-Delete-Token'];
              return http.Response('{"ok":true,"deleted":true}', 200);
            }
            return http.Response('{"ok":false}', 404);
          });

          final project = MindMapProject.createEmpty(
            id: 'p_ui',
            name: '移动端分享适配测试项目名称比较长',
          );
          final service = ShareRelayService(
            client: mockClient,
            baseUrl: 'https://exmind.hljup.cn',
          );

          await tester.pumpWidget(
            _wrapWithAether(
              Builder(
                builder: (ctx) => Center(
                  child: AetherButton(
                    key: const ValueKey('open_share_dialog_btn'),
                    label: '打开',
                    onPressed: () => showShareProjectDialog(
                      ctx,
                      project: project,
                      service: service,
                    ),
                  ),
                ),
              ),
            ),
          );

          await tester.tap(find.byKey(const ValueKey('open_share_dialog_btn')));
          await tester.pumpAndSettle();

          // Select 7 天 TTL
          await tester.tap(find.text('7 天'));
          await tester.pumpAndSettle();

          // Create share
          await tester.tap(find.byKey(const ValueKey('share_create_btn')));
          await tester.pumpAndSettle();

          expect(requestedTtl, 168);
          final urlFieldFinder = find.byKey(const ValueKey('share_url_field'));
          expect(urlFieldFinder, findsOneWidget);
          final urlTextField = tester.widget<TextField>(
            find.descendant(
              of: urlFieldFinder,
              matching: find.byType(TextField),
            ),
          );
          expect(
            urlTextField.controller?.text,
            'https://exmind.hljup.cn/?share=UiShare123',
          );

          // Copy share URL
          await tester.tap(find.byKey(const ValueKey('share_copy_btn')));
          await tester.pump();
          expect(copiedText, 'https://exmind.hljup.cn/?share=UiShare123');
          expect(find.text('已复制'), findsOneWidget);

          // Revoke share
          await tester.tap(find.byKey(const ValueKey('share_revoke_btn')));
          await tester.pumpAndSettle();
          expect(revokedToken, 'tok_ui_123');
          expect(find.byKey(const ValueKey('share_create_btn')), findsOneWidget);
          expect(tester.takeException(), isNull);

          // Flush copy timer if any remains
          await tester.pump(const Duration(seconds: 3));
        },
      );
    }

    testWidgets('showOpenSharedLinkDialog validates input and returns fetched share',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final remoteProject = MindMapProject.createEmpty(
        id: 'remote_1',
        name: '远程分享导图',
      );
      final mockClient = MockClient((request) async {
        if (request.method == 'GET' &&
            request.url.path == '/api/share/ValidId999') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'ok': true,
              'shareId': 'ValidId999',
              'title': '远程分享导图',
              'createdAt': '2026-12-25T12:00:00Z',
              'expiresAt': '2026-12-28T12:00:00Z',
              'project': remoteProject.toJson(),
            }),
            200,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('{"ok":false}', 404);
      });

      final service = ShareRelayService(
        client: mockClient,
        baseUrl: 'https://exmind.hljup.cn',
      );
      FetchedShareResult? dialogResult;

      await tester.pumpWidget(
        _wrapWithAether(
          Builder(
            builder: (ctx) => Center(
              child: AetherButton(
                key: const ValueKey('open_fetch_dialog_btn'),
                label: '输入分享',
                onPressed: () async {
                  dialogResult = await showOpenSharedLinkDialog(
                    ctx,
                    service: service,
                  );
                },
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const ValueKey('open_fetch_dialog_btn')));
      await tester.pumpAndSettle();

      // Invalid input shows inline alert without crashing
      await tester.enterText(
        find.byKey(const ValueKey('open_share_input')),
        '../bad',
      );
      await tester.tap(find.byKey(const ValueKey('open_share_submit_btn')));
      await tester.pumpAndSettle();
      expect(find.text('请输入有效的分享链接或分享 ID'), findsOneWidget);

      // Valid URL fetches and pops with FetchedShareResult
      await tester.enterText(
        find.byKey(const ValueKey('open_share_input')),
        'https://exmind.hljup.cn/?share=ValidId999',
      );
      await tester.tap(find.byKey(const ValueKey('open_share_submit_btn')));
      await tester.pumpAndSettle();

      expect(dialogResult, isNotNull);
      expect(dialogResult!.shareId, 'ValidId999');
      expect(dialogResult!.project.name, '远程分享导图');
      expect(tester.takeException(), isNull);
    });
  });

  group('Shared preview exit & dirty-backup preservation', () {
    test('switching from shared preview to local project clears preview mode and re-enables saves',
        () async {
      final storage = _ShareMemStorage();
      final ctrl = MindMapController(
        storage: storage,
        persistAppearance: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);

      final firstId = ctrl.activeProject!.id;
      await ctrl.createProject('本地项目 B');
      final secondId = ctrl.activeProject!.id;
      await ctrl.flushSave();

      // Make an unsaved edit on Project B before entering shared preview
      final dirtyNode = ctrl.addChildNode(ctrl.activeProject!.rootNodeId, startEdit: false)!;
      ctrl.renameNode(dirtyNode, '预览前未保存改动');

      final sharedProj = MindMapProject.createEmpty(
        id: 'shared_tmp_id',
        name: '临时分享导图',
      );
      ctrl.enterSharedPreviewMode(
        sharedProject: sharedProj,
        shareId: 'share_switch_1',
      );
      expect(ctrl.isViewingSharedProject, isTrue);

      // Switching to Project A clears preview, persists dirty edits on B, and re-enables saves
      await ctrl.switchProject(firstId);
      expect(ctrl.isViewingSharedProject, isFalse);
      expect(ctrl.activeProject!.id, firstId);
      expect(
        storage.projects[secondId]!.nodes.values
            .any((n) => n.title == '预览前未保存改动'),
        isTrue,
      );

      final savesBefore = storage.saveProjectCalls;
      final newNode = ctrl.addChildNode(ctrl.activeProject!.rootNodeId, startEdit: false)!;
      ctrl.renameNode(newNode, '切出预览后的新编辑');
      await ctrl.flushSave();
      expect(storage.saveProjectCalls, greaterThan(savesBefore));
      expect(
        storage.projects[firstId]!.nodes.values
            .any((n) => n.title == '切出预览后的新编辑'),
        isTrue,
      );
    });

    test('saveSharedPreviewToMyExMind preserves pre-preview dirty edits', () async {
      final storage = _ShareMemStorage();
      final ctrl = MindMapController(
        storage: storage,
        persistAppearance: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);

      final originalId = ctrl.activeProject!.id;
      final dirtyNode = ctrl.addChildNode(ctrl.activeProject!.rootNodeId, startEdit: false)!;
      ctrl.renameNode(dirtyNode, '原项目未存盘节点');

      final sharedProj = MindMapProject.createEmpty(
        id: 'shared_save_src',
        name: '分享模板',
      );
      ctrl.enterSharedPreviewMode(
        sharedProject: sharedProj,
        shareId: 'share_save_1',
      );
      final cloned = await ctrl.saveSharedPreviewToMyExMind();
      expect(cloned, isNotNull);
      expect(ctrl.isViewingSharedProject, isFalse);
      expect(ctrl.activeProject!.id, cloned!.id);
      expect(
        storage.projects[originalId]!.nodes.values
            .any((n) => n.title == '原项目未存盘节点'),
        isTrue,
      );
      expect(storage.projects.containsKey(cloned.id), isTrue);
    });
  });
}
