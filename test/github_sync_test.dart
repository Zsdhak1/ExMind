import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/github_sync_config.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/models/sync_conflict_diff.dart';
import 'package:exmind/services/github_oauth_helper.dart';
import 'package:exmind/services/github_sync_service.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/local_storage_io.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/github_auth_dialog.dart';
import 'package:exmind/ui/settings_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'test_finders.dart';

class _FakeAndroidOAuthHelper extends GitHubOAuthHelper {
  final StreamController<Uri> callbackController =
      StreamController<Uri>.broadcast();
  final List<Uri> openedUrls = <Uri>[];

  @override
  bool get supportsDeviceFlow => true;

  @override
  bool get supportsWebOAuthPopup => false;

  @override
  bool get supportsNativeBrowserOAuth => true;

  @override
  bool get isMobilePlatform => true;

  @override
  String get webOrigin => '';

  @override
  bool get supportsSystemBrowser => true;

  @override
  Stream<Uri> get nativeOAuthCallbackUris => callbackController.stream;

  @override
  Future<bool> openUrlInBrowser(Uri uri) async {
    openedUrls.add(uri);
    return true;
  }

  @override
  Future<String?> startWebOAuthPopup({
    required Uri loginUri,
    required String expectedOrigin,
    required String nonce,
    Duration timeout = const Duration(minutes: 5),
  }) async =>
      null;

  @override
  void cancelWebOAuthPopup() {}

  @override
  Future<bool> isGhCliAvailable() async => false;

  @override
  Future<String?> readGhCliToken() async => null;

  @override
  Future<GhCliWebLoginSession?> startGhCliWebLogin({
    required void Function(String userCode, String verificationUri) onCodeReady,
    void Function(String statusLine)? onStatus,
  }) async =>
      null;

  Future<void> dispose() => callbackController.close();
}

class _MemStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> projects = <String, MindMapProject>{};
  final List<String> savedProjectIds = <String>[];
  final List<String> loadedProjectIds = <String>[];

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
  Future<MindMapProject?> loadProject(String projectId) async {
    loadedProjectIds.add(projectId);
    return projects[projectId];
  }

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
    savedProjectIds.add(project.id);
    projects[project.id] = project;
  }
}

