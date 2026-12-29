import 'dart:async';

import 'package:exmind/models/ai_config.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/services/ai_service.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> projects = <String, MindMapProject>{};
  final Map<String, NodeChatHistory> chats = <String, NodeChatHistory>{};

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
  Future<NodeChatHistory?> loadNodeChat(String nodeId) async => chats[nodeId];

  @override
  Future<MindMapProject?> loadProject(String projectId) async =>
      projects[projectId];

  @override
  Future<void> saveIndex(ProjectIndex index) async => _index = index;

  @override
  Future<void> saveNodeChat(NodeChatHistory history) async =>
      chats[history.nodeId] = history;

  @override
  Future<void> deleteNodeChat(String chatKey) async => chats.remove(chatKey);

  @override
  Future<void> deleteProjectChats(
    String projectId,
    Iterable<String> nodeIds,
  ) async {
    final prefix = '${projectId}__';
    chats.removeWhere(
      (key, _) =>
          key.startsWith(prefix) ||
          (key != 'root' && nodeIds.contains(key)),
    );
  }

  @override
  Future<void> saveProject(MindMapProject project) async =>
      projects[project.id] = project;
}

class _StubAiService implements AiService {
  bool shouldFailChat = false;
  bool closed = false;
  Completer<void>? decomposeGate;
  String? lastContextSummary;

  @override
  Future<String> testConnection(AiConfig config) async {
    return '连接成功（${config.model}）';
  }

  @override
  Future<AiDraftNode> generateMindMap(
    AiConfig config, {
    required String prompt,
  }) async {
    return AiDraftNode(
      title: '机器人竞赛冲刺',
      note: prompt,
      children: const <AiDraftNode>[
        AiDraftNode(
          title: '硬件与机械',
          children: <AiDraftNode>[
            AiDraftNode(title: '完成底盘与云台装配', isTask: true),
            AiDraftNode(title: '整理电源与线束防护', isTask: true),
          ],
        ),
        AiDraftNode(
          title: '控制与视觉联调',
          children: <AiDraftNode>[
            AiDraftNode(title: '打通串口通信协议', isTask: true),
            AiDraftNode(title: '完成靶场实测压测', isTask: true),
          ],
        ),
      ],
    );
  }

  @override
  Future<List<AiDraftNode>> decomposeNode(
    AiConfig config, {
    required String contextSummary,
    required String nodeTitle,
    String? instruction,
  }) async {
    lastContextSummary = contextSummary;
    if (decomposeGate != null) {
      await decomposeGate!.future;
    }
    return const <AiDraftNode>[
      AiDraftNode(title: '明确接口字段清单', isTask: true, note: '确认前后端对齐'),
      AiDraftNode(title: '补齐核心单测用例', isTask: true),
      AiDraftNode(title: '完成真机联调验收', isTask: true),
    ];
  }

  @override
  Future<String> chatWithNode(
    AiConfig config, {
    required String contextSummary,
    required List<ChatMessage> history,
    required String userMessage,
  }) async {
    lastContextSummary = contextSummary;
    if (shouldFailChat) {
      throw const AiServiceException('模拟网络超时');
    }
    return '''建议按以下顺序落地：
- 先做最小可行原型
  - 验证核心数据流
- 再补齐异常兜底与回归测试
- 最后做真机压测''';
  }

  @override
  Future<String> generateStarSummary(
    AiConfig config, {
    required String deliverablesContext,
    required String styleLabel,
    String? customFocus,
  }) async {
    lastContextSummary = deliverablesContext;
    return '# $styleLabel\n- **S/T**：跨项目核心成果复盘\n- **R**：成功提炼核心交付物亮点';
  }

  @override
  void close() {
    closed = true;
  }
}

