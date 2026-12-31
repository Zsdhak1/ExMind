import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/models/ai_config.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/services/ai_document_reader_service.dart';
import 'package:exmind/services/ai_service.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/node_inspector.dart';
import 'package:exmind/ui/settings_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemoryStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> _projects = <String, MindMapProject>{};
  final Map<String, NodeChatHistory> _chats = <String, NodeChatHistory>{};

  void seedProject(MindMapProject project) {
    _projects[project.id] = project;
    _index = ProjectIndex(
      projects: <ProjectSummary>[
        ProjectSummary(
          id: project.id,
          name: project.name,
          nodeCount: project.nodes.length,
          updatedAt: project.updatedAt,
        ),
      ],
      lastActiveProjectId: project.id,
    );
  }

  void seedChat(String projectId, String nodeId, List<ChatMessage> messages) {
    final key = MindMapController.chatStorageKey(projectId, nodeId);
    _chats[key] = NodeChatHistory(
      nodeId: key,
      messages: messages,
      updatedAt: DateTime.now().toUtc(),
    );
  }

  @override
  Future<void> deleteNodeChat(String chatKey) async => _chats.remove(chatKey);

  @override
  Future<void> deleteProject(String projectId) async =>
      _projects.remove(projectId);

  @override
  Future<void> deleteProjectChats(
    String projectId,
    Iterable<String> nodeIds,
  ) async {
    final prefix = '${projectId}__';
    _chats.removeWhere((k, _) => k.startsWith(prefix));
  }

  @override
  Future<String> getStorageDescription() async => '内存测试存储';

  @override
  Future<ProjectIndex> loadIndex() async => _index;

  @override
  Future<NodeChatHistory?> loadNodeChat(String nodeId) async => _chats[nodeId];

  @override
  Future<MindMapProject?> loadProject(String projectId) async =>
      _projects[projectId];

  @override
  Future<void> saveIndex(ProjectIndex index) async => _index = index;

  @override
  Future<void> saveNodeChat(NodeChatHistory history) async =>
      _chats[history.nodeId] = history;

  @override
  Future<void> saveProject(MindMapProject project) async =>
      _projects[project.id] = project;
}

class _FakeEnhancedAiService implements EnhancedAiService {
  StreamController<AiStreamChunk>? activeStreamController;
  AiCancellationToken? lastCancelToken;
  int extractBranchCalls = 0;

  @override
  Future<String> testConnection(AiConfig config) async => '连接成功';

  @override
  Future<List<String>> fetchAvailableModels(AiConfig config) async =>
      const <String>['deepseek-chat', 'deepseek-reasoner'];

  @override
  Future<AiDraftNode> generateMindMap(
    AiConfig config, {
    required String prompt,
  }) async =>
      const AiDraftNode(title: '测试导图');

  @override
  Future<List<AiDraftNode>> decomposeNode(
    AiConfig config, {
    required String contextSummary,
    required String nodeTitle,
    String? instruction,
  }) async =>
      const <AiDraftNode>[
        AiDraftNode(title: '拆解子任务 1', isTask: true),
      ];

  @override
  Future<List<AiDraftNode>> extractBranchFromDocument(
    AiConfig config, {
    required String contextSummary,
    required String nodeTitle,
    List<AiImageAttachment> images = const <AiImageAttachment>[],
    String? instruction,
  }) async {
    extractBranchCalls++;
    return const <AiDraftNode>[
      AiDraftNode(title: '文档提炼核心结论', isTask: false),
      AiDraftNode(title: '跟进落地清单', isTask: true),
    ];
  }

  @override
  Future<String> chatWithNode(
    AiConfig config, {
    required String contextSummary,
    required List<ChatMessage> history,
    required String userMessage,
  }) async =>
      '普通回复：$userMessage';

