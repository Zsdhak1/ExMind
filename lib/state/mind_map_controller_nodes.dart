part of 'mind_map_controller.dart';

/// 节点类型转换预演结果（纯函数计算，不修改当前项目状态）。
class NodeKindConversionPreview {
  const NodeKindConversionPreview({
    required this.node,
    required this.impactSummary,
    this.usesPlaceholder = false,
  });

  final MindNode node;
  final String impactSummary;
  final bool usesPlaceholder;
}

/// 纯内存推演节点转换为目标类型后的结果与影响说明（供画廊实时预览与真实转换共用）。
NodeKindConversionPreview previewConvertNodeKind(
  MindNode node,
  NodeKind targetKind, {
  bool generateFreshIds = false,
}) {
  if (node.kind == targetKind) {
    return NodeKindConversionPreview(
      node: node,
      impactSummary: '',
    );
  }

  final oldPayload = node.payload;
  var nextTitle = node.title;
  var nextNote = node.note;
  var nextAttachments = List<AttachmentRef>.from(node.attachments);
  NodePayload? nextPayload;
  String? settlementNote;
  var usesPlaceholder = false;

  void appendNoteBlock(String block) {
    final trimmed = block.trim();
    if (trimmed.isEmpty) return;
    if (nextNote.trim().isEmpty) {
      nextNote = trimmed;
    } else if (!nextNote.contains(trimmed)) {
      nextNote = '${nextNote.trimRight()}\n\n$trimmed';
    }
  }

  // 1. 先把旧类型的特有数据无损沉降，防止切换类型时丢数据
  if (node.kind == NodeKind.checklist &&
      targetKind != NodeKind.checklist &&
      oldPayload != null &&
      oldPayload.checklistItems.isNotEmpty) {
    final lines = oldPayload.checklistItems
        .map((e) => '- [${e.isDone ? 'x' : ' '}] ${e.text}')
        .join('\n');
    appendNoteBlock(lines);
    settlementNote = '原清单已保留至备注';
  } else if (node.kind == NodeKind.code &&
      targetKind != NodeKind.code &&
      (oldPayload?.codeContent?.trim().isNotEmpty ?? false)) {
    final lang = oldPayload?.codeLanguage?.trim() ?? '';
    appendNoteBlock('```$lang\n${oldPayload!.codeContent!}\n```');
    settlementNote = '原代码已保留至备注';
  } else if (node.kind == NodeKind.link &&
      targetKind != NodeKind.link &&
      (oldPayload?.linkUrl?.trim().isNotEmpty ?? false)) {
    appendNoteBlock(oldPayload!.linkUrl!.trim());
    settlementNote = '原链接已保留至备注';
  } else if (node.kind == NodeKind.file &&
      targetKind != NodeKind.file &&
      oldPayload?.fileRef != null) {
    final ref = oldPayload!.fileRef!;
    if (!nextAttachments.any((a) => a.id == ref.id || a.localPath == ref.localPath)) {
      nextAttachments.add(ref);
    }
    settlementNote = '原文件已保留至附件';
  } else if (node.kind == NodeKind.image &&
      targetKind != NodeKind.image &&
      oldPayload?.effectiveImageLocalPath != null) {
    final path = oldPayload!.effectiveImageLocalPath!;
    if (!nextAttachments.any((a) => a.localPath == path)) {
      nextAttachments.add(
        AttachmentRef(
          id: generateFreshIds
              ? 'att_${MindMapController._uuid.v4().substring(0, 8)}'
              : 'preview_att',
          name: node.title,
          localPath: path,
          webFallbackUrl: oldPayload.imageWebUrl,
        ),
      );
    }
    settlementNote = '原图片已保留至附件';
  } else if (node.kind == NodeKind.metric &&
      targetKind != NodeKind.metric &&
      (oldPayload?.metricValue?.trim().isNotEmpty ?? false)) {
    final summary =
        '指标：${oldPayload!.metricValue}${oldPayload.metricUnit ?? ''}'
        '${(oldPayload.metricTarget?.isNotEmpty ?? false) ? ' / 目标 ${oldPayload.metricTarget}' : ''}';
    appendNoteBlock(summary);
    settlementNote = '原指标已保留至备注';
  }

  // 2. 按目标类型做语义提取构造新载荷
  String targetSummary;
  switch (targetKind) {
    case NodeKind.topic:
      nextPayload = null;
      targetSummary = '还原为普通主题';
    case NodeKind.checklist:
      final lines = <String>[
        ...node.title.replaceAll('\r\n', '\n').split('\n'),
        ...node.note.replaceAll('\r\n', '\n').split('\n'),
      ].map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
      final bulletReg = RegExp(r'^(?:[-*+]\s*(?:\[([ xX])\]\s*)?|\d+\.\s*)');
      final items = <NodeChecklistItem>[];
      if (lines.length > 1) {
        nextTitle = lines.first.replaceFirst(bulletReg, '').trim();
        for (var i = 1; i < lines.length; i++) {
          final raw = lines[i];
          final m = bulletReg.firstMatch(raw);
          final done = (m?.group(1)?.toLowerCase() == 'x');
          final clean = raw.replaceFirst(bulletReg, '').trim();
          if (clean.isNotEmpty) {
            items.add(
              NodeChecklistItem(
                id: generateFreshIds
                    ? 'c_${i}_${MindMapController._uuid.v4().substring(0, 4)}'
                    : 'preview_c_$i',
                text: clean,
                isDone: done,
              ),
            );
          }
        }
      }
      if (items.isEmpty) {
        items.add(
          NodeChecklistItem(
            id: generateFreshIds ? 'c_1' : 'preview_c_1',
            text: extractPlainFirstLine(node.title),
            isDone: node.isDone,
          ),
        );
      }
      nextPayload = NodePayload(checklistItems: items);
      targetSummary = '提取 ${items.length} 项清单';
    case NodeKind.code:
      final combined = '${node.title}\n${node.note}';
      final fence = RegExp(r'```([a-zA-Z0-9_+-]*)\n([\s\S]*?)```')
          .firstMatch(combined);
      final lang = (fence?.group(1)?.trim().isNotEmpty ?? false)
          ? fence!.group(1)!.trim()
          : 'text';
      nextPayload = NodePayload(
        codeLanguage: lang,
        codeContent: fence?.group(2)?.trim() ??
            (node.note.trim().isNotEmpty ? node.note.trim() : node.title),
        displayWidth: 276,
      );
      nextTitle = extractPlainFirstLine(node.title);
      targetSummary = '转为 ${lang.toUpperCase()} 代码';
    case NodeKind.link:
      final urlMatch = RegExp(r'https?://[^\s<>")]+')
          .firstMatch('${node.title}\n${node.note}');
      final foundUrl = urlMatch?.group(0) ?? '';
      final host = Uri.tryParse(foundUrl)?.host ?? '';
      nextPayload = NodePayload(
        linkUrl: foundUrl,
        linkDomain: host.isEmpty ? null : host,
        linkDescription: node.note.trim().isEmpty ? null : node.note.trim(),
      );
      if (nextTitle.trim() == foundUrl && host.isNotEmpty) {
        nextTitle = host;
      }
      if (foundUrl.isNotEmpty) {
        targetSummary = '提取 ${host.isNotEmpty ? host : foundUrl}';
      } else {
        targetSummary = '未检测到网址，可转换后补充';
        usesPlaceholder = true;
      }
    case NodeKind.metric:
      final numMatch = RegExp(r'-?\d+(?:\.\d+)?').firstMatch(node.title);
      final val = numMatch?.group(0) ?? '0';
      final unit = node.title.contains('%') ? '%' : '';
      nextPayload = NodePayload(
        metricValue: val,
        metricUnit: unit,
        metricProgress: node.isDone ? 1.0 : 0.0,
      );
      targetSummary = '提取数值 $val$unit';
    case NodeKind.callout:
      nextPayload = NodePayload(calloutTone: 'decision');
      targetSummary = '转为决策标注';
    case NodeKind.file:
      final hasExistingAttachment = nextAttachments.isNotEmpty;
      final promoted = hasExistingAttachment
          ? nextAttachments.first
          : AttachmentRef(
              id: generateFreshIds
                  ? 'file_${MindMapController._uuid.v4().substring(0, 6)}'
                  : 'preview_file',
              name: extractPlainFirstLine(node.title),
            );
      nextPayload = NodePayload(
        fileRef: promoted,
        fileDisplayMode: FileNodeDisplayMode.badgeCard,
      );
      nextTitle = promoted.name;
      if (hasExistingAttachment) {
        targetSummary = '升格附件「${promoted.name}」';
      } else {
        targetSummary = '无附件，生成文件占位';
        usesPlaceholder = true;
      }
    case NodeKind.image:
      final imgAtt = nextAttachments.firstWhere(
        (a) => (a.mimeType ?? '').startsWith('image/'),
        orElse: () => nextAttachments.isNotEmpty
            ? nextAttachments.first
            : AttachmentRef(id: node.id, name: node.title),
      );
      final hasImageMedia = nextAttachments.isNotEmpty &&
          ((imgAtt.localPath?.trim().isNotEmpty ?? false) ||
              (imgAtt.webFallbackUrl?.trim().isNotEmpty ?? false));
      nextPayload = NodePayload(
        imageLocalPath: imgAtt.localPath,
        imageWebUrl: imgAtt.webFallbackUrl,
        displayWidth: 248,
      );
      if (hasImageMedia) {
        targetSummary = '升格图片附件';
      } else {
        targetSummary = '无图片附件，生成占位图';
        usesPlaceholder = true;
      }
  }

  final previewNode = node.copyWith(
    title: nextTitle,
    kind: targetKind,
    payload: nextPayload,
    isContentCollapsed: false,
    note: nextNote,
    attachments: nextAttachments,
  );
  final summary = settlementNote == null
      ? targetSummary
      : '$targetSummary · $settlementNote';
  return NodeKindConversionPreview(
    node: previewNode,
    impactSummary: summary,
    usesPlaceholder: usesPlaceholder,
  );
}

/// 节点树编辑、样式/附件、双模式拖拽与子树/Markdown 剪贴板。
extension MindMapControllerNodes on MindMapController {
  static const List<double> _fontSizeSteps = <double>[
    10,
    11,
    12,
    13,
    14,
    15,
    16,
    18,
    20,
    22,
    24,
    28,
    32,
    36,
  ];

  // ── 内部共用助手：分支色槽固化/分配、mindMap 分边固化与标注引用清理 ──

  void _materializeTopBranchColorSlots(
    MindMapProject project,
    Map<String, MindNode> nodes,
  ) {
    final root = nodes[project.rootNodeId];
    if (root == null) return;
    final nonFloating = root.childrenIds
        .where((cid) => nodes[cid] != null && !nodes[cid]!.isFloating)
        .toList();
    final usedSlots = <int>{};
    for (final cid in nonFloating) {
      final slot = nodes[cid]!.style.branchColorSlot;
      if (slot != null && slot >= 0) usedSlots.add(slot);
    }
    var fallbackIdx = 0;
    for (final cid in nonFloating) {
      final child = nodes[cid]!;
      if (child.style.branchColorSlot == null) {
        var chosen = fallbackIdx;
        while (usedSlots.contains(chosen)) {
          chosen++;
        }
        nodes[cid] = child.copyWith(
          style: child.style.copyWith(branchColorSlot: chosen),
        );
        usedSlots.add(chosen);
      }
      fallbackIdx++;
    }
  }

  int _allocateNextTopBranchColorSlot(
    MindMapProject project,
    Map<String, MindNode> nodes,
  ) {
    var maxSlot = -1;
    var unslottedNonFloatingCount = 0;
    for (final node in nodes.values) {
      final slot = node.style.branchColorSlot;
      if (slot != null && slot > maxSlot) {
        maxSlot = slot;
      }
    }
    final root = nodes[project.rootNodeId];
    if (root != null) {
      for (final cid in root.childrenIds) {
        final child = nodes[cid];
        if (child != null &&
            !child.isFloating &&
            child.style.branchColorSlot == null) {
          unslottedNonFloatingCount++;
        }
      }
    }
    return maxSlot + unslottedNonFloatingCount + 1;
  }

  int? _resolveEffectiveBranchSlot(
    MindMapProject project,
    Map<String, MindNode> nodes,
    String nodeId,
  ) {
    String? currentId = nodeId;
    final visited = <String>{};
    while (currentId != null &&
        currentId != project.rootNodeId &&
        visited.add(currentId)) {
      final node = nodes[currentId];
      if (node == null) break;
      if (node.style.branchColorSlot != null) {
        return node.style.branchColorSlot;
      }
      currentId = node.parentId;
    }
    return null;
  }

  void _materializeMindMapBranchSides(
    MindMapProject project,
    Map<String, MindNode> nodes,
  ) {
    if (project.canvasStyle.structure != MapStructure.mindMap) return;
    final root = nodes[project.rootNodeId];
    if (root == null) return;
    final layout = const TreeLayoutEngine().compute(
      project,
      overrideRootId: drillDownRootId,
    );
    for (final cid in root.childrenIds) {
      final child = nodes[cid];
      if (child == null ||
          child.isFreePositioned ||
          child.isFloating ||
          child.branchSide != null) {
        continue;
      }
      final side = (layout.branchSides[cid] ?? 1) < 0 ? -1 : 1;
      nodes[cid] = child.copyWith(branchSide: side);
    }
  }

  ({
    List<MindRelationship> relationships,
    List<MindBoundary> boundaries,
    List<MindSummary> summaries,
  }) _pruneAnnotationsForRemovedNodes(
    MindMapProject project,
    Set<String> removedIds,
  ) {
    final nextRelationships = project.relationships
        .where(
          (r) =>
              !removedIds.contains(r.sourceNodeId) &&
              !removedIds.contains(r.targetNodeId),
        )
        .toList();
    final nextBoundaries = <MindBoundary>[];
    for (final b in project.boundaries) {
      final remaining =
          b.nodeIds.where((id) => !removedIds.contains(id)).toList();
      if (remaining.length == b.nodeIds.length) {
        nextBoundaries.add(b);
      } else if (remaining.isNotEmpty) {
        nextBoundaries.add(b.copyWith(nodeIds: remaining));
      }
    }
    final nextSummaries = <MindSummary>[];
    for (final s in project.summaries) {
      if (removedIds.contains(s.parentId)) continue;
      final remaining =
          s.childIds.where((id) => !removedIds.contains(id)).toList();
      if (remaining.length == s.childIds.length) {
        nextSummaries.add(s);
      } else if (remaining.isNotEmpty) {
        nextSummaries.add(s.copyWith(childIds: remaining));
      }
    }
    return (
      relationships: nextRelationships,
      boundaries: nextBoundaries,
      summaries: nextSummaries,
    );
  }

  /// 清理已变更父节点（或脱离为自由节点）的节点在原概要中的悬空引用。
  List<MindSummary> _pruneSummariesForReparentedNodes(
    List<MindSummary> summaries,
    Set<String> movedIds,
  ) {
    if (summaries.isEmpty || movedIds.isEmpty) return summaries;
    final next = <MindSummary>[];
    for (final s in summaries) {
      final remaining =
          s.childIds.where((id) => !movedIds.contains(id)).toList();
      if (remaining.length == s.childIds.length) {
        next.add(s);
      } else if (remaining.isNotEmpty) {
        next.add(s.copyWith(childIds: remaining));
      }
    }
    return next;
  }

  /// 去重并剔除祖先已在集合内的子孙节点，防止批量重挂产生重复或断链。
  List<String> _dedupeTopLevelIds(
    MindMapProject project,
    Iterable<String> rawIds,
  ) {
    final unique = <String>[];
    final seen = <String>{};
    for (final id in rawIds) {
      if (seen.add(id)) unique.add(id);
    }
    final result = <String>[];
    for (final id in unique) {
      var hasAncestor = false;
      var cursor = project.nodes[id]?.parentId;
      final visited = <String>{id};
      while (cursor != null && visited.add(cursor)) {
        if (seen.contains(cursor)) {
          hasAncestor = true;
          break;
        }
        cursor = project.nodes[cursor]?.parentId;
      }
      if (!hasAncestor) result.add(id);
    }
    return result;
  }

  /// 仅切换当前的“拖动工具模式”，不会影响已有节点各自的自动/自由定位状态。
  void setLayoutMode(LayoutMode mode) {
    final project = _activeProject;
    if (project == null || project.layoutMode == mode) return;
    _activeProject = project.copyWith(layoutMode: mode);
    _scheduleSave();
    _safeNotify();
  }

  /// 新增子节点，返回新节点 ID。
  String? addChildNode(String parentId, {bool startEdit = true}) {
    final project = _activeProject;
    if (project == null) return null;
    final parent = project.nodes[parentId];
    if (parent == null) return null;

    final now = DateTime.now().toUtc();
    final newId = 'node_${MindMapController._uuid.v4().substring(0, 8)}';
    final nodes = Map<String, MindNode>.from(project.nodes);
    final NodeStyle inheritedStyle;
    if (parentId == project.rootNodeId) {
      _materializeTopBranchColorSlots(project, nodes);
      final nextSlot = _allocateNextTopBranchColorSlot(project, nodes);
      inheritedStyle = NodeStyle(branchColorSlot: nextSlot);
    } else {
      inheritedStyle = parent.style.inheritedForNewNode(fromRoot: false);
    }
    final freshParent = nodes[parentId]!;
    final newNode = MindNode(
      id: newId,
      parentId: parentId,
      title: '新主题',
      style: inheritedStyle,
      createdAt: now,
      updatedAt: now,
    );

    nodes[newId] = newNode;
    nodes[parentId] = freshParent.copyWith(
      childrenIds: <String>[...freshParent.childrenIds, newId],
      isCollapsed: false,
      updatedAt: now,
    );

    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    _setSingleSelectionInternal(newId);
    if (startEdit) {
      editingNodeId = newId;
      editingReplaceInitialText = null;
    }
    _safeNotify();
    return newId;
  }

