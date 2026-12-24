part of 'mind_map_controller.dart';

/// 内置 AI 协作：配置、导图生成、节点拆解与按项目隔离的节点级对话。
extension MindMapControllerAi on MindMapController {
  /// 更新 AI 接口配置并仅保存在本机偏好，不写入导图 JSON 文件。
  void updateAiConfig(AiConfig next) {
    _aiConfig = next.copyWith(
      baseUrl: next.baseUrl.trim(),
      apiKey: next.apiKey.trim(),
      model: next.model.trim(),
      temperature: next.temperature.clamp(0.0, 1.5),
    );
    _safeNotify();
    _scheduleAppearanceSave();
  }

  /// 测试当前 AI 配置连通性。
  Future<String> testAiConnection() => _aiService.testConnection(_aiConfig);

  /// 组装某个节点的紧凑上下文，供 AI 拆解与节点对话使用。
  String buildNodeContextSummary(String nodeId) {
    final project = _activeProject;
    if (project == null) return '';
    final node = project.nodes[nodeId];
    if (node == null) return '';

    final path = <String>[];
    var cursor = node;
    var guard = 0;
    while (guard++ < 32) {
      path.insert(0, extractPlainFirstLine(cursor.title));
      final pid = cursor.parentId;
      if (pid == null) break;
      final parent = project.nodes[pid];
      if (parent == null) break;
      cursor = parent;
    }

    final buffer = StringBuffer()
      ..writeln('项目名称：${project.name}')
      ..writeln('节点路径：${path.join(' > ')}')
      ..writeln('当前节点：${node.title.trim()}');

    if (node.isTask) {
      buffer.writeln('任务状态：${node.isDone ? '已完成' : '待完成'}');
    }
    if (node.isDeliverable) {
      buffer.writeln('核心交付物：★ 已标星');
    }
    if (node.dueDate != null && node.dueDate!.trim().isNotEmpty) {
      buffer.writeln('截止日期：${node.dueDate!.trim()}');
    }
    if (node.customProps.isNotEmpty) {
      final propPairs = node.customProps.entries
          .map((e) => '${e.key}=${e.value}')
          .join('；');
      buffer.writeln('自定义属性：$propPairs');
    }
    if (node.hasNote) {
      final clipped = node.note.trim().length > 600
          ? '${node.note.trim().substring(0, 600)}...'
          : node.note.trim();
      buffer.writeln('节点备注：\n$clipped');
    }
    if (node.attachments.isNotEmpty) {
      final names = node.attachments.map((a) => a.name).take(6).join('、');
      buffer.writeln('已挂载附件：$names');
    }

    if (node.parentId != null) {
      final parent = project.nodes[node.parentId!];
      if (parent != null) {
        final siblings = parent.childrenIds
            .where((id) => id != node.id)
            .map((id) => project.nodes[id])
            .whereType<MindNode>()
            .map((n) => extractPlainFirstLine(n.title))
            .take(8)
            .toList();
        if (siblings.isNotEmpty) {
          buffer.writeln('同级节点：${siblings.join('、')}');
        }
      }
    }

    if (node.childrenIds.isNotEmpty) {
      final children = node.childrenIds
          .map((id) => project.nodes[id])
          .whereType<MindNode>()
          .map((n) => extractPlainFirstLine(n.title))
          .take(12)
          .toList();
      if (children.isNotEmpty) {
        buffer.writeln('已有子节点：${children.join('、')}');
      }
    }

    return buffer.toString().trim();
  }

  /// 一句话调用 AI 生成完整初始项目导图，并切换打开该新项目。
  Future<MindMapProject> generateProjectFromAi({
    required String prompt,
  }) async {
    if (_isAiGeneratingMap) {
      throw const AiServiceException('正在生成导图，请稍候...');
    }
    _isAiGeneratingMap = true;
    _safeNotify();
    try {
      final draft = await _aiService.generateMindMap(
        _aiConfig,
        prompt: prompt,
      );
      final project = _buildProjectFromDraft(draft);
      await flushSave();
      await _persistNewProject(project, switchToIt: true);
      _safeNotify();
      return project;
    } finally {
      _isAiGeneratingMap = false;
      _safeNotify();
    }
  }

