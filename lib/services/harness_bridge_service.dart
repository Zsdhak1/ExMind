import 'dart:async';
import 'dart:convert';

import '../models/mind_node.dart';
import 'harness_bridge_service_web.dart'
    if (dart.library.io) 'harness_bridge_service_io.dart' as impl;

/// 本地 MCP / Hook 服务运行状态。
enum HarnessServerState {
  stopped,
  running,
  error,
  unsupported,
}

/// 供 MCP / Hook 服务端回调到 MindMapController 的业务适配器。
/// 新增回调均为可选可空，保持既有调用方 100% 向后兼容。
class HarnessBridgeCallbacks {
  const HarnessBridgeCallbacks({
    required this.listProjects,
    required this.getNodeContext,
    required this.bindSession,
    required this.unbindSession,
    required this.updateTodos,
    required this.reportResult,
    required this.addChildNodes,
    this.updateNodes,
    this.getNodeContextWithArgs,
    this.getMapSnapshot,
    this.findBindings,
    this.focusNode,
    this.toggleNodeDone,
    this.getRevisionInfo,
    this.listResources,
    this.searchNodes,
    this.listSheets,
    this.createSheet,
    this.renameSheet,
    this.deleteSheet,
    this.upsertRelationship,
    this.deleteRelationship,
    this.upsertBoundary,
    this.deleteBoundary,
    this.upsertSummary,
    this.deleteSummary,
  });

  final FutureOr<Map<String, dynamic>> Function() listProjects;
  final FutureOr<Map<String, dynamic>> Function(String? nodeId) getNodeContext;
  final FutureOr<Map<String, dynamic>> Function(Map<String, dynamic> args)
      bindSession;
  final FutureOr<Map<String, dynamic>> Function(Map<String, dynamic> args)
      unbindSession;
  final FutureOr<Map<String, dynamic>> Function(Map<String, dynamic> args)
      updateTodos;
  final FutureOr<Map<String, dynamic>> Function(Map<String, dynamic> args)
      reportResult;
  final FutureOr<Map<String, dynamic>> Function(Map<String, dynamic> args)
      addChildNodes;
  final FutureOr<Map<String, dynamic>> Function(Map<String, dynamic> args)?
      updateNodes;

  final FutureOr<Map<String, dynamic>> Function(Map<String, dynamic> args)?
      getNodeContextWithArgs;
  final FutureOr<Map<String, dynamic>> Function(
    String? projectId,
    String? sheetId,
  )? getMapSnapshot;
  final FutureOr<Map<String, dynamic>> Function(Map<String, dynamic> query)?
      findBindings;
  final FutureOr<Map<String, dynamic>> Function(Map<String, dynamic> args)?
      focusNode;
  final FutureOr<Map<String, dynamic>> Function(Map<String, dynamic> args)?
      toggleNodeDone;
  final Map<String, dynamic> Function()? getRevisionInfo;
  final FutureOr<List<Map<String, dynamic>>> Function()? listResources;
  final FutureOr<Map<String, dynamic>> Function(Map<String, dynamic> args)?
      searchNodes;
  final FutureOr<Map<String, dynamic>> Function(Map<String, dynamic> args)?
      listSheets;
  final FutureOr<Map<String, dynamic>> Function(Map<String, dynamic> args)?
      createSheet;
  final FutureOr<Map<String, dynamic>> Function(Map<String, dynamic> args)?
      renameSheet;
  final FutureOr<Map<String, dynamic>> Function(Map<String, dynamic> args)?
      deleteSheet;
  final FutureOr<Map<String, dynamic>> Function(Map<String, dynamic> args)?
      upsertRelationship;
  final FutureOr<Map<String, dynamic>> Function(Map<String, dynamic> args)?
      deleteRelationship;
  final FutureOr<Map<String, dynamic>> Function(Map<String, dynamic> args)?
      upsertBoundary;
  final FutureOr<Map<String, dynamic>> Function(Map<String, dynamic> args)?
      deleteBoundary;
  final FutureOr<Map<String, dynamic>> Function(Map<String, dynamic> args)?
      upsertSummary;
  final FutureOr<Map<String, dynamic>> Function(Map<String, dynamic> args)?
      deleteSummary;
}

/// 反向跳转现场的执行结果。
class HarnessJumpResult {
  const HarnessJumpResult({
    required this.success,
    required this.message,
    this.copiedText,
  });

  final bool success;
  final String message;

  /// 若外部客户端暂不支持按 ID 精准深链，可顺带复制对话标题方便 1 秒定位。
  final String? copiedText;
}

/// 外部 AI Harness 本地桥接服务抽象：
/// - 桌面端：在 `127.0.0.1` 启动 MCP (Streamable HTTP) + 轻量 REST Hook 服务，并支持原生反向跳转现场；
/// - 网页端：优雅降级为只读快照展示。
abstract class HarnessBridgeService {
  static const int defaultPort = 47831;
  static const Set<String> directJumpSchemes = <String>{
    'http',
    'https',
    'antigravity',
    'antigravity-ide',
    'vscode',
    'cursor',
  };

  static final RegExp _codexSessionIdPattern = RegExp(r'^[a-zA-Z0-9._:-]+$');
  static final RegExp _threadId = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    caseSensitive: false,
  );

  /// Only route local thread IDs. Never launch a URI supplied by the map.
  static Uri? codexThreadUri(HarnessBinding binding) {
    final id = binding.sessionId.trim();
    if (!binding.harnessName.toLowerCase().contains('codex') ||
        !_threadId.hasMatch(id)) {
      return null;
    }
    return Uri(scheme: 'codex', host: 'threads', path: '/${id.toLowerCase()}');
  }

  static bool isValidCodexSessionId(String sessionId) {
    final trimmed = sessionId.trim();
    return trimmed.isNotEmpty && _codexSessionIdPattern.hasMatch(trimmed);
  }

  static String? resolveTerminalCommandForConfirm(HarnessBinding binding) {
    if (codexThreadUri(binding) != null) return null;
    var command = binding.resumeCommand?.trim();
    if (command == null || command.isEmpty) {
      if (binding.harnessName.toLowerCase().contains('codex') &&
          isValidCodexSessionId(binding.sessionId)) {
        command = 'codex resume ${binding.sessionId.trim()}';
      }
    }
    if (command == null || command.isEmpty) return null;
    final uri = Uri.tryParse(command);
    final scheme = uri?.scheme.toLowerCase() ?? '';
    if (uri != null && directJumpSchemes.contains(scheme)) {
      return null;
    }
    return command;
  }

  bool get supportsLocalServer;
  bool get supportsJumpBack;
  HarnessServerState get state;
  int get activePort;
  String? get lastError;

  String get baseUrl => 'http://127.0.0.1:$activePort';
  String get mcpEndpointUrl => '$baseUrl/mcp';
  String get hookBaseUrl => '$baseUrl/api/hook';

  Future<void> start({
    required int port,
    required HarnessBridgeCallbacks callbacks,
  });

  Future<void> stop();

  Future<HarnessJumpResult> jumpBackToSession(HarnessBinding binding);

  Future<HarnessJumpResult> openWorkspaceFolder(String workspacePath);

  /// 向已连接的 SSE 事件订阅端广播轻量变更事件（默认空实现以兼容 Web / 测试桩）。
  void publishEvent(Map<String, dynamic> event) {}
}

