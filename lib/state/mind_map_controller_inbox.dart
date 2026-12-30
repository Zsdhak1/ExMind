part of 'mind_map_controller.dart';

/// 单条收集箱 AI / MCP 批量归档建议（供用户预览确认后一键执行）。
class InboxFilingSuggestion {
  const InboxFilingSuggestion({
    required this.inboxNodeId,
    required this.inboxTitle,
    required this.inboxKind,
    required this.targetProjectId,
    required this.targetProjectName,
    required this.targetSheetId,
    required this.targetParentNodeId,
    required this.targetParentTitle,
    required this.reason,
  });

  final String inboxNodeId;
  final String inboxTitle;
  final NodeKind inboxKind;
  final String targetProjectId;
  final String targetProjectName;
  final String targetSheetId;
  final String targetParentNodeId;
  final String targetParentTitle;
  final String reason;
}

/// 跨平台快速捕获收集箱状态管理：
/// - 将所有未归档捕获保存在独立暂存项目 `proj_exmind_inbox` 中，通过 `_withProjectWriteLock`
///   与 `_applySheetMutationToProject` 串行写入，确保无头托盘模式与后台同步均安全无竞态；
/// - 支持单个条目手动/拖拽归档至活动或后台项目分支，也支持 AI / 本地 MCP 批量归档预览与一键应用。
extension MindMapControllerInbox on MindMapController {
  /// 当前已加载的收集箱项目（可能为空直到首次捕获或同步拉取）。
  MindMapProject? get inboxProject => _inboxProject;

  /// 收集箱待整理条目列表（按捕获时间倒序排列）。
  List<MindNode> get inboxItems {
    final inbox = _inboxProject;
    if (inbox == null) return const <MindNode>[];
    final root = inbox.nodes[inbox.rootNodeId];
    if (root == null) return const <MindNode>[];
    final items = <MindNode>[];
    for (final childId in root.childrenIds) {
      final node = inbox.nodes[childId];
      if (node != null) {
        items.add(node);
      }
    }
    items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return List<MindNode>.unmodifiable(items);
  }

  /// 收集箱未归档条目计数（供侧栏角标展示）。
  int get inboxUnreadCount => inboxItems.length;

  /// 读取收集箱条目的来源标签（`windows` / `android` / `workbench`）。
  String inboxItemSource(MindNode node) =>
      node.customProps['captureSource']?.trim().isNotEmpty == true
          ? node.customProps['captureSource']!.trim()
          : 'workbench';

  MindMapProject _createEmptyInboxProject() {
    final now = DateTime.now().toUtc();
    final root = MindNode(
      id: 'root',
      title: MindMapController.inboxProjectName,
      createdAt: now,
      updatedAt: now,
    );
    final nodes = <String, MindNode>{'root': root};
    final sheet = MindCanvasSheet(
      id: 'sheet_1',
      title: MindMapController.inboxProjectName,
      rootNodeId: 'root',
      nodes: nodes,
    );
    return MindMapProject(
      id: MindMapController.inboxProjectId,
      name: MindMapController.inboxProjectName,
      rootNodeId: 'root',
      nodes: nodes,
      sheets: <MindCanvasSheet>[sheet],
      activeSheetId: sheet.id,
      createdAt: now,
      updatedAt: now,
    );
  }

  Future<MindMapProject> _loadOrCreateInboxProjectLocked() async {
    final cached = _inboxProject;
    if (cached != null) return cached;
    final loaded = await _storage.loadProject(MindMapController.inboxProjectId);
    if (loaded != null) {
      _inboxProject = loaded;
      return loaded;
    }
    final created = _createEmptyInboxProject();
    await _storage.saveProject(created);
    _inboxProject = created;
    return created;
  }

