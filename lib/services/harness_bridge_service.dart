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

/// 供 MCP / Hook 服务端回调到 MindMapController 的极简业务适配器。
class HarnessBridgeCallbacks {
  const HarnessBridgeCallbacks({
    required this.listProjects,
    required this.getNodeContext,
    required this.bindSession,
    required this.unbindSession,
    required this.updateTodos,
    required this.reportResult,
    required this.addChildNodes,
  });

  final Map<String, dynamic> Function() listProjects;
  final Map<String, dynamic> Function(String? nodeId) getNodeContext;
  final Map<String, dynamic> Function(Map<String, dynamic> args) bindSession;
  final Map<String, dynamic> Function(Map<String, dynamic> args) unbindSession;
  final Map<String, dynamic> Function(Map<String, dynamic> args) updateTodos;
  final Map<String, dynamic> Function(Map<String, dynamic> args) reportResult;
  final Map<String, dynamic> Function(Map<String, dynamic> args) addChildNodes;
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

  static bool isValidCodexSessionId(String sessionId) {
    final trimmed = sessionId.trim();
    return trimmed.isNotEmpty && _codexSessionIdPattern.hasMatch(trimmed);
  }

  static String? resolveTerminalCommandForConfirm(HarnessBinding binding) {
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
}

HarnessBridgeService createHarnessBridgeService() =>
    impl.createPlatformHarnessBridgeService();

/// 极简 5 工具 MCP 协议定义 + JSON-RPC 2.0 请求路由器（纯 Dart，桌面与单测共用）。
class ExMindMcpProtocol {
  const ExMindMcpProtocol._();

  static const String protocolVersion = '2025-03-26';
  static const String serverName = 'exmind-local-mcp';
  static const String serverVersion = '1.0.0';

  static List<Map<String, dynamic>> toolDefinitions() {
    return <Map<String, dynamic>>[
      <String, dynamic>{
        'name': 'list_projects',
        'description':
            '列出 ExMind 所有导图项目及当前活动项目的紧凑节点大纲（含节点 ID、标题、任务状态与 Harness 绑定状态）。',
        'inputSchema': <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{},
        },
      },
      <String, dynamic>{
        'name': 'get_node_context',
        'description':
            '读取指定节点的完整项目上下文（路径、标题、备注、附件、子节点与当前 Harness 状态）。省略 nodeId 时默认读取当前选中节点。',
        'inputSchema': <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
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
            '将当前外部 AI Harness 会话（如 Antigravity、Codex CLI、DeepSeek Harness）绑定到指定导图节点，并展示状态与反向跳转信息。',
        'inputSchema': <String, dynamic>{
          'type': 'object',
          'required': <String>['harnessName', 'sessionId'],
          'properties': <String, dynamic>{
            'nodeId': <String, dynamic>{
              'type': 'string',
              'description': '目标节点 ID（可选，默认当前选中节点）',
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
            '刷新节点上展示的当前任务执行 TodoList（克制展示，仅覆盖待办进度与简短摘要，不写入冗长日志）。',
        'inputSchema': <String, dynamic>{
          'type': 'object',
          'required': <String>['todos'],
          'properties': <String, dynamic>{
            'nodeId': <String, dynamic>{
              'type': 'string',
              'description': '目标节点 ID（可选，默认当前选中节点）',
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
            '回写外部 AI 任务最终状态与摘要，可选同步勾选节点任务完成或将结论追加到节点备注。',
        'inputSchema': <String, dynamic>{
          'type': 'object',
          'required': <String>['status'],
          'properties': <String, dynamic>{
            'nodeId': <String, dynamic>{
              'type': 'string',
              'description': '目标节点 ID（可选，默认当前选中节点）',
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
            '在指定父节点下批量新增子节点或可执行任务（支持递归 children、isTask、isDone、note，并自动跳过同名重复子节点）。',
        'inputSchema': <String, dynamic>{
          'type': 'object',
          'required': <String>['nodes'],
          'properties': <String, dynamic>{
            'parentNodeId': <String, dynamic>{
              'type': 'string',
              'description': '目标父节点 ID（可选，默认当前选中节点）',
            },
            'nodes': <String, dynamic>{
              'type': 'array',
              'description': '待新增的子节点列表',
              'items': <String, dynamic>{
                'type': 'object',
                'required': <String>['title'],
                'properties': <String, dynamic>{
                  'title': <String, dynamic>{'type': 'string'},
                  'note': <String, dynamic>{'type': 'string'},
                  'isTask': <String, dynamic>{'type': 'boolean'},
                  'isDone': <String, dynamic>{'type': 'boolean'},
                  'children': <String, dynamic>{'type': 'array'},
                },
              },
            },
          },
        },
      },
      <String, dynamic>{
        'name': 'unbind_harness_session',
        'description': '解除指定节点上绑定的外部 AI Harness 会话胶囊。',
        'inputSchema': <String, dynamic>{
          'type': 'object',
          'properties': <String, dynamic>{
            'nodeId': <String, dynamic>{
              'type': 'string',
              'description': '目标节点 ID（可选，默认当前选中节点）',
            },
          },
        },
      },
    ];
  }

  /// 处理单条 JSON-RPC 2.0 MCP 请求；若为 notification 返回 null（HTTP 侧响应 202）。
  static Map<String, dynamic>? handleJsonRpc(
    Map<String, dynamic> request,
    HarnessBridgeCallbacks callbacks,
  ) {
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
          },
          'serverInfo': <String, dynamic>{
            'name': serverName,
            'version': serverVersion,
          },
        });
      case 'ping':
        return _rpcResult(id, const <String, dynamic>{});
      case 'tools/list':
        return _rpcResult(id, <String, dynamic>{
          'tools': toolDefinitions(),
        });
      case 'tools/call':
        final toolName = params['name'] as String?;
        final arguments = params['arguments'] is Map<String, dynamic>
            ? params['arguments'] as Map<String, dynamic>
            : const <String, dynamic>{};
        if (toolName == null || toolName.isEmpty) {
          return _rpcError(id, -32602, 'Missing tool name');
        }
        return _handleToolCall(id, toolName, arguments, callbacks);
      default:
        return _rpcError(id, -32601, 'Method not found: $method');
    }
  }

  static Map<String, dynamic> _handleToolCall(
    Object? id,
    String toolName,
    Map<String, dynamic> args,
    HarnessBridgeCallbacks callbacks,
  ) {
    try {
      final Map<String, dynamic> payload = switch (toolName) {
        'list_projects' => callbacks.listProjects(),
        'get_node_context' => callbacks.getNodeContext(
            args['nodeId'] as String?,
          ),
        'bind_harness_session' => callbacks.bindSession(args),
        'unbind_harness_session' => callbacks.unbindSession(args),
        'update_harness_todos' => callbacks.updateTodos(args),
        'report_harness_result' => callbacks.reportResult(args),
        'add_child_nodes' => callbacks.addChildNodes(args),
        _ => throw ArgumentError('Unknown tool: $toolName'),
      };
      final isError = payload['ok'] == false;
      return _rpcResult(id, <String, dynamic>{
        'content': <Map<String, dynamic>>[
          <String, dynamic>{
            'type': 'text',
            'text': const JsonEncoder.withIndent('  ').convert(payload),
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
}
