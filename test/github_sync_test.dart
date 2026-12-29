import 'dart:async';
import 'dart:convert';

import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/github_sync_config.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/services/github_oauth_helper.dart';
import 'package:exmind/services/github_sync_service.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/github_auth_dialog.dart';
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
          final isRefetch = getCount >= 2;
          final proj = isRefetch ? freshProject : staleProject;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'sha': isRefetch ? 'sha_fresh_409' : 'sha_stale_1',
              'content': base64Encode(utf8.encode(jsonEncode(proj.toJson()))),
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
      expect(getCount, 2);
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
}