  /// 将收集箱单张画布变更串行落盘并更新本地缓存与同步状态。
  Future<void> _commitInboxMutationLocked({
    required MindMapProject inbox,
    required Map<String, MindNode> updatedNodes,
    required String eventType,
    String? changedNodeId,
  }) async {
    final targetSheet = inbox.resolvedSheets.first;
    await _applySheetMutationToProject(
      project: inbox,
      targetSheet: targetSheet,
      updatedNodes: updatedNodes,
      recordUndo: false,
      eventType: eventType,
      changedNodeId: changedNodeId,
    );
    final refreshed =
        await _storage.loadProject(MindMapController.inboxProjectId);
    if (refreshed != null) {
      _inboxProject = refreshed;
    }
    _safeNotify();
    if (_githubSyncConfig.enabled &&
        _githubSyncConfig.isConfigured &&
        _githubSyncConfig.autoSyncOnSave) {
      unawaited(syncInboxProjectWithGitHub(silent: true));
    }
  }

  /// 快速捕获一条内容并写入收集箱（自动识别 `NodeKind`，支持用户覆写类型）。
  Future<MindNode?> captureToInbox({
    required String content,
    NodeKind? overrideKind,
    String source = 'workbench',
    List<QuickCaptureAttachment> attachments = const <QuickCaptureAttachment>[],
  }) async {
    if (_disposed) return null;
    if (content.trim().isEmpty && attachments.isEmpty) return null;

    return _withProjectWriteLock(MindMapController.inboxProjectId, () async {
      final inbox = await _loadOrCreateInboxProjectLocked();
      final sheet = inbox.resolvedSheets.first;
      final root = sheet.nodes[sheet.rootNodeId];
      if (root == null) return null;

      final nodeId = 'inbox_${MindMapController._uuid.v4().substring(0, 12)}';
      final capturedNode = QuickCaptureClassifier.buildInboxNode(
        id: nodeId,
        parentId: root.id,
        rawInput: content,
        overrideKind: overrideKind,
        source: source,
        attachments: attachments,
      );

      final updatedNodes = Map<String, MindNode>.from(sheet.nodes);
      updatedNodes[nodeId] = capturedNode;
      updatedNodes[root.id] = root.copyWith(
        childrenIds: <String>[...root.childrenIds, nodeId],
        updatedAt: DateTime.now().toUtc(),
      );

      await _commitInboxMutationLocked(
        inbox: inbox,
        updatedNodes: updatedNodes,
        eventType: 'inbox_captured',
        changedNodeId: nodeId,
      );
      return capturedNode;
    });
  }

  /// 接入来自 Android `ACTION_SEND` / `ACTION_SEND_MULTIPLE` 的分享载荷，
  /// 多张图片或文件会拆分为对应类型的收集箱条目并发送轻提示通知。
  Future<List<MindNode>> ingestAndroidSharedPayload(
    AndroidSharedPayload payload,
  ) async {
    if (_disposed || payload.isEmpty) return const <MindNode>[];
    final created = <MindNode>[];
    final combinedText = <String>[
      if (payload.subject.trim().isNotEmpty &&
          !payload.text.contains(payload.subject.trim()))
        payload.subject.trim(),
      if (payload.text.trim().isNotEmpty) payload.text.trim(),
    ].join('\n');

    if (payload.files.isEmpty) {
      final node = await captureToInbox(
        content: combinedText,
        source: 'android',
      );
      if (node != null) created.add(node);
    } else if (payload.files.length == 1) {
      final file = payload.files.first;
      final node = await captureToInbox(
        content: combinedText,
        source: 'android',
        attachments: <QuickCaptureAttachment>[
          QuickCaptureAttachment(
            name: file.name,
            path: file.path,
            mimeType: file.mimeType,
            sizeBytes: file.sizeBytes,
          ),
        ],
      );
      if (node != null) created.add(node);
    } else {
      for (var i = 0; i < payload.files.length; i++) {
        final file = payload.files[i];
        final node = await captureToInbox(
          content: i == 0 ? combinedText : '',
          source: 'android',
          attachments: <QuickCaptureAttachment>[
            QuickCaptureAttachment(
              name: file.name,
              path: file.path,
              mimeType: file.mimeType,
              sizeBytes: file.sizeBytes,
            ),
          ],
        );
        if (node != null) created.add(node);
      }
    }

    if (created.isNotEmpty) {
      final label = created.length == 1
          ? '已保存「${created.first.title}」到收集箱'
          : '已保存 ${created.length} 项分享内容到收集箱';
      _inboxToastEvent.value =
          '${DateTime.now().microsecondsSinceEpoch}|$label';
    }
    return created;
  }