  MindMapProject _buildProjectFromDraft(AiDraftNode rootDraft) {
    final now = DateTime.now().toUtc();
    final rootId = 'node_${MindMapController._uuid.v4().substring(0, 8)}';
    final nodes = <String, MindNode>{};

    String addDraft(
      AiDraftNode draft, {
      required String? parentId,
      required int depth,
      String? forcedId,
    }) {
      final id =
          forcedId ?? 'node_${MindMapController._uuid.v4().substring(0, 8)}';
      final childIds = <String>[];
      for (final child in draft.children) {
        final childId = addDraft(
          child,
          parentId: id,
          depth: depth + 1,
        );
        childIds.add(childId);
      }

      // 保持默认样式，让整图自动跟随画布配色方案与彩虹分支着色，后续切换配色也能一键联动
      nodes[id] = MindNode(
        id: id,
        parentId: parentId,
        title: draft.title.isEmpty ? '新主题' : draft.title,
        note: draft.note,
        isTask: depth >= 2 && draft.children.isEmpty ? true : draft.isTask,
        childrenIds: childIds,
        createdAt: now,
        updatedAt: now,
      );
      return id;
    }

    addDraft(rootDraft, parentId: null, depth: 0, forcedId: rootId);
    final projectName = extractPlainFirstLine(rootDraft.title);
    return MindMapProject(
      id: 'proj_${MindMapController._uuid.v4().substring(0, 8)}',
      name: projectName.isEmpty ? 'AI 生成项目' : projectName,
      rootNodeId: rootId,
      nodes: nodes,
      createdAt: now,
      updatedAt: now,
    );
  }

  /// 结合当前上下文，用 AI 将指定节点一键拆解为可执行子任务（一步可撤销）。
  /// 若异步等待期间已切换项目，则自动放弃写入当前项目避免跨项目错插。
  Future<int> decomposeNodeWithAi(
    String nodeId, {
    String? instruction,
  }) async {
    final project = _activeProject;
    final target = project?.nodes[nodeId];
    if (project == null || target == null) return 0;
    final originProjectId = project.id;
    final opKey = MindMapController.chatStorageKey(originProjectId, nodeId);
    if (_aiDecomposingKeys.contains(opKey)) return 0;

    final contextSummary = buildNodeContextSummary(nodeId);
    _aiDecomposingKeys.add(opKey);
    _safeNotify();
    try {
      final drafts = await _aiService.decomposeNode(
        _aiConfig,
        contextSummary: contextSummary,
        nodeTitle: extractPlainFirstLine(target.title),
        instruction: instruction,
      );
      if (_disposed || _activeProject?.id != originProjectId) {
        throw const AiServiceException('已切换项目，本次 AI 拆解结果已自动取消写入');
      }
      return _appendDraftSubtrees(nodeId, drafts);
    } finally {
      _aiDecomposingKeys.remove(opKey);
      _safeNotify();
    }
  }

  /// 将一组 AI 草稿树挂载到指定父节点下，支持单步撤销。
  int _appendDraftSubtrees(
    String parentId,
    List<AiDraftNode> drafts, {
    bool selectInserted = false,
  }) {
    final project = _activeProject;
    final parent = project?.nodes[parentId];
    if (project == null || parent == null || drafts.isEmpty) return 0;

    final now = DateTime.now().toUtc();
    final updatedNodes = Map<String, MindNode>.from(project.nodes);
    final newTopIds = <String>[];

    String insertDraft(AiDraftNode draft, String pid) {
      final id = 'node_${MindMapController._uuid.v4().substring(0, 8)}';
      final childIds = <String>[];
      for (final child in draft.children) {
        childIds.add(insertDraft(child, id));
      }
      updatedNodes[id] = MindNode(
        id: id,
        parentId: pid,
        title: draft.title.isEmpty ? '新子任务' : draft.title,
        note: draft.note,
        isTask: draft.isTask,
        childrenIds: childIds,
        createdAt: now,
        updatedAt: now,
      );
      return id;
    }

    for (final draft in drafts) {
      if (draft.title.trim().isEmpty) continue;
      newTopIds.add(insertDraft(draft, parentId));
    }
    if (newTopIds.isEmpty) return 0;

    updatedNodes[parentId] = parent.copyWith(
      isCollapsed: false,
      childrenIds: <String>[...parent.childrenIds, ...newTopIds],
      updatedAt: now,
    );

    _commitMutation(
      project.copyWith(nodes: updatedNodes, updatedAt: now),
    );
    if (selectInserted) {
      setSelectedNodes(newTopIds.toSet(), primaryId: newTopIds.first);
    }
    return newTopIds.length;
  }

  /// 将 AI 对话中的某条回复一键提取为指定节点的子节点（一步可撤销）。
  int convertAiReplyToChildNodes(
    String parentNodeId,
    String replyContent, {
    bool asTasks = false,
  }) {
    final drafts = extractChildDraftsFromReply(
      replyContent,
      defaultIsTask: asTasks,
    );
    return _appendDraftSubtrees(parentNodeId, drafts);
  }

