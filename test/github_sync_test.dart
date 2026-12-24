import 'dart:convert';

import 'package:exmind/main.dart';
import 'package:exmind/models/github_sync_config.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/services/github_oauth_helper.dart';
import 'package:exmind/services/github_sync_service.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'test_finders.dart';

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

void main() {
  group('M7 GitHub 私有库同步与 SHA 冲突检测测试', () {
    test('支持仓库连通性校验、首次推送、SHA 冲突拦截、强制覆盖及全量拉取', () async {
      final remoteFiles = <String, ({String sha, String contentJson})>{};
      var shaCounter = 1;

      final mockClient = MockClient((request) async {
        final auth = request.headers['Authorization'] ?? '';
        if (auth != 'Bearer ghp_valid_token') {
          return http.Response('{"message":"Bad credentials"}', 401);
        }

        final path = request.url.path;
        if (request.method == 'GET' && path == '/repos/alice/exmind-vault') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'full_name': 'alice/exmind-vault',
              'private': true,
              'permissions': <String, bool>{'push': true},
            }),
            200,
          );
        }

        if (request.method == 'GET' &&
            path == '/repos/alice/exmind-vault/contents/exmind-data/projects') {
          final list = remoteFiles.keys
              .map((filePath) => <String, dynamic>{
                    'name': filePath.split('/').last,
                    'path': filePath,
                    'sha': remoteFiles[filePath]!.sha,
                  })
              .toList();
          return http.Response(jsonEncode(list), 200);
        }

        const prefix = '/repos/alice/exmind-vault/contents/';
        if (path.startsWith(prefix)) {
          final relPath = Uri.decodeComponent(path.substring(prefix.length));
          if (request.method == 'GET') {
            final entry = remoteFiles[relPath];
            if (entry == null) {
              return http.Response('{"message":"Not Found"}', 404);
            }
            return http.Response(
              jsonEncode(<String, dynamic>{
                'sha': entry.sha,
                'content': base64Encode(utf8.encode(entry.contentJson)),
              }),
              200,
            );
          }
          if (request.method == 'PUT') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            final decodedContent =
                utf8.decode(base64Decode(body['content'] as String));
            final newSha = 'sha_${shaCounter++}';
            remoteFiles[relPath] = (sha: newSha, contentJson: decodedContent);
            return http.Response(
              jsonEncode(<String, dynamic>{
                'content': <String, dynamic>{'sha': newSha},
              }),
              200,
            );
          }
        }
        return http.Response('Not Found', 404);
      });

      final service = GitHubSyncService(client: mockClient);
      final storage = _MemStorage();
      final ctrl = MindMapController(
        storage: storage,
        githubSyncService: service,
        persistAppearance: false,
      );
      await ctrl.initialize();

      // 1. 无效 Token 校验报错
      ctrl.updateGitHubSyncConfig(
        const GitHubSyncConfig(
          enabled: true,
          owner: 'alice',
          repo: 'exmind-vault',
          token: 'ghp_wrong',
        ),
      );
      await expectLater(ctrl.testGitHubSyncConnection(), throwsException);

      // 2. 合法 Token 测试连接通过
      ctrl.updateGitHubSyncConfig(
        ctrl.githubSyncConfig.copyWith(token: 'ghp_valid_token'),
      );
      final connMsg = await ctrl.testGitHubSyncConnection();
      expect(connMsg, contains('私有库'));

      // 3. 首次推送当前项目成功并记录 SHA
      final firstPush = await ctrl.pushActiveProjectToGitHub();
      expect(firstPush.outcome, GitHubPushOutcome.synced);
      final projectId = ctrl.activeProject!.id;
      expect(ctrl.githubSyncConfig.remoteShas[projectId], 'sha_1');

      // 4. 模拟另一台电脑修改了远端文件（远端 SHA 变为 sha_remote_other）
      final remoteCopy = ctrl.activeProject!.copyWith(name: '云端更新版');
      remoteFiles['exmind-data/projects/$projectId.json'] = (
        sha: 'sha_remote_other',
        contentJson: jsonEncode(remoteCopy.toJson()),
      );

      // 本地再次推送时自动拦截冲突，不盲目覆盖
      final conflictRes = await ctrl.pushActiveProjectToGitHub();
      expect(conflictRes.outcome, GitHubPushOutcome.conflict);
      expect(ctrl.hasPendingSyncConflict, true);
      expect(ctrl.pendingSyncConflict?.remoteProject?.name, '云端更新版');

      // 选择强制覆盖云端 -> 冲突解除，SHA 更新
      final forceRes =
          await ctrl.pushActiveProjectToGitHub(forceOverwrite: true);
      expect(forceRes.outcome, GitHubPushOutcome.synced);
      expect(ctrl.hasPendingSyncConflict, false);

      // 5. 模拟云端多出一个新项目，执行全量拉取成功合并入本地
      final cloudOnly = MindMapProject.createEmpty(
        id: 'proj_cloud_new',
        name: '云端新建项目',
      );
      remoteFiles['exmind-data/projects/proj_cloud_new.json'] = (
        sha: 'sha_cloud_new',
        contentJson: jsonEncode(cloudOnly.toJson()),
      );
      final pulledCount = await ctrl.pullProjectsFromGitHub();
      expect(pulledCount, 2);
      expect(
        ctrl.projects.any((p) => p.id == 'proj_cloud_new'),
        true,
      );
      ctrl.dispose();
    });
  });

  testWidgets('M7 设置浮层「云端同步」导航分组正常切换且零溢出', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ExMindApp(storage: _MemStorage()));
    await tester.pumpAndSettle();

    // 打开设置页
    await tester.tap(findExMindTooltip('外观与光影设置'));
    await tester.pumpAndSettle();

    // 点击左侧「云端同步」分类
    expect(find.byKey(const ValueKey('settings_nav_cloud_sync')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('settings_nav_cloud_sync')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('settings_section_cloud_sync')), findsOneWidget);
    expect(find.byKey(const ValueKey('gh_oauth_login_btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('gh_owner_input')), findsOneWidget);
    expect(find.byKey(const ValueKey('gh_repo_input')), findsOneWidget);
    expect(find.byKey(const ValueKey('gh_token_input')), findsOneWidget);
    expect(find.byKey(const ValueKey('gh_test_btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('gh_push_btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('gh_pull_btn')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('GitHub OAuth Device Flow 授权、自动创建私有同步库与首次推送闭环', () async {
    var pollCount = 0;
    var repoCreatedCalled = false;
    var pushedToNewRepo = false;

    final mockClient = MockClient((req) async {
      final path = req.url.path;
      if (req.method == 'POST' && path == '/login/device/code') {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'device_code': 'dev_code_123',
            'user_code': 'ABCD-1234',
            'verification_uri': 'https://github.com/login/device',
            'expires_in': 900,
            'interval': 5,
          }),
          200,
        );
      }
      if (req.method == 'POST' && path == '/login/oauth/access_token') {
        pollCount++;
        if (pollCount == 1) {
          return http.Response(
            jsonEncode(<String, dynamic>{'error': 'authorization_pending'}),
            200,
          );
        }
        return http.Response(
          jsonEncode(<String, dynamic>{'access_token': 'gho_oauth_token_999'}),
          200,
        );
      }
      if (req.method == 'GET' && path == '/user') {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'login': 'Zsdhak1',
            'name': 'ExMind User',
            'avatar_url': 'https://avatars.githubusercontent.com/u/1',
          }),
          200,
        );
      }
      if (req.method == 'GET' && path == '/repos/Zsdhak1/exmind-vault') {
        return http.Response('{"message":"Not Found"}', 404);
      }
      if (req.method == 'POST' && path == '/user/repos') {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        expect(body['name'], 'exmind-vault');
        expect(body['private'], true);
        expect(body['auto_init'], true);
        repoCreatedCalled = true;
        return http.Response(
          jsonEncode(<String, dynamic>{
            'name': 'exmind-vault',
            'full_name': 'Zsdhak1/exmind-vault',
            'private': true,
            'default_branch': 'main',
            'owner': <String, dynamic>{'login': 'Zsdhak1'},
          }),
          201,
        );
      }
      if (req.method == 'GET' &&
          path.startsWith('/repos/Zsdhak1/exmind-vault/contents/')) {
        return http.Response('{"message":"Not Found"}', 404);
      }
      if (req.method == 'PUT' &&
          path.startsWith('/repos/Zsdhak1/exmind-vault/contents/')) {
        pushedToNewRepo = true;
        return http.Response(
          jsonEncode(<String, dynamic>{
            'content': <String, dynamic>{'sha': 'sha_initial_1'},
          }),
          201,
        );
      }
      return http.Response('not mocked: ${req.method} ${req.url}', 500);
    });

    final storage = _MemStorage();
    final ctrl = MindMapController(
      storage: storage,
      githubSyncService: GitHubSyncService(client: mockClient),
      persistAppearance: false,
      enableLocalBridge: false,
    );
    await ctrl.initialize();

    final device = await ctrl.requestGitHubDeviceCode('Ov23liTestClientId');
    expect(device.userCode, 'ABCD-1234');

    final poll1 = await ctrl.pollGitHubDeviceToken(
      clientId: 'Ov23liTestClientId',
      deviceCode: device.deviceCode,
    );
    expect(poll1.status, GitHubDevicePollStatus.pending);

    final poll2 = await ctrl.pollGitHubDeviceToken(
      clientId: 'Ov23liTestClientId',
      deviceCode: device.deviceCode,
    );
    expect(poll2.status, GitHubDevicePollStatus.authorized);
    expect(poll2.accessToken, 'gho_oauth_token_999');

    final summary = await ctrl.completeGitHubLoginAndSetupRepo(
      token: poll2.accessToken!,
      authMethod: 'oauth',
      oauthClientId: 'Ov23liTestClientId',
    );
    expect(repoCreatedCalled, true);
    expect(pushedToNewRepo, true);
    expect(summary.accountLogin, 'Zsdhak1');
    expect(summary.repoFullName, 'Zsdhak1/exmind-vault');
    expect(summary.repoCreated, true);
    expect(ctrl.githubSyncConfig.enabled, true);
    expect(ctrl.githubSyncConfig.authMethod, 'oauth');

    ctrl.signOutGitHubSync();
    expect(ctrl.githubSyncConfig.enabled, false);
    expect(ctrl.githubSyncConfig.token, isEmpty);
    expect(ctrl.githubSyncConfig.oauthClientId, 'Ov23liTestClientId');
    ctrl.dispose();
  });

  testWidgets('顶栏 GitHub 同步状态胶囊未登录时点击直接弹出 OAuth 登录向导', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(ExMindApp(storage: _MemStorage()));
    await tester.pumpAndSettle();

    final syncBtn = find.byKey(const ValueKey('topbar_github_sync_btn'));
    expect(syncBtn, findsOneWidget);
    await tester.tap(syncBtn);
    await tester.pumpAndSettle();

    expect(find.text('登录 GitHub 并自动配置私有库'), findsOneWidget);
    expect(find.byKey(const ValueKey('gh_auth_repo_name_input')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('Web OAuth 基地址解析与服务端健康探测', () async {
    final sameOrigin = GitHubOAuthHelper.resolveWebOAuthBaseUri(
      currentOrigin: 'https://exmind.hljup.cn',
    );
    expect(sameOrigin.toString(), 'https://exmind.hljup.cn');

    final overrideUri = GitHubOAuthHelper.resolveWebOAuthBaseUri(
      currentOrigin: 'http://127.0.0.1:8765',
      overrideBaseUrl: 'https://exmind.hljup.cn/some/path',
    );
    expect(overrideUri.toString(), 'https://exmind.hljup.cn');

    expect(
      GitHubOAuthHelper.resolveWebOAuthBaseUri(
        currentOrigin: 'javascript:alert(1)',
      ),
      isNull,
    );

    final mockClient = MockClient((req) async {
      expect(req.url.toString(), 'https://exmind.hljup.cn/auth/github/health');
      return http.Response(
        jsonEncode(<String, dynamic>{
          'ok': true,
          'configured': true,
          'loginUrl': 'https://exmind.hljup.cn/auth/github/login',
          'callbackUrl': 'https://exmind.hljup.cn/auth/github/callback',
        }),
        200,
      );
    });
    final status = await GitHubOAuthHelper.instance.checkWebOAuthServer(
      Uri.parse('https://exmind.hljup.cn'),
      client: mockClient,
    );
    expect(status.reachable, true);
    expect(status.configured, true);
    expect(status.callbackUrl, 'https://exmind.hljup.cn/auth/github/callback');
  });
}
