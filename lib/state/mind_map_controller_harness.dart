part of 'mind_map_controller.dart';

/// 本地 MCP / Hook 服务控制与外部 AI Harness 实时联动（支持跨项目/跨画布寻址、写入锁与 SSE 事件）。
extension MindMapControllerHarness on MindMapController {
  HarnessBridgeCallbacks _buildBridgeCallbacks() {
    return HarnessBridgeCallbacks(
      listProjects: listProjectsPayload,
      getNodeContext: getNodeContextPayload,
      getNodeContextWithArgs: getNodeContextPayloadWithArgs,
      bindSession: _handleBridgeBindSession,
      unbindSession: _handleBridgeUnbindSession,
      updateTodos: _handleBridgeUpdateTodos,
      reportResult: _handleBridgeReportResult,
      addChildNodes: _handleBridgeAddChildNodes,
      updateNodes: _handleBridgeUpdateNodes,
      getMapSnapshot: getMapSnapshotPayload,
      findBindings: findBindingsPayload,
      focusNode: _handleBridgeFocusNode,
      toggleNodeDone: _handleBridgeToggleNodeDone,
      getRevisionInfo: () => <String, dynamic>{
        'bootId': _bridgeBootId,
        'revision': _bridgeRevision,
        'activeProjectId': _activeProject?.id,
        'activeSheetId': _activeProject?.activeSheetId,
        'selectedNodeId': selectedNodeId,
      },
    );
  }

  /// 按 projectId 串行化后台写入，防止多会话并发或与自动存盘发生覆写竞态。
  Future<T> _withProjectWriteLock<T>(
    String projectId,
    Future<T> Function() action,
  ) async {
    final previous = _projectWriteLocks[projectId] ?? Future<void>.value();
    final completer = Completer<void>();
    final pending = completer.future;
    _projectWriteLocks[projectId] = pending;
    await previous;
    try {
      return await action();
    } finally {
      completer.complete();
      if (identical(_projectWriteLocks[projectId], pending)) {
        _projectWriteLocks.remove(projectId);
      }
    }
  }

  String _normalizePathForCompare(String raw) {
    return raw
        .trim()
        .replaceAll('\\', '/')
        .replaceAll(RegExp(r'/+$'), '')
        .toLowerCase();
  }

  Future<({MindMapProject? project, String? code, String? error})>
      _loadTargetProject(String? requestedProjectId) async {
    final trimmed = (requestedProjectId ?? '').trim();
    final active = _activeProject;
    if (trimmed.isEmpty || (active != null && active.id == trimmed)) {
      if (active == null) {
        return (
          project: null,
          code: 'PROJECT_NOT_FOUND',
          error: '当前没有打开的导图项目',
        );
      }
      return (project: active, code: null, error: null);
    }

    ProjectSummary? summary;
    for (final p in _index.projects) {
      if (p.id == trimmed && p.isActive) {
        summary = p;
        break;
      }
    }
    if (summary == null) {
      return (
        project: null,
        code: 'PROJECT_NOT_FOUND',
        error: '未找到项目：$trimmed',
      );
    }

    final loaded = await loadProjectSnapshot(trimmed);
    if (loaded == null) {
      return (
        project: null,
        code: 'PROJECT_NOT_FOUND',
        error: '无法读取项目数据：$trimmed',
      );
    }
    return (project: loaded, code: null, error: null);
  }

  ({MindCanvasSheet? sheet, String? code, String? error})
      _resolveSheetFromProject(
    MindMapProject project,
    String? requestedSheetId,
  ) {
    final sheets = project.resolvedSheets;
    final trimmed = (requestedSheetId ?? '').trim();
    final targetId = trimmed.isEmpty ? project.activeSheetId : trimmed;
    for (final sheet in sheets) {
      if (sheet.id == targetId) {
        return (sheet: sheet, code: null, error: null);
      }
    }
    return (
      sheet: null,
      code: 'SHEET_NOT_FOUND',
      error: '项目「${project.name}」下未找到画布：$targetId',
    );
  }

  int? _parseExpectedRevision(Object? raw) {
    if (raw is int) return raw;
    if (raw is String) return int.tryParse(raw.trim());
    return null;
  }

  String _buildNodeContextSummaryForSheet(
    MindMapProject project,
    MindCanvasSheet sheet,
    String nodeId,
  ) {
    if (project.id == _activeProject?.id &&
        sheet.id == project.activeSheetId) {
      return buildNodeContextSummary(nodeId);
    }
    final node = sheet.nodes[nodeId];
    if (node == null) return '';
    final path = <String>[];
    var cursor = node;
    final visited = <String>{};
    while (visited.add(cursor.id)) {
      path.insert(0, extractPlainFirstLine(cursor.title));
      final pid = cursor.parentId;
      if (pid == null) break;
      final parent = sheet.nodes[pid];
      if (parent == null) break;
      cursor = parent;
    }
    final buffer = StringBuffer()
      ..writeln('项目：${project.name} / ${sheet.title}')
      ..writeln('路径：${path.join(' > ')}');
    if (node.note.trim().isNotEmpty) {
      buffer.writeln('备注：${node.note.trim()}');
    }
    return buffer.toString().trimRight();
  }

