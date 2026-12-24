import 'dart:convert';

import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/services/harness_bridge_service.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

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
  group('本地 MCP (Streamable HTTP) 与轻量 Hook 端到端集成测试', () {
    test('完整跑通 MCP 握手、5 工具调用、Hook 上报与跨源拦截', () async {
      final storage = _MemStorage();
      final controller = MindMapController(
        storage: storage,
        persistAppearance: false,
        enableLocalBridge: false,
      );
      addTearDown(controller.dispose);
      await controller.initialize();

      // 在 127.0.0.1:0（系统自动分配空闲端口）启动真实本地服务
      await controller.startLocalMcpServer(port: 0);
      expect(controller.mcpServerState, HarnessServerState.running);
      expect(controller.mcpActivePort, greaterThan(0));

      final client = http.Client();
      addTearDown(client.close);
      final base = 'http://127.0.0.1:${controller.mcpActivePort}';

      // 1. /health 检查
      final healthRes = await client.get(Uri.parse('$base/health'));
      expect(healthRes.statusCode, 200);
      final healthJson = jsonDecode(healthRes.body) as Map<String, dynamic>;
      expect(healthJson['ok'], true);
      expect(healthJson['service'], ExMindMcpProtocol.serverName);

      // 2. 拒绝非本机 Origin（防 DNS Rebinding）
      final evilRes = await client.get(
        Uri.parse('$base/health'),
        headers: const <String, String>{'Origin': 'https://evil.example'},
      );
      expect(evilRes.statusCode, 403);

      // 3. MCP initialize + notifications/initialized + tools/list
      final initRes = await client.post(
        Uri.parse('$base/mcp'),
        headers: const <String, String>{'Content-Type': 'application/json'},
        body: jsonEncode(<String, dynamic>{
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'initialize',
          'params': <String, dynamic>{
            'protocolVersion': '2025-03-26',
            'clientInfo': <String, dynamic>{'name': 'test-harness'},
          },
        }),
      );
      expect(initRes.statusCode, 200);
      final initJson = jsonDecode(initRes.body) as Map<String, dynamic>;
      final initResult = initJson['result'] as Map<String, dynamic>;
      expect(initResult['serverInfo']['name'], ExMindMcpProtocol.serverName);
      expect(initResult['capabilities']['prompts'], isA<Map<String, dynamic>>());
      final instructions = initResult['instructions'] as String?;
      expect(instructions, isNotNull);
      expect(instructions, contains('bind_harness_session'));
      expect(instructions, contains('update_harness_todos'));
      expect(instructions, contains('report_harness_result'));

      // 3.5 prompts/list 与 prompts/get 验证自举提示词模板
      final listPromptsRes = await client.post(
        Uri.parse('$base/mcp'),
        headers: const <String, String>{'Content-Type': 'application/json'},
        body: jsonEncode(<String, dynamic>{
          'jsonrpc': '2.0',
          'id': 11,
          'method': 'prompts/list',
        }),
      );
      expect(listPromptsRes.statusCode, 200);
      final prompts = ((jsonDecode(listPromptsRes.body)
              as Map<String, dynamic>)['result']['prompts'] as List<dynamic>)
          .map((e) => (e as Map<String, dynamic>)['name'])
          .toList();
      expect(
        prompts,
        containsAll(<String>[
          'exmind_start_task',
          'exmind_sync_progress',
          'exmind_finish_task',
        ]),
      );

      final getPromptRes = await client.post(
        Uri.parse('$base/mcp'),
        headers: const <String, String>{'Content-Type': 'application/json'},
        body: jsonEncode(<String, dynamic>{
          'jsonrpc': '2.0',
          'id': 12,
          'method': 'prompts/get',
          'params': <String, dynamic>{
            'name': 'exmind_start_task',
            'arguments': <String, dynamic>{'taskGoal': '图片节点'},
          },
        }),
      );
      expect(getPromptRes.statusCode, 200);
      final promptBody = (jsonDecode(getPromptRes.body)
          as Map<String, dynamic>)['result'] as Map<String, dynamic>;
      final promptText = (promptBody['messages'] as List<dynamic>).first['content']
          ['text'] as String;
      expect(promptText, contains('图片节点'));
      expect(promptText, contains('bind_harness_session'));

      final notifyRes = await client.post(
        Uri.parse('$base/mcp'),
        headers: const <String, String>{'Content-Type': 'application/json'},
        body: jsonEncode(<String, dynamic>{
          'jsonrpc': '2.0',
          'method': 'notifications/initialized',
        }),
      );
      expect(notifyRes.statusCode, 202);

      final listToolsRes = await client.post(
        Uri.parse('$base/mcp'),
        headers: const <String, String>{'Content-Type': 'application/json'},
        body: jsonEncode(<String, dynamic>{
          'jsonrpc': '2.0',
          'id': 2,
          'method': 'tools/list',
        }),
      );
      final tools = ((jsonDecode(listToolsRes.body)
              as Map<String, dynamic>)['result']['tools'] as List<dynamic>)
          .map((e) => (e as Map<String, dynamic>)['name'])
          .toList();
      expect(
        tools,
        containsAll(<String>[
          'list_projects',
          'get_node_context',
          'bind_harness_session',
          'update_harness_todos',
          'report_harness_result',
        ]),
      );

      // 4. 通过 MCP 工具绑定会话、刷新 TodoList 并回写结果
      final rootId = controller.activeProject!.rootNodeId;
      final childId = controller.activeProject!.nodes[rootId]!.childrenIds.first;

      Future<Map<String, dynamic>> callTool(
        int id,
        String name,
        Map<String, dynamic> args,
      ) async {
        final res = await client.post(
          Uri.parse('$base/mcp'),
          headers: const <String, String>{'Content-Type': 'application/json'},
          body: jsonEncode(<String, dynamic>{
            'jsonrpc': '2.0',
            'id': id,
            'method': 'tools/call',
            'params': <String, dynamic>{'name': name, 'arguments': args},
          }),
        );
        expect(res.statusCode, 200);
        final decoded = jsonDecode(res.body) as Map<String, dynamic>;
        final content = (decoded['result']['content'] as List<dynamic>).first
            as Map<String, dynamic>;
        return jsonDecode(content['text'] as String) as Map<String, dynamic>;
      }

      final ctxPayload = await callTool(3, 'get_node_context', <String, dynamic>{
        'nodeId': childId,
      });
      expect(ctxPayload['ok'], true);
      expect(ctxPayload['nodeId'], childId);
      expect(ctxPayload['_nextStepHint'], contains('bind_harness_session'));

      final bindPayload =
          await callTool(4, 'bind_harness_session', <String, dynamic>{
        'nodeId': childId,
        'harnessName': 'Codex CLI',
        'sessionId': 'codex-8842',
        'sessionTitle': '本地 MCP 服务端开发',
        'status': 'running',
        'workspacePath': r'G:\Projects\AGYProjects\ExMind',
        'resumeCommand': 'codex resume codex-8842',
        'summary': '正在实现本地 MCP 服务端',
      });
      expect(bindPayload['ok'], true);
      expect(bindPayload['_nextStepHint'], contains('update_harness_todos'));
      expect(controller.activeProject!.nodes[childId]!.harness?.harnessName,
          'Codex CLI');
      expect(controller.activeProject!.nodes[childId]!.harness?.sessionTitle,
          '本地 MCP 服务端开发');

      final todoPayload =
          await callTool(5, 'update_harness_todos', <String, dynamic>{
        'nodeId': childId,
        'todos': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': '1',
            'title': '实现 Streamable HTTP',
            'isDone': true,
            'status': 'done',
          },
          <String, dynamic>{
            'id': '2',
            'title': '补齐端到端单测',
            'isDone': false,
            'status': 'in_progress',
          },
        ],
      });
      expect(todoPayload['ok'], true);
      expect(todoPayload['_nextStepHint'], contains('report_harness_result'));
      expect(controller.activeProject!.nodes[childId]!.harness?.doneTodoCount, 1);
      expect(
        controller.activeProject!.nodes[childId]!.harness?.totalTodoCount,
        2,
      );

      final allDoneTodoPayload =
          await callTool(55, 'update_harness_todos', <String, dynamic>{
        'nodeId': childId,
        'todos': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': '1',
            'title': '实现 Streamable HTTP',
            'isDone': true,
            'status': 'done',
          },
          <String, dynamic>{
            'id': '2',
            'title': '补齐端到端单测',
            'isDone': true,
            'status': 'done',
          },
        ],
      });
      expect(allDoneTodoPayload['ok'], true);
      expect(
        allDoneTodoPayload['_nextStepHint'],
        contains('markNodeDone: true'),
      );

      final reportPayload =
          await callTool(6, 'report_harness_result', <String, dynamic>{
        'nodeId': childId,
        'status': 'done',
        'summary': '本地 MCP 与 Hook 已全部通过测试',
        'markNodeDone': true,
        'appendToNote': true,
      });
      expect(reportPayload['ok'], true);
      final updatedNode = controller.activeProject!.nodes[childId]!;
      expect(updatedNode.harness?.status, 'done');
      expect(updatedNode.isDone, true);
      expect(updatedNode.note, contains('本地 MCP 与 Hook 已全部通过测试'));

      // 5. 轻量 HTTP Hook 接口上报兜底验证
      final hookRes = await client.post(
        Uri.parse('$base/api/hook/todos'),
        headers: const <String, String>{'Content-Type': 'application/json'},
        body: jsonEncode(<String, dynamic>{
          'nodeId': rootId,
          'harnessName': 'DeepSeek Harness',
          'sessionId': 'ds-9001',
          'status': 'waiting',
          'todos': <Map<String, dynamic>>[
            <String, dynamic>{'title': '等待人工确认发布', 'isDone': false},
          ],
        }),
      );
      expect(hookRes.statusCode, 200);
      expect(
        controller.activeProject!.nodes[rootId]!.harness?.harnessName,
        'DeepSeek Harness',
      );
      expect(
        controller.activeProject!.nodes[rootId]!.harness?.status,
        'waiting',
      );

      // 5.5 通过 MCP 新增子节点（自动去重）并解绑旧会话
      final addPayload = await callTool(7, 'add_child_nodes', <String, dynamic>{
        'parentNodeId': rootId,
        'nodes': <Map<String, dynamic>>[
          <String, dynamic>{
            'title': 'MCP 自动补建的目标',
            'isTask': true,
            'isDone': false,
            'note': '由外部 Harness 自举写入',
          },
          <String, dynamic>{
            'title': 'MCP 自动补建的目标',
            'isTask': true,
          },
        ],
      });
      expect(addPayload['ok'], true);
      expect(addPayload['addedCount'], 1);

      final unbindPayload = await callTool(
        8,
        'unbind_harness_session',
        <String, dynamic>{'nodeId': rootId},
      );
      expect(unbindPayload['ok'], true);
      expect(controller.activeProject!.nodes[rootId]!.harness, isNull);

      // 6. 停止服务并确认状态恢复 stopped
      await controller.stopLocalMcpServer();
      expect(controller.mcpServerState, HarnessServerState.stopped);
    });
  });
}
