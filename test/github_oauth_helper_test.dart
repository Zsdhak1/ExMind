import 'dart:async';
import 'dart:convert';

import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/services/github_oauth_helper.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/github_auth_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

class _FakeOAuthHelper extends GitHubOAuthHelper {
  _FakeOAuthHelper({this.openBrowserResult = true});

  final bool openBrowserResult;
  final List<Uri> openedUrls = <Uri>[];

  @override
  bool get supportsDeviceFlow => true;

  @override
  bool get supportsWebOAuthPopup => false;

  @override
  bool get supportsNativeBrowserOAuth => true;

  @override
  bool get isMobilePlatform => false;

  @override
  String get webOrigin => '';

  @override
  bool get supportsSystemBrowser => true;

  @override
  Future<bool> openUrlInBrowser(Uri uri) async {
    openedUrls.add(uri);
    return openBrowserResult;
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
}

class _MemStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> _projects = <String, MindMapProject>{};

  @override
  Future<void> deleteProject(String projectId) async =>
      _projects.remove(projectId);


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
  Future<MindMapProject?> loadProject(String projectId) async =>
      _projects[projectId];

  @override
  Future<void> saveIndex(ProjectIndex index) async => _index = index;

  @override
  Future<void> saveProject(MindMapProject project) async =>
      _projects[project.id] = project;

  @override
  Future<NodeChatHistory?> loadNodeChat(String nodeId) async => null;

  @override
  Future<void> saveNodeChat(NodeChatHistory history) async {}

  @override
  Future<void> deleteNodeChat(String chatKey) async {}

  @override
  Future<void> deleteProjectChats(
    String projectId,
    Iterable<String> nodeIds,
  ) async {}
}

void main() {
  group('startNativeBrowserOAuth 参数校验', () {
    final baseUri = Uri.parse('https://exmind.hljup.cn');

    test('拒绝 javascript: 或非 http(s) verificationUrl', () async {
      final helper = _FakeOAuthHelper();
      for (final badUrl in const <String>[
        'javascript:alert(1)',
        'exmind://auth/hijack',
        'data:text/html,<script>alert(1)</script>',
        '',
      ]) {
        final client = MockClient((req) async {
          return http.Response(
            jsonEncode(<String, Object?>{
              'ok': true,
              'sessionId': 'sess_valid_123456',
              'pollSecret': 'poll_secret_123456',
              'userCode': 'ABCD-EFGH',
              'verificationUrl': badUrl,
            }),
            201,
          );
        });
        await expectLater(
          helper.startNativeBrowserOAuth(baseUri: baseUri, client: client),
          throwsA(
            isA<Exception>().having(
              (e) => e.toString(),
              'message',
              contains('OAuth 服务端返回的会话参数不完整'),
            ),
          ),
          reason: 'Expected rejection for verificationUrl="$badUrl"',
        );
      }
    });

    test('拒绝空 userCode', () async {
      final helper = _FakeOAuthHelper();
      final client = MockClient((req) async {
        return http.Response(
          jsonEncode(<String, Object?>{
            'ok': true,
            'sessionId': 'sess_valid_123456',
            'pollSecret': 'poll_secret_123456',
            'userCode': '   ',
            'verificationUrl': 'https://exmind.hljup.cn/auth/github/native/verify',
          }),
          201,
        );
      });
      await expectLater(
        helper.startNativeBrowserOAuth(baseUri: baseUri, client: client),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'message',
            contains('OAuth 服务端返回的会话参数不完整'),
          ),
        ),
      );
    });
  });

  testWidgets('GitHubAuthDialog 打开系统浏览器失败时提示包含 verificationUri 且展示可选中地址',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const verifyUrl = 'https://exmind.hljup.cn/auth/github/native/verify';
    final helper = _FakeOAuthHelper(openBrowserResult: false);
    final oauthClient = MockClient((req) async {
      if (req.method == 'GET' && req.url.path == '/auth/github/health') {
        return http.Response(
          jsonEncode(<String, Object?>{
            'ok': true,
            'configured': true,
            'nativeSupported': true,
            'nativeV2Supported': true,
          }),
          200,
        );
      }
      if (req.method == 'POST' &&
          req.url.path == '/auth/github/native/v2/start') {
        return http.Response(
          jsonEncode(<String, Object?>{
            'ok': true,
            'sessionId': 'sess_fail_browser_01',
            'pollSecret': 'poll_fail_browser_01',
            'userCode': 'Q7R8-S9T2',
            'verificationUrl': verifyUrl,
            'pollIntervalMs': 5000,
          }),
          201,
        );
      }
      if (req.method == 'POST' && req.url.path == '/auth/github/native/poll') {
        return http.Response(
          jsonEncode(<String, Object?>{'ok': true, 'status': 'pending'}),
          200,
        );
      }
      return http.Response('not found', 404);
    });

    final ctrl = MindMapController(
      storage: _MemStorage(),
      persistAppearance: false,
      enableLocalBridge: false,
    );
    await ctrl.initialize();
    addTearDown(ctrl.dispose);

    final aether = AppTheme.aetherData(brightness: Brightness.light);
    final material = AppTheme.enhanceMaterialTheme(aether.toThemeData());

    await tester.pumpWidget(
      MaterialApp(
        theme: material,
        home: AetherTheme(
          data: aether,
          child: AetherOverlayHost(
            child: Scaffold(
              body: Builder(
                builder: (ctx) => AetherButton(
                  key: const ValueKey('open_oauth_dialog_btn'),
                  label: '打开登录',
                  onPressed: () {
                    unawaited(
                      showGitHubAuthDialog(
                        ctx,
                        controller: ctrl,
                        oauthHelper: helper,
                        httpClient: oauthClient,
                      ),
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

    await tester.tap(find.byKey(const ValueKey('open_oauth_dialog_btn')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('gh_native_oauth_login_btn')));
    await tester.pump();

    expect(
      find.byKey(const ValueKey('gh_native_oauth_verification_url')),
      findsOneWidget,
    );
    expect(find.text(verifyUrl), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('gh_native_oauth_open_browser_btn')),
    );
    await tester.pump();

    expect(helper.openedUrls.single.toString(), verifyUrl);
    expect(
      find.text('无法打开系统浏览器，请手动访问 $verifyUrl 或改用 Token 登录'),
      findsOneWidget,
    );

    // 点击取消授权，清理轮询定时器（避免 pumpAndSettle 推进假时钟至 5 分钟超时）
    await tester.tap(find.text('取消授权'));
    await tester.pump();
    await tester.pumpAndSettle();
  });
}