  /// 展开整张导图所有被折叠的分支。
  void expandAllNodes() {
    final project = _activeProject;
    if (project == null) return;
    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    var changed = false;
    for (final entry in project.nodes.entries) {
      if (entry.value.isCollapsed) {
        nodes[entry.key] = entry.value.copyWith(
          isCollapsed: false,
          updatedAt: now,
        );
        changed = true;
      }
    }
    if (!changed) return;
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  /// 展开到指定层级（1..9，根节点为 0 级）：小于目标层级全展开，等于目标层级且含子节点的折叠。
  bool expandToLevel(int targetLevel) {
    final project = _activeProject;
    if (project == null) return false;
    final level = targetLevel.clamp(1, 9);
    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    final visited = <String>{};
    var changed = false;

    void walk(String id, int depth) {
      if (!visited.add(id)) return;
      final node = nodes[id];
      if (node == null) return;
      if (depth < level) {
        if (node.isCollapsed) {
          nodes[id] = node.copyWith(isCollapsed: false, updatedAt: now);
          changed = true;
        }
        for (final cid in node.childrenIds) {
          walk(cid, depth + 1);
        }
      } else if (depth == level && node.hasChildren && !node.isCollapsed) {
        nodes[id] = node.copyWith(isCollapsed: true, updatedAt: now);
        changed = true;
      }
    }

    walk(project.rootNodeId, 0);
    if (!changed) return false;
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    return true;
  }

  /// 折叠到一级分支（保留根节点展开，折叠所有带子节点的一级主题）。
  void collapseToLevelOne() {
    expandToLevel(1);
  }

  /// 在空白画布双击或右键指定坐标处创建独立「自由主题」（不连线到根节点，可自由生发独立分支）。
  String? addFloatingNodeAt(
    Offset relativeToRoot, {
    String title = '自由主题',
    bool startEdit = true,
  }) {
    final project = _activeProject;
    final root = project?.rootNode;
    if (project == null || root == null) return null;

    final now = DateTime.now().toUtc();
    final newId = 'node_${MindMapController._uuid.v4().substring(0, 8)}';
    final newNode = MindNode(
      id: newId,
      parentId: root.id,
      title: title.trim().isEmpty ? '自由主题' : title.trim(),
      freePosition: relativeToRoot,
      style: const NodeStyle(edgeStyle: EdgeStyle.none),
      createdAt: now,
      updatedAt: now,
    );

    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[newId] = newNode;
    nodes[root.id] = root.copyWith(
      childrenIds: <String>[...root.childrenIds, newId],
      isCollapsed: false,
      updatedAt: now,
    );

    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    _setSingleSelectionInternal(newId);
    if (startEdit) {
      editingNodeId = newId;
      editingReplaceInitialText = null;
    }
    _safeNotify();
    return newId;
  }

  /// 在选中节点（或多选的同级节点）外侧包裹一层新父节点（Shift+Tab）。
  String? insertParentNode(String nodeId, {bool startEdit = true}) {
    final project = _activeProject;
    if (project == null) return null;
    final primary = project.nodes[nodeId];
    if (primary == null || primary.parentId == null) return null;
    final oldParent = project.nodes[primary.parentId!];
    if (oldParent == null) return null;

    final selectedTargets = (selectedCount > 1 && isNodeSelected(nodeId))
        ? oldParent.childrenIds
            .where((cid) => _selectedNodeIds.contains(cid))
            .toList()
        : <String>[nodeId];
    if (selectedTargets.isEmpty) return null;

    final now = DateTime.now().toUtc();
    final newParentId = 'node_${MindMapController._uuid.v4().substring(0, 8)}';
    final nodes = Map<String, MindNode>.from(project.nodes);
    final isUnderRoot = oldParent.id == project.rootNodeId;
    if (isUnderRoot) {
      _materializeTopBranchColorSlots(project, nodes);
      _materializeMindMapBranchSides(project, nodes);
    }
    final freshPrimary = nodes[nodeId]!;
    final freshOldParent = nodes[oldParent.id]!;
    final firstIdx = freshOldParent.childrenIds.indexOf(selectedTargets.first);
    final updatedParentChildren = List<String>.from(freshOldParent.childrenIds)
      ..removeWhere(selectedTargets.contains);
    final insertAt = firstIdx.clamp(0, updatedParentChildren.length);
    updatedParentChildren.insert(insertAt, newParentId);

    nodes[newParentId] = MindNode(
      id: newParentId,
      parentId: freshOldParent.id,
      childrenIds: selectedTargets,
      title: '新主题',
      freePosition:
          selectedTargets.length == 1 ? freshPrimary.freePosition : null,
      branchSide: isUnderRoot ? freshPrimary.branchSide : null,
      style: isUnderRoot
          ? NodeStyle(branchColorSlot: freshPrimary.style.branchColorSlot)
          : const NodeStyle(),
      createdAt: now,
      updatedAt: now,
    );
    for (final childId in selectedTargets) {
      final child = nodes[childId];
      if (child == null) continue;
      final nextStyle = isUnderRoot
          ? child.style.copyWith(
              edgeStyle: child.style.edgeStyle == EdgeStyle.none
                  ? null
                  : child.style.edgeStyle,
              branchColorSlot: null,
            )
          : (child.style.edgeStyle == EdgeStyle.none
              ? child.style.copyWith(edgeStyle: null)
              : child.style);
      nodes[childId] = child.copyWith(
        parentId: newParentId,
        freePosition: null,
        branchSide: isUnderRoot ? null : child.branchSide,
        style: nextStyle,
        updatedAt: now,
      );
    }
    nodes[freshOldParent.id] = freshOldParent.copyWith(
      childrenIds: updatedParentChildren,
      updatedAt: now,
    );

    final nextSummaries = _pruneSummariesForReparentedNodes(
      project.summaries,
      selectedTargets.toSet(),
    );
    _commitMutation(
      project.copyWith(
        nodes: nodes,
        summaries: nextSummaries,
        updatedAt: now,
      ),
    );
    _setSingleSelectionInternal(newParentId);
    if (startEdit) {
      editingNodeId = newParentId;
      editingReplaceInitialText = null;
    }
    _safeNotify();
    return newParentId;
  }

  /// 同级顺序上移/下移（Alt+↑ / Alt+↓）。
  bool reorderNode(String nodeId, int delta) {
    final project = _activeProject;
    if (project == null || delta == 0) return false;
    final node = project.nodes[nodeId];
    if (node == null || node.parentId == null) return false;
    final parent = project.nodes[node.parentId!];
    if (parent == null) return false;

    final nodes = Map<String, MindNode>.from(project.nodes);
    if (parent.id == project.rootNodeId) {
      _materializeTopBranchColorSlots(project, nodes);
      _materializeMindMapBranchSides(project, nodes);
    }
    final freshNode = nodes[nodeId]!;
    final freshParent = nodes[parent.id]!;
    final siblings = List<String>.from(freshParent.childrenIds);
    final oldIdx = siblings.indexOf(nodeId);
    if (oldIdx < 0) return false;

    final int nextIdx;
    if (freshParent.id == project.rootNodeId &&
        project.canvasStyle.structure == MapStructure.mindMap &&
        !freshNode.isFloating &&
        freshNode.branchSide != null) {
      final sameSideIndices = <int>[
        for (var i = 0; i < siblings.length; i++)
          if (nodes[siblings[i]] != null &&
              !nodes[siblings[i]]!.isFloating &&
              nodes[siblings[i]]!.branchSide == freshNode.branchSide)
            i,
      ];
      final pos = sameSideIndices.indexOf(oldIdx);
      if (pos < 0) return false;
      final targetPos = (pos + delta).clamp(0, sameSideIndices.length - 1);
      if (targetPos == pos) return false;
      nextIdx = sameSideIndices[targetPos];
    } else {
      nextIdx = (oldIdx + delta).clamp(0, siblings.length - 1);
      if (nextIdx == oldIdx) return false;
    }

    siblings.removeAt(oldIdx);
    siblings.insert(nextIdx, nodeId);

    final now = DateTime.now().toUtc();
    nodes[freshParent.id] = freshParent.copyWith(
      childrenIds: siblings,
      updatedAt: now,
    );
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    return true;
  }

  /// 提升节点层级（Shift+Tab）：将当前节点（或同父多选的非自由节点）提升为原父节点之后的同级兄弟。
  bool promoteNode(String nodeId) {
    final project = _activeProject;
    if (project == null) return false;
    final primary = project.nodes[nodeId];
    if (primary == null || primary.parentId == null) return false;
    final oldParent = project.nodes[primary.parentId!];
    if (oldParent == null || oldParent.parentId == null) return false;

    final targets = (selectedCount > 1 && isNodeSelected(nodeId))
        ? oldParent.childrenIds
            .where(
              (cid) =>
                  _selectedNodeIds.contains(cid) &&
                  project.nodes[cid] != null &&
                  !project.nodes[cid]!.isFloating,
            )
            .toList()
        : (primary.isFloating ? const <String>[] : <String>[nodeId]);
    if (targets.isEmpty) return false;

    final gpId = oldParent.parentId!;
    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    final toRoot = gpId == project.rootNodeId;
    int? inheritedSlot;
    int? inheritedSide;
    if (toRoot) {
      _materializeTopBranchColorSlots(project, nodes);
      _materializeMindMapBranchSides(project, nodes);
      inheritedSlot = _resolveEffectiveBranchSlot(project, nodes, oldParent.id);
      inheritedSide = nodes[oldParent.id]?.branchSide;
    }

    final freshOldParent = nodes[oldParent.id]!;
    final freshGp = nodes[gpId];
    if (freshGp == null) return false;

    final targetSet = targets.toSet();
    final nextOldChildren = freshOldParent.childrenIds
        .where((cid) => !targetSet.contains(cid))
        .toList();
    final nextGpChildren = List<String>.from(freshGp.childrenIds)
      ..removeWhere(targetSet.contains);
    final parentPos = nextGpChildren.indexOf(freshOldParent.id);
    final insertAt = parentPos >= 0 ? parentPos + 1 : nextGpChildren.length;
    nextGpChildren.insertAll(insertAt, targets);

    nodes[freshOldParent.id] = freshOldParent.copyWith(
      childrenIds: nextOldChildren,
      updatedAt: now,
    );
    nodes[gpId] = freshGp.copyWith(
      childrenIds: nextGpChildren,
      isCollapsed: false,
      updatedAt: now,
    );
    for (final tid in targets) {
      final t = nodes[tid]!;
      final nextStyle =
          (toRoot && t.style.branchColorSlot == null && inheritedSlot != null)
              ? t.style.copyWith(branchColorSlot: inheritedSlot)
              : t.style;
      nodes[tid] = t.copyWith(
        parentId: gpId,
        branchSide: toRoot ? inheritedSide : null,
        freePosition: null,
        style: nextStyle,
        updatedAt: now,
      );
    }

    final nextPrimary = targets.contains(nodeId) ? nodeId : targets.first;
    selectedNodeId = nextPrimary;
    _selectionAnchorId = nextPrimary;
    _selectedNodeIds
      ..clear()
      ..addAll(targets);
    final nextSummaries = _pruneSummariesForReparentedNodes(
      project.summaries,
      targetSet,
    );
    _commitMutation(
      project.copyWith(
        nodes: nodes,
        summaries: nextSummaries,
        updatedAt: now,
      ),
    );
    return true;
  }

  /// 降级节点层级（Tab 缩进）：将当前节点（或同父多选的非自由节点）并入前一个非选中同级兄弟的末尾。
  bool demoteNode(String nodeId) {
    final project = _activeProject;
    if (project == null) return false;
    final primary = project.nodes[nodeId];
    if (primary == null || primary.parentId == null) return false;
    final parent = project.nodes[primary.parentId!];
    if (parent == null) return false;

    final targets = (selectedCount > 1 && isNodeSelected(nodeId))
        ? parent.childrenIds
            .where(
              (cid) =>
                  _selectedNodeIds.contains(cid) &&
                  project.nodes[cid] != null &&
                  !project.nodes[cid]!.isFloating,
            )
            .toList()
        : (primary.isFloating ? const <String>[] : <String>[nodeId]);
    if (targets.isEmpty) return false;

    final targetSet = targets.toSet();
    final firstIdx = parent.childrenIds.indexOf(targets.first);
    if (firstIdx <= 0) return false;
    String? newParentId;
    for (var i = firstIdx - 1; i >= 0; i--) {
      final candidateId = parent.childrenIds[i];
      if (targetSet.contains(candidateId)) continue;
      final candidate = project.nodes[candidateId];
      if (candidate != null && !candidate.isFloating) {
        newParentId = candidateId;
        break;
      }
    }
    if (newParentId == null) return false;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    if (parent.id == project.rootNodeId) {
      _materializeTopBranchColorSlots(project, nodes);
      _materializeMindMapBranchSides(project, nodes);
    }

    final freshParent = nodes[parent.id]!;
    final freshNewParent = nodes[newParentId]!;
    nodes[freshParent.id] = freshParent.copyWith(
      childrenIds: freshParent.childrenIds
          .where((cid) => !targetSet.contains(cid))
          .toList(),
      updatedAt: now,
    );
    nodes[newParentId] = freshNewParent.copyWith(
      childrenIds: <String>[...freshNewParent.childrenIds, ...targets],
      isCollapsed: false,
      updatedAt: now,
    );
    for (final tid in targets) {
      final t = nodes[tid]!;
      nodes[tid] = t.copyWith(
        parentId: newParentId,
        branchSide: null,
        freePosition: null,
        style: t.style.copyWith(branchColorSlot: null),
        updatedAt: now,
      );
    }

    final nextPrimary = targets.contains(nodeId) ? nodeId : targets.first;
    selectedNodeId = nextPrimary;
    _selectionAnchorId = nextPrimary;
    _selectedNodeIds
      ..clear()
      ..addAll(targets);
    final nextSummaries = _pruneSummariesForReparentedNodes(
      project.summaries,
      targetSet,
    );
    _commitMutation(
      project.copyWith(
        nodes: nodes,
        summaries: nextSummaries,
        updatedAt: now,
      ),
    );
    return true;
  }

  /// 复制当前选中的节点/子树到内部剪贴板，并返回可同步写入系统剪贴板的 Markdown 文本。
  String? copySelectedNodes() {
    final project = _activeProject;
    if (project == null) return null;
    final roots = topLevelSelectedNodeIds();
    if (roots.isEmpty) return null;

    _CopiedNodeTree capture(String id, Set<String> visited) {
      visited.add(id);
      final n = project.nodes[id]!;
      final children = <_CopiedNodeTree>[];
      for (final cid in n.childrenIds) {
        if (project.nodes.containsKey(cid) && !visited.contains(cid)) {
          children.add(capture(cid, visited));
        }
      }
      return _CopiedNodeTree(
        title: n.title,
        kind: n.kind,
        payload: n.payload,
        isContentCollapsed: n.isContentCollapsed,
        note: n.note,
        isTask: n.isTask,
        isDone: n.isDone,
        dueDate: n.dueDate,
        branchSide: n.branchSide,
        style: n.style,
        isDeliverable: n.isDeliverable,
        customProps: n.customProps,
        attachments: n.attachments,
        children: children,
      );
    }

    final captured = <_CopiedNodeTree>[];
    for (final id in roots) {
      if (project.nodes.containsKey(id)) {
        captured.add(capture(id, <String>{}));
      }
    }
    if (captured.isEmpty) return null;

    _copiedSubtrees = captured;
    final md = _exportCopiedToMarkdown(captured);
    _lastCopiedPlainText = md;
    return md;
  }

  /// 剪切选中的非根节点/子树：先复制再一步删除。
  String? cutSelectedNodes() {
    final project = _activeProject;
    if (project == null) return null;
    final nonRoot = topLevelSelectedNodeIds(excludeRoot: true);
    if (nonRoot.isEmpty) return null;
    final md = copySelectedNodes();
    if (md == null) return null;
    deleteSelectedNodes();
    return md;
  }

  String _exportCopiedToMarkdown(List<_CopiedNodeTree> trees) {
    final lines = <String>[];
    void writeTree(_CopiedNodeTree tree, int depth) {
      final indent = '  ' * depth;
      final prefix = tree.isTask ? (tree.isDone ? '- [x] ' : '- [ ] ') : '- ';
      final firstLine = tree.title.replaceAll('\r\n', '\n').split('\n').first;
      lines.add('$indent$prefix$firstLine');
      for (final child in tree.children) {
        writeTree(child, depth + 1);
      }
    }

    for (final t in trees) {
      writeTree(t, 0);
    }
    return lines.join('\n');
  }

  /// 将内部剪贴板的完整子树粘贴到指定父节点下（或在空白坐标生成独立自由主题），一步可撤销。
  int pasteInternalSubtrees({
    String? targetParentId,
    Offset? floatingRelativeToRoot,
  }) {
    final project = _activeProject;
    if (project == null || _copiedSubtrees.isEmpty) return 0;

    final isFloating = targetParentId == null && floatingRelativeToRoot != null;
    final parentId = targetParentId ?? project.rootNodeId;
    final parent = project.nodes[parentId];
    if (parent == null) return 0;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    final isUnderRoot = !isFloating && parentId == project.rootNodeId;
    if (isUnderRoot) {
      _materializeTopBranchColorSlots(project, nodes);
      _materializeMindMapBranchSides(project, nodes);
    }
    final pastedRootIds = <String>[];

    String materialize(
      _CopiedNodeTree tree,
      String pid, {
      Offset? freePos,
      bool detached = false,
      int? topBranchColorSlot,
      int? topBranchSide,
    }) {
      final id = 'node_${MindMapController._uuid.v4().substring(0, 8)}';
      final childIds = <String>[];
      for (final c in tree.children) {
        childIds.add(materialize(c, id));
      }
      var nextStyle = detached
          ? tree.style.copyWith(edgeStyle: EdgeStyle.none)
          : (tree.style.edgeStyle == EdgeStyle.none
              ? tree.style.copyWith(edgeStyle: null)
              : tree.style);
      if (!detached) {
        if (pid == project.rootNodeId) {
          nextStyle = nextStyle.copyWith(branchColorSlot: topBranchColorSlot);
        } else {
          nextStyle = nextStyle.copyWith(branchColorSlot: null);
        }
      }
      nodes[id] = MindNode(
        id: id,
        parentId: pid,
        childrenIds: childIds,
        title: tree.title,
        kind: tree.kind,
        payload: tree.payload,
        isContentCollapsed: tree.isContentCollapsed,
        note: tree.note,
        isTask: tree.isTask,
        isDone: tree.isDone,
        dueDate: tree.dueDate,
        freePosition: freePos,
        branchSide: (!detached && pid == project.rootNodeId)
            ? topBranchSide
            : null,
        style: nextStyle,
        isDeliverable: tree.isDeliverable,
        customProps: tree.customProps,
        attachments: tree.attachments,
        createdAt: now,
        updatedAt: now,
      );
      return id;
    }

    for (var i = 0; i < _copiedSubtrees.length; i++) {
      final tree = _copiedSubtrees[i];
      final pos = isFloating
          ? floatingRelativeToRoot + Offset(0, i * 64.0)
          : null;
      final nextSlot = isUnderRoot
          ? _allocateNextTopBranchColorSlot(project, nodes)
          : null;
      pastedRootIds.add(
        materialize(
          tree,
          parentId,
          freePos: pos,
          detached: isFloating,
          topBranchColorSlot: nextSlot,
          topBranchSide: isUnderRoot ? tree.branchSide : null,
        ),
      );
    }

    final freshParent = nodes[parentId]!;
    nodes[parentId] = freshParent.copyWith(
      isCollapsed: false,
      childrenIds: <String>[...freshParent.childrenIds, ...pastedRootIds],
      updatedAt: now,
    );

    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    setSelectedNodes(pastedRootIds.toSet(), primaryId: pastedRootIds.first);
    return pastedRootIds.length;
  }

  /// 按原文将外部 Markdown/文本粘贴为单个节点（支持保留多行 Markdown 原样渲染）。
  String? pasteRawTextAsNode(
    String rawText, {
    String? targetParentId,
    Offset? floatingRelativeToRoot,
  }) {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) return null;
    if (targetParentId == null && floatingRelativeToRoot != null) {
      return addFloatingNodeAt(
        floatingRelativeToRoot,
        title: trimmed,
        startEdit: false,
      );
    }
    final project = _activeProject;
    if (project == null) return null;
    final parentId = targetParentId ?? selectedNodeId ?? project.rootNodeId;
    final parent = project.nodes[parentId];
    if (parent == null) return null;

    final now = DateTime.now().toUtc();
    final newId = 'node_${MindMapController._uuid.v4().substring(0, 8)}';
    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[newId] = MindNode(
      id: newId,
      parentId: parentId,
      title: trimmed,
      createdAt: now,
      updatedAt: now,
    );
    nodes[parentId] = parent.copyWith(
      isCollapsed: false,
      childrenIds: <String>[...parent.childrenIds, newId],
      updatedAt: now,
    );
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    _setSingleSelectionInternal(newId);
    _safeNotify();
    return newId;
  }