  @override
  Future<String> chatWithNodeMultimodal(
    AiConfig config, {
    required String contextSummary,
    required List<ChatMessage> history,
    required String userMessage,
    List<AiImageAttachment> images = const <AiImageAttachment>[],
    bool requestStructuredProposal = false,
  }) async =>
      '多模态回复：$userMessage';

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
    lastCancelToken = cancelToken;
    final ctrl = StreamController<AiStreamChunk>();
    activeStreamController = ctrl;
    cancelToken?.addListener(() {
      if (!ctrl.isClosed) {
        unawaited(ctrl.close());
      }
    });
    return ctrl.stream;
  }

  @override
  Future<String> generateStarSummary(
    AiConfig config, {
    required String deliverablesContext,
    required String styleLabel,
    String? customFocus,
  }) async =>
      '# 总结';

  @override
  void close() {
    if (activeStreamController != null && !activeStreamController!.isClosed) {
      unawaited(activeStreamController!.close());
    }
  }
}

AiConfig _multiProviderConfig() {
  return const AiConfig(
    providers: <AiProviderProfile>[
      AiProviderProfile(
        id: 'deepseek',
        name: 'DeepSeek',
        baseUrl: 'https://api.deepseek.com/v1',
        apiKey: 'sk-ds-test',
        models: <AiModelEntry>[
          AiModelEntry(id: 'deepseek-chat', supportsStreaming: true),
          AiModelEntry(
            id: 'deepseek-reasoner',
            supportsStreaming: true,
            supportsReasoning: true,
          ),
        ],
      ),
      AiProviderProfile(
        id: 'openai',
        name: 'OpenAI',
        baseUrl: 'https://api.openai.com/v1',
        apiKey: 'sk-oa-test',
        models: <AiModelEntry>[
          AiModelEntry(
            id: 'gpt-4o-mini',
            supportsVision: true,
            supportsStreaming: true,
          ),
          AiModelEntry(
            id: 'gpt-4o',
            supportsVision: true,
            supportsStreaming: true,
          ),
        ],
      ),
    ],
    activeProviderId: 'deepseek',
    activeModelId: 'deepseek-chat',
    reasoningEffort: AiReasoningEffort.off,
  );
}

MindMapProject _buildRichTestProject({String? tempFilePath}) {
  final now = DateTime(2026, 1, 1).toUtc();
  // 1x1 透明 PNG 的最小合法 base64，用于无磁盘依赖测试图片视觉上下文
  const tinyPngBase64 =
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';

  final nodes = <String, MindNode>{
    'root': MindNode(
      id: 'root',
      parentId: null,
      title: 'ExMind 核心规划',
      childrenIds: const <String>[
        'node_backend',
        'node_frontend',
        'file_node',
        'img_node',
        'code_node',
      ],
      createdAt: now,
      updatedAt: now,
    ),
    'node_backend': MindNode(
      id: 'node_backend',
      parentId: 'root',
      title: '后端架构',
      childrenIds: const <String>['node_api'],
      createdAt: now,
      updatedAt: now,
    ),
    'node_api': MindNode(
      id: 'node_api',
      parentId: 'node_backend',
      title: '流式协议接口',
      createdAt: now,
      updatedAt: now,
    ),
    'node_frontend': MindNode(
      id: 'node_frontend',
      parentId: 'root',
      title: '前端交互',
      createdAt: now,
      updatedAt: now,
    ),
    'file_node': MindNode(
      id: 'file_node',
      parentId: 'root',
      title: '需求说明书.md',
      kind: NodeKind.file,
      payload: NodePayload(
        fileRef: AttachmentRef(
          id: 'f1',
          name: '需求说明书.md',
          localPath: tempFilePath,
          mimeType: 'text/markdown',
        ),
      ),
      createdAt: now,
      updatedAt: now,
    ),
    'img_node': MindNode(
      id: 'img_node',
      parentId: 'root',
      title: '系统架构草图.png',
      kind: NodeKind.image,
      payload: NodePayload(
        thumbnailBase64: tinyPngBase64,
        thumbnailMime: 'image/png',
      ),
      createdAt: now,
      updatedAt: now,
    ),
    'code_node': MindNode(
      id: 'code_node',
      parentId: 'root',
      title: '增量布局计算',
      kind: NodeKind.code,
      payload: NodePayload(
        codeLanguage: 'dart',
        codeContent: 'int sum(int a, int b) => a + b;',
      ),
      createdAt: now,
      updatedAt: now,
    ),
  };

  return MindMapProject(
    id: 'proj_ai_panel',
    name: 'ExMind 核心规划',
    rootNodeId: 'root',
    nodes: nodes,
    createdAt: now,
    updatedAt: now,
  );
}