  /// 懒加载某个节点的独立 AI 对话历史（按 `<projectId>__<nodeId>` 隔离存储）。
  Future<List<ChatMessage>> ensureNodeChatLoaded(String nodeId) async {
    final project = _activeProject;
    if (project == null) return const <ChatMessage>[];
    final originProjectId = project.id;
    final chatKey = MindMapController.chatStorageKey(originProjectId, nodeId);
    if (_loadedChatKeys.contains(chatKey)) {
      return List<ChatMessage>.unmodifiable(
        _nodeChats[chatKey] ?? const <ChatMessage>[],
      );
    }
    _loadedChatKeys.add(chatKey);
    try {
      var history = await _storage.loadNodeChat(chatKey);
      // 向后兼容旧版按 nodeId 单独保存的非 root 节点聊天文件
      if (history == null && nodeId != 'root') {
        history = await _storage.loadNodeChat(nodeId);
      }
      if (_disposed || _activeProject?.id != originProjectId) {
        _loadedChatKeys.remove(chatKey);
        return const <ChatMessage>[];
      }
      if (history != null && history.messages.isNotEmpty) {
        _nodeChats[chatKey] = List<ChatMessage>.from(history.messages);
        _safeNotify();
      } else {
        _nodeChats.putIfAbsent(chatKey, () => <ChatMessage>[]);
      }
    } catch (_) {
      _nodeChats.putIfAbsent(chatKey, () => <ChatMessage>[]);
    }
    return List<ChatMessage>.unmodifiable(
      _nodeChats[chatKey] ?? const <ChatMessage>[],
    );
  }

  /// 在指定节点下发送一条 AI 对话消息并落盘保存（跨项目隔离，异步期间切换项目也不会串写）。
  Future<ChatMessage> sendNodeChatMessage(
    String nodeId,
    String userText,
  ) async {
    final cleaned = userText.trim();
    if (cleaned.isEmpty) {
      throw const AiServiceException('请输入想讨论的问题');
    }
    final project = _activeProject;
    if (project == null) {
      throw const AiServiceException('当前没有打开的导图项目');
    }
    final originProjectId = project.id;
    final chatKey = MindMapController.chatStorageKey(originProjectId, nodeId);
    if (_aiChatSendingKeys.contains(chatKey)) {
      throw const AiServiceException('AI 正在思考上一条回复，请稍候');
    }
    await ensureNodeChatLoaded(nodeId);
    if (_disposed || _activeProject?.id != originProjectId) {
      throw const AiServiceException('已切换项目，请在新项目中重新发送');
    }

    final priorHistory = List<ChatMessage>.from(
      _nodeChats[chatKey] ?? const <ChatMessage>[],
    );
    final userMsg = ChatMessage(
      id: 'msg_${MindMapController._uuid.v4().substring(0, 8)}',
      role: 'user',
      content: cleaned,
      createdAt: DateTime.now().toUtc(),
    );

    _nodeChats[chatKey] = <ChatMessage>[...priorHistory, userMsg];
    _aiChatSendingKeys.add(chatKey);
    _safeNotify();

    try {
      final replyText = await _aiService.chatWithNode(
        _aiConfig,
        contextSummary: buildNodeContextSummary(nodeId),
        history: priorHistory,
        userMessage: cleaned,
      );
      final assistantMsg = ChatMessage(
        id: 'msg_${MindMapController._uuid.v4().substring(0, 8)}',
        role: 'assistant',
        content: replyText,
        createdAt: DateTime.now().toUtc(),
      );
      final updatedList = <ChatMessage>[
        ...priorHistory,
        userMsg,
        assistantMsg,
      ];
      // 无论用户是否已切走项目，始终写回到原项目专属的 chatKey，绝不污染新项目
      await _storage.saveNodeChat(
        NodeChatHistory(
          nodeId: chatKey,
          messages: updatedList,
          updatedAt: DateTime.now().toUtc(),
        ),
      );
      if (!_disposed && _activeProject?.id == originProjectId) {
        _nodeChats[chatKey] = updatedList;
      }
      return assistantMsg;
    } catch (_) {
      if (!_disposed && _activeProject?.id == originProjectId) {
        _nodeChats[chatKey] = priorHistory;
      }
      rethrow;
    } finally {
      _aiChatSendingKeys.remove(chatKey);
      _safeNotify();
    }
  }

  /// 清空某个节点的 AI 对话记录并移除存储文件。
  Future<void> clearNodeChat(String nodeId) async {
    final project = _activeProject;
    if (project == null) return;
    final chatKey = MindMapController.chatStorageKey(project.id, nodeId);
    _nodeChats[chatKey] = <ChatMessage>[];
    _loadedChatKeys.add(chatKey);
    _safeNotify();
    try {
      await _storage.deleteNodeChat(chatKey);
    } catch (_) {
      // 忽略落盘失败
    }
  }

