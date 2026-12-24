part of 'mind_map_controller.dart';

/// 本地 MCP / Hook 服务控制与外部 AI Harness 实时联动。
extension MindMapControllerHarness on MindMapController {
  HarnessBridgeCallbacks _buildBridgeCallbacks() {
    return HarnessBridgeCallbacks(
      listProjects: listProjectsPayload,
      getNodeContext: getNodeContextPayload,
      bindSession: _handleBridgeBindSession,
      unbindSession: _handleBridgeUnbindSession,
      updateTodos: _handleBridgeUpdateTodos,
      reportResult: _handleBridgeReportResult,
      addChildNodes: _handleBridgeAddChildNodes,
    );
  }

  /// 启动（或按新端口重启）桌面端本地 MCP + Hook 服务。
  Future<void> startLocalMcpServer({int? port}) async {
    if (port != null) {
      _mcpPort = port == 0 ? 0 : port.clamp(1024, 65535);
      _scheduleAppearanceSave();
    }
    if (!_harnessBridge.supportsLocalServer) {
      _safeNotify();
      return;
    }
    await _harnessBridge.start(
      port: _mcpPort,
      callbacks: _buildBridgeCallbacks(),
    );
    _safeNotify();
  }

  /// 停止本地 MCP + Hook 服务。
  Future<void> stopLocalMcpServer() async {
    await _harnessBridge.stop();
    _safeNotify();
  }

  /// 开关本地 MCP 服务并持久化偏好。
  Future<void> setMcpServerEnabled(bool enabled) async {
    if (_mcpEnabled == enabled) return;
    _mcpEnabled = enabled;
    _scheduleAppearanceSave();
    if (enabled) {
      await startLocalMcpServer();
    } else {
      await stopLocalMcpServer();
    }
  }

  /// 更新本地 MCP 服务端口并立即重启监听（当服务开启时）。
  Future<void> setMcpPort(int port) async {
    final safe = port.clamp(1024, 65535);
    if (_mcpPort == safe && _harnessBridge.state == HarnessServerState.running) {
      return;
    }
    _mcpPort = safe;
    _scheduleAppearanceSave();
    if (_mcpEnabled && _harnessBridge.supportsLocalServer) {
      await startLocalMcpServer(port: safe);
    } else {
      _safeNotify();
    }
  }

  /// 供 MCP `list_projects` 与 `/api/projects` 返回紧凑项目与节点大纲。
  Map<String, dynamic> listProjectsPayload() {
    final active = _activeProject;
    final outline = <Map<String, dynamic>>[];
    if (active != null) {
      void walk(String nodeId, int depth, Set<String> visited) {
        if (!visited.add(nodeId)) return;
        final node = active.nodes[nodeId];
        if (node == null) return;
        outline.add(<String, dynamic>{
          'id': node.id,
          'parentId': node.parentId,
          'depth': depth,
          'title': extractPlainFirstLine(node.title),
          if (node.kind != NodeKind.topic) 'kind': node.kind.name,
          if (node.isContentCollapsed) 'isContentCollapsed': true,
          'isTask': node.isTask,
          'isDone': node.isDone,
          if (node.harness != null)
            'harness': <String, dynamic>{
              'harnessName': node.harness!.harnessName,
              'sessionId': node.harness!.sessionId,
              if (node.harness!.sessionTitle != null)
                'sessionTitle': node.harness!.sessionTitle,
              'status': node.harness!.status,
              'doneTodos': node.harness!.doneTodoCount,
              'totalTodos': node.harness!.totalTodoCount,
            },
        });
        for (final cid in node.childrenIds) {
          walk(cid, depth + 1, visited);
        }
      }

      walk(active.rootNodeId, 0, <String>{});
    }

    return <String, dynamic>{
      'ok': true,
      'activeProjectId': active?.id,
      'activeProjectName': active?.name,
      'selectedNodeId': selectedNodeId,
      'projects': _index.projects.map((p) => p.toJson()).toList(),
      'activeOutline': outline,
    };
  }

