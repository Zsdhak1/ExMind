import 'dart:convert';

import 'package:exmind/models/mind_node.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'models_and_controller_test.dart' show InMemoryStorageRepository;

void main() {
  late InMemoryStorageRepository storage;
  late MindMapController c;
  late http.Client client;
  late String base;
  late String projectId;
  late String sheetId;
  late String rootId;
  var seq = 0;

  setUp(() async {
    storage = InMemoryStorageRepository();
    c = MindMapController(
      storage: storage,
      persistAppearance: false,
      enableLocalBridge: false,
    );
    await c.initialize();
    await c.startLocalMcpServer(port: 0);
    client = http.Client();
    base = 'http://127.0.0.1:${c.mcpActivePort}';
    projectId = c.activeProject!.id;
    sheetId = c.activeProject!.activeSheetId;
    rootId = c.activeProject!.rootNodeId;
  });

  tearDown(() async {
    client.close();
    await c.stopLocalMcpServer();
    c.dispose();
  });

  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final res = await client.post(
      Uri.parse('$base/mcp'),
      headers: const {'Content-Type': 'application/json'},
      body: jsonEncode({
        'jsonrpc': '2.0',
        'id': ++seq,
        'method': method,
        'params': ?params,
      }),
    );
    expect(res.statusCode, 200);
    return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> callTool(
    String name,
    Map<String, dynamic> args, {
    bool includeDefaultTarget = true,
  }) async {
    final decoded = await rpc('tools/call', {
      'name': name,
      'arguments': {
        if (includeDefaultTarget) 'projectId': projectId,
        if (includeDefaultTarget) 'sheetId': sheetId,
        ...args,
      },
    });
    expect(decoded['error'], isNull);
    final result = decoded['result'] as Map<String, dynamic>;
    final content = (result['content'] as List<dynamic>).first
        as Map<String, dynamic>;
    return jsonDecode(content['text'] as String) as Map<String, dynamic>;
  }

  test('MCP initialize 声明 resources 能力并支持 resources/list、templates/list 与 resources/read',
      () async {
    final init = await rpc('initialize', {
      'protocolVersion': '2025-03-26',
      'clientInfo': {'name': 'test-client', 'version': '1.0.0'},
    });
    final capabilities =
        (init['result'] as Map<String, dynamic>)['capabilities']
            as Map<String, dynamic>;
    expect(capabilities['tools'], isNotNull);
    expect(capabilities['prompts'], isNotNull);
    expect(capabilities['resources'], isA<Map<String, dynamic>>());

    final templatesResp = await rpc('resources/templates/list');
    final templates = (templatesResp['result']
        as Map<String, dynamic>)['resourceTemplates'] as List<dynamic>;
    expect(templates.length, greaterThanOrEqualTo(2));

    final listResp = await rpc('resources/list');
    final resources = (listResp['result'] as Map<String, dynamic>)['resources']
        as List<dynamic>;
    final uris = resources
        .map((e) => (e as Map<String, dynamic>)['uri'] as String)
        .toList();
    expect(uris, contains('exmind://projects'));
    expect(uris, contains('exmind://projects/$projectId/sheets/$sheetId'));
    final templateUris = templates
        .map((e) => (e as Map<String, dynamic>)['uriTemplate'] as String)
        .toList();
    expect(
      templateUris,
      contains('exmind://projects/{projectId}/sheets/{sheetId}/nodes/{nodeId}'),
    );

    // 读取项目列表资源
    final readProjects = await rpc('resources/read', {
      'uri': 'exmind://projects',
    });
    final projContents = (readProjects['result']
        as Map<String, dynamic>)['contents'] as List<dynamic>;
    final projPayload = jsonDecode(
      (projContents.first as Map<String, dynamic>)['text'] as String,
    ) as Map<String, dynamic>;
    expect(projPayload['activeProjectId'], projectId);

    // 读取画布资源
    final readSheet = await rpc('resources/read', {
      'uri': 'exmind://projects/$projectId/sheets/$sheetId',
    });
    final sheetContents = (readSheet['result']
        as Map<String, dynamic>)['contents'] as List<dynamic>;
    final sheetPayload = jsonDecode(
      (sheetContents.first as Map<String, dynamic>)['text'] as String,
    ) as Map<String, dynamic>;
    expect(sheetPayload['ok'], isTrue);
    expect(sheetPayload['sheetId'], sheetId);
    expect(sheetPayload['nodes'], isA<List<dynamic>>());

    // 读取单节点资源
    final readNode = await rpc('resources/read', {
      'uri': 'exmind://projects/$projectId/sheets/$sheetId/nodes/$rootId',
    });
    final nodeContents = (readNode['result']
        as Map<String, dynamic>)['contents'] as List<dynamic>;
    final nodePayload = jsonDecode(
      (nodeContents.first as Map<String, dynamic>)['text'] as String,
    ) as Map<String, dynamic>;
    expect(nodePayload['ok'], isTrue);
    expect(nodePayload['nodeId'], rootId);

    // 非法 URI 返回 -32602
    final badUri = await rpc('resources/read', {'uri': 'exmind://unknown/uri'});
    expect((badUri['error'] as Map<String, dynamic>)['code'], -32602);
  });

  test('get_map_snapshot 与跨项目 search_nodes 不切换当前激活画布', () async {
    final toolsResp = await rpc('tools/list');
    final tools = (toolsResp['result'] as Map<String, dynamic>)['tools']
        as List<dynamic>;
    final toolNames =
        tools.map((t) => (t as Map<String, dynamic>)['name']).toSet();
    expect(
      toolNames,
      containsAll(<String>[
        'get_map_snapshot',
        'search_nodes',
        'list_sheets',
        'create_sheet',
        'rename_sheet',
        'delete_sheet',
        'upsert_relationship',
        'delete_relationship',
        'upsert_boundary',
        'delete_boundary',
        'upsert_summary',
        'delete_summary',
      ]),
    );

    // 创建第二个项目并切换回第一个项目，使第二个项目处于后台
    await c.createProject('后台研发项目');
    final bgProject = c.activeProject!;
    final bgProjectId = bgProject.id;
    final bgSheetId = bgProject.activeSheetId;
    final bgRootId = bgProject.rootNodeId;
    await c.switchProject(projectId);
    expect(c.activeProject!.id, projectId);

    // 在后台项目创建带特定 customProps 与 code 类型的节点
    final addBg = await callTool(
      'add_child_nodes',
      {
        'projectId': bgProjectId,
        'sheetId': bgSheetId,
        'parentNodeId': bgRootId,
        'nodes': [
          {
            'title': '后台分布式锁实现',
            'note': '使用租约续期机制',
            'kind': 'code',
            'isTask': true,
            'isDone': false,
            'customProps': {'owner': 'core-team', 'priority': 'P0'},
            'payload': {
              'codeLanguage': 'dart',
              'codeContent': 'void acquireLock() {}',
            },
          },
        ],
      },
      includeDefaultTarget: false,
    );
    expect(addBg['ok'], isTrue);
    expect(c.activeProject!.id, projectId);

    // 调用 get_map_snapshot 读取后台项目快照，不切换当前项目
    final snap = await callTool(
      'get_map_snapshot',
      {'projectId': bgProjectId, 'sheetId': bgSheetId},
      includeDefaultTarget: false,
    );
    expect(snap['ok'], isTrue);
    expect(snap['projectId'], bgProjectId);
    expect(c.activeProject!.id, projectId);

    // 跨项目搜索
    final search = await callTool(
      'search_nodes',
      {
        'query': '分布式锁',
        'kind': 'code',
        'isTask': true,
        'isDone': false,
        'customPropKey': 'priority',
        'customPropValue': 'P0',
      },
      includeDefaultTarget: false,
    );
    expect(search['ok'], isTrue);
    final matches = search['matches'] as List<dynamic>;
    expect(matches.length, 1);
    final hit = matches.first as Map<String, dynamic>;
    expect(hit['projectId'], bgProjectId);
    expect(hit['sheetId'], bgSheetId);
    expect(hit['kind'], 'code');
    expect(c.activeProject!.id, projectId);
  });

  test('add_child_nodes 与 update_nodes 支持全部 8 种 NodeKind 及富字段，非法载荷原子回滚',
      () async {
    final dueDateStr = '2026-08-15';
    final added = await callTool('add_child_nodes', {
      'parentNodeId': rootId,
      'nodes': [
        {
          'title': '主题节点',
          'kind': 'topic',
          'note': '主题备注',
          'isTask': true,
          'isDone': false,
          'dueDate': dueDateStr,
          'isDeliverable': true,
          'customProps': {'stage': 'alpha'},
        },
        {
          'title': '图片节点',
          'kind': 'image',
          'payload': {'imageWebUrl': 'https://example.com/arch.png'},
        },
        {
          'title': '文件节点',
          'kind': 'file',
          'payload': {'onlineViewUrl': 'https://example.com/spec.md'},
        },
        {
          'title': '清单节点',
          'kind': 'checklist',
          'payload': {
            'checklistItems': [
              {'id': 'c1', 'text': '接口联调', 'isDone': true},
              {'id': 'c2', 'text': '压力测试', 'isDone': false},
            ],
          },
        },
        {
          'title': '代码节点',
          'kind': 'code',
          'payload': {'codeLanguage': 'dart', 'codeContent': 'print("ok");'},
        },
        {
          'title': '链接节点',
          'kind': 'link',
          'payload': {
            'linkUrl': 'https://example.com/docs',
            'linkDescription': '文档',
          },
        },
        {
          'title': '指标节点',
          'kind': 'metric',
          'payload': {
            'metricValue': '99.95',
            'metricUnit': '%',
            'metricTarget': '99.9',
          },
        },
        {
          'title': '提示框节点',
          'kind': 'callout',
          'isContentCollapsed': true,
          'payload': {'calloutTone': 'risk'},
        },
      ],
    });
    expect(added['ok'], isTrue);
    final created = (added['createdNodeIds'] as List<dynamic>).cast<String>();
    expect(created.length, 8);

    final topicId = created[0];
    final topicNode = c.activeProject!.nodes[topicId]!;
    expect(topicNode.kind, NodeKind.topic);
    expect(topicNode.isTask, isTrue);
    expect(topicNode.isDeliverable, isTrue);
    expect(topicNode.dueDate, dueDateStr);
    expect(topicNode.customProps['stage'], 'alpha');

    final calloutId = created[7];
    final calloutNode = c.activeProject!.nodes[calloutId]!;
    expect(calloutNode.kind, NodeKind.callout);
    expect(calloutNode.isContentCollapsed, isTrue);
    expect(calloutNode.payload?.calloutTone, 'risk');

    // 使用 update_nodes 更新富字段
    final updated = await callTool('update_nodes', {
      'expectedRevision': c.projectRevisionOf(projectId),
      'updates': [
        {
          'nodeId': topicId,
          'isDone': true,
          'isDeliverable': false,
          'dueDate': null,
          'customProps': {'stage': 'beta', 'owner': 'qa'},
          'kind': 'metric',
          'payload': {'metricValue': '42', 'metricUnit': 'ms'},
        },
      ],
    });
    expect(updated['ok'], isTrue);
    final updatedTopic = c.activeProject!.nodes[topicId]!;
    expect(updatedTopic.kind, NodeKind.metric);
    expect(updatedTopic.isDone, isTrue);
    expect(updatedTopic.isDeliverable, isFalse);
    expect(updatedTopic.dueDate, isNull);
    expect(updatedTopic.customProps['stage'], 'beta');
    expect(updatedTopic.payload?.metricValue, '42');

    // 原子回滚：批次中第 2 项非法 kind 时，第 1 项也不能落盘
    final beforeCount = c.activeProject!.nodes.length;
    final badAdd = await callTool('add_child_nodes', {
      'parentNodeId': rootId,
      'nodes': [
        {'title': '合法节点但应回滚'},
        {'title': '非法类型节点', 'kind': 'invalid_kind'},
      ],
    });
    expect(badAdd['ok'], isFalse);
    expect(c.activeProject!.nodes.length, beforeCount);

    // update_nodes 非法 dueDate 原子回滚
    final badUpdate = await callTool('update_nodes', {
      'expectedRevision': c.projectRevisionOf(projectId),
      'updates': [
        {'nodeId': topicId, 'title': '不应生效的新标题'},
        {'nodeId': calloutId, 'dueDate': 'not-a-date'},
      ],
    });
    expect(badUpdate['ok'], isFalse);
    expect(c.activeProject!.nodes[topicId]!.title, '主题节点');
  });

  test('画布 CRUD 与关联线/外框/概要 CRUD 支持 expectedRevision 乐观锁', () async {
    // 1. 列出画布
    final list1 = await callTool('list_sheets', {});
    expect(list1['ok'], isTrue);
    expect((list1['sheets'] as List<dynamic>).length, 1);

    // 2. 新建画布
    final createdSheet = await callTool('create_sheet', {
      'title': '架构评审',
      'rootTitle': '架构评审中心',
      'expectedRevision': c.projectRevisionOf(projectId),
    });
    expect(createdSheet['ok'], isTrue);
    final newSheetId = createdSheet['sheetId'] as String;

    // 3. 错误 expectedRevision 被拒绝
    final conflictRename = await callTool('rename_sheet', {
      'sheetId': newSheetId,
      'title': '冲突重命名',
      'expectedRevision': c.projectRevisionOf(projectId) - 1,
    });
    expect(conflictRename['ok'], isFalse);
    expect(conflictRename['code'], 'VERSION_CONFLICT');

    // 4. 正确重命名画布
    final renamed = await callTool('rename_sheet', {
      'sheetId': newSheetId,
      'title': '架构终审',
      'expectedRevision': c.projectRevisionOf(projectId),
    });
    expect(renamed['ok'], isTrue);

    // 5. 在默认画布上增删改 relationship / boundary / summary
    final children = c.activeProject!.nodes[rootId]!.childrenIds;
    final n1 = children[0];
    final n2 = children[1];

    final relUpsert = await callTool('upsert_relationship', {
      'sourceNodeId': n1,
      'targetNodeId': n2,
      'label': '强依赖',
      'expectedRevision': c.projectRevisionOf(projectId),
    });
    expect(relUpsert['ok'], isTrue);
    final relId =
        (relUpsert['relationship'] as Map<String, dynamic>)['id'] as String;
    expect(c.activeProject!.relationships.any((r) => r.id == relId), isTrue);

    final bndUpsert = await callTool('upsert_boundary', {
      'nodeIds': [n1, n2],
      'title': '核心模块',
      'expectedRevision': c.projectRevisionOf(projectId),
    });
    expect(bndUpsert['ok'], isTrue);
    final bndId =
        (bndUpsert['boundary'] as Map<String, dynamic>)['id'] as String;
    expect(c.activeProject!.boundaries.any((b) => b.id == bndId), isTrue);

    final sumUpsert = await callTool('upsert_summary', {
      'childIds': [n1, n2],
      'title': '一期范围',
      'expectedRevision': c.projectRevisionOf(projectId),
    });
    expect(sumUpsert['ok'], isTrue);
    final sumId =
        (sumUpsert['summary'] as Map<String, dynamic>)['id'] as String;
    expect(c.activeProject!.summaries.any((s) => s.id == sumId), isTrue);

    // 删除三类批注
    expect(
      (await callTool('delete_relationship', {'relationshipId': relId}))['ok'],
      isTrue,
    );
    expect(
      (await callTool('delete_boundary', {'boundaryId': bndId}))['ok'],
      isTrue,
    );
    expect(
      (await callTool('delete_summary', {'summaryId': sumId}))['ok'],
      isTrue,
    );
    expect(c.activeProject!.relationships, isEmpty);
    expect(c.activeProject!.boundaries, isEmpty);
    expect(c.activeProject!.summaries, isEmpty);

    // 6. 删除新建画布，并验证无法删除最后一张画布
    final delNew = await callTool('delete_sheet', {'sheetId': newSheetId});
    expect(delNew['ok'], isTrue);
    final delLast = await callTool('delete_sheet', {'sheetId': sheetId});
    expect(delLast['ok'], isFalse);
  });

  test('MCP 分阶段画布审阅（接受/部分保留/拒绝）与后台项目待审阅徽标隔离', () async {
    final childA = c.activeProject!.nodes[rootId]!.childrenIds.first;
    final origTitle = c.activeProject!.nodes[childA]!.title;

    // 1. 当前画布：stageForReview: true 新增节点后全部拒绝
    final stagedAdd = await callTool('add_child_nodes', {
      'parentNodeId': rootId,
      'stageForReview': true,
      'nodes': [
        {'title': '待审阅节点 1'},
        {'title': '待审阅节点 2'},
      ],
    });
    expect(stagedAdd['ok'], isTrue);
    expect(stagedAdd['staged'], isTrue);
    expect(c.pendingAiReview, isNotNull);
    expect(c.pendingAiReview!.isFromMcp, isTrue);
    expect(c.pendingAiReview!.addedNodeIds.length, 2);

    c.rejectAllPendingAiNodes();
    expect(c.pendingAiReview, isNull);
    expect(
      c.activeProject!.nodes.values.any((n) => n.title == '待审阅节点 1'),
      isFalse,
    );

    // 2. 当前画布：开启全局默认策略 mcpStageEditsForReview，对 update_nodes 审阅并部分保留
    c.setMcpStageEditsForReview(true);
    final stagedUpdate = await callTool('update_nodes', {
      'expectedRevision': c.projectRevisionOf(projectId),
      'updates': [
        {'nodeId': childA, 'title': 'MCP 建议改名'},
      ],
    });
    expect(stagedUpdate['ok'], isTrue);
    expect(stagedUpdate['staged'], isTrue);
    expect(c.pendingAiReview, isNotNull);
    expect(c.pendingAiReview!.modifiedNodeIds, contains(childA));
    expect(c.activeProject!.nodes[childA]!.title, 'MCP 建议改名');

    // 取消勾选 childA 后点击“仅保留选中”，应将 childA 回滚至修改前
    c.togglePendingAiNodeKept(childA);
    c.keepSelectedPendingAiNodes();
    expect(c.pendingAiReview, isNull);
    expect(c.activeProject!.nodes[childA]!.title, origTitle);

    // 3. 后台项目：即使开启审阅策略，也不触发当前画布审阅浮条，而是记录后台待审阅徽标
    await c.createProject('后台审阅项目');
    final bgProject = c.activeProject!;
    final bgId = bgProject.id;
    final bgSheetId = bgProject.activeSheetId;
    final bgRootId = bgProject.rootNodeId;
    await c.switchProject(projectId);

    final bgWrite = await callTool(
      'add_child_nodes',
      {
        'projectId': bgId,
        'sheetId': bgSheetId,
        'parentNodeId': bgRootId,
        'stageForReview': true,
        'nodes': [
          {'title': '后台待审阅节点'},
        ],
      },
      includeDefaultTarget: false,
    );
    expect(bgWrite['ok'], isTrue);
    expect(bgWrite['staged'], isFalse);
    expect(bgWrite['pendingReviewBadgeRecorded'], isTrue);
    expect(c.pendingAiReview, isNull);
    expect(c.pendingMcpReviewBadges.length, 1);
    expect(c.pendingMcpReviewBadges.first.projectId, bgId);
    expect(c.pendingMcpReviewBadges.first.sheetId, bgSheetId);
  });
}