void main() {
  group('AI 协议解析与大纲提取测试', () {
    test('resolveCompletionsUri 自动规范化路径与尾部斜杠', () {
      expect(
        HttpAiService.resolveCompletionsUri('https://api.deepseek.com/v1/')
            .toString(),
        'https://api.deepseek.com/v1/chat/completions',
      );
      expect(
        HttpAiService.resolveCompletionsUri(
          'http://127.0.0.1:11434/v1/chat/completions',
        ).toString(),
        'http://127.0.0.1:11434/v1/chat/completions',
      );
      expect(
        () => HttpAiService.resolveCompletionsUri('not-a-url'),
        throwsA(isA<AiServiceException>()),
      );
    });

    test('parseAiOutlineDraft 支持代码块 JSON 与 Markdown 缩进大纲降级', () {
      const fencedJson = '''
以下是为您生成的方案：
```json
{
  "title": "个人知识库",
  "children": [
    {"title": "资料采集", "children": [{"title": "接入剪藏插件", "isTask": true}]},
    {"title": "知识输出", "children": [{"title": "每周复盘归档", "isTask": true}]}
  ]
}
```
''';
      final parsed = parseAiOutlineDraft(fencedJson, fallbackTitle: '兜底标题');
      expect(parsed.title, '个人知识库');
      expect(parsed.children.length, 2);
      expect(parsed.children.first.children.first.title, '接入剪藏插件');
      expect(parsed.children.first.children.first.isTask, true);

      const markdownFallback = '''
- 阶段一：需求梳理
  - 访谈核心场景
- 阶段二：开发上线
''';
      final fallback = parseAiOutlineDraft(
        markdownFallback,
        fallbackTitle: '兜底标题',
      );
      expect(fallback.title, '兜底标题');
      expect(fallback.children.length, 2);
      expect(fallback.children.first.children.first.title, '访谈核心场景');
    });

    test('parseAiDecomposeList 与 extractChildDraftsFromReply 保留缩进层级', () {
      const jsonResp = '{"tasks":[{"title":"调研竞品","isTask":true},{"title":"画原型"}]}';
      final tasks = parseAiDecomposeList(jsonResp);
      expect(tasks.map((e) => e.title).toList(), <String>['调研竞品', '画原型']);
      expect(tasks.every((e) => e.isTask), true);

      const reply = '''
你可以分三步推进：
1. **搭建数据层**
   - 定义模型结构
   - 补齐本地存储
2. 完成核心交互
3. 编写自动化测试
''';
      final extracted = extractChildDraftsFromReply(reply, defaultIsTask: true);
      expect(extracted.length, 3);
      expect(extracted.first.title, '搭建数据层');
      expect(extracted.first.children.length, 2);
      expect(extracted.first.children.last.title, '补齐本地存储');
    });
  });

  group('MindMapController 内置 AI 协作流程测试', () {
    test('支持一句话生成项目、节点拆解（可撤销）及按节点独立持久化对话', () async {
      final storage = _MemoryStorage();
      final ai = _StubAiService();
      final controller = MindMapController(
        storage: storage,
        aiService: ai,
        initialAiConfig: const AiConfig(
          baseUrl: 'https://api.deepseek.com/v1',
          apiKey: 'sk-test-key',
          model: 'deepseek-chat',
        ),
        persistAppearance: false,
      );
      addTearDown(controller.dispose);
      await controller.initialize();

      // 1. 一句话生成新项目并切换过去
      final generated = await controller.generateProjectFromAi(
        prompt: '准备电赛机器人项目',
      );
      expect(controller.activeProject?.id, generated.id);
      expect(generated.name, '机器人竞赛冲刺');
      expect(generated.nodes.length, 7);

      // 验证树形结构与叶子节点默认标记为可执行任务
      final root = generated.rootNode!;
      final firstBranch = generated.nodes[root.childrenIds.first]!;
      expect(firstBranch.title, '硬件与机械');
      expect(firstBranch.childrenIds.length, 2);
      expect(generated.nodes[firstBranch.childrenIds.first]!.isTask, true);

      // 2. 拆解第一个一级分支，并验证一步撤销/重做
      final beforeCount = controller.activeProject!.nodes.length;
      final addedTasks = await controller.decomposeNodeWithAi(firstBranch.id);
      expect(addedTasks, 3);
      expect(ai.lastContextSummary, contains('机器人竞赛冲刺'));
      expect(controller.activeProject!.nodes.length, beforeCount + 3);

      controller.undo();
      expect(controller.activeProject!.nodes.length, beforeCount);
      controller.redo();
      expect(controller.activeProject!.nodes.length, beforeCount + 3);

      // 3. 节点级 AI 对话：发送、独立文件持久化、失败回滚、一键转为子节点
      final reply = await controller.sendNodeChatMessage(
        firstBranch.id,
        '这部分怎么推进最稳妥？',
      );
      expect(controller.nodeChatMessages(firstBranch.id).length, 2);
      expect(
        storage.chats[MindMapController.chatStorageKey(generated.id, firstBranch.id)]
            ?.messages
            .length,
        2,
      );

      // 失败时不污染对话历史
      ai.shouldFailChat = true;
      await expectLater(
        () => controller.sendNodeChatMessage(firstBranch.id, '失败测试消息'),
        throwsA(isA<AiServiceException>()),
      );
      expect(controller.nodeChatMessages(firstBranch.id).length, 2);

      // 将 AI 回复一键转为子节点（支持缩进层级与一步撤销）
      final beforeConvert = controller.activeProject!.nodes.length;
      final converted = controller.convertAiReplyToChildNodes(
        firstBranch.id,
        reply.content,
        asTasks: true,
      );
      expect(converted, 3);
      expect(controller.activeProject!.nodes.length, beforeConvert + 4);

      controller.undo();
      expect(controller.activeProject!.nodes.length, beforeConvert);
    });

    test('跨项目根节点 AI 对话完全隔离、删项目同步清理聊天、且异步拆解切项目防串写', () async {
      final storage = _MemoryStorage();
      final ai = _StubAiService();
      final controller = MindMapController(
        storage: storage,
        aiService: ai,
        initialAiConfig: const AiConfig(
          baseUrl: 'https://api.deepseek.com/v1',
          apiKey: 'sk-test-key',
          model: 'deepseek-chat',
        ),
        persistAppearance: false,
      );
      await controller.initialize();

      final projAId = controller.activeProject!.id;
      expect(controller.activeProject!.rootNodeId, 'root');
      await controller.sendNodeChatMessage('root', '项目 A 的根节点对话');
      expect(controller.nodeChatMessages('root').length, 2);

      // 新建项目 B（其根节点 ID 同样是 'root'），验证项目 B 看不到项目 A 的聊天记录
      await controller.createProject('项目 B');
      final projBId = controller.activeProject!.id;
      expect(controller.activeProject!.rootNodeId, 'root');
      await controller.ensureNodeChatLoaded('root');
      expect(controller.nodeChatMessages('root'), isEmpty);

      await controller.sendNodeChatMessage('root', '项目 B 的根节点对话');
      expect(controller.nodeChatMessages('root').first.content, '项目 B 的根节点对话');

      // 切回项目 A，原对话完好无损
      await controller.switchProject(projAId);
      await controller.ensureNodeChatLoaded('root');
      expect(controller.nodeChatMessages('root').first.content, '项目 A 的根节点对话');

      // 异步拆解等待期间切换到项目 B，返回后绝不把任务误插到项目 B
      final gate = Completer<void>();
      ai.decomposeGate = gate;
      final decomposeFuture = controller.decomposeNodeWithAi('root');
      final beforeBCount = storage.projects[projBId]!.nodes.length;
      await controller.switchProject(projBId);
      gate.complete();
      await expectLater(decomposeFuture, throwsA(isA<AiServiceException>()));
      expect(controller.activeProject!.id, projBId);
      expect(controller.activeProject!.nodes.length, beforeBCount);

      // 删除项目 A 后，项目 A 专属聊天文件被一并清理，项目 B 聊天不受影响
      await controller.deleteProject(projAId);
      expect(
        storage.chats.containsKey(MindMapController.chatStorageKey(projAId, 'root')),
        false,
      );
      expect(
        storage.chats.containsKey(MindMapController.chatStorageKey(projBId, 'root')),
        true,
      );

      // 控制器销毁时自动关闭 HttpAiService 连接
      controller.dispose();
      expect(ai.closed, true);
    });

    test('支持核心交付物标星、节点与项目自定义属性、跨项目成果汇总及 AI STAR 总结', () async {
      final storage = _MemoryStorage();
      final ai = _StubAiService();
      final controller = MindMapController(
        storage: storage,
        aiService: ai,
        initialAiConfig: const AiConfig(
          baseUrl: 'https://api.deepseek.com/v1',
          apiKey: 'sk-test-key',
          model: 'deepseek-chat',
        ),
        persistAppearance: false,
      );
      addTearDown(controller.dispose);
      await controller.initialize();

      // 1. 项目 A：标星核心交付物 + 添加节点/项目自定义属性（支持撤销）
      controller.toggleDeliverable('s1_t1');
      controller.setNodeCustomProp('s1_t1', '指标', '零重叠渲染 120fps');
      controller.setProjectCustomProp('技术栈', 'Flutter + AetherUI');
      expect(controller.activeProject!.nodes['s1_t1']!.isDeliverable, true);
      expect(
        controller.activeProject!.nodes['s1_t1']!.customProps['指标'],
        '零重叠渲染 120fps',
      );
      expect(controller.activeProject!.customProps['技术栈'], 'Flutter + AetherUI');

      // 上下文摘要自动包含交付物标星与自定义属性
      final ctxSummary = controller.buildNodeContextSummary('s1_t1');
      expect(ctxSummary, contains('核心交付物：★'));
      expect(ctxSummary, contains('指标=零重叠渲染 120fps'));

      // 2. 新建项目 B 并也标星一个核心交付物
      await controller.createProject('后端引擎项目');
      final childB = controller.addChildNode('root', startEdit: false)!;
      controller.renameNode(childB, '本地 MCP 协议桥接');
      controller.toggleDeliverable(childB);
      controller.setNodeCustomProp(childB, '协议', 'Streamable HTTP');
      await controller.flushSave();

      // 3. 跨项目汇总：应同时查出项目 A 与项目 B 共 2 项核心交付物
      final items = await controller.loadAllProjectsDeliverables();
      expect(items.length, 2);
      expect(items.map((e) => e.projectName).toSet().length, 2);

      final digest = controller.buildDeliverablesMarkdownDigest(items);
      expect(digest, contains('跨项目核心交付物汇总'));
      expect(digest, contains('零重叠渲染 120fps'));
      expect(digest, contains('Streamable HTTP'));
      expect(digest, contains('Flutter + AetherUI'));

      // 4. 调用 AI STAR 总结
      final star = await controller.generateDeliverablesStarSummary(
        items: items,
        styleLabel: '简历 STAR 亮点',
        customFocus: '突出架构设计',
      );
      expect(star, contains('简历 STAR 亮点'));
      expect(ai.lastContextSummary, contains('本地 MCP 协议桥接'));
    });
  });
}