HarnessBridgeService createHarnessBridgeService() =>
    impl.createPlatformHarnessBridgeService();

/// 极简 5 工具 MCP 协议定义 + JSON-RPC 2.0 请求路由器（纯 Dart，桌面与单测共用）。
class ExMindMcpProtocol {
  const ExMindMcpProtocol._();

  static const String protocolVersion = '2025-03-26';
  static const String serverName = 'exmind-local-mcp';
  static const String serverVersion = '1.3.0';
  static const List<String> serverCapabilities = <String>[
    'multi_project',
    'multi_sheet',
    'snapshot_304',
    'sse_events',
    'find_bindings',
    'focus_node',
    'node_toggle_done',
    'update_nodes',
    'resources',
    'get_map_snapshot',
    'search_nodes',
    'rich_nodes',
    'sheets',
    'annotations',
    'staged_review',
  ];

  static const List<String> _nodeKinds = <String>[
    'topic',
    'image',
    'file',
    'checklist',
    'code',
    'link',
    'metric',
    'callout',
  ];

  static List<Map<String, dynamic>> resourceTemplateDefinitions() {
    return <Map<String, dynamic>>[
      <String, dynamic>{
        'uriTemplate': 'exmind://projects/{projectId}/sheets/{sheetId}',
        'name': 'ExMind Sheet Snapshot',
        'description': '读取指定项目和画布的完整节点树、富内容载荷与标注快照（JSON）。',
        'mimeType': 'application/json',
      },
      <String, dynamic>{
        'uriTemplate':
            'exmind://projects/{projectId}/sheets/{sheetId}/nodes/{nodeId}',
        'name': 'ExMind Node Context',
        'description': '读取指定节点的完整上下文、富内容载荷、备注、自定义属性与 Harness 会话（JSON）。',
        'mimeType': 'application/json',
      },
    ];
  }

  /// 注入给连接本 MCP 的 Agent 的核心自举协作指引（随 initialize.instructions 返回）。
  static const String serverInstructions = '''
你是接入 ExMind 本地项目导图 MCP 的开发协作 Agent。请主动使用本 MCP 同步研发进度，让用户在导图画布上实时看到推进状态：
1. 开始任何开发或排查任务前：先调用 `list_projects` 定位对应导图节点（必要时用 `add_child_nodes` 补齐子任务），随即调用 `bind_harness_session` 绑定当前会话（请填写人类可读的 `sessionTitle` 与初始 `todos`）。
2. 每完成一个关键里程碑、切换子步骤或调整方案时：主动调用 `update_harness_todos` 刷新待办勾选与一句话进展摘要，避免长时间无同步。
3. 所有验证/测试通过并完成提交，或遇到阻塞需用户介入时：必须调用 `report_harness_result` 回写最终结论（完成时传 `status: "done"` 且 `markNodeDone: true`）。
4. 保持克制：只回写精炼 Todo 与一句摘要，不要把大段终端日志塞进节点。
''';

  static List<Map<String, dynamic>> promptDefinitions() {
    return <Map<String, dynamic>>[
      <String, dynamic>{
        'name': 'exmind_start_task',
        'description': '开始任务前定位 ExMind 导图节点、绑定当前 Agent 会话并写入初始执行 TodoList。',
        'arguments': <Map<String, dynamic>>[
          <String, dynamic>{
            'name': 'taskGoal',
            'description': '本次要推进的目标或节点关键词',
            'required': false,
          },
        ],
      },
      <String, dynamic>{
        'name': 'exmind_sync_progress',
        'description': '推进阶段里程碑后刷新 ExMind 节点 TodoList 与简明进展摘要。',
        'arguments': <Map<String, dynamic>>[
          <String, dynamic>{
            'name': 'nodeId',
            'description': '已绑定的目标节点 ID（可选）',
            'required': false,
          },
        ],
      },
      <String, dynamic>{
        'name': 'exmind_finish_task',
        'description': '验证通过并完成提交后回写最终结论摘要，同步勾选 ExMind 节点为已完成。',
        'arguments': <Map<String, dynamic>>[
          <String, dynamic>{
            'name': 'nodeId',
            'description': '已绑定的目标节点 ID（可选）',
            'required': false,
          },
          <String, dynamic>{
            'name': 'summary',
            'description': '一句话完成结论与验证结果',
            'required': false,
          },
        ],
      },
    ];
  }

  static Map<String, dynamic>? getPromptPayload(
    String name,
    Map<String, dynamic> args,
  ) {
    final taskGoal = (args['taskGoal'] as String?)?.trim() ?? '';
    final nodeId = (args['nodeId'] as String?)?.trim() ?? '';
    final summary = (args['summary'] as String?)?.trim() ?? '';
    switch (name) {
      case 'exmind_start_task':
        final goalLine = taskGoal.isEmpty ? '当前用户指派的任务' : '任务「$taskGoal」';
        return <String, dynamic>{
          'description': '启动任务并在 ExMind 中绑定当前会话与 TodoList',
          'messages': <Map<String, dynamic>>[
            <String, dynamic>{
              'role': 'user',
              'content': <String, dynamic>{
                'type': 'text',
                'text':
                    '开始执行$goalLine前，请先调用 ExMind MCP 的 `list_projects` 找到对应节点（若尚无对应节点，用 `add_child_nodes` 补建），再调用 `bind_harness_session` 绑定本会话（填好可读的 `sessionTitle` 与初始 `todos`），让导图画布实时显示进度。',
              },
            },
          ],
        };
      case 'exmind_sync_progress':
        final target = nodeId.isEmpty ? '当前绑定节点' : '节点 `$nodeId`';
        return <String, dynamic>{
          'description': '向 ExMind 同步当前执行进度',
          'messages': <Map<String, dynamic>>[
            <String, dynamic>{
              'role': 'user',
              'content': <String, dynamic>{
                'type': 'text',
                'text':
                    '请调用 ExMind MCP 的 `update_harness_todos` 更新$target的 Todo 完成状态与一句话当前进展摘要；若全部步骤已完成，请紧接着调用 `report_harness_result`。',
              },
            },
          ],
        };
      case 'exmind_finish_task':
        final target = nodeId.isEmpty ? '当前绑定节点' : '节点 `$nodeId`';
        final summaryHint =
            summary.isEmpty ? '本次验证结果与提交记录摘要' : '「$summary」';
        return <String, dynamic>{
          'description': '任务收尾并回写结果至 ExMind 节点',
          'messages': <Map<String, dynamic>>[
            <String, dynamic>{
              'role': 'user',
              'content': <String, dynamic>{
                'type': 'text',
                'text':
                    '请调用 ExMind MCP 的 `report_harness_result` 为$target回写最终结论（$summaryHint），并设置 `status: "done"`、`markNodeDone: true`、`appendToNote: true`。',
              },
            },
          ],
        };
      default:
        return null;
    }
  }