  /// 自动分段将外部 Markdown/多行文本拆成多级子节点（支持一步撤销）。
  int pasteMarkdownSplitAsNodes(
    String rawText, {
    String? targetParentId,
    Offset? floatingRelativeToRoot,
  }) {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) return 0;
    final drafts = parseMarkdownOutlineForPaste(trimmed);
    if (drafts.isEmpty) return 0;

    final project = _activeProject;
    if (project == null) return 0;
    final isFloating = targetParentId == null && floatingRelativeToRoot != null;
    final parentId = targetParentId ?? selectedNodeId ?? project.rootNodeId;
    if (!isFloating) {
      final topAdded = _appendDraftSubtrees(
        parentId,
        drafts,
        selectInserted: true,
      );
      return topAdded > 0 ? countDraftNodes(drafts) : 0;
    }

    final root = project.rootNode;
    if (root == null) return 0;
    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    final newTopIds = <String>[];

    String insertDraft(
      AiDraftNode draft,
      String pid, {
      Offset? freePos,
      bool detached = false,
    }) {
      final id = 'node_${MindMapController._uuid.v4().substring(0, 8)}';
      final childIds = <String>[];
      for (final c in draft.children) {
        childIds.add(insertDraft(c, id));
      }
      nodes[id] = MindNode(
        id: id,
        parentId: pid,
        title: draft.title.isEmpty ? '新主题' : draft.title,
        note: draft.note,
        isTask: draft.isTask,
        freePosition: freePos,
        style: detached
            ? const NodeStyle(edgeStyle: EdgeStyle.none)
            : const NodeStyle(),
        childrenIds: childIds,
        createdAt: now,
        updatedAt: now,
      );
      return id;
    }