Widget _wrapNarrowInspector({
  required MindMapController controller,
  double sidebarWidth = 268,
  ValueChanged<String>? onFocusNode,
  VoidCallback? onOpenAiSettings,
}) {
  final aether = AppTheme.aetherData(brightness: Brightness.light);
  return MaterialApp(
    theme: AppTheme.enhanceMaterialTheme(aether.toThemeData()),
    home: AetherTheme(
      data: aether,
      child: AetherOverlayHost(
        child: AetherToastManager(
          child: Scaffold(
            body: Align(
              alignment: Alignment.centerRight,
              child: SizedBox(
                width: sidebarWidth,
                height: 820,
                child: AnimatedBuilder(
                  animation: controller,
                  builder: (context, _) => NodeInspector(
                    controller: controller,
                    tabIndex: 3,
                    onTabChanged: (_) {},
                    onClose: () {},
                    onOpenAiSettings: onOpenAiSettings ?? () {},
                    onOpenMcpSettings: () {},
                    onFocusNode: onFocusNode,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets(
    '268px 窄侧栏：跨服务商选模型、思考强度切换与上下文范围切换均零溢出',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final storage = _MemoryStorage()..seedProject(_buildRichTestProject());
      final ai = _FakeEnhancedAiService();
      final ctrl = MindMapController(
        storage: storage,
        aiService: ai,
        initialAiConfig: _multiProviderConfig(),
        persistAppearance: false,
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();
      ctrl.selectNode('node_backend');

      await tester.pumpWidget(_wrapNarrowInspector(controller: ctrl));
      await tester.pumpAndSettle();

      // 1. 验证模型选择器展示真实模型名，展开后列出多个供应商模型并支持切换
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('ai_panel_model_picker')),
          matching: find.text('deepseek-chat'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('ai_panel_model_picker')));
      await tester.pumpAndSettle();
      expect(find.text('DeepSeek'), findsOneWidget);
      expect(find.text('OpenAI'), findsOneWidget);
      expect(find.text('deepseek-reasoner'), findsOneWidget);
      expect(find.text('gpt-4o-mini'), findsOneWidget);
      expect(find.text('gpt-4o'), findsOneWidget);

      await tester.tap(find.text('gpt-4o'));
      await tester.pumpAndSettle();
      expect(ctrl.aiConfig.activeProvider.id, 'openai');
      expect(ctrl.aiConfig.activeModel.id, 'gpt-4o');
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('ai_panel_model_picker')),
          matching: find.text('gpt-4o'),
        ),
        findsOneWidget,
      );

      // 2. 验证思考强度从 off -> high 切换
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('ai_panel_reasoning_picker')),
          matching: find.text('思考: 关闭'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('ai_panel_reasoning_picker')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('高'));
      await tester.pumpAndSettle();
      expect(ctrl.aiConfig.reasoningEffort, AiReasoningEffort.high);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('ai_panel_reasoning_picker')),
          matching: find.text('思考: 高'),
        ),
        findsOneWidget,
      );

      // 3. 验证上下文范围切换：当前节点 -> 当前分支 -> 整张导图
      expect(ctrl.aiContextScope, AiContextScope.nodeOnly);
      expect(find.textContaining('上下文: 1 节点'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('ai_panel_context_scope')),
          matching: find.text('当前分支'),
        ),
      );
      await tester.pumpAndSettle();
      expect(ctrl.aiContextScope, AiContextScope.branchSubtree);
      expect(find.textContaining('上下文: 2 节点'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('ai_panel_context_scope')),
          matching: find.text('整张导图'),
        ),
      );
      await tester.pumpAndSettle();
      expect(ctrl.aiContextScope, AiContextScope.wholeMap);
      expect(find.textContaining('上下文: 7 节点'), findsOneWidget);

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '268px 窄侧栏：上下文来源芯片可切换排除、视觉提示联动且动态快捷提问随节点类型自适应',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final storage = _MemoryStorage()..seedProject(_buildRichTestProject());
      final ai = _FakeEnhancedAiService();
      final ctrl = MindMapController(
        storage: storage,
        aiService: ai,
        initialAiConfig: _multiProviderConfig(),
        persistAppearance: false,
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();
      ctrl.selectNode('file_node');

      await tester.pumpWidget(
        _wrapNarrowInspector(controller: ctrl, sidebarWidth: 252),
      );
      await tester.pumpAndSettle();

      // 1. 文件节点：252px 极限宽度下展示「读取并提炼分支」按钮、文档快捷提问与可勾选文件来源芯片
      final extractBtn =
          find.byKey(const ValueKey('ai_extract_document_branch_btn'));
      expect(extractBtn, findsOneWidget);
      expect(find.text('读取并提炼分支'), findsOneWidget);
      expect(find.text('总结这份文档的核心要点'), findsOneWidget);
      expect(find.text('从文档提炼思维导图分支'), findsOneWidget);

      const fileSourceId = 'file:file_node:f1';
      final fileChip = find.byKey(
        const ValueKey('ai_context_source_$fileSourceId'),
      );
      expect(fileChip, findsOneWidget);
      expect(ctrl.aiExcludedSourceIds.contains(fileSourceId), isFalse);

      await tester.tap(fileChip);
      await tester.pumpAndSettle();
      expect(ctrl.aiExcludedSourceIds.contains(fileSourceId), isTrue);

      await tester.tap(fileChip);
      await tester.pumpAndSettle();
      expect(ctrl.aiExcludedSourceIds.contains(fileSourceId), isFalse);

      await tester.tap(extractBtn);
      await tester.pumpAndSettle();
      expect(ai.extractBranchCalls, 1);
      expect(ctrl.hasPendingAiReview, isTrue);

      // 2. 图片节点：非视觉模型时展示视觉提示与图片快捷提问；切换视觉模型后提示消失
      ctrl.selectNode('img_node');
      await tester.pumpAndSettle();

      const imgSourceId = 'image:img_node';
      expect(
        find.byKey(const ValueKey('ai_context_source_$imgSourceId')),
        findsOneWidget,
      );
      expect(find.text('提取图片中的文字与核心信息'), findsOneWidget);
      expect(
        find.text('当前模型未启用视觉识图，可在上方切换视觉模型直接读图'),
        findsOneWidget,
      );

      ctrl.selectAiModel('openai', 'gpt-4o');
      await tester.pumpAndSettle();
      expect(
        find.text('当前模型未启用视觉识图，可在上方切换视觉模型直接读图'),
        findsNothing,
      );

      // 3. 代码节点：动态切换为代码快捷提问
      ctrl.selectNode('code_node');
      await tester.pumpAndSettle();
      expect(find.text('解释这段代码的核心逻辑'), findsOneWidget);
      expect(find.text('审查潜在 Bug 与边界风险'), findsOneWidget);

      // 推进 Toast 计时器避免残留 Timer
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '268px 窄侧栏：助手气泡渲染折叠思考过程、Markdown、[[节点名]] 定位跳转、提案应用与流式停止',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final project = _buildRichTestProject();
      final storage = _MemoryStorage()..seedProject(project);
      final now = DateTime(2026, 1, 2).toUtc();
      storage.seedChat(
        project.id,
        'root',
        <ChatMessage>[
          ChatMessage(
            id: 'm_user',
            role: 'user',
            content: '请帮我分析架构并给出修改提案',
            createdAt: now,
          ),
          ChatMessage(
            id: 'm_assistant',
            role: 'assistant',
            content:
                '### 架构建议\n优先梳理 [[后端架构]] 与 [[前端交互]] 之间的数据契约。\n- 补齐增量流式渲染',
            createdAt: now.add(const Duration(seconds: 2)),
            reasoning: '先检查当前分支结构，再确定前后端解耦优先级。',
            modelName: 'deepseek-reasoner',
            attachedContextLabels: const <String>['需求说明书.md'],
            actionProposal: const AiActionProposal(
              id: 'prop_1',
              summary: '补充核心研发子任务',
              addChildren: <AiDraftNode>[
                AiDraftNode(title: '接入流式响应', isTask: true),
                AiDraftNode(title: '编写回归单测', isTask: true),
              ],
              appendNote: 'AI 提案已补充验收标准',
            ),
          ),
        ],
      );

      final ai = _FakeEnhancedAiService();
      final ctrl = MindMapController(
        storage: storage,
        aiService: ai,
        initialAiConfig: _multiProviderConfig(),
        persistAppearance: false,
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();
      ctrl.selectNode('root');

      final focusedIds = <String>[];
      await tester.pumpWidget(
        _wrapNarrowInspector(
          controller: ctrl,
          onFocusNode: focusedIds.add,
        ),
      );
      await tester.pumpAndSettle();

      // 1. 折叠思考过程：默认收起，点击展开显示内容
      final reasoningKey = const ValueKey('ai_msg_reasoning_m_assistant');
      expect(find.byKey(reasoningKey), findsOneWidget);
      expect(find.textContaining('先检查当前分支结构'), findsNothing);

      await tester.tap(find.byKey(reasoningKey));
      await tester.pumpAndSettle();
      expect(find.textContaining('先检查当前分支结构'), findsOneWidget);

      // 2. Markdown 标题渲染 + [[节点名]] 定位跳转芯片
      expect(find.text('架构建议'), findsOneWidget);
      final backendCite = find.text('定位: 后端架构');
      expect(backendCite, findsOneWidget);
      expect(find.text('定位: 前端交互'), findsOneWidget);

      await tester.ensureVisible(backendCite);
      await tester.tap(backendCite);
      await tester.pumpAndSettle();
      expect(focusedIds, <String>['node_backend']);

      // 3. 结构化提案预览卡与「应用到画布」按钮触发 applyAiActionProposal 并进入待审阅状态
      expect(
        find.byKey(const ValueKey('ai_proposal_card_m_assistant')),
        findsOneWidget,
      );
      expect(find.text('补充核心研发子任务'), findsOneWidget);
      final applyBtn =
          find.byKey(const ValueKey('ai_apply_proposal_m_assistant'));
      expect(applyBtn, findsOneWidget);
      expect(ctrl.hasPendingAiReview, isFalse);

      await tester.ensureVisible(applyBtn);
      await tester.tap(applyBtn);
      await tester.pumpAndSettle();

      expect(ctrl.hasPendingAiReview, isTrue);
      expect(ctrl.pendingAiReview!.totalCount, 2);
      expect(
        ctrl.activeProject!.nodes.values.any((n) => n.title == '接入流式响应'),
        isTrue,
      );
      expect(
        ctrl.activeProject!.nodes['root']!.note,
        contains('AI 提案已补充验收标准'),
      );
      expect(find.text('已应用'), findsOneWidget);

      // 4. 流式输出气泡 + 停止生成按钮
      await tester.enterText(find.byType(EditableText).last, '继续分析性能');
      await tester.tap(find.bySemanticsLabel('发送 AI 对话消息'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(
        find.byKey(const ValueKey('ai_stop_generation_btn')),
        findsOneWidget,
      );
      ai.activeStreamController!.add(
        const AiStreamChunk(
          reasoningDelta: '正在评估渲染帧率瓶颈',
          contentDelta: '建议对长列表使用懒构建。',
        ),
      );
      await tester.pump(const Duration(milliseconds: 60));

      expect(
        find.byKey(const ValueKey('ai_streaming_reasoning')),
        findsOneWidget,
      );
      expect(find.textContaining('建议对长列表使用懒构建'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('ai_stop_generation_btn')));
      await tester.pumpAndSettle();

      expect(ai.lastCancelToken?.isCancelled, isTrue);
      expect(find.byKey(const ValueKey('ai_stop_generation_btn')), findsNothing);
      expect(
        ctrl.nodeChatMessages('root').last.content,
        contains('建议对长列表使用懒构建'),
      );

      // 推进 Toast 计时器避免残留 Timer
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'AI 面板切换上下文范围与抓取网页开关会持久化并在重启后恢复',
    (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final storage = _MemoryStorage();
      final project = MindMapProject.createEmpty(id: 'p_persist', name: '持久化测试');
      final root = project.nodes['root']!.copyWith(
        kind: NodeKind.link,
        payload: NodePayload(linkUrl: 'https://example.com/spec'),
      );
      storage.seedProject(
        project.copyWith(
          nodes: <String, MindNode>{...project.nodes, 'root': root},
        ),
      );

      final ctrl = MindMapController(
        storage: storage,
        aiService: _FakeEnhancedAiService(),
        persistAppearance: true,
        enableLocalBridge: false,
      );
      await tester.runAsync(() => ctrl.initialize());
      ctrl.updateAiConfig(_multiProviderConfig());
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        _wrapNarrowInspector(controller: ctrl, sidebarWidth: 320),
      );
      await tester.pumpAndSettle();

      // 在 AI 面板中切换上下文范围与抓取网页开关
      await tester.tap(find.text('当前分支'));
      await tester.pumpAndSettle();
      expect(ctrl.aiContextScope, AiContextScope.branchSubtree);

      final fetchToggle = find.byKey(const ValueKey('ai_fetch_web_links_toggle'));
      expect(fetchToggle, findsOneWidget);
      await tester.tap(fetchToggle);
      await tester.pumpAndSettle();
      expect(ctrl.aiFetchWebLinks, isTrue);

      // 推进防抖计时器完成 SharedPreferences 写入
      await tester.pump(const Duration(milliseconds: 350));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });

      final reloaded = MindMapController(
        storage: storage,
        aiService: _FakeEnhancedAiService(),
        persistAppearance: true,
        enableLocalBridge: false,
      );
      await tester.runAsync(() => reloaded.initialize());
      addTearDown(reloaded.dispose);

      expect(reloaded.aiContextScope, AiContextScope.branchSubtree);
      expect(reloaded.aiFetchWebLinks, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'SettingsPage 温度滑块支持 0.0-1.5（15 档）且 AI 修改写入方式可切换',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final storage = _MemoryStorage();
      storage.seedProject(
        MindMapProject.createEmpty(id: 'p_settings', name: '设置测试'),
      );
      final ctrl = MindMapController(
        storage: storage,
        aiService: _FakeEnhancedAiService(),
        persistAppearance: false,
        enableLocalBridge: false,
      );
      await ctrl.initialize();
      ctrl.updateAiConfig(_multiProviderConfig().copyWith(temperature: 1.4));
      addTearDown(ctrl.dispose);

      final aether = AppTheme.aetherData(brightness: Brightness.light);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.enhanceMaterialTheme(aether.toThemeData()),
          home: AetherTheme(
            data: aether,
            child: AetherOverlayHost(
              child: AetherToastManager(
                child: Scaffold(
                  body: Center(
                    child: SizedBox(
                      width: 880,
                      height: 760,
                      child: SettingsPage(
                        controller: ctrl,
                        focusAiSection: true,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final sliderFinder =
          find.byKey(const ValueKey('settings_ai_temperature_slider'));
      await tester.ensureVisible(sliderFinder);
      await tester.pumpAndSettle();

      final slider = tester.widget<AetherSlider>(sliderFinder);
      expect(slider.min, 0.0);
      expect(slider.max, 1.5);
      expect(slider.divisions, 15);
      expect(slider.value, closeTo(1.4, 1e-6));
      expect(find.text('1.4'), findsOneWidget);

      // 触发 onChanged 设置到上限 1.5，验证展示与控制器更新无越界错误
      slider.onChanged!(1.5);
      await tester.pumpAndSettle();
      expect(ctrl.aiConfig.temperature, closeTo(1.5, 1e-6));
      expect(find.text('1.5'), findsOneWidget);

      // 切换 AI 修改写入方式为直接写入
      final modeFinder =
          find.byKey(const ValueKey('settings_ai_edit_confirmation_mode'));
      await tester.ensureVisible(modeFinder);
      await tester.pumpAndSettle();
      expect(
        ctrl.aiConfig.editConfirmationMode,
        AiEditConfirmationMode.reviewBeforeApply,
      );

      await tester.tap(
        find.descendant(of: modeFinder, matching: find.text('直接写入')),
      );
      await tester.pumpAndSettle();
      expect(
        ctrl.aiConfig.editConfirmationMode,
        AiEditConfirmationMode.directApplyWithUndo,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
