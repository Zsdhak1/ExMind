import 'dart:convert';
import 'dart:io';

import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/agent_mission_control_panel.dart';
import 'package:exmind/ui/workbench_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'models_and_controller_test.dart' show InMemoryStorageRepository;

Widget _wrapWithAether(Widget child) {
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
    home: AetherOverlayHost(child: Scaffold(body: child)),
  );
}

class _PassthroughHttpOverrides extends HttpOverrides {}

void main() {
  Future<Map<String, dynamic>> callMcp(
    MindMapController controller,
    String toolName,
    Map<String, dynamic> args,
  ) {
    return HttpOverrides.runWithHttpOverrides(() async {
      final client = http.Client();
      try {
        final res = await client.post(
          Uri.parse('http://127.0.0.1:${controller.mcpActivePort}/mcp'),
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'jsonrpc': '2.0',
            'id': 1,
            'method': 'tools/call',
            'params': {'name': toolName, 'arguments': args},
          }),
        );
        expect(res.statusCode, 200);
        final decoded =
            jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
        final content = (decoded['result']['content'] as List<dynamic>).first
            as Map<String, dynamic>;
        return jsonDecode(content['text'] as String) as Map<String, dynamic>;
      } finally {
        client.close();
      }
    }, _PassthroughHttpOverrides());
  }

  testWidgets('AgentMissionControlPanel 展示跨项目会话、待审阅徽标、范围过滤、跨项目跳转与终端二次确认',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final storage = InMemoryStorageRepository();
    final controller = MindMapController(
      storage: storage,
      persistAppearance: false,
      enableLocalBridge: true,
    );

    late String projAId;
    late String projASheetId;
    late String nodeA;
    late String projBId;
    late String projBSheetId;
    late String nodeB;

    await tester.runAsync(() async {
      await controller.initialize();
      await controller.startLocalMcpServer(port: 0);
      final projA = controller.activeProject!;
      projAId = projA.id;
      projASheetId = projA.activeSheetId;
      nodeA = projA.nodes[projA.rootNodeId]!.childrenIds.first;

      await callMcp(controller, 'bind_harness_session', {
        'projectId': projAId,
        'sheetId': projASheetId,
        'nodeId': nodeA,
        'harnessName': 'Codex',
        'sessionId': 'sess-alpha-01',
        'sessionTitle': '重构同步引擎',
        'status': 'running',
        'summary': '正在编写跨画布同步单测',
        'resumeCommand': 'codex resume sess-alpha-01',
        'todos': [
          {'id': 't1', 'title': '补齐状态机测试', 'isDone': true},
          {'id': 't2', 'title': '验证并发锁', 'isDone': false},
        ],
      });

      await controller.createProject('移动端重构项目');
      final projB = controller.activeProject!;
      projBId = projB.id;
      projBSheetId = projB.activeSheetId;
      final projBRootId = projB.rootNodeId;
      nodeB = projBRootId;

      await callMcp(controller, 'bind_harness_session', {
        'projectId': projBId,
        'sheetId': projBSheetId,
        'nodeId': nodeB,
        'harnessName': 'Antigravity',
        'sessionId': 'sess-beta-02',
        'sessionTitle': '优化手势响应',
        'status': 'waiting',
        'summary': '等待确认移动端交互方案',
      });

      await controller.switchProject(projAId);
      final bgAdd = await callMcp(controller, 'add_child_nodes', {
        'projectId': projBId,
        'sheetId': projBSheetId,
        'parentNodeId': projBRootId,
        'stageForReview': true,
        'nodes': [
          {'title': '后台审阅新节点'},
        ],
      });
      expect(bgAdd['ok'], isTrue);
      expect(controller.pendingMcpReviewBadges.length, 1);
    });

    addTearDown(() async {
      await tester.runAsync(() async {
        await controller.stopLocalMcpServer();
      });
      controller.dispose();
    });

    String? jumpedProject;
    String? jumpedSheet;
    String? jumpedNode;

    await tester.pumpWidget(
      _wrapWithAether(
        SizedBox(
          width: 340,
          height: 820,
          child: AgentMissionControlPanel(
            controller: controller,
            onJumpToTarget: (p, s, n) {
              jumpedProject = p;
              jumpedSheet = s;
              jumpedNode = n;
            },
            onOpenNodeDetails: (_) {},
            onOpenMcpSettings: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. 后台项目待审阅徽标与两个项目的会话均展示在界面中
    expect(
      find.byKey(ValueKey('mission_review_badge_$projBId::$projBSheetId')),
      findsOneWidget,
    );
    expect(
      find.byKey(ValueKey('mission_session_card_${projAId}_$nodeA')),
      findsOneWidget,
    );
    expect(
      find.byKey(ValueKey('mission_session_card_${projBId}_$nodeB')),
      findsOneWidget,
    );
    expect(find.text('1/2'), findsOneWidget);

    // 2. 切换为“当前项目”时仅显示项目 A
    await tester.tap(find.byKey(const ValueKey('mission_scope_active_tag')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(ValueKey('mission_session_card_${projAId}_$nodeA')),
      findsOneWidget,
    );
    expect(
      find.byKey(ValueKey('mission_session_card_${projBId}_$nodeB')),
      findsNothing,
    );

    // 3. 点击“恢复会话”弹出终端二次确认弹窗（confirmHarnessTerminalCommand）
    await tester.tap(find.byKey(ValueKey('mission_resume_${projAId}_$nodeA')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('confirm_harness_cmd_dialog')),
      findsOneWidget,
    );
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    // 4. 切回全部项目并点击项目 B 的“定位节点”
    await tester.tap(find.byKey(const ValueKey('mission_scope_all_tag')));
    await tester.pumpAndSettle();
    final jumpFinder = find.byKey(ValueKey('mission_jump_${projBId}_$nodeB'));
    await tester.ensureVisible(jumpFinder);
    await tester.pumpAndSettle();
    await tester.tap(jumpFinder);
    await tester.pumpAndSettle();
    expect(jumpedProject, projBId);
    expect(jumpedSheet, projBSheetId);
    expect(jumpedNode, nodeB);

    // 5. 点击快速派发按钮并创建任务子节点
    await tester.tap(find.byKey(const ValueKey('mission_quick_dispatch_btn')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('mission_quick_dispatch_dialog')),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey('mission_dispatch_title_field')),
      '补充 MCP 端到端回归用例',
    );
    await tester.tap(find.byKey(const ValueKey('mission_dispatch_submit_btn')));
    await tester.pumpAndSettle();
    expect(
      controller.activeProject!.nodes.values
          .any((n) => n.title == '补充 MCP 端到端回归用例' && n.isTask),
      isTrue,
    );
  });

  testWidgets('MindMapCanvas 在 MCP 分阶段审阅模式下展示 MCP 来源徽标与审阅浮条',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final storage = InMemoryStorageRepository();
    final controller = MindMapController(
      storage: storage,
      persistAppearance: false,
      enableLocalBridge: true,
    );

    await tester.runAsync(() async {
      await controller.initialize();
      await controller.startLocalMcpServer(port: 0);
      final proj = controller.activeProject!;
      final childId = proj.nodes[proj.rootNodeId]!.childrenIds.first;
      final updated = await callMcp(controller, 'update_nodes', {
        'projectId': proj.id,
        'sheetId': proj.activeSheetId,
        'expectedRevision': controller.projectRevisionOf(proj.id),
        'stageForReview': true,
        'updates': [
          {'nodeId': childId, 'title': 'MCP 画布审阅标题'},
        ],
      });
      expect(updated['ok'], isTrue);
      expect(controller.pendingAiReview?.isFromMcp, isTrue);
    });

    addTearDown(() async {
      await tester.runAsync(() async {
        await controller.stopLocalMcpServer();
      });
      controller.dispose();
    });

    await tester.pumpWidget(
      _wrapWithAether(
        WorkbenchPage(
          controller: controller,
          enableAutoOnboarding: false,
          persistOnboarding: false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('ai_pending_review_bar')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('mcp_review_source_badge')),
      findsOneWidget,
    );
  });
}
