import 'dart:async';
import 'dart:convert';

import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'models_and_controller_test.dart' show InMemoryStorageRepository;

class _DelayedLoadStorage extends InMemoryStorageRepository {
  final started = Completer<void>();
  final resume = Completer<void>();
  String? pauseProject;

  @override
  Future<MindMapProject?> loadProject(String projectId) async {
    final value = await super.loadProject(projectId);
    if (pauseProject == projectId && !started.isCompleted) {
      started.complete();
      await resume.future;
    }
    return value;
  }
}

void main() {
  late _DelayedLoadStorage storage;
  late MindMapController c;
  late http.Client client;
  late String base, project, sheet, root;
  int sequence = 0;

  setUp(() async {
    storage = _DelayedLoadStorage();
    c = MindMapController(
      storage: storage,
      persistAppearance: false,
      enableLocalBridge: false,
    );
    await c.initialize();
    await c.startLocalMcpServer(port: 0);
    client = http.Client();
    base = 'http://127.0.0.1:${c.mcpActivePort}';
    project = c.activeProject!.id;
    sheet = c.activeProject!.activeSheetId;
    root = c.activeProject!.rootNodeId;
  });
  tearDown(() async {
    client.close();
    await c.stopLocalMcpServer();
    c.dispose();
  });
  Future<Map<String, dynamic>> call(
    String name,
    Map<String, dynamic> args,
  ) async {
    final res = await client.post(
      Uri.parse('$base/mcp'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ${c.mcpAuthToken}',
      },
      body: jsonEncode({
        'id': ++sequence,
        'jsonrpc': '2.0',
        'method': 'tools/call',
        'params': {
          'name': name,
          'arguments': {'projectId': project, 'sheetId': sheet, ...args},
        },
      }),
    );
    expect(res.statusCode, 200);
    final result = jsonDecode(utf8.decode(res.bodyBytes))['result'];
    final payload = jsonDecode(result['content'][0]['text']);
    expect(result['isError'], payload['ok'] == false);
    return payload;
  }

  Future<Map<String, dynamic>> edit(
    List<Map<String, dynamic>> changes, {
    Object? revision,
  }) => call('update_nodes', {
    'expectedRevision': revision ?? c.projectRevisionOf(project),
    'updates': changes,
  });

  test('打开的画布整批移动、排序和折叠，保留会话、任务和子树，并能整体撤销重做', () async {
    final initial = c.activeProject!;
    final ids = initial.nodes[root]!.childrenIds;
    final a = ids.first, b = ids[1];
    await call('bind_harness_session', {
      'nodeId': a,
      'sessionId': 'move-test',
      'harnessName': 'Codex',
    });
    final before = c.activeProject!;
    final old = before.nodes[a]!;
    final rev = c.projectRevisionOf(project);
    final result = await edit([
      {'nodeId': a, 'title': '新名称', 'parentId': b, 'index': 0},
      {'nodeId': b, 'index': 1, 'isCollapsed': true},
    ]);
    expect(result['ok'], true, reason: result.toString());
    expect(result['projectRevision'], rev + 1);
    final after = c.activeProject!;
    expect(after.nodes[root]!.childrenIds[1], b);
    expect(after.nodes[root]!.childrenIds, isNot(contains(a)));
    expect(after.nodes[b]!.childrenIds.first, a);
    expect(after.nodes[b]!.isCollapsed, true);
    final moved = after.nodes[a]!;
    expect(moved.parentId, b);
    expect(moved.title, '新名称');
    expect(moved.harness, old.harness);
    expect(moved.note, old.note);
    expect(moved.childrenIds, old.childrenIds);
    expect(moved.isDone, old.isDone);
    expect(moved.attachments, old.attachments);
    final ctx = await call('get_node_context', {'nodeId': a});
    expect(ctx['parentId'], b);
    expect(ctx['title'], '新名称');
    final noChange = await edit([
      {'nodeId': a, 'index': 0, 'title': '新名称'},
    ]);
    expect(noChange['updatedNodeIds'], isEmpty);
    expect(noChange['projectRevision'], rev + 1);
    c.undo();
    expect(c.activeProject, before);
    expect(c.projectRevisionOf(project), rev + 2);
    expect(
      (await edit([
        {'nodeId': a, 'title': '过期写入'},
      ], revision: rev + 1))['code'],
      'VERSION_CONFLICT',
    );
    c.redo();
    expect(c.activeProject, after);
    expect(c.projectRevisionOf(project), rev + 3);
    await c.flushSave();
    expect((await storage.loadProject(project))!.nodes[a]!.parentId, b);
  });

  test('后续操作失败时不留下中间修改，不接受错误版本或未知字段', () async {
    final before = c.activeProject!;
    final ids = before.nodes[root]!.childrenIds;
    final a = ids.first, b = ids[1];
    final rev = c.projectRevisionOf(project);
    for (final (bad, code) in [
      ({'nodeId': b, 'parentId': a}, 'CYCLE'),
      ({'nodeId': b, 'parentId': b}, 'CYCLE'),
      ({'nodeId': root, 'index': 1}, 'ROOT_MOVE'),
      ({'nodeId': a, 'index': 999}, 'INVALID_INDEX'),
      ({'nodeId': a, 'parentId': 'missing'}, 'NODE_NOT_FOUND'),
      ({'nodeId': a, 'title': '   '}, 'INVALID_ARGUMENT'),
      ({'nodeId': a, 'index': 1.2}, 'INVALID_ARGUMENT'),
      ({'nodeId': a, 'wrong': true}, 'INVALID_ARGUMENT'),
    ]) {
      final result = await edit([
        {'nodeId': a, 'parentId': b},
        bad,
      ]);
      expect(result['code'], code, reason: result.toString());
      expect(result['updateIndex'], 1);
      expect(c.activeProject, before);
      expect(c.projectRevisionOf(project), rev);
    }
    for (final revision in ['bad', 1.1]) {
      final result = await call('add_child_nodes', {
        'parentNodeId': root,
        'expectedRevision': revision,
        'nodes': [
          {'title': '不应创建'},
        ],
      });
      expect(result['code'], 'INVALID_ARGUMENT');
    }
    expect(c.activeProject, before);
  });

  test('加载其他项目期间收到的原画布写入也能落盘，重新打开后索引与标题一致', () async {
    await c.createProject('目标项目');
    final other = c.activeProject!.id;
    await c.switchProject(project);
    storage.pauseProject = other;
    final opening = c.switchProject(other);
    await storage.started.future;
    final result = await edit([
      {'nodeId': root, 'title': '更新后的项目'},
    ]);
    storage.resume.complete();
    await opening;
    expect(result['ok'], true);
    expect(c.activeProject!.id, other);
    expect((await storage.loadProject(project))!.name, '更新后的项目');
    await c.switchProject(project);
    expect(c.activeProject!.nodes[root]!.title, '更新后的项目');
    final index = await storage.loadIndex();
    expect(index.projects.firstWhere((p) => p.id == project).name, '更新后的项目');
  });

  test('并发写入仅接受一个版本，后台画布和项目更新不切走当前视图', () async {
    final id = c.activeProject!.nodes[root]!.childrenIds.first;
    final second = c.addSheet(title: '第二张')!;
    final sseReq = http.Request('GET', Uri.parse('$base/api/events'))
      ..headers['Authorization'] = 'Bearer ${c.mcpAuthToken}';
    final stream = await client.send(sseReq);
    final event = stream.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .where((line) => line.startsWith('data: '))
        .skip(1)
        .map((line) => jsonDecode(line.substring(6)))
        .first
        .timeout(const Duration(seconds: 5));
    final rev = c.projectRevisionOf(project);
    final results = await Future.wait([
      for (final t in ['名称甲', '名称乙'])
        edit([
          {'nodeId': id, 'title': t},
        ], revision: rev),
    ]);
    expect(results.where((r) => r['ok'] == true), hasLength(1));
    expect(results.where((r) => r['code'] == 'VERSION_CONFLICT'), hasLength(1));
    final change = await event;
    expect(change['sheetId'], sheet);
    expect(change['nodeId'], id);
    expect(change['projectRevision'], rev + 1);
    expect(c.activeProject!.activeSheetId, second);
    expect(c.activeProject!.nodes.containsKey(id), false);
    expect(
      (await call('get_node_context', {'nodeId': id}))['title'],
      isIn(['名称甲', '名称乙']),
    );
    await c.createProject('其他项目');
    final current = c.activeProject!;
    final result = await edit([
      {'nodeId': id, 'title': '后台更新'},
    ]);
    expect(result['ok'], true);
    expect(c.activeProject, current);
    expect((await storage.loadIndex()).lastActiveProjectId, current.id);
    expect(
      (await c.loadProjectSnapshot(project))!
          .resolvedSheets
          .first
          .nodes[id]!
          .title,
      '后台更新',
    );
    await c.switchProject(project);
    c.switchSheet(sheet);
    expect(c.activeProject!.nodes[id]!.title, '后台更新');
  });
}
