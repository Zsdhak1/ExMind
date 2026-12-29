import 'dart:convert';
import 'dart:typed_data';

import 'package:aether_ui/aether_ui.dart';
import 'package:archive/archive.dart';
import 'package:exmind/models/github_sync_config.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/services/github_sync_service.dart';
import 'package:exmind/services/media_preview_service.dart';
import 'package:exmind/services/online_file_service.dart';
import 'package:exmind/services/share_relay_service.dart';
import 'package:exmind/services/ssrf_guard.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/inspector_details_tab.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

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

void main() {
  test('NodePayload 在线查看字段向后兼容且仅在非默认时序列化', () {
    final plain = NodePayload(
      fileRef: const AttachmentRef(id: 'f1', name: 'local.pdf'),
    );
    final plainJson = plain.toJson();
    expect(plainJson.containsKey('onlineViewable'), isFalse);
    expect(plainJson.containsKey('remoteRepoPath'), isFalse);
    expect(plainJson.containsKey('onlineViewUrl'), isFalse);
    expect(plain.hasOnlineSource, isFalse);

    final uploadedAt = DateTime.utc(2026, 12, 27, 8, 0, 0);
    final online = plain.copyWith(
      onlineViewable: true,
      remoteRepoPath: 'exmind-data/assets/p1/f1_local.pdf',
      remoteFileSha: 'abc123',
      remoteContentHash: 'deadbeef',
      onlineViewUrl: 'https://exmind.hljup.cn/api/share/files/file_abc',
      onlineDownloadUrl:
          'https://exmind.hljup.cn/api/share/files/file_abc?download=1',
      remoteFileId: 'file_abc',
      onlineUploadedAt: uploadedAt,
    );
    final restored = NodePayload.fromJson(online.toJson());
    expect(restored, online);
    expect(restored.hasOnlineSource, isTrue);
    expect(
      restored.effectiveOnlineViewUrl,
      'https://exmind.hljup.cn/api/share/files/file_abc',
    );
  });

  test('GitHubSyncService 资产路径清洗、二进制上传 409 重试、20MB 上限与下载', () async {
    const cfg = GitHubSyncConfig(
      enabled: true,
      owner: 'octo',
      repo: 'vault',
      branch: 'main',
      basePath: 'exmind-data',
      token: 'gho_test_token',
    );

    final safePath = GitHubSyncService.buildAssetRemotePath(
      cfg,
      projectId: '../proj/1',
      fileId: 'f:2',
      fileName: r'..\..\evil<doc>.pdf',
    );
    expect(safePath.contains('..'), isFalse);
    expect(safePath.contains('\\'), isFalse);
    expect(safePath.endsWith('.pdf'), isTrue);

    var putCalls = 0;
    final sample = Uint8List.fromList(utf8.encode('hello binary world'));
    final client = MockClient((req) async {
      if (req.method == 'GET' &&
          req.headers['Accept'] == 'application/vnd.github.raw+json') {
        return http.Response.bytes(
          sample,
          200,
          headers: const {'content-type': 'application/octet-stream'},
        );
      }
      if (req.method == 'GET') {
        return http.Response(jsonEncode({'sha': 'sha_latest'}), 200);
      }
      if (req.method == 'PUT') {
        putCalls++;
        if (putCalls == 1) {
          return http.Response('{"message":"conflict"}', 409);
        }
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        expect(body['sha'], 'sha_latest');
        return http.Response(
          jsonEncode({
            'content': {
              'sha': 'sha_new',
              'html_url': 'https://github.com/octo/vault/blob/main/$safePath',
              'download_url':
                  'https://raw.githubusercontent.com/octo/vault/main/$safePath',
            },
          }),
          201,
        );
      }
      return http.Response('not found', 404);
    });
    final service = GitHubSyncService(client: client);

    final uploaded = await service.uploadBinaryFile(
      cfg,
      remotePath: safePath,
      bytes: sample,
      existingSha: 'sha_old',
    );
    expect(putCalls, 2);
    expect(uploaded.sha, 'sha_new');
    expect(uploaded.htmlUrl, contains('github.com/octo/vault'));

    final downloaded = await service.downloadBinaryFile(
      cfg,
      remotePath: safePath,
    );
    expect(downloaded, sample);

    await expectLater(
      () => service.uploadBinaryFile(
        cfg,
        remotePath: safePath,
        bytes: Uint8List(GitHubSyncService.maxBinaryUploadBytes + 1),
      ),
      throwsFormatException,
    );
  });

  test('ShareRelayService 脱敏规则、去重上传注入直链与失败自动回滚', () async {
    final now = DateTime.utc(2026, 12, 27);
    final root = MindNode(
      id: 'root',
      title: '测试',
      childrenIds: const ['f_online_1', 'f_online_2', 'f_private'],
      createdAt: now,
      updatedAt: now,
    );
    MindNode makeFile(
      String id,
      String localPath, {
      required bool online,
      String? remoteRepoPath,
    }) =>
        MindNode(
          id: id,
          parentId: 'root',
          title: '$id.pdf',
          kind: NodeKind.file,
          payload: NodePayload(
            fileRef: AttachmentRef(
              id: 'ref_$id',
              name: '$id.pdf',
              localPath: localPath,
              webFallbackUrl: 'https://github.com/u/r/blob/main/assets/$id.pdf',
              mimeType: 'application/pdf',
            ),
            onlineViewable: online,
            remoteRepoPath: remoteRepoPath ?? 'assets/$id.pdf',
            remoteFileSha: 'sha_$id',
            remoteContentHash: 'hash_$id',
            onlineViewUrl: 'https://github.com/u/r/blob/main/assets/$id.pdf',
            onlineDownloadUrl:
                'https://raw.githubusercontent.com/u/r/main/assets/$id.pdf',
          ),
          createdAt: now,
          updatedAt: now,
        );

    final project = MindMapProject(
      id: 'proj_1',
      name: '分享测试',
      rootNodeId: 'root',
      nodes: {
        'root': root,
        'f_online_1': makeFile(
          'f_online_1',
          r'C:\secret\shared.pdf',
          online: true,
          remoteRepoPath: 'assets/shared.pdf',
        ),
        'f_online_2': makeFile(
          'f_online_2',
          r'C:\secret\shared.pdf',
          online: true,
          remoteRepoPath: 'assets/shared.pdf',
        ),
        'f_private': makeFile('f_private', r'C:\secret\private.pdf', online: false),
      },
      createdAt: now,
      updatedAt: now,
    );

    final sanitized = ShareRelayService.sanitizeProjectForShare(project);
    final sNodes = sanitized['nodes'] as Map<String, dynamic>;
    final privPayload =
        (sNodes['f_private'] as Map<String, dynamic>)['payload']
            as Map<String, dynamic>;
    expect(privPayload.containsKey('remoteRepoPath'), isFalse);
    expect(privPayload.containsKey('onlineViewUrl'), isFalse);
    expect(
      (privPayload['fileRef'] as Map<String, dynamic>).containsKey('localPath'),
      isFalse,
    );
    expect(
      (privPayload['fileRef'] as Map<String, dynamic>)
          .containsKey('webFallbackUrl'),
      isFalse,
    );

    final pubPayload =
        (sNodes['f_online_1'] as Map<String, dynamic>)['payload']
            as Map<String, dynamic>;
    expect(pubPayload.containsKey('remoteRepoPath'), isFalse);
    expect(pubPayload['onlineViewUrl'], isNotNull);

    // 1. 去重上传一次并注入两个节点
    var fileUploads = 0;
    Map<String, dynamic>? sentProject;
    final okService = ShareRelayService(
      baseUrl: 'https://relay.test',
      client: MockClient((req) async {
        if (req.method == 'POST' && req.url.path == '/api/share/files') {
          fileUploads++;
          return http.Response(
            jsonEncode({
              'ok': true,
              'fileId': 'file_123456',
              'fileName': 'shared.pdf',
              'mimeType': 'application/pdf',
              'sizeBytes': 12,
              'viewUrl': 'https://relay.test/api/share/files/file_123456',
              'downloadUrl':
                  'https://relay.test/api/share/files/file_123456?download=1',
              'deleteToken': 'del_file_tok',
              'createdAt': '2026-12-27T08:00:00Z',
              'expiresAt': '2026-12-30T08:00:00Z',
            }),
            201,
          );
        }
        if (req.method == 'POST' && req.url.path == '/api/share') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          sentProject = body['project'] as Map<String, dynamic>;
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'shareId': 'share_123456',
                'shareUrl': 'https://relay.test/?share=share_123456',
                'title': '分享测试',
                'createdAt': '2026-12-27T08:00:00Z',
                'expiresAt': '2026-12-30T08:00:00Z',
                'deleteToken': 'del_share_tok',
                'sizeBytes': 100,
              }),
            ),
            201,
            headers: const {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('not found', 404);
      }),
    );

    final created = await okService.createShareWithOnlineFiles(
      project,
      resolveFileBytes: (_) async => Uint8List.fromList(utf8.encode('%PDF-1.4 hi!')),
    );
    expect(fileUploads, 1);
    expect(created.uploadedFiles.length, 1);
    final sentNodes = sentProject!['nodes'] as Map<String, dynamic>;
    for (final id in ['f_online_1', 'f_online_2']) {
      final p =
          (sentNodes[id] as Map<String, dynamic>)['payload'] as Map<String, dynamic>;
      expect(p['onlineViewUrl'], 'https://relay.test/api/share/files/file_123456');
      expect(p['remoteFileId'], 'file_123456');
    }

    // 2. 创建分享失败时自动回滚撤销已上传文件
    var revokedFileId = '';
    final failService = ShareRelayService(
      baseUrl: 'https://relay.test',
      client: MockClient((req) async {
        if (req.method == 'POST' && req.url.path == '/api/share/files') {
          return http.Response(
            jsonEncode({
              'ok': true,
              'fileId': 'file_rollback',
              'fileName': 'shared.pdf',
              'mimeType': 'application/pdf',
              'sizeBytes': 4,
              'viewUrl': 'https://relay.test/api/share/files/file_rollback',
              'downloadUrl':
                  'https://relay.test/api/share/files/file_rollback?download=1',
              'deleteToken': 'tok_rb',
              'createdAt': '2026-12-27T08:00:00Z',
              'expiresAt': '2026-12-30T08:00:00Z',
            }),
            201,
          );
        }
        if (req.method == 'POST' && req.url.path == '/api/share') {
          return http.Response(jsonEncode({'message': 'server error'}), 500);
        }
        if (req.method == 'DELETE' &&
            req.url.path == '/api/share/files/file_rollback') {
          revokedFileId = 'file_rollback';
          return http.Response(jsonEncode({'ok': true}), 200);
        }
        return http.Response('not found', 404);
      }),
    );

    await expectLater(
      () => failService.createShareWithOnlineFiles(
        project,
        resolveFileBytes: (_) async => Uint8List.fromList([1, 2, 3, 4]),
      ),
      throwsA(isA<ShareRelayException>()),
    );
    expect(revokedFileId, 'file_rollback');
  });

  test('previewFileBytesCommon 支持文本、DOCX、PPTX 与 PDF 提示', () {
    final md = previewFileBytesCommon(
      bytes: Uint8List.fromList(utf8.encode('# 标题\n正文内容')),
      fileName: 'note.md',
    );
    expect(md.status, FilePreviewStatus.readyText);
    expect(md.textContent, contains('正文内容'));

    final docx = Archive()
      ..addFile(
        ArchiveFile.string(
          'word/document.xml',
          '<w:document><w:body><w:p><w:r><w:t>在线 DOCX 测试</w:t></w:r></w:p></w:body></w:document>',
        ),
      );
    final docxRes = previewFileBytesCommon(
      bytes: Uint8List.fromList(ZipEncoder().encode(docx)),
      fileName: 'doc.docx',
    );
    expect(docxRes.status, FilePreviewStatus.readyText);
    expect(docxRes.textContent, contains('在线 DOCX 测试'));

    final pptx = Archive()
      ..addFile(
        ArchiveFile.string(
          'ppt/slides/slide1.xml',
          '<p:sld><a:p><a:r><a:t>封面标题</a:t></a:r></a:p><a:p><a:r><a:t>要点一</a:t></a:r></a:p></p:sld>',
        ),
      );
    final pptxRes = previewFileBytesCommon(
      bytes: Uint8List.fromList(ZipEncoder().encode(pptx)),
      fileName: 'deck.pptx',
    );
    expect(pptxRes.status, FilePreviewStatus.readySlideOutline);
    expect(pptxRes.slideTitle, '封面标题');

    final pdfRes = previewFileBytesCommon(
      bytes: Uint8List.fromList(utf8.encode('%PDF-1.4')),
      fileName: 'spec.pdf',
    );
    expect(pdfRes.status, FilePreviewStatus.unsupported);
    expect(pdfRes.message, contains('浏览器'));
  });

  testWidgets('InspectorDetailsTab 文件节点「允许在线查看」开关与操作按钮联动',
      (tester) async {
    final ctrl = MindMapController(
      storage: _MemStorage(),
      persistAppearance: false,
      enableLocalBridge: false,
    );
    await ctrl.initialize();
    addTearDown(ctrl.dispose);

    final rootId = ctrl.activeProject!.rootNodeId;
    final fileNodeId = ctrl.addRichNode(
      parentId: rootId,
      kind: NodeKind.file,
      title: '设计规范.pdf',
      payload: NodePayload(
        fileRef: const AttachmentRef(
          id: 'ref_design',
          name: '设计规范.pdf',
          mimeType: 'application/pdf',
        ),
        fileSizeBytes: 2048,
      ),
    )!;

    final aether = AppTheme.aetherData(
      brightness: Brightness.light,
      seedColor: AppTheme.defaultSeed,
      density: AetherDensity.standard,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.enhanceMaterialTheme(aether.toThemeData()),
        home: AetherTheme(
          data: aether,
          child: AetherOverlayHost(
            child: Scaffold(
              body: SizedBox(
                width: 320,
                height: 800,
                child: ListenableBuilder(
                  listenable: ctrl,
                  builder: (_, _) => InspectorDetailsTab(
                    controller: ctrl,
                    node: ctrl.activeProject!.nodes[fileNodeId]!,
                    onOpenMcpSettings: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('file_online_viewable_switch')), findsOneWidget);
    expect(find.byKey(const ValueKey('file_upload_relay_btn')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('file_online_viewable_switch')));
    await tester.pumpAndSettle();

    expect(
      ctrl.activeProject!.nodes[fileNodeId]!.payload?.onlineViewable,
      isTrue,
    );
    expect(find.byKey(const ValueKey('file_upload_relay_btn')), findsOneWidget);

    // 写入在线链接后应显示「浏览器打开」与「复制在线链接」按钮
    final currentPayload = ctrl.activeProject!.nodes[fileNodeId]!.payload!;
    ctrl.updateNodePayload(
      fileNodeId,
      currentPayload.copyWith(
        onlineViewUrl: 'https://exmind.hljup.cn/api/share/files/demo_id',
        remoteFileId: 'demo_id',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('file_open_online_btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('file_copy_online_url_btn')), findsOneWidget);
  });

  group('OnlineFileService SSRF 与重定向防护测试', () {
    setUp(() {
      OnlineFileService.instance.clearCaches();
    });

    test('拦截 localhost、回环、私网、元数据及 IPv4 映射 IPv6 地址且不发起出站请求', () async {
      final blockedUrls = <String>[
        'http://localhost/secret.pdf',
        'http://localhost./secret.pdf',
        'http://api.localhost./secret.pdf',
        'http://127.0.0.1:47831/secret.pdf',
        'http://[::1]/secret.pdf',
        'http://[::ffff:127.0.0.1]/secret.pdf',
        'http://10.0.0.1/internal.pdf',
        'http://192.168.1.1/lan.pdf',
        'http://169.254.169.254/latest/meta-data/',
      ];

      var outboundCalls = 0;
      final client = MockClient((req) async {
        outboundCalls++;
        return http.Response.bytes(
          utf8.encode('should-not-be-fetched'),
          200,
          headers: const {'content-type': 'application/pdf'},
        );
      });

      for (final url in blockedUrls) {
        expect(
          OnlineFileService.isSafeHttpUrl(url),
          isFalse,
          reason: 'isSafeHttpUrl should reject $url',
        );
        final bytes = await OnlineFileService.instance.fetchRemoteFileBytes(
          payload: NodePayload(
            fileRef: const AttachmentRef(id: 'f_ssrf', name: 'doc.pdf'),
            onlineDownloadUrl: url,
          ),
          httpClient: client,
          allowGitHubFallback: false,
        );
        expect(bytes, isNull, reason: 'fetchRemoteFileBytes should reject $url');
      }
      expect(outboundCalls, 0);
    });

    test('拦截外网 302 重定向到回环/私网/元数据地址，并强制禁用自动重定向', () async {
      final redirectTargets = <String>[
        'http://127.0.0.1:47831/health',
        'http://localhost./secret',
        'http://[::1]/secret',
        'http://[::ffff:127.0.0.1]/secret',
        'http://10.0.0.1/internal',
        'http://192.168.1.1/lan',
        'http://169.254.169.254/latest/meta-data/',
        'file:///etc/passwd',
      ];

      for (var i = 0; i < redirectTargets.length; i++) {
        final target = redirectTargets[i];
        final requestedUris = <Uri>[];
        final client = MockClient((req) async {
          expect(req.followRedirects, isFalse);
          requestedUris.add(req.url);
          if (req.url.host == '93.184.216.34') {
            return http.Response(
              '',
              302,
              headers: {'location': target},
            );
          }
          return http.Response.bytes(
            utf8.encode('leaked-secret'),
            200,
            headers: const {'content-type': 'application/octet-stream'},
          );
        });

        final bytes = await OnlineFileService.instance.fetchRemoteFileBytes(
          payload: NodePayload(
            fileRef: AttachmentRef(id: 'f_redir_$i', name: 'doc.pdf'),
            onlineDownloadUrl: 'https://93.184.216.34/redirect/$i',
          ),
          httpClient: client,
          allowGitHubFallback: false,
        );

        expect(
          bytes,
          isNull,
          reason: 'redirect to $target must be blocked',
        );
        expect(
          requestedUris,
          hasLength(1),
          reason: 'must not follow redirect to blocked target $target',
        );
        expect(requestedUris.single.host, '93.184.216.34');
      }
    });

    test('超过最大 3 次重定向跳数时拒绝拉取', () async {
      var calls = 0;
      final client = MockClient((req) async {
        calls++;
        return http.Response(
          '',
          302,
          headers: {'location': 'https://93.184.216.34/hop/$calls'},
        );
      });

      final bytes = await OnlineFileService.instance.fetchRemoteFileBytes(
        payload: NodePayload(
          fileRef: const AttachmentRef(id: 'f_loop', name: 'doc.pdf'),
          onlineDownloadUrl: 'https://93.184.216.34/hop/0',
        ),
        httpClient: client,
        allowGitHubFallback: false,
      );

      expect(bytes, isNull);
      expect(calls, 4); // 初始请求 + 3 次重定向跳数上限
    });

    test('正常放行公网直链与公网合法重定向，并支持注入自定义校验器', () async {
      final expectedBytes = Uint8List.fromList(utf8.encode('%PDF-1.7 public ok'));
      final client = MockClient((req) async {
        expect(req.followRedirects, isFalse);
        if (req.url.toString() == 'https://93.184.216.34/start.pdf') {
          return http.Response(
            '',
            302,
            headers: const {'location': '/final.pdf'},
          );
        }
        if (req.url.toString() == 'https://93.184.216.34/final.pdf') {
          return http.Response.bytes(
            expectedBytes,
            200,
            headers: const {'content-type': 'application/pdf'},
          );
        }
        if (req.url.toString() ==
            'https://files.example.test/api/share/files/demo') {
          return http.Response.bytes(
            expectedBytes,
            200,
            headers: const {'content-type': 'application/pdf'},
          );
        }
        return http.Response('not found', 404);
      });

      final directResult = await OnlineFileService.instance.fetchRemoteFileBytes(
        payload: NodePayload(
          fileRef: const AttachmentRef(id: 'f_pub_1', name: 'doc.pdf'),
          onlineDownloadUrl: 'https://93.184.216.34/start.pdf',
        ),
        httpClient: client,
        allowGitHubFallback: false,
      );
      expect(directResult, expectedBytes);

      final customValidatedResult =
          await OnlineFileService.instance.fetchRemoteFileBytes(
        payload: NodePayload(
          fileRef: const AttachmentRef(id: 'f_pub_2', name: 'doc.pdf'),
          onlineViewUrl: 'https://files.example.test/api/share/files/demo',
        ),
        httpClient: client,
        uriValidator: (uri) async => SsrfGuard.validateHttpUriSync(uri),
        allowGitHubFallback: false,
      );
      expect(customValidatedResult, expectedBytes);
    });

    test('流式响应超过 maxOnlineFileBytes 时提前截断拒绝且不无限缓冲', () async {
      var chunksYielded = 0;
      final client = MockClient.streaming((req, bodyStream) async {
        Stream<List<int>> oversizedStream() async* {
          final oneMb = Uint8List(1024 * 1024);
          for (var i = 0; i < 30; i++) {
            chunksYielded++;
            yield oneMb;
          }
        }

        return http.StreamedResponse(
          oversizedStream(),
          200,
          headers: const {'content-type': 'application/pdf'},
        );
      });

      final bytes = await OnlineFileService.instance.fetchRemoteFileBytes(
        payload: NodePayload(
          fileRef: const AttachmentRef(id: 'f_big', name: 'huge.pdf'),
          onlineDownloadUrl: 'https://93.184.216.34/huge.pdf',
        ),
        httpClient: client,
        allowGitHubFallback: false,
      );

      expect(bytes, isNull);
      // 20MB 上限在第 21 个 1MB 块到达时即刻中止流，不会读完 30 个块
      expect(chunksYielded, lessThan(25));
    });

    test('拒绝包含 userInfo 的 URL 及 IPv4 兼容、NAT64、6to4 IPv6 地址，并放行公网 IPv6', () {
      const blockedUrls = <String>[
        'https://user:pass@93.184.216.34/doc.pdf',
        'https://user@93.184.216.34/doc.pdf',
        'https://example.com@127.0.0.1/doc.pdf',
        'http://[::127.0.0.1]/doc.pdf',
        'http://[::169.254.169.254]/latest/meta-data/',
        'http://[::93.184.216.34]/doc.pdf',
        'http://[64:ff9b::127.0.0.1]/doc.pdf',
        'http://[64:ff9b::93.184.216.34]/doc.pdf',
        'http://[2002:7f00:0001::1]/doc.pdf',
        'http://[2002:5db8:d822::1]/doc.pdf',
      ];
      for (final url in blockedUrls) {
        final uri = Uri.parse(url);
        expect(
          SsrfGuard.validateHttpUriSync(uri),
          isNotNull,
          reason: 'validateHttpUriSync should reject $url',
        );
        expect(
          OnlineFileService.isSafeHttpUrl(url),
          isFalse,
          reason: 'isSafeHttpUrl should reject $url',
        );
      }

      const publicIpv6 = 'https://[2606:2800:220:1:248:1893:25c8:1946]/doc.pdf';
      expect(SsrfGuard.validateHttpUriSync(Uri.parse(publicIpv6)), isNull);
      expect(OnlineFileService.isSafeHttpUrl(publicIpv6), isTrue);
    });
  });
}