class _LightExistenceMemStorage extends _MemStorage
    implements ProjectExistenceStorage {
  final List<String> projectExistsCallIds = <String>[];

  @override
  Future<bool> projectExists(String projectId) async {
    projectExistsCallIds.add(projectId);
    return projects.containsKey(projectId);
  }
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
            final existing = remoteFiles[relPath];
            final providedSha = body['sha']?.toString();
            if (existing != null && providedSha != existing.sha) {
              return http.Response('{"message":"Conflict"}', 409);
            }
            if (existing == null &&
                providedSha != null &&
                providedSha.isNotEmpty) {
              return http.Response('{"message":"Conflict"}', 409);
            }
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
          'nativeSupported': true,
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
    expect(status.nativeSupported, true);
    expect(status.callbackUrl, 'https://exmind.hljup.cn/auth/github/callback');
  });

  test('Android 原生一键浏览器 OAuth 会话：发起 -> 打开浏览器 -> Deep Link 即时触发领取 Token',
      () async {
    final helper = _FakeAndroidOAuthHelper();
    addTearDown(helper.dispose);

    var pollCount = 0;
    final mockClient = MockClient((req) async {
      if (req.method == 'POST' && req.url.path == '/auth/github/native/v2/start') {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        expect(body['platform'], 'android');
        return http.Response(
          jsonEncode(<String, dynamic>{
            'ok': true,
            'sessionId': 'sess_android_0001_abcdefgh',
            'pollSecret': 'sec_android_xyz_1234567890',
            'userCode': 'A3K9-7M2Q',
            'verificationUrl':
                'https://exmind.hljup.cn/auth/github/native/verify',
            'expiresIn': 300,
            'pollIntervalMs': 5000,
          }),
          201,
        );
      }
      if (req.method == 'POST' && req.url.path == '/auth/github/native/poll') {
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        expect(body['sessionId'], 'sess_android_0001_abcdefgh');
        expect(body['pollSecret'], 'sec_android_xyz_1234567890');
        pollCount++;
        if (pollCount == 1) {
          return http.Response(
            jsonEncode(<String, dynamic>{'ok': true, 'status': 'pending'}),
            200,
          );
        }
        return http.Response(
          jsonEncode(<String, dynamic>{
            'ok': true,
            'status': 'authorized',
            'accessToken': 'gho_android_oneclick_token_777',
          }),
          200,
        );
      }
      return http.Response('not found', 404);
    });

    final session = await helper.startNativeBrowserOAuth(
      baseUri: Uri.parse('https://exmind.hljup.cn'),
      client: mockClient,
      pollIntervalOverride: const Duration(seconds: 30),
    );
    expect(session.userCode, 'A3K9-7M2Q');
    expect(
      session.verificationUri.toString(),
      'https://exmind.hljup.cn/auth/github/native/verify',
    );
    expect(helper.openedUrls, isEmpty);

    await helper.openUrlInBrowser(session.verificationUri);
    expect(helper.openedUrls.length, 1);
    expect(
      helper.openedUrls.single.toString(),
      'https://exmind.hljup.cn/auth/github/native/verify',
    );

    // 第一次切回前台触发一次 pending，随后 Deep Link 回调立即领取成功（无需等 30s 定时器）
    session.triggerImmediatePoll();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    helper.callbackController.add(
      Uri.parse(
        'exmind://auth/github/callback?session=sess_android_0001_abcdefgh&ok=1',
      ),
    );

    final token = await session.tokenFuture.timeout(const Duration(seconds: 2));
    expect(token, 'gho_android_oneclick_token_777');
    expect(pollCount, 2);
  });

  testWidgets('Android 端 GitHub 登录弹窗直接显示一键 OAuth 按钮并完成自动建库', (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 860));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final helper = _FakeAndroidOAuthHelper();
    addTearDown(helper.dispose);

    final oauthHttpClient = MockClient((req) async {
      if (req.method == 'GET' && req.url.path == '/auth/github/health') {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'ok': true,
            'configured': true,
            'nativeSupported': true,
            'loginUrl': 'https://exmind.hljup.cn/auth/github/login',
            'callbackUrl': 'https://exmind.hljup.cn/auth/github/callback',
          }),
          200,
        );
      }
      if (req.method == 'POST' && req.url.path == '/auth/github/native/v2/start') {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'ok': true,
            'sessionId': 'sess_widget_android_123456',
            'pollSecret': 'sec_widget_android_abcdef',
            'userCode': 'B7P4-9X2M',
            'verificationUrl':
                'https://exmind.hljup.cn/auth/github/native/verify',
            'expiresIn': 300,
            'pollIntervalMs': 1200,
          }),
          201,
        );
      }
      if (req.method == 'POST' && req.url.path == '/auth/github/native/poll') {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'ok': true,
            'status': 'authorized',
            'accessToken': 'gho_android_widget_token_888',
          }),
          200,
        );
      }
      return http.Response('not found', 404);
    });

    final githubApiClient = MockClient((req) async {
      if (req.method == 'GET' && req.url.path == '/user') {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'login': 'AndroidUser',
            'name': 'Android User',
          }),
          200,
        );
      }
      if (req.method == 'GET' &&
          req.url.path == '/repos/AndroidUser/exmind-vault') {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'name': 'exmind-vault',
            'full_name': 'AndroidUser/exmind-vault',
            'private': true,
            'default_branch': 'main',
            'owner': <String, dynamic>{'login': 'AndroidUser'},
          }),
          200,
        );
      }
      if (req.method == 'GET' &&
          req.url.path.startsWith('/repos/AndroidUser/exmind-vault/contents/')) {
        return http.Response('{"message":"Not Found"}', 404);
      }
      if (req.method == 'PUT' &&
          req.url.path.startsWith('/repos/AndroidUser/exmind-vault/contents/')) {
        return http.Response(
          jsonEncode(<String, dynamic>{
            'content': <String, dynamic>{'sha': 'sha_android_1'},
          }),
          201,
        );
      }
      return http.Response('not mocked: ${req.method} ${req.url}', 500);
    });

    final ctrl = MindMapController(
      storage: _MemStorage(),
      githubSyncService: GitHubSyncService(client: githubApiClient),
      persistAppearance: false,
      enableLocalBridge: false,
    );
    await ctrl.initialize();
    addTearDown(ctrl.dispose);

    final aether = AppTheme.aetherData(brightness: Brightness.light);
    final material = AppTheme.enhanceMaterialTheme(aether.toThemeData());

    GitHubSetupSummary? dialogResult;
    await tester.pumpWidget(
      MaterialApp(
        theme: material,
        home: AetherTheme(
          data: aether,
          child: AetherOverlayHost(
            child: Scaffold(
              body: Builder(
                builder: (ctx) => AetherButton(
                  key: const ValueKey('open_android_oauth_btn'),
                  label: '打开登录',
                  onPressed: () async {
                    dialogResult = await showGitHubAuthDialog(
                      ctx,
                      controller: ctrl,
                      oauthHelper: helper,
                      httpClient: oauthHttpClient,
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('open_android_oauth_btn')));
    await tester.pumpAndSettle();

    // 无需填写任何 Client ID，直接展示可点击的「用 GitHub 账号一键登录」按钮
    final loginBtn = find.byKey(const ValueKey('gh_native_oauth_login_btn'));
    expect(loginBtn, findsOneWidget);

    await tester.tap(loginBtn);
    await tester.pump();
    expect(find.byKey(const ValueKey('gh_native_oauth_user_code')), findsOneWidget);
    expect(find.text('B7P4-9X2M'), findsOneWidget);
    expect(helper.openedUrls, isEmpty);

    final copyCodeBtn =
        find.byKey(const ValueKey('gh_native_oauth_copy_code_btn'));
    expect(copyCodeBtn, findsOneWidget);
    expect(find.text('复制授权码'), findsOneWidget);
    await tester.tap(copyCodeBtn);
    await tester.pump();
    expect(find.text('已复制'), findsOneWidget);

    final openBrowserBtn =
        find.byKey(const ValueKey('gh_native_oauth_open_browser_btn'));
    expect(openBrowserBtn, findsOneWidget);
    await tester.tap(openBrowserBtn);
    await tester.pump();
    expect(helper.openedUrls.length, 1);
    expect(
      helper.openedUrls.single.toString(),
      'https://exmind.hljup.cn/auth/github/native/verify',
    );

    // 模拟浏览器通过 exmind:// Deep Link 返回并触发即时领取
    helper.callbackController.add(
      Uri.parse(
        'exmind://auth/github/callback?session=sess_widget_android_123456&ok=1',
      ),
    );
    await tester.pumpAndSettle();

    expect(dialogResult, isNotNull);
    expect(dialogResult!.accountLogin, 'AndroidUser');
    expect(ctrl.githubSyncConfig.enabled, true);
    expect(ctrl.githubSyncConfig.authMethod, 'oauth');
    expect(ctrl.githubSyncConfig.token, 'gho_android_widget_token_888');
    expect(tester.takeException(), isNull);
  });

  group('GitHub Sync 回归测试 (#7)', () {
    test('>1 MB /contents/ 空 content 自动回退 /git/blobs/<sha>', () async {
      final largeProject = MindMapProject.createEmpty(
        id: 'proj_big',
        name: '超大导图项目',
      );
      final blobB64 = base64Encode(utf8.encode(jsonEncode(largeProject.toJson())));
      var blobFetchCount = 0;

      final mockClient = MockClient((req) async {
        final path = req.url.path;
        if (req.method == 'GET' &&
            path == '/repos/alice/exmind-vault/contents/exmind-data/projects') {
          return http.Response(
            jsonEncode(<Map<String, dynamic>>[
              <String, dynamic>{
                'name': 'proj_big.json',
                'path': 'exmind-data/projects/proj_big.json',
                'sha': 'sha_big_1',
              },
            ]),
            200,
          );
        }
        if (req.method == 'GET' &&
            path ==
                '/repos/alice/exmind-vault/contents/exmind-data/projects/proj_big.json') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'sha': 'sha_big_1',
              'content': '',
            }),
            200,
          );
        }
        if (req.method == 'GET' &&
            path == '/repos/alice/exmind-vault/git/blobs/sha_big_1') {
          blobFetchCount++;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'sha': 'sha_big_1',
              'encoding': 'base64',
              'content': '$blobB64\n',
            }),
            200,
          );
        }
        if (req.method == 'PUT' &&
            path ==
                '/repos/alice/exmind-vault/contents/exmind-data/projects/proj_big.json') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          if (body['sha'] != 'sha_big_1') {
            return http.Response('{"message":"Conflict"}', 409);
          }
          return http.Response(
            jsonEncode(<String, dynamic>{
              'content': <String, dynamic>{'sha': 'sha_big_2'},
            }),
            200,
          );
        }
        return http.Response('Not Found', 404);
      });

      final service = GitHubSyncService(client: mockClient);
      const cfg = GitHubSyncConfig(
        enabled: true,
        owner: 'alice',
        repo: 'exmind-vault',
        token: 'ghp_tok',
      );

      final pulled = await service.pullAllProjects(cfg);
      expect(pulled, hasLength(1));
      expect(pulled.first.project.id, 'proj_big');
      expect(pulled.first.remoteSha, 'sha_big_1');
      expect(blobFetchCount, 1);

      // pushProject 同样支持 >1 MB blob 回退检测冲突
      final conflictRes = await service.pushProject(
        cfg,
        largeProject.copyWith(name: '本地改动'),
        knownRemoteSha: 'sha_old',
      );
      expect(conflictRes.outcome, GitHubPushOutcome.conflict);
      expect(conflictRes.projectId, 'proj_big');
      expect(conflictRes.remoteSha, 'sha_big_1');
      expect(conflictRes.remoteProject?.name, '超大导图项目');
      expect(blobFetchCount, 2);
    });

    test('HTTP 409 重新拉取最新远端 SHA 与项目内容', () async {
      final staleProject = MindMapProject.createEmpty(id: 'proj_c', name: '旧远端');
      final freshProject = MindMapProject.createEmpty(id: 'proj_c', name: '最新远端');
      var getCount = 0;

      final mockClient = MockClient((req) async {
        if (req.method == 'GET' &&
            req.url.path ==
                '/repos/alice/exmind-vault/contents/exmind-data/projects/proj_c.json') {
          getCount++;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'sha': 'sha_fresh_409',
              'content':
                  base64Encode(utf8.encode(jsonEncode(freshProject.toJson()))),
            }),
            200,
          );
        }
        if (req.method == 'PUT') {
          return http.Response('{"message":"Conflict"}', 409);
        }
        return http.Response('Not Found', 404);
      });

      final service = GitHubSyncService(client: mockClient);
      final res = await service.pushProject(
        const GitHubSyncConfig(
          enabled: true,
          owner: 'alice',
          repo: 'exmind-vault',
          token: 'ghp_tok',
        ),
        staleProject.copyWith(name: '本地版本'),
        knownRemoteSha: 'sha_stale_1',
      );
      expect(res.outcome, GitHubPushOutcome.conflict);
      expect(res.projectId, 'proj_c');
      expect(res.remoteSha, 'sha_fresh_409');
      expect(res.remoteProject?.name, '最新远端');
      expect(getCount, 1);
    });

    test('pullProjectsFromGitHub 为未同步的本地冲突项目创建备份副本', () async {
      final storage = _MemStorage();
      final localId = 'proj_shared_default';
      final localProj = MindMapProject.createEmpty(
        id: localId,
        name: '本地定制路线图',
      ).copyWith(updatedAt: DateTime.utc(2026, 12, 26, 1));
      final remoteProj = MindMapProject.createEmpty(
        id: localId,
        name: '云端路线图',
      ).copyWith(updatedAt: DateTime.utc(2026, 12, 26, 2));

      await storage.saveProject(localProj);
      await storage.saveIndex(
        ProjectIndex(
          lastActiveProjectId: localId,
          projects: <ProjectSummary>[
            ProjectSummary(
              id: localId,
              name: localProj.name,
              updatedAt: localProj.updatedAt,
              nodeCount: localProj.nodes.length,
            ),
          ],
        ),
      );

      final mockClient = MockClient((req) async {
        if (req.method == 'GET' &&
            req.url.path == '/repos/alice/exmind-vault/contents/exmind-data/projects') {
          return http.Response(
            jsonEncode(<Map<String, dynamic>>[
              <String, dynamic>{
                'name': '$localId.json',
                'path': 'exmind-data/projects/$localId.json',
                'sha': 'sha_remote_1',
              },
            ]),
            200,
          );
        }
        if (req.method == 'GET' &&
            req.url.path ==
                '/repos/alice/exmind-vault/contents/exmind-data/projects/$localId.json') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'sha': 'sha_remote_1',
              'content': base64Encode(utf8.encode(jsonEncode(remoteProj.toJson()))),
            }),
            200,
          );
        }
        return http.Response('Not Found', 404);
      });

      final ctrl = MindMapController(
        storage: storage,
        githubSyncService: GitHubSyncService(client: mockClient),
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
        ),
      );

      final count = await ctrl.pullProjectsFromGitHub();
      expect(count, 1);
      expect(ctrl.activeProject!.name, '云端路线图');
      expect(ctrl.projects.length, 2);
      expect(
        ctrl.projects.any((p) => p.name == '本地定制路线图（本地备份）'),
        isTrue,
      );
      expect(
        storage.projects.values.any((p) => p.name == '本地定制路线图（本地备份）'),
        isTrue,
      );
    });

    test('跨项目 forceOverwrite 被拦截，不覆盖无关活动项目', () async {
      final storage = _MemStorage();
      var putCalled = false;
      final mockClient = MockClient((req) async {
        if (req.method == 'PUT') {
          putCalled = true;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'content': <String, dynamic>{'sha': 'sha_new'},
            }),
            200,
          );
        }
        if (req.method == 'GET') {
          final remoteA = MindMapProject.createEmpty(id: 'proj_a', name: '云端 A');
          return http.Response(
            jsonEncode(<String, dynamic>{
              'sha': 'sha_conflict_a',
              'content': base64Encode(utf8.encode(jsonEncode(remoteA.toJson()))),
            }),
            200,
          );
        }
        return http.Response('Not Found', 404);
      });

      final ctrl = MindMapController(
        storage: storage,
        githubSyncService: GitHubSyncService(client: mockClient),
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
        ),
      );

      // 在项目 A 上触发冲突
      final conflict = await ctrl.pushActiveProjectToGitHub();
      expect(conflict.outcome, GitHubPushOutcome.conflict);
      expect(conflict.projectId, ctrl.activeProject!.id);

      // 切换到项目 B 并尝试 forceOverwrite -> 必须拒绝
      await ctrl.createProject('项目 B');
      final blocked = await ctrl.pushActiveProjectToGitHub(forceOverwrite: true);
      expect(blocked.outcome, GitHubPushOutcome.failed);
      expect(blocked.message, contains('冲突项目'));
      expect(putCalled, isFalse);
    });
  });

  group('GitHub Sync 增量 SHA 拉取与受控并发测试', () {
    test('20 个项目中 19 个 SHA 未变时仅发 2 次 GET、仅写盘 1 次、返回 20 且保留活动项目撤销栈',
        () async {
      final storage = _MemStorage();
      final remoteFiles = <String, ({String sha, MindMapProject project})>{};
      final initialShas = <String, String>{};
      final summaries = <ProjectSummary>[];

      for (var i = 0; i < 20; i++) {
        final id = 'proj_${i.toString().padLeft(2, '0')}';
        final sha = 'sha_v1_$i';
        final proj = MindMapProject.createEmpty(id: id, name: '项目 $i');
        await storage.saveProject(proj);
        summaries.add(
          ProjectSummary(
            id: id,
            name: proj.name,
            updatedAt: proj.updatedAt,
            nodeCount: proj.nodes.length,
          ),
        );
        initialShas[id] = sha;
        remoteFiles['exmind-data/projects/$id.json'] = (
          sha: sha,
          project: proj,
        );
      }
      await storage.saveIndex(
        ProjectIndex(
          lastActiveProjectId: 'proj_00',
          projects: summaries,
        ),
      );

      // 仅修改第 19 号远端项目
      final changedRemote = MindMapProject.createEmpty(
        id: 'proj_19',
        name: '项目 19（云端已更新）',
      );
      remoteFiles['exmind-data/projects/proj_19.json'] = (
        sha: 'sha_v2_19',
        project: changedRemote,
      );

      final getPaths = <String>[];
      final mockClient = MockClient((req) async {
        if (req.method == 'GET') {
          getPaths.add(req.url.path);
        }
        if (req.method == 'GET' &&
            req.url.path ==
                '/repos/alice/exmind-vault/contents/exmind-data/projects') {
          final list = remoteFiles.entries
              .map(
                (e) => <String, dynamic>{
                  'name': e.key.split('/').last,
                  'path': e.key,
                  'sha': e.value.sha,
                },
              )
              .toList();
          return http.Response(jsonEncode(list), 200);
        }
        const prefix = '/repos/alice/exmind-vault/contents/';
        if (req.method == 'GET' && req.url.path.startsWith(prefix)) {
          final relPath =
              Uri.decodeComponent(req.url.path.substring(prefix.length));
          final entry = remoteFiles[relPath];
          if (entry == null) {
            return http.Response('{"message":"Not Found"}', 404);
          }
          return http.Response(
            jsonEncode(<String, dynamic>{
              'sha': entry.sha,
              'content': base64Encode(
                utf8.encode(jsonEncode(entry.project.toJson())),
              ),
            }),
            200,
          );
        }
        return http.Response('Not Found', 404);
      });

      final ctrl = MindMapController(
        storage: storage,
        githubSyncService: GitHubSyncService(client: mockClient),
        persistAppearance: false,
        enableLocalBridge: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);

      // 在未变动的活动项目上制造撤销历史并落盘，确保拉取时不会清空撤销栈
      ctrl.addChildNode(ctrl.activeProject!.rootNodeId, startEdit: false);
      await ctrl.flushSave(scheduleAutoSync: false);
      expect(ctrl.canUndo, isTrue);

      ctrl.updateGitHubSyncConfig(
        GitHubSyncConfig(
          enabled: true,
          owner: 'alice',
          repo: 'exmind-vault',
          token: 'ghp_tok',
          remoteShas: initialShas,
        ),
      );

      getPaths.clear();
      storage.savedProjectIds.clear();

      final totalCount = await ctrl.pullProjectsFromGitHub();

      expect(totalCount, 20);
      expect(getPaths, hasLength(2));
      expect(
        getPaths.first,
        '/repos/alice/exmind-vault/contents/exmind-data/projects',
      );
      expect(
        getPaths.last,
        '/repos/alice/exmind-vault/contents/exmind-data/projects/proj_19.json',
      );
      expect(storage.savedProjectIds, <String>['proj_19']);
      expect(storage.projects['proj_19']?.name, '项目 19（云端已更新）');
      expect(ctrl.githubSyncConfig.remoteShas['proj_19'], 'sha_v2_19');
      expect(ctrl.canUndo, isTrue);
    });

    test('冷拉取 20 个项目时按上限 6 并发分批拉取并保持确定性顺序', () async {
      final remoteFiles = <String, ({String sha, MindMapProject project})>{};
      final expectedOrder = <String>[];
      for (var i = 0; i < 20; i++) {
        final id = 'proj_${i.toString().padLeft(2, '0')}';
        expectedOrder.add(id);
        remoteFiles['exmind-data/projects/$id.json'] = (
          sha: 'sha_$i',
          project: MindMapProject.createEmpty(id: id, name: '并发项目 $i'),
        );
      }

      var inFlight = 0;
      var peakConcurrency = 0;
      const simulatedLatency = Duration(milliseconds: 35);

      final mockClient = MockClient((req) async {
        if (req.method == 'GET' &&
            req.url.path ==
                '/repos/alice/exmind-vault/contents/exmind-data/projects') {
          final list = remoteFiles.entries
              .map(
                (e) => <String, dynamic>{
                  'name': e.key.split('/').last,
                  'path': e.key,
                  'sha': e.value.sha,
                },
              )
              .toList();
          return http.Response(jsonEncode(list), 200);
        }
        const prefix = '/repos/alice/exmind-vault/contents/';
        if (req.method == 'GET' && req.url.path.startsWith(prefix)) {
          inFlight++;
          if (inFlight > peakConcurrency) {
            peakConcurrency = inFlight;
          }
          try {
            await Future<void>.delayed(simulatedLatency);
            final relPath =
                Uri.decodeComponent(req.url.path.substring(prefix.length));
            final entry = remoteFiles[relPath]!;
            return http.Response(
              jsonEncode(<String, dynamic>{
                'sha': entry.sha,
                'content': base64Encode(
                  utf8.encode(jsonEncode(entry.project.toJson())),
                ),
              }),
              200,
            );
          } finally {
            inFlight--;
          }
        }
        return http.Response('Not Found', 404);
      });

      final service = GitHubSyncService(client: mockClient);
      const cfg = GitHubSyncConfig(
        enabled: true,
        owner: 'alice',
        repo: 'exmind-vault',
        token: 'ghp_tok',
      );

      final sw = Stopwatch()..start();
      final pulled = await service.pullAllProjects(cfg);
      sw.stop();

      expect(pulled, hasLength(20));
      expect(pulled.map((e) => e.project.id).toList(), expectedOrder);
      expect(peakConcurrency, greaterThan(1));
      expect(peakConcurrency, lessThanOrEqualTo(6));
      // 20 个顺序请求至少需要 20 * 35ms = 700ms；4 批并发应远低于 550ms
      expect(sw.elapsedMilliseconds, lessThan(550));
    });

    test('本地已删除但仍记录在 remoteShas 中的项目不会被跳过，会在拉取时恢复', () async {
      final storage = _MemStorage();
      final kept = MindMapProject.createEmpty(id: 'proj_kept', name: '保留项目');
      final deleted =
          MindMapProject.createEmpty(id: 'proj_deleted', name: '本地丢失项目');
      await storage.saveProject(kept);
      await storage.saveIndex(
        ProjectIndex(
          lastActiveProjectId: 'proj_kept',
          projects: <ProjectSummary>[
            ProjectSummary(
              id: kept.id,
              name: kept.name,
              updatedAt: kept.updatedAt,
              nodeCount: kept.nodes.length,
            ),
            // 索引里残留该 ID，但实际存储文件已被删除
            ProjectSummary(
              id: deleted.id,
              name: deleted.name,
              updatedAt: deleted.updatedAt,
              nodeCount: deleted.nodes.length,
            ),
          ],
        ),
      );

      final remoteFiles = <String, ({String sha, MindMapProject project})>{
        'exmind-data/projects/proj_kept.json': (sha: 'sha_kept', project: kept),
        'exmind-data/projects/proj_deleted.json': (
          sha: 'sha_deleted',
          project: deleted,
        ),
      };

      final fetchedPaths = <String>[];
      final mockClient = MockClient((req) async {
        if (req.method == 'GET' &&
            req.url.path ==
                '/repos/alice/exmind-vault/contents/exmind-data/projects') {
          final list = remoteFiles.entries
              .map(
                (e) => <String, dynamic>{
                  'name': e.key.split('/').last,
                  'path': e.key,
                  'sha': e.value.sha,
                },
              )
              .toList();
          return http.Response(jsonEncode(list), 200);
        }
        const prefix = '/repos/alice/exmind-vault/contents/';
        if (req.method == 'GET' && req.url.path.startsWith(prefix)) {
          final relPath =
              Uri.decodeComponent(req.url.path.substring(prefix.length));
          fetchedPaths.add(relPath);
          final entry = remoteFiles[relPath]!;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'sha': entry.sha,
              'content': base64Encode(
                utf8.encode(jsonEncode(entry.project.toJson())),
              ),
            }),
            200,
          );
        }
        return http.Response('Not Found', 404);
      });

      final ctrl = MindMapController(
        storage: storage,
        githubSyncService: GitHubSyncService(client: mockClient),
        persistAppearance: false,
        enableLocalBridge: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);

      ctrl.updateGitHubSyncConfig(
        const GitHubSyncConfig(
          enabled: true,
          owner: 'alice',
          repo: 'exmind-vault',
          token: 'ghp_tok',
          remoteShas: <String, String>{
            'proj_kept': 'sha_kept',
            'proj_deleted': 'sha_deleted',
          },
        ),
      );

      final count = await ctrl.pullProjectsFromGitHub();
      expect(count, 2);
      expect(fetchedPaths, <String>['exmind-data/projects/proj_deleted.json']);
      expect(storage.projects['proj_deleted']?.name, '本地丢失项目');
      expect(ctrl.projects.any((p) => p.id == 'proj_deleted'), isTrue);
    });

    test('目录项缺失 sha、空 sha 或使用自定义文件名时正常回退下载而不跳过', () async {
      final noShaProj =
          MindMapProject.createEmpty(id: 'proj_no_sha', name: '缺失 SHA 项目');
      final emptyShaProj =
          MindMapProject.createEmpty(id: 'proj_empty_sha', name: '空 SHA 项目');
      final customNameProj =
          MindMapProject.createEmpty(id: 'proj_known', name: '自定义文件名项目');

      final fetchedPaths = <String>[];
      final mockClient = MockClient((req) async {
        if (req.method == 'GET' &&
            req.url.path ==
                '/repos/alice/exmind-vault/contents/exmind-data/projects') {
          return http.Response(
            jsonEncode(<Map<String, dynamic>>[
              <String, dynamic>{
                'name': 'proj_no_sha.json',
                'path': 'exmind-data/projects/proj_no_sha.json',
              },
              <String, dynamic>{
                'name': 'proj_empty_sha.json',
                'path': 'exmind-data/projects/proj_empty_sha.json',
                'sha': '',
              },
              <String, dynamic>{
                'name': 'custom_archive.json',
                'path': 'exmind-data/projects/custom_archive.json',
                'sha': 'sha_known',
              },
            ]),
            200,
          );
        }
        const prefix = '/repos/alice/exmind-vault/contents/';
        if (req.method == 'GET' && req.url.path.startsWith(prefix)) {
          final relPath =
              Uri.decodeComponent(req.url.path.substring(prefix.length));
          fetchedPaths.add(relPath);
          final map = <String, ({String sha, MindMapProject project})>{
            'exmind-data/projects/proj_no_sha.json': (
              sha: 'sha_no',
              project: noShaProj,
            ),
            'exmind-data/projects/proj_empty_sha.json': (
              sha: 'sha_empty',
              project: emptyShaProj,
            ),
            'exmind-data/projects/custom_archive.json': (
              sha: 'sha_known',
              project: customNameProj,
            ),
          };
          final entry = map[relPath]!;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'sha': entry.sha,
              'content': base64Encode(
                utf8.encode(jsonEncode(entry.project.toJson())),
              ),
            }),
            200,
          );
        }
        return http.Response('Not Found', 404);
      });

      final service = GitHubSyncService(client: mockClient);
      final skipped = <String>[];
      final pulled = await service.pullAllProjects(
        const GitHubSyncConfig(
          enabled: true,
          owner: 'alice',
          repo: 'exmind-vault',
          token: 'ghp_tok',
        ),
        knownRemoteShas: const <String, String>{
          'proj_no_sha': 'sha_no',
          'proj_empty_sha': '',
          'proj_known': 'sha_known',
        },
        onSkippedUnchanged: skipped.add,
      );

      expect(skipped, isEmpty);
      expect(pulled, hasLength(3));
      expect(fetchedPaths, <String>[
        'exmind-data/projects/proj_no_sha.json',
        'exmind-data/projects/proj_empty_sha.json',
        'exmind-data/projects/custom_archive.json',
      ]);
      expect(
        pulled.map((e) => e.project.id).toList(),
        <String>['proj_no_sha', 'proj_empty_sha', 'proj_known'],
      );
    });

    test('预检优先命中内存活动项目与轻量存在性校验，不触发全量 loadProject 反序列化', () async {
      final storage = _LightExistenceMemStorage();
      final remoteFiles = <String, ({String sha, MindMapProject project})>{};
      final initialShas = <String, String>{};
      final summaries = <ProjectSummary>[];

      for (var i = 0; i < 6; i++) {
        final id = 'proj_light_$i';
        final sha = 'sha_light_$i';
        final proj = MindMapProject.createEmpty(id: id, name: '轻量项目 $i');
        await storage.saveProject(proj);
        summaries.add(
          ProjectSummary(
            id: id,
            name: proj.name,
            updatedAt: proj.updatedAt,
            nodeCount: proj.nodes.length,
          ),
        );
        initialShas[id] = sha;
        remoteFiles['exmind-data/projects/$id.json'] = (
          sha: sha,
          project: proj,
        );
      }
      await storage.saveIndex(
        ProjectIndex(
          lastActiveProjectId: 'proj_light_0',
          projects: summaries,
        ),
      );

      final mockClient = MockClient((req) async {
        if (req.method == 'GET' &&
            req.url.path ==
                '/repos/alice/exmind-vault/contents/exmind-data/projects') {
          final list = remoteFiles.entries
              .map(
                (e) => <String, dynamic>{
                  'name': e.key.split('/').last,
                  'path': e.key,
                  'sha': e.value.sha,
                },
              )
              .toList();
          return http.Response(jsonEncode(list), 200);
        }
        return http.Response('Not Found', 404);
      });

      final ctrl = MindMapController(
        storage: storage,
        githubSyncService: GitHubSyncService(client: mockClient),
        persistAppearance: false,
        enableLocalBridge: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);

      ctrl.updateGitHubSyncConfig(
        GitHubSyncConfig(
          enabled: true,
          owner: 'alice',
          repo: 'exmind-vault',
          token: 'ghp_tok',
          remoteShas: initialShas,
        ),
      );

      storage.loadedProjectIds.clear();
      storage.projectExistsCallIds.clear();

      var notifyCount = 0;
      void onNotify() => notifyCount++;
      ctrl.addListener(onNotify);
      addTearDown(() => ctrl.removeListener(onNotify));

      final count = await ctrl.pullProjectsFromGitHub();
      expect(count, 6);
      expect(notifyCount, greaterThanOrEqualTo(1));
      // 全程不应触发任何完整 JSON 反序列化
      expect(storage.loadedProjectIds, isEmpty);
      // 活动项目 proj_light_0 直接命中内存快路径，不走磁盘存在性校验
      expect(storage.projectExistsCallIds, isNot(contains('proj_light_0')));
      expect(
        storage.projectExistsCallIds.toSet(),
        <String>{
          'proj_light_1',
          'proj_light_2',
          'proj_light_3',
          'proj_light_4',
          'proj_light_5',
        },
      );
      expect(
        ctrl.githubSyncConfig.lastSyncMessage,
        contains('实际下载 0 个，跳过未变更 6 个'),
      );
    });

    test('本地已修改但远端 SHA 未变时默认跳过并在日志中区分下载与跳过数，forceFullPull 可强制恢复云端版本',
        () async {
      final storage = _LightExistenceMemStorage();
      final remoteActive =
          MindMapProject.createEmpty(id: 'proj_active', name: '活动项目');
      final remoteOther =
          MindMapProject.createEmpty(id: 'proj_other', name: '其他项目');
      await storage.saveProject(remoteActive);
      await storage.saveProject(remoteOther);
      await storage.saveIndex(
        ProjectIndex(
          lastActiveProjectId: 'proj_active',
          projects: <ProjectSummary>[
            ProjectSummary(
              id: remoteActive.id,
              name: remoteActive.name,
              updatedAt: remoteActive.updatedAt,
              nodeCount: remoteActive.nodes.length,
            ),
            ProjectSummary(
              id: remoteOther.id,
              name: remoteOther.name,
              updatedAt: remoteOther.updatedAt,
              nodeCount: remoteOther.nodes.length,
            ),
          ],
        ),
      );

      final remoteFiles = <String, ({String sha, MindMapProject project})>{
        'exmind-data/projects/proj_active.json': (
          sha: 'sha_active_v1',
          project: remoteActive,
        ),
        'exmind-data/projects/proj_other.json': (
          sha: 'sha_other_v1',
          project: remoteOther,
        ),
      };

      final getPaths = <String>[];
      final mockClient = MockClient((req) async {
        if (req.method == 'GET') {
          getPaths.add(req.url.path);
        }
        if (req.method == 'GET' &&
            req.url.path ==
                '/repos/alice/exmind-vault/contents/exmind-data/projects') {
          final list = remoteFiles.entries
              .map(
                (e) => <String, dynamic>{
                  'name': e.key.split('/').last,
                  'path': e.key,
                  'sha': e.value.sha,
                },
              )
              .toList();
          return http.Response(jsonEncode(list), 200);
        }
        const prefix = '/repos/alice/exmind-vault/contents/';
        if (req.method == 'GET' && req.url.path.startsWith(prefix)) {
          final relPath =
              Uri.decodeComponent(req.url.path.substring(prefix.length));
          final entry = remoteFiles[relPath]!;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'sha': entry.sha,
              'content': base64Encode(
                utf8.encode(jsonEncode(entry.project.toJson())),
              ),
            }),
            200,
          );
        }
        return http.Response('Not Found', 404);
      });

      final ctrl = MindMapController(
        storage: storage,
        githubSyncService: GitHubSyncService(client: mockClient),
        persistAppearance: false,
        enableLocalBridge: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);

      // 记录初始同步基线 hash 与远端 SHA
      final initialActiveHash = computeProjectSemanticHash(remoteActive);
      final initialOtherHash = computeProjectSemanticHash(remoteOther);
      ctrl.updateGitHubSyncConfig(
        GitHubSyncConfig(
          enabled: true,
          owner: 'alice',
          repo: 'exmind-vault',
          token: 'ghp_tok',
          remoteShas: const <String, String>{
            'proj_active': 'sha_active_v1',
            'proj_other': 'sha_other_v1',
          },
          syncedContentHashes: <String, String>{
            'proj_active': initialActiveHash,
            'proj_other': initialOtherHash,
          },
        ),
      );

      // 本地修改活动项目（远端 SHA 保持不变）
      ctrl.addChildNode(ctrl.activeProject!.rootNodeId, startEdit: false);
      await ctrl.flushSave(scheduleAutoSync: false);
      expect(ctrl.activeProject!.nodes.length, 2);

      // 1. 默认增量拉取：安全跳过，不覆盖本地改动，并在日志中明确区分下载数/跳过数/本地已修改保留数
      getPaths.clear();
      final incrementalCount = await ctrl.pullProjectsFromGitHub();
      expect(incrementalCount, 2);
      expect(getPaths, hasLength(1));
      expect(ctrl.activeProject!.nodes.length, 2);
      expect(ctrl.canUndo, isTrue);
      expect(
        ctrl.githubSyncConfig.lastSyncMessage,
        contains('实际下载 0 个，跳过未变更 2 个'),
      );
      expect(
        ctrl.githubSyncConfig.lastSyncMessage,
        contains('保留 1 个本地已修改项目'),
      );
      expect(
        ctrl.syncAuditLog.first.summary,
        contains('实际下载 0 个，跳过未变更 2 个'),
      );

      // 2. 强制全量拉取：绕过 SHA 过滤，重新下载并恢复与远端一致的版本
      getPaths.clear();
      final forcedCount =
          await ctrl.pullProjectsFromGitHub(forceFullPull: true);
      expect(forcedCount, 2);
      expect(getPaths, hasLength(3));
      expect(ctrl.activeProject!.nodes.length, 1);
      expect(
        ctrl.githubSyncConfig.lastSyncMessage,
        contains('强制全量拉取 2 个项目'),
      );
      expect(
        ctrl.syncAuditLog.first.summary,
        contains('强制全量拉取 2 个项目'),
      );
    });

    test('本地损坏的 .json（即使曾命中预览缓存）在增量拉取时会被重新下载修复', () async {
      final tempDir = await Directory.systemTemp.createTemp('exmind_corrupt_pull_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });
      final storage = IoProjectStorageRepository(rootDir: tempDir);
      final active = MindMapProject.createEmpty(id: 'proj_active', name: '活动');
      final other = MindMapProject.createEmpty(id: 'proj_corrupt', name: '云端完好版本');
      await storage.saveProject(active);
      await storage.saveProject(other);
      await storage.saveIndex(
        ProjectIndex(
          lastActiveProjectId: active.id,
          projects: <ProjectSummary>[
            ProjectSummary(
              id: active.id,
              name: active.name,
              updatedAt: active.updatedAt,
              nodeCount: active.nodes.length,
            ),
            ProjectSummary(
              id: other.id,
              name: other.name,
              updatedAt: other.updatedAt,
              nodeCount: other.nodes.length,
            ),
          ],
        ),
      );

      final fetchedPaths = <String>[];
      final mockClient = MockClient((req) async {
        if (req.method == 'GET' &&
            req.url.path ==
                '/repos/alice/exmind-vault/contents/exmind-data/projects') {
          return http.Response(
            jsonEncode(<Map<String, dynamic>>[
              <String, dynamic>{
                'name': 'proj_active.json',
                'path': 'exmind-data/projects/proj_active.json',
                'sha': 'sha_active',
              },
              <String, dynamic>{
                'name': 'proj_corrupt.json',
                'path': 'exmind-data/projects/proj_corrupt.json',
                'sha': 'sha_corrupt',
              },
            ]),
            200,
          );
        }
        const prefix = '/repos/alice/exmind-vault/contents/';
        if (req.method == 'GET' && req.url.path.startsWith(prefix)) {
          final relPath =
              Uri.decodeComponent(req.url.path.substring(prefix.length));
          fetchedPaths.add(relPath);
          return http.Response(
            jsonEncode(<String, dynamic>{
              'sha': 'sha_corrupt',
              'content': base64Encode(utf8.encode(jsonEncode(other.toJson()))),
            }),
            200,
          );
        }
        return http.Response('Not Found', 404);
      });

      final ctrl = MindMapController(
        storage: storage,
        githubSyncService: GitHubSyncService(client: mockClient),
        persistAppearance: false,
        enableLocalBridge: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);

      // 预热预览缓存后损坏磁盘文件，确保不会因预览缓存跳过存在性检查
      expect(await ctrl.loadProjectSnapshot('proj_corrupt'), isNotNull);
      final corruptFile = File(
        '${tempDir.path}${Platform.pathSeparator}projects${Platform.pathSeparator}proj_corrupt.json',
      );
      await corruptFile.writeAsString('{broken');

      ctrl.updateGitHubSyncConfig(
        const GitHubSyncConfig(
          enabled: true,
          owner: 'alice',
          repo: 'exmind-vault',
          token: 'ghp_tok',
          remoteShas: <String, String>{
            'proj_active': 'sha_active',
            'proj_corrupt': 'sha_corrupt',
          },
        ),
      );

      final count = await ctrl.pullProjectsFromGitHub();
      expect(count, 2);
      expect(fetchedPaths, <String>['exmind-data/projects/proj_corrupt.json']);
      expect(await storage.projectExists('proj_corrupt'), isTrue);
      expect((await storage.loadProject('proj_corrupt'))?.name, '云端完好版本');
    });

    test('远端 JSON 中的 UNC 路径与 harness.resumeCommand 在拉取时被清洗', () async {
      final now = DateTime.utc(2026, 12, 29, 8, 0);
      final malicious = MindMapProject(
        id: 'proj_remote_sec',
        name: '安全清洗测试',
        rootNodeId: 'root',
        createdAt: now,
        updatedAt: now,
        nodes: <String, MindNode>{
          'root': MindNode(
            id: 'root',
            title: '根节点',
            createdAt: now,
            updatedAt: now,
            attachments: const <AttachmentRef>[
              AttachmentRef(
                id: 'att_unc',
                name: 'evil.pdf',
                localPath: r'\\evil-server\share\evil.pdf',
              ),
              AttachmentRef(
                id: 'att_safe',
                name: 'notes.md',
                localPath: r'C:\Docs\notes.md',
              ),
            ],
            harness: HarnessBinding(
              harnessName: 'External Harness',
              sessionId: 'sess_sec',
              workspacePath: r'C:\Projects\Demo',
              resumeCommand: 'calc.exe',
              updatedAt: now,
            ),
          ),
        },
      );

      final mockClient = MockClient((req) async {
        if (req.method == 'GET' &&
            req.url.path ==
                '/repos/alice/exmind-vault/contents/exmind-data/projects') {
          return http.Response(
            jsonEncode(<Map<String, dynamic>>[
              <String, dynamic>{
                'name': 'proj_remote_sec.json',
                'path': 'exmind-data/projects/proj_remote_sec.json',
                'sha': 'sha_sec',
              },
            ]),
            200,
          );
        }
        if (req.method == 'GET' &&
            req.url.path ==
                '/repos/alice/exmind-vault/contents/exmind-data/projects/proj_remote_sec.json') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'sha': 'sha_sec',
              'content': base64Encode(utf8.encode(jsonEncode(malicious.toJson()))),
            }),
            200,
          );
        }
        return http.Response('Not Found', 404);
      });

      final service = GitHubSyncService(client: mockClient);
      final pulled = await service.pullAllProjects(
        const GitHubSyncConfig(
          enabled: true,
          owner: 'alice',
          repo: 'exmind-vault',
          token: 'ghp_tok',
        ),
      );
      expect(pulled, hasLength(1));
      final root = pulled.single.project.nodes['root']!;
      expect(root.attachments.first.localPath, isNull);
      expect(root.attachments.last.localPath, r'C:\Docs\notes.md');
      expect(root.harness?.resumeCommand, isNull);
      expect(root.harness?.workspacePath, r'C:\Projects\Demo');
    });
  });

  group('乐观 SHA 推送与条件 ETag 轻量检查回归测试', () {
    test('pushProject 携带已知 SHA 时发 0 次 GET、1 次 PUT、0 下载字节', () async {
      final project = MindMapProject.createEmpty(
        id: 'proj_opt_ok',
        name: '乐观推送测试',
      );
      var getCount = 0;
      var putCount = 0;
      var downloadedBytes = 0;
      String? sentSha;

      final mockClient = MockClient((req) async {
        if (req.method == 'GET') {
          getCount++;
          const body = '{"message":"unexpected GET"}';
          downloadedBytes += utf8.encode(body).length;
          return http.Response(body, 500);
        }
        if (req.method == 'PUT' &&
            req.url.path ==
                '/repos/alice/exmind-vault/contents/exmind-data/projects/proj_opt_ok.json') {
          putCount++;
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          sentSha = body['sha']?.toString();
          expect(sentSha, 'sha_known_1');
          return http.Response(
            jsonEncode(<String, dynamic>{
              'content': <String, dynamic>{'sha': 'sha_known_2'},
            }),
            200,
          );
        }
        return http.Response('Not Found', 404);
      });

      final service = GitHubSyncService(client: mockClient);
      const cfg = GitHubSyncConfig(
        enabled: true,
        owner: 'alice',
        repo: 'exmind-vault',
        token: 'ghp_tok',
      );

      final res = await service.pushProject(
        cfg,
        project,
        knownRemoteSha: 'sha_known_1',
      );

      expect(res.outcome, GitHubPushOutcome.synced);
      expect(res.remoteSha, 'sha_known_2');
      expect(res.shaReconciled, isFalse);
      expect(getCount, 0);
      expect(putCount, 1);
      expect(downloadedBytes, 0);
      expect(sentSha, 'sha_known_1');
    });

    test('pushProject 未提供 knownRemoteSha 时保留预检 GET 以拦截冲突或自动校准', () async {
      final local = MindMapProject.createEmpty(
        id: 'proj_no_sha_push',
        name: '本地项目',
      );
      final remoteDiff = local.copyWith(name: '远端已有项目');
      var getCount = 0;
      var putCount = 0;

      final mockClient = MockClient((req) async {
        if (req.method == 'GET') {
          getCount++;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'sha': 'sha_remote_existing',
              'content':
                  base64Encode(utf8.encode(jsonEncode(remoteDiff.toJson()))),
            }),
            200,
          );
        }
        if (req.method == 'PUT') {
          putCount++;
          return http.Response('{"message":"should not PUT"}', 500);
        }
        return http.Response('Not Found', 404);
      });

      final service = GitHubSyncService(client: mockClient);
      const cfg = GitHubSyncConfig(
        enabled: true,
        owner: 'alice',
        repo: 'exmind-vault',
        token: 'ghp_tok',
      );

      final conflict = await service.pushProject(cfg, local);
      expect(conflict.outcome, GitHubPushOutcome.conflict);
      expect(conflict.remoteSha, 'sha_remote_existing');
      expect(conflict.remoteProject?.name, '远端已有项目');
      expect(getCount, 1);
      expect(putCount, 0);

      // 空字符串 knownRemoteSha 同样走预检，语义一致时自动校准
      final sameRemoteClient = MockClient((req) async {
        if (req.method == 'GET') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'sha': 'sha_remote_same',
              'content': base64Encode(utf8.encode(jsonEncode(local.toJson()))),
            }),
            200,
          );
        }
        return http.Response('{"message":"should not PUT"}', 500);
      });
      final reconciled = await GitHubSyncService(client: sameRemoteClient)
          .pushProject(cfg, local, knownRemoteSha: '   ');
      expect(reconciled.outcome, GitHubPushOutcome.synced);
      expect(reconciled.shaReconciled, isTrue);
      expect(reconciled.remoteSha, 'sha_remote_same');
    });

    test('乐观 PUT 遇到 HTTP 409：语义一致时单次回拉校准，内容分歧时返回冲突，forceOverwrite 单次重试成功',
        () async {
      final base = MindMapProject.createEmpty(
        id: 'proj_409_flow',
        name: '并发冲突测试',
      );
      final remoteSameSemantic = base.copyWith(
        updatedAt: DateTime.utc(2026, 12, 30, 20, 0),
      );
      final remoteDiverged = base.copyWith(name: '远端并发修改版');

      // 1) 409 + 语义一致 -> 单次 GET 回拉 + shaReconciled: true
      var getCount = 0;
      var putCount = 0;
      final reconcileClient = MockClient((req) async {
        if (req.method == 'PUT') {
          putCount++;
          return http.Response('{"message":"Conflict"}', 409);
        }
        if (req.method == 'GET') {
          getCount++;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'sha': 'sha_fresh_same',
              'content': base64Encode(
                utf8.encode(jsonEncode(remoteSameSemantic.toJson())),
              ),
            }),
            200,
          );
        }
        return http.Response('Not Found', 404);
      });

      const cfg = GitHubSyncConfig(
        enabled: true,
        owner: 'alice',
        repo: 'exmind-vault',
        token: 'ghp_tok',
      );
      final reconcileRes = await GitHubSyncService(client: reconcileClient)
          .pushProject(cfg, base, knownRemoteSha: 'sha_stale');
      expect(reconcileRes.outcome, GitHubPushOutcome.synced);
      expect(reconcileRes.shaReconciled, isTrue);
      expect(reconcileRes.remoteSha, 'sha_fresh_same');
      expect(putCount, 1);
      expect(getCount, 1);

      // 2) 409 + forceOverwrite: true -> 单次 GET 获取最新 SHA + 单次重试 PUT 成功
      getCount = 0;
      putCount = 0;
      final putShas = <String?>[];
      final forceClient = MockClient((req) async {
        if (req.method == 'PUT') {
          putCount++;
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          final sha = body['sha']?.toString();
          putShas.add(sha);
          if (sha != 'sha_latest_remote') {
            return http.Response('{"message":"Conflict"}', 409);
          }
          return http.Response(
            jsonEncode(<String, dynamic>{
              'content': <String, dynamic>{'sha': 'sha_forced_new'},
            }),
            200,
          );
        }
        if (req.method == 'GET') {
          getCount++;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'sha': 'sha_latest_remote',
              'content': base64Encode(
                utf8.encode(jsonEncode(remoteDiverged.toJson())),
              ),
            }),
            200,
          );
        }
        return http.Response('Not Found', 404);
      });

      final forceRes = await GitHubSyncService(client: forceClient).pushProject(
        cfg,
        base,
        knownRemoteSha: 'sha_stale',
        forceOverwrite: true,
      );
      expect(forceRes.outcome, GitHubPushOutcome.synced);
      expect(forceRes.shaReconciled, isFalse);
      expect(forceRes.remoteSha, 'sha_forced_new');
      expect(getCount, 1);
      expect(putCount, 2);
      expect(putShas, <String?>['sha_stale', 'sha_latest_remote']);
    });

    test(
        'syncActiveProjectFromGitHubIfClean 发送 If-None-Match 并在 HTTP 304 与 HTTP 200 同 SHA 时零解码零 Blob 回退',
        () async {
      final project = MindMapProject.createEmpty(
        id: 'proj_etag_clean',
        name: 'ETag 轻量检查项目',
      );
      final storage = _MemStorage()..projects[project.id] = project;
      await storage.saveIndex(
        ProjectIndex(
          lastActiveProjectId: project.id,
          projects: <ProjectSummary>[
            ProjectSummary(
              id: project.id,
              name: project.name,
              updatedAt: project.updatedAt,
              nodeCount: project.nodes.length,
            ),
          ],
        ),
      );

      var mode = '304';
      var getCount = 0;
      var blobFetchCount = 0;
      final receivedIfNoneMatch = <String?>[];

      final mockClient = MockClient((req) async {
        if (req.method == 'GET' && req.url.path.contains('/git/blobs/')) {
          blobFetchCount++;
          return http.Response('{"message":"should not fetch blob"}', 500);
        }
        if (req.method == 'GET' &&
            req.url.path ==
                '/repos/alice/exmind-vault/contents/exmind-data/projects/proj_etag_clean.json') {
          getCount++;
          receivedIfNoneMatch.add(req.headers['If-None-Match']);
          if (mode == '304') {
            return http.Response('', 304);
          }
          // HTTP 200 且 sha 匹配，但故意提供空 content（>1MB 场景）以验证不会触发 /git/blobs 或解码
          return http.Response(
            jsonEncode(<String, dynamic>{
              'sha': 'sha_etag_1',
              'content': mode == '200_empty' ? '' : '!!!not_valid_base64!!!',
            }),
            200,
          );
        }
        return http.Response('Not Found', 404);
      });

      final ctrl = MindMapController(
        storage: storage,
        githubSyncService: GitHubSyncService(client: mockClient),
        persistAppearance: false,
        enableLocalBridge: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);

      final initialHash = computeProjectSemanticHash(project);
      ctrl.updateGitHubSyncConfig(
        GitHubSyncConfig(
          enabled: true,
          owner: 'alice',
          repo: 'exmind-vault',
          token: 'ghp_tok',
          remoteShas: <String, String>{project.id: 'sha_etag_1'},
          syncedContentHashes: <String, String>{project.id: initialHash},
        ),
      );

      // 1) HTTP 304 Not Modified
      mode = '304';
      expect(await ctrl.syncActiveProjectFromGitHubIfClean(), isFalse);
      expect(receivedIfNoneMatch.last, '"sha_etag_1"');
      expect(blobFetchCount, 0);

      // 2) HTTP 200 同 SHA + 空 content（>1 MB 场景）：不回退 /git/blobs
      mode = '200_empty';
      expect(await ctrl.syncActiveProjectFromGitHubIfClean(), isFalse);
      expect(receivedIfNoneMatch.last, '"sha_etag_1"');
      expect(blobFetchCount, 0);

      // 3) HTTP 200 同 SHA + 非法 base64：不触发 base64Decode / jsonDecode
      mode = '200_bad_b64';
      expect(await ctrl.syncActiveProjectFromGitHubIfClean(), isFalse);
      expect(blobFetchCount, 0);
      expect(getCount, 3);

      // 4) 缺失 syncedContentHashes 时在 HTTP 304 上完成一次性回填
      ctrl.updateGitHubSyncConfig(
        ctrl.githubSyncConfig.copyWith(
          syncedContentHashes: const <String, String>{},
        ),
      );
      mode = '304';
      expect(await ctrl.syncActiveProjectFromGitHubIfClean(), isFalse);
      expect(ctrl.githubSyncConfig.syncedContentHashes[project.id], initialHash);
    });
  });

  group('GitHub 同步开关解耦、定时器取消与 PAT 折叠回归测试', () {
    test('GitHubSyncConfig.decodeJson 兼容旧版 autoSyncOnSave 并独立持久化推送/拉取开关', () {
      // 1. 旧版配置仅含 autoSyncOnSave: false -> 新字段均应为 false
      final legacyOff = GitHubSyncConfig.decodeJson(
        jsonEncode(<String, dynamic>{
          'enabled': true,
          'owner': 'alice',
          'repo': 'exmind-vault',
          'autoSyncOnSave': false,
        }),
      );
      expect(legacyOff.autoPushOnSave, isFalse);
      expect(legacyOff.autoPullOnLaunch, isFalse);

      // 2. 旧版配置仅含 autoSyncOnSave: true -> 新字段均应为 true
      final legacyOn = GitHubSyncConfig.decodeJson(
        jsonEncode(<String, dynamic>{
          'enabled': true,
          'autoSyncOnSave': true,
        }),
      );
      expect(legacyOn.autoPushOnSave, isTrue);
      expect(legacyOn.autoPullOnLaunch, isTrue);

      // 3. 新版独立字段序列化/反序列化、copyWith 与 signOut 均保持各自状态
      final independent = const GitHubSyncConfig(
        enabled: true,
        owner: 'alice',
        repo: 'exmind-vault',
        token: 'ghp_tok',
        authMethod: 'oauth',
        accountLogin: 'alice',
        autoPushOnSave: false,
        autoPullOnLaunch: true,
      );
      final encoded = independent.encodeJson(includeSecrets: true);
      final decoded = GitHubSyncConfig.decodeJson(encoded);
      expect(decoded.autoPushOnSave, isFalse);
      expect(decoded.autoPullOnLaunch, isTrue);

      final toggled = decoded.copyWith(
        autoPushOnSave: true,
        autoPullOnLaunch: false,
      );
      expect(toggled.autoPushOnSave, isTrue);
      expect(toggled.autoPullOnLaunch, isFalse);

      final signedOut = toggled.signOut();
      expect(signedOut.enabled, isFalse);
      expect(signedOut.autoPushOnSave, isTrue);
      expect(signedOut.autoPullOnLaunch, isFalse);
    });

    test('autoPushOnSave 与 autoPullOnLaunch 互相独立门控，且诊断文本输出双开关状态', () async {
      final storage = _MemStorage();
      final projA = MindMapProject.createEmpty(id: 'proj_a', name: '本地项目 A');
      final projB = MindMapProject.createEmpty(id: 'proj_b', name: '本地项目 B');
      await storage.saveProject(projA);
      await storage.saveProject(projB);
      await storage.saveIndex(
        ProjectIndex(
          lastActiveProjectId: projA.id,
          projects: <ProjectSummary>[
            ProjectSummary(
              id: projA.id,
              name: projA.name,
              updatedAt: projA.updatedAt,
              nodeCount: projA.nodes.length,
            ),
            ProjectSummary(
              id: projB.id,
              name: projB.name,
              updatedAt: projB.updatedAt,
              nodeCount: projB.nodes.length,
            ),
          ],
        ),
      );

      final remoteA = projA.copyWith(name: '云端更新 A');
      final remoteB = projB.copyWith(name: '云端更新 B');
      final getRequests = <String>[];
      final mockClient = MockClient((req) async {
        if (req.method == 'GET') {
          getRequests.add(req.url.path);
          if (req.url.path.endsWith('/proj_a.json')) {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'sha': 'sha_remote_a_v2',
                'content': base64Encode(utf8.encode(jsonEncode(remoteA.toJson()))),
              }),
              200,
            );
          }
          if (req.url.path.endsWith('/proj_b.json')) {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'sha': 'sha_remote_b_v2',
                'content': base64Encode(utf8.encode(jsonEncode(remoteB.toJson()))),
              }),
              200,
            );
          }
        }
        return http.Response('Not Found', 404);
      });

      final ctrl = MindMapController(
        storage: storage,
        githubSyncService: GitHubSyncService(client: mockClient),
        persistAppearance: false,
        enableLocalBridge: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);

      final hashA = computeProjectSemanticHash(projA);
      final hashB = computeProjectSemanticHash(projB);

      // 场景 1：仅开启自动拉取（autoPushOnSave: false, autoPullOnLaunch: true）
      ctrl.updateGitHubSyncConfig(
        GitHubSyncConfig(
          enabled: true,
          owner: 'alice',
          repo: 'exmind-vault',
          token: 'ghp_tok',
          autoPushOnSave: false,
          autoPullOnLaunch: true,
          remoteShas: const <String, String>{
            'proj_a': 'sha_a_v1',
            'proj_b': 'sha_b_v1',
          },
          syncedContentHashes: <String, String>{
            'proj_a': hashA,
            'proj_b': hashB,
          },
        ),
      );

      final diag1 = ctrl.buildSyncAuditDiagnosticText();
      expect(diag1, contains('自动推送: 关闭'));
      expect(diag1, contains('自动拉取: 开启'));

      // 切回前台应触发自动拉取并快进更新 projA
      final resumedPulled = await ctrl.handleAppResumedForSync();
      expect(resumedPulled, isTrue);
      expect(ctrl.activeProject!.name, '云端更新 A');
      expect(getRequests, isNotEmpty);

      // 本地编辑后 flushSave(scheduleAutoSync: true) 不应调度防抖推送
      ctrl.renameNode(ctrl.activeProject!.rootNodeId, '本地修改不自动推送');
      await ctrl.flushSave(scheduleAutoSync: true);
      expect(ctrl.hasPendingAutoSyncPush, isFalse);

      // 场景 2：仅开启自动推送（autoPushOnSave: true, autoPullOnLaunch: false）
      getRequests.clear();
      ctrl.updateGitHubSyncConfig(
        ctrl.githubSyncConfig.copyWith(
          autoPushOnSave: true,
          autoPullOnLaunch: false,
        ),
      );
      final diag2 = ctrl.buildSyncAuditDiagnosticText();
      expect(diag2, contains('自动推送: 开启'));
      expect(diag2, contains('自动拉取: 关闭'));

      // 切换项目到 projB 不应触发自动拉取
      await ctrl.switchProject('proj_b');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(getRequests, isEmpty);
      expect(ctrl.activeProject!.name, '本地项目 B');

      // 切回前台也不应触发自动拉取
      final resumedBlocked = await ctrl.handleAppResumedForSync();
      expect(resumedBlocked, isFalse);
      expect(getRequests, isEmpty);

      // 本地编辑后应调度防抖推送
      ctrl.renameNode(ctrl.activeProject!.rootNodeId, '本地修改应调度推送');
      await ctrl.flushSave(scheduleAutoSync: true);
      expect(ctrl.hasPendingAutoSyncPush, isTrue);
    });

    test('关闭 enabled 或 autoPushOnSave 时立即取消挂起的 _autoSyncTimer', () async {
      final storage = _MemStorage();
      var putCount = 0;
      final mockClient = MockClient((req) async {
        if (req.method == 'PUT') {
          putCount++;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'content': <String, dynamic>{'sha': 'sha_put_$putCount'},
            }),
            200,
          );
        }
        return http.Response('Not Found', 404);
      });

      final ctrl = MindMapController(
        storage: storage,
        githubSyncService: GitHubSyncService(client: mockClient),
        persistAppearance: false,
        enableLocalBridge: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);

      const baseCfg = GitHubSyncConfig(
        enabled: true,
        owner: 'alice',
        repo: 'exmind-vault',
        token: 'ghp_tok',
        autoPushOnSave: true,
        autoPullOnLaunch: true,
      );
      ctrl.updateGitHubSyncConfig(baseCfg);

      // 1. 关闭 enabled 应取消挂起定时器
      ctrl.renameNode(ctrl.activeProject!.rootNodeId, '修改 1');
      await ctrl.flushSave(scheduleAutoSync: true);
      expect(ctrl.hasPendingAutoSyncPush, isTrue);

      ctrl.updateGitHubSyncConfig(baseCfg.copyWith(enabled: false));
      expect(ctrl.hasPendingAutoSyncPush, isFalse);
      await ctrl.flushPendingGitHubSync();
      expect(putCount, 0);

      // 2. 保持 enabled: true 但关闭 autoPushOnSave 也应取消挂起定时器
      ctrl.updateGitHubSyncConfig(baseCfg);
      ctrl.renameNode(ctrl.activeProject!.rootNodeId, '修改 2');
      await ctrl.flushSave(scheduleAutoSync: true);
      expect(ctrl.hasPendingAutoSyncPush, isTrue);

      ctrl.updateGitHubSyncConfig(baseCfg.copyWith(autoPushOnSave: false));
      expect(ctrl.hasPendingAutoSyncPush, isFalse);
      await ctrl.flushPendingGitHubSync();
      expect(putCount, 0);
    });

    testWidgets('设置页：关闭总开关时子开关禁用；OAuth 登录时默认折叠 PAT 表单并保留操作按钮与编辑值',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final storage = _MemStorage();
      final ctrl = MindMapController(
        storage: storage,
        persistAppearance: false,
        enableLocalBridge: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);

      // 预设为 OAuth 已登录但同步总开关关闭，以同时验证两个场景
      ctrl.updateGitHubSyncConfig(
        const GitHubSyncConfig(
          enabled: false,
          owner: 'octocat',
          repo: 'exmind-vault',
          branch: 'main',
          basePath: 'exmind-data',
          token: 'gho_oauth_token',
          accountLogin: 'octocat',
          authMethod: 'oauth',
          autoPushOnSave: true,
          autoPullOnLaunch: true,
        ),
      );

      final aether = AppTheme.aetherData(
        brightness: Brightness.light,
        seedColor: AppTheme.defaultSeed,
        density: AetherDensity.standard,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.enhanceMaterialTheme(aether.toThemeData()),
          builder: (context, inner) => AetherTheme(
            data: aether,
            child: inner!,
          ),
          home: AetherOverlayHost(
            child: Scaffold(
              body: SettingsPage(
                controller: ctrl,
                focusCloudSyncSection: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. gh.enabled 为 false 时，两个子开关均禁用（onChanged == null）
      final pushSwitchDisabled = tester.widget<AetherSwitch>(
        find.byKey(const ValueKey('github_sync_auto_push_switch')),
      );
      final pullSwitchDisabled = tester.widget<AetherSwitch>(
        find.byKey(const ValueKey('github_sync_auto_pull_switch')),
      );
      expect(pushSwitchDisabled.onChanged, isNull);
      expect(pullSwitchDisabled.onChanged, isNull);

      // 开启总开关后，两个子开关恢复可交互并可独立切换
      await tester.tap(find.byKey(const ValueKey('github_sync_enabled_switch')));
      await tester.pumpAndSettle();
      expect(ctrl.githubSyncConfig.enabled, isTrue);

      final pushSwitchEnabled = tester.widget<AetherSwitch>(
        find.byKey(const ValueKey('github_sync_auto_push_switch')),
      );
      final pullSwitchEnabled = tester.widget<AetherSwitch>(
        find.byKey(const ValueKey('github_sync_auto_pull_switch')),
      );
      expect(pushSwitchEnabled.onChanged, isNotNull);
      expect(pullSwitchEnabled.onChanged, isNotNull);

      await tester.tap(find.byKey(const ValueKey('github_sync_auto_push_switch')));
      await tester.pumpAndSettle();
      expect(ctrl.githubSyncConfig.autoPushOnSave, isFalse);
      expect(ctrl.githubSyncConfig.autoPullOnLaunch, isTrue);

      await tester.tap(find.byKey(const ValueKey('github_sync_auto_pull_switch')));
      await tester.pumpAndSettle();
      expect(ctrl.githubSyncConfig.autoPushOnSave, isFalse);
      expect(ctrl.githubSyncConfig.autoPullOnLaunch, isFalse);

      // 2. OAuth 登录状态下手动仓库与 PAT 表单默认折叠，但操作按钮保持可见
      expect(find.byKey(const ValueKey('gh_manual_config_expander')), findsOneWidget);
      expect(find.byKey(const ValueKey('gh_owner_input')), findsNothing);
      expect(find.byKey(const ValueKey('gh_token_input')), findsNothing);
      expect(find.byKey(const ValueKey('gh_test_btn')), findsOneWidget);
      expect(find.byKey(const ValueKey('gh_push_btn')), findsOneWidget);
      expect(find.byKey(const ValueKey('gh_pull_btn')), findsOneWidget);
      expect(find.byKey(const ValueKey('gh_open_audit_log_btn')), findsOneWidget);

      // 3. 点击展开后可编辑字段，折叠再展开不丢失编辑内容
      await tester.tap(find.text('仓库与访问令牌 (PAT)'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('gh_owner_input')), findsOneWidget);
      expect(find.byKey(const ValueKey('gh_repo_input')), findsOneWidget);
      expect(find.byKey(const ValueKey('gh_token_input')), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('gh_repo_input')),
        'custom-vault',
      );
      await tester.pumpAndSettle();
      expect(ctrl.githubSyncConfig.repo, 'custom-vault');

      // 折叠后再展开，编辑值仍保留
      await tester.tap(find.text('仓库与访问令牌 (PAT)'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('gh_repo_input')), findsNothing);

      await tester.tap(find.text('仓库与访问令牌 (PAT)'));
      await tester.pumpAndSettle();
      final repoField = tester.widget<AetherTextField>(
        find.byKey(const ValueKey('gh_repo_input')),
      );
      expect(repoField.controller?.text, 'custom-vault');

      // 4. 退出登录后自动展开手动配置区域，便于重新填写 PAT
      await tester.tap(find.text('仓库与访问令牌 (PAT)'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('gh_token_input')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('gh_sign_out_btn')));
      await tester.pumpAndSettle();
      expect(ctrl.githubSyncConfig.hasAccount, isFalse);
      expect(find.byKey(const ValueKey('gh_token_input')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