  /// 供 MCP `get_node_context` 与 `/api/node/context` 读取节点上下文。
  Map<String, dynamic> getNodeContextPayload(String? nodeId) {
    final project = _activeProject;
    if (project == null) {
      return <String, dynamic>{'ok': false, 'error': '当前没有打开的导图项目'};
    }
    final targetId = (nodeId ?? '').trim().isEmpty
        ? (selectedNodeId ?? project.rootNodeId)
        : nodeId!.trim();
    final node = project.nodes[targetId];
    if (node == null) {
      return <String, dynamic>{
        'ok': false,
        'error': '未找到节点：$targetId',
      };
    }

    final children = node.childrenIds
        .map((id) => project.nodes[id])
        .whereType<MindNode>()
        .map(
          (c) => <String, dynamic>{
            'id': c.id,
            'title': extractPlainFirstLine(c.title),
            'isTask': c.isTask,
            'isDone': c.isDone,
          },
        )
        .toList();

    return <String, dynamic>{
      'ok': true,
      'projectId': project.id,
      'projectName': project.name,
      'nodeId': node.id,
      'title': node.title,
      'isTask': node.isTask,
      'isDone': node.isDone,
      'dueDate': node.dueDate,
      'note': node.note,
      'attachments': node.attachments.map((a) => a.toJson()).toList(),
      'children': children,
      'harness': node.harness?.toJson(),
      'contextSummary': buildNodeContextSummary(node.id),
    };
  }

  String? _resolveHarnessTargetNodeId(String? requestedNodeId) {
    final project = _activeProject;
    if (project == null) return null;
    final trimmed = (requestedNodeId ?? '').trim();
    if (trimmed.isNotEmpty) {
      return project.nodes.containsKey(trimmed) ? trimmed : null;
    }
    if (selectedNodeId != null && project.nodes.containsKey(selectedNodeId)) {
      return selectedNodeId;
    }
    return project.rootNodeId;
  }

  List<HarnessTodoItem> _parseTodoItems(Object? raw) {
    if (raw is! List) return const <HarnessTodoItem>[];
    final items = <HarnessTodoItem>[];
    var idx = 1;
    for (final entry in raw) {
      if (entry is Map<String, dynamic>) {
        final title = (entry['title'] ?? entry['text'] ?? '').toString().trim();
        if (title.isEmpty) continue;
        final status = entry['status']?.toString().trim();
        final isDone = entry['isDone'] == true || status == 'done';
        final id = (entry['id'] ?? 'todo_$idx').toString();
        items.add(
          HarnessTodoItem(
            id: id,
            title: title,
            isDone: isDone,
            status: status ?? (isDone ? 'done' : 'pending'),
          ),
        );
        idx++;
      } else if (entry is String && entry.trim().isNotEmpty) {
        items.add(
          HarnessTodoItem(
            id: 'todo_$idx',
            title: entry.trim(),
            isDone: false,
            status: 'pending',
          ),
        );
        idx++;
      }
    }
    return items;
  }

  /// 静默更新节点 Harness 状态（走自动防抖存盘，不刷爆用户的 Undo 历史栈）。
  void _applyLiveHarnessMutation(String nodeId, MindNode updatedNode) {
    final project = _activeProject;
    if (project == null) return;
    final now = DateTime.now().toUtc();
    final updatedNodes = Map<String, MindNode>.from(project.nodes)
      ..[nodeId] = updatedNode;
    final nextProject = project.copyWith(nodes: updatedNodes, updatedAt: now);
    _activeProject = nextProject;
    _updateIndexSummaryFor(nextProject);
    _scheduleSave();
    _safeNotify();
  }

