import 'dart:async';
import 'dart:convert';

import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/models/ai_config.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/models/github_sync_config.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/services/ai_document_reader_service.dart';
import 'package:exmind/services/ai_service.dart';
import 'package:exmind/services/github_sync_service.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/ai_assistant_widgets.dart';
import 'package:exmind/ui/sync_conflict_audit_dialog.dart';
import 'package:exmind/ui/workbench_chrome.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

class _ControllableMemStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> projects = <String, MindMapProject>{};
  Completer<void>? saveGate;
  bool failNextSave = false;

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
    if (saveGate != null) {
      await saveGate!.future;
    }
    if (failNextSave) {
      failNextSave = false;
      throw StateError('磁盘写入失败');
    }
    projects[project.id] = project;
  }
}

class _ControllableStreamAiService implements EnhancedAiService {
  StreamController<AiStreamChunk>? streamController;

  @override
  void close() {
    streamController?.close();
  }

  @override
  Future<String> testConnection(AiConfig config) async => 'ok';

  @override
  Future<List<String>> fetchAvailableModels(AiConfig config) async =>
      const <String>['deepseek-chat'];

  @override
  Future<AiDraftNode> generateMindMap(
    AiConfig config, {
    required String prompt,
  }) async =>
      AiDraftNode(title: prompt);

  @override
  Future<List<AiDraftNode>> decomposeNode(
    AiConfig config, {
    required String contextSummary,
    required String nodeTitle,
    String? instruction,
  }) async =>
      const <AiDraftNode>[];

  @override
  Future<List<AiDraftNode>> extractBranchFromDocument(
    AiConfig config, {
    required String contextSummary,
    required String nodeTitle,
    List<AiImageAttachment> images = const <AiImageAttachment>[],
    String? instruction,
  }) async =>
      const <AiDraftNode>[];

  @override
  Future<String> generateStarSummary(
    AiConfig config, {
    required String deliverablesContext,
    required String styleLabel,
    String? customFocus,
  }) async =>
      'summary';

  @override
  Future<String> chatWithNode(
    AiConfig config, {
    required String contextSummary,
    required List<ChatMessage> history,
    required String userMessage,
  }) async =>
      'ok';

  @override
  Future<String> chatWithNodeMultimodal(
    AiConfig config, {
    required String contextSummary,
    required List<ChatMessage> history,
    required String userMessage,
    List<AiImageAttachment> images = const <AiImageAttachment>[],
    bool requestStructuredProposal = false,
  }) async =>
      'ok';

  @override
  Stream<AiStreamChunk> streamChatWithNode(
    AiConfig config, {
    required String contextSummary,
    required List<ChatMessage> history,
    required String userMessage,
    List<AiImageAttachment> images = const <AiImageAttachment>[],
    bool requestStructuredProposal = false,
    AiCancellationToken? cancelToken,
  }) {
    final ctrl = StreamController<AiStreamChunk>();
    streamController = ctrl;
    return ctrl.stream;
  }
}

class _CountingCanvasWrapper extends StatelessWidget {
  const _CountingCanvasWrapper({
    required this.onBuild,
    required this.controller,
    required this.viewportController,
  });

  final VoidCallback onBuild;
  final MindMapController controller;
  final CanvasViewportController viewportController;

  @override
  Widget build(BuildContext context) {
    onBuild();
    return MindMapCanvas(
      controller: controller,
      viewportController: viewportController,
      onEditNote: (_) {},
      onEditStyle: (_) {},
    );
  }
}