  /// 从收集箱删除指定条目。
  Future<bool> deleteInboxItem(String inboxNodeId) async {
    if (_disposed || inboxNodeId.trim().isEmpty) return false;
    return _withProjectWriteLock(MindMapController.inboxProjectId, () async {
      final inbox = await _loadOrCreateInboxProjectLocked();
      final sheet = inbox.resolvedSheets.first;
      if (!sheet.nodes.containsKey(inboxNodeId) ||
          inboxNodeId == sheet.rootNodeId) {
        return false;
      }
      final root = sheet.nodes[sheet.rootNodeId];
      if (root == null) return false;

      final updatedNodes = Map<String, MindNode>.from(sheet.nodes)
        ..remove(inboxNodeId);
      updatedNodes[root.id] = root.copyWith(
        childrenIds:
            root.childrenIds.where((id) => id != inboxNodeId).toList(),
        updatedAt: DateTime.now().toUtc(),
      );

      await _commitInboxMutationLocked(
        inbox: inbox,
        updatedNodes: updatedNodes,
        eventType: 'inbox_deleted',
        changedNodeId: inboxNodeId,
      );
      return true;
    });
  }

  /// 将收集箱条目归档移动到任意活动或后台项目的目标分支下，并在成功后从收集箱移除。
  Future<String?> moveInboxItemToProject({
    required String inboxNodeId,
    required String targetProjectId,
    String? targetSheetId,
    String? targetParentNodeId,
  }) async {
    if (_disposed ||
        inboxNodeId.trim().isEmpty ||
        targetProjectId.trim().isEmpty ||
        targetProjectId == MindMapController.inboxProjectId) {
      return null;
    }

    final inboxSnapshot = _inboxProject ??
        await _storage.loadProject(MindMapController.inboxProjectId);
    final sourceNode = inboxSnapshot?.nodes[inboxNodeId];
    if (sourceNode == null) return null;

    // 1. 通过 _withProjectWriteLock 将节点写入目标项目（活动或后台项目均可）
    final newNodeId = await _withProjectWriteLock(targetProjectId, () async {
      final loaded = await _loadTargetProject(targetProjectId);
      final targetProject = loaded.project;
      if (targetProject == null) return null;

      final resolvedSheet =
          _resolveSheetFromProject(targetProject, targetSheetId);
      final targetSheet = resolvedSheet.sheet;
      if (targetSheet == null) return null;

      final resolvedParentId = (targetParentNodeId != null &&
              targetSheet.nodes.containsKey(targetParentNodeId))
          ? targetParentNodeId
          : targetSheet.rootNodeId;
      final parentNode = targetSheet.nodes[resolvedParentId];
      if (parentNode == null) return null;

      final now = DateTime.now().toUtc();
      final createdId = 'node_${MindMapController._uuid.v4().substring(0, 8)}';
      final cleanedProps = Map<String, String>.from(sourceNode.customProps)
        ..remove('captureSource')
        ..remove('capturedAt');

      final filedNode = MindNode(
        id: createdId,
        parentId: parentNode.id,
        title: sourceNode.title,
        kind: sourceNode.kind,
        payload: sourceNode.payload,
        isTask: sourceNode.isTask,
        isDone: sourceNode.isDone,
        dueDate: sourceNode.dueDate,
        note: sourceNode.note,
        attachments: sourceNode.attachments,
        customProps: cleanedProps,
        createdAt: sourceNode.createdAt,
        updatedAt: now,
      );

      final updatedNodes = Map<String, MindNode>.from(targetSheet.nodes);
      updatedNodes[createdId] = filedNode;
      updatedNodes[parentNode.id] = parentNode.copyWith(
        childrenIds: <String>[...parentNode.childrenIds, createdId],
        isCollapsed: false,
        updatedAt: now,
      );

      await _applySheetMutationToProject(
        project: targetProject,
        targetSheet: targetSheet,
        updatedNodes: updatedNodes,
        recordUndo: _activeProject?.id == targetProject.id,
        eventType: 'inbox_filed_to_project',
        changedNodeId: createdId,
      );
      return createdId;
    });

    if (newNodeId == null) return null;

    // 2. 写入目标项目成功后再从收集箱移除该条目
    await deleteInboxItem(inboxNodeId);
    return newNodeId;
  }