  /// 将单张画布内的节点变更应用到活动项目或后台项目，不打扰用户当前视图。
  Future<void> _applySheetMutationToProject({
    required MindMapProject project,
    required MindCanvasSheet targetSheet,
    required Map<String, MindNode> updatedNodes,
    bool recordUndo = false,
    required String eventType,
    String? changedNodeId,
  }) async {
    final now = DateTime.now().toUtc();
    final isActiveProject = _activeProject?.id == project.id;
    final isActiveSheet = targetSheet.id == project.activeSheetId;

    final nextSheets = project.resolvedSheets.map((s) {
      if (s.id != targetSheet.id) return s;
      return s.copyWith(nodes: updatedNodes);
    }).toList();

    final root = updatedNodes[targetSheet.rootNodeId];
    final isPrimarySheet =
        targetSheet.id == project.resolvedSheets.first.id;
    final renamed = isActiveSheet &&
        isPrimarySheet &&
        root != null &&
        root.title != project.nodes[project.rootNodeId]?.title;
    final nextProject = project.copyWith(
      name: renamed ? extractPlainFirstLine(root.title) : project.name,
      nodes: isActiveSheet ? updatedNodes : project.nodes,
      sheets: nextSheets,
      updatedAt: now,
    );

    if (isActiveProject) {
      if (recordUndo) {
        _commitMutation(
          nextProject,
          eventType: eventType,
          changedSheetId: targetSheet.id,
          changedNodeId: changedNodeId,
        );
      } else {
        _activeProject = nextProject;
        _updateIndexSummaryFor(nextProject);
        _scheduleSave();
        _bumpRevisionAndPublish(
          eventType,
          projectId: nextProject.id,
          sheetId: targetSheet.id,
          nodeId: changedNodeId,
        );
        _safeNotify();
      }
      return;
    }

    // 后台非活动项目：直接持久化并刷新缓存，绝不覆盖 lastActiveProjectId。
    await _storage.saveProject(nextProject);
    _projectPreviewCache.put(nextProject.id, (
      updatedAt: nextProject.updatedAt,
      project: nextProject,
    ));
    _nonActiveDeliverablesCache.remove(nextProject.id);
    GlobalSearchService.invalidateProjectCache(this, nextProject.id);
    final updatedList = _index.projects.map((summary) {
      if (summary.id != nextProject.id) return summary;
      return summary.copyWith(
        name: nextProject.name,
        updatedAt: nextProject.updatedAt,
        nodeCount: nextProject.nodes.length,
      );
    }).toList();
    _index = _index.copyWith(projects: updatedList);
    await _saveIndexSerialized();
    _bumpRevisionAndPublish(
      eventType,
      projectId: nextProject.id,
      sheetId: targetSheet.id,
      nodeId: changedNodeId,
    );
    _safeNotify();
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

    final activeSheets = active?.resolvedSheets
            .map(
              (s) => <String, dynamic>{
                'id': s.id,
                'title': s.title,
                'nodeCount': s.nodes.length,
              },
            )
            .toList() ??
        const <Map<String, dynamic>>[];

    return <String, dynamic>{
      'ok': true,
      'revision': _bridgeRevision,
      'activeProjectId': active?.id,
      'activeProjectName': active?.name,
      'activeSheetId': active?.activeSheetId,
      'activeSheets': activeSheets,
      'selectedNodeId': selectedNodeId,
      'projects': projects
          .map(
            (p) => <String, dynamic>{
              ...p.toJson(),
              'projectRevision': projectRevisionOf(p.id),
            },
          )
          .toList(),
      'activeOutline': outline,
    };
  }

  /// 供 MCP `get_node_context` 与旧版 `/api/node/context` 调用。
  Map<String, dynamic> getNodeContextPayload(String? nodeId) {
    final project = _activeProject;
    if (project == null) {
      return <String, dynamic>{
        'ok': false,
        'code': 'PROJECT_NOT_FOUND',
        'error': '当前没有打开的导图项目',
      };
    }
    final activeSheet = project.resolvedSheets.firstWhere(
      (s) => s.id == project.activeSheetId,
      orElse: () => project.resolvedSheets.first,
    );
    return _buildNodeContextPayload(project, activeSheet, nodeId);
  }