    for (var i = 0; i < drafts.length; i++) {
      newTopIds.add(
        insertDraft(
          drafts[i],
          root.id,
          freePos: floatingRelativeToRoot + Offset(0, i * 64.0),
          detached: true,
        ),
      );
    }
    nodes[root.id] = root.copyWith(
      isCollapsed: false,
      childrenIds: <String>[...root.childrenIds, ...newTopIds],
      updatedAt: now,
    );
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    setSelectedNodes(newTopIds.toSet(), primaryId: newTopIds.first);
    return countDraftNodes(drafts);
  }

  /// 新增同级节点（支持 `insertBefore: true` 在上方插入；若选中根节点则转为新增子节点）。
  String? addSiblingNode(
    String nodeId, {
    bool startEdit = true,
    bool insertBefore = false,
  }) {
    final project = _activeProject;
    if (project == null) return null;
    final node = project.nodes[nodeId];
    if (node == null) return null;
    if (node.parentId == null) {
      return addChildNode(nodeId, startEdit: startEdit);
    }

    final parent = project.nodes[node.parentId!];
    if (parent == null) return null;

    final now = DateTime.now().toUtc();
    final newId = 'node_${MindMapController._uuid.v4().substring(0, 8)}';
    final nodes = Map<String, MindNode>.from(project.nodes);
    final isUnderRoot = parent.id == project.rootNodeId;
    if (isUnderRoot) {
      _materializeTopBranchColorSlots(project, nodes);
      _materializeMindMapBranchSides(project, nodes);
    }
    final freshNode = nodes[nodeId]!;
    final freshParent = nodes[parent.id]!;
    var inheritedStyle = freshNode.style.inheritedForNewNode(fromRoot: false);
    int? inheritedSide;
    if (isUnderRoot) {
      final nextSlot = _allocateNextTopBranchColorSlot(project, nodes);
      inheritedStyle = inheritedStyle.copyWith(branchColorSlot: nextSlot);
      inheritedSide = freshNode.branchSide;
    }

    final newNode = MindNode(
      id: newId,
      parentId: freshParent.id,
      title: '新主题',
      branchSide: inheritedSide,
      style: inheritedStyle,
      createdAt: now,
      updatedAt: now,
    );

    final siblings = List<String>.from(freshParent.childrenIds);
    final idx = siblings.indexOf(nodeId);
    if (idx >= 0) {
      siblings.insert(insertBefore ? idx : idx + 1, newId);
    } else {
      siblings.add(newId);
    }

    nodes[newId] = newNode;
    nodes[freshParent.id] = freshParent.copyWith(
      childrenIds: siblings,
      updatedAt: now,
    );

    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    _setSingleSelectionInternal(newId);
    if (startEdit) {
      editingNodeId = newId;
      editingReplaceInitialText = null;
    }
    _safeNotify();
    return newId;
  }

  void renameNode(String nodeId, String rawTitle) {
    final project = _activeProject;
    if (project == null) return;
    final node = project.nodes[nodeId];
    if (node == null) return;

    final normalized = rawTitle.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final trimmed = normalized.trim();
    final nextTitle = trimmed.isEmpty ? node.title : trimmed;
    editingNodeId = null;
    editingReplaceInitialText = null;

    if (nextTitle == node.title) {
      _safeNotify();
      return;
    }

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[nodeId] = node.copyWith(title: nextTitle, updatedAt: now);

    final isPrimarySheet =
        project.activeSheetId == project.resolvedSheets.first.id;
    final nextProjectName = (isPrimarySheet && nodeId == project.rootNodeId)
        ? extractPlainFirstLine(nextTitle)
        : project.name;
    _commitMutation(
      project.copyWith(name: nextProjectName, nodes: nodes, updatedAt: now),
    );
  }

  /// 更新节点样式（单选或框选多选均一步可撤销）。
  void updateNodeStyle(
    String nodeId,
    NodeStyle Function(NodeStyle current) updater,
  ) {
    final project = _activeProject;
    if (project == null) return;
    final targetIds = _resolveBatchTargetIds(nodeId);
    if (targetIds.isEmpty) return;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    var changed = false;
    for (final id in targetIds) {
      final node = project.nodes[id];
      if (node == null) continue;
      final nextStyle = updater(node.style);
      if (nextStyle != node.style) {
        nodes[id] = node.copyWith(style: nextStyle, updatedAt: now);
        changed = true;
      }
    }
    if (!changed) return;
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  /// 按预设字号阶梯步进放大或缩小节点字号（支持多选批量调整，一步可撤销）。
  bool adjustNodeFontSize(String nodeId, int stepDelta) {
    final project = _activeProject;
    if (project == null || stepDelta == 0) return false;
    final targetIds = _resolveBatchTargetIds(nodeId);
    if (targetIds.isEmpty) return false;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    var changed = false;
    for (final id in targetIds) {
      final node = project.nodes[id];
      if (node == null) continue;
      final current = node.style.fontSize ?? (node.isRoot ? 15.5 : 13.5);
      final double nextSize;
      if (stepDelta > 0) {
        nextSize = MindMapControllerNodes._fontSizeSteps.firstWhere(
          (step) => step > current + 0.01,
          orElse: () => MindMapControllerNodes._fontSizeSteps.last,
        );
      } else {
        nextSize = MindMapControllerNodes._fontSizeSteps.lastWhere(
          (step) => step < current - 0.01,
          orElse: () => MindMapControllerNodes._fontSizeSteps.first,
        );
      }
      if (node.style.fontSize != nextSize) {
        nodes[id] = node.copyWith(
          style: node.style.copyWith(fontSize: nextSize),
          updatedAt: now,
        );
        changed = true;
      }
    }
    if (!changed) return false;
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    return true;
  }

  /// 将当前节点的视觉样式（保留各子节点自身 Emoji、自由态与色槽）同步到子分支（支持多选批量同步）。
  void applyStyleToSubtree(String nodeId) {
    final project = _activeProject;
    if (project == null) return;
    final targetIds = _resolveBatchTargetIds(nodeId);
    if (targetIds.isEmpty) return;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    var changed = false;

    for (final rootId in targetIds) {
      final rootNode = project.nodes[rootId];
      if (rootNode == null || rootNode.childrenIds.isEmpty) continue;
      final sourceStyle = rootNode.style;
      final stack = List<String>.from(rootNode.childrenIds);
      final visited = <String>{rootId};

      while (stack.isNotEmpty) {
        final childId = stack.removeLast();
        if (!visited.add(childId)) continue;
        final child = nodes[childId];
        if (child == null) continue;

        final nextStyle = child.style.appliedFromStyleSource(
          sourceStyle,
          targetIsFloating: child.isFloating,
          preserveEmoji: true,
        );
        if (nextStyle != child.style) {
          nodes[childId] = child.copyWith(style: nextStyle, updatedAt: now);
          changed = true;
        }
        stack.addAll(child.childrenIds);
      }
    }

    if (changed) {
      _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    }
  }

  /// 将选中节点样式恢复为默认（保留自由节点 `EdgeStyle.none` 与分支色槽，支持多选一步批量重设）。
  void resetNodeStyle(String nodeId) {
    final project = _activeProject;
    if (project == null) return;
    final targetIds = _resolveBatchTargetIds(nodeId);
    if (targetIds.isEmpty) return;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    var changed = false;
    for (final id in targetIds) {
      final node = project.nodes[id];
      if (node == null) continue;
      final nextStyle = node.style.resetVisualStylePreservingStructure();
      if (nextStyle == node.style) continue;
      nodes[id] = node.copyWith(style: nextStyle, updatedAt: now);
      changed = true;
    }
    if (!changed) return;
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  /// 记录最近使用过的颜色（去重，最多保留 8 个）。
  void recordRecentColor(String hex) {
    final normalized = hex.trim().toUpperCase();
    if (normalized.isEmpty || !normalized.startsWith('#')) return;
    recentColors.remove(normalized);
    recentColors.insert(0, normalized);
    if (recentColors.length > 8) {
      recentColors.removeRange(8, recentColors.length);
    }
    _safeNotify();
  }

  /// 更新整张画布的全局样式/结构/排版开关。
  void updateCanvasStyle(CanvasStyle Function(CanvasStyle current) updater) {
    final project = _activeProject;
    if (project == null) return;
    final next = updater(project.canvasStyle);
    if (next == project.canvasStyle) return;
    _commitMutation(
      project.copyWith(canvasStyle: next, updatedAt: DateTime.now().toUtc()),
    );
  }

  /// 切换整图配色方案，同时恢复为方案默认画布背景色。
  void applyColorScheme(String schemeId) {
    updateCanvasStyle(
      (cs) => cs.copyWith(colorSchemeId: schemeId, backgroundColorHex: null),
    );
  }

  /// 应用次级节点顶部语义预设（支持多选批量应用，一步可撤销）。
  void applyTopicQuickPreset(String nodeId, TopicQuickPreset preset) {
    final project = _activeProject;
    if (project == null) return;
    final targetIds = _resolveBatchTargetIds(nodeId);
    if (targetIds.isEmpty) return;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    var changed = false;

    for (final id in targetIds) {
      final node = project.nodes[id];
      if (node == null) continue;
      changed = true;
      switch (preset) {
        case TopicQuickPreset.extremelyImportant:
          nodes[id] = node.copyWith(
            style: node.style.copyWith(
              shape: NodeShape.roundedRect,
              fillMode: NodeFillMode.solid,
              fillColorHex: '#7C3AED',
              borderStyle: NodeBorderStyle.solid,
              borderColorHex: '#5B21B6',
              borderWidth: NodeLineWeight.medium,
              textColorHex: '#FFFFFF',
              fontWeightName: 'bold',
            ),
            updatedAt: now,
          );
        case TopicQuickPreset.important:
          nodes[id] = node.copyWith(
            style: node.style.copyWith(
              shape: NodeShape.roundedRect,
              fillMode: NodeFillMode.solid,
              fillColorHex: '#9D174D',
              borderStyle: NodeBorderStyle.solid,
              borderColorHex: '#831843',
              borderWidth: NodeLineWeight.thin,
              textColorHex: '#FFFFFF',
              fontWeightName: 'medium',
            ),
            updatedAt: now,
          );
        case TopicQuickPreset.crossedOut:
          final nextTitle = isMarkdownFormatActive(
            node.title,
            MdInlineFormat.strikethrough,
          )
              ? node.title
              : toggleMarkdownFormat(node.title, MdInlineFormat.strikethrough);
          nodes[id] = node.copyWith(
            title: nextTitle,
            style: node.style.copyWith(
              fillMode: NodeFillMode.none,
              borderStyle: NodeBorderStyle.dashed,
              borderColorHex: '#9CA3AF',
              borderWidth: NodeLineWeight.thin,
              textColorHex: '#6B7280',
            ),
            updatedAt: now,
          );
        case TopicQuickPreset.defaultStyle:
          final nextTitle = isMarkdownFormatActive(
            node.title,
            MdInlineFormat.strikethrough,
          )
              ? toggleMarkdownFormat(node.title, MdInlineFormat.strikethrough)
              : node.title;
          nodes[id] = node.copyWith(
            title: nextTitle,
            style: node.style.resetVisualStylePreservingStructure(),
            updatedAt: now,
          );
      }
    }

    if (!changed) return;
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  /// 双向联动：通过面板 `B/I/S/U` 按钮切换节点正文的 Markdown 标记（多选时统一批量开启/关闭）。
  void toggleNodeMarkdownFormat(String nodeId, MdInlineFormat format) {
    final project = _activeProject;
    if (project == null) return;
    final targetIds = _resolveBatchTargetIds(nodeId);
    if (targetIds.isEmpty) return;

    final targetNodes = targetIds
        .map((id) => project.nodes[id])
        .whereType<MindNode>()
        .toList();
    if (targetNodes.isEmpty) return;

    final allActive = targetNodes.every(
      (n) => isMarkdownFormatActive(n.title, format),
    );
    final isPrimarySheet =
        project.activeSheetId == project.resolvedSheets.first.id;
    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    var nextProjectName = project.name;
    var changed = false;

    for (final node in targetNodes) {
      final active = isMarkdownFormatActive(node.title, format);
      final shouldToggle = allActive ? active : !active;
      if (!shouldToggle) continue;
      final nextTitle = toggleMarkdownFormat(node.title, format);
      if (nextTitle == node.title) continue;
      nodes[node.id] = node.copyWith(title: nextTitle, updatedAt: now);
      if (isPrimarySheet && node.id == project.rootNodeId) {
        nextProjectName = extractPlainFirstLine(nextTitle);
      }
      changed = true;
    }

    if (!changed) return;
    _commitMutation(
      project.copyWith(name: nextProjectName, nodes: nodes, updatedAt: now),
    );
  }

  /// 将当前节点的编号格式批量应用到同一父节点下的所有并列主题。
  void applyNumberingToSiblings(String nodeId) {
    final project = _activeProject;
    if (project == null) return;
    final node = project.nodes[nodeId];
    if (node == null || node.parentId == null) return;
    final parent = project.nodes[node.parentId!];
    if (parent == null) return;

    final numbering = node.style.numberingStyle ?? NodeNumberingStyle.none;
    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    var changed = false;

    for (final siblingId in parent.childrenIds) {
      final sibling = project.nodes[siblingId];
      if (sibling == null) continue;
      if (sibling.style.numberingStyle != numbering) {
        nodes[siblingId] = sibling.copyWith(
          style: sibling.style.copyWith(numberingStyle: numbering),
          updatedAt: now,
        );
        changed = true;
      }
    }

    if (changed) {
      _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    }
  }

  void updateNodeDetails({
    required String nodeId,
    required String note,
    required String? dueDate,
  }) {
    final project = _activeProject;
    if (project == null) return;
    final node = project.nodes[nodeId];
    if (node == null) return;
    final normalizedDate = (dueDate == null || dueDate.trim().isEmpty)
        ? null
        : dueDate.trim();
    if (node.note == note && node.dueDate == normalizedDate) return;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[nodeId] = node.copyWith(
      note: note,
      isNoteExpanded: note.trim().isEmpty ? false : node.isNoteExpanded,
      dueDate: normalizedDate,
      updatedAt: now,
    );
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  /// 切换指定节点在画布卡片内的 Markdown 备注展开/收起状态。
  void toggleNodeNoteExpanded(String nodeId, {bool? expanded}) {
    final project = _activeProject;
    if (project == null) return;
    final node = project.nodes[nodeId];
    if (node == null || !node.hasNote) return;

    final nextExpanded = expanded ?? !node.isNoteExpanded;
    if (node.isNoteExpanded == nextExpanded) return;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[nodeId] = node.copyWith(
      isNoteExpanded: nextExpanded,
      updatedAt: now,
    );
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  /// 为节点挂载本地文件或在线链接附件（支持撤销重做与自动防抖存盘）。
  void addNodeAttachment(
    String nodeId, {
    required String name,
    String? localPath,
    String? webFallbackUrl,
    String? mimeType,
  }) {
    final project = _activeProject;
    if (project == null) return;
    final node = project.nodes[nodeId];
    if (node == null) return;
    final trimmedName = name.trim();
    final trimmedPath = localPath?.trim();
    final trimmedUrl = webFallbackUrl?.trim();
    if (trimmedName.isEmpty) return;

    if (trimmedPath != null &&
        trimmedPath.isNotEmpty &&
        node.attachments.any((a) => a.localPath == trimmedPath)) {
      return;
    }

    final ref = AttachmentRef(
      id: 'att_${MindMapController._uuid.v4().substring(0, 8)}',
      name: trimmedName,
      localPath:
          (trimmedPath == null || trimmedPath.isEmpty) ? null : trimmedPath,
      webFallbackUrl:
          (trimmedUrl == null || trimmedUrl.isEmpty) ? null : trimmedUrl,
      mimeType: mimeType,
    );
    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[nodeId] = node.copyWith(
      attachments: <AttachmentRef>[...node.attachments, ref],
      updatedAt: now,
    );
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  void removeNodeAttachment(String nodeId, String attachmentId) {
    final project = _activeProject;
    if (project == null) return;
    final node = project.nodes[nodeId];
    if (node == null) return;
    final next = node.attachments.where((a) => a.id != attachmentId).toList();
    if (next.length == node.attachments.length) return;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[nodeId] = node.copyWith(
      attachments: next,
      updatedAt: now,
    );
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  void toggleTask(String nodeId) {
    final project = _activeProject;
    if (project == null) return;
    final targetIds = _resolveBatchTargetIds(nodeId);
    if (targetIds.isEmpty) return;

    final targetNodes = targetIds
        .map((id) => project.nodes[id])
        .whereType<MindNode>()
        .toList();
    if (targetNodes.isEmpty) return;

    final nextIsTask = targetNodes.any((n) => !n.isTask);
    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    for (final node in targetNodes) {
      nodes[node.id] = node.copyWith(
        isTask: nextIsTask,
        isDone: nextIsTask ? node.isDone : false,
        updatedAt: now,
      );
    }
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  void toggleDone(String nodeId) {
    final project = _activeProject;
    if (project == null) return;
    final node = project.nodes[nodeId];
    if (node == null || !node.isTask) return;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[nodeId] = node.copyWith(isDone: !node.isDone, updatedAt: now);
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  /// 切换节点“核心交付物 ★”标星状态（支持多选批量标星/取消，一步可撤销）。
  void toggleDeliverable(String nodeId) {
    final project = _activeProject;
    if (project == null) return;
    final targetIds = _resolveBatchTargetIds(nodeId);
    if (targetIds.isEmpty) return;

    final targetNodes = targetIds
        .map((id) => project.nodes[id])
        .whereType<MindNode>()
        .toList();
    if (targetNodes.isEmpty) return;

    final nextValue = targetNodes.any((n) => !n.isDeliverable);
    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    for (final node in targetNodes) {
      nodes[node.id] = node.copyWith(
        isDeliverable: nextValue,
        updatedAt: now,
      );
    }
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  /// 新增或更新节点的自定义键值属性（支持撤销重做）。
  void setNodeCustomProp(
    String nodeId,
    String rawKey,
    String rawValue, {
    String? previousKey,
  }) {
    final project = _activeProject;
    if (project == null) return;
    final node = project.nodes[nodeId];
    if (node == null) return;
    final key = rawKey.trim();
    final value = rawValue.trim();
    if (key.isEmpty) return;

    final nextProps = Map<String, String>.from(node.customProps);
    if (previousKey != null && previousKey != key) {
      nextProps.remove(previousKey);
    }
    if (nextProps[key] == value &&
        (previousKey == null || previousKey == key)) {
      return;
    }
    nextProps[key] = value;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[nodeId] = node.copyWith(customProps: nextProps, updatedAt: now);
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  /// 移除节点的某条自定义键值属性。
  void removeNodeCustomProp(String nodeId, String key) {
    final project = _activeProject;
    if (project == null) return;
    final node = project.nodes[nodeId];
    if (node == null || !node.customProps.containsKey(key)) return;

    final nextProps = Map<String, String>.from(node.customProps)..remove(key);
    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[nodeId] = node.copyWith(customProps: nextProps, updatedAt: now);
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  /// 为节点添加标签（去重并忽略空白，一步可撤销）。
  void addNodeTag(String nodeId, String rawTag) {
    final project = _activeProject;
    if (project == null) return;
    final node = project.nodes[nodeId];
    if (node == null) return;
    final tag = rawTag.trim();
    if (tag.isEmpty) return;
    final lower = tag.toLowerCase();
    if (node.tags.any((t) => t.toLowerCase() == lower)) return;

    final nextTags = <String>[...node.tags, tag];
    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[nodeId] = node.copyWith(tags: nextTags, updatedAt: now);
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  /// 移除节点的指定标签（一步可撤销）。
  void removeNodeTag(String nodeId, String tag) {
    final project = _activeProject;
    if (project == null) return;
    final node = project.nodes[nodeId];
    if (node == null) return;
    final lower = tag.trim().toLowerCase();
    final nextTags = node.tags
        .where((t) => t.toLowerCase() != lower)
        .toList(growable: false);
    if (nextTags.length == node.tags.length) return;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[nodeId] = node.copyWith(tags: nextTags, updatedAt: now);
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  /// 批量替换节点的标签列表（一步可撤销）。
  void setNodeTags(String nodeId, List<String> tags) {
    final project = _activeProject;
    if (project == null) return;
    final node = project.nodes[nodeId];
    if (node == null) return;
    final nextNode = node.copyWith(tags: tags, updatedAt: DateTime.now().toUtc());
    if (nextNode.tags.length == node.tags.length &&
        List<int>.generate(node.tags.length, (i) => i)
            .every((i) => nextNode.tags[i] == node.tags[i])) {
      return;
    }
    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[nodeId] = nextNode;
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: nextNode.updatedAt));
  }

  /// 设置或清除节点优先级（一步可撤销）。
  void setNodePriority(String nodeId, NodePriority? priority) {
    final project = _activeProject;
    if (project == null) return;
    final node = project.nodes[nodeId];
    if (node == null || node.priority == priority) return;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[nodeId] = node.copyWith(priority: priority, updatedAt: now);
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  /// 收集当前画布中已使用的全部唯一标签（按字母/拼音顺序排列）。
  List<String> collectActiveSheetTags() {
    final project = _activeProject;
    if (project == null) return const <String>[];
    final byLower = <String, String>{};
    for (final node in project.nodes.values) {
      for (final tag in node.tags) {
        final key = tag.toLowerCase();
        byLower.putIfAbsent(key, () => tag);
      }
    }
    final list = byLower.values.toList()..sort();
    return list;
  }

  /// 新增或更新项目级自定义属性（如周期、角色、技术栈、核心目标，一步可撤销）。
  void setProjectCustomProp(
    String rawKey,
    String rawValue, {
    String? previousKey,
  }) {
    final project = _activeProject;
    if (project == null) return;
    final key = rawKey.trim();
    final value = rawValue.trim();
    if (key.isEmpty) return;

    final nextProps = Map<String, String>.from(project.customProps);
    if (previousKey != null && previousKey != key) {
      nextProps.remove(previousKey);
    }
    if (nextProps[key] == value &&
        (previousKey == null || previousKey == key)) {
      return;
    }
    nextProps[key] = value;
    _commitMutation(
      project.copyWith(
        customProps: nextProps,
        updatedAt: DateTime.now().toUtc(),
      ),
    );
  }

  /// 移除项目级自定义属性。
  void removeProjectCustomProp(String key) {
    final project = _activeProject;
    if (project == null || !project.customProps.containsKey(key)) return;
    final nextProps = Map<String, String>.from(project.customProps)
      ..remove(key);
    _commitMutation(
      project.copyWith(
        customProps: nextProps,
        updatedAt: DateTime.now().toUtc(),
      ),
    );
  }

  void toggleCollapse(String nodeId) {
    final project = _activeProject;
    if (project == null) return;
    final targetIds = _resolveBatchTargetIds(nodeId);
    final expandable = targetIds
        .map((id) => project.nodes[id])
        .whereType<MindNode>()
        .where((n) => n.childrenIds.isNotEmpty)
        .toList();
    if (expandable.isEmpty) return;

    final nextCollapsed = expandable.any((n) => !n.isCollapsed);
    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    for (final node in expandable) {
      nodes[node.id] = node.copyWith(
        isCollapsed: nextCollapsed,
        updatedAt: now,
      );
    }
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  /// 批量删除当前框选的所有非根节点（支持一步 Ctrl+Z 撤销）。
  bool deleteSelectedNodes() {
    final project = _activeProject;
    if (project == null) return false;
    final candidates = <String>{
      ..._selectedNodeIds,
      ?selectedNodeId,
    }.where((id) {
      final n = project.nodes[id];
      return n != null && n.parentId != null;
    }).toList();

    if (candidates.isEmpty) return false;
    if (candidates.length == 1) return deleteNode(candidates.first);

    final toRemove = <String>{};
    void collect(String id) {
      if (!toRemove.add(id)) return;
      final n = project.nodes[id];
      if (n == null) return;
      for (final childId in n.childrenIds) {
        collect(childId);
      }
    }

    for (final id in candidates) {
      collect(id);
    }

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    _materializeTopBranchColorSlots(project, nodes);
    for (final id in toRemove) {
      nodes.remove(id);
    }

    for (final entry in nodes.entries.toList()) {
      final remainingChildren = entry.value.childrenIds
          .where((cid) => !toRemove.contains(cid))
          .toList();
      if (remainingChildren.length != entry.value.childrenIds.length) {
        nodes[entry.key] = entry.value.copyWith(
          childrenIds: remainingChildren,
          updatedAt: now,
        );
      }
    }

    final pruned = _pruneAnnotationsForRemovedNodes(project, toRemove);
    _commitMutation(
      project.copyWith(
        nodes: nodes,
        relationships: pruned.relationships,
        boundaries: pruned.boundaries,
        summaries: pruned.summaries,
        updatedAt: now,
      ),
    );
    if (editingNodeId != null && toRemove.contains(editingNodeId)) {
      editingNodeId = null;
      editingReplaceInitialText = null;
    }
    if (_drillDownRootId != null && toRemove.contains(_drillDownRootId)) {
      _drillDownRootId = null;
    }
    _setSingleSelectionInternal(null);
    _safeNotify();
    return true;
  }

  /// 仅删除指定非根节点本身，并将其直接子节点原位提升到原父节点的 childrenIds 中（一步可撤销）。
  bool removeNodeKeepingChildren(String nodeId) {
    final project = _activeProject;
    if (project == null) return false;
    final node = project.nodes[nodeId];
    if (node == null || node.parentId == null || nodeId == project.rootNodeId) {
      return false;
    }
    final parent = project.nodes[node.parentId!];
    if (parent == null) return false;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    final isUnderRoot = parent.id == project.rootNodeId;
    if (isUnderRoot) {
      _materializeTopBranchColorSlots(project, nodes);
      _materializeMindMapBranchSides(project, nodes);
    }
    final freshNode = nodes[nodeId]!;
    final freshParent = nodes[parent.id]!;
    nodes.remove(nodeId);

    final siblings = List<String>.from(freshParent.childrenIds);
    final oldIdx = siblings.indexOf(nodeId);
    siblings.removeWhere((id) => id == nodeId);

    final existingSiblings = siblings.toSet();
    final promotedIds = <String>[];
    for (final cid in freshNode.childrenIds) {
      if (cid == nodeId || existingSiblings.contains(cid)) continue;
      final child = nodes[cid];
      if (child == null) continue;
      promotedIds.add(cid);
      existingSiblings.add(cid);
      final nextSide = isUnderRoot
          ? (child.branchSide ?? freshNode.branchSide)
          : child.branchSide;
      final nextStyle = (isUnderRoot &&
              child.style.branchColorSlot == null &&
              freshNode.style.branchColorSlot != null)
          ? child.style.copyWith(
              branchColorSlot: freshNode.style.branchColorSlot,
            )
          : child.style;
      nodes[cid] = child.copyWith(
        parentId: freshParent.id,
        freePosition: null,
        branchSide: nextSide,
        style: nextStyle,
        updatedAt: now,
      );
    }

    final insertAt =
        oldIdx >= 0 ? oldIdx.clamp(0, siblings.length) : siblings.length;
    siblings.insertAll(insertAt, promotedIds);
    nodes[freshParent.id] = freshParent.copyWith(
      childrenIds: siblings,
      updatedAt: now,
    );

    final pruned = _pruneAnnotationsForRemovedNodes(project, <String>{nodeId});

    if (editingNodeId == nodeId) {
      editingNodeId = null;
      editingReplaceInitialText = null;
    }
    if (_drillDownRootId == nodeId) {
      _drillDownRootId =
          freshParent.id == project.rootNodeId ? null : freshParent.id;
    }
    final nextSelected =
        promotedIds.isNotEmpty ? promotedIds.first : freshParent.id;
    _setSingleSelectionInternal(nextSelected);
    _commitMutation(
      project.copyWith(
        nodes: nodes,
        relationships: pruned.relationships,
        boundaries: pruned.boundaries,
        summaries: pruned.summaries,
        updatedAt: now,
      ),
    );
    return true;
  }

  /// 克隆所有顶层选中的非根节点及其完整子孙树，一步可撤销，并自动选中新建克隆节点。
  List<String> duplicateSelectedNodes() {
    final project = _activeProject;
    if (project == null) return const <String>[];
    final topIds = topLevelSelectedNodeIds(excludeRoot: true);
    if (topIds.isEmpty) return const <String>[];

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    final hasUnderRoot = topIds.any(
      (id) => project.nodes[id]?.parentId == project.rootNodeId,
    );
    if (hasUnderRoot) {
      _materializeTopBranchColorSlots(project, nodes);
      _materializeMindMapBranchSides(project, nodes);
    }
    final clonedIds = <String>[];

    String cloneBranch(
      String sourceId,
      String newParentId,
      Set<String> visited, {
      required bool isTopClone,
    }) {
      visited.add(sourceId);
      final src = nodes[sourceId]!;
      final cloneId = 'node_${MindMapController._uuid.v4().substring(0, 8)}';
      final clonedChildren = <String>[];
      for (final cid in src.childrenIds) {
        if (nodes.containsKey(cid) && !visited.contains(cid)) {
          clonedChildren.add(
            cloneBranch(cid, cloneId, visited, isTopClone: false),
          );
        }
      }
      final Offset? cloneFreePos = isTopClone
          ? (src.freePosition != null
              ? src.freePosition! + const Offset(28, 28)
              : null)
          : src.freePosition;

      final isTopUnderRoot =
          isTopClone && newParentId == project.rootNodeId && !src.isFloating;
      final NodeStyle nextStyle;
      if (isTopUnderRoot) {
        final nextSlot = _allocateNextTopBranchColorSlot(project, nodes);
        nextStyle = src.style.copyWith(branchColorSlot: nextSlot);
      } else if (!src.isFloating && newParentId != project.rootNodeId) {
        nextStyle = src.style.copyWith(branchColorSlot: null);
      } else {
        nextStyle = src.style;
      }

      nodes[cloneId] = MindNode(
        id: cloneId,
        parentId: newParentId,
        childrenIds: clonedChildren,
        title: src.title,
        kind: src.kind,
        payload: src.payload,
        isContentCollapsed: src.isContentCollapsed,
        note: src.note,
        isTask: src.isTask,
        isDone: src.isDone,
        dueDate: src.dueDate,
        isCollapsed: src.isCollapsed,
        freePosition: cloneFreePos,
        branchSide: isTopUnderRoot ? src.branchSide : null,
        style: nextStyle,
        isDeliverable: src.isDeliverable,
        customProps: src.customProps,
        attachments: src.attachments,
        harness: null,
        createdAt: now,
        updatedAt: now,
      );
      return cloneId;
    }

    for (final origId in topIds) {
      final orig = nodes[origId];
      if (orig == null || orig.parentId == null) continue;
      final parent = nodes[orig.parentId!];
      if (parent == null) continue;

      final clonedRootId = cloneBranch(
        origId,
        parent.id,
        <String>{},
        isTopClone: true,
      );
      final siblings = List<String>.from(parent.childrenIds);
      final idx = siblings.indexOf(origId);
      if (idx >= 0) {
        siblings.insert(idx + 1, clonedRootId);
      } else {
        siblings.add(clonedRootId);
      }
      nodes[parent.id] = parent.copyWith(
        childrenIds: siblings,
        updatedAt: now,
      );
      clonedIds.add(clonedRootId);
    }

    if (clonedIds.isEmpty) return const <String>[];
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    setSelectedNodes(clonedIds.toSet(), primaryId: clonedIds.first);
    return clonedIds;
  }

  /// 对多选非根节点执行边缘对齐或水平/垂直等距分布（通过自由坐标锁定实现，一步可撤销）。
  bool alignSelectedNodes(NodeAlignment alignment) {
    final project = _activeProject;
    if (project == null) return false;
    final effectiveRootId = drillDownRootId ?? project.rootNodeId;
    final selectedCandidates = <String>{
      ..._selectedNodeIds,
      ?selectedNodeId,
    }.where((id) {
      if (id == project.rootNodeId || id == effectiveRootId) return false;
      final n = project.nodes[id];
      return n != null && n.parentId != null;
    }).toList();

    final isDistribute = alignment == NodeAlignment.distributeHorizontal ||
        alignment == NodeAlignment.distributeVertical;
    final minRequired = isDistribute ? 3 : 2;
    if (selectedCandidates.length < minRequired) return false;

    final layout = const TreeLayoutEngine().compute(
      project,
      overrideRootId: drillDownRootId,
    );
    final rootRect = layout.nodeRects[effectiveRootId];
    if (rootRect == null) return false;

    final targets = selectedCandidates
        .where((id) => layout.nodeRects.containsKey(id))
        .toList();
    if (targets.length < minRequired) return false;

    double minLeft = double.infinity;
    double maxRight = double.negativeInfinity;
    double minTop = double.infinity;
    double maxBottom = double.negativeInfinity;
    for (final id in targets) {
      final r = layout.nodeRects[id]!;
      if (r.left < minLeft) minLeft = r.left;
      if (r.right > maxRight) maxRight = r.right;
      if (r.top < minTop) minTop = r.top;
      if (r.bottom > maxBottom) maxBottom = r.bottom;
    }

    final desiredTopLeft = <String, Offset>{};
    switch (alignment) {
      case NodeAlignment.left:
        for (final id in targets) {
          final r = layout.nodeRects[id]!;
          desiredTopLeft[id] = Offset(minLeft, r.top);
        }
      case NodeAlignment.centerX:
        final midX = (minLeft + maxRight) / 2;
        for (final id in targets) {
          final r = layout.nodeRects[id]!;
          desiredTopLeft[id] = Offset(midX - r.width / 2, r.top);
        }
      case NodeAlignment.right:
        for (final id in targets) {
          final r = layout.nodeRects[id]!;
          desiredTopLeft[id] = Offset(maxRight - r.width, r.top);
        }
      case NodeAlignment.top:
        for (final id in targets) {
          final r = layout.nodeRects[id]!;
          desiredTopLeft[id] = Offset(r.left, minTop);
        }
      case NodeAlignment.centerY:
        final midY = (minTop + maxBottom) / 2;
        for (final id in targets) {
          final r = layout.nodeRects[id]!;
          desiredTopLeft[id] = Offset(r.left, midY - r.height / 2);
        }
      case NodeAlignment.bottom:
        for (final id in targets) {
          final r = layout.nodeRects[id]!;
          desiredTopLeft[id] = Offset(r.left, maxBottom - r.height);
        }
      case NodeAlignment.distributeHorizontal:
        final sorted = List<String>.from(targets)
          ..sort((a, b) {
            final ra = layout.nodeRects[a]!;
            final rb = layout.nodeRects[b]!;
            final cmpX = ra.left.compareTo(rb.left);
            if (cmpX != 0) return cmpX;
            final cmpY = ra.top.compareTo(rb.top);
            return cmpY != 0 ? cmpY : a.compareTo(b);
          });
        final first = layout.nodeRects[sorted.first]!;
        final last = layout.nodeRects[sorted.last]!;
        final totalSpan = last.right - first.left;
        var sumWidths = 0.0;
        for (final id in sorted) {
          sumWidths += layout.nodeRects[id]!.width;
        }
        final gap = (totalSpan - sumWidths) / (sorted.length - 1);
        var cursor = first.left;
        for (final id in sorted) {
          final r = layout.nodeRects[id]!;
          desiredTopLeft[id] = Offset(cursor, r.top);
          cursor += r.width + gap;
        }
      case NodeAlignment.distributeVertical:
        final sorted = List<String>.from(targets)
          ..sort((a, b) {
            final ra = layout.nodeRects[a]!;
            final rb = layout.nodeRects[b]!;
            final cmpY = ra.top.compareTo(rb.top);
            if (cmpY != 0) return cmpY;
            final cmpX = ra.left.compareTo(rb.left);
            return cmpX != 0 ? cmpX : a.compareTo(b);
          });
        final first = layout.nodeRects[sorted.first]!;
        final last = layout.nodeRects[sorted.last]!;
        final totalSpan = last.bottom - first.top;
        var sumHeights = 0.0;
        for (final id in sorted) {
          sumHeights += layout.nodeRects[id]!.height;
        }
        final gap = (totalSpan - sumHeights) / (sorted.length - 1);
        var cursor = first.top;
        for (final id in sorted) {
          final r = layout.nodeRects[id]!;
          desiredTopLeft[id] = Offset(r.left, cursor);
          cursor += r.height + gap;
        }
    }

    var anyMoved = false;
    for (final id in targets) {
      final delta = (desiredTopLeft[id]! - layout.nodeRects[id]!.topLeft).distance;
      if (delta > 0.5) {
        anyMoved = true;
        break;
      }
    }
    if (!anyMoved) return false;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    for (final id in targets) {
      final node = project.nodes[id]!;
      final r = layout.nodeRects[id]!;
      final targetTopLeft = desiredTopLeft[id]!;
      final delta = (targetTopLeft - r.topLeft).distance;
      if (delta <= 0.5 && node.isFreePositioned) continue;
      final pid = node.parentId!;
      final parentTopLeft =
          desiredTopLeft[pid] ?? layout.nodeRects[pid]?.topLeft ?? rootRect.topLeft;
      nodes[id] = node.copyWith(
        freePosition: targetTopLeft - parentTopLeft,
        updatedAt: now,
      );
    }

    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    return true;
  }

  /// 删除节点及其所有子孙节点（根节点受保护不可删除）。
  bool deleteNode(String nodeId) {
    final project = _activeProject;
    if (project == null) return false;
    final node = project.nodes[nodeId];
    if (node == null || node.parentId == null) return false;
    final parent = project.nodes[node.parentId!];
    if (parent == null) return false;

    final toRemove = <String>{};
    void collect(String id) {
      if (!toRemove.add(id)) return;
      final n = project.nodes[id];
      if (n == null) return;
      for (final childId in n.childrenIds) {
        collect(childId);
      }
    }

    collect(nodeId);

    final nodes = Map<String, MindNode>.from(project.nodes);
    _materializeTopBranchColorSlots(project, nodes);
    for (final id in toRemove) {
      nodes.remove(id);
    }

    final freshParent = nodes[parent.id]!;
    final siblings = List<String>.from(freshParent.childrenIds);
    final oldIndex = siblings.indexOf(nodeId);
    siblings.remove(nodeId);

    final now = DateTime.now().toUtc();
    nodes[freshParent.id] = freshParent.copyWith(
      childrenIds: siblings,
      updatedAt: now,
    );

    String nextSelected = freshParent.id;
    if (siblings.isNotEmpty && oldIndex >= 0) {
      nextSelected = siblings[oldIndex.clamp(0, siblings.length - 1)];
    }

    if (editingNodeId != null && toRemove.contains(editingNodeId)) {
      editingNodeId = null;
      editingReplaceInitialText = null;
    }
    if (_drillDownRootId != null && toRemove.contains(_drillDownRootId)) {
      _drillDownRootId = null;
    }
    final pruned = _pruneAnnotationsForRemovedNodes(project, toRemove);
    _setSingleSelectionInternal(nextSelected);
    _commitMutation(
      project.copyWith(
        nodes: nodes,
        relationships: pruned.relationships,
        boundaries: pruned.boundaries,
        summaries: pruned.summaries,
        updatedAt: now,
      ),
    );
    return true;
  }

  /// 防循环检查：判断 [candidateId] 是否位于 [ancestorId] 的子树中。
  bool isDescendant(String ancestorId, String candidateId) {
    final project = _activeProject;
    if (project == null) return false;
    final stack = <String>[ancestorId];
    final visited = <String>{};
    while (stack.isNotEmpty) {
      final currentId = stack.removeLast();
      if (!visited.add(currentId)) continue;
      final current = project.nodes[currentId];
      if (current == null) continue;
      for (final childId in current.childrenIds) {
        if (childId == candidateId) return true;
        stack.add(childId);
      }
    }
    return false;
  }

  /// 自动排版模式下移动节点：支持拖至目标上下边缘排序、拖至中间变更父节点，以及指定中心主题左/右侧分边（一步可撤销）。
  bool moveNode(
    String draggedId,
    String targetId,
    DropZone zone, {
    int? targetBranchSide,
  }) {
    final project = _activeProject;
    if (project == null) return false;
    if (draggedId == project.rootNodeId || draggedId == targetId) return false;
    if (isDescendant(draggedId, targetId)) return false;

    final dragged = project.nodes[draggedId];
    final target = project.nodes[targetId];
    if (dragged == null || target == null || dragged.parentId == null) {
      return false;
    }

    final effectiveZone =
        targetId == project.rootNodeId ? DropZone.inside : zone;

    final oldParent = project.nodes[dragged.parentId!];
    if (oldParent == null) return false;

    final nodes = Map<String, MindNode>.from(project.nodes);
    final now = DateTime.now().toUtc();
    final targetParentId =
        effectiveZone == DropZone.inside ? targetId : target.parentId!;
    _materializeTopBranchColorSlots(project, nodes);
    if (oldParent.id == project.rootNodeId ||
        targetParentId == project.rootNodeId) {
      _materializeMindMapBranchSides(project, nodes);
    }
    final priorSlot = _resolveEffectiveBranchSlot(project, nodes, draggedId);
    final freshDragged = nodes[draggedId]!;
    final freshOldParent = nodes[oldParent.id]!;
    final freshTargetForMeta = nodes[targetId]!;

    final oldChildren = List<String>.from(freshOldParent.childrenIds)
      ..remove(draggedId);
    nodes[freshOldParent.id] = freshOldParent.copyWith(
      childrenIds: oldChildren,
      updatedAt: now,
    );

    final normalizedSide =
        targetBranchSide == null ? null : (targetBranchSide < 0 ? -1 : 1);
    final bool parentChanged;

    if (effectiveZone == DropZone.inside) {
      final freshTarget = nodes[targetId]!;
      final targetChildren = List<String>.from(freshTarget.childrenIds)
        ..remove(draggedId)
        ..add(draggedId);
      final nextSide = targetId == project.rootNodeId ? normalizedSide : null;
      final sideChanged =
          nextSide != null && nextSide != freshDragged.branchSide;
      if (!freshDragged.isFreePositioned &&
          !sideChanged &&
          targetId == freshOldParent.id &&
          _sameStringList(targetChildren, freshOldParent.childrenIds)) {
        return false;
      }
      parentChanged = targetId != freshOldParent.id;
      nodes[targetId] = freshTarget.copyWith(
        childrenIds: targetChildren,
        isCollapsed: false,
        updatedAt: now,
      );
      var nextStyle = freshDragged.style.edgeStyle == EdgeStyle.none
          ? freshDragged.style.copyWith(edgeStyle: null)
          : freshDragged.style;
      if (targetId == project.rootNodeId) {
        if (nextStyle.branchColorSlot == null) {
          nextStyle = nextStyle.copyWith(
            branchColorSlot:
                priorSlot ?? _allocateNextTopBranchColorSlot(project, nodes),
          );
        }
      } else {
        nextStyle = nextStyle.copyWith(branchColorSlot: null);
      }
      nodes[draggedId] = freshDragged.copyWith(
        parentId: targetId,
        freePosition: null,
        branchSide: targetId == project.rootNodeId
            ? (normalizedSide ?? freshDragged.branchSide)
            : null,
        style: nextStyle,
        updatedAt: now,
      );
    } else {
      final newParentId = freshTargetForMeta.parentId!;
      final newParent = nodes[newParentId]!;
      final newChildren = List<String>.from(newParent.childrenIds);
      var targetIdx = newChildren.indexOf(targetId);
      if (targetIdx < 0) {
        newChildren.add(draggedId);
      } else {
        if (effectiveZone == DropZone.below) {
          targetIdx += 1;
        }
        newChildren.insert(targetIdx, draggedId);
      }
      final nextSide = newParentId == project.rootNodeId
          ? (normalizedSide ?? freshTargetForMeta.branchSide)
          : null;
      final sideChanged =
          nextSide != null && nextSide != freshDragged.branchSide;
      if (!freshDragged.isFreePositioned &&
          !sideChanged &&
          newParentId == freshOldParent.id &&
          _sameStringList(newChildren, freshOldParent.childrenIds)) {
        return false;
      }
      parentChanged = newParentId != freshOldParent.id;
      nodes[newParentId] = newParent.copyWith(
        childrenIds: newChildren,
        updatedAt: now,
      );
      var nextStyle = freshDragged.style.edgeStyle == EdgeStyle.none
          ? freshDragged.style.copyWith(edgeStyle: null)
          : freshDragged.style;
      if (newParentId == project.rootNodeId) {
        if (nextStyle.branchColorSlot == null) {
          nextStyle = nextStyle.copyWith(
            branchColorSlot:
                priorSlot ?? _allocateNextTopBranchColorSlot(project, nodes),
          );
        }
      } else {
        nextStyle = nextStyle.copyWith(branchColorSlot: null);
      }
      nodes[draggedId] = freshDragged.copyWith(
        parentId: newParentId,
        freePosition: null,
        branchSide: newParentId == project.rootNodeId ? nextSide : null,
        style: nextStyle,
        updatedAt: now,
      );
    }

    final nextSummaries = parentChanged
        ? _pruneSummariesForReparentedNodes(
            project.summaries,
            <String>{draggedId},
          )
        : project.summaries;
    _commitMutation(
      project.copyWith(
        nodes: nodes,
        summaries: nextSummaries,
        updatedAt: now,
      ),
    );
    return true;
  }

  /// 自动排版模式下将节点手动切换到中心主题左侧 (`-1`) 或右侧 (`1`) 排列，保持其余分支不跳边（一步可撤销）。
  bool setBranchSide(List<String> nodeIds, int side) {
    final project = _activeProject;
    final root = project?.rootNode;
    if (project == null || root == null || nodeIds.isEmpty) return false;

    final normalizedSide = side < 0 ? -1 : 1;
    final valid = nodeIds.where((id) {
      if (id == root.id) return false;
      final n = project.nodes[id];
      return n != null && n.parentId != null;
    }).toList();
    if (valid.isEmpty) return false;

    final currentLayout = const TreeLayoutEngine()
        .compute(project, overrideRootId: drillDownRootId);
    var hasEffectiveChange = false;
    for (final id in valid) {
      final n = project.nodes[id]!;
      final currentResolvedSide = currentLayout.branchSides[id] ?? 1;
      if (n.parentId != root.id ||
          n.isFreePositioned ||
          n.isFloating ||
          currentResolvedSide != normalizedSide ||
          n.branchSide != normalizedSide) {
        hasEffectiveChange = true;
        break;
      }
    }
    if (!hasEffectiveChange) return false;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    final validSet = valid.toSet();

    // 固化其余自动一级分支的当前分边，防止单分支拖到另一侧时导致其他未指定分支意外换边
    for (final cid in root.childrenIds) {
      if (validSet.contains(cid)) continue;
      final sibling = nodes[cid];
      if (sibling == null ||
          sibling.isFreePositioned ||
          sibling.branchSide != null) {
        continue;
      }
      final curSide = (currentLayout.branchSides[cid] ?? 1) < 0 ? -1 : 1;
      nodes[cid] = sibling.copyWith(branchSide: curSide);
    }

    final reparentedIds = <String>{};
    for (final id in valid) {
      final node = nodes[id]!;
      if (node.parentId != root.id) {
        reparentedIds.add(id);
        final oldParent = nodes[node.parentId!];
        if (oldParent != null) {
          nodes[oldParent.id] = oldParent.copyWith(
            childrenIds:
                oldParent.childrenIds.where((cid) => cid != id).toList(),
            updatedAt: now,
          );
        }
      }
      nodes[id] = node.copyWith(
        parentId: root.id,
        freePosition: null,
        branchSide: normalizedSide,
        style: node.style.edgeStyle == EdgeStyle.none
            ? node.style.copyWith(edgeStyle: null)
            : node.style,
        updatedAt: now,
      );
    }

    final freshRoot = nodes[root.id]!;
    final rootChildren = List<String>.from(freshRoot.childrenIds);
    for (final id in valid) {
      if (!rootChildren.contains(id)) {
        rootChildren.add(id);
      }
    }
    nodes[root.id] = freshRoot.copyWith(
      childrenIds: rootChildren,
      isCollapsed: false,
      updatedAt: now,
    );

    final nextSummaries = _pruneSummariesForReparentedNodes(
      project.summaries,
      reparentedIds,
    );
    _commitMutation(
      project.copyWith(
        nodes: nodes,
        summaries: nextSummaries,
        updatedAt: now,
      ),
    );
    return true;
  }

  /// 自动排版模式下批量移动多个选中节点到目标落点（一步可撤销，自动防循环嵌套）。
  bool moveNodes(
    List<String> draggedIds,
    String targetId,
    DropZone zone, {
    int? targetBranchSide,
  }) {
    final project = _activeProject;
    if (project == null || draggedIds.isEmpty) return false;
    final candidates = draggedIds.where((id) {
      if (id == project.rootNodeId || id == targetId) return false;
      if (isDescendant(id, targetId)) return false;
      final n = project.nodes[id];
      return n != null && n.parentId != null;
    });
    final valid = _dedupeTopLevelIds(project, candidates);
    if (valid.isEmpty) return false;
    if (valid.length == 1) {
      return moveNode(
        valid.first,
        targetId,
        zone,
        targetBranchSide: targetBranchSide,
      );
    }

    final target = project.nodes[targetId];
    if (target == null) return false;
    final effectiveZone =
        targetId == project.rootNodeId ? DropZone.inside : zone;
    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    final validSet = valid.toSet();
    final normalizedSide =
        targetBranchSide == null ? null : (targetBranchSide < 0 ? -1 : 1);
    final newParentId =
        effectiveZone == DropZone.inside ? targetId : target.parentId!;
    _materializeTopBranchColorSlots(project, nodes);
    if (newParentId == project.rootNodeId ||
        valid.any((id) => nodes[id]!.parentId == project.rootNodeId)) {
      _materializeMindMapBranchSides(project, nodes);
    }
    final priorSlots = <String, int?>{
      for (final id in valid)
        id: _resolveEffectiveBranchSlot(project, nodes, id),
    };
    final reparentedIds = valid
        .where((id) => nodes[id]!.parentId != newParentId)
        .toSet();
    final freshTargetMeta = nodes[targetId]!;

    for (final id in valid) {
      final pid = nodes[id]!.parentId!;
      final oldParent = nodes[pid];
      if (oldParent == null) continue;
      nodes[pid] = oldParent.copyWith(
        childrenIds: oldParent.childrenIds
            .where((cid) => !validSet.contains(cid))
            .toList(),
        updatedAt: now,
      );
    }

    final newParent = nodes[newParentId]!;
    final nextChildren = List<String>.from(newParent.childrenIds);
    if (effectiveZone == DropZone.inside) {
      nextChildren.addAll(valid);
    } else {
      var idx = nextChildren.indexOf(targetId);
      if (idx < 0) {
        nextChildren.addAll(valid);
      } else {
        if (effectiveZone == DropZone.below) idx += 1;
        nextChildren.insertAll(idx, valid);
      }
    }
    nodes[newParentId] = newParent.copyWith(
      childrenIds: nextChildren,
      isCollapsed:
          effectiveZone == DropZone.inside ? false : newParent.isCollapsed,
      updatedAt: now,
    );

    for (final id in valid) {
      final n = nodes[id]!;
      final nextSide = newParentId == project.rootNodeId
          ? (normalizedSide ??
              (effectiveZone == DropZone.inside
                  ? n.branchSide
                  : freshTargetMeta.branchSide))
          : null;
      var nextStyle = n.style.edgeStyle == EdgeStyle.none
          ? n.style.copyWith(edgeStyle: null)
          : n.style;
      if (newParentId == project.rootNodeId) {
        if (nextStyle.branchColorSlot == null) {
          nextStyle = nextStyle.copyWith(
            branchColorSlot: priorSlots[id] ??
                _allocateNextTopBranchColorSlot(project, nodes),
          );
        }
      } else {
        nextStyle = nextStyle.copyWith(branchColorSlot: null);
      }
      nodes[id] = n.copyWith(
        parentId: newParentId,
        freePosition: null,
        branchSide: nextSide,
        style: nextStyle,
        updatedAt: now,
      );
    }

    final nextSummaries = _pruneSummariesForReparentedNodes(
      project.summaries,
      reparentedIds,
    );
    _commitMutation(
      project.copyWith(
        nodes: nodes,
        summaries: nextSummaries,
        updatedAt: now,
      ),
    );
    return true;
  }

  /// 开始自由拖动：支持单节点或多选节点同步拖动，只有移动超过阈值才锁定自由定位。
  void beginFreeDrag(
    String nodeId,
    Offset initialRelativePosition, {
    Map<String, Offset>? multiOrigins,
  }) {
    _freeDragStartSnapshot = _activeProject;
    _freeDragNodeId = nodeId;
    _freeDragOrigins = multiOrigins != null && multiOrigins.length > 1
        ? Map<String, Offset>.from(multiOrigins)
        : <String, Offset>{nodeId: initialRelativePosition};
    _freeDragAccumulatedDelta = Offset.zero;
    _freeDragActivated = false;
  }

  /// 自由拖动过程中实时更新该节点（或多选顶层节点）相对于各自父节点的坐标偏移。
  void updateFreePositionLive(String nodeId, Offset worldDelta) {
    final project = _activeProject;
    if (project == null || _freeDragNodeId != nodeId) return;
    if (worldDelta == Offset.zero) return;

    _freeDragAccumulatedDelta += worldDelta;
    if (!_freeDragActivated &&
        _freeDragAccumulatedDelta.distance <
            MindMapController._freeDragActivationThreshold) {
      return;
    }

    _freeDragActivated = true;
    final nodes = Map<String, MindNode>.from(project.nodes);
    var changed = false;
    for (final entry in _freeDragOrigins.entries) {
      final target = project.nodes[entry.key];
      if (target == null) continue;
      nodes[entry.key] = target.copyWith(
        freePosition: entry.value + _freeDragAccumulatedDelta,
      );
      changed = true;
    }
    if (!changed) return;
    _activeProject = project.copyWith(nodes: nodes);
    _safeNotify();
  }

  /// 结束自由拖动：若确实发生拖动，合并为一条撤销记录并触发防抖保存。
  void endFreeDrag() {
    final snapshot = _freeDragStartSnapshot;
    final project = _activeProject;
    final activated = _freeDragActivated;
    _freeDragStartSnapshot = null;
    _freeDragNodeId = null;
    _freeDragOrigins = const <String, Offset>{};
    _freeDragAccumulatedDelta = Offset.zero;
    _freeDragActivated = false;
    if (!activated || snapshot == null || project == null) return;

    final stamped = project.copyWith(updatedAt: DateTime.now().toUtc());
    _activeProject = stamped;
    _pushUndo(snapshot);
    _redoStack.clear();
    _updateIndexSummaryFor(stamped);
    _scheduleSave();
    _safeNotify();
  }

  /// 将一个或多个自由节点连接到指定上一级父节点（自动防自连与循环嵌套，一步可撤销）：
  /// - 清除 `EdgeStyle.none` 恢复正式分支连线；
  /// - 自动排版模式下清空 `freePosition` 整齐并入目标父节点分支；
  /// - 自由排版模式下可传入 `preservedRelativePositions` 保持节点当前视觉坐标不变并拉出连线；
  /// - 若目标父节点处于折叠状态，自动展开以确保连接后的子节点立即可见。
  bool attachFloatingNodesToParent(
    List<String> nodeIds,
    String targetParentId, {
    Map<String, Offset>? preservedRelativePositions,
  }) {
    final project = _activeProject;
    if (project == null || nodeIds.isEmpty) return false;
    final targetParent = project.nodes[targetParentId];
    if (targetParent == null) return false;

    final candidates = <String>[];
    final seen = <String>{};
    for (final id in nodeIds) {
      if (!seen.add(id)) continue;
      if (id == project.rootNodeId || id == targetParentId) continue;
      if (isDescendant(id, targetParentId)) continue;
      final node = project.nodes[id];
      if (node == null || node.parentId == null) continue;
      // 仅允许本身为自由节点，或目标父节点不同于原父节点时执行连接
      if (!node.isFloating && node.parentId == targetParentId) continue;
      candidates.add(id);
    }
    final valid = _dedupeTopLevelIds(project, candidates);
    if (valid.isEmpty) return false;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    final validSet = valid.toSet();
    final reparentedIds = valid
        .where((id) => nodes[id]!.parentId != targetParentId)
        .toSet();

    for (final id in valid) {
      final pid = nodes[id]!.parentId!;
      final oldParent = nodes[pid];
      if (oldParent == null) continue;
      nodes[pid] = oldParent.copyWith(
        childrenIds: oldParent.childrenIds
            .where((cid) => !validSet.contains(cid))
            .toList(),
        updatedAt: now,
      );
    }

    final freshTarget = nodes[targetParentId]!;
    final nextChildren = List<String>.from(freshTarget.childrenIds)
      ..addAll(valid);
    nodes[targetParentId] = freshTarget.copyWith(
      childrenIds: nextChildren,
      isCollapsed: false,
      updatedAt: now,
    );

    for (final id in valid) {
      final n = nodes[id]!;
      final preservedPos = preservedRelativePositions?[id];
      var nextStyle = n.style.edgeStyle == EdgeStyle.none
          ? n.style.copyWith(edgeStyle: null)
          : n.style;
      if (targetParentId != project.rootNodeId) {
        nextStyle = nextStyle.copyWith(branchColorSlot: null);
      }
      nodes[id] = n.copyWith(
        parentId: targetParentId,
        freePosition: preservedPos,
        style: nextStyle,
        updatedAt: now,
      );
    }

    final nextSummaries = _pruneSummariesForReparentedNodes(
      project.summaries,
      reparentedIds,
    );
    _commitMutation(
      project.copyWith(
        nodes: nodes,
        summaries: nextSummaries,
        updatedAt: now,
      ),
    );
    if (valid.length == 1) {
      _setSingleSelectionInternal(valid.first);
    } else {
      _selectedNodeIds
        ..clear()
        ..addAll(valid);
      selectedNodeId = valid.first;
    }
    _safeNotify();
    return true;
  }

  /// 断开一个或多个已连接节点与上一级父节点的连线，原地转为独立自由节点（保留整棵子分支，一步可撤销）。
  bool detachNodesToFloating(
    List<String> nodeIds, {
    Map<String, Offset>? relativeToRootPositions,
  }) {
    final project = _activeProject;
    final root = project?.rootNode;
    if (project == null || root == null || nodeIds.isEmpty) return false;

    final rawSet = nodeIds.toSet();
    final valid = <String>[];
    final seen = <String>{};
    for (final id in nodeIds) {
      if (!seen.add(id)) continue;
      if (id == project.rootNodeId) continue;
      final node = project.nodes[id];
      if (node == null || node.parentId == null || node.isFloating) continue;
      // 若某个祖先已在本次断开列表内，保持其挂在祖先下方，只断开最顶层分支头
      var hasSelectedAncestor = false;
      var cursor = node.parentId;
      while (cursor != null) {
        if (rawSet.contains(cursor)) {
          hasSelectedAncestor = true;
          break;
        }
        cursor = project.nodes[cursor]?.parentId;
      }
      if (!hasSelectedAncestor) {
        valid.add(id);
      }
    }
    if (valid.isEmpty) return false;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    final validSet = valid.toSet();
    _materializeTopBranchColorSlots(project, nodes);
    final effectiveSlots = <String, int?>{
      for (final id in valid)
        id: _resolveEffectiveBranchSlot(project, nodes, id),
    };

    for (final id in valid) {
      final pid = nodes[id]!.parentId!;
      final oldParent = nodes[pid];
      if (oldParent == null) continue;
      nodes[pid] = oldParent.copyWith(
        childrenIds: oldParent.childrenIds
            .where((cid) => !validSet.contains(cid))
            .toList(),
        updatedAt: now,
      );
    }

    final freshRoot = nodes[root.id]!;
    final nextRootChildren = List<String>.from(freshRoot.childrenIds)
      ..removeWhere(validSet.contains)
      ..addAll(valid);
    nodes[root.id] = freshRoot.copyWith(
      childrenIds: nextRootChildren,
      isCollapsed: false,
      updatedAt: now,
    );

    for (var i = 0; i < valid.length; i++) {
      final id = valid[i];
      final n = nodes[id]!;
      final targetPos = relativeToRootPositions?[id] ??
          n.freePosition ??
          Offset(240.0, 90.0 + i * 72.0);
      nodes[id] = n.copyWith(
        parentId: root.id,
        freePosition: targetPos,
        branchSide: null,
        style: n.style.copyWith(
          edgeStyle: EdgeStyle.none,
          branchColorSlot: effectiveSlots[id],
        ),
        updatedAt: now,
      );
    }

    final nextSummaries = _pruneSummariesForReparentedNodes(
      project.summaries,
      validSet,
    );
    _commitMutation(
      project.copyWith(
        nodes: nodes,
        summaries: nextSummaries,
        updatedAt: now,
      ),
    );
    if (valid.length == 1) {
      _setSingleSelectionInternal(valid.first);
    } else {
      _selectedNodeIds
        ..clear()
        ..addAll(valid);
      selectedNodeId = valid.first;
    }
    _safeNotify();
    return true;
  }

  /// 将单个自由定位节点恢复为自动排版（若是自由主题，同步恢复与上级的连线）。
  void resetNodeToAutoLayout(String nodeId) {
    final project = _activeProject;
    if (project == null) return;
    final node = project.nodes[nodeId];
    if (node == null || (!node.isFreePositioned && !node.isFloating)) return;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[nodeId] = node.copyWith(
      freePosition: null,
      style: node.style.edgeStyle == EdgeStyle.none
          ? node.style.copyWith(edgeStyle: null)
          : node.style,
      updatedAt: now,
    );
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  /// 全部归位：清除所有节点的自由坐标锁定，恢复整齐自动树排。
  void resetFreePositions() {
    final project = _activeProject;
    if (project == null || !hasAnyFreePositionedNodes) return;
    final now = DateTime.now().toUtc();
    final nodes = <String, MindNode>{};
    for (final entry in project.nodes.entries) {
      nodes[entry.key] = !entry.value.isFreePositioned
          ? entry.value
          : entry.value.copyWith(freePosition: null, updatedAt: now);
    }
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  /// 统一提交节点缩放宽度（用于 8 方向虚线框缩放松手后一次性原子提交，一步可撤销）：
  /// - 富内容节点（展开态图片/文件预览/清单/代码/书签/指标/标注）写入 `payload.displayWidth`；
  /// - 普通文本节点、收起态节点与卡片态文件节点写入 `style.fixedWidth`；
  /// - 若节点为自由定位且从左/上边缘拖动，可同步更新 `freePosition` 使对侧边缘原地锚定。
  bool resizeNodeWidth(
    String nodeId,
    double? newWidth, {
    Offset? updatedFreePosition,
  }) {
    final project = _activeProject;
    if (project == null) return false;
    final node = project.nodes[nodeId];
    if (node == null) return false;

    final usesPayloadWidth = node.kind != NodeKind.topic &&
        !node.isContentCollapsed &&
        !(node.kind == NodeKind.file &&
            (node.payload?.fileDisplayMode ?? FileNodeDisplayMode.badgeCard) ==
                FileNodeDisplayMode.badgeCard);

    final (double minW, double maxW) = switch (node.kind) {
      NodeKind.image => (140.0, 880.0),
      NodeKind.file => (180.0, 720.0),
      NodeKind.code => (208.0, 680.0),
      NodeKind.topic => (116.0, 760.0),
      _ => (176.0, 640.0),
    };
    final clampedW = newWidth?.clamp(minW, maxW);

    final now = DateTime.now().toUtc();
    final MindNode updated;
    if (usesPayloadWidth) {
      final basePayload = node.payload ?? NodePayload();
      updated = node.copyWith(
        payload: basePayload.copyWith(displayWidth: clampedW),
        freePosition: updatedFreePosition ?? node.freePosition,
        updatedAt: now,
      );
    } else {
      updated = node.copyWith(
        style: node.style.copyWith(fixedWidth: clampedW),
        freePosition: updatedFreePosition ?? node.freePosition,
        updatedAt: now,
      );
    }

    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[nodeId] = updated;
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    return true;
  }

  /// 复制节点视觉样式到格式刷剪贴板（用于跨节点一键粘贴样式）。
  bool copyNodeStyle(String nodeId) {
    final node = _activeProject?.nodes[nodeId];
    if (node == null) return false;
    _copiedNodeStyle = node.style;
    _safeNotify();
    return true;
  }

  /// 将格式刷已复制的样式批量粘贴到指定节点（保护自由节点/连接节点的 edgeStyle 不被误覆盖，一步可撤销）。
  int pasteNodeStyleToNodes(Iterable<String> nodeIds) {
    final project = _activeProject;
    final copied = _copiedNodeStyle;
    if (project == null || copied == null) return 0;

    final targets = nodeIds
        .where((id) => project.nodes.containsKey(id))
        .toSet()
        .toList();
    if (targets.isEmpty) return 0;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    for (final id in targets) {
      final target = nodes[id]!;
      nodes[id] = target.copyWith(
        style: target.style.appliedFromStyleSource(
          copied,
          targetIsFloating: target.isFloating,
          preserveEmoji: true,
        ),
        updatedAt: now,
      );
    }
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    return targets.length;
  }

  void addInkStroke(MindInkStroke stroke) {
    final project = _activeProject;
    if (project == null || stroke.id.isEmpty || stroke.points.isEmpty) return;
    if (stroke.scope != InkStrokeScope.canvas &&
        !project.nodes.containsKey(stroke.anchorNodeId)) {
      return;
    }
    _commitMutation(
      project.copyWith(
        inkStrokes: [...project.inkStrokes, stroke],
        updatedAt: DateTime.now().toUtc(),
      ),
    );
  }

  void removeInkStrokesByIds(Iterable<String> strokeIds) {
    final ids = strokeIds.toSet();
    if (ids.isEmpty) return;
    _removeMatchingInkStrokes((stroke) => ids.contains(stroke.id));
  }

  void clearInkStrokes({
    InkStrokeScope? scope,
    String? anchorNodeId,
    int? pageIndex,
  }) {
    _removeMatchingInkStrokes(
      (stroke) =>
          (scope == null || stroke.scope == scope) &&
          (anchorNodeId == null || stroke.anchorNodeId == anchorNodeId) &&
          (pageIndex == null || stroke.pageIndex == pageIndex),
    );
  }

  void _removeMatchingInkStrokes(bool Function(MindInkStroke) matches) {
    final project = _activeProject;
    if (project == null || !project.inkStrokes.any(matches)) return;
    _commitMutation(
      project.copyWith(
        inkStrokes: project.inkStrokes.where((s) => !matches(s)).toList(),
        updatedAt: DateTime.now().toUtc(),
      ),
    );
  }

  // ── M3：高级标注三件套（跨分支联系线 / 节点外框 / 概要）──────────────────────

  /// 在任意两个节点之间添加跨分支联系线（禁止自连，一步可撤销）。
  String? addRelationship(
    String sourceNodeId,
    String targetNodeId, {
    String label = '联系',
    Offset? sourceAnchor,
    Offset? targetAnchor,
    String? colorHex,
    bool dashed = true,
  }) {
    final project = _activeProject;
    if (project == null || sourceNodeId == targetNodeId) return null;
    if (!project.nodes.containsKey(sourceNodeId) ||
        !project.nodes.containsKey(targetNodeId)) {
      return null;
    }
    final now = DateTime.now().toUtc();
    final id = 'rel_${MindMapController._uuid.v4().substring(0, 8)}';
    final rel = MindRelationship(
      id: id,
      sourceNodeId: sourceNodeId,
      targetNodeId: targetNodeId,
      label: label.trim(),
      sourceAnchor: sourceAnchor,
      targetAnchor: targetAnchor,
      colorHex: colorHex,
      dashed: dashed,
    );
    _commitMutation(
      project.copyWith(
        relationships: <MindRelationship>[...project.relationships, rel],
        updatedAt: now,
      ),
    );
    return id;
  }

  /// 更新联系线起止节点、自定义接入方向锚点、文字、弧度偏移、颜色或虚线状态。
  void updateRelationship(
    String relationshipId, {
    String? sourceNodeId,
    String? targetNodeId,
    Offset? sourceAnchor,
    Offset? targetAnchor,
    bool clearSourceAnchor = false,
    bool clearTargetAnchor = false,
    String? label,
    Offset? controlOffset,
    String? colorHex,
    bool clearColor = false,
    bool? dashed,
    bool recordUndo = true,
  }) {
    final project = _activeProject;
    if (project == null) return;
    final idx = project.relationships.indexWhere((r) => r.id == relationshipId);
    if (idx < 0) return;

    final current = project.relationships[idx];
    final nextSourceId = sourceNodeId ?? current.sourceNodeId;
    final nextTargetId = targetNodeId ?? current.targetNodeId;
    if (nextSourceId == nextTargetId ||
        !project.nodes.containsKey(nextSourceId) ||
        !project.nodes.containsKey(nextTargetId)) {
      return;
    }

    final next = current.copyWith(
      sourceNodeId: nextSourceId,
      targetNodeId: nextTargetId,
      sourceAnchor: clearSourceAnchor
          ? null
          : (sourceAnchor ?? current.sourceAnchor),
      targetAnchor: clearTargetAnchor
          ? null
          : (targetAnchor ?? current.targetAnchor),
      label: label,
      controlOffset: controlOffset,
      colorHex: clearColor ? null : (colorHex ?? current.colorHex),
      dashed: dashed,
    );
    final list = List<MindRelationship>.from(project.relationships);
    list[idx] = next;
    final now = DateTime.now().toUtc();
    final updated = project.copyWith(relationships: list, updatedAt: now);
    if (recordUndo) {
      _commitMutation(updated);
    } else {
      _activeProject = updated;
      _scheduleSave();
      _safeNotify();
    }
  }

  void deleteRelationship(String relationshipId) {
    final project = _activeProject;
    if (project == null) return;
    final list =
        project.relationships.where((r) => r.id != relationshipId).toList();
    if (list.length == project.relationships.length) return;
    _commitMutation(
      project.copyWith(
        relationships: list,
        updatedAt: DateTime.now().toUtc(),
      ),
    );
  }

  /// 为指定节点（或当前多选节点）添加一个外框，包裹其可见子分支（一步可撤销）。
  String? addBoundaryForNodes(
    Iterable<String> nodeIds, {
    String title = '外框分组',
    String? colorHex,
  }) {
    final project = _activeProject;
    if (project == null) return null;
    final valid = nodeIds
        .where((id) => project.nodes.containsKey(id))
        .toSet()
        .toList();
    if (valid.isEmpty) return null;

    final now = DateTime.now().toUtc();
    final id = 'bnd_${MindMapController._uuid.v4().substring(0, 8)}';
    final boundary = MindBoundary(
      id: id,
      nodeIds: valid,
      title: title.trim().isEmpty ? '外框分组' : title.trim(),
      colorHex: colorHex,
    );
    _commitMutation(
      project.copyWith(
        boundaries: <MindBoundary>[...project.boundaries, boundary],
        updatedAt: now,
      ),
    );
    return id;
  }

  void updateBoundary(
    String boundaryId, {
    String? title,
    String? colorHex,
    bool clearColor = false,
  }) {
    final project = _activeProject;
    if (project == null) return;
    final idx = project.boundaries.indexWhere((b) => b.id == boundaryId);
    if (idx < 0) return;
    final current = project.boundaries[idx];
    final next = current.copyWith(
      title: title?.trim(),
      colorHex: clearColor ? null : (colorHex ?? current.colorHex),
    );
    final list = List<MindBoundary>.from(project.boundaries);
    list[idx] = next;
    _commitMutation(
      project.copyWith(
        boundaries: list,
        updatedAt: DateTime.now().toUtc(),
      ),
    );
  }

  void deleteBoundary(String boundaryId) {
    final project = _activeProject;
    if (project == null) return;
    final list = project.boundaries.where((b) => b.id != boundaryId).toList();
    if (list.length == project.boundaries.length) return;
    _commitMutation(
      project.copyWith(
        boundaries: list,
        updatedAt: DateTime.now().toUtc(),
      ),
    );
  }

  /// 为选中的节点（或同级节点组）添加花括号「概要」总结卡片（一步可撤销）。
  String? addSummaryForNodes(
    Iterable<String> nodeIds, {
    String title = '概要',
    String? colorHex,
  }) {
    final project = _activeProject;
    if (project == null) return null;
    final validNodes = nodeIds
        .map((id) => project.nodes[id])
        .whereType<MindNode>()
        .where((n) => !n.isRoot && n.parentId != null)
        .toList();
    if (validNodes.isEmpty) return null;

    // 统一按首个选中节点的父节点筛选同级集合，并按 parent.childrenIds 顺序排列
    final parentId = validNodes.first.parentId!;
    final parent = project.nodes[parentId];
    if (parent == null) return null;
    final selectedSet = validNodes.map((n) => n.id).toSet();
    final orderedSiblings = parent.childrenIds
        .where(selectedSet.contains)
        .toList();
    if (orderedSiblings.isEmpty) return null;

    final now = DateTime.now().toUtc();
    final id = 'sum_${MindMapController._uuid.v4().substring(0, 8)}';
    final summary = MindSummary(
      id: id,
      parentId: parentId,
      childIds: orderedSiblings,
      title: title.trim().isEmpty ? '概要' : title.trim(),
      colorHex: colorHex,
    );
    _commitMutation(
      project.copyWith(
        summaries: <MindSummary>[...project.summaries, summary],
        updatedAt: now,
      ),
    );
    return id;
  }

  void updateSummary(
    String summaryId, {
    String? title,
    String? colorHex,
    bool clearColor = false,
  }) {
    final project = _activeProject;
    if (project == null) return;
    final idx = project.summaries.indexWhere((s) => s.id == summaryId);
    if (idx < 0) return;
    final current = project.summaries[idx];
    final next = current.copyWith(
      title: title?.trim().isEmpty == true ? '概要' : title?.trim(),
      colorHex: clearColor ? null : (colorHex ?? current.colorHex),
    );
    final list = List<MindSummary>.from(project.summaries);
    list[idx] = next;
    _commitMutation(
      project.copyWith(
        summaries: list,
        updatedAt: DateTime.now().toUtc(),
      ),
    );
  }

  void deleteSummary(String summaryId) {
    final project = _activeProject;
    if (project == null) return;
    final list = project.summaries.where((s) => s.id != summaryId).toList();
    if (list.length == project.summaries.length) return;
    _commitMutation(
      project.copyWith(
        summaries: list,
        updatedAt: DateTime.now().toUtc(),
      ),
    );
  }

  // ── M4：画布内查找替换与专注当前分支（Drill Down）─────────────────────────

  /// 进入专注当前分支视图：画布仅排版与显示该节点及其全部子孙。
  bool enterDrillDown(String nodeId) {
    final project = _activeProject;
    if (project == null) return false;
    final node = project.nodes[nodeId];
    if (node == null || node.isRoot) return false;

    if (node.isCollapsed) {
      final now = DateTime.now().toUtc();
      final nodes = Map<String, MindNode>.from(project.nodes);
      nodes[nodeId] = node.copyWith(isCollapsed: false, updatedAt: now);
      _activeProject = project.copyWith(nodes: nodes, updatedAt: now);
      _scheduleSave();
    }
    _drillDownRootId = nodeId;
    _setSingleSelectionInternal(nodeId);
    _safeNotify();
    return true;
  }

  /// 退出专注分支视图（传 `toAncestorId` 可逐级跳回指定祖先节点；回到根节点则退出专注模式）。
  bool exitDrillDown({String? toAncestorId}) {
    final current = drillDownRootId;
    if (current == null) return false;
    final project = _activeProject;
    if (toAncestorId != null &&
        project != null &&
        toAncestorId != project.rootNodeId &&
        project.nodes.containsKey(toAncestorId)) {
      _drillDownRootId = toAncestorId;
      _setSingleSelectionInternal(toAncestorId);
    } else {
      _drillDownRootId = null;
    }
    _safeNotify();
    return true;
  }

  /// 返回从项目根节点到当前专注分支节点的面包屑路径。
  List<MindNode> drillDownBreadcrumb() {
    final project = _activeProject;
    final focusId = drillDownRootId;
    if (project == null || focusId == null) return const <MindNode>[];
    final path = <MindNode>[];
    var cursor = project.nodes[focusId];
    final seen = <String>{};
    while (cursor != null && seen.add(cursor.id)) {
      path.add(cursor);
      cursor = cursor.parentId == null ? null : project.nodes[cursor.parentId!];
    }
    return path.reversed.toList();
  }

  /// 设置或清除画布查找高亮集合（不产生撤销记录）。
  void setSearchHighlights(Set<String> ids, {String? activeId}) {
    _searchHighlightedNodeIds = Set<String>.unmodifiable(ids);
    _searchActiveMatchId = activeId;
    _safeNotify();
  }

  void clearSearchHighlights() {
    if (_searchHighlightedNodeIds.isEmpty && _searchActiveMatchId == null) {
      return;
    }
    _searchHighlightedNodeIds = const <String>{};
    _searchActiveMatchId = null;
    _safeNotify();
  }

  /// 设置画布聚光灯状态筛选条件（仅视口态，不产生撤销记录）。
  void setSpotlightFilter(CanvasNodeFilter filter) {
    if (_spotlightFilter == filter) return;
    _spotlightFilter = filter;
    _safeNotify();
  }

  /// 切换画布聚光灯标签筛选（仅视口态，不产生撤销记录）。
  void toggleSpotlightTag(String tag) {
    final trimmed = tag.trim();
    if (trimmed.isEmpty) return;
    final next = Set<String>.from(_spotlightTags);
    if (!next.remove(trimmed)) {
      next.add(trimmed);
    }
    _spotlightTags = Set<String>.unmodifiable(next);
    _safeNotify();
  }

  /// 切换画布聚光灯优先级筛选（仅视口态，不产生撤销记录）。
  void toggleSpotlightPriority(NodePriority priority) {
    final next = Set<NodePriority>.from(_spotlightPriorities);
    if (!next.remove(priority)) {
      next.add(priority);
    }
    _spotlightPriorities = Set<NodePriority>.unmodifiable(next);
    _safeNotify();
  }

  /// 切换画布聚光灯展示模式：淡化（dim）或隔离（isolate），不产生撤销记录。
  void setSpotlightDisplayMode(SpotlightDisplayMode mode) {
    if (_spotlightDisplayMode == mode) return;
    _spotlightDisplayMode = mode;
    _safeNotify();
  }

  /// 清空全部画布聚光灯筛选条件（不产生撤销记录）。
  void clearSpotlightFilters() {
    if (!hasActiveSpotlightFilter &&
        _spotlightDisplayMode == SpotlightDisplayMode.dim) {
      return;
    }
    _spotlightFilter = CanvasNodeFilter.all;
    _spotlightTags = const <String>{};
    _spotlightPriorities = const <NodePriority>{};
    _spotlightDisplayMode = SpotlightDisplayMode.dim;
    _safeNotify();
  }

  /// 计算当前激活的聚光灯筛选命中的节点 ID 集合。
  Set<String> computeSpotlightMatchedNodeIds() {
    if (!hasActiveSpotlightFilter) return const <String>{};
    return findMatchingNodeIds(
      '',
      filter: _spotlightFilter,
      tags: _spotlightTags,
      priorities: _spotlightPriorities,
    ).toSet();
  }

  /// 计算隔离模式（isolate）下需要保留渲染的节点 ID 集合（命中节点 + 到当前根节点的祖先路径）。
  Set<String> computeSpotlightVisibleNodeIds() {
    final project = _activeProject;
    if (project == null || !hasActiveSpotlightFilter) {
      return const <String>{};
    }
    final rootId = drillDownRootId ?? project.rootNodeId;
    final matched = computeSpotlightMatchedNodeIds();
    final visible = <String>{rootId};
    for (final id in matched) {
      var cursor = project.nodes[id];
      final guard = <String>{};
      while (cursor != null && guard.add(cursor.id)) {
        visible.add(cursor.id);
        if (cursor.id == rootId || cursor.parentId == null) break;
        cursor = project.nodes[cursor.parentId!];
      }
    }
    return visible;
  }

  /// 按关键字（匹配标题、备注或标签）与状态/标签/优先级筛选当前画布可见子树中的所有命中节点（前序遍历）。
  List<String> findMatchingNodeIds(
    String query, {
    CanvasNodeFilter filter = CanvasNodeFilter.all,
    Set<String> tags = const <String>{},
    Set<NodePriority> priorities = const <NodePriority>{},
  }) {
    final project = _activeProject;
    if (project == null) return const <String>[];
    final q = query.trim().toLowerCase();
    final normalizedTags =
        tags.map((t) => t.trim().toLowerCase()).where((t) => t.isNotEmpty).toSet();
    final rootId = drillDownRootId ?? project.rootNodeId;

    final out = <String>[];
    final visited = <String>{};
    void walk(String id) {
      if (!visited.add(id)) return;
      final node = project.nodes[id];
      if (node == null) return;

      final passesFilter = switch (filter) {
        CanvasNodeFilter.all => true,
        CanvasNodeFilter.undoneTasks => node.isTask && !node.isDone,
        CanvasNodeFilter.deliverables => node.isDeliverable,
        CanvasNodeFilter.media =>
          node.kind == NodeKind.image || node.kind == NodeKind.file,
        CanvasNodeFilter.floating => node.isFloating,
      };
      final passesTags = normalizedTags.isEmpty ||
          node.tags.any((t) => normalizedTags.contains(t.toLowerCase()));
      final passesPriority = priorities.isEmpty ||
          (node.priority != null && priorities.contains(node.priority));
      final passesQuery = q.isEmpty ||
          node.title.toLowerCase().contains(q) ||
          node.note.toLowerCase().contains(q) ||
          node.tags.any((t) => t.toLowerCase().contains(q));
      if (passesFilter && passesTags && passesPriority && passesQuery) {
        out.add(id);
      }
      for (final cid in node.childrenIds) {
        walk(cid);
      }
    }

    walk(rootId);
    return out;
  }

  /// 替换单个节点标题中的匹配文本（大小写不敏感，一步可撤销）。
  bool replaceInNodeTitle(String nodeId, String query, String replacement) {
    final project = _activeProject;
    if (project == null || query.isEmpty) return false;
    final node = project.nodes[nodeId];
    if (node == null) return false;
    final pattern = RegExp(RegExp.escape(query), caseSensitive: false);
    if (!pattern.hasMatch(node.title)) return false;
    final nextTitle = node.title.replaceAll(pattern, replacement);
    if (nextTitle == node.title) return false;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[nodeId] = node.copyWith(title: nextTitle, updatedAt: now);
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    return true;
  }

  /// 批量替换当前命中节点标题中的匹配文本（合并为一次可撤销提交）。
  int replaceAllInTitles(
    String query,
    String replacement, {
    CanvasNodeFilter filter = CanvasNodeFilter.all,
  }) {
    final project = _activeProject;
    if (project == null || query.isEmpty) return 0;
    final ids = findMatchingNodeIds(query, filter: filter);
    if (ids.isEmpty) return 0;

    final pattern = RegExp(RegExp.escape(query), caseSensitive: false);
    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    var count = 0;
    for (final id in ids) {
      final n = nodes[id];
      if (n == null || !pattern.hasMatch(n.title)) continue;
      final nextTitle = n.title.replaceAll(pattern, replacement);
      if (nextTitle != n.title) {
        nodes[id] = n.copyWith(title: nextTitle, updatedAt: now);
        count++;
      }
    }
    if (count == 0) return 0;
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    return count;
  }

  // ── M6：同项目多画布标签页管理（新建 / 切换 / 重命名 / 删除）────────────────

  List<MindCanvasSheet> get activeProjectSheets =>
      _activeProject?.resolvedSheets ?? const <MindCanvasSheet>[];

  String? get activeSheetId => _activeProject?.activeSheetId;

  /// 在当前项目下新建一张独立画布并立即切换过去。
  String? addSheet({String? title}) {
    final project = _activeProject;
    if (project == null) return null;
    final synced = List<MindCanvasSheet>.from(project.resolvedSheets);
    final now = DateTime.now().toUtc();
    final newId = 'sheet_${MindMapController._uuid.v4().substring(0, 8)}';
    final sheetTitle = (title?.trim().isNotEmpty ?? false)
        ? title!.trim()
        : '画布 ${synced.length + 1}';
    final rootId = 'root_$newId';
    final freshNodes = <String, MindNode>{
      rootId: MindNode(
        id: rootId,
        title: sheetTitle,
        createdAt: now,
        updatedAt: now,
      ),
    };
    final newSheet = MindCanvasSheet(
      id: newId,
      title: sheetTitle,
      rootNodeId: rootId,
      layoutMode: project.layoutMode,
      canvasStyle: project.canvasStyle,
      nodes: freshNodes,
    );
    synced.add(newSheet);

    _swapSheetUndoStacks(project.activeSheetId, newId);
    _pendingAiReview = null;
    _drillDownRootId = null;
    _searchHighlightedNodeIds = const <String>{};
    _searchActiveMatchId = null;
    editingNodeId = null;
    editingReplaceInitialText = null;
    _commitMutation(
      project.copyWith(
        activeSheetId: newId,
        rootNodeId: newSheet.rootNodeId,
        layoutMode: newSheet.layoutMode,
        canvasStyle: newSheet.canvasStyle,
        nodes: newSheet.nodes,
        relationships: const <MindRelationship>[],
        boundaries: const <MindBoundary>[],
        summaries: const <MindSummary>[],
        inkStrokes: newSheet.inkStrokes,
        sheets: synced,
        updatedAt: now,
      ),
    );
    _setSingleSelectionInternal(rootId);
    _safeNotify();
    return newId;
  }

  /// 切换到同项目下的指定画布标签页（自动保存当前画布快照并恢复目标画布数据）。
  bool switchSheet(String sheetId) {
    final project = _activeProject;
    if (project == null || project.activeSheetId == sheetId) return false;
    final synced = project.resolvedSheets;
    final targetIdx = synced.indexWhere((s) => s.id == sheetId);
    if (targetIdx < 0) return false;
    final target = synced[targetIdx];

    _swapSheetUndoStacks(project.activeSheetId, target.id);
    _pendingAiReview = null;
    _drillDownRootId = null;
    _searchHighlightedNodeIds = const <String>{};
    _searchActiveMatchId = null;
    editingNodeId = null;
    editingReplaceInitialText = null;

    _activeProject = project.copyWith(
      activeSheetId: target.id,
      rootNodeId: target.rootNodeId,
      layoutMode: target.layoutMode,
      canvasStyle: target.canvasStyle,
      nodes: target.nodes,
      relationships: target.relationships,
      boundaries: target.boundaries,
      summaries: target.summaries,
      inkStrokes: target.inkStrokes,
      sheets: synced,
      updatedAt: DateTime.now().toUtc(),
    );
    _setSingleSelectionInternal(target.rootNodeId);
    _scheduleSave();
    _bumpRevisionAndPublish(
      'sheet_switched',
      projectId: project.id,
      sheetId: target.id,
      nodeId: target.rootNodeId,
    );
    _safeNotify();
    return true;
  }

  /// 重命名指定画布标签页名称。
  bool renameSheet(String sheetId, String newTitle) {
    final project = _activeProject;
    final clean = newTitle.trim();
    if (project == null || clean.isEmpty) return false;
    final synced = List<MindCanvasSheet>.from(project.resolvedSheets);
    final idx = synced.indexWhere((s) => s.id == sheetId);
    if (idx < 0 || synced[idx].title == clean) return false;
    synced[idx] = synced[idx].copyWith(title: clean);
    _commitMutation(
      project.copyWith(
        sheets: synced,
        updatedAt: DateTime.now().toUtc(),
      ),
    );
    return true;
  }

  /// 删除指定画布（项目至少保留 1 张画布，删除当前活动画布时自动切换到相邻画布，一步可撤销）。
  bool deleteSheet(String sheetId) {
    final project = _activeProject;
    if (project == null) return false;
    final synced = List<MindCanvasSheet>.from(project.resolvedSheets);
    if (synced.length <= 1) return false;
    final idx = synced.indexWhere((s) => s.id == sheetId);
    if (idx < 0) return false;

    synced.removeAt(idx);
    _sheetUndoStacks.remove(sheetId);
    _sheetRedoStacks.remove(sheetId);
    final now = DateTime.now().toUtc();
    if (project.activeSheetId == sheetId) {
      final fallback = synced[idx > 0 ? idx - 1 : 0];
      _undoStack
        ..clear()
        ..addAll(
          _sheetUndoStacks.remove(fallback.id) ?? const <MindMapProject>[],
        );
      _redoStack
        ..clear()
        ..addAll(
          _sheetRedoStacks.remove(fallback.id) ?? const <MindMapProject>[],
        );
      _pendingAiReview = null;
      _drillDownRootId = null;
      _searchHighlightedNodeIds = const <String>{};
      _searchActiveMatchId = null;
      editingNodeId = null;
      editingReplaceInitialText = null;
      _commitMutation(
        project.copyWith(
          activeSheetId: fallback.id,
          rootNodeId: fallback.rootNodeId,
          layoutMode: fallback.layoutMode,
          canvasStyle: fallback.canvasStyle,
          nodes: fallback.nodes,
          relationships: fallback.relationships,
          boundaries: fallback.boundaries,
          summaries: fallback.summaries,
          inkStrokes: fallback.inkStrokes,
          sheets: synced,
          updatedAt: now,
        ),
      );
      _setSingleSelectionInternal(fallback.rootNodeId);
      _safeNotify();
    } else {
      _commitMutation(project.copyWith(sheets: synced, updatedAt: now));
    }
    return true;
  }

  /// 将选中非根节点及其整棵子分支提取为当前项目内的一张全新画布并切换打开（原画布保持完整，一步可撤销）。
  String? splitBranchToNewSheet(String nodeId) {
    final project = _activeProject;
    if (project == null) return null;
    final sourceRoot = project.nodes[nodeId];
    if (sourceRoot == null || sourceRoot.isRoot || nodeId == project.rootNodeId) {
      return null;
    }

    final now = DateTime.now().toUtc();
    final sheetId = 'sheet_${MindMapController._uuid.v4().substring(0, 8)}';
    final plainFirstLine = extractPlainFirstLine(sourceRoot.title).trim();
    final sheetTitle = plainFirstLine.isEmpty
        ? '新子图'
        : (plainFirstLine.length > 20
            ? '${plainFirstLine.substring(0, 19)}…'
            : plainFirstLine);

    final newRootId = 'root_$sheetId';
    final newNodes = <String, MindNode>{};
    final oldToNewId = <String, String>{};
    final visited = <String>{};

    String copySubtree(
      String srcId,
      String? newParentId, {
      required bool isSheetRoot,
    }) {
      visited.add(srcId);
      final src = project.nodes[srcId]!;
      final mappedId = isSheetRoot
          ? newRootId
          : 'node_${MindMapController._uuid.v4().substring(0, 8)}';
      oldToNewId[srcId] = mappedId;

      final mappedChildren = <String>[];
      for (final cid in src.childrenIds) {
        if (project.nodes.containsKey(cid) && !visited.contains(cid)) {
          mappedChildren.add(
            copySubtree(cid, mappedId, isSheetRoot: false),
          );
        }
      }

      final nextStyle = isSheetRoot && src.style.edgeStyle == EdgeStyle.none
          ? src.style.copyWith(edgeStyle: null)
          : src.style;

      newNodes[mappedId] = MindNode(
        id: mappedId,
        parentId: newParentId,
        childrenIds: mappedChildren,
        title: src.title,
        kind: src.kind,
        payload: src.payload,
        isContentCollapsed: src.isContentCollapsed,
        isTask: src.isTask,
        isDone: src.isDone,
        dueDate: src.dueDate,
        note: src.note,
        isCollapsed: isSheetRoot ? false : src.isCollapsed,
        freePosition: isSheetRoot ? null : src.freePosition,
        style: nextStyle,
        isDeliverable: src.isDeliverable,
        customProps: src.customProps,
        attachments: src.attachments,
        harness: null,
        createdAt: now,
        updatedAt: now,
      );
      return mappedId;
    }

    copySubtree(nodeId, null, isSheetRoot: true);

    final newRelationships = <MindRelationship>[];
    for (final rel in project.relationships) {
      final mappedSrc = oldToNewId[rel.sourceNodeId];
      final mappedDst = oldToNewId[rel.targetNodeId];
      if (mappedSrc != null && mappedDst != null && mappedSrc != mappedDst) {
        newRelationships.add(
          rel.copyWith(
            id: 'rel_${MindMapController._uuid.v4().substring(0, 8)}',
            sourceNodeId: mappedSrc,
            targetNodeId: mappedDst,
          ),
        );
      }
    }
    final newBoundaries = <MindBoundary>[];
    for (final b in project.boundaries) {
      final mapped = b.nodeIds
          .map((id) => oldToNewId[id])
          .whereType<String>()
          .toList();
      if (mapped.isNotEmpty) {
        newBoundaries.add(
          b.copyWith(
            id: 'bnd_${MindMapController._uuid.v4().substring(0, 8)}',
            nodeIds: mapped,
          ),
        );
      }
    }
    final newSummaries = <MindSummary>[];
    for (final s in project.summaries) {
      final mappedParent = oldToNewId[s.parentId];
      if (mappedParent == null) continue;
      final mappedChildren = s.childIds
          .map((id) => oldToNewId[id])
          .whereType<String>()
          .toList();
      if (mappedChildren.isNotEmpty) {
        newSummaries.add(
          s.copyWith(
            id: 'sum_${MindMapController._uuid.v4().substring(0, 8)}',
            parentId: mappedParent,
            childIds: mappedChildren,
          ),
        );
      }
    }

    final newSheet = MindCanvasSheet(
      id: sheetId,
      title: sheetTitle,
      rootNodeId: newRootId,
      layoutMode: project.layoutMode,
      canvasStyle: project.canvasStyle,
      nodes: newNodes,
      relationships: newRelationships,
      boundaries: newBoundaries,
      summaries: newSummaries,
      inkStrokes: [
        for (final stroke in project.inkStrokes)
          if (stroke.scope != InkStrokeScope.canvas &&
              oldToNewId.containsKey(stroke.anchorNodeId))
            stroke.copyWith(
              id: 'ink_${MindMapController._uuid.v4()}',
              anchorNodeId: oldToNewId[stroke.anchorNodeId],
            ),
      ],
    );

    final synced = List<MindCanvasSheet>.from(project.resolvedSheets)
      ..add(newSheet);

    _swapSheetUndoStacks(project.activeSheetId, sheetId);
    _pendingAiReview = null;
    _drillDownRootId = null;
    _searchHighlightedNodeIds = const <String>{};
    _searchActiveMatchId = null;
    editingNodeId = null;
    editingReplaceInitialText = null;
    _commitMutation(
      project.copyWith(
        activeSheetId: sheetId,
        rootNodeId: newSheet.rootNodeId,
        layoutMode: newSheet.layoutMode,
        canvasStyle: newSheet.canvasStyle,
        nodes: newSheet.nodes,
        relationships: newSheet.relationships,
        boundaries: newSheet.boundaries,
        summaries: newSheet.summaries,
        inkStrokes: newSheet.inkStrokes,
        sheets: synced,
        updatedAt: now,
      ),
    );
    _setSingleSelectionInternal(newRootId);
    _safeNotify();
    return sheetId;
  }

  /// 插入富内容节点（图片 / 文件 / 清单 / 代码 / 书签 / 指标 / 标注）：
  /// - 传 `parentId` 时作为其子节点；
  /// - 传 `floatingRelativeToRoot`（且 `parentId == null`）时作为画布独立自由节点。
  String? addRichNode({
    String? parentId,
    Offset? floatingRelativeToRoot,
    required NodeKind kind,
    required String title,
    required NodePayload payload,
    bool isContentCollapsed = false,
    bool startEdit = false,
  }) {
    final project = _activeProject;
    final root = project?.rootNode;
    if (project == null || root == null) return null;

    final isFloating = parentId == null && floatingRelativeToRoot != null;
    final targetParentId = parentId ?? root.id;
    final parent = project.nodes[targetParentId];
    if (parent == null) return null;

    final now = DateTime.now().toUtc();
    final newId = 'node_${MindMapController._uuid.v4().substring(0, 8)}';
    final cleanTitle = title.trim().isEmpty ? kind.label : title.trim();
    final nodes = Map<String, MindNode>.from(project.nodes);
    final isUnderRoot = !isFloating && targetParentId == project.rootNodeId;
    final NodeStyle nodeStyle;
    if (isFloating) {
      nodeStyle = const NodeStyle(edgeStyle: EdgeStyle.none);
    } else if (isUnderRoot) {
      _materializeTopBranchColorSlots(project, nodes);
      _materializeMindMapBranchSides(project, nodes);
      final nextSlot = _allocateNextTopBranchColorSlot(project, nodes);
      nodeStyle = NodeStyle(branchColorSlot: nextSlot);
    } else {
      nodeStyle = const NodeStyle();
    }
    final newNode = MindNode(
      id: newId,
      parentId: targetParentId,
      title: cleanTitle,
      kind: kind,
      payload: payload,
      isContentCollapsed: isContentCollapsed,
      freePosition: isFloating ? floatingRelativeToRoot : null,
      style: nodeStyle,
      createdAt: now,
      updatedAt: now,
    );

    final freshParent = nodes[targetParentId]!;
    nodes[newId] = newNode;
    nodes[targetParentId] = freshParent.copyWith(
      childrenIds: <String>[...freshParent.childrenIds, newId],
      isCollapsed: false,
      updatedAt: now,
    );

    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    _setSingleSelectionInternal(newId);
    if (startEdit) {
      editingNodeId = newId;
      editingReplaceInitialText = null;
    }
    _safeNotify();
    return newId;
  }

  /// 切换富内容节点的「收起收纳 / 展开」状态（支持单选与多选批量切换，一步可撤销）。
  void toggleNodeContentCollapsed(String nodeId, {bool? collapsed}) {
    final project = _activeProject;
    if (project == null) return;
    final targetIds = _resolveBatchTargetIds(nodeId);
    final richIds = targetIds.where((id) {
      final n = project.nodes[id];
      return n != null && n.supportsContentCollapse;
    }).toList();
    if (richIds.isEmpty) return;

    final primary = project.nodes[nodeId];
    final nextCollapsed = collapsed ??
        !(primary != null && primary.supportsContentCollapse
            ? primary.isContentCollapsed
            : project.nodes[richIds.first]!.isContentCollapsed);

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    var changed = false;
    for (final id in richIds) {
      final n = nodes[id]!;
      if (n.isContentCollapsed != nextCollapsed) {
        nodes[id] = n.copyWith(
          isContentCollapsed: nextCollapsed,
          updatedAt: now,
        );
        changed = true;
      }
    }
    if (!changed) return;
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  /// 切换文件节点的呈现形态（文件类型+文件名卡片 ↔ 直接内容预览），一步可撤销。
  void setFileNodeDisplayMode(String nodeId, FileNodeDisplayMode mode) {
    final project = _activeProject;
    if (project == null) return;
    final node = project.nodes[nodeId];
    if (node == null || node.kind != NodeKind.file) return;
    final payload = node.payload ?? NodePayload();
    if (payload.fileDisplayMode == mode && !node.isContentCollapsed) return;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[nodeId] = node.copyWith(
      isContentCollapsed: false,
      payload: payload.copyWith(fileDisplayMode: mode),
      updatedAt: now,
    );
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  /// 更新文件节点当前预览页码与探测到的总页数/宽高比（轻量翻页，不污染撤销栈）。
  void setFileNodePreviewPage(
    String nodeId,
    int page, {
    int? pageCount,
    double? aspectRatio,
  }) {
    final project = _activeProject;
    if (project == null) return;
    final node = project.nodes[nodeId];
    if (node == null || node.kind != NodeKind.file) return;
    final payload = node.payload ?? NodePayload();
    final maxPage = pageCount ?? payload.pageCount ?? 9999;
    final nextPage = page.clamp(1, maxPage < 1 ? 1 : maxPage);
    final nextPageCount = pageCount ?? payload.pageCount;
    final nextRatio = aspectRatio ?? payload.previewAspectRatio;
    if (payload.previewPage == nextPage &&
        payload.pageCount == nextPageCount &&
        payload.previewAspectRatio == nextRatio) {
      return;
    }

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[nodeId] = node.copyWith(
      payload: payload.copyWith(
        previewPage: nextPage,
        pageCount: nextPageCount,
        previewAspectRatio: nextRatio,
      ),
      updatedAt: now,
    );
    _activeProject = project.copyWith(nodes: nodes, updatedAt: now);
    _scheduleSave();
    _safeNotify();
  }

  /// 更新节点的扩展载荷（用于调整图片/预览宽度、重新绑定失效本地路径、补全尺寸或编辑功能节点内容）。
  void updateNodePayload(
    String nodeId,
    NodePayload payload, {
    String? title,
    String? note,
    bool recordUndo = true,
  }) {
    final project = _activeProject;
    if (project == null) return;
    final node = project.nodes[nodeId];
    if (node == null) return;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[nodeId] = node.copyWith(
      title: title ?? node.title,
      note: note ?? node.note,
      payload: payload,
      updatedAt: now,
    );
    final updated = project.copyWith(nodes: nodes, updatedAt: now);
    if (recordUndo) {
      _commitMutation(updated);
    } else {
      _activeProject = updated;
      _scheduleSave();
      _safeNotify();
    }
  }

  /// 勾选/取消勾选微型清单节点（`NodeKind.checklist`）中的单条待办，一步可撤销。
  void toggleChecklistItem(String nodeId, String itemId) {
    final project = _activeProject;
    if (project == null) return;
    final node = project.nodes[nodeId];
    if (node == null || node.kind != NodeKind.checklist) return;
    final p = node.payload;
    if (p == null || p.checklistItems.isEmpty) return;

    var changed = false;
    final nextItems = <NodeChecklistItem>[
      for (final item in p.checklistItems)
        if (item.id == itemId)
          () {
            changed = true;
            return item.copyWith(isDone: !item.isDone);
          }()
        else
          item,
    ];
    if (!changed) return;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[nodeId] = node.copyWith(
      payload: p.copyWith(checklistItems: nextItems),
      updatedAt: now,
    );
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
  }

  /// 按模板（单节点或整棵子树结构）一键插入到指定父节点下或画布空白处，一步可撤销。
  String? insertNodeTemplate(
    NodeTemplate template, {
    String? parentId,
    Offset? floatingRelativeToRoot,
  }) {
    final project = _activeProject;
    final root = project?.rootNode;
    if (project == null || root == null) return null;

    final isFloating = parentId == null && floatingRelativeToRoot != null;
    final targetParentId = parentId ?? root.id;
    final parent = project.nodes[targetParentId];
    if (parent == null) return null;

    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    final isUnderRoot = !isFloating && targetParentId == project.rootNodeId;
    int? topBranchColorSlot;
    if (isUnderRoot) {
      _materializeTopBranchColorSlots(project, nodes);
      _materializeMindMapBranchSides(project, nodes);
      topBranchColorSlot = _allocateNextTopBranchColorSlot(project, nodes);
    }

    String materialize(
      NodeTemplateNodeSpec spec,
      String pid, {
      Offset? freePos,
      bool detached = false,
      int? allocatedSlot,
    }) {
      final id = 'node_${MindMapController._uuid.v4().substring(0, 8)}';
      final childIds = <String>[];
      for (final c in spec.children) {
        childIds.add(materialize(c, id));
      }
      final NodeStyle nextStyle;
      if (detached) {
        nextStyle = spec.style.copyWith(edgeStyle: EdgeStyle.none);
      } else if (pid == project.rootNodeId) {
        nextStyle = spec.style.copyWith(branchColorSlot: allocatedSlot);
      } else {
        nextStyle = spec.style.copyWith(branchColorSlot: null);
      }
      nodes[id] = MindNode(
        id: id,
        parentId: pid,
        childrenIds: childIds,
        title: spec.title,
        kind: spec.kind,
        payload: spec.payload,
        isTask: spec.isTask,
        isDeliverable: spec.isDeliverable,
        note: spec.note,
        freePosition: freePos,
        style: nextStyle,
        createdAt: now,
        updatedAt: now,
      );
      return id;
    }

    final createdRootId = materialize(
      template.rootSpec,
      targetParentId,
      freePos: isFloating ? floatingRelativeToRoot : null,
      detached: isFloating,
      allocatedSlot: topBranchColorSlot,
    );
    final freshParent = nodes[targetParentId]!;
    nodes[targetParentId] = freshParent.copyWith(
      childrenIds: <String>[...freshParent.childrenIds, createdRootId],
      isCollapsed: false,
      updatedAt: now,
    );

    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    _setSingleSelectionInternal(createdRootId);
    _safeNotify();
    return createdRootId;
  }

  /// 将现有节点无损转换为目标类型（保留 id、父子层级、备注、属性、交付物与 Harness，一步可撤销）。
  bool convertNodeKind(String nodeId, NodeKind targetKind) {
    final project = _activeProject;
    if (project == null) return false;
    final node = project.nodes[nodeId];
    if (node == null || node.kind == targetKind) return false;

    final preview = previewConvertNodeKind(
      node,
      targetKind,
      generateFreshIds: true,
    );
    final now = DateTime.now().toUtc();
    final nodes = Map<String, MindNode>.from(project.nodes);
    nodes[nodeId] = preview.node.copyWith(
      isContentCollapsed: false,
      updatedAt: now,
    );
    _commitMutation(project.copyWith(nodes: nodes, updatedAt: now));
    return true;
  }

  /// 将任意节点（含其子树）保存为用户自定义模板并持久化到本机。
  NodeTemplate? saveNodeAsCustomTemplate(String nodeId, String templateName) {
    final project = _activeProject;
    if (project == null) return null;
    final node = project.nodes[nodeId];
    if (node == null) return null;

    NodeTemplateNodeSpec capture(String id, Set<String> visited) {
      visited.add(id);
      final n = project.nodes[id]!;
      return NodeTemplateNodeSpec(
        title: n.title,
        kind: n.kind,
        payload: n.payload,
        isTask: n.isTask,
        isDeliverable: n.isDeliverable,
        note: n.note,
        style: n.style,
        children: <NodeTemplateNodeSpec>[
          for (final cid in n.childrenIds)
            if (project.nodes.containsKey(cid) && !visited.contains(cid))
              capture(cid, visited),
        ],
      );
    }

    final cleanName = templateName.trim().isEmpty
        ? extractPlainFirstLine(node.title)
        : templateName.trim();
    final tpl = NodeTemplate(
      id: 'tpl_user_${MindMapController._uuid.v4().substring(0, 8)}',
      name: cleanName,
      description: node.hasChildren
          ? '自定义子树模板（${node.kind.label}）'
          : '自定义${node.kind.label}模板',
      category: NodeTemplateCategory.custom,
      primaryKind: node.kind,
      rootSpec: capture(nodeId, <String>{}),
    );
    _customTemplates = <NodeTemplate>[tpl, ..._customTemplates];
    _scheduleAppearanceSave();
    _safeNotify();
    return tpl;
  }

  void deleteCustomTemplate(String templateId) {
    final next = _customTemplates.where((e) => e.id != templateId).toList();
    if (next.length == _customTemplates.length) return;
    _customTemplates = next;
    _scheduleAppearanceSave();
    _safeNotify();
  }

  /// 定位任意节点前自动展开沿途已折叠的祖先分支，并单选该节点（返回是否展开了祖先）。
  bool revealNode(String nodeId) {
    final project = _activeProject;
    if (project == null || !project.nodes.containsKey(nodeId)) return false;

    final toExpand = <String>[];
    var cursor = project.nodes[nodeId]?.parentId;
    final guard = <String>{nodeId};
    while (cursor != null && guard.add(cursor)) {
      final parent = project.nodes[cursor];
      if (parent == null) break;
      if (parent.isCollapsed) {
        toExpand.add(cursor);
      }
      cursor = parent.parentId;
    }

    if (toExpand.isNotEmpty) {
      final now = DateTime.now().toUtc();
      final nodes = Map<String, MindNode>.from(project.nodes);
      for (final id in toExpand) {
        nodes[id] = nodes[id]!.copyWith(isCollapsed: false, updatedAt: now);
      }
      _activeProject = project.copyWith(nodes: nodes, updatedAt: now);
      _scheduleSave();
    }

    _setSingleSelectionInternal(nodeId);
    _safeNotify();
    return toExpand.isNotEmpty;
  }
}

class _CopiedNodeTree {
  const _CopiedNodeTree({
    required this.title,
    this.kind = NodeKind.topic,
    this.payload,
    this.isContentCollapsed = false,
    required this.note,
    required this.isTask,
    required this.isDone,
    required this.dueDate,
    this.branchSide,
    required this.style,
    required this.isDeliverable,
    required this.customProps,
    required this.attachments,
    required this.children,
  });

  final String title;
  final NodeKind kind;
  final NodePayload? payload;
  final bool isContentCollapsed;
  final String note;
  final bool isTask;
  final bool isDone;
  final String? dueDate;
  final int? branchSide;
  final NodeStyle style;
  final bool isDeliverable;
  final Map<String, String> customProps;
  final List<AttachmentRef> attachments;
  final List<_CopiedNodeTree> children;
}