  static List<Map<String, dynamic>> toolDefinitions() {
    return <Map<String, dynamic>>[
      <String, dynamic>{
        'name': 'list_projects',
        'description':
            '[开始任务时优先调用] 列出 ExMind 所有导图项目及当前活动项目的紧凑节点大纲（含节点 ID、标题、任务状态与 Harness 绑定状态），用于定位要同步进度的目标节点。',
        'inputSchema': <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{},
        },
      },
      <String, dynamic>{
        'name': 'get_node_context',
        'description':
            '[承接具体节点前调用] 读取指定节点的完整项目上下文（路径、标题、备注、附件、子节点与当前 Harness 状态）。省略 nodeId 时默认读取当前选中节点，可显式指定 projectId/sheetId。',
        'inputSchema': <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'projectId': <String, dynamic>{
              'type': 'string',
              'description': '目标项目 ID（可选，留空默认当前活动项目）',
            },
            'sheetId': <String, dynamic>{
              'type': 'string',
              'description': '目标画布 ID（可选，留空默认项目活动画布）',
            },
            'nodeId': <String, dynamic>{
              'type': 'string',
              'description': '目标节点 ID（可选，留空默认当前选中节点）',
            },
          },
        },
      },
      <String, dynamic>{
        'name': 'bind_harness_session',
        'description':
            '[开始执行任务时调用] 将当前外部 AI Harness 会话（如 Antigravity、Codex CLI、DeepSeek Harness）绑定到指定导图节点，展示状态胶囊、初始 TodoList 与反向跳转信息。',
        'inputSchema': <String, dynamic>{
          'type': 'object',
          'required': <String>['harnessName', 'sessionId'],
          'properties': <String, dynamic>{
            'projectId': <String, dynamic>{
              'type': 'string',
              'description': '目标项目 ID（可选，留空默认当前活动项目）',
            },
            'sheetId': <String, dynamic>{
              'type': 'string',
              'description': '目标画布 ID（可选，留空默认项目活动画布）',
            },
            'nodeId': <String, dynamic>{
              'type': 'string',
              'description': '目标节点 ID（可选，默认当前选中节点）',
            },
            'expectedRevision': <String, dynamic>{
              'type': 'integer',
              'description': '可选乐观锁版本号（传入且与服务端不一致时返回 VERSION_CONFLICT）',
            },
            'forceTakeover': <String, dynamic>{
              'type': 'boolean',
              'description': '当节点已被其他活跃会话占用时，为 true 才允许强制接管',
            },
            'harnessName': <String, dynamic>{
              'type': 'string',
              'description': '外部 AI 来源名称，如 Antigravity / Codex CLI / DeepSeek Harness',
            },
            'sessionId': <String, dynamic>{
              'type': 'string',
              'description': '会话唯一标识',
            },
            'sessionTitle': <String, dynamic>{
              'type': 'string',
              'description': '本地对话标题（强烈建议填写，例如当前 Antigravity/Codex 对话标题，用于胶囊直观识别）',
            },
            'status': <String, dynamic>{
              'type': 'string',
              'enum': <String>['running', 'waiting', 'done', 'error', 'idle'],
              'description': '当前执行状态，默认 running',
            },
            'summary': <String, dynamic>{
              'type': 'string',
              'description': '一句话当前进展摘要',
            },
            'workspacePath': <String, dynamic>{
              'type': 'string',
              'description': '工作区本地目录路径，用于反向跳转现场',
            },
            'resumeCommand': <String, dynamic>{
              'type': 'string',
              'description': '恢复对话的命令或协议链接（如 codex resume <id>）',
            },
            'todos': <String, dynamic>{
              'type': 'array',
              'description': '可选初始执行 TodoList',
              'items': <String, dynamic>{
                'type': 'object',
                'properties': <String, dynamic>{
                  'id': <String, dynamic>{'type': 'string'},
                  'title': <String, dynamic>{'type': 'string'},
                  'isDone': <String, dynamic>{'type': 'boolean'},
                  'status': <String, dynamic>{'type': 'string'},
                },
              },
            },
          },
        },
      },
      <String, dynamic>{
        'name': 'update_harness_todos',
        'description':
            '[每推进关键步骤或完成子项时主动调用] 刷新节点上展示的当前任务执行 TodoList（克制展示，仅覆盖待办进度与简短摘要，不写入冗长日志）。',
        'inputSchema': <String, dynamic>{
          'type': 'object',
          'required': <String>['todos'],
          'properties': <String, dynamic>{
            'projectId': <String, dynamic>{
              'type': 'string',
              'description': '目标项目 ID（可选，留空默认当前活动项目）',
            },
            'sheetId': <String, dynamic>{
              'type': 'string',
              'description': '目标画布 ID（可选，留空默认项目活动画布）',
            },
            'nodeId': <String, dynamic>{
              'type': 'string',
              'description': '目标节点 ID（可选，默认当前选中节点）',
            },
            'expectedRevision': <String, dynamic>{
              'type': 'integer',
              'description': '可选乐观锁版本号',
            },
            'harnessName': <String, dynamic>{'type': 'string'},
            'sessionId': <String, dynamic>{'type': 'string'},
            'sessionTitle': <String, dynamic>{
              'type': 'string',
              'description': '本地对话标题（可选）',
            },
            'status': <String, dynamic>{
              'type': 'string',
              'enum': <String>['running', 'waiting', 'done', 'error', 'idle'],
            },
            'summary': <String, dynamic>{'type': 'string'},
            'todos': <String, dynamic>{
              'type': 'array',
              'items': <String, dynamic>{
                'type': 'object',
                'required': <String>['title'],
                'properties': <String, dynamic>{
                  'id': <String, dynamic>{'type': 'string'},
                  'title': <String, dynamic>{'type': 'string'},
                  'isDone': <String, dynamic>{'type': 'boolean'},
                  'status': <String, dynamic>{
                    'type': 'string',
                    'enum': <String>['pending', 'in_progress', 'done', 'error'],
                  },
                },
              },
            },
          },
        },
      },
      <String, dynamic>{
        'name': 'report_harness_result',
        'description':
            '[任务完成、验证通过或受阻收尾时必调] 回写外部 AI 任务最终状态与摘要，可选同步勾选节点任务完成或将结论追加到节点备注。',
        'inputSchema': <String, dynamic>{
          'type': 'object',
          'required': <String>['status'],
          'properties': <String, dynamic>{
            'projectId': <String, dynamic>{
              'type': 'string',
              'description': '目标项目 ID（可选，留空默认当前活动项目）',
            },
            'sheetId': <String, dynamic>{
              'type': 'string',
              'description': '目标画布 ID（可选，留空默认项目活动画布）',
            },
            'nodeId': <String, dynamic>{
              'type': 'string',
              'description': '目标节点 ID（可选，默认当前选中节点）',
            },
            'expectedRevision': <String, dynamic>{
              'type': 'integer',
              'description': '可选乐观锁版本号',
            },
            'status': <String, dynamic>{
              'type': 'string',
              'enum': <String>['done', 'error', 'waiting', 'running', 'idle'],
            },
            'summary': <String, dynamic>{
              'type': 'string',
              'description': '简明结论或报错摘要',
            },
            'markNodeDone': <String, dynamic>{
              'type': 'boolean',
              'description': '为 true 时将导图节点同步标记为已完成任务',
            },
            'appendToNote': <String, dynamic>{
              'type': 'boolean',
              'description': '为 true 时将结论摘要追加进节点备注',
            },
          },
        },
      },
      <String, dynamic>{
        'name': 'add_child_nodes',
        'description':
            '[拆分新子任务或扩展阶段计划时调用] 在指定父节点下批量新增子节点或富内容节点（支持递归 children、全部 8 种 kind、payload、note、isTask、isDone、dueDate、isDeliverable、customProps 与可选 stageForReview 审阅暂存）。任一项无效则整批回滚。',
        'inputSchema': <String, dynamic>{
          'type': 'object',
          'required': <String>['nodes'],
          'properties': <String, dynamic>{
            'projectId': <String, dynamic>{
              'type': 'string',
              'description': '目标项目 ID（可选，留空默认当前活动项目）',
            },
            'sheetId': <String, dynamic>{
              'type': 'string',
              'description': '目标画布 ID（可选，留空默认项目活动画布）',
            },
            'parentNodeId': <String, dynamic>{
              'type': 'string',
              'description': '目标父节点 ID（可选，默认当前选中节点）',
            },
            'expectedRevision': <String, dynamic>{
              'type': 'integer',
              'description': '可选乐观锁版本号',
            },
            'stageForReview': <String, dynamic>{
              'type': 'boolean',
              'description': '可选：为 true 时在活动画布进入审阅暂存条；后台项目不暂存而是记录任务控制中心待审阅徽标',
            },
            'nodes': <String, dynamic>{
              'type': 'array',
              'description': '待新增的子节点列表',
              'items': <String, dynamic>{
                'type': 'object',
                'required': <String>['title'],
                'properties': <String, dynamic>{
                  'title': <String, dynamic>{'type': 'string'},
                  'kind': <String, dynamic>{
                    'type': 'string',
                    'enum': _nodeKinds,
                    'description': '节点类型，默认 topic',
                  },
                  'payload': <String, dynamic>{
                    'type': 'object',
                    'description': '富内容节点载荷（checklistItems/codeLanguage/codeContent/linkUrl/metricValue/calloutTone 等）',
                  },
                  'isContentCollapsed': <String, dynamic>{'type': 'boolean'},
                  'note': <String, dynamic>{'type': 'string'},
                  'isTask': <String, dynamic>{'type': 'boolean'},
                  'isDone': <String, dynamic>{'type': 'boolean'},
                  'dueDate': <String, dynamic>{
                    'type': 'string',
                    'description': 'ISO 日期 YYYY-MM-DD',
                  },
                  'isDeliverable': <String, dynamic>{'type': 'boolean'},
                  'customProps': <String, dynamic>{
                    'type': 'object',
                    'additionalProperties': <String, dynamic>{'type': 'string'},
                  },
                  'children': <String, dynamic>{'type': 'array'},
                },
              },
            },
          },
        },
      },
      <String, dynamic>{
        'name': 'update_nodes',
        'description': '在同一画布按顺序批量改名、移动子树、调整同级顺序、折叠或编辑富内容节点类型/载荷/备注/任务/截止日期/核心交付物/自定义属性。'
            '先读取 get_node_context 或 get_map_snapshot 的 projectRevision。任一项无效则整批不生效。',
        'inputSchema': {
          'type': 'object',
          'required': ['projectId', 'sheetId', 'expectedRevision', 'updates'],
          'properties': {
            'projectId': {'type': 'string', 'minLength': 1},
            'sheetId': {'type': 'string', 'minLength': 1},
            'expectedRevision': {
              'type': 'integer',
              'description': '目标项目的 projectRevision，非全局 revision',
            },
            'stageForReview': {
              'type': 'boolean',
              'description': '可选：为 true 时在活动画布进入审阅暂存条',
            },
            'updates': {
              'type': 'array',
              'minItems': 1,
              'items': {
                'type': 'object',
                'required': ['nodeId'],
                'minProperties': 2,
                'additionalProperties': false,
                'properties': {
                  'nodeId': {'type': 'string', 'minLength': 1},
                  'title': {'type': 'string', 'minLength': 1},
                  'parentId': {
                    'type': 'string',
                    'description': '新父节点。换父级且未指定 index 时追加到末尾。',
                  },
                  'index': {
                    'type': 'integer',
                    'minimum': 0,
                    'description': '移出原位置后的从零开始的插入位置，省略 parentId 时在同级排序。',
                  },
                  'isCollapsed': {'type': 'boolean'},
                  'kind': {
                    'type': 'string',
                    'enum': _nodeKinds,
                  },
                  'payload': {
                    'type': ['object', 'null'],
                  },
                  'isContentCollapsed': {'type': 'boolean'},
                  'note': {'type': 'string'},
                  'isTask': {'type': 'boolean'},
                  'isDone': {'type': 'boolean'},
                  'dueDate': {
                    'type': ['string', 'null'],
                    'description': 'ISO 日期 YYYY-MM-DD，传 null 或空字符串可清除',
                  },
                  'isDeliverable': {'type': 'boolean'},
                  'customProps': {
                    'type': 'object',
                    'additionalProperties': {'type': 'string'},
                  },
                },
              },
            },
          },
        },
      },
      <String, dynamic>{
        'name': 'get_map_snapshot',
        'description':
            '读取指定项目与画布的完整节点树、富内容载荷、任务进度及标注（联系线、外框、概要）快照，不切换当前活动视图。',
        'inputSchema': <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'projectId': <String, dynamic>{
              'type': 'string',
              'description': '目标项目 ID（可选，留空默认当前活动项目）',
            },
            'sheetId': <String, dynamic>{
              'type': 'string',
              'description': '目标画布 ID（可选，留空默认项目活动画布）',
            },
          },
        },
      },
      <String, dynamic>{
        'name': 'search_nodes',
        'description':
            '跨所有活跃项目与画布检索节点，支持按标题/备注关键字、kind、isTask、isDone、isDeliverable、customProps 和 harnessStatus 过滤，不切换当前活动视图。',
        'inputSchema': <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'query': <String, dynamic>{
              'type': 'string',
              'description': '匹配节点标题、备注或自定义属性值的关键字（不区分大小写）',
            },
            'projectId': <String, dynamic>{
              'type': 'string',
              'description': '可选：限定项目 ID',
            },
            'sheetId': <String, dynamic>{
              'type': 'string',
              'description': '可选：限定画布 ID',
            },
            'kind': <String, dynamic>{
              'type': 'string',
              'enum': _nodeKinds,
              'description': '可选：按节点类型过滤',
            },
            'isTask': <String, dynamic>{'type': 'boolean'},
            'isDone': <String, dynamic>{'type': 'boolean'},
            'isDeliverable': <String, dynamic>{'type': 'boolean'},
            'customProps': <String, dynamic>{
              'type': 'object',
              'additionalProperties': <String, dynamic>{'type': 'string'},
              'description': '可选：匹配指定自定义属性键值对',
            },
            'harnessStatus': <String, dynamic>{
              'type': 'string',
              'enum': <String>[
                'running',
                'waiting',
                'done',
                'error',
                'idle',
                'bound',
                'unbound',
              ],
              'description': '可选：按外部会话绑定状态过滤',
            },
            'limit': <String, dynamic>{
              'type': 'integer',
              'minimum': 1,
              'maximum': 200,
              'description': '最大返回条数，默认 50',
            },
          },
        },
      },
      <String, dynamic>{
        'name': 'list_sheets',
        'description': '列出指定项目下的全部画布及其节点与标注计数。',
        'inputSchema': <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'projectId': <String, dynamic>{
              'type': 'string',
              'description': '目标项目 ID（可选，留空默认当前活动项目）',
            },
          },
        },
      },
      <String, dynamic>{
        'name': 'create_sheet',
        'description': '在指定项目下创建新画布（支持 expectedRevision 乐观锁），后台项目不切换当前活动视图。',
        'inputSchema': <String, dynamic>{
          'type': 'object',
          'required': <String>['title'],
          'properties': <String, dynamic>{
            'projectId': <String, dynamic>{'type': 'string'},
            'title': <String, dynamic>{'type': 'string', 'minLength': 1},
            'expectedRevision': <String, dynamic>{'type': 'integer'},
            'switchToSheet': <String, dynamic>{
              'type': 'boolean',
              'description': '仅对当前活动项目生效，为 true 时切换至新建画布（默认 false）',
            },
          },
        },
      },
      <String, dynamic>{
        'name': 'rename_sheet',
        'description': '重命名指定项目下的画布（支持 expectedRevision 乐观锁）。',
        'inputSchema': <String, dynamic>{
          'type': 'object',
          'required': <String>['sheetId', 'title'],
          'properties': <String, dynamic>{
            'projectId': <String, dynamic>{'type': 'string'},
            'sheetId': <String, dynamic>{'type': 'string', 'minLength': 1},
            'title': <String, dynamic>{'type': 'string', 'minLength': 1},
            'expectedRevision': <String, dynamic>{'type': 'integer'},
          },
        },
      },
      <String, dynamic>{
        'name': 'delete_sheet',
        'description': '删除指定项目下的画布（项目至少保留 1 张画布，支持 expectedRevision 乐观锁）。',
        'inputSchema': <String, dynamic>{
          'type': 'object',
          'required': <String>['sheetId'],
          'properties': <String, dynamic>{
            'projectId': <String, dynamic>{'type': 'string'},
            'sheetId': <String, dynamic>{'type': 'string', 'minLength': 1},
            'expectedRevision': <String, dynamic>{'type': 'integer'},
          },
        },
      },
      <String, dynamic>{
        'name': 'upsert_relationship',
        'description': '在画布内创建或更新跨分支联系线（MindRelationship）。传入 relationshipId 时更新，否则新建。',
        'inputSchema': <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'projectId': <String, dynamic>{'type': 'string'},
            'sheetId': <String, dynamic>{'type': 'string'},
            'expectedRevision': <String, dynamic>{'type': 'integer'},
            'stageForReview': <String, dynamic>{'type': 'boolean'},
            'relationshipId': <String, dynamic>{'type': 'string'},
            'sourceNodeId': <String, dynamic>{'type': 'string'},
            'targetNodeId': <String, dynamic>{'type': 'string'},
            'label': <String, dynamic>{'type': 'string'},
            'colorHex': <String, dynamic>{'type': ['string', 'null']},
            'dashed': <String, dynamic>{'type': 'boolean'},
          },
        },
      },
      <String, dynamic>{
        'name': 'delete_relationship',
        'description': '删除画布内指定 ID 的跨分支联系线。',
        'inputSchema': <String, dynamic>{
          'type': 'object',
          'required': <String>['relationshipId'],
          'properties': <String, dynamic>{
            'projectId': <String, dynamic>{'type': 'string'},
            'sheetId': <String, dynamic>{'type': 'string'},
            'expectedRevision': <String, dynamic>{'type': 'integer'},
            'stageForReview': <String, dynamic>{'type': 'boolean'},
            'relationshipId': <String, dynamic>{'type': 'string', 'minLength': 1},
          },
        },
      },
      <String, dynamic>{
        'name': 'upsert_boundary',
        'description': '在画布内创建或更新节点外框分组（MindBoundary）。传入 boundaryId 时更新，否则新建。',
        'inputSchema': <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'projectId': <String, dynamic>{'type': 'string'},
            'sheetId': <String, dynamic>{'type': 'string'},
            'expectedRevision': <String, dynamic>{'type': 'integer'},
            'stageForReview': <String, dynamic>{'type': 'boolean'},
            'boundaryId': <String, dynamic>{'type': 'string'},
            'nodeIds': <String, dynamic>{
              'type': 'array',
              'items': <String, dynamic>{'type': 'string'},
            },
            'title': <String, dynamic>{'type': 'string'},
            'colorHex': <String, dynamic>{'type': ['string', 'null']},
          },
        },
      },
      <String, dynamic>{
        'name': 'delete_boundary',
        'description': '删除画布内指定 ID 的节点外框。',
        'inputSchema': <String, dynamic>{
          'type': 'object',
          'required': <String>['boundaryId'],
          'properties': <String, dynamic>{
            'projectId': <String, dynamic>{'type': 'string'},
            'sheetId': <String, dynamic>{'type': 'string'},
            'expectedRevision': <String, dynamic>{'type': 'integer'},
            'stageForReview': <String, dynamic>{'type': 'boolean'},
            'boundaryId': <String, dynamic>{'type': 'string', 'minLength': 1},
          },
        },
      },
      <String, dynamic>{
        'name': 'upsert_summary',
        'description': '在画布内创建或更新同级节点花括号概要（MindSummary）。传入 summaryId 时更新，否则新建。',
        'inputSchema': <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'projectId': <String, dynamic>{'type': 'string'},
            'sheetId': <String, dynamic>{'type': 'string'},
            'expectedRevision': <String, dynamic>{'type': 'integer'},
            'stageForReview': <String, dynamic>{'type': 'boolean'},
            'summaryId': <String, dynamic>{'type': 'string'},
            'childIds': <String, dynamic>{
              'type': 'array',
              'items': <String, dynamic>{'type': 'string'},
            },
            'title': <String, dynamic>{'type': 'string'},
            'colorHex': <String, dynamic>{'type': ['string', 'null']},
          },
        },
      },
      <String, dynamic>{
        'name': 'delete_summary',
        'description': '删除画布内指定 ID 的节点概要。',
        'inputSchema': <String, dynamic>{
          'type': 'object',
          'required': <String>['summaryId'],
          'properties': <String, dynamic>{
            'projectId': <String, dynamic>{'type': 'string'},
            'sheetId': <String, dynamic>{'type': 'string'},
            'expectedRevision': <String, dynamic>{'type': 'integer'},
            'stageForReview': <String, dynamic>{'type': 'boolean'},
            'summaryId': <String, dynamic>{'type': 'string', 'minLength': 1},
          },
        },
      },
      <String, dynamic>{
        'name': 'unbind_harness_session',
        'description': '[任务彻底结束或切换节点归属时调用] 解除指定节点上绑定的外部 AI Harness 会话胶囊。',
        'inputSchema': <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'projectId': <String, dynamic>{
              'type': 'string',
              'description': '目标项目 ID（可选，留空默认当前活动项目）',
            },
            'sheetId': <String, dynamic>{
              'type': 'string',
              'description': '目标画布 ID（可选，留空默认项目活动画布）',
            },
            'nodeId': <String, dynamic>{
              'type': 'string',
              'description': '目标节点 ID（可选，默认当前选中节点）',
            },
            'expectedRevision': <String, dynamic>{
              'type': 'integer',
              'description': '可选乐观锁版本号',
            },
          },
        },
      },
      <String, dynamic>{
        'name': 'find_binding_by_session',
        'description':
            '[恢复历史对话关联时调用] 跨所有导图项目与画布检索匹配 sessionId 或 workspacePath 的 Harness 绑定节点。',
        'inputSchema': <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'sessionId': <String, dynamic>{
              'type': 'string',
              'description': '要检索的会话唯一标识（可选）',
            },
            'workspacePath': <String, dynamic>{
              'type': 'string',
              'description': '要检索的工作区本地目录路径（可选）',
            },
            'activeOnly': <String, dynamic>{
              'type': 'boolean',
              'description': '仅返回状态为 running/waiting 的活跃绑定',
            },
          },
        },
      },
    ];
  }

  /// 处理单条 JSON-RPC 2.0 MCP 请求；若为 notification 返回 null（HTTP 侧响应 202）。
  static Future<Map<String, dynamic>?> handleJsonRpc(
    Map<String, dynamic> request,
    HarnessBridgeCallbacks callbacks,
  ) async {
    final id = request['id'];
    final method = request['method'] as String?;
    final params = request['params'] is Map<String, dynamic>
        ? request['params'] as Map<String, dynamic>
        : const <String, dynamic>{};

    if (method == null || method.isEmpty) {
      return _rpcError(id, -32600, 'Invalid Request: missing method');
    }

    // JSON-RPC Notification（无 id 或以 notifications/ 开头）不需要返回结果体
    if (method.startsWith('notifications/') && id == null) {
      return null;
    }

    switch (method) {
      case 'initialize':
        return _rpcResult(id, <String, dynamic>{
          'protocolVersion': protocolVersion,
          'capabilities': <String, dynamic>{
            'tools': <String, dynamic>{'listChanged': false},
            'prompts': <String, dynamic>{'listChanged': false},
            'resources': <String, dynamic>{'listChanged': false},
          },
          'serverInfo': <String, dynamic>{
            'name': serverName,
            'version': serverVersion,
          },
          'instructions': serverInstructions,
        });
      case 'ping':
        return _rpcResult(id, const <String, dynamic>{});
      case 'tools/list':
        return _rpcResult(id, <String, dynamic>{
          'tools': toolDefinitions()
              .where((t) => _isToolEnabled(t['name'] as String, callbacks))
              .toList(),
        });
      case 'resources/list':
        final resources = await _listResources(callbacks);
        return _rpcResult(id, <String, dynamic>{
          'resources': resources,
        });
      case 'resources/templates/list':
        return _rpcResult(id, <String, dynamic>{
          'resourceTemplates': resourceTemplateDefinitions(),
        });
      case 'resources/read':
        final uri = (params['uri'] as String?)?.trim();
        if (uri == null || uri.isEmpty) {
          return _rpcError(id, -32602, 'Missing resource uri');
        }
        return await _handleResourceRead(id, uri, callbacks);
      case 'prompts/list':
        return _rpcResult(id, <String, dynamic>{
          'prompts': promptDefinitions(),
        });
      case 'prompts/get':
        final promptName = params['name'] as String?;
        final promptArgs = params['arguments'] is Map<String, dynamic>
            ? params['arguments'] as Map<String, dynamic>
            : const <String, dynamic>{};
        if (promptName == null || promptName.isEmpty) {
          return _rpcError(id, -32602, 'Missing prompt name');
        }
        final promptPayload = getPromptPayload(promptName, promptArgs);
        if (promptPayload == null) {
          return _rpcError(id, -32602, 'Unknown prompt: $promptName');
        }
        return _rpcResult(id, promptPayload);
      case 'tools/call':
        final toolName = params['name'] as String?;
        final arguments = params['arguments'] is Map<String, dynamic>
            ? params['arguments'] as Map<String, dynamic>
            : const <String, dynamic>{};
        if (toolName == null || toolName.isEmpty) {
          return _rpcError(id, -32602, 'Missing tool name');
        }
        return await _handleToolCall(id, toolName, arguments, callbacks);
      default:
        return _rpcError(id, -32601, 'Method not found: $method');
    }
  }

  static bool _isToolEnabled(String name, HarnessBridgeCallbacks callbacks) {
    return switch (name) {
      'update_nodes' => callbacks.updateNodes != null,
      'get_map_snapshot' => callbacks.getMapSnapshot != null,
      'search_nodes' => callbacks.searchNodes != null,
      'list_sheets' => callbacks.listSheets != null,
      'create_sheet' => callbacks.createSheet != null,
      'rename_sheet' => callbacks.renameSheet != null,
      'delete_sheet' => callbacks.deleteSheet != null,
      'upsert_relationship' => callbacks.upsertRelationship != null,
      'delete_relationship' => callbacks.deleteRelationship != null,
      'upsert_boundary' => callbacks.upsertBoundary != null,
      'delete_boundary' => callbacks.deleteBoundary != null,
      'upsert_summary' => callbacks.upsertSummary != null,
      'delete_summary' => callbacks.deleteSummary != null,
      _ => true,
    };
  }

  static Future<List<Map<String, dynamic>>> _listResources(
    HarnessBridgeCallbacks callbacks,
  ) async {
    if (callbacks.listResources != null) {
      return await callbacks.listResources!();
    }
    final listPayload = await callbacks.listProjects();
    final resources = <Map<String, dynamic>>[
      <String, dynamic>{
        'uri': 'exmind://projects',
        'name': 'ExMind Projects',
        'description': '所有活跃导图项目及当前活动项目大纲（JSON）',
        'mimeType': 'application/json',
      },
    ];
    final activeProjectId = listPayload['activeProjectId'] as String?;
    final activeProjectName = listPayload['activeProjectName'] as String? ?? '';
    final activeSheets = listPayload['activeSheets'];
    if (activeProjectId != null &&
        activeProjectId.isNotEmpty &&
        activeSheets is List) {
      for (final rawSheet in activeSheets) {
        if (rawSheet is! Map<String, dynamic>) continue;
        final sheetId = rawSheet['id'] as String?;
        final sheetTitle = rawSheet['title'] as String? ?? sheetId ?? '';
        if (sheetId == null || sheetId.isEmpty) continue;
        resources.add(<String, dynamic>{
          'uri': 'exmind://projects/$activeProjectId/sheets/$sheetId',
          'name': activeProjectName.isEmpty
              ? sheetTitle
              : '$activeProjectName / $sheetTitle',
          'description': '画布完整快照（JSON）',
          'mimeType': 'application/json',
        });
      }
    }
    return resources;
  }

  static Future<Map<String, dynamic>> _handleResourceRead(
    Object? id,
    String rawUri,
    HarnessBridgeCallbacks callbacks,
  ) async {
    final uri = Uri.tryParse(rawUri);
    if (uri == null || uri.scheme != 'exmind' || uri.host != 'projects') {
      return _rpcError(id, -32602, 'Unsupported resource URI: $rawUri');
    }
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    Map<String, dynamic> payload;
    if (segments.isEmpty) {
      payload = await callbacks.listProjects();
    } else if (segments.length == 3 && segments[1] == 'sheets') {
      final projectId = Uri.decodeComponent(segments[0]);
      final sheetId = Uri.decodeComponent(segments[2]);
      if (callbacks.getMapSnapshot == null) {
        return _rpcError(id, -32601, 'Sheet snapshot resource is unavailable');
      }
      payload = await callbacks.getMapSnapshot!(projectId, sheetId);
    } else if (segments.length == 5 &&
        segments[1] == 'sheets' &&
        segments[3] == 'nodes') {
      final projectId = Uri.decodeComponent(segments[0]);
      final sheetId = Uri.decodeComponent(segments[2]);
      final nodeId = Uri.decodeComponent(segments[4]);
      payload = callbacks.getNodeContextWithArgs != null
          ? await callbacks.getNodeContextWithArgs!(<String, dynamic>{
              'projectId': projectId,
              'sheetId': sheetId,
              'nodeId': nodeId,
            })
          : await callbacks.getNodeContext(nodeId);
    } else {
      return _rpcError(id, -32602, 'Unsupported resource URI: $rawUri');
    }

    if (payload['ok'] == false) {
      return _rpcError(
        id,
        -32602,
        (payload['error'] ?? 'Resource not found: $rawUri').toString(),
      );
    }
    return _rpcResult(id, <String, dynamic>{
      'contents': <Map<String, dynamic>>[
        <String, dynamic>{
          'uri': rawUri,
          'mimeType': 'application/json',
          'text': const JsonEncoder.withIndent('  ').convert(payload),
        },
      ],
    });
  }

  static String? _buildNextStepHint(
    String toolName,
    Map<String, dynamic> payload,
  ) {
    if (payload['ok'] == false) return null;
    switch (toolName) {
      case 'list_projects':
        return '选定目标节点后，请调用 bind_harness_session 绑定当前会话与初始 todos（若无对应节点可先用 add_child_nodes 补建）。';
      case 'get_node_context':
        final hasHarness = payload['harness'] != null;
        return hasHarness
            ? '推进关键步骤后，请主动调用 update_harness_todos 同步进展；任务收尾时请调用 report_harness_result。'
            : '该节点尚未绑定会话，开始执行前请调用 bind_harness_session 挂载进度胶囊。';
      case 'bind_harness_session':
        return '会话已挂载。每完成一个关键步骤或状态变化时，请主动调用 update_harness_todos 刷新 Todo 进度。';
      case 'update_harness_todos':
        final harness = payload['harness'];
        if (harness is Map<String, dynamic>) {
          final rawTodos = harness['todos'];
          if (rawTodos is List && rawTodos.isNotEmpty) {
            final allDone = rawTodos.every(
              (item) =>
                  item is Map<String, dynamic> &&
                  (item['isDone'] == true || item['status'] == 'done'),
            );
            if (allDone) {
              return '所有 Todo 已完成，请调用 report_harness_result(status: "done", markNodeDone: true) 回写最终结论并勾选节点。';
            }
          }
        }
        return '进度已同步至画布。继续推进下一项，完成后请调用 report_harness_result 收尾。';
      case 'add_child_nodes':
        return '新节点已写入导图，可直接对目标节点调用 bind_harness_session 启动进度跟踪。';
      case 'report_harness_result':
        return '最终结果已回写至导图节点。开始下一任务前可调用 list_projects 定位下一目标。';
      case 'unbind_harness_session':
        return '已解除会话绑定。';
      case 'find_binding_by_session':
        final bindings = payload['bindings'];
        if (bindings is List && bindings.isNotEmpty) {
          return '已找到 ${bindings.length} 条绑定记录，可直接带 projectId/sheetId/nodeId 调用 update_harness_todos 或 get_node_context。';
        }
        return '未找到匹配的历史绑定，开始新任务前请调用 list_projects 并通过 bind_harness_session 绑定目标节点。';
      default:
        return null;
    }
  }

  static Future<Map<String, dynamic>> _handleToolCall(
    Object? id,
    String toolName,
    Map<String, dynamic> args,
    HarnessBridgeCallbacks callbacks,
  ) async {
    try {
      final Map<String, dynamic> payload = switch (toolName) {
        'list_projects' => await callbacks.listProjects(),
        'get_node_context' => callbacks.getNodeContextWithArgs != null
            ? await callbacks.getNodeContextWithArgs!(args)
            : await callbacks.getNodeContext(args['nodeId'] as String?),
        'bind_harness_session' => await callbacks.bindSession(args),
        'unbind_harness_session' => await callbacks.unbindSession(args),
        'update_harness_todos' => await callbacks.updateTodos(args),
        'report_harness_result' => await callbacks.reportResult(args),
        'add_child_nodes' => await callbacks.addChildNodes(args),
        'update_nodes' => callbacks.updateNodes != null
            ? await callbacks.updateNodes!(args)
            : {'ok': false, 'code': 'UNSUPPORTED', 'error': '当前服务不支持节点编辑'},
        'get_map_snapshot' => callbacks.getMapSnapshot != null
            ? await callbacks.getMapSnapshot!(
                args['projectId'] as String?,
                args['sheetId'] as String?,
              )
            : <String, dynamic>{
                'ok': false,
                'code': 'UNSUPPORTED',
                'error': '当前服务端未启用 get_map_snapshot',
              },
        'search_nodes' => callbacks.searchNodes != null
            ? await callbacks.searchNodes!(args)
            : <String, dynamic>{
                'ok': false,
                'code': 'UNSUPPORTED',
                'error': '当前服务端未启用 search_nodes',
              },
        'list_sheets' => callbacks.listSheets != null
            ? await callbacks.listSheets!(args)
            : <String, dynamic>{
                'ok': false,
                'code': 'UNSUPPORTED',
                'error': '当前服务端未启用 list_sheets',
              },
        'create_sheet' => callbacks.createSheet != null
            ? await callbacks.createSheet!(args)
            : <String, dynamic>{
                'ok': false,
                'code': 'UNSUPPORTED',
                'error': '当前服务端未启用 create_sheet',
              },
        'rename_sheet' => callbacks.renameSheet != null
            ? await callbacks.renameSheet!(args)
            : <String, dynamic>{
                'ok': false,
                'code': 'UNSUPPORTED',
                'error': '当前服务端未启用 rename_sheet',
              },
        'delete_sheet' => callbacks.deleteSheet != null
            ? await callbacks.deleteSheet!(args)
            : <String, dynamic>{
                'ok': false,
                'code': 'UNSUPPORTED',
                'error': '当前服务端未启用 delete_sheet',
              },
        'upsert_relationship' => callbacks.upsertRelationship != null
            ? await callbacks.upsertRelationship!(args)
            : <String, dynamic>{
                'ok': false,
                'code': 'UNSUPPORTED',
                'error': '当前服务端未启用 upsert_relationship',
              },
        'delete_relationship' => callbacks.deleteRelationship != null
            ? await callbacks.deleteRelationship!(args)
            : <String, dynamic>{
                'ok': false,
                'code': 'UNSUPPORTED',
                'error': '当前服务端未启用 delete_relationship',
              },
        'upsert_boundary' => callbacks.upsertBoundary != null
            ? await callbacks.upsertBoundary!(args)
            : <String, dynamic>{
                'ok': false,
                'code': 'UNSUPPORTED',
                'error': '当前服务端未启用 upsert_boundary',
              },
        'delete_boundary' => callbacks.deleteBoundary != null
            ? await callbacks.deleteBoundary!(args)
            : <String, dynamic>{
                'ok': false,
                'code': 'UNSUPPORTED',
                'error': '当前服务端未启用 delete_boundary',
              },
        'upsert_summary' => callbacks.upsertSummary != null
            ? await callbacks.upsertSummary!(args)
            : <String, dynamic>{
                'ok': false,
                'code': 'UNSUPPORTED',
                'error': '当前服务端未启用 upsert_summary',
              },
        'delete_summary' => callbacks.deleteSummary != null
            ? await callbacks.deleteSummary!(args)
            : <String, dynamic>{
                'ok': false,
                'code': 'UNSUPPORTED',
                'error': '当前服务端未启用 delete_summary',
              },
        'find_binding_by_session' => callbacks.findBindings != null
            ? await callbacks.findBindings!(args)
            : <String, dynamic>{
                'ok': false,
                'code': 'UNSUPPORTED',
                'error': '当前服务端未启用 find_binding_by_session',
              },
        _ => throw ArgumentError('Unknown tool: $toolName'),
      };
      final isError = payload['ok'] == false;
      final hint = _buildNextStepHint(toolName, payload);
      final responsePayload = hint == null
          ? payload
          : <String, dynamic>{
              ...payload,
              '_nextStepHint': hint,
            };
      return _rpcResult(id, <String, dynamic>{
        'content': <Map<String, dynamic>>[
          <String, dynamic>{
            'type': 'text',
            'text': const JsonEncoder.withIndent('  ').convert(responsePayload),
          },
        ],
        'isError': isError,
      });
    } catch (error) {
      return _rpcResult(id, <String, dynamic>{
        'content': <Map<String, dynamic>>[
          <String, dynamic>{
            'type': 'text',
            'text': jsonEncode(<String, dynamic>{
              'ok': false,
              'error': error.toString(),
            }),
          },
        ],
        'isError': true,
      });
    }
  }

  static Map<String, dynamic> _rpcResult(
    Object? id,
    Map<String, dynamic> result,
  ) {
    return <String, dynamic>{
      'jsonrpc': '2.0',
      'id': id,
      'result': result,
    };
  }

  static Map<String, dynamic> _rpcError(
    Object? id,
    int code,
    String message,
  ) {
    return <String, dynamic>{
      'jsonrpc': '2.0',
      'id': id,
      'error': <String, dynamic>{
        'code': code,
        'message': message,
      },
    };
  }

  /// 生成可直接复制到 Antigravity / 通用 MCP 客户端的 Streamable HTTP 配置片段。
  static String buildMcpClientConfigJson(String mcpUrl) {
    return const JsonEncoder.withIndent('  ').convert(<String, dynamic>{
      'mcpServers': <String, dynamic>{
        'exmind': <String, dynamic>{
          'type': 'streamable-http',
          'url': mcpUrl,
        },
      },
    });
  }

  /// 生成 Codex CLI（~/.codex/config.toml）一键复制配置片段。
  static String buildCodexTomlConfig(String mcpUrl) {
    return '''[mcp_servers.exmind]
url = "$mcpUrl"''';
  }

  /// 生成轻量 HTTP Hook 上报示例（PowerShell / curl 通用，适合 DeepSeek Harness 或脚本兜底）。
  static String buildHookCurlSnippet(String hookBaseUrl, {String? nodeId}) {
    final targetNode = (nodeId ?? '').trim().isEmpty ? '' : '"nodeId":"$nodeId",';
    return '''curl -X POST "$hookBaseUrl/todos" -H "Content-Type: application/json" -d '{$targetNode"harnessName":"DeepSeek Harness","sessionId":"ds-001","sessionTitle":"后端协议联调对话","status":"running","summary":"正在执行联调","todos":[{"id":"1","title":"检查协议字段","isDone":true,"status":"done"},{"id":"2","title":"运行集成验证","isDone":false,"status":"in_progress"}]}' ''';
  }

  /// 生成可直接写入 AGENTS.md / 客户端全局规则的 Agent 主动同步协作守则。
  static String buildAgentRulesSnippet(String mcpUrl) {
    return '''## ExMind 本地进度自举同步守则
本项目使用本地 ExMind（MCP 地址：`$mcpUrl`）管理研发路线图与任务进度。
请主动遵循以下闭环，确保用户在导图画布上实时看到进展：
1. **启动任务前**：调用 `list_projects` 定位对应节点（若无对应节点先调用 `add_child_nodes` 补建），随即调用 `bind_harness_session` 绑定当前会话（填好人类可读的 `sessionTitle` 与初始 `todos`）。
2. **推进里程碑时**：每完成一个关键子步骤，主动调用 `update_harness_todos` 刷新进度与一句话摘要。
3. **验证收尾时**：测试通过并提交后，必须调用 `report_harness_result`（`status: "done"`、`markNodeDone: true`、`appendToNote: true`）回写结论并勾选节点。''';
  }
}