  /// 绑定或更新某个节点的外部 AI Harness 会话。
  bool bindHarnessSession({
    String? nodeId,
    required String harnessName,
    required String sessionId,
    String? sessionTitle,
    String status = 'running',
    String? summary,
    String? workspacePath,
    String? resumeCommand,
    List<HarnessTodoItem>? todos,
    bool recordUndo = false,
  }) {
    final project = _activeProject;
    final targetId = _resolveHarnessTargetNodeId(nodeId);
    if (project == null || targetId == null) return false;
    final node = project.nodes[targetId];
    if (node == null) return false;

    final now = DateTime.now().toUtc();
    final prev = node.harness;
    final cleanTitle = sessionTitle?.trim();
    final binding = HarnessBinding(
      harnessName: harnessName.trim().isEmpty
          ? (prev?.harnessName ?? 'External Harness')
          : harnessName.trim(),
      sessionId: sessionId.trim().isEmpty
          ? (prev?.sessionId ??
              'session_${MindMapController._uuid.v4().substring(0, 6)}')
          : sessionId.trim(),
      sessionTitle: (cleanTitle == null || cleanTitle.isEmpty)
          ? prev?.sessionTitle
          : cleanTitle,
      status: status.trim().isEmpty ? 'running' : status.trim(),
      summary: summary ?? prev?.summary,
      workspacePath: workspacePath ?? prev?.workspacePath,
      resumeCommand: resumeCommand ?? prev?.resumeCommand,
      todos: todos ?? prev?.todos ?? const <HarnessTodoItem>[],
      updatedAt: now,
    );
    final updatedNode = node.copyWith(harness: binding, updatedAt: now);
    if (recordUndo) {
      final updatedNodes = Map<String, MindNode>.from(project.nodes)
        ..[targetId] = updatedNode;
      _commitMutation(project.copyWith(nodes: updatedNodes, updatedAt: now));
    } else {
      _applyLiveHarnessMutation(targetId, updatedNode);
    }
    return true;
  }

  /// 刷新节点上正在执行的外部 AI 任务 TodoList。
  bool updateHarnessTodos({
    String? nodeId,
    required List<HarnessTodoItem> todos,
    String? status,
    String? summary,
    String? harnessName,
    String? sessionId,
    String? sessionTitle,
  }) {
    final project = _activeProject;
    final targetId = _resolveHarnessTargetNodeId(nodeId);
    if (project == null || targetId == null) return false;
    final node = project.nodes[targetId];
    if (node == null) return false;

    final now = DateTime.now().toUtc();
    final prev = node.harness;
    final cleanTitle = sessionTitle?.trim();
    final nextBinding = (prev ??
            HarnessBinding(
              harnessName: (harnessName ?? '').trim().isEmpty
                  ? 'External Harness'
                  : harnessName!.trim(),
              sessionId: (sessionId ?? '').trim().isEmpty
                  ? 'sess_${MindMapController._uuid.v4().substring(0, 6)}'
                  : sessionId!.trim(),
              sessionTitle: (cleanTitle == null || cleanTitle.isEmpty)
                  ? null
                  : cleanTitle,
              status: 'running',
              updatedAt: now,
            ))
        .copyWith(
      harnessName:
          (harnessName ?? '').trim().isEmpty ? null : harnessName!.trim(),
      sessionId: (sessionId ?? '').trim().isEmpty ? null : sessionId!.trim(),
      sessionTitle: (cleanTitle == null || cleanTitle.isEmpty)
          ? prev?.sessionTitle
          : cleanTitle,
      status: (status ?? '').trim().isEmpty ? null : status!.trim(),
      summary: summary ?? prev?.summary,
      todos: todos,
      updatedAt: now,
    );

    _applyLiveHarnessMutation(
      targetId,
      node.copyWith(harness: nextBinding, updatedAt: now),
    );
    return true;
  }

  /// 回写外部 AI 任务执行结果，可选同步勾选任务完成或将摘要追加到备注。
  bool reportHarnessResult({
    String? nodeId,
    required String status,
    String? summary,
    bool markNodeDone = false,
    bool appendToNote = false,
  }) {
    final project = _activeProject;
    final targetId = _resolveHarnessTargetNodeId(nodeId);
    if (project == null || targetId == null) return false;
    final node = project.nodes[targetId];
    if (node == null) return false;

    final now = DateTime.now().toUtc();
    final prev = node.harness;
    final cleanSummary = summary?.trim();
    final nextBinding = (prev ??
            HarnessBinding(
              harnessName: 'External Harness',
              sessionId:
                  'sess_${MindMapController._uuid.v4().substring(0, 6)}',
              updatedAt: now,
            ))
        .copyWith(
      status: status.trim().isEmpty ? 'done' : status.trim(),
      summary: cleanSummary ?? prev?.summary,
      updatedAt: now,
    );

    var nextNote = node.note;
    if (appendToNote && cleanSummary != null && cleanSummary.isNotEmpty) {
      final stamp =
          '${now.toLocal().month.toString().padLeft(2, '0')}-${now.toLocal().day.toString().padLeft(2, '0')} '
          '${now.toLocal().hour.toString().padLeft(2, '0')}:${now.toLocal().minute.toString().padLeft(2, '0')}';
      final prefix =
          nextNote.trim().isEmpty ? '' : '${nextNote.trimRight()}\n\n';
      nextNote = '$prefix- [${nextBinding.harnessName} · $stamp] $cleanSummary';
    }

    _applyLiveHarnessMutation(
      targetId,
      node.copyWith(
        harness: nextBinding,
        isTask: markNodeDone ? true : node.isTask,
        isDone: markNodeDone ? true : node.isDone,
        note: nextNote,
        updatedAt: now,
      ),
    );
    return true;
  }