  /// 汇总所有本地项目中标记了「核心交付物 ★」的节点（当前活动项目直接读取内存最新状态）。
  Future<List<DeliverableSummaryItem>> loadAllProjectsDeliverables() async {
    final result = <DeliverableSummaryItem>[];
    final seenProjectIds = <String>{};

    void collectFromProject(MindMapProject project) {
      if (!seenProjectIds.add(project.id)) return;
      for (final node in project.nodes.values) {
        if (!node.isDeliverable) continue;
        final pathTitles = <String>[];
        var cursor = node;
        var guard = 0;
        while (guard++ < 32) {
          pathTitles.insert(0, extractPlainFirstLine(cursor.title));
          final pid = cursor.parentId;
          if (pid == null) break;
          final parent = project.nodes[pid];
          if (parent == null) break;
          cursor = parent;
        }
        result.add(
          DeliverableSummaryItem(
            projectId: project.id,
            projectName: project.name,
            projectProps: project.customProps,
            nodeId: node.id,
            nodeTitle: extractPlainFirstLine(node.title),
            pathTitles: pathTitles,
            note: node.note,
            isTask: node.isTask,
            isDone: node.isDone,
            dueDate: node.dueDate,
            customProps: node.customProps,
            attachments: node.attachments,
            updatedAt: node.updatedAt,
          ),
        );
      }
    }

    if (_activeProject != null) {
      collectFromProject(_activeProject!);
    }
    for (final summary in _index.projects) {
      if (seenProjectIds.contains(summary.id)) continue;
      final cached = _nonActiveDeliverablesCache[summary.id];
      if (cached != null && cached.updatedAt == summary.updatedAt) {
        seenProjectIds.add(summary.id);
        result.addAll(cached.items);
        continue;
      }
      final loaded = await _storage.loadProject(summary.id);
      if (loaded != null) {
        final beforeLen = result.length;
        collectFromProject(loaded);
        _nonActiveDeliverablesCache[summary.id] = (
          updatedAt: summary.updatedAt,
          items: List<DeliverableSummaryItem>.unmodifiable(
            result.sublist(beforeLen),
          ),
        );
      }
    }

    result.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return result;
  }

  /// 将选中的跨项目核心交付物整理成结构化 Markdown 摘要（无须 API Key 即可一键导出/复制）。
  String buildDeliverablesMarkdownDigest(List<DeliverableSummaryItem> items) {
    if (items.isEmpty) return '';
    final byProject = <String, List<DeliverableSummaryItem>>{};
    for (final item in items) {
      byProject.putIfAbsent(item.projectName, () => <DeliverableSummaryItem>[])
          .add(item);
    }

    final buffer = StringBuffer()
      ..writeln('# 跨项目核心交付物汇总')
      ..writeln();

    for (final entry in byProject.entries) {
      final first = entry.value.first;
      buffer.writeln('## ${entry.key}');
      if (first.projectProps.isNotEmpty) {
        final props = first.projectProps.entries
            .map((e) => '${e.key}：${e.value}')
            .join(' | ');
        buffer.writeln('> 项目属性：$props');
      }
      buffer.writeln();
      for (final item in entry.value) {
        final statusTag = item.isTask
            ? (item.isDone ? '[已完成] ' : '[进行中] ')
            : '';
        buffer.writeln('- ★ $statusTag**${item.nodeTitle}**');
        if (item.pathTitles.length > 1) {
          buffer.writeln('  - 路径：${item.pathTitles.join(' > ')}');
        }
        if (item.dueDate != null && item.dueDate!.trim().isNotEmpty) {
          buffer.writeln('  - 节点日期：${item.dueDate!.trim()}');
        }
        if (item.customProps.isNotEmpty) {
          final kv = item.customProps.entries
              .map((e) => '${e.key}: ${e.value}')
              .join('；');
          buffer.writeln('  - 自定义属性：$kv');
        }
        if (item.note.trim().isNotEmpty) {
          final clipped = item.note.trim().replaceAll('\n', ' ');
          buffer.writeln('  - 备注：$clipped');
        }
        if (item.attachments.isNotEmpty) {
          final names = item.attachments.map((a) => a.name).join('、');
          buffer.writeln('  - 交付证据：$names');
        }
      }
      buffer.writeln();
    }
    return buffer.toString().trim();
  }

  /// 调用内置 AI，将选中的跨项目核心交付物提炼为结构化 STAR 复盘或简历亮点。
  Future<String> generateDeliverablesStarSummary({
    required List<DeliverableSummaryItem> items,
    required String styleLabel,
    String? customFocus,
  }) async {
    final digest = buildDeliverablesMarkdownDigest(items);
    if (digest.isEmpty) {
      throw const AiServiceException('请至少选择 1 个核心交付物');
    }
    return _aiService.generateStarSummary(
      _aiConfig,
      deliverablesContext: digest,
      styleLabel: styleLabel,
      customFocus: customFocus,
    );
  }
}
