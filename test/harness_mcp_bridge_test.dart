import 'dart:convert';
import 'dart:io';

import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/services/harness_bridge_service.dart';
import 'package:exmind/services/harness_bridge_service_io.dart';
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
      expect(token, isNotEmpty);

      final client = http.Client();
      addTearDown(client.close);
      final base = 'http://127.0.0.1:${controller.mcpActivePort}';
      final authHeaders = <String, String>{
        'Authorization': 'Bearer $token',
      };
      final authJsonHeaders = <String, String>{
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      };

      // 1. /health 检查
      final healthRes = await client.get(
        Uri.parse('$base/health'),
        headers: authHeaders,
      );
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
      final token = controller.mcpAuthToken!;
      final authHeaders = <String, String>{'Authorization': 'Bearer $token'};
      final authJsonHeaders = <String, String>{
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      };
      final client = http.Client();
      addTearDown(client.close);
      final base = 'http://127.0.0.1:${controller.mcpActivePort}';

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
      final healthJson = jsonDecode(
        (await client.get(Uri.parse('$base/health'), headers: authHeaders)).body,
      ) as Map<String, dynamic>;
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
        ..headers.addAll(authHeaders);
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
        headers: authHeaders,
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
        headers: authHeaders,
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
        headers: authHeaders,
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
      final token = controller.mcpAuthToken!;
      final stalledSocket = await Socket.connect('127.0.0.1', port);
      addTearDown(stalledSocket.destroy);
      stalledSocket.write(
        'POST /mcp HTTP/1.1\r\n'
        'Host: 127.0.0.1:$port\r\n'
        'Authorization: Bearer $token\r\n'
        'Content-Type: application/json\r\n'
        'Content-Length: 100\r\n\r\n'
        '{',
      );
      await stalledSocket.flush();

      final client = http.Client();
      addTearDown(client.close);
      final healthRes = await client
          .get(
            Uri.parse('http://127.0.0.1:$port/health'),
            headers: <String, String>{'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 2));
      expect(healthRes.statusCode, 200);
      stalledSocket.destroy();

      await controller.stopLocalMcpServer();
    });

    test('默认拒绝浏览器 Origin 反射（403 无 CORS 头），仅放行无 Origin 本地客户端与显式白名单 Origin', () async {
      final storage = _MemStorage();
      final controller = MindMapController(
        storage: storage,
        persistAppearance: false,
        enableLocalBridge: false,
      );
      addTearDown(controller.dispose);
      await controller.initialize();
      await controller.startLocalMcpServer(port: 0);
      addTearDown(controller.stopLocalMcpServer);

      final client = http.Client();
      addTearDown(client.close);
      final base = 'http://127.0.0.1:${controller.mcpActivePort}';
      final token = controller.mcpAuthToken!;

      // 1. 无 Origin 请求携带有效 Bearer Token 正常放行
      final nativeProjectsRes = await client.get(
        Uri.parse('$base/api/projects'),
        headers: <String, String>{'Authorization': 'Bearer $token'},
      );
      expect(nativeProjectsRes.statusCode, 200);
      expect(nativeProjectsRes.headers['access-control-allow-origin'], isNull);

      final nativeMcpRes = await client.post(
        Uri.parse('$base/mcp'),
        headers: <String, String>{
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode(const <String, dynamic>{
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'ping',
        }),
      );
      expect(nativeMcpRes.statusCode, 200);

      // 2. 携带浏览器 Origin: http://localhost:3000 默认返回 403 且不返回 CORS 响应头
      final originGetRes = await client.get(
        Uri.parse('$base/api/projects'),
        headers: <String, String>{
          'Origin': 'http://localhost:3000',
          'Authorization': 'Bearer $token',
        },
      );
      expect(originGetRes.statusCode, 403);
      expect(originGetRes.headers['access-control-allow-origin'], isNull);

      final originMcpRes = await client.post(
        Uri.parse('$base/mcp'),
        headers: <String, String>{
          'Content-Type': 'application/json',
          'Origin': 'http://127.0.0.1:8080',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode(const <String, dynamic>{
          'jsonrpc': '2.0',
          'id': 2,
          'method': 'ping',
        }),
      );
      expect(originMcpRes.statusCode, 403);
      expect(originMcpRes.headers['access-control-allow-origin'], isNull);

      final preflightReq = http.Request('OPTIONS', Uri.parse('$base/mcp'))
        ..headers['Origin'] = 'http://localhost:3000';
      final preflightRes = await client.send(preflightReq);
      expect(preflightRes.statusCode, 403);
      expect(preflightRes.headers['access-control-allow-origin'], isNull);

      // 3. 显式 allowedOrigins 白名单仅放行精确匹配的 scheme + host + port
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
      final allowlistedToken = allowlistedService.authToken!;

      final allowedOriginNoAuthRes = await client.get(
        Uri.parse('${allowlistedService.baseUrl}/api/projects'),
        headers: const <String, String>{'Origin': 'http://localhost:3000'},
      );
      expect(allowedOriginNoAuthRes.statusCode, 401);

      final allowedOriginRes = await client.get(
        Uri.parse('${allowlistedService.baseUrl}/api/projects'),
        headers: <String, String>{
          'Origin': 'http://localhost:3000',
          'Authorization': 'Bearer $allowlistedToken',
        },
      );
      expect(allowedOriginRes.statusCode, 200);
      expect(
        allowedOriginRes.headers['access-control-allow-origin'],
        'http://localhost:3000',
      );
      expect(
        allowedOriginRes.headers['access-control-allow-headers'],
        contains('Authorization'),
      );
      expect(allowedOriginRes.headers['vary'], contains('Origin'));

      final allowedPreflightReq = http.Request(
        'OPTIONS',
        Uri.parse('${allowlistedService.baseUrl}/mcp'),
      )..headers['Origin'] = 'http://localhost:3000';
      final allowedPreflightRes = await client.send(allowedPreflightReq);
      expect(allowedPreflightRes.statusCode, 204);
      expect(
        allowedPreflightRes.headers['access-control-allow-origin'],
        'http://localhost:3000',
      );
      expect(
        allowedPreflightRes.headers['access-control-allow-headers'],
        contains('Authorization'),
      );

      for (final rejectedOrigin in const <String>[
        'http://localhost:3001',
        'https://localhost:3000',
        'http://localhost:3000/path',
        'http://127.0.0.1:3000',
      ]) {
        final rejectedRes = await client.get(
          Uri.parse('${allowlistedService.baseUrl}/api/projects'),
          headers: <String, String>{'Origin': rejectedOrigin},
        );
        expect(
          rejectedRes.statusCode,
          403,
          reason: 'Expected 403 for non-allowlisted origin $rejectedOrigin',
        );
        expect(rejectedRes.headers['access-control-allow-origin'], isNull);
      }
    });

    test('拒绝重复 Host 与重复 Origin 请求头（返回 403 而非 500）', () async {
      final storage = _MemStorage();
      final controller = MindMapController(
        storage: storage,
        persistAppearance: false,
        enableLocalBridge: false,
      );
      addTearDown(controller.dispose);
      await controller.initialize();
      await controller.startLocalMcpServer(port: 0);
      addTearDown(controller.stopLocalMcpServer);
      final port = controller.mcpActivePort;

      Future<String> sendRaw(String payload) async {
        final socket = await Socket.connect('127.0.0.1', port);
        addTearDown(socket.destroy);
        socket.write(payload);
        await socket.flush();
        return utf8.decoder
            .bind(socket)
            .join()
            .timeout(const Duration(seconds: 3));
      }

      final dupHostReply = await sendRaw(
        'GET /health HTTP/1.1\r\n'
        'Host: 127.0.0.1:$port\r\n'
        'Host: evil.example:$port\r\n'
        'Connection: close\r\n\r\n',
      );
      expect(dupHostReply, startsWith('HTTP/1.1 403'));
      expect(dupHostReply, contains('Forbidden non-local host'));

      final dupOriginReply = await sendRaw(
        'GET /health HTTP/1.1\r\n'
        'Host: 127.0.0.1:$port\r\n'
        'Origin: http://localhost:3000\r\n'
        'Origin: https://evil.example\r\n'
        'Connection: close\r\n\r\n',
      );
      expect(dupOriginReply, startsWith('HTTP/1.1 403'));
      expect(dupOriginReply, contains('Forbidden origin'));
    });

    test('强制校验每用户 Bearer Token 并写入私有运行凭证文件', () async {
      final tempRuntimeDir =
          await Directory.systemTemp.createTemp('exmind_bridge_runtime_');
      addTearDown(() async {
        if (await tempRuntimeDir.exists()) {
          await tempRuntimeDir.delete(recursive: true);
        }
      });

      final bridge = IoHarnessBridgeService(runtimeDirectory: tempRuntimeDir);
      final storage = _MemStorage();
      final controller = MindMapController(
        storage: storage,
        harnessBridge: bridge,
        persistAppearance: false,
        enableLocalBridge: false,
      );
      addTearDown(controller.dispose);
      await controller.initialize();
      await controller.startLocalMcpServer(port: 0);
      addTearDown(controller.stopLocalMcpServer);

      final token = controller.mcpAuthToken;
      final descriptorPath = controller.mcpRuntimeDescriptorPath;
      expect(token, isNotNull);
      expect(token!.length, greaterThanOrEqualTo(32));
      expect(descriptorPath, isNotNull);

      final descriptorFile = File(descriptorPath!);
      expect(descriptorFile.existsSync(), isTrue);
      if (!Platform.isWindows) {
        expect(descriptorFile.statSync().mode & 0x1ff, 0x180); // 0600
        expect(descriptorFile.parent.statSync().mode & 0x1ff, 0x1c0); // 0700
      }
      final descriptorJson =
          jsonDecode(descriptorFile.readAsStringSync()) as Map<String, dynamic>;
      expect(descriptorJson['port'], controller.mcpActivePort);
      expect(descriptorJson['token'], token);
      expect(descriptorJson['pid'], pid);

      final client = http.Client();
      addTearDown(client.close);
      final base = 'http://127.0.0.1:${controller.mcpActivePort}';

      // 1. 缺失 Authorization 头 -> 401
      expect((await client.get(Uri.parse('$base/health'))).statusCode, 401);
      expect((await client.get(Uri.parse('$base/api/projects'))).statusCode, 401);
      expect((await client.get(Uri.parse('$base/api/events'))).statusCode, 401);

      final noAuthMcpRes = await client.post(
        Uri.parse('$base/mcp'),
        headers: const <String, String>{'Content-Type': 'application/json'},
        body: jsonEncode(const <String, dynamic>{
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'ping',
        }),
      );
      expect(noAuthMcpRes.statusCode, 401);
      expect(noAuthMcpRes.headers['www-authenticate'], contains('Bearer'));

      final noAuthBindRes = await client.post(
        Uri.parse('$base/api/hook/bind'),
        headers: const <String, String>{'Content-Type': 'application/json'},
        body: jsonEncode(const <String, dynamic>{
          'harnessName': 'Codex CLI',
          'sessionId': 'unauth-1',
        }),
      );
      expect(noAuthBindRes.statusCode, 401);

      // 2. 错误或格式非法的 Authorization 头 -> 401
      for (final badHeader in const <String>[
        'Bearer wrong-token',
        'Basic dXNlcjpwYXNz',
        'Bearer ',
        'token-without-scheme',
      ]) {
        final badMcp = await client.post(
          Uri.parse('$base/mcp'),
          headers: <String, String>{
            'Content-Type': 'application/json',
            'Authorization': badHeader,
          },
          body: jsonEncode(const <String, dynamic>{
            'jsonrpc': '2.0',
            'id': 2,
            'method': 'ping',
          }),
        );
        expect(badMcp.statusCode, 401, reason: 'Expected 401 for "$badHeader"');

        final badBind = await client.post(
          Uri.parse('$base/api/hook/bind'),
          headers: <String, String>{
            'Content-Type': 'application/json',
            'Authorization': badHeader,
          },
          body: jsonEncode(const <String, dynamic>{
            'harnessName': 'Codex CLI',
            'sessionId': 'bad-auth-1',
          }),
        );
        expect(badBind.statusCode, 401, reason: 'Expected 401 for "$badHeader"');
      }

      // 3. 重复 Authorization 头 -> 401
      final socket = await Socket.connect('127.0.0.1', controller.mcpActivePort);
      addTearDown(socket.destroy);
      socket.write(
        'GET /health HTTP/1.1\r\n'
        'Host: 127.0.0.1:${controller.mcpActivePort}\r\n'
        'Authorization: Bearer $token\r\n'
        'Authorization: Bearer $token\r\n'
        'Connection: close\r\n\r\n',
      );
      await socket.flush();
      final dupAuthReply = await utf8.decoder
          .bind(socket)
          .join()
          .timeout(const Duration(seconds: 3));
      expect(dupAuthReply, startsWith('HTTP/1.1 401'));

      // 4. 有效 Bearer Token 放行 /mcp 与 /api/hook/bind
      final validMcp = await client.post(
        Uri.parse('$base/mcp'),
        headers: <String, String>{
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode(const <String, dynamic>{
          'jsonrpc': '2.0',
          'id': 3,
          'method': 'ping',
        }),
      );
      expect(validMcp.statusCode, 200);

      final validBind = await client.post(
        Uri.parse('$base/api/hook/bind'),
        headers: <String, String>{
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode(const <String, dynamic>{
          'harnessName': 'Codex CLI',
          'sessionId': 'valid-auth-1',
        }),
      );
      expect(validBind.statusCode, 200);

      // 5. 停止服务后清理令牌与私有凭证文件
      await controller.stopLocalMcpServer();
      expect(controller.mcpAuthToken, isNull);
      expect(controller.mcpRuntimeDescriptorPath, isNull);
      expect(descriptorFile.existsSync(), isFalse);
    });

    test('拒绝 UNC、Windows 设备、NUL 与 NTFS ADS workspacePath（绑定与打开边界）', () async {
      final storage = _MemStorage();
      final controller = MindMapController(
        storage: storage,
        persistAppearance: false,
        enableLocalBridge: false,
      );
      addTearDown(controller.dispose);
      await controller.initialize();
      await controller.startLocalMcpServer(port: 0);
      addTearDown(controller.stopLocalMcpServer);

      final token = controller.mcpAuthToken!;
      final base = 'http://127.0.0.1:${controller.mcpActivePort}';
      final rootId = controller.activeProject!.rootNodeId;
      final client = http.Client();
      addTearDown(client.close);

      const blockedPaths = <String>[
        r'\\127.0.0.1\share',
        '//127.0.0.1/share',
        r'\\?\C:\Windows\System32',
        r'\\.\pipe\exmind',
        'C:\\repo\\dir\x00hidden',
        r'C:\repo\dir:hidden',
        r'C:\repo\dir::$DATA',
      ];

      final service = IoHarnessBridgeService();
      for (final blockedPath in blockedPaths) {
        // 1. /api/hook/bind 返回 400 且不持久化危险 workspacePath
        final hookRes = await client.post(
          Uri.parse('$base/api/hook/bind'),
          headers: <String, String>{
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode(<String, dynamic>{
            'nodeId': rootId,
            'harnessName': 'Codex CLI',
            'sessionId': 'unc-check',
            'workspacePath': blockedPath,
          }),
        );
        expect(
          hookRes.statusCode,
          400,
          reason: 'Expected 400 on /api/hook/bind for $blockedPath',
        );
        final hookJson = jsonDecode(hookRes.body) as Map<String, dynamic>;
        expect(hookJson['ok'], false);
        expect(hookJson['code'], 'INVALID_WORKSPACE_PATH');
        expect(controller.activeProject!.nodes[rootId]!.harness, isNull);

        // 2. MCP bind_harness_session 返回 isError: true
        final mcpRes = await client.post(
          Uri.parse('$base/mcp'),
          headers: <String, String>{
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode(<String, dynamic>{
            'jsonrpc': '2.0',
            'id': 99,
            'method': 'tools/call',
            'params': <String, dynamic>{
              'name': 'bind_harness_session',
              'arguments': <String, dynamic>{
                'nodeId': rootId,
                'harnessName': 'Codex CLI',
                'sessionId': 'unc-check-mcp',
                'workspacePath': blockedPath,
              },
            },
          }),
        );
        expect(mcpRes.statusCode, 200);
        final mcpDecoded = jsonDecode(mcpRes.body) as Map<String, dynamic>;
        expect(mcpDecoded['result']['isError'], true);
        expect(controller.activeProject!.nodes[rootId]!.harness, isNull);

        // 3. openWorkspaceFolder 拒绝危险路径（不触发 SMB / explorer）
        final openResult = await service.openWorkspaceFolder(blockedPath);
        expect(
          openResult.success,
          false,
          reason: 'Expected openWorkspaceFolder to block $blockedPath',
        );
        expect(openResult.message, contains('安全策略'));

        // 4. jumpBackToSession 对历史导图中的危险 workspacePath 返回明确拦截结果
        final jumpResult = await service.jumpBackToSession(
          HarnessBinding(
            harnessName: 'Generic Harness',
            sessionId: 'legacy-1',
            workspacePath: blockedPath,
            updatedAt: DateTime.utc(2026, 12, 30),
          ),
        );
        expect(
          jumpResult.success,
          false,
          reason: 'Expected jumpBackToSession to block $blockedPath',
        );
        expect(jumpResult.message, contains('安全策略'));
      }
    });
  });
}