  /// 供支持跨项目/跨画布寻址的 `get_node_context` 调用。
  Future<Map<String, dynamic>> getNodeContextPayloadWithArgs(
    Map<String, dynamic> args,
  ) async {
    final loaded = await _loadTargetProject(args['projectId'] as String?);
    final project = loaded.project;
    if (project == null) {
      return <String, dynamic>{
        'ok': false,
        'code': loaded.code,
        'error': loaded.error,
      };
    }
    final resolvedSheet = _resolveSheetFromProject(
      project,
      args['sheetId'] as String?,
    );
    final sheet = resolvedSheet.sheet;
    if (sheet == null) {
      return <String, dynamic>{
        'ok': false,
        'code': resolvedSheet.code,
        'error': resolvedSheet.error,
      };
    }
    return _buildNodeContextPayload(project, sheet, args['nodeId'] as String?);
  }

  Map<String, dynamic> _buildNodeContextPayload(
    MindMapProject project,
    MindCanvasSheet sheet,
    String? requestedNodeId,
  ) {
    final isCurrentView = _activeProject?.id == project.id &&
        sheet.id == project.activeSheetId;
    final targetId = (requestedNodeId ?? '').trim().isEmpty
        ? ((isCurrentView &&
                selectedNodeId != null &&
                sheet.nodes.containsKey(selectedNodeId))
            ? selectedNodeId!
            : sheet.rootNodeId)
        : requestedNodeId!.trim();
    final node = sheet.nodes[targetId];
    if (node == null) {
      return <String, dynamic>{
        'ok': false,
        'code': 'NODE_NOT_FOUND',
        'error': '未找到节点：$targetId',
      };
    }

    final children = node.childrenIds
        .map((id) => sheet.nodes[id])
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
      'sheetId': sheet.id,
      'sheetTitle': sheet.title,
      'revision': _bridgeRevision,
      'projectRevision': projectRevisionOf(project.id),
      'nodeId': node.id,
      'parentId': node.parentId,
      'isCollapsed': node.isCollapsed,
      'title': node.title,
      'isTask': node.isTask,
      'isDone': node.isDone,
      'dueDate': node.dueDate,
      'note': node.note,
      'attachments': node.attachments.map((a) => a.toJson()).toList(),
      'children': children,
      'harness': node.harness?.toJson(),
      'contextSummary': _buildNodeContextSummaryForSheet(project, sheet, node.id),
    };
  }

  /// 供 `GET /api/map/snapshot` 返回指定项目/画布的完整渲染树与版本信息。
  Future<Map<String, dynamic>> getMapSnapshotPayload(
    String? requestedProjectId,
    String? requestedSheetId,
  ) async {
    final loaded = await _loadTargetProject(requestedProjectId);
    final project = loaded.project;
    if (project == null) {
      return <String, dynamic>{
        'ok': false,
        'code': loaded.code,
        'error': loaded.error,
      };
    }
    final resolvedSheet = _resolveSheetFromProject(project, requestedSheetId);
    final sheet = resolvedSheet.sheet;
    if (sheet == null) {
      return <String, dynamic>{
        'ok': false,
        'code': resolvedSheet.code,
        'error': resolvedSheet.error,
      };
    }

    final isActiveProjectAndSheet = _activeProject?.id == project.id &&
        sheet.id == project.activeSheetId;
    final sheetProject = MindMapProject(
      id: project.id,
      name: project.name,
      rootNodeId: sheet.rootNodeId,
      layoutMode: sheet.layoutMode,
      canvasStyle: sheet.canvasStyle,
      nodes: sheet.nodes,
    );
    final progressMap = sheetProject.computeAllTaskProgress();

    final orderedNodes = <Map<String, dynamic>>[];
    final visited = <String>{};
    void walk(String nodeId, int depth) {
      if (!visited.add(nodeId)) return;
      final node = sheet.nodes[nodeId];
      if (node == null) return;
      final progress = progressMap[node.id] ?? TaskProgress.empty;
      orderedNodes.add(<String, dynamic>{
        'id': node.id,
        'parentId': node.parentId,
        'childrenIds': node.childrenIds,
        'depth': depth,
        'title': extractPlainFirstLine(node.title),
        'rawTitle': node.title,
        if (node.kind != NodeKind.topic) 'kind': node.kind.name,
        'isTask': node.isTask,
        'isDone': node.isDone,
        'isCollapsed': node.isCollapsed,
        if (node.dueDate != null) 'dueDate': node.dueDate,
        if (node.note.trim().isNotEmpty) 'note': node.note,
        if (node.attachments.isNotEmpty)
          'attachments': node.attachments.map((a) => a.toJson()).toList(),
        if (progress.hasTasks)
          'taskProgress': <String, dynamic>{
            'done': progress.done,
            'total': progress.total,
          },
        if (node.harness != null) 'harness': node.harness!.toJson(),
      });
      for (final cid in node.childrenIds) {
        walk(cid, depth + 1);
      }
    }

    walk(sheet.rootNodeId, 0);
    // 收录任何未被根节点直接挂载的游离节点
    for (final nodeId in sheet.nodes.keys) {
      if (!visited.contains(nodeId)) {
        walk(nodeId, 1);
      }
    }

    final projectRev = projectRevisionOf(project.id);
    return <String, dynamic>{
      'ok': true,
      'source': 'live_desktop',
      'projectId': project.id,
      'projectName': project.name,
      'sheetId': sheet.id,
      'sheetTitle': sheet.title,
      'sheets': project.resolvedSheets
          .map(
            (s) => <String, dynamic>{
              'id': s.id,
              'title': s.title,
              'nodeCount': s.nodes.length,
            },
          )
          .toList(),
      'rootNodeId': sheet.rootNodeId,
      'structure': sheet.canvasStyle.structure.name,
      'selectedNodeId': isActiveProjectAndSheet ? selectedNodeId : null,
      'revision': _bridgeRevision,
      'projectRevision': projectRev,
      'snapshotRevision': isActiveProjectAndSheet ? _bridgeRevision : projectRev,
      'updatedAt': project.updatedAt.toUtc().toIso8601String(),
      'nodeCount': orderedNodes.length,
      'nodes': orderedNodes,
    };
  }

  /// 供 `GET /api/bindings` 与 MCP `find_binding_by_session` 跨项目/跨画布检索绑定。
  Future<Map<String, dynamic>> findBindingsPayload(
    Map<String, dynamic> query,
  ) async {
    final sessionFilter = (query['sessionId'] as String?)?.trim() ?? '';
    final workspaceFilter = (query['workspacePath'] as String?)?.trim() ?? '';
    final normalizedWorkspaceFilter = workspaceFilter.isEmpty
        ? ''
        : _normalizePathForCompare(workspaceFilter);
    final activeOnly = query['activeOnly'] == true;

    final matches = <Map<String, dynamic>>[];
    for (final summary in projects) {
      final project = _activeProject?.id == summary.id
          ? _activeProject
          : await loadProjectSnapshot(summary.id);
      if (project == null) continue;
      for (final sheet in project.resolvedSheets) {
        for (final node in sheet.nodes.values) {
          final binding = node.harness;
          if (binding == null) continue;
          if (activeOnly && !binding.isActive) continue;
          if (sessionFilter.isNotEmpty && binding.sessionId != sessionFilter) {
            continue;
          }
          if (normalizedWorkspaceFilter.isNotEmpty) {
            final nodeWs = binding.workspacePath;
            if (nodeWs == null ||
                _normalizePathForCompare(nodeWs) != normalizedWorkspaceFilter) {
              continue;
            }
          }
          matches.add(<String, dynamic>{
            'projectId': project.id,
            'projectName': project.name,
            'sheetId': sheet.id,
            'sheetTitle': sheet.title,
            'nodeId': node.id,
            'nodeTitle': extractPlainFirstLine(node.title),
            'isTask': node.isTask,
            'isDone': node.isDone,
            'harness': binding.toJson(),
          });
        }
      }
    }

    return <String, dynamic>{
      'ok': true,
      'revision': _bridgeRevision,
      'bindings': matches,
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

  String? _resolveNodeIdInSheet(
    MindMapProject project,
    MindCanvasSheet sheet,
    String? requestedNodeId,
  ) {
    final trimmed = (requestedNodeId ?? '').trim();
    if (trimmed.isNotEmpty) {
      return sheet.nodes.containsKey(trimmed) ? trimmed : null;
    }
    if (_activeProject?.id == project.id &&
        sheet.id == project.activeSheetId &&
        selectedNodeId != null &&
        sheet.nodes.containsKey(selectedNodeId)) {
      return selectedNodeId;
    }
    return sheet.rootNodeId;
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
    if (project == null || isViewingSharedProject) return;
    final now = DateTime.now().toUtc();
    final updatedNodes = Map<String, MindNode>.from(project.nodes)
      ..[nodeId] = updatedNode;
    final nextProject = project.copyWith(nodes: updatedNodes, updatedAt: now);
    _activeProject = nextProject;
    _updateIndexSummaryFor(nextProject);
    _scheduleSave();
    _bumpRevisionAndPublish(
      'harness_updated',
      projectId: nextProject.id,
      sheetId: nextProject.activeSheetId,
      nodeId: nodeId,
    );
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
    if (project == null || targetId == null || isViewingSharedProject) {
      return false;
    }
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
    emitAiCanvasEffect(
      kind: AiCanvasEffectKind.nodesUpdated,
      projectId: project.id,
      sheetId: project.activeSheetId,
      nodeIds: <String>[targetId],
      sourceLabel: binding.harnessName,
      actionSummary: binding.status == 'running' ? '已接入协同' : '已绑定会话',
      isFromMcp: true,
    );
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
    emitAiCanvasEffect(
      kind: AiCanvasEffectKind.nodesUpdated,
      projectId: project.id,
      sheetId: project.activeSheetId,
      nodeIds: <String>[targetId],
      sourceLabel: nextBinding.harnessName,
      actionSummary: '进度更新',
      isFromMcp: true,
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
    setNodeAiThinking(targetId, false);
    final isDoneStatus = nextBinding.status == 'done' || markNodeDone;
    emitAiCanvasEffect(
      kind: AiCanvasEffectKind.nodesUpdated,
      projectId: project.id,
      sheetId: project.activeSheetId,
      nodeIds: <String>[targetId],
      sourceLabel: nextBinding.harnessName,
      actionSummary: isDoneStatus ? '任务已完成' : '状态更新',
      isFromMcp: true,
      isCompletion: isDoneStatus,
    );
    return true;
  }

  /// 解除节点的外部 AI Harness 绑定（支持 Ctrl+Z 撤销）。
  void unbindHarness(String nodeId) {
    final project = _activeProject;
    final node = project?.nodes[nodeId];
    if (project == null ||
        node == null ||
        node.harness == null ||
        isViewingSharedProject) {
      return;
    }
    final now = DateTime.now().toUtc();
    final updatedNodes = Map<String, MindNode>.from(project.nodes)
      ..[nodeId] = node.copyWith(harness: null, updatedAt: now);
    setNodeAiThinking(nodeId, false);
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

  Future<Map<String, dynamic>> _withLockedTargetSheet(
    Map<String, dynamic> args, {
    bool isParentNode = false,
    required Future<Map<String, dynamic>> Function(
      MindMapProject project,
      MindCanvasSheet sheet,
      String targetNodeId,
    ) action,
  }) async {
    final requestedProjectId = (args['projectId'] as String?)?.trim();
    final lockKey = (requestedProjectId == null || requestedProjectId.isEmpty)
        ? (_activeProject?.id ?? '')
        : requestedProjectId;
    if (lockKey.isEmpty) {
      return <String, dynamic>{
        'ok': false,
        'code': 'PROJECT_NOT_FOUND',
        'error': '当前没有打开的导图项目',
      };
    }

    return _withProjectWriteLock(lockKey, () async {
      final loaded = _activeProject?.id == lockKey
          ? (project: _activeProject, code: null, error: null)
          : await _loadTargetProject(lockKey);
      final project = loaded.project;
      if (project == null) {
        return <String, dynamic>{
          'ok': false,
          'code': loaded.code,
          'error': loaded.error,
        };
      }
      final expectedRev = _parseExpectedRevision(args['expectedRevision']);
      if (args.containsKey('expectedRevision') && expectedRev == null) {
        return {
          'ok': false,
          'code': 'INVALID_ARGUMENT',
          'error': 'expectedRevision 必须为整数',
        };
      }
      if (isViewingSharedProject && project.id == _activeProject?.id) {
        return {
          'ok': false,
          'code': 'READ_ONLY',
          'error': '当前正在预览分享导图，禁止写入',
        };
      }
      if (expectedRev != null) {
        final currentProjectRev = projectRevisionOf(project.id);
        if (expectedRev != currentProjectRev) {
          return <String, dynamic>{
            'ok': false,
            'code': 'VERSION_CONFLICT',
            'currentRevision': currentProjectRev,
            'revision': _bridgeRevision,
            'error': '版本冲突：期望 revision=$expectedRev，当前项目 revision=$currentProjectRev',
          };
        }
      }

      final resolvedSheet = _resolveSheetFromProject(
        project,
        args['sheetId'] as String?,
      );
      final sheet = resolvedSheet.sheet;
      if (sheet == null) {
        return <String, dynamic>{
          'ok': false,
          'code': resolvedSheet.code,
          'error': resolvedSheet.error,
        };
      }

      final requestedNodeId = isParentNode
          ? ((args['parentNodeId'] ?? args['nodeId']) as String?)
          : (args['nodeId'] as String?);
      final targetId = _resolveNodeIdInSheet(project, sheet, requestedNodeId);
      if (targetId == null) {
        return <String, dynamic>{
          'ok': false,
          'code': 'NODE_NOT_FOUND',
          'error': '未找到目标节点：${requestedNodeId ?? ''}',
        };
      }

      return action(project, sheet, targetId);
    });
  }

  Future<Map<String, dynamic>> _handleBridgeBindSession(
    Map<String, dynamic> args,
  ) {
    return _withLockedTargetSheet(args, action: (project, sheet, targetId) async {
      final node = sheet.nodes[targetId]!;
      final now = DateTime.now().toUtc();
      final prev = node.harness;
      final incomingSessionId = (args['sessionId'] ?? '').toString().trim();
      final forceTakeover = args['forceTakeover'] == true;

      if (prev != null &&
          prev.sessionId.isNotEmpty &&
          incomingSessionId.isNotEmpty &&
          prev.sessionId != incomingSessionId &&
          prev.isActive &&
          now.difference(prev.updatedAt) < const Duration(minutes: 30) &&
          !forceTakeover) {
        return <String, dynamic>{
          'ok': false,
          'code': 'SESSION_CONFLICT',
          'error':
              '该节点正被活跃会话「${prev.displaySessionLabel}」（${prev.sessionId}）占用，如需接管请显式传入 forceTakeover: true 或改为绑定新子节点。',
          'projectId': project.id,
          'sheetId': sheet.id,
          'nodeId': targetId,
          'existingHarness': prev.toJson(),
        };
      }

      final rawWorkspacePath = args['workspacePath']?.toString();
      if (rawWorkspacePath != null &&
          (rawWorkspacePath.contains('\x00') ||
              rawWorkspacePath.trim().isNotEmpty)) {
        final pathValidation =
            FilePathSecurity.validateLocalPathForRead(rawWorkspacePath);
        if (!pathValidation.isAllowed) {
          return <String, dynamic>{
            'ok': false,
            'code': 'INVALID_WORKSPACE_PATH',
            'error': pathValidation.reason ?? '出于安全策略，已阻止非法工作区路径',
          };
        }
      }

      final harnessName = (args['harnessName'] ?? '').toString().trim();
      final cleanTitle = args['sessionTitle']?.toString().trim();
      final rawStatus = (args['status'] ?? 'running').toString().trim();
      final binding = HarnessBinding(
        harnessName: harnessName.isEmpty
            ? (prev?.harnessName ?? 'External Harness')
            : harnessName,
        sessionId: incomingSessionId.isEmpty
            ? (prev?.sessionId ??
                'session_${MindMapController._uuid.v4().substring(0, 6)}')
            : incomingSessionId,
        sessionTitle: (cleanTitle == null || cleanTitle.isEmpty)
            ? prev?.sessionTitle
            : cleanTitle,
        status: rawStatus.isEmpty ? 'running' : rawStatus,
        summary: args['summary']?.toString() ?? prev?.summary,
        workspacePath: rawWorkspacePath ?? prev?.workspacePath,
        resumeCommand: args['resumeCommand']?.toString() ?? prev?.resumeCommand,
        todos: args.containsKey('todos')
            ? _parseTodoItems(args['todos'])
            : (prev?.todos ?? const <HarnessTodoItem>[]),
        updatedAt: now,
      );

      final updatedNodes = Map<String, MindNode>.from(sheet.nodes)
        ..[targetId] = node.copyWith(harness: binding, updatedAt: now);

      await _applySheetMutationToProject(
        project: project,
        targetSheet: sheet,
        updatedNodes: updatedNodes,
        eventType: 'harness_updated',
        changedNodeId: targetId,
      );
      emitAiCanvasEffect(
        kind: AiCanvasEffectKind.nodesUpdated,
        projectId: project.id,
        sheetId: sheet.id,
        nodeIds: <String>[targetId],
        sourceLabel: binding.harnessName,
        actionSummary: binding.status == 'running' ? '已接入协同' : '已绑定会话',
        isFromMcp: true,
      );

      return <String, dynamic>{
        'ok': true,
        'projectId': project.id,
        'sheetId': sheet.id,
        'nodeId': targetId,
        'revision': _bridgeRevision,
        'projectRevision': projectRevisionOf(project.id),
        'harness': binding.toJson(),
      };
    });
  }

  Future<Map<String, dynamic>> _handleBridgeUpdateTodos(
    Map<String, dynamic> args,
  ) {
    return _withLockedTargetSheet(args, action: (project, sheet, targetId) async {
      final node = sheet.nodes[targetId]!;
      final todos = _parseTodoItems(args['todos']);
      final now = DateTime.now().toUtc();
      final prev = node.harness;
      final cleanTitle = args['sessionTitle']?.toString().trim();
      final harnessName = (args['harnessName'] ?? '').toString().trim();
      final sessionId = (args['sessionId'] ?? '').toString().trim();
      final status = (args['status'] ?? '').toString().trim();

      final nextBinding = (prev ??
              HarnessBinding(
                harnessName:
                    harnessName.isEmpty ? 'External Harness' : harnessName,
                sessionId: sessionId.isEmpty
                    ? 'sess_${MindMapController._uuid.v4().substring(0, 6)}'
                    : sessionId,
                sessionTitle: (cleanTitle == null || cleanTitle.isEmpty)
                    ? null
                    : cleanTitle,
                status: 'running',
                updatedAt: now,
              ))
          .copyWith(
        harnessName: harnessName.isEmpty ? null : harnessName,
        sessionId: sessionId.isEmpty ? null : sessionId,
        sessionTitle: (cleanTitle == null || cleanTitle.isEmpty)
            ? prev?.sessionTitle
            : cleanTitle,
        status: status.isEmpty ? null : status,
        summary: args['summary']?.toString() ?? prev?.summary,
        todos: todos,
        updatedAt: now,
      );

      final updatedNodes = Map<String, MindNode>.from(sheet.nodes)
        ..[targetId] = node.copyWith(harness: nextBinding, updatedAt: now);

      await _applySheetMutationToProject(
        project: project,
        targetSheet: sheet,
        updatedNodes: updatedNodes,
        eventType: 'harness_updated',
        changedNodeId: targetId,
      );
      emitAiCanvasEffect(
        kind: AiCanvasEffectKind.nodesUpdated,
        projectId: project.id,
        sheetId: sheet.id,
        nodeIds: <String>[targetId],
        sourceLabel: nextBinding.harnessName,
        actionSummary: '进度更新',
        isFromMcp: true,
      );

      return <String, dynamic>{
        'ok': true,
        'projectId': project.id,
        'sheetId': sheet.id,
        'nodeId': targetId,
        'todoCount': todos.length,
        'revision': _bridgeRevision,
        'projectRevision': projectRevisionOf(project.id),
        'harness': nextBinding.toJson(),
      };
    });
  }

  Future<Map<String, dynamic>> _handleBridgeReportResult(
    Map<String, dynamic> args,
  ) {
    return _withLockedTargetSheet(args, action: (project, sheet, targetId) async {
      final node = sheet.nodes[targetId]!;
      final now = DateTime.now().toUtc();
      final prev = node.harness;
      final cleanSummary = args['summary']?.toString().trim();
      final status = (args['status'] ?? 'done').toString().trim();
      final markNodeDone = args['markNodeDone'] == true;
      final appendToNote = args['appendToNote'] == true;

      final nextBinding = (prev ??
              HarnessBinding(
                harnessName: 'External Harness',
                sessionId:
                    'sess_${MindMapController._uuid.v4().substring(0, 6)}',
                updatedAt: now,
              ))
          .copyWith(
        status: status.isEmpty ? 'done' : status,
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
        nextNote =
            '$prefix- [${nextBinding.harnessName} · $stamp] $cleanSummary';
      }

      final updatedNode = node.copyWith(
        harness: nextBinding,
        isTask: markNodeDone ? true : node.isTask,
        isDone: markNodeDone ? true : node.isDone,
        note: nextNote,
        updatedAt: now,
      );
      final updatedNodes = Map<String, MindNode>.from(sheet.nodes)
        ..[targetId] = updatedNode;

      await _applySheetMutationToProject(
        project: project,
        targetSheet: sheet,
        updatedNodes: updatedNodes,
        eventType: 'harness_updated',
        changedNodeId: targetId,
      );
      setNodeAiThinking(targetId, false);
      final isDoneStatus = nextBinding.status == 'done' || markNodeDone;
      emitAiCanvasEffect(
        kind: AiCanvasEffectKind.nodesUpdated,
        projectId: project.id,
        sheetId: sheet.id,
        nodeIds: <String>[targetId],
        sourceLabel: nextBinding.harnessName,
        actionSummary: isDoneStatus ? '任务已完成' : '状态更新',
        isFromMcp: true,
        isCompletion: isDoneStatus,
      );

      return <String, dynamic>{
        'ok': true,
        'projectId': project.id,
        'sheetId': sheet.id,
        'nodeId': targetId,
        'revision': _bridgeRevision,
        'projectRevision': projectRevisionOf(project.id),
        'harness': nextBinding.toJson(),
      };
    });
  }

  Future<Map<String, dynamic>> _handleBridgeUnbindSession(
    Map<String, dynamic> args,
  ) {
    return _withLockedTargetSheet(args, action: (project, sheet, targetId) async {
      final node = sheet.nodes[targetId]!;
      if (node.harness != null) {
        final updatedNodes = Map<String, MindNode>.from(sheet.nodes)
          ..[targetId] = node.copyWith(
            harness: null,
            updatedAt: DateTime.now().toUtc(),
          );
        await _applySheetMutationToProject(
          project: project,
          targetSheet: sheet,
          updatedNodes: updatedNodes,
          eventType: 'harness_updated',
          changedNodeId: targetId,
        );
        setNodeAiThinking(targetId, false);
      }
      return <String, dynamic>{
        'ok': true,
        'projectId': project.id,
        'sheetId': sheet.id,
        'nodeId': targetId,
        'revision': _bridgeRevision,
        'projectRevision': projectRevisionOf(project.id),
      };
    });
  }

  Future<Map<String, dynamic>> _handleBridgeAddChildNodes(
    Map<String, dynamic> args,
  ) {
    return _withLockedTargetSheet(
      args,
      isParentNode: true,
      action: (project, sheet, parentId) async {
        final parent = sheet.nodes[parentId]!;
        final rawList = args['nodes'];
        if (rawList is! List || rawList.isEmpty) {
          return <String, dynamic>{'ok': false, 'error': '缺少待新增的 nodes 列表'};
        }

        final now = DateTime.now().toUtc();
        final updatedNodes = Map<String, MindNode>.from(sheet.nodes);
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
          await _applySheetMutationToProject(
            project: project,
            targetSheet: sheet,
            updatedNodes: updatedNodes,
            recordUndo: true,
            eventType: 'project_updated',
            changedNodeId: parentId,
          );
          final parentHarness = updatedNodes[parentId]?.harness?.harnessName;
          emitAiCanvasEffect(
            kind: AiCanvasEffectKind.nodesInserted,
            projectId: project.id,
            sheetId: sheet.id,
            parentNodeId: parentId,
            nodeIds: createdIds,
            sourceLabel: (parentHarness != null &&
                    parentHarness.trim().isNotEmpty)
                ? parentHarness.trim()
                : 'MCP Agent',
            actionSummary: '新增 ${createdIds.length} 项',
            isFromMcp: true,
          );
        }

        return <String, dynamic>{
          'ok': true,
          'projectId': project.id,
          'sheetId': sheet.id,
          'parentNodeId': parentId,
          'addedCount': createdIds.length,
          'createdNodeIds': createdIds,
          'revision': _bridgeRevision,
          'projectRevision': projectRevisionOf(project.id),
        };
      },
    );
  }

  Future<Map<String, dynamic>> _handleBridgeFocusNode(
    Map<String, dynamic> args,
  ) async {
    final requestedProjectId = (args['projectId'] as String?)?.trim() ?? '';
    final requestedSheetId = (args['sheetId'] as String?)?.trim() ?? '';
    final requestedNodeId = (args['nodeId'] as String?)?.trim() ?? '';

    if (requestedProjectId.isNotEmpty &&
        _activeProject?.id != requestedProjectId) {
      final exists = projects.any((p) => p.id == requestedProjectId);
      if (!exists) {
        return <String, dynamic>{
          'ok': false,
          'code': 'PROJECT_NOT_FOUND',
          'error': '未找到项目：$requestedProjectId',
        };
      }
      await switchProject(requestedProjectId);
    }

    final active = _activeProject;
    if (active == null) {
      return <String, dynamic>{
        'ok': false,
        'code': 'PROJECT_NOT_FOUND',
        'error': '当前没有打开的导图项目',
      };
    }

    if (requestedSheetId.isNotEmpty && active.activeSheetId != requestedSheetId) {
      final switched = switchSheet(requestedSheetId);
      if (!switched) {
        return <String, dynamic>{
          'ok': false,
          'code': 'SHEET_NOT_FOUND',
          'error': '未找到画布：$requestedSheetId',
        };
      }
    }

    final current = _activeProject!;
    final targetId = requestedNodeId.isEmpty ? current.rootNodeId : requestedNodeId;
    if (!current.nodes.containsKey(targetId)) {
      return <String, dynamic>{
        'ok': false,
        'code': 'NODE_NOT_FOUND',
        'error': '未找到节点：$targetId',
      };
    }

    expandAncestorsOf(targetId);
    selectNode(targetId);
    return <String, dynamic>{
      'ok': true,
      'projectId': current.id,
      'sheetId': current.activeSheetId,
      'nodeId': targetId,
      'revision': _bridgeRevision,
    };
  }

  Future<Map<String, dynamic>> _handleBridgeToggleNodeDone(
    Map<String, dynamic> args,
  ) {
    return _withLockedTargetSheet(args, action: (project, sheet, targetId) async {
      final node = sheet.nodes[targetId]!;
      final nextDone =
          args['isDone'] is bool ? args['isDone'] as bool : !node.isDone;
      final updatedNodes = Map<String, MindNode>.from(sheet.nodes)
        ..[targetId] = node.copyWith(
          isTask: true,
          isDone: nextDone,
          updatedAt: DateTime.now().toUtc(),
        );
      await _applySheetMutationToProject(
        project: project,
        targetSheet: sheet,
        updatedNodes: updatedNodes,
        recordUndo: true,
        eventType: 'node_updated',
        changedNodeId: targetId,
      );
      emitAiCanvasEffect(
        kind: AiCanvasEffectKind.nodesUpdated,
        projectId: project.id,
        sheetId: sheet.id,
        nodeIds: <String>[targetId],
        sourceLabel: node.harness?.harnessName ?? 'MCP Agent',
        actionSummary: nextDone ? '已完成' : '取消完成',
        isFromMcp: true,
        isCompletion: nextDone,
      );
      return <String, dynamic>{
        'ok': true,
        'projectId': project.id,
        'sheetId': sheet.id,
        'nodeId': targetId,
        'isTask': true,
        'isDone': nextDone,
        'revision': _bridgeRevision,
        'projectRevision': projectRevisionOf(project.id),
      };
    });
  }
}