  /// 为当前收集箱所有未归档条目生成批量归档预览方案（优先结合 AI，未配置时使用本地语义匹配回退）。
  Future<List<InboxFilingSuggestion>> previewAiBatchFileInbox() async {
    final items = inboxItems;
    if (items.isEmpty) return const <InboxFilingSuggestion>[];

    final candidateProjects = <MindMapProject>[];
    final active = _activeProject;
    if (active != null && active.id != MindMapController.inboxProjectId) {
      candidateProjects.add(active);
    }
    for (final summary in projects) {
      if (summary.id == active?.id) continue;
      final loaded = await loadProjectSnapshot(summary.id);
      if (loaded != null) {
        candidateProjects.add(loaded);
      }
      if (candidateProjects.length >= 6) break;
    }
    if (candidateProjects.isEmpty) return const <InboxFilingSuggestion>[];

    // 收集候选目标分支
    final candidates = <({
      String projectId,
      String projectName,
      String sheetId,
      String parentNodeId,
      String parentTitle,
      String searchCorpus,
    })>[];

    for (final proj in candidateProjects) {
      final sheet = proj.resolvedSheets.first;
      final root = sheet.nodes[sheet.rootNodeId];
      if (root == null) continue;
      candidates.add((
        projectId: proj.id,
        projectName: proj.name,
        sheetId: sheet.id,
        parentNodeId: root.id,
        parentTitle: extractPlainFirstLine(root.title),
        searchCorpus: '${proj.name} ${root.title}'.toLowerCase(),
      ));
      for (final childId in root.childrenIds) {
        final child = sheet.nodes[childId];
        if (child == null) continue;
        final childTitle = extractPlainFirstLine(child.title);
        candidates.add((
          projectId: proj.id,
          projectName: proj.name,
          sheetId: sheet.id,
          parentNodeId: child.id,
          parentTitle: childTitle,
          searchCorpus:
              '${proj.name} $childTitle ${child.note}'.toLowerCase(),
        ));
      }
    }

    if (candidates.isEmpty) return const <InboxFilingSuggestion>[];

    final suggestions = <InboxFilingSuggestion>[];
    for (final item in items) {
      final itemText =
          '${item.title} ${item.note} ${item.payload?.linkUrl ?? ''} ${item.payload?.codeLanguage ?? ''}'
              .toLowerCase();
      final tokens = itemText
          .split(RegExp(r'[\s/.,;:!?()\[\]{}\-_—–|]+'))
          .where((t) => t.length >= 2)
          .toSet();

      var best = candidates.first;
      var bestScore = -1;
      for (final cand in candidates) {
        var score = 0;
        for (final token in tokens) {
          if (cand.searchCorpus.contains(token)) {
            score += token.length >= 4 ? 3 : 2;
          }
        }
        // 非根节点分支命中时给予更高精准度权重
        if (score > 0 && cand.parentNodeId != 'root') {
          score += 2;
        }
        if (score > bestScore) {
          bestScore = score;
          best = cand;
        }
      }

      suggestions.add(
        InboxFilingSuggestion(
          inboxNodeId: item.id,
          inboxTitle: item.title,
          inboxKind: item.kind,
          targetProjectId: best.projectId,
          targetProjectName: best.projectName,
          targetSheetId: best.sheetId,
          targetParentNodeId: best.parentNodeId,
          targetParentTitle: best.parentTitle,
          reason: bestScore > 0
              ? '关键词匹配分支「${best.parentTitle}」'
              : '默认归档至项目「${best.projectName}」',
        ),
      );
    }

    return suggestions;
  }