  /// 解除节点的外部 AI Harness 绑定（支持 Ctrl+Z 撤销）。
  void unbindHarness(String nodeId) {
    final project = _activeProject;
    final node = project?.nodes[nodeId];
    if (project == null || node == null || node.harness == null) return;
    final now = DateTime.now().toUtc();
    final updatedNodes = Map<String, MindNode>.from(project.nodes)
      ..[nodeId] = node.copyWith(harness: null, updatedAt: now);
    _commitMutation(project.copyWith(nodes: updatedNodes, updatedAt: now));
  }

  /// 桌面端点击会话标识后反向跳转回原工作目录或恢复命令行对话。
  Future<HarnessJumpResult> jumpBackToNodeHarness(String nodeId) async {
    final node = _activeProject?.nodes[nodeId];
    final binding = node?.harness;
    if (binding == null) {
      return const HarnessJumpResult(
        success: false,
        message: '该节点尚未绑定外部 AI 会话',
      );
    }
    return _harnessBridge.jumpBackToSession(binding);
  }

  /// 桌面端直接打开节点绑定的外部 AI 工作区本地目录。
  Future<HarnessJumpResult> openNodeHarnessWorkspace(String nodeId) async {
    final workspace = _activeProject?.nodes[nodeId]?.harness?.workspacePath;
    if (workspace == null || workspace.trim().isEmpty) {
      return const HarnessJumpResult(
        success: false,
        message: '该会话尚未填写本地工作目录',
      );
    }
    return _harnessBridge.openWorkspaceFolder(workspace);
  }

  Map<String, dynamic> _handleBridgeBindSession(Map<String, dynamic> args) {
    final targetId = _resolveHarnessTargetNodeId(args['nodeId'] as String?);
    if (targetId == null) {
      return <String, dynamic>{'ok': false, 'error': '未找到目标节点'};
    }
    final ok = bindHarnessSession(
      nodeId: targetId,
      harnessName: (args['harnessName'] ?? 'External Harness').toString(),
      sessionId: (args['sessionId'] ?? '').toString(),
      sessionTitle: args['sessionTitle']?.toString(),
      status: (args['status'] ?? 'running').toString(),
      summary: args['summary']?.toString(),
      workspacePath: args['workspacePath']?.toString(),
      resumeCommand: args['resumeCommand']?.toString(),
      todos: args.containsKey('todos') ? _parseTodoItems(args['todos']) : null,
    );
    return <String, dynamic>{
      'ok': ok,
      'nodeId': targetId,
      'harness': _activeProject?.nodes[targetId]?.harness?.toJson(),
    };
  }

  Map<String, dynamic> _handleBridgeUpdateTodos(Map<String, dynamic> args) {
    final targetId = _resolveHarnessTargetNodeId(args['nodeId'] as String?);
    if (targetId == null) {
      return <String, dynamic>{'ok': false, 'error': '未找到目标节点'};
    }
    final todos = _parseTodoItems(args['todos']);
    final ok = updateHarnessTodos(
      nodeId: targetId,
      todos: todos,
      status: args['status']?.toString(),
      summary: args['summary']?.toString(),
      harnessName: args['harnessName']?.toString(),
      sessionId: args['sessionId']?.toString(),
      sessionTitle: args['sessionTitle']?.toString(),
    );
    return <String, dynamic>{
      'ok': ok,
      'nodeId': targetId,
      'todoCount': todos.length,
      'harness': _activeProject?.nodes[targetId]?.harness?.toJson(),
    };
  }