Widget _buildHarness({
  required MindMapController controller,
  required CanvasViewportController viewportController,
  required VoidCallback onCanvasBuild,
}) {
  final aether = AppTheme.aetherData(
    brightness: Brightness.light,
    seedColor: AppTheme.defaultSeed,
    density: AetherDensity.standard,
  );
  final canvasListenable = Listenable.merge(<Listenable>[controller]);
  final rootNode = controller.activeProject!.nodes[controller.activeProject!.rootNodeId]!;

  return MaterialApp(
    theme: AppTheme.enhanceMaterialTheme(aether.toThemeData()),
    builder: (context, inner) => AetherTheme(
      data: aether,
      child: AetherOverlayHost(child: inner!),
    ),
    home: Scaffold(
      body: Column(
        children: [
          ListenableBuilder(
            listenable: controller,
            builder: (context, _) => WorkbenchLeftHeaderPill(
              controller: controller,
              showLeftSidebar: false,
              runningHarnessCount: 0,
              onToggleLeftSidebar: () {},
              onProjectMenuChanged: (_) {},
              onCreateProject: () {},
              onAiGenerateProject: () {},
              onImportExport: () {},
              onRenameProject: () {},
              onDeleteProject: () {},
              onOpenGitHubAuth: () {},
              onOpenCloudSyncSettings: () {},
            ),
          ),
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: ListenableBuilder(
                    listenable: canvasListenable,
                    builder: (context, _) => _CountingCanvasWrapper(
                      onBuild: onCanvasBuild,
                      controller: controller,
                      viewportController: viewportController,
                    ),
                  ),
                ),
                SizedBox(
                  width: 360,
                  child: NodeAiChatTab(
                    controller: controller,
                    node: rootNode,
                    onOpenAiSettings: () {},
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

void main() {
  testWidgets(
    'AI 流式草稿、自动保存与 GitHub 同步期间 MindMapCanvas 零重建且状态指示器正常更新',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final storage = _ControllableMemStorage();
      final ai = _ControllableStreamAiService();
      Completer<void>? syncGate;
      var shaSeq = 1;
      String? lastRemoteSha;
      final mockClient = MockClient((request) async {
        if (request.url.path.contains('/contents/')) {
          if (request.method == 'GET') {
            if (lastRemoteSha != null) {
              return http.Response(
                jsonEncode(<String, dynamic>{'sha': lastRemoteSha}),
                200,
              );
            }
            return http.Response('Not Found', 404);
          }
          if (request.method == 'PUT') {
            final gate = syncGate;
            if (gate != null) {
              await gate.future;
            }
            lastRemoteSha = 'sha_${shaSeq++}';
            return http.Response(
              jsonEncode(<String, dynamic>{
                'content': <String, dynamic>{'sha': lastRemoteSha},
              }),
              200,
            );
          }
        }
        return http.Response('Not Found', 404);
      });

      final ctrl = MindMapController(
        storage: storage,
        aiService: ai,
        githubSyncService: GitHubSyncService(client: mockClient),
        persistAppearance: false,
        enableLocalBridge: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);

      ctrl.updateAiConfig(
        const AiConfig(
          apiKey: 'test-key',
          enableStreaming: true,
        ),
      );
      ctrl.updateGitHubSyncConfig(
        const GitHubSyncConfig(
          enabled: true,
          owner: 'alice',
          repo: 'exmind-vault',
          token: 'ghp_valid_token',
          autoSyncOnSave: false,
        ),
      );

      final vp = CanvasViewportController();
      var canvasBuilds = 0;
      await tester.pumpWidget(
        _buildHarness(
          controller: ctrl,
          viewportController: vp,
          onCanvasBuild: () => canvasBuilds++,
        ),
      );
      await tester.pumpAndSettle();

      final rootId = ctrl.activeProject!.rootNodeId;

      // 1) AI streaming: 20 chunks should trigger 0 MindMapCanvas rebuilds while
      //    updating streaming draft text live in NodeAiChatTab.
      final sendFuture = ctrl.sendNodeChatMessage(rootId, '请分析当前导图');
      await tester.pump();
      // Wait for initial draft creation (after buildAiContextBundle).
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();

      final buildsBeforeStreamChunks = canvasBuilds;
      var draftRevisions = 0;
      void onDraftRev() => draftRevisions++;
      ctrl.aiStreamingDraftsRevision.addListener(onDraftRev);
      addTearDown(() => ctrl.aiStreamingDraftsRevision.removeListener(onDraftRev));

      for (var i = 1; i <= 20; i++) {
        ai.streamController!.add(AiStreamChunk(contentDelta: '片段$i ', done: true));
        await tester.pump();
      }

      expect(canvasBuilds, buildsBeforeStreamChunks);
      expect(draftRevisions, greaterThanOrEqualTo(20));
      expect(
        ctrl.nodeChatStreamingDraft(rootId)?.content,
        contains('片段20'),
      );
      expect(find.textContaining('片段20'), findsOneWidget);

      await ai.streamController!.close();
      await sendFuture;
      await tester.pumpAndSettle();

      // 2) Autosave cycle: toggling isSaving true -> false triggers 0
      //    MindMapCanvas rebuilds while save AetherBadge tone updates; because
      //    the new project has never been pushed to GitHub yet, 「待同步」 stays
      //    visible until the first GitHub push in 3a succeeds.
      ctrl.renameNode(rootId, '待自动保存节点');
      await tester.pump();
      expect(find.text('待同步'), findsOneWidget);
      final buildsBeforeSave = canvasBuilds;

      storage.saveGate = Completer<void>();
      final saveFuture = ctrl.flushSave(scheduleAutoSync: false);
      await tester.pump();

      expect(ctrl.isSaving, isTrue);
      expect(canvasBuilds, buildsBeforeSave);
      final savingBadges = tester.widgetList<AetherBadge>(find.byType(AetherBadge));
      expect(
        savingBadges.any((b) => b.dot && b.tone == AetherTone.warning),
        isTrue,
      );

      storage.saveGate!.complete();
      storage.saveGate = null;
      await saveFuture;
      await tester.pump();

      expect(ctrl.isSaving, isFalse);
      expect(canvasBuilds, buildsBeforeSave);
      final savedBadges = tester.widgetList<AetherBadge>(find.byType(AetherBadge));
      expect(
        savedBadges.any((b) => b.dot && b.tone == AetherTone.success),
        isTrue,
      );
      // Local save completed, but this brand-new project has never been pushed
      // to GitHub yet (not in remoteShas), so the cloud badge stays 「待同步」
      // until the first push succeeds.
      expect(find.text('待同步'), findsOneWidget);
      expect(find.text('已同步'), findsNothing);

      // 3a) First GitHub push (new project added to remoteShas): notifies main
      //     controller once so home page cards refresh 「已云同步」 badge.
      final buildsBeforeFirstSync = canvasBuilds;
      final firstSyncGate = Completer<void>();
      syncGate = firstSyncGate;
      final firstSyncFuture = ctrl.pushActiveProjectToGitHub();
      await tester.pump();

      expect(ctrl.isSyncingGitHub, isTrue);
      expect(canvasBuilds, buildsBeforeFirstSync);
      expect(find.byType(AetherBusyIndicator), findsOneWidget);
      expect(find.text('同步中'), findsOneWidget);

      firstSyncGate.complete();
      syncGate = null;
      final firstPushRes = await firstSyncFuture;
      expect(firstPushRes.outcome, GitHubPushOutcome.synced);
      await tester.pump();

      expect(ctrl.isSyncingGitHub, isFalse);
      expect(
        ctrl.githubSyncConfig.remoteShas.containsKey(ctrl.activeProject!.id),
        isTrue,
      );
      expect(canvasBuilds, buildsBeforeFirstSync + 1);
      expect(find.byType(AetherBusyIndicator), findsNothing);
      expect(find.text('已同步'), findsOneWidget);

      // 3b) Subsequent GitHub sync cycle (already in remoteShas): toggling
      //     isSyncingGitHub true -> false triggers 0 MindMapCanvas rebuilds
      //     while sync busy indicator updates.
      final buildsBeforeSteadySync = canvasBuilds;
      final steadySyncGate = Completer<void>();
      syncGate = steadySyncGate;
      final steadySyncFuture = ctrl.pushActiveProjectToGitHub();
      await tester.pump();

      expect(ctrl.isSyncingGitHub, isTrue);
      expect(canvasBuilds, buildsBeforeSteadySync);
      expect(find.byType(AetherBusyIndicator), findsOneWidget);
      expect(find.text('同步中'), findsOneWidget);

      steadySyncGate.complete();
      syncGate = null;
      final steadyPushRes = await steadySyncFuture;
      expect(steadyPushRes.outcome, GitHubPushOutcome.synced);
      await tester.pump();

      expect(ctrl.isSyncingGitHub, isFalse);
      expect(canvasBuilds, buildsBeforeSteadySync);
      expect(find.byType(AetherBusyIndicator), findsNothing);
      expect(find.text('已同步'), findsOneWidget);
    },
  );

  testWidgets(
    'SyncConflictAuditDialog 打开期间静默推送后实时刷新审计计数与审计日志',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final storage = _ControllableMemStorage();
      final ai = _ControllableStreamAiService();
      var shaSeq = 1;
      String? lastRemoteSha;
      final mockClient = MockClient((request) async {
        if (request.url.path.contains('/contents/')) {
          if (request.method == 'GET') {
            if (lastRemoteSha != null) {
              return http.Response(
                jsonEncode(<String, dynamic>{'sha': lastRemoteSha}),
                200,
              );
            }
            return http.Response('Not Found', 404);
          }
          if (request.method == 'PUT') {
            lastRemoteSha = 'sha_${shaSeq++}';
            return http.Response(
              jsonEncode(<String, dynamic>{
                'content': <String, dynamic>{'sha': lastRemoteSha},
              }),
              200,
            );
          }
        }
        return http.Response('Not Found', 404);
      });

      final ctrl = MindMapController(
        storage: storage,
        aiService: ai,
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
          token: 'ghp_valid_token',
          autoSyncOnSave: false,
        ),
      );

      // Initial push so the project is already in remoteShas (next push will
      // NOT call _safeNotify() on the main controller).
      final firstRes = await ctrl.pushActiveProjectToGitHub();
      expect(firstRes.outcome, GitHubPushOutcome.synced);
      expect(ctrl.syncAuditLog.length, 1);

      final aether = AppTheme.aetherData(
        brightness: Brightness.light,
        seedColor: AppTheme.defaultSeed,
        density: AetherDensity.standard,
      );
      late BuildContext hostContext;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.enhanceMaterialTheme(aether.toThemeData()),
          builder: (context, inner) => AetherTheme(
            data: aether,
            child: AetherOverlayHost(child: inner!),
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                hostContext = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      unawaited(
        showSyncConflictAuditDialog(
          hostContext,
          controller: ctrl,
          initialTab: 1,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('同步审计 (1)'), findsOneWidget);

      // Push again while the dialog remains open: main controller does not
      // notify, yet isSyncingGitHubListenable refreshes the open dialog live.
      var mainNotifies = 0;
      void onMainNotify() => mainNotifies++;
      ctrl.addListener(onMainNotify);
      addTearDown(() => ctrl.removeListener(onMainNotify));

      final secondRes = await ctrl.pushActiveProjectToGitHub();
      expect(secondRes.outcome, GitHubPushOutcome.synced);
      await tester.pumpAndSettle();

      expect(mainNotifies, 0);
      expect(ctrl.syncAuditLog.length, 2);
      expect(find.text('同步审计 (2)'), findsOneWidget);
    },
  );

  test('保存失败、同步冲突仍会触发主控制器 notifyListeners，且销毁后异步完成不抛错', () async {
    final storage = _ControllableMemStorage();
    final ai = _ControllableStreamAiService();
    var returnConflict = false;
    MindMapProject? remoteConflictProject;
    final mockClient = MockClient((request) async {
      if (request.url.path.contains('/contents/')) {
        if (request.method == 'GET') {
          final conflictProject = remoteConflictProject;
          if (returnConflict && conflictProject != null) {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'sha': 'sha_remote_conflict',
                'content': base64Encode(
                  utf8.encode(
                    jsonEncode(conflictProject.toJson()),
                  ),
                ),
              }),
              200,
            );
          }
          return http.Response('Not Found', 404);
        }
        if (request.method == 'PUT') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'content': <String, dynamic>{'sha': 'sha_1'},
            }),
            200,
          );
        }
      }
      return http.Response('Not Found', 404);
    });

    final ctrl = MindMapController(
      storage: storage,
      aiService: ai,
      githubSyncService: GitHubSyncService(client: mockClient),
      persistAppearance: false,
      enableLocalBridge: false,
    );
    await ctrl.initialize();

    ctrl.updateGitHubSyncConfig(
      const GitHubSyncConfig(
        enabled: true,
        owner: 'alice',
        repo: 'exmind-vault',
        token: 'ghp_valid_token',
        autoSyncOnSave: false,
      ),
    );

    var notifyCount = 0;
    ctrl.addListener(() => notifyCount++);

    // Save error must still notify broader listeners.
    ctrl.renameNode(ctrl.activeProject!.rootNodeId, '触发保存失败');
    final beforeSaveErr = notifyCount;
    storage.failNextSave = true;
    await ctrl.flushSave(scheduleAutoSync: false);
    expect(ctrl.lastSaveError, isNotNull);
    expect(notifyCount, greaterThan(beforeSaveErr));

    // Recovering from save error must also notify broader listeners.
    final beforeSaveRecover = notifyCount;
    await ctrl.flushSave(scheduleAutoSync: false);
    expect(ctrl.lastSaveError, isNull);
    expect(notifyCount, greaterThan(beforeSaveRecover));

    // Conflict during GitHub push must still notify broader listeners.
    remoteConflictProject = ctrl.activeProject!.copyWith(name: '远端冲突版本');
    returnConflict = true;
    final beforeConflict = notifyCount;
    final conflictRes = await ctrl.pushActiveProjectToGitHub();
    expect(conflictRes.outcome, GitHubPushOutcome.conflict);
    expect(ctrl.pendingSyncConflict, isNotNull);
    expect(notifyCount, greaterThan(beforeConflict));

    // Disposing while save & sync are in flight must not throw.
    returnConflict = false;
    ctrl.renameNode(ctrl.activeProject!.rootNodeId, '销毁前未完成保存');
    storage.saveGate = Completer<void>();
    final pendingSave = ctrl.flushSave(scheduleAutoSync: false);
    ctrl.dispose();
    storage.saveGate!.complete();
    await expectLater(pendingSave, completes);
  });
}
