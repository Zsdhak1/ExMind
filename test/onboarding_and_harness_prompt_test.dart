import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/models/ai_config.dart' hide AiProviderPreset;
import 'package:exmind/models/github_sync_config.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/services/ai_service.dart';
import 'package:exmind/services/harness_bridge_service.dart';
import 'package:exmind/services/harness_bridge_service_web.dart';
import 'package:exmind/services/harness_prompt_builder.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/onboarding_guide_sheet.dart';
import 'package:exmind/ui/settings_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _MemStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> _projects = <String, MindMapProject>{};
  final Map<String, NodeChatHistory> _chats = <String, NodeChatHistory>{};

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
    _chats.removeWhere((k, _) => k.startsWith('${projectId}__'));
  }

  @override
  Future<String> getStorageDescription() async => '内存测试';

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

class _StubAiService implements AiService {
  AiConfig? lastTestedConfig;

  @override
  Future<String> testConnection(AiConfig config) async {
    lastTestedConfig = config;
    return '连接成功（${config.model}）';
  }

  @override
  Future<AiDraftNode> generateMindMap(
    AiConfig config, {
    required String prompt,
  }) async =>
      const AiDraftNode(title: 'stub');

  @override
  Future<List<AiDraftNode>> decomposeNode(
    AiConfig config, {
    required String contextSummary,
    required String nodeTitle,
    String? instruction,
  }) async =>
      const <AiDraftNode>[];

  @override
  Future<String> chatWithNode(
    AiConfig config, {
    required String contextSummary,
    required List<ChatMessage> history,
    required String userMessage,
  }) async =>
      'ok';

  @override
  Future<String> generateStarSummary(
    AiConfig config, {
    required String deliverablesContext,
    required String styleLabel,
    String? customFocus,
  }) async =>
      'ok';

  @override
  void close() {}
}

class _StubHarnessBridge extends HarnessBridgeService {
  _StubHarnessBridge({
    this.desktopSupported = true,
    this.initialState = HarnessServerState.running,
    this.port = 47831,
  });

  final bool desktopSupported;
  HarnessServerState initialState;
  int port;

  @override
  int get activePort => port;

  @override
  String? get lastError => null;

  @override
  HarnessServerState get state => initialState;

  @override
  bool get supportsJumpBack => desktopSupported;

  @override
  bool get supportsLocalServer => desktopSupported;

  @override
  Future<HarnessJumpResult> jumpBackToSession(HarnessBinding binding) async =>
      const HarnessJumpResult(success: true, message: 'ok');

  @override
  Future<HarnessJumpResult> openWorkspaceFolder(String workspacePath) async =>
      const HarnessJumpResult(success: true, message: 'ok');

  @override
  Future<void> start({
    required int port,
    required HarnessBridgeCallbacks callbacks,
  }) async {
    this.port = port == 0 ? 47831 : port;
    initialState = HarnessServerState.running;
  }

  @override
  Future<void> stop() async {
    initialState = HarnessServerState.stopped;
  }
}

