import 'dart:convert';
import 'dart:io';

import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/services/harness_bridge_service.dart';
import 'package:exmind/services/harness_bridge_service_io.dart';
import 'package:exmind/services/harness_prompt_builder.dart';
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
    test('完整跑通 MCP 握手、工具调用、Hook 上报与跨源拦截', () async {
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
      final token = controller.mcpAuthToken;
      expect(token, isNotNull);
      expect(token!.length, greaterThanOrEqualTo(43));

      final client = http.Client();
      addTearDown(client.close);
      final base = 'http://127.0.0.1:${controller.mcpActivePort}';
      final authJsonHeaders = <String, String>{
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      };

      // 1. /health 检查（无需鉴权且不暴露项目/节点标识）
      final healthRes = await client.get(Uri.parse('$base/health'));
      expect(healthRes.statusCode, 200);
      final healthJson = jsonDecode(healthRes.body) as Map<String, dynamic>;
      expect(healthJson['ok'], true);
      expect(healthJson['service'], ExMindMcpProtocol.serverName);
      expect(healthJson.containsKey('activeProjectId'), false);
      expect(healthJson.containsKey('activeSheetId'), false);
      expect(healthJson.containsKey('selectedNodeId'), false);

      // 2. 拒绝非本机 Origin（防 DNS Rebinding）
      final evilRes = await client.get(
        Uri.parse('$base/health'),
        headers: const <String, String>{'Origin': 'https://evil.example'},
      );
      expect(evilRes.statusCode, 403);

      // 3. MCP initialize + notifications/initialized + tools/list
      final initRes = await client.post(
        Uri.parse('$base/mcp'),
        headers: authJsonHeaders,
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
        headers: authJsonHeaders,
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
        headers: authJsonHeaders,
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
        headers: authJsonHeaders,
        body: jsonEncode(<String, dynamic>{
          'jsonrpc': '2.0',
          'method': 'notifications/initialized',
        }),
      );
      expect(notifyRes.statusCode, 202);

      final listToolsRes = await client.post(
        Uri.parse('$base/mcp'),
        headers: authJsonHeaders,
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
          'update_nodes',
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
          headers: authJsonHeaders,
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
        headers: authJsonHeaders,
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

    test('M1：跨项目/跨画布寻址、并发写入锁、冲突保护、304 快照、SSE 与聚焦', () async {
      final storage = _MemStorage();
      final controller = MindMapController(
        storage: storage,
        persistAppearance: false,
        enableLocalBridge: false,
      );
      addTearDown(controller.dispose);
      await controller.initialize();

      // 创建项目 A（并在其中加第二张画布）与项目 B（当前活动项目）
      final projAId = controller.activeProject!.id;
      final sheet2Id = controller.addSheet(title: '架构图')!;
      expect(sheet2Id, isNotEmpty);
      final sheet2RootId = controller.activeProject!.rootNodeId;
      controller.addChildNode(sheet2RootId);
      final sheet2ChildId = controller.activeProject!.nodes[sheet2RootId]!.childrenIds.first;
      await controller.flushSave();

      await controller.createProject('项目B（当前视图）');
      final projBId = controller.activeProject!.id;
      final projBRootId = controller.activeProject!.rootNodeId;
      await controller.flushSave();

      await controller.startLocalMcpServer(port: 0);
      final client = http.Client();
      addTearDown(client.close);
      final base = 'http://127.0.0.1:${controller.mcpActivePort}';
      final authHeader = <String, String>{
        'Authorization': 'Bearer ${controller.mcpAuthToken}',
      };
      final authJsonHeaders = <String, String>{
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ${controller.mcpAuthToken}',
      };

      Future<Map<String, dynamic>> callTool(
        int id,
        String name,
        Map<String, dynamic> args,
      ) async {
        final res = await client.post(
          Uri.parse('$base/mcp'),
          headers: authJsonHeaders,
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

      // 1. /health 返回版本、capabilities 与 bootId
      final healthJson =
          jsonDecode((await client.get(Uri.parse('$base/health'))).body)
              as Map<String, dynamic>;
      expect(healthJson['version'], '1.3.0');
      expect(healthJson['bootId'], isA<String>());
      expect((healthJson['bootId'] as String).isNotEmpty, true);
      expect(
        healthJson['capabilities'],
        containsAll(<String>[
          'multi_project',
          'multi_sheet',
          'snapshot_304',
          'sse_events',
          'find_bindings',
          'focus_node',
          'node_toggle_done',
          'update_nodes',
        ]),
      );

      // 2. 连接 SSE /api/events 监听实时 change 广播
      final sseReq = http.Request('GET', Uri.parse('$base/api/events'))
        ..headers.addAll(authHeader);
      final sseRes = await client.send(sseReq);
      expect(sseRes.statusCode, 200);
      final sseEvents = <String>[];
      final sseSub = sseRes.stream
          .transform(utf8.decoder)
          .listen((chunk) => sseEvents.add(chunk));
      addTearDown(sseSub.cancel);

      // 3. 在桌面端停留在项目 B 时，向非活动项目 A 的画布 2 发起绑定 + 更新
      final bindA = await callTool(10, 'bind_harness_session', <String, dynamic>{
        'projectId': projAId,
        'sheetId': sheet2Id,
        'nodeId': sheet2ChildId,
        'harnessName': 'Antigravity',
        'sessionId': 'conv-a',
        'sessionTitle': '对话 A',
        'workspacePath': r'G:\Projects\AGYProjects\ExMind',
        'status': 'running',
      });
      expect(bindA['ok'], true);
      expect(bindA['projectId'], projAId);
      expect(bindA['sheetId'], sheet2Id);
      // 活动视图依然留在项目 B，未被切走，且 lastActiveProjectId 仍为项目 B
      expect(controller.activeProject!.id, projBId);
      expect(controller.index.lastActiveProjectId, projBId);

      // 4. 另一个会话尝试绑定同一活跃节点 -> SESSION_CONFLICT
      final conflict = await callTool(11, 'bind_harness_session', <String, dynamic>{
        'projectId': projAId,
        'sheetId': sheet2Id,
        'nodeId': sheet2ChildId,
        'harnessName': 'Antigravity',
        'sessionId': 'conv-x',
        'status': 'running',
      });
      expect(conflict['ok'], false);
      expect(conflict['code'], 'SESSION_CONFLICT');

      // 显式 forceTakeover: true 可接管，随后再切回 conv-a
      final takeover = await callTool(12, 'bind_harness_session', <String, dynamic>{
        'projectId': projAId,
        'sheetId': sheet2Id,
        'nodeId': sheet2ChildId,
        'harnessName': 'Antigravity',
        'sessionId': 'conv-x',
        'forceTakeover': true,
      });
      expect(takeover['ok'], true);

      // 5. 并发 3 会话写入两个项目的不同节点，验证无串台
      final results = await Future.wait(<Future<Map<String, dynamic>>>[
        callTool(21, 'update_harness_todos', <String, dynamic>{
          'projectId': projAId,
          'sheetId': sheet2Id,
          'nodeId': sheet2ChildId,
          'sessionId': 'conv-a1',
          'todos': <Map<String, dynamic>>[
            <String, dynamic>{'title': 'A1任务', 'isDone': true, 'status': 'done'},
          ],
        }),
        callTool(22, 'update_harness_todos', <String, dynamic>{
          'projectId': projAId,
          'sheetId': sheet2Id,
          'nodeId': sheet2RootId,
          'sessionId': 'conv-a2',
          'todos': <Map<String, dynamic>>[
            <String, dynamic>{'title': 'A2任务', 'isDone': false, 'status': 'in_progress'},
          ],
        }),
        callTool(23, 'update_harness_todos', <String, dynamic>{
          'projectId': projBId,
          'nodeId': projBRootId,
          'sessionId': 'conv-b1',
          'todos': <Map<String, dynamic>>[
            <String, dynamic>{'title': 'B1任务', 'isDone': true, 'status': 'done'},
          ],
        }),
      ]);
      for (final r in results) {
        expect(r['ok'], true);
      }

      // 5.5 乐观锁冲突保护：传入过期 expectedRevision 返回 VERSION_CONFLICT 且不篡改现有 todos
      final staleConflict =
          await callTool(24, 'update_harness_todos', <String, dynamic>{
        'projectId': projBId,
        'nodeId': projBRootId,
        'sessionId': 'conv-b1',
        'expectedRevision': 0,
        'todos': <Map<String, dynamic>>[
          <String, dynamic>{'title': 'SHOULD_NOT_APPLY', 'isDone': false},
        ],
      });
      expect(staleConflict['ok'], false);
      expect(staleConflict['code'], 'VERSION_CONFLICT');
      final projBRootTodos =
          controller.activeProject!.nodes[projBRootId]!.harness!.todos;
      expect(projBRootTodos.map((t) => t.title), <String>['B1任务']);

      // 6. GET /api/bindings 跨项目/跨画布精确检索
      final bindRes = await client.get(
        Uri.parse('$base/api/bindings?sessionId=conv-a1'),
        headers: authHeader,
      );
      expect(bindRes.statusCode, 200);
      final foundBindings =
          (jsonDecode(bindRes.body) as Map<String, dynamic>)['bindings']
              as List<dynamic>;
      expect(foundBindings.length, 1);
      final found = foundBindings.first as Map<String, dynamic>;
      expect(found['projectId'], projAId);
      expect(found['sheetId'], sheet2Id);
      expect(found['nodeId'], sheet2ChildId);

      // 7. GET /api/map/snapshot 与 304 Not Modified
      final snapRes = await client.get(
        Uri.parse('$base/api/map/snapshot?projectId=$projAId&sheetId=$sheet2Id'),
        headers: authHeader,
      );
      expect(snapRes.statusCode, 200);
      final snapJson = jsonDecode(snapRes.body) as Map<String, dynamic>;
      expect(snapJson['projectId'], projAId);
      expect(snapJson['sheetId'], sheet2Id);
      final snapRev = snapJson['snapshotRevision'];
      final notModRes = await client.get(
        Uri.parse(
          '$base/api/map/snapshot?projectId=$projAId&sheetId=$sheet2Id&sinceRevision=$snapRev',
        ),
        headers: authHeader,
      );
      expect(notModRes.statusCode, 304);

      // 8. POST /api/node/toggle_done 切换非活动项目节点完成状态
      final toggleRes = await client.post(
        Uri.parse('$base/api/node/toggle_done'),
        headers: authJsonHeaders,
        body: jsonEncode(<String, dynamic>{
          'projectId': projAId,
          'sheetId': sheet2Id,
          'nodeId': sheet2ChildId,
          'isDone': true,
        }),
      );
      expect(toggleRes.statusCode, 200);
      expect(
        (jsonDecode(toggleRes.body) as Map<String, dynamic>)['isDone'],
        true,
      );

      // 9. POST /api/ui/focus 将桌面端切换并聚焦到项目 A 的画布 2 子节点
      final focusRes = await client.post(
        Uri.parse('$base/api/ui/focus'),
        headers: authJsonHeaders,
        body: jsonEncode(<String, dynamic>{
          'projectId': projAId,
          'sheetId': sheet2Id,
          'nodeId': sheet2ChildId,
        }),
      );
      expect(focusRes.statusCode, 200);
      expect(controller.activeProject!.id, projAId);
      expect(controller.activeProject!.activeSheetId, sheet2Id);
      expect(controller.selectedNodeId, sheet2ChildId);

      // 10. SSE 应已收到 ready（含 bootId）与 change 广播
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final combinedSse = sseEvents.join();
      expect(combinedSse, contains('event: ready'));
      expect(combinedSse, contains('"bootId":"${healthJson['bootId']}"'));
      expect(combinedSse, contains('event: change'));

      await sseSub.cancel();
      await controller.stopLocalMcpServer();
    });

    test('拒绝非本机 Host（无 Origin 防 DNS Rebinding）且慢速 POST 不阻塞 /health', () async {
      final storage = _MemStorage();
      final controller = MindMapController(
        storage: storage,
        persistAppearance: false,
        enableLocalBridge: false,
      );
      addTearDown(controller.dispose);
      await controller.initialize();
      await controller.startLocalMcpServer(port: 0);
      final port = controller.mcpActivePort;

      // 1. 构造无 Origin 但 Host 为 evil.example 的原始 HTTP 请求 -> 必须返回 403
      final rebindSocket = await Socket.connect('127.0.0.1', port);
      addTearDown(rebindSocket.destroy);
      rebindSocket.write(
        'GET /health HTTP/1.1\r\n'
        'Host: evil.example:$port\r\n'
        'Connection: close\r\n\r\n',
      );
      await rebindSocket.flush();
      final rebindReply =
          await utf8.decoder.bind(rebindSocket).join().timeout(
                const Duration(seconds: 3),
              );
      expect(rebindReply, startsWith('HTTP/1.1 403'));
      expect(rebindReply, contains('Forbidden non-local host'));

      // 2. 挂起一个仅发送部分请求体的 POST 连接，验证并发 GET /health 立即返回 200
      final stalledSocket = await Socket.connect('127.0.0.1', port);
      addTearDown(stalledSocket.destroy);
      stalledSocket.write(
        'POST /mcp HTTP/1.1\r\n'
        'Host: 127.0.0.1:$port\r\n'
        'Authorization: Bearer ${controller.mcpAuthToken}\r\n'
        'Content-Type: application/json\r\n'
        'Content-Length: 100\r\n\r\n'
        '{',
      );
      await stalledSocket.flush();

      final client = http.Client();
      addTearDown(client.close);
      final healthRes = await client
          .get(Uri.parse('http://127.0.0.1:$port/health'))
          .timeout(const Duration(seconds: 2));
      expect(healthRes.statusCode, 200);
      stalledSocket.destroy();

      await controller.stopLocalMcpServer();
    });

    test('安全回归：强制 Bearer Token 鉴权、拒绝默认 localhost CORS 反射并支持显式白名单', () async {
      final storage = _MemStorage();
      final controller = MindMapController(
        storage: storage,
        persistAppearance: false,
        enableLocalBridge: false,
      );
      addTearDown(controller.dispose);
      await controller.initialize();
      await controller.startLocalMcpServer(port: 0);

      final token = controller.mcpAuthToken;
      expect(token, isNotNull);
      expect(token!.length, greaterThanOrEqualTo(43));

      final client = http.Client();
      addTearDown(client.close);
      final base = 'http://127.0.0.1:${controller.mcpActivePort}';
      final rootId = controller.activeProject!.rootNodeId;
      final validAuth = <String, String>{'Authorization': 'Bearer $token'};
      final validAuthJson = <String, String>{
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      };
      final invalidAuth = const <String, String>{
        'Authorization': 'Bearer invalid-token-value',
      };
      final bindBody = jsonEncode(<String, dynamic>{
        'nodeId': rootId,
        'harnessName': 'Codex CLI',
        'sessionId': 'sec-regression-1',
        'status': 'running',
      });
      final mcpPingBody = jsonEncode(<String, dynamic>{
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'ping',
      });

      // 1. 未携带 Authorization 或携带错误 Token 时，所有 /api/* 与 /mcp 路由必须返回 401
      for (final headers in <Map<String, String>>[
        const <String, String>{},
        invalidAuth,
      ]) {
        final projectsRes = await client.get(
          Uri.parse('$base/api/projects'),
          headers: headers,
        );
        expect(projectsRes.statusCode, 401);
        expect(projectsRes.headers['www-authenticate'], contains('Bearer'));

        final snapshotRes = await client.get(
          Uri.parse('$base/api/map/snapshot'),
          headers: headers,
        );
        expect(snapshotRes.statusCode, 401);

        final bindRes = await client.post(
          Uri.parse('$base/api/hook/bind'),
          headers: <String, String>{
            ...headers,
            'Content-Type': 'application/json',
          },
          body: bindBody,
        );
        expect(bindRes.statusCode, 401);

        final mcpGetRes = await client.get(
          Uri.parse('$base/mcp'),
          headers: headers,
        );
        expect(mcpGetRes.statusCode, 401);

        final mcpPostRes = await client.post(
          Uri.parse('$base/mcp'),
          headers: <String, String>{
            ...headers,
            'Content-Type': 'application/json',
          },
          body: mcpPingBody,
        );
        expect(mcpPostRes.statusCode, 401);
      }

      // 2. 携带 Origin: http://localhost:3000 的请求默认返回 403 且不返回 CORS 响应头
      final originGetRes = await client.get(
        Uri.parse('$base/api/projects'),
        headers: <String, String>{
          ...validAuth,
          'Origin': 'http://localhost:3000',
        },
      );
      expect(originGetRes.statusCode, 403);
      expect(originGetRes.headers['access-control-allow-origin'], isNull);

      final preflightReq = http.Request('OPTIONS', Uri.parse('$base/mcp'))
        ..headers['Origin'] = 'http://localhost:3000';
      final preflightRes = await client.send(preflightReq);
      expect(preflightRes.statusCode, 403);
      expect(preflightRes.headers['access-control-allow-origin'], isNull);

      // 3. 携带有效 Bearer Token（无浏览器 Origin）的请求返回 200
      final okProjects = await client.get(
        Uri.parse('$base/api/projects'),
        headers: validAuth,
      );
      expect(okProjects.statusCode, 200);

      final okSnapshot = await client.get(
        Uri.parse('$base/api/map/snapshot'),
        headers: validAuth,
      );
      expect(okSnapshot.statusCode, 200);

      final okBind = await client.post(
        Uri.parse('$base/api/hook/bind'),
        headers: validAuthJson,
        body: bindBody,
      );
      expect(okBind.statusCode, 200);

      final okMcp = await client.post(
        Uri.parse('$base/mcp'),
        headers: validAuthJson,
        body: mcpPingBody,
      );
      expect(okMcp.statusCode, 200);

      // 4. 配置片段与自举提示词正确透传 Authorization: Bearer <token>
      final mcpJsonSnippet = ExMindMcpProtocol.buildMcpClientConfigJson(
        controller.mcpEndpointUrl,
        authToken: token,
      );
      expect(mcpJsonSnippet, contains('"Authorization": "Bearer $token"'));

      final codexTomlSnippet = ExMindMcpProtocol.buildCodexTomlConfig(
        controller.mcpEndpointUrl,
        authToken: token,
      );
      expect(codexTomlSnippet, contains('Authorization = "Bearer $token"'));

      final curlSnippet = ExMindMcpProtocol.buildHookCurlSnippet(
        controller.hookBaseUrl,
        authToken: token,
      );
      expect(curlSnippet, contains('-H "Authorization: Bearer $token"'));

      for (final kind in HarnessClientKind.values) {
        final prompt = HarnessPromptBuilder.buildSelfSetupPrompt(
          client: kind,
          mcpEndpointUrl: controller.mcpEndpointUrl,
          hookBaseUrl: controller.hookBaseUrl,
          mcpPort: controller.mcpActivePort,
          authToken: token,
        );
        expect(prompt, contains('Bearer $token'));
      }

      await controller.stopLocalMcpServer();
      expect(controller.mcpAuthToken, isNull);

      // 5. 显式 Origin 白名单仅放行精确匹配的 scheme + host + port
      final allowlistedService = IoHarnessBridgeService(
        allowedOrigins: const <String>{'http://localhost:3000'},
      );
      await allowlistedService.start(
        port: 0,
        callbacks: HarnessBridgeCallbacks(
          listProjects: () => const <String, dynamic>{'ok': true},
          getNodeContext: (_) => const <String, dynamic>{'ok': true},
          bindSession: (_) => const <String, dynamic>{'ok': true},
          unbindSession: (_) => const <String, dynamic>{'ok': true},
          updateTodos: (_) => const <String, dynamic>{'ok': true},
          reportResult: (_) => const <String, dynamic>{'ok': true},
          addChildNodes: (_) => const <String, dynamic>{'ok': true},
        ),
      );
      addTearDown(allowlistedService.stop);

      final allowedOriginRes = await client.get(
        Uri.parse('${allowlistedService.baseUrl}/api/projects'),
        headers: <String, String>{
          'Authorization': 'Bearer ${allowlistedService.authToken}',
          'Origin': 'http://localhost:3000',
        },
      );
      expect(allowedOriginRes.statusCode, 200);
      expect(
        allowedOriginRes.headers['access-control-allow-origin'],
        'http://localhost:3000',
      );

      final differentPortRes = await client.get(
        Uri.parse('${allowlistedService.baseUrl}/api/projects'),
        headers: <String, String>{
          'Authorization': 'Bearer ${allowlistedService.authToken}',
          'Origin': 'http://localhost:3001',
        },
      );
      expect(differentPortRes.statusCode, 403);
      expect(differentPortRes.headers['access-control-allow-origin'], isNull);
    });
  });
}