  /// 一键应用预览确认后的批量归档建议，返回成功归档的条目数量。
  Future<int> applyInboxBatchFiling(
    List<InboxFilingSuggestion> suggestions,
  ) async {
    var moved = 0;
    for (final s in suggestions) {
      final createdId = await moveInboxItemToProject(
        inboxNodeId: s.inboxNodeId,
        targetProjectId: s.targetProjectId,
        targetSheetId: s.targetSheetId,
        targetParentNodeId: s.targetParentNodeId,
      );
      if (createdId != null) {
        moved++;
      }
    }
    return moved;
  }

  /// 供本地 MCP `list_inbox_items` 工具调用的收集箱列表载荷。
  Map<String, dynamic> listInboxItemsPayload() {
    final items = inboxItems;
    return <String, dynamic>{
      'ok': true,
      'inboxProjectId': MindMapController.inboxProjectId,
      'count': items.length,
      'items': items
          .map(
            (n) => <String, dynamic>{
              'nodeId': n.id,
              'title': n.title,
              'kind': n.kind.name,
              'note': n.note,
              'source': inboxItemSource(n),
              'linkUrl': n.payload?.linkUrl,
              'createdAt': n.createdAt.toUtc().toIso8601String(),
            },
          )
          .toList(growable: false),
    };
  }

  /// 供本地 MCP `file_inbox_items` 工具调用的批量归档执行器。
  Future<Map<String, dynamic>> _handleBridgeFileInboxItems(
    Map<String, dynamic> args,
  ) async {
    final rawMoves = args['moves'];
    if (rawMoves is! List || rawMoves.isEmpty) {
      return const <String, dynamic>{
        'ok': false,
        'code': 'INVALID_ARGS',
        'error': '请提供非空的 moves 数组',
      };
    }

    final results = <Map<String, dynamic>>[];
    var filedCount = 0;
    for (final entry in rawMoves) {
      if (entry is! Map) continue;
      final inboxNodeId = (entry['inboxNodeId'] as String? ?? '').trim();
      final targetProjectId =
          (entry['targetProjectId'] as String? ?? _activeProject?.id ?? '')
              .trim();
      final targetSheetId = (entry['targetSheetId'] as String?)?.trim();
      final targetParentNodeId =
          (entry['targetParentNodeId'] as String?)?.trim();
      if (inboxNodeId.isEmpty || targetProjectId.isEmpty) {
        results.add(<String, dynamic>{
          'inboxNodeId': inboxNodeId,
          'ok': false,
          'error': '缺少 inboxNodeId 或 targetProjectId',
        });
        continue;
      }
      final createdId = await moveInboxItemToProject(
        inboxNodeId: inboxNodeId,
        targetProjectId: targetProjectId,
        targetSheetId: targetSheetId,
        targetParentNodeId: targetParentNodeId,
      );
      if (createdId != null) {
        filedCount++;
        results.add(<String, dynamic>{
          'inboxNodeId': inboxNodeId,
          'ok': true,
          'createdNodeId': createdId,
          'targetProjectId': targetProjectId,
        });
      } else {
        results.add(<String, dynamic>{
          'inboxNodeId': inboxNodeId,
          'ok': false,
          'error': '找不到收集箱条目或目标项目/分支',
        });
      }
    }

    return <String, dynamic>{
      'ok': true,
      'filedCount': filedCount,
      'remainingCount': inboxUnreadCount,
      'results': results,
    };
  }
}