  Map<String, dynamic> _handleBridgeReportResult(Map<String, dynamic> args) {
    final targetId = _resolveHarnessTargetNodeId(args['nodeId'] as String?);
    if (targetId == null) {
      return <String, dynamic>{'ok': false, 'error': '未找到目标节点'};
    }
    final ok = reportHarnessResult(
      nodeId: targetId,
      status: (args['status'] ?? 'done').toString(),
      summary: args['summary']?.toString(),
      markNodeDone: args['markNodeDone'] == true,
      appendToNote: args['appendToNote'] == true,
    );
    return <String, dynamic>{
      'ok': ok,
      'nodeId': targetId,
      'harness': _activeProject?.nodes[targetId]?.harness?.toJson(),
    };
  }

  Map<String, dynamic> _handleBridgeUnbindSession(Map<String, dynamic> args) {
    final targetId = _resolveHarnessTargetNodeId(args['nodeId'] as String?);
    if (targetId == null) {
      return <String, dynamic>{'ok': false, 'error': '未找到目标节点'};
    }
    final project = _activeProject;
    final node = project?.nodes[targetId];
    if (project == null || node == null) {
      return <String, dynamic>{'ok': false, 'error': '未找到目标节点'};
    }
    if (node.harness != null) {
      _applyLiveHarnessMutation(
        targetId,
        node.copyWith(harness: null, updatedAt: DateTime.now().toUtc()),
      );
    }
    return <String, dynamic>{'ok': true, 'nodeId': targetId};
  }

  Map<String, dynamic> _handleBridgeAddChildNodes(Map<String, dynamic> args) {
    final parentId = _resolveHarnessTargetNodeId(
      (args['parentNodeId'] ?? args['nodeId']) as String?,
    );
    final project = _activeProject;
    final parent = parentId == null ? null : project?.nodes[parentId];
    if (project == null || parentId == null || parent == null) {
      return <String, dynamic>{'ok': false, 'error': '未找到目标父节点'};
    }
    final rawList = args['nodes'];
    if (rawList is! List || rawList.isEmpty) {
      return <String, dynamic>{'ok': false, 'error': '缺少待新增的 nodes 列表'};
    }

    final now = DateTime.now().toUtc();
    final updatedNodes = Map<String, MindNode>.from(project.nodes);
    final existingDirectTitles = parent.childrenIds
        .map((id) => updatedNodes[id]?.title.trim())
        .whereType<String>()
        .toSet();
    final createdIds = <String>[];

    String? insertNode(Object? raw, String pid, {required bool dedupDirect}) {
      if (raw is! Map<String, dynamic>) return null;
      final title = (raw['title'] ?? '').toString().trim();
      if (title.isEmpty) return null;
      if (dedupDirect && existingDirectTitles.contains(title)) return null;
      if (dedupDirect) existingDirectTitles.add(title);

      final id = 'node_${MindMapController._uuid.v4().substring(0, 8)}';
      final rawChildren = raw['children'];
      final childIds = <String>[];
      if (rawChildren is List) {
        for (final child in rawChildren) {
          final cid = insertNode(child, id, dedupDirect: false);
          if (cid != null) childIds.add(cid);
        }
      }
      final isDone = raw['isDone'] == true;
      final isTask = raw['isTask'] is bool ? raw['isTask'] as bool : isDone;
      updatedNodes[id] = MindNode(
        id: id,
        parentId: pid,
        title: title,
        note: (raw['note'] ?? '').toString().trim(),
        isTask: isTask,
        isDone: isDone,
        childrenIds: childIds,
        createdAt: now,
        updatedAt: now,
      );
      return id;
    }

    for (final item in rawList) {
      final newId = insertNode(item, parentId, dedupDirect: true);
      if (newId != null) createdIds.add(newId);
    }

    if (createdIds.isNotEmpty) {
      updatedNodes[parentId] = parent.copyWith(
        isCollapsed: false,
        childrenIds: <String>[...parent.childrenIds, ...createdIds],
        updatedAt: now,
      );
      _commitMutation(project.copyWith(nodes: updatedNodes, updatedAt: now));
    }

    return <String, dynamic>{
      'ok': true,
      'parentNodeId': parentId,
      'addedCount': createdIds.length,
      'createdNodeIds': createdIds,
    };
  }
}
