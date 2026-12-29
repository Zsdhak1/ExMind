import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/models/ai_config.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/services/ai_service.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/workbench_page.dart';
import 'package:flutter_test/flutter_test.dart';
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

class _FakeAiService implements AiService {
  @override
  Future<String> testConnection(AiConfig config) async => 'ok';

  @override
  Future<AiDraftNode> generateMindMap(
    AiConfig config, {
    required String prompt,
  }) async =>
      const AiDraftNode(title: 'Generated');

  @override
  Future<List<AiDraftNode>> decomposeNode(
    AiConfig config, {
    required String contextSummary,
    required String nodeTitle,
    String? instruction,
  }) async {
    return const <AiDraftNode>[
      AiDraftNode(title: 'AI建议A', isTask: true),
      AiDraftNode(title: 'AI建议B', isTask: true),
      AiDraftNode(title: 'AI建议C', isTask: true),
    ];
  }

  @override
  Future<String> chatWithNode(
    AiConfig config, {
    required String contextSummary,
    required List<ChatMessage> history,
    required String userMessage,
  }) async =>
      '- 回复项';

  @override
  Future<String> generateStarSummary(
    AiConfig config, {
    required String deliverablesContext,
    required String styleLabel,
    String? customFocus,
  }) async =>
      '# STAR';

  @override
  void close() {}
}

Widget _wrapApp(Widget child) {
  final aether = AppTheme.aetherData(
    brightness: Brightness.light,
    seedColor: AppTheme.defaultSeed,
    density: AetherDensity.standard,
  );
  return MaterialApp(
    theme: AppTheme.enhanceMaterialTheme(aether.toThemeData()),
    builder: (context, inner) => AetherTheme(
      data: aether,
      child: inner!,
    ),
    home: AetherOverlayHost(child: child),
  );
}

void main() {
  testWidgets('画布 AI 新节点审阅栏支持单节点勾选、仅保留选中、全部接受与全部拒绝（含 360px 窄屏零溢出）',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final storage = _MemStorage();
    final ctrl = MindMapController(
      storage: storage,
      aiService: _FakeAiService(),
      initialAiConfig: const AiConfig(apiKey: 'sk-test', model: 'deepseek-chat'),
      persistAppearance: false,
      enableLocalBridge: false,
    );
    await ctrl.initialize();
    addTearDown(ctrl.dispose);

    await tester.pumpWidget(
      _wrapApp(
        WorkbenchPage(
          controller: ctrl,
          enableAutoOnboarding: false,
          persistOnboarding: false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final rootId = ctrl.activeProject!.rootNodeId;
    final initialCount = ctrl.activeProject!.nodes.length;

    // 1. 触发 AI 拆解 -> 出现画布底部审阅栏与节点角标
    final added = await ctrl.decomposeNodeWithAi(rootId);
    expect(added, 3);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('ai_pending_review_bar')), findsOneWidget);
    expect(find.text('仅保留选中 (3)'), findsOneWidget);

    final pendingIds = ctrl.pendingAiReview!.pendingNodeIds.toList();
    expect(pendingIds.length, 3);
    expect(
      find.byKey(ValueKey('pending_ai_toggle_${pendingIds.first}')),
      findsOneWidget,
    );

    // 2. 取消勾选 1 个节点后点「仅保留选中」-> 只保留其余 2 个节点
    ctrl.togglePendingAiNodeKept(pendingIds.first);
    await tester.pumpAndSettle();
    expect(find.text('仅保留选中 (2)'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ai_review_keep_selected_btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('ai_pending_review_bar')), findsNothing);
    expect(ctrl.activeProject!.nodes.length, initialCount + 2);
    expect(ctrl.activeProject!.nodes.containsKey(pendingIds.first), isFalse);

    // 3. 再次拆解并测试「全部拒绝」+ 360px 窄屏零溢出
    await tester.binding.setSurfaceSize(const Size(360, 740));
    await ctrl.decomposeNodeWithAi(rootId);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('ai_pending_review_bar')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('ai_review_reject_all_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai_pending_review_bar')), findsNothing);
    expect(ctrl.activeProject!.nodes.length, initialCount + 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('在线分享预览横幅支持「退出预览」还原原工作区，以及「保存到我的 ExMind」克隆落盘（含 360px 零溢出）',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final storage = _MemStorage();
    final ctrl = MindMapController(
      storage: storage,
      persistAppearance: false,
      enableLocalBridge: false,
    );
    await ctrl.initialize();
    addTearDown(ctrl.dispose);

    final originalProjectId = ctrl.activeProject!.id;
    final initialProjectCount = ctrl.projects.length;

    await tester.pumpWidget(
      _wrapApp(
        WorkbenchPage(
          controller: ctrl,
          enableAutoOnboarding: false,
          persistOnboarding: false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final shared = MindMapProject.createStarter().copyWith(
      id: 'shared_orig',
      name: '朋友分享的旅行规划',
    );

    // 1. 进入分享预览 -> 横幅出现，不写入本地项目列表
    ctrl.enterSharedPreviewMode(
      sharedProject: shared,
      shareId: 'share_abc123',
      expiresAt: DateTime.now().toUtc().add(const Duration(hours: 72)),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('shared_preview_banner')), findsOneWidget);
    expect(find.textContaining('朋友分享的旅行规划'), findsWidgets);
    expect(ctrl.projects.length, initialProjectCount);
    expect(tester.takeException(), isNull);

    // 2. 点击「退出预览」-> 恢复原项目
    await tester.tap(find.byKey(const ValueKey('exit_shared_preview_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('shared_preview_banner')), findsNothing);
    expect(ctrl.activeProject!.id, originalProjectId);

    // 3. 重新进入预览并点击「保存到我的 ExMind」-> 落盘为新项目并切换进入
    ctrl.enterSharedPreviewMode(
      sharedProject: shared,
      shareId: 'share_abc123',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('save_shared_to_exmind_btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('shared_preview_banner')), findsNothing);
    expect(ctrl.isViewingSharedProject, isFalse);
    expect(ctrl.projects.length, initialProjectCount + 1);
    expect(ctrl.activeProject!.name, '朋友分享的旅行规划');
    expect(storage.projects.containsKey(ctrl.activeProject!.id), isTrue);
    expect(tester.takeException(), isNull);
  });
}