Widget _wrapWithAether(
  Widget child, {
  Brightness brightness = Brightness.light,
  double width = 840,
  double height = 660,
}) {
  final aether = AppTheme.aetherData(brightness: brightness);
  final material = AppTheme.enhanceMaterialTheme(aether.toThemeData());
  return MaterialApp(
    theme: material,
    home: AetherTheme(
      data: aether,
      child: AetherOverlayHost(
        child: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              height: height,
              child: child,
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('HarnessPromptBuilder & AiProviderPreset 单元测试', () {
    const mcpUrl = 'http://127.0.0.1:47831/mcp';
    const hookUrl = 'http://127.0.0.1:47831/api/hook';
    const port = 47831;

    test('覆盖全部 4 种本地 Harness 客户端并包含连通性检查、配置路径、list_projects 与三步同步协议', () {
      final expectedClientSnippets = <HarnessClientKind, List<String>>{
        HarnessClientKind.universal: <String>[
          '通用本地 Agent',
          '~/.codex/config.toml',
          '.cursor/mcp.json',
          'mcp_config.json',
          hookUrl,
        ],
        HarnessClientKind.antigravity: <String>[
          'Antigravity',
          'mcp_config.json',
          'streamable-http',
          mcpUrl,
        ],
        HarnessClientKind.codex: <String>[
          'Codex CLI',
          '~/.codex/config.toml',
          '[mcp_servers.exmind]',
          'url = "$mcpUrl"',
        ],
        HarnessClientKind.cursor: <String>[
          'Cursor / Windsurf',
          '.cursor/mcp.json',
          '~/.cursor/mcp.json',
          mcpUrl,
        ],
      };

      for (final kind in HarnessClientKind.values) {
        expect(kind.label, isNotEmpty);
        expect(kind.shortLabel, isNotEmpty);
        expect(kind.description, isNotEmpty);

        final prompt = HarnessPromptBuilder.buildSelfSetupPrompt(
          client: kind,
          mcpEndpointUrl: mcpUrl,
          hookBaseUrl: hookUrl,
          mcpPort: port,
          activeProjectName: 'ExMind 核心路线图',
        );

        expect(prompt, contains(mcpUrl));
        expect(prompt, contains('http://127.0.0.1:$port/health'));
        expect(prompt, contains(hookUrl));
        expect(prompt, contains('ExMind 核心路线图'));
        expect(prompt, contains('list_projects'));
        expect(prompt, contains('bind_harness_session'));
        expect(prompt, contains('update_harness_todos'));
        expect(prompt, contains('report_harness_result'));
        expect(
          RegExp(r'\bxmind\b', caseSensitive: false).hasMatch(prompt),
          isFalse,
        );

        for (final snippet in expectedClientSnippets[kind]!) {
          expect(
            prompt,
            contains(snippet),
            reason: '客户端 ${kind.name} 提示词应包含：$snippet',
          );
        }
      }
    });

    test('AiProviderPreset 内置 5 个预设且支持大小写/末尾斜杠归一化匹配', () {
      expect(AiProviderPreset.presets.length, 5);
      expect(
        AiProviderPreset.presets.map((p) => p.name).toList(),
        <String>['DeepSeek', 'OpenAI', '硅基流动', '通义千问', '本地 Ollama'],
      );

      for (final preset in AiProviderPreset.presets) {
        expect(preset.baseUrl, startsWith('http'));
        expect(preset.defaultModel, isNotEmpty);
        expect(preset.hint, isNotEmpty);
      }

      final dashscope = AiProviderPreset.matchByBaseUrl(
        'https://dashscope.aliyuncs.com/compatible-mode/v1/',
      );
      expect(dashscope?.name, '通义千问');
      expect(dashscope?.defaultModel, 'qwen-plus');
      expect(dashscope?.needsApiKey, true);

      final ollama = AiProviderPreset.matchByBaseUrl(
        'HTTP://127.0.0.1:11434/v1/',
      );
      expect(ollama?.name, '本地 Ollama');
      expect(ollama?.needsApiKey, false);
    });
  });

  group('OnboardingGuideSheet 组件测试', () {
    late String? copiedClipboardText;

    setUp(() {
      copiedClipboardText = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          final args = call.arguments as Map<dynamic, dynamic>?;
          copiedClipboardText = args?['text'] as String?;
        }
        return null;
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    testWidgets('完整跑通 4 步导航、AI 预设保存测试、本地 Harness 提示词复制与完成回调',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final aiService = _StubAiService();
      final controller = MindMapController(
        storage: _MemStorage(),
        aiService: aiService,
        harnessBridge: _StubHarnessBridge(port: 47831),
        persistAppearance: false,
      );
      await controller.initialize();
      addTearDown(controller.dispose);

      var closeCount = 0;
      var completeCount = 0;
      var githubAuthCount = 0;

      await tester.pumpWidget(
        _wrapWithAether(
          OnboardingGuideSheet(
            controller: controller,
            onClose: () => closeCount++,
            onComplete: () => completeCount++,
            onOpenGitHubAuth: () => githubAuthCount++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Step 1：快捷键与画布操作卡片
      expect(find.byKey(const ValueKey('onboarding_step_0')), findsOneWidget);
      expect(find.text('30 秒上手画布操作'), findsOneWidget);
      expect(find.text('Tab'), findsOneWidget);
      expect(find.text('新建子节点'), findsOneWidget);
      expect(find.text('节点行内插入换行'), findsOneWidget);
      expect(find.text('打开 / 关闭项目主页'), findsOneWidget);
      expect(find.text('右键拖动'), findsOneWidget);
      expect(find.text('左键框选'), findsOneWidget);
      expect(find.byType(AetherKbd), findsWidgets);

      // 进入 Step 2：AI 助手快速启用
      await tester.tap(find.byKey(const ValueKey('onboarding_next_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('onboarding_step_1')), findsOneWidget);
      expect(find.text('AI 助手快速启用'), findsOneWidget);

      // 点选「通义千问」预设并验证控制器同步
      await tester.tap(find.byKey(const ValueKey('onboarding_ai_preset_dashscope')));
      await tester.pumpAndSettle();
      expect(
        controller.aiConfig.baseUrl,
        'https://dashscope.aliyuncs.com/compatible-mode/v1',
      );
      expect(controller.aiConfig.model, 'qwen-plus');

      // 填入 API Key 并点击「保存并测试连接」
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('onboarding_ai_key_input')),
          matching: find.byType(EditableText),
        ),
        'sk-dashscope-demo',
      );
      await tester.tap(find.byKey(const ValueKey('onboarding_ai_test_btn')));
      await tester.pumpAndSettle();
      expect(controller.aiConfig.apiKey, 'sk-dashscope-demo');
      expect(aiService.lastTestedConfig?.model, 'qwen-plus');
      expect(find.textContaining('连接成功（qwen-plus）'), findsWidgets);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // 进入 Step 3：本地 Harness 自接入提示词
      await tester.tap(find.byKey(const ValueKey('onboarding_next_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('onboarding_step_2')), findsOneWidget);
      expect(find.textContaining('本地 MCP 服务已就绪（监听端口 47831）'), findsOneWidget);

      // 切换到 Codex CLI 并一键复制提示词
      await tester.tap(
        find.byKey(const ValueKey('onboarding_harness_client_codex')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('onboarding_copy_harness_prompt_btn')),
      );
      await tester.pumpAndSettle();
      expect(copiedClipboardText, isNotNull);
      expect(
        copiedClipboardText,
        contains('[mcp_servers.exmind]'),
      );
      expect(
        copiedClipboardText,
        contains('url = "http://127.0.0.1:47831/mcp"'),
      );
      expect(copiedClipboardText, contains('list_projects'));
      expect(copiedClipboardText, contains('bind_harness_session'));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // 进入 Step 4：项目主页与云端同步
      await tester.tap(find.byKey(const ValueKey('onboarding_next_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('onboarding_step_3')), findsOneWidget);
      expect(find.text('项目主页与云端同步'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('onboarding_connect_github_btn')),
      );
      await tester.pumpAndSettle();
      expect(githubAuthCount, 1);

      // 测试返回上一步再回到第 4 步完成引导
      await tester.tap(find.byKey(const ValueKey('onboarding_prev_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('onboarding_step_2')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('onboarding_stepper_3')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('onboarding_finish_btn')));
      await tester.pumpAndSettle();

      expect(completeCount, 1);
      expect(closeCount, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Web 端状态降级提示、已绑定 GitHub 仓库展示与窄屏深色模式零溢出',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 680));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final controller = MindMapController(
        storage: _MemStorage(),
        harnessBridge: _StubHarnessBridge(
          desktopSupported: false,
          initialState: HarnessServerState.unsupported,
        ),
        persistAppearance: false,
      );
      await controller.initialize();
      controller.updateGitHubSyncConfig(
        const GitHubSyncConfig(
          enabled: true,
          owner: 'alice',
          repo: 'exmind-vault',
          token: 'ghp_demo',
          accountLogin: 'alice',
        ),
      );
      addTearDown(controller.dispose);

      var skippedComplete = 0;
      var skippedClose = 0;

      await tester.pumpWidget(
        _wrapWithAether(
          OnboardingGuideSheet(
            controller: controller,
            onClose: () => skippedClose++,
            onComplete: () => skippedComplete++,
          ),
          brightness: Brightness.dark,
          width: 390,
          height: 640,
        ),
      );
      await tester.pumpAndSettle();

      // 逐一跳步检查窄屏与深色主题下零溢出
      for (var step = 0; step < 4; step++) {
        await tester.tap(find.byKey(ValueKey('onboarding_stepper_$step')));
        await tester.pumpAndSettle();
        expect(find.byKey(ValueKey('onboarding_step_$step')), findsOneWidget);
        if (step == 2) {
          expect(find.textContaining('网页端'), findsOneWidget);
        }
        if (step == 3) {
          expect(find.textContaining('alice/exmind-vault'), findsOneWidget);
        }
      }

      await tester.tap(find.byKey(const ValueKey('onboarding_skip_btn')));
      await tester.pumpAndSettle();
      expect(skippedComplete, 1);
      expect(skippedClose, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Step 2 逐字输入 gpt-4o 不会向 activeProvider.models 写入前缀碎片',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final controller = MindMapController(
        storage: _MemStorage(),
        harnessBridge: _StubHarnessBridge(port: 47831),
        persistAppearance: false,
      );
      await controller.initialize();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrapWithAether(
          OnboardingGuideSheet(
            controller: controller,
            onClose: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 进入 Step 2：AI 助手快速启用
      await tester.tap(find.byKey(const ValueKey('onboarding_next_btn')));
      await tester.pumpAndSettle();

      final modelEditable = find.descendant(
        of: find.byKey(const ValueKey('onboarding_ai_model_input')),
        matching: find.byType(EditableText),
      );

      for (final prefix in <String>['g', 'gp', 'gpt', 'gpt-', 'gpt-4', 'gpt-4o']) {
        await tester.enterText(modelEditable, prefix);
        await tester.pump();
      }
      // 触发提交（失焦/下一步同样走 commitModel）
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      final modelIds =
          controller.aiConfig.activeProvider.models.map((m) => m.id).toList();
      expect(modelIds, contains('gpt-4o'));
      for (final polluted in <String>['g', 'gp', 'gpt', 'gpt-', 'gpt-4']) {
        expect(modelIds, isNot(contains(polluted)));
      }
      expect(controller.aiConfig.activeModel.id, 'gpt-4o');
      expect(tester.takeException(), isNull);
    });
  });

  group('SettingsPage AI 预设与本地 Harness 零配置卡片测试', () {
    late String? copiedClipboardText;

    setUp(() {
      copiedClipboardText = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          final args = call.arguments as Map<dynamic, dynamic>?;
          copiedClipboardText = args?['text'] as String?;
        }
        return null;
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    testWidgets('AI 模型分类支持 5 家一键预设填充，本地 MCP 分类支持切换客户端、预览并复制自接入提示词',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final controller = MindMapController(
        storage: _MemStorage(),
        harnessBridge: _StubHarnessBridge(port: 47831),
        persistAppearance: false,
      );
      await controller.initialize();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrapWithAether(
          SettingsPage(
            controller: controller,
            focusAiSection: true,
          ),
          width: 880,
          height: 760,
        ),
      );
      await tester.pumpAndSettle();

      // 验证全部 5 个服务商预设芯片可见并可点击填充
      for (final preset in AiProviderPreset.presets) {
        expect(
          find.byKey(ValueKey('settings_ai_preset_${preset.id}')),
          findsOneWidget,
        );
      }
      await tester.tap(
        find.byKey(const ValueKey('settings_ai_preset_dashscope')),
      );
      await tester.pumpAndSettle();
      expect(
        controller.aiConfig.baseUrl,
        'https://dashscope.aliyuncs.com/compatible-mode/v1',
      );
      expect(controller.aiConfig.model, 'qwen-plus');

      await tester.tap(find.byKey(const ValueKey('settings_ai_preset_ollama')));
      await tester.pumpAndSettle();
      expect(controller.aiConfig.baseUrl, 'http://127.0.0.1:11434/v1');
      expect(controller.aiConfig.model, 'qwen2.5:7b');
      expect(controller.isAiConfigured, true);

      // 切换到「本地 MCP」分类
      await tester.tap(find.byKey(const ValueKey('settings_nav_mcp')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('settings_harness_self_setup_card')),
        findsOneWidget,
      );
      expect(find.text('零配置接入：复制提示词让本地 Harness 自行接入'), findsOneWidget);
      // 保留原有手动接入按钮，并确认不展示演示上报按钮
      expect(find.text('复制接入配置'), findsOneWidget);
      expect(find.text('模拟上报到当前节点'), findsNothing);

      // 直接通过控制器绑定 Harness 会话并验证节点状态更新
      final targetNodeId =
          controller.selectedNodeId ?? controller.activeProject!.rootNodeId;
      controller.bindHarnessSession(
        nodeId: targetNodeId,
        harnessName: 'Antigravity',
        sessionId: 'harness-session-01',
        sessionTitle: 'ExMind 联调对话',
        status: 'running',
        summary: '本地 MCP 联动验证',
      );
      await tester.pumpAndSettle();
      expect(
        controller.activeProject?.nodes[targetNodeId]?.harness,
        isNotNull,
      );

      // 切换到 Codex CLI，展开预览再一键复制
      await tester.tap(
        find.byKey(const ValueKey('settings_harness_client_codex')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('settings_harness_prompt_preview')),
        findsNothing,
      );
      await tester.tap(
        find.byKey(const ValueKey('settings_toggle_harness_prompt_btn')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('settings_harness_prompt_preview')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey('settings_copy_harness_prompt_btn')),
      );
      await tester.pumpAndSettle();
      expect(copiedClipboardText, isNotNull);
      expect(copiedClipboardText, contains('~/.codex/config.toml'));
      expect(copiedClipboardText, contains('[mcp_servers.exmind]'));
      expect(copiedClipboardText, contains('http://127.0.0.1:47831/mcp'));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    testWidgets(
        '不支持本地 MCP 时隐藏本地 MCP 分类，focusMcpSection 回退到外观与布局且不渲染自配置卡片与模拟上报按钮',
        (tester) async {
      final controller = MindMapController(
        storage: _MemStorage(),
        persistAppearance: false,
        enableLocalBridge: false,
        harnessBridge: WebHarnessBridgeService(),
      );
      await controller.initialize();
      addTearDown(controller.dispose);
      expect(controller.supportsLocalMcpServer, isFalse);

      await tester.binding.setSurfaceSize(const Size(880, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      Widget buildHost({required bool focusMcp}) => AetherTheme(
            data: AppTheme.aetherLight(),
            child: MaterialApp(
              theme: AppTheme.light(),
              home: Scaffold(
                body: AetherToastManager(
                  child: SettingsPage(
                    controller: controller,
                    focusMcpSection: focusMcp,
                  ),
                ),
              ),
            ),
          );

      // 1) 桌面宽屏以 focusMcpSection: true 打开 -> 隐藏本地 MCP 导航，回退至通用与编辑
      await tester.pumpWidget(buildHost(focusMcp: true));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('settings_nav_mcp')), findsNothing);
      expect(
        find.byKey(const ValueKey('settings_nav_general')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('settings_single_char_type_to_edit_row')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('settings_harness_self_setup_card')),
        findsNothing,
      );
      expect(find.text('手动接入配置片段'), findsNothing);
      expect(find.text('模拟上报到当前节点'), findsNothing);

      // 2) 窄屏手机顶部横向分类栏同样隐藏 settings_nav_mcp
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('settings_mobile_category_bar')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('settings_nav_mcp')), findsNothing);
      expect(
        find.byKey(const ValueKey('settings_harness_self_setup_card')),
        findsNothing,
      );

      // 3) didUpdateWidget 从 false 切换为 focusMcpSection: true -> 仍安全回退到通用与编辑
      await tester.pumpWidget(buildHost(focusMcp: false));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settings_nav_ai')));
      await tester.pumpAndSettle();

      await tester.pumpWidget(buildHost(focusMcp: true));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('settings_single_char_type_to_edit_row')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('settings_harness_self_setup_card')),
        findsNothing,
      );
      expect(find.text('模拟上报到当前节点'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
