import 'mind_map_project.dart';
import 'mind_node.dart';

/// 选择性差异合并时，针对节点、分支或画布的版本来源选择。
enum SelectiveMergeSource {
  /// 保留基准版本（本地当前项目）。
  base,

  /// 采用传入版本（云端冲突快照或历史快照）。
  incoming,
}

/// 当选中节点的父节点在目标画布中缺失时的自动修复策略。
enum ParentRepairStrategy {
  /// 优先从来源版本补全缺失的祖先链，无法补全时再挂载到画布根节点。
  restoreAncestors,

  /// 直接将孤立节点挂载到目标画布根节点。
  attachToRoot,
}

/// 合并过程中触发的图结构自动修复类型。
enum SelectiveMergeRepairKind {
  /// 自动补全缺失的祖先节点以维系父子链。
  restoredAncestor,

  /// 父节点在双方均缺失或策略要求，已改挂至画布根节点。
  reattachedToRoot,

  /// 检测到父子环路，已断开环路并改挂至画布根节点。
  brokeCycle,

  /// 画布根节点被排除，已保留兜底根节点以保证画布有效。
  keptFallbackRoot,
}

/// 标识某张画布中的单个节点，用于跨画布精确指定节点或分支选择。
class SelectiveNodeRef {
  const SelectiveNodeRef({
    required this.sheetId,
    required this.nodeId,
  });

  final String sheetId;
  final String nodeId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SelectiveNodeRef &&
          sheetId == other.sheetId &&
          nodeId == other.nodeId;

  @override
  int get hashCode => Object.hash(sheetId, nodeId);

  @override
  String toString() => 'SelectiveNodeRef($sheetId::$nodeId)';
}

/// 单条父链或环路修复记录，用于向用户展示清晰的结构修复摘要。
class SelectiveMergeRepair {
  const SelectiveMergeRepair({
    required this.sheetId,
    required this.sheetTitle,
    required this.nodeId,
    required this.nodeTitle,
    required this.kind,
    this.repairedParentId,
    this.repairedParentTitle,
  });

  final String sheetId;
  final String sheetTitle;
  final String nodeId;
  final String nodeTitle;
  final SelectiveMergeRepairKind kind;
  final String? repairedParentId;
  final String? repairedParentTitle;

  String get description => switch (kind) {
        SelectiveMergeRepairKind.restoredAncestor =>
          '为「$nodeTitle」自动补全缺失父节点「${repairedParentTitle ?? repairedParentId ?? ''}」',
        SelectiveMergeRepairKind.reattachedToRoot =>
          '「$nodeTitle」原父节点不存在，已自动挂载至画布「$sheetTitle」根节点',
        SelectiveMergeRepairKind.brokeCycle =>
          '检测到「$nodeTitle」存在层级环路，已自动断开并挂载至画布「$sheetTitle」根节点',
        SelectiveMergeRepairKind.keptFallbackRoot =>
          '已保留画布「$sheetTitle」根节点「$nodeTitle」以维持导图完整性',
      };
}

/// 选择性差异合并的配置与逐画布/逐分支/逐节点选择集合。
///
/// 优先级：`nodeChoices` > 最近的 `branchChoices` 祖先 > `sheetChoices` > `defaultSource`。
class SelectiveMergeSelection {
  SelectiveMergeSelection({
    this.defaultSource = SelectiveMergeSource.base,
    Map<String, SelectiveMergeSource> sheetChoices =
        const <String, SelectiveMergeSource>{},
    Map<SelectiveNodeRef, SelectiveMergeSource> branchChoices =
        const <SelectiveNodeRef, SelectiveMergeSource>{},
    Map<SelectiveNodeRef, SelectiveMergeSource> nodeChoices =
        const <SelectiveNodeRef, SelectiveMergeSource>{},
    Map<String, SelectiveMergeSource> sheetTitleChoices =
        const <String, SelectiveMergeSource>{},
    Map<String, SelectiveMergeSource> sheetStyleChoices =
        const <String, SelectiveMergeSource>{},
    Map<String, SelectiveMergeSource> sheetAnnotationChoices =
        const <String, SelectiveMergeSource>{},
    this.projectNameSource,
    this.layoutModeSource,
    this.parentRepairStrategy = ParentRepairStrategy.restoreAncestors,
  })  : sheetChoices = Map<String, SelectiveMergeSource>.unmodifiable(sheetChoices),
        branchChoices =
            Map<SelectiveNodeRef, SelectiveMergeSource>.unmodifiable(branchChoices),
        nodeChoices =
            Map<SelectiveNodeRef, SelectiveMergeSource>.unmodifiable(nodeChoices),
        sheetTitleChoices =
            Map<String, SelectiveMergeSource>.unmodifiable(sheetTitleChoices),
        sheetStyleChoices =
            Map<String, SelectiveMergeSource>.unmodifiable(sheetStyleChoices),
        sheetAnnotationChoices =
            Map<String, SelectiveMergeSource>.unmodifiable(sheetAnnotationChoices);

  final SelectiveMergeSource defaultSource;
  final Map<String, SelectiveMergeSource> sheetChoices;
  final Map<SelectiveNodeRef, SelectiveMergeSource> branchChoices;
  final Map<SelectiveNodeRef, SelectiveMergeSource> nodeChoices;
  final Map<String, SelectiveMergeSource> sheetTitleChoices;
  final Map<String, SelectiveMergeSource> sheetStyleChoices;
  final Map<String, SelectiveMergeSource> sheetAnnotationChoices;
  final SelectiveMergeSource? projectNameSource;
  final SelectiveMergeSource? layoutModeSource;
  final ParentRepairStrategy parentRepairStrategy;

  bool get hasAnyIncomingSelection =>
      defaultSource == SelectiveMergeSource.incoming ||
      projectNameSource == SelectiveMergeSource.incoming ||
      layoutModeSource == SelectiveMergeSource.incoming ||
      sheetChoices.values.any((s) => s == SelectiveMergeSource.incoming) ||
      branchChoices.values.any((s) => s == SelectiveMergeSource.incoming) ||
      nodeChoices.values.any((s) => s == SelectiveMergeSource.incoming) ||
      sheetTitleChoices.values.any((s) => s == SelectiveMergeSource.incoming) ||
      sheetStyleChoices.values.any((s) => s == SelectiveMergeSource.incoming) ||
      sheetAnnotationChoices.values
          .any((s) => s == SelectiveMergeSource.incoming);
}

/// 选择性差异合并结果，包含合并后的完整项目与所有图结构修复明细。
class SelectiveMergeResult {
  SelectiveMergeResult({
    required this.project,
    List<SelectiveMergeRepair> repairs = const <SelectiveMergeRepair>[],
    this.adoptedIncomingNodeCount = 0,
    this.keptBaseNodeCount = 0,
    this.adoptedIncomingSheetCount = 0,
    this.droppedInvalidAnnotationsCount = 0,
    this.droppedInvalidInkCount = 0,
  }) : repairs = List<SelectiveMergeRepair>.unmodifiable(repairs);

  final MindMapProject project;
  final List<SelectiveMergeRepair> repairs;
  final int adoptedIncomingNodeCount;
  final int keptBaseNodeCount;
  final int adoptedIncomingSheetCount;
  final int droppedInvalidAnnotationsCount;
  final int droppedInvalidInkCount;

  bool get hasRepairs => repairs.isNotEmpty;

  String get repairSummary {
    if (repairs.isEmpty) return '';
    final restoredAncestors = repairs
        .where((r) => r.kind == SelectiveMergeRepairKind.restoredAncestor)
        .length;
    final reattached = repairs
        .where((r) => r.kind == SelectiveMergeRepairKind.reattachedToRoot)
        .length;
    final brokenCycles = repairs
        .where((r) => r.kind == SelectiveMergeRepairKind.brokeCycle)
        .length;
    final parts = <String>[
      if (restoredAncestors > 0) '自动补全 $restoredAncestors 个缺失父节点',
      if (reattached > 0) '自动改挂 $reattached 个节点至根节点',
      if (brokenCycles > 0) '自动修复 $brokenCycles 处层级环路',
    ];
    if (parts.isEmpty) {
      return '已自动修复 ${repairs.length} 处层级链接';
    }
    return parts.join('，');
  }
}

/// 共享选择性差异合并引擎：同时支撑云端冲突按节点合并与历史快照按分支/画布恢复。
class SelectiveDiffMergeEngine {
  const SelectiveDiffMergeEngine._();

  /// 将 [base]（本地当前项目）与 [incoming]（云端版本或历史快照）按 [selection] 合并。
  ///
  /// 保证返回的项目：
  /// 1. 每张画布均包含有效根节点，无孤立节点、无自环/循环引用；
  /// 2. 所有节点的 `parentId` 与父节点 `childrenIds` 双向严格一致；
  /// 3. `relationships`、`boundaries`、`summaries` 与 `inkStrokes` 均已剔除悬空引用；
  /// 4. 顶层活动画布字段与 `sheets` 中对应的 `activeSheetId` 条目严格一致（满足 `resolvedSheets` 不变量）。
  static SelectiveMergeResult merge({
    required MindMapProject base,
    required MindMapProject incoming,
    required SelectiveMergeSelection selection,
  }) {
    final baseSheets = base.resolvedSheets;
    final incomingSheets = incoming.resolvedSheets;
    final baseSheetMap = <String, MindCanvasSheet>{
      for (final s in baseSheets) s.id: s,
    };
    final incomingSheetMap = <String, MindCanvasSheet>{
      for (final s in incomingSheets) s.id: s,
    };

    final orderedSheetIds = <String>[
      for (final s in baseSheets) s.id,
      for (final s in incomingSheets)
        if (!baseSheetMap.containsKey(s.id)) s.id,
    ];

    final repairs = <SelectiveMergeRepair>[];
    final mergedSheets = <MindCanvasSheet>[];
    var totalAdoptedIncomingNodes = 0;
    var totalKeptBaseNodes = 0;
    var adoptedIncomingSheets = 0;
    var totalDroppedAnnotations = 0;
    var totalDroppedInk = 0;

    for (final sheetId in orderedSheetIds) {
      final baseSheet = baseSheetMap[sheetId];
      final incomingSheet = incomingSheetMap[sheetId];
      if (baseSheet == null && incomingSheet == null) continue;

      final isIncomingOnlySheet = baseSheet == null && incomingSheet != null;
      final sheetMerged = _mergeSheet(
        sheetId: sheetId,
        baseSheet: baseSheet,
        incomingSheet: incomingSheet,
        selection: selection,
        repairs: repairs,
      );
      if (sheetMerged == null) continue;

      if (isIncomingOnlySheet) {
        adoptedIncomingSheets++;
      }
      totalAdoptedIncomingNodes += sheetMerged.adoptedIncomingNodes;
      totalKeptBaseNodes += sheetMerged.keptBaseNodes;
      totalDroppedAnnotations += sheetMerged.droppedAnnotations;
      totalDroppedInk += sheetMerged.droppedInk;
      mergedSheets.add(sheetMerged.sheet);
    }

    // 兜底保障：项目至少必须保留一张有效画布。
    if (mergedSheets.isEmpty) {
      final fallback = baseSheets.isNotEmpty ? baseSheets.first : incomingSheets.first;
      mergedSheets.add(fallback);
    }

    final resolvedActiveSheetId =
        mergedSheets.any((s) => s.id == base.activeSheetId)
            ? base.activeSheetId
            : (mergedSheets.any((s) => s.id == incoming.activeSheetId)
                ? incoming.activeSheetId
                : mergedSheets.first.id);
    final activeSheet = mergedSheets.firstWhere(
      (s) => s.id == resolvedActiveSheetId,
    );

    final nameSource = selection.projectNameSource ?? selection.defaultSource;
    final mergedName =
        nameSource == SelectiveMergeSource.incoming ? incoming.name : base.name;

    final layoutSource = selection.layoutModeSource;
    final mergedLayoutMode = layoutSource == SelectiveMergeSource.incoming
        ? incoming.layoutMode
        : activeSheet.layoutMode;

    final syncedSheets = <MindCanvasSheet>[
      for (final sheet in mergedSheets)
        if (sheet.id == activeSheet.id)
          sheet.copyWith(layoutMode: mergedLayoutMode)
        else
          sheet,
    ];
    final finalActiveSheet = syncedSheets.firstWhere(
      (s) => s.id == activeSheet.id,
    );

    final mergedProject = base.copyWith(
      name: mergedName,
      rootNodeId: finalActiveSheet.rootNodeId,
      layoutMode: finalActiveSheet.layoutMode,
      canvasStyle: finalActiveSheet.canvasStyle,
      nodes: finalActiveSheet.nodes,
      relationships: finalActiveSheet.relationships,
      boundaries: finalActiveSheet.boundaries,
      summaries: finalActiveSheet.summaries,
      inkStrokes: finalActiveSheet.inkStrokes,
      activeSheetId: finalActiveSheet.id,
      sheets: syncedSheets,
      updatedAt: DateTime.now().toUtc(),
    );

    return SelectiveMergeResult(
      project: mergedProject,
      repairs: repairs,
      adoptedIncomingNodeCount: totalAdoptedIncomingNodes,
      keptBaseNodeCount: totalKeptBaseNodes,
      adoptedIncomingSheetCount: adoptedIncomingSheets,
      droppedInvalidAnnotationsCount: totalDroppedAnnotations,
      droppedInvalidInkCount: totalDroppedInk,
    );
  }

  static _MergedSheetOutput? _mergeSheet({
    required String sheetId,
    required MindCanvasSheet? baseSheet,
    required MindCanvasSheet? incomingSheet,
    required SelectiveMergeSelection selection,
    required List<SelectiveMergeRepair> repairs,
  }) {
    final sheetChoice = selection.sheetChoices[sheetId];
    final allNodeIds = <String>{
      if (baseSheet != null) ...baseSheet.nodes.keys,
      if (incomingSheet != null) ...incomingSheet.nodes.keys,
    };

    final chosenNodes = <String, MindNode>{};
    final chosenSource = <String, SelectiveMergeSource>{};
    var adoptedIncomingCount = 0;
    var keptBaseCount = 0;

    for (final nodeId in allNodeIds) {
      final source = _resolveNodeSource(
        sheetId: sheetId,
        nodeId: nodeId,
        baseSheet: baseSheet,
        incomingSheet: incomingSheet,
        selection: selection,
      );
      if (source == SelectiveMergeSource.incoming) {
        final incNode = incomingSheet?.nodes[nodeId];
        if (incNode != null) {
          chosenNodes[nodeId] = incNode;
          chosenSource[nodeId] = SelectiveMergeSource.incoming;
          adoptedIncomingCount++;
        }
      } else {
        final baseNode = baseSheet?.nodes[nodeId];
        if (baseNode != null) {
          chosenNodes[nodeId] = baseNode;
          chosenSource[nodeId] = SelectiveMergeSource.base;
          keptBaseCount++;
        }
      }
    }

    // 仅存在于传入版本的画布且未选中任何节点 -> 不引入该画布。
    if (baseSheet == null && chosenNodes.isEmpty) {
      return null;
    }
    // 仅存在于本地的画布且所有节点均选择采用传入（即删除本地独有画布） -> 丢弃该画布。
    if (incomingSheet == null && chosenNodes.isEmpty) {
      return null;
    }

    final titleSource =
        selection.sheetTitleChoices[sheetId] ?? sheetChoice ?? selection.defaultSource;
    final sheetTitle = titleSource == SelectiveMergeSource.incoming
        ? (incomingSheet?.title ?? baseSheet!.title)
        : (baseSheet?.title ?? incomingSheet!.title);

    final preferIncomingRoot =
        (sheetChoice ?? selection.defaultSource) == SelectiveMergeSource.incoming ||
            baseSheet == null;
    final preferredRootId = _resolvePreferredRootId(
      sheetId: sheetId,
      baseSheet: baseSheet,
      incomingSheet: incomingSheet,
      chosenNodes: chosenNodes,
      selection: selection,
      preferIncomingRoot: preferIncomingRoot,
    );

    // 确保根节点存在。
    String rootNodeId = preferredRootId;
    if (!chosenNodes.containsKey(rootNodeId)) {
      final MindNode? fallbackRoot;
      if (preferIncomingRoot) {
        fallbackRoot = incomingSheet?.nodes[rootNodeId] ??
            baseSheet?.nodes[rootNodeId] ??
            (incomingSheet != null
                ? incomingSheet.nodes[incomingSheet.rootNodeId]
                : null) ??
            (baseSheet != null ? baseSheet.nodes[baseSheet.rootNodeId] : null);
      } else {
        fallbackRoot = baseSheet.nodes[rootNodeId] ??
            incomingSheet?.nodes[rootNodeId] ??
            baseSheet.nodes[baseSheet.rootNodeId] ??
            (incomingSheet != null
                ? incomingSheet.nodes[incomingSheet.rootNodeId]
                : null);
      }
      if (fallbackRoot != null) {
        rootNodeId = fallbackRoot.id;
        chosenNodes[rootNodeId] = fallbackRoot.copyWith(parentId: null);
        chosenSource[rootNodeId] = preferIncomingRoot
            ? (incomingSheet?.nodes.containsKey(rootNodeId) == true
                ? SelectiveMergeSource.incoming
                : SelectiveMergeSource.base)
            : (baseSheet.nodes.containsKey(rootNodeId)
                ? SelectiveMergeSource.base
                : SelectiveMergeSource.incoming);
        if (baseSheet != null && incomingSheet != null) {
          repairs.add(
            SelectiveMergeRepair(
              sheetId: sheetId,
              sheetTitle: sheetTitle,
              nodeId: rootNodeId,
              nodeTitle: fallbackRoot.title,
              kind: SelectiveMergeRepairKind.keptFallbackRoot,
            ),
          );
        }
      } else {
        // 极端异常：退化为取首个节点作为根节点。
        rootNodeId = chosenNodes.keys.first;
      }
    }
    chosenNodes[rootNodeId] = chosenNodes[rootNodeId]!.copyWith(parentId: null);

    // 1) 父链修复：确保每个非根节点都指向存在于 chosenNodes 中的父节点。
    final initialNodeIds = chosenNodes.keys.toList(growable: false);
    for (final nodeId in initialNodeIds) {
      if (nodeId == rootNodeId) continue;
      final node = chosenNodes[nodeId];
      if (node == null) continue;
      final parentId = node.parentId;
      if (parentId != null &&
          parentId != nodeId &&
          chosenNodes.containsKey(parentId)) {
        continue;
      }

      if (parentId == nodeId) {
        chosenNodes[nodeId] = node.copyWith(parentId: rootNodeId);
        repairs.add(
          SelectiveMergeRepair(
            sheetId: sheetId,
            sheetTitle: sheetTitle,
            nodeId: nodeId,
            nodeTitle: node.title,
            kind: SelectiveMergeRepairKind.brokeCycle,
            repairedParentId: rootNodeId,
            repairedParentTitle: chosenNodes[rootNodeId]?.title,
          ),
        );
        continue;
      }

      if (parentId == null ||
          selection.parentRepairStrategy == ParentRepairStrategy.attachToRoot) {
        chosenNodes[nodeId] = node.copyWith(parentId: rootNodeId);
        repairs.add(
          SelectiveMergeRepair(
            sheetId: sheetId,
            sheetTitle: sheetTitle,
            nodeId: nodeId,
            nodeTitle: node.title,
            kind: SelectiveMergeRepairKind.reattachedToRoot,
            repairedParentId: rootNodeId,
            repairedParentTitle: chosenNodes[rootNodeId]?.title,
          ),
        );
        continue;
      }

      // ParentRepairStrategy.restoreAncestors: 尝试沿来源版本补全缺失祖先链。
      final source = chosenSource[nodeId] ?? SelectiveMergeSource.base;
      final primaryLookup =
          source == SelectiveMergeSource.incoming ? incomingSheet : baseSheet;
      final fallbackLookup =
          source == SelectiveMergeSource.incoming ? baseSheet : incomingSheet;

      final restoredChain = <MindNode>[];
      final visited = <String>{nodeId};
      String? cursorParentId = parentId;
      var attachedToExisting = false;

      while (cursorParentId != null) {
        if (chosenNodes.containsKey(cursorParentId)) {
          attachedToExisting = true;
          break;
        }
        if (!visited.add(cursorParentId)) {
          // 祖先链本身出现环路，停止补全并回退挂载至根节点。
          restoredChain.clear();
          break;
        }
        final ancestor = primaryLookup?.nodes[cursorParentId] ??
            fallbackLookup?.nodes[cursorParentId];
        if (ancestor == null) {
          break;
        }
        restoredChain.add(ancestor);
        if (ancestor.id == rootNodeId) {
          attachedToExisting = true;
          break;
        }
        cursorParentId = ancestor.parentId;
      }

      if (restoredChain.isNotEmpty) {
        for (var i = 0; i < restoredChain.length; i++) {
          var ancestor = restoredChain[i];
          if (i == restoredChain.length - 1 && !attachedToExisting) {
            ancestor = ancestor.copyWith(parentId: rootNodeId);
          }
          if (!chosenNodes.containsKey(ancestor.id)) {
            chosenNodes[ancestor.id] = ancestor;
            chosenSource[ancestor.id] =
                primaryLookup?.nodes.containsKey(ancestor.id) == true
                    ? source
                    : (source == SelectiveMergeSource.incoming
                        ? SelectiveMergeSource.base
                        : SelectiveMergeSource.incoming);
            if (chosenSource[ancestor.id] == SelectiveMergeSource.incoming) {
              adoptedIncomingCount++;
            } else {
              keptBaseCount++;
            }
          }
        }
        final directParent = restoredChain.first;
        repairs.add(
          SelectiveMergeRepair(
            sheetId: sheetId,
            sheetTitle: sheetTitle,
            nodeId: nodeId,
            nodeTitle: node.title,
            kind: SelectiveMergeRepairKind.restoredAncestor,
            repairedParentId: directParent.id,
            repairedParentTitle: directParent.title,
          ),
        );
      } else {
        chosenNodes[nodeId] = node.copyWith(parentId: rootNodeId);
        repairs.add(
          SelectiveMergeRepair(
            sheetId: sheetId,
            sheetTitle: sheetTitle,
            nodeId: nodeId,
            nodeTitle: node.title,
            kind: SelectiveMergeRepairKind.reattachedToRoot,
            repairedParentId: rootNodeId,
            repairedParentTitle: chosenNodes[rootNodeId]?.title,
          ),
        );
      }
    }

    // 2) 环路检测与断环：确保每个节点沿 parentId 都能有限步到达 rootNodeId。
    for (final nodeId in chosenNodes.keys.toList(growable: false)) {
      if (nodeId == rootNodeId) continue;
      final path = <String>[];
      final pathSet = <String>{};
      String? cursor = nodeId;
      while (cursor != null && cursor != rootNodeId) {
        if (!pathSet.add(cursor)) {
          // 发现环路：断开当前节点与环路的连接，改挂至根节点。
          final cycleNode = chosenNodes[cursor]!;
          chosenNodes[cursor] = cycleNode.copyWith(parentId: rootNodeId);
          repairs.add(
            SelectiveMergeRepair(
              sheetId: sheetId,
              sheetTitle: sheetTitle,
              nodeId: cycleNode.id,
              nodeTitle: cycleNode.title,
              kind: SelectiveMergeRepairKind.brokeCycle,
              repairedParentId: rootNodeId,
              repairedParentTitle: chosenNodes[rootNodeId]?.title,
            ),
          );
          break;
        }
        path.add(cursor);
        final current = chosenNodes[cursor];
        final nextParent = current?.parentId;
        if (nextParent == null || !chosenNodes.containsKey(nextParent)) {
          if (current != null) {
            chosenNodes[cursor] = current.copyWith(parentId: rootNodeId);
            repairs.add(
              SelectiveMergeRepair(
                sheetId: sheetId,
                sheetTitle: sheetTitle,
                nodeId: current.id,
                nodeTitle: current.title,
                kind: SelectiveMergeRepairKind.reattachedToRoot,
                repairedParentId: rootNodeId,
                repairedParentTitle: chosenNodes[rootNodeId]?.title,
              ),
            );
          }
          break;
        }
        cursor = nextParent;
      }
    }

    // 3) 依据最终 parentId 重建每个节点的 childrenIds（保持原顺序并双向一致）。
    final childrenByParent = <String, List<String>>{};
    for (final entry in chosenNodes.entries) {
      final pid = entry.value.parentId;
      if (pid != null && entry.key != rootNodeId) {
        childrenByParent.putIfAbsent(pid, () => <String>[]).add(entry.key);
      }
    }

    final reconciledNodes = <String, MindNode>{};
    for (final entry in chosenNodes.entries) {
      final nodeId = entry.key;
      final node = entry.value;
      final actualChildren = childrenByParent[nodeId] ?? const <String>[];
      if (actualChildren.isEmpty) {
        reconciledNodes[nodeId] = node.copyWith(childrenIds: const <String>[]);
        continue;
      }
      final actualSet = actualChildren.toSet();
      final ordered = <String>[];
      final seen = <String>{};

      void appendPreferred(List<String>? list) {
        if (list == null) return;
        for (final cid in list) {
          if (actualSet.contains(cid) && seen.add(cid)) {
            ordered.add(cid);
          }
        }
      }

      // 优先沿用所选版本的子节点顺序，再参考另一版本，最后按确定性顺序补齐。
      appendPreferred(node.childrenIds);
      final otherSheet = chosenSource[nodeId] == SelectiveMergeSource.incoming
          ? baseSheet
          : incomingSheet;
      appendPreferred(otherSheet?.nodes[nodeId]?.childrenIds);
      for (final cid in actualChildren) {
        if (seen.add(cid)) {
          ordered.add(cid);
        }
      }

      reconciledNodes[nodeId] = node.copyWith(childrenIds: ordered);
    }

    // 4) 清理与合并画布级标注（relationships / boundaries / summaries）与墨迹（inkStrokes）。
    final validNodeIds = reconciledNodes.keys.toSet();
    final incomingSelectedNodeIds = <String>{
      for (final e in chosenSource.entries)
        if (e.value == SelectiveMergeSource.incoming) e.key,
    };
    final baseSelectedNodeIds = <String>{
      for (final e in chosenSource.entries)
        if (e.value == SelectiveMergeSource.base) e.key,
    };
    final explicitAnnotationChoice = selection.sheetAnnotationChoices[sheetId];
    final annotationSource =
        explicitAnnotationChoice ?? sheetChoice ?? selection.defaultSource;
    final preferIncomingAnnotations =
        annotationSource == SelectiveMergeSource.incoming ||
            (baseSheet == null && incomingSheet != null);

    var droppedAnnotations = 0;

    final mergedRelationships = _reconcileRelationships(
      baseSheet: baseSheet,
      incomingSheet: incomingSheet,
      validNodeIds: validNodeIds,
      incomingSelectedNodeIds: incomingSelectedNodeIds,
      baseSelectedNodeIds: baseSelectedNodeIds,
      preferIncoming: preferIncomingAnnotations,
      explicitChoice: explicitAnnotationChoice,
      onDropped: () => droppedAnnotations++,
    );

    final mergedBoundaries = _reconcileBoundaries(
      baseSheet: baseSheet,
      incomingSheet: incomingSheet,
      validNodeIds: validNodeIds,
      incomingSelectedNodeIds: incomingSelectedNodeIds,
      baseSelectedNodeIds: baseSelectedNodeIds,
      preferIncoming: preferIncomingAnnotations,
      explicitChoice: explicitAnnotationChoice,
      onDropped: () => droppedAnnotations++,
    );

    final mergedSummaries = _reconcileSummaries(
      baseSheet: baseSheet,
      incomingSheet: incomingSheet,
      reconciledNodes: reconciledNodes,
      incomingSelectedNodeIds: incomingSelectedNodeIds,
      baseSelectedNodeIds: baseSelectedNodeIds,
      preferIncoming: preferIncomingAnnotations,
      explicitChoice: explicitAnnotationChoice,
      onDropped: () => droppedAnnotations++,
    );

    var droppedInk = 0;
    final mergedInkStrokes = _reconcileInkStrokes(
      baseSheet: baseSheet,
      incomingSheet: incomingSheet,
      validNodeIds: validNodeIds,
      incomingSelectedNodeIds: incomingSelectedNodeIds,
      baseSelectedNodeIds: baseSelectedNodeIds,
      preferIncoming: preferIncomingAnnotations,
      explicitChoice: explicitAnnotationChoice,
      onDropped: () => droppedInk++,
    );

    final styleSource =
        selection.sheetStyleChoices[sheetId] ?? sheetChoice ?? selection.defaultSource;
    final preferIncomingStyle =
        styleSource == SelectiveMergeSource.incoming ||
            (baseSheet == null && incomingSheet != null);
    final templateSheet = preferIncomingStyle
        ? (incomingSheet ?? baseSheet!)
        : (baseSheet ?? incomingSheet!);

    final mergedSheet = MindCanvasSheet(
      id: sheetId,
      title: sheetTitle,
      rootNodeId: rootNodeId,
      layoutMode: templateSheet.layoutMode,
      canvasStyle: templateSheet.canvasStyle,
      nodes: reconciledNodes,
      relationships: mergedRelationships,
      boundaries: mergedBoundaries,
      summaries: mergedSummaries,
      inkStrokes: mergedInkStrokes,
    );

    return _MergedSheetOutput(
      sheet: mergedSheet,
      adoptedIncomingNodes: adoptedIncomingCount,
      keptBaseNodes: keptBaseCount,
      droppedAnnotations: droppedAnnotations,
      droppedInk: droppedInk,
    );
  }

  static SelectiveMergeSource _resolveNodeSource({
    required String sheetId,
    required String nodeId,
    required MindCanvasSheet? baseSheet,
    required MindCanvasSheet? incomingSheet,
    required SelectiveMergeSelection selection,
  }) {
    final directRef = SelectiveNodeRef(sheetId: sheetId, nodeId: nodeId);
    final direct = selection.nodeChoices[directRef];
    if (direct != null) return direct;

    if (selection.branchChoices.isNotEmpty) {
      final branchDirect = selection.branchChoices[directRef];
      if (branchDirect != null) return branchDirect;

      final fromIncoming = _findNearestBranchChoice(
        sheetId: sheetId,
        startNodeId: nodeId,
        nodes: incomingSheet?.nodes,
        branchChoices: selection.branchChoices,
      );
      final fromBase = _findNearestBranchChoice(
        sheetId: sheetId,
        startNodeId: nodeId,
        nodes: baseSheet?.nodes,
        branchChoices: selection.branchChoices,
      );
      if (fromIncoming != null && fromBase != null) {
        return fromIncoming.depth <= fromBase.depth
            ? fromIncoming.source
            : fromBase.source;
      }
      if (fromIncoming != null) return fromIncoming.source;
      if (fromBase != null) return fromBase.source;
    }

    final sheetChoice = selection.sheetChoices[sheetId];
    if (sheetChoice != null) return sheetChoice;

    return selection.defaultSource;
  }

  static ({SelectiveMergeSource source, int depth})? _findNearestBranchChoice({
    required String sheetId,
    required String startNodeId,
    required Map<String, MindNode>? nodes,
    required Map<SelectiveNodeRef, SelectiveMergeSource> branchChoices,
  }) {
    if (nodes == null || !nodes.containsKey(startNodeId)) return null;
    final visited = <String>{startNodeId};
    String? cursor = nodes[startNodeId]?.parentId;
    var depth = 1;
    while (cursor != null && visited.add(cursor)) {
      final choice = branchChoices[SelectiveNodeRef(sheetId: sheetId, nodeId: cursor)];
      if (choice != null) {
        return (source: choice, depth: depth);
      }
      cursor = nodes[cursor]?.parentId;
      depth++;
    }
    return null;
  }

  static String _resolvePreferredRootId({
    required String sheetId,
    required MindCanvasSheet? baseSheet,
    required MindCanvasSheet? incomingSheet,
    required Map<String, MindNode> chosenNodes,
    required SelectiveMergeSelection selection,
    required bool preferIncomingRoot,
  }) {
    if (baseSheet == null) return incomingSheet!.rootNodeId;
    if (incomingSheet == null) return baseSheet.rootNodeId;
    final baseRootId = baseSheet.rootNodeId;
    final incomingRootId = incomingSheet.rootNodeId;
    if (baseRootId == incomingRootId) return baseRootId;

    final hasBaseRoot = chosenNodes.containsKey(baseRootId);
    final hasIncomingRoot = chosenNodes.containsKey(incomingRootId);
    if (hasIncomingRoot && !hasBaseRoot) {
      return incomingRootId;
    }
    if (hasBaseRoot && !hasIncomingRoot) {
      return baseRootId;
    }
    if (hasBaseRoot && hasIncomingRoot) {
      final baseParent = chosenNodes[baseRootId]!.parentId;
      final incomingParent = chosenNodes[incomingRootId]!.parentId;
      if (incomingParent == null && baseParent != null) {
        return incomingRootId;
      }
      if (baseParent == null && incomingParent != null) {
        return baseRootId;
      }
      final incomingRootChoice = selection.nodeChoices[
          SelectiveNodeRef(sheetId: sheetId, nodeId: incomingRootId)];
      final baseRootChoice = selection.nodeChoices[
          SelectiveNodeRef(sheetId: sheetId, nodeId: baseRootId)];
      if (incomingRootChoice == SelectiveMergeSource.incoming &&
          baseRootChoice != SelectiveMergeSource.base) {
        return incomingRootId;
      }
      return preferIncomingRoot ? incomingRootId : baseRootId;
    }
    return preferIncomingRoot ? incomingRootId : baseRootId;
  }

  static List<MindRelationship> _reconcileRelationships({
    required MindCanvasSheet? baseSheet,
    required MindCanvasSheet? incomingSheet,
    required Set<String> validNodeIds,
    required Set<String> incomingSelectedNodeIds,
    required Set<String> baseSelectedNodeIds,
    required bool preferIncoming,
    required SelectiveMergeSource? explicitChoice,
    required void Function() onDropped,
  }) {
    final byId = <String, MindRelationship>{};
    if (explicitChoice == SelectiveMergeSource.incoming) {
      if (incomingSheet != null) {
        for (final rel in incomingSheet.relationships) {
          byId[rel.id] = rel;
        }
      }
    } else if (explicitChoice == SelectiveMergeSource.base) {
      if (baseSheet != null) {
        for (final rel in baseSheet.relationships) {
          byId[rel.id] = rel;
        }
      }
    } else if (preferIncoming) {
      if (incomingSheet != null) {
        for (final rel in incomingSheet.relationships) {
          byId[rel.id] = rel;
        }
      }
      // 仅保留两端均显式留在本地（未被传入覆盖）的关系，避免复活传入端已删除的关系。
      if (baseSheet != null) {
        for (final rel in baseSheet.relationships) {
          final exclusivelyBase =
              baseSelectedNodeIds.contains(rel.sourceNodeId) &&
                  baseSelectedNodeIds.contains(rel.targetNodeId);
          if (exclusivelyBase) {
            byId.putIfAbsent(rel.id, () => rel);
          }
        }
      }
    } else {
      final incomingIds = <String>{
        if (incomingSheet != null)
          for (final rel in incomingSheet.relationships) rel.id,
      };
      if (baseSheet != null) {
        for (final rel in baseSheet.relationships) {
          // 若关系两端节点均已切换为传入版本，且传入版本中该关系已被删除，则传播删除。
          final bothSwitchedToIncoming =
              incomingSelectedNodeIds.contains(rel.sourceNodeId) &&
                  incomingSelectedNodeIds.contains(rel.targetNodeId);
          if (incomingSheet != null &&
              bothSwitchedToIncoming &&
              !incomingIds.contains(rel.id)) {
            continue;
          }
          byId[rel.id] = rel;
        }
      }
      if (incomingSheet != null) {
        for (final rel in incomingSheet.relationships) {
          final touchesIncoming =
              incomingSelectedNodeIds.contains(rel.sourceNodeId) ||
                  incomingSelectedNodeIds.contains(rel.targetNodeId);
          if (touchesIncoming) {
            byId[rel.id] = rel;
          }
        }
      }
    }

    final out = <MindRelationship>[];
    for (final rel in byId.values) {
      final valid = rel.sourceNodeId != rel.targetNodeId &&
          validNodeIds.contains(rel.sourceNodeId) &&
          validNodeIds.contains(rel.targetNodeId);
      if (valid) {
        out.add(rel);
      } else {
        onDropped();
      }
    }
    return out;
  }

  static List<MindBoundary> _reconcileBoundaries({
    required MindCanvasSheet? baseSheet,
    required MindCanvasSheet? incomingSheet,
    required Set<String> validNodeIds,
    required Set<String> incomingSelectedNodeIds,
    required Set<String> baseSelectedNodeIds,
    required bool preferIncoming,
    required SelectiveMergeSource? explicitChoice,
    required void Function() onDropped,
  }) {
    final byId = <String, MindBoundary>{};
    if (explicitChoice == SelectiveMergeSource.incoming) {
      if (incomingSheet != null) {
        for (final b in incomingSheet.boundaries) {
          byId[b.id] = b;
        }
      }
    } else if (explicitChoice == SelectiveMergeSource.base) {
      if (baseSheet != null) {
        for (final b in baseSheet.boundaries) {
          byId[b.id] = b;
        }
      }
    } else if (preferIncoming) {
      if (incomingSheet != null) {
        for (final b in incomingSheet.boundaries) {
          byId[b.id] = b;
        }
      }
      if (baseSheet != null) {
        for (final b in baseSheet.boundaries) {
          final surviving =
              b.nodeIds.where(validNodeIds.contains).toList(growable: false);
          final exclusivelyBase = surviving.isNotEmpty &&
              surviving.every(baseSelectedNodeIds.contains);
          if (exclusivelyBase) {
            byId.putIfAbsent(b.id, () => b);
          }
        }
      }
    } else {
      final incomingIds = <String>{
        if (incomingSheet != null)
          for (final b in incomingSheet.boundaries) b.id,
      };
      if (baseSheet != null) {
        for (final b in baseSheet.boundaries) {
          final surviving =
              b.nodeIds.where(validNodeIds.contains).toList(growable: false);
          final allSwitchedToIncoming = surviving.isNotEmpty &&
              surviving.every(incomingSelectedNodeIds.contains);
          if (incomingSheet != null &&
              allSwitchedToIncoming &&
              !incomingIds.contains(b.id)) {
            continue;
          }
          byId[b.id] = b;
        }
      }
      if (incomingSheet != null) {
        for (final b in incomingSheet.boundaries) {
          final touchesIncoming =
              b.nodeIds.any((id) => incomingSelectedNodeIds.contains(id));
          if (touchesIncoming) {
            byId[b.id] = b;
          }
        }
      }
    }

    final out = <MindBoundary>[];
    for (final boundary in byId.values) {
      final keptIds =
          boundary.nodeIds.where(validNodeIds.contains).toList(growable: false);
      if (keptIds.isEmpty) {
        onDropped();
      } else {
        out.add(
          keptIds.length == boundary.nodeIds.length
              ? boundary
              : boundary.copyWith(nodeIds: keptIds),
        );
      }
    }
    return out;
  }

  static List<MindSummary> _reconcileSummaries({
    required MindCanvasSheet? baseSheet,
    required MindCanvasSheet? incomingSheet,
    required Map<String, MindNode> reconciledNodes,
    required Set<String> incomingSelectedNodeIds,
    required Set<String> baseSelectedNodeIds,
    required bool preferIncoming,
    required SelectiveMergeSource? explicitChoice,
    required void Function() onDropped,
  }) {
    final byId = <String, MindSummary>{};
    if (explicitChoice == SelectiveMergeSource.incoming) {
      if (incomingSheet != null) {
        for (final s in incomingSheet.summaries) {
          byId[s.id] = s;
        }
      }
    } else if (explicitChoice == SelectiveMergeSource.base) {
      if (baseSheet != null) {
        for (final s in baseSheet.summaries) {
          byId[s.id] = s;
        }
      }
    } else if (preferIncoming) {
      if (incomingSheet != null) {
        for (final s in incomingSheet.summaries) {
          byId[s.id] = s;
        }
      }
      if (baseSheet != null) {
        for (final s in baseSheet.summaries) {
          final survivingChildren = s.childIds
              .where(reconciledNodes.containsKey)
              .toList(growable: false);
          final exclusivelyBase = baseSelectedNodeIds.contains(s.parentId) &&
              survivingChildren.isNotEmpty &&
              survivingChildren.every(baseSelectedNodeIds.contains);
          if (exclusivelyBase) {
            byId.putIfAbsent(s.id, () => s);
          }
        }
      }
    } else {
      final incomingIds = <String>{
        if (incomingSheet != null)
          for (final s in incomingSheet.summaries) s.id,
      };
      if (baseSheet != null) {
        for (final s in baseSheet.summaries) {
          final survivingChildren = s.childIds
              .where(reconciledNodes.containsKey)
              .toList(growable: false);
          final allSwitchedToIncoming =
              incomingSelectedNodeIds.contains(s.parentId) &&
                  survivingChildren.isNotEmpty &&
                  survivingChildren.every(incomingSelectedNodeIds.contains);
          if (incomingSheet != null &&
              allSwitchedToIncoming &&
              !incomingIds.contains(s.id)) {
            continue;
          }
          byId[s.id] = s;
        }
      }
      if (incomingSheet != null) {
        for (final s in incomingSheet.summaries) {
          final touchesIncoming = incomingSelectedNodeIds.contains(s.parentId) ||
              s.childIds.any((id) => incomingSelectedNodeIds.contains(id));
          if (touchesIncoming) {
            byId[s.id] = s;
          }
        }
      }
    }

    final out = <MindSummary>[];
    for (final summary in byId.values) {
      if (!reconciledNodes.containsKey(summary.parentId)) {
        onDropped();
        continue;
      }
      final keptChildren = summary.childIds
          .where(
            (cid) =>
                reconciledNodes.containsKey(cid) &&
                reconciledNodes[cid]?.parentId == summary.parentId,
          )
          .toList(growable: false);
      if (keptChildren.isEmpty) {
        onDropped();
      } else {
        out.add(
          keptChildren.length == summary.childIds.length
              ? summary
              : summary.copyWith(childIds: keptChildren),
        );
      }
    }
    return out;
  }

  static List<MindInkStroke> _reconcileInkStrokes({
    required MindCanvasSheet? baseSheet,
    required MindCanvasSheet? incomingSheet,
    required Set<String> validNodeIds,
    required Set<String> incomingSelectedNodeIds,
    required Set<String> baseSelectedNodeIds,
    required bool preferIncoming,
    required SelectiveMergeSource? explicitChoice,
    required void Function() onDropped,
  }) {
    final byId = <String, MindInkStroke>{};
    if (explicitChoice == SelectiveMergeSource.incoming) {
      if (incomingSheet != null) {
        for (final stroke in incomingSheet.inkStrokes) {
          byId[stroke.id] = stroke;
        }
      }
    } else if (explicitChoice == SelectiveMergeSource.base) {
      if (baseSheet != null) {
        for (final stroke in baseSheet.inkStrokes) {
          byId[stroke.id] = stroke;
        }
      }
    } else if (preferIncoming) {
      if (incomingSheet != null) {
        for (final stroke in incomingSheet.inkStrokes) {
          byId[stroke.id] = stroke;
        }
      }
      if (baseSheet != null) {
        for (final stroke in baseSheet.inkStrokes) {
          if (stroke.scope != InkStrokeScope.canvas &&
              stroke.anchorNodeId != null &&
              baseSelectedNodeIds.contains(stroke.anchorNodeId)) {
            byId.putIfAbsent(stroke.id, () => stroke);
          }
        }
      }
    } else {
      if (baseSheet != null) {
        for (final stroke in baseSheet.inkStrokes) {
          // 若锚定节点已切换为传入版本，则该节点的墨迹以传入版本为准（传播删除）。
          if (stroke.scope != InkStrokeScope.canvas &&
              stroke.anchorNodeId != null &&
              incomingSelectedNodeIds.contains(stroke.anchorNodeId)) {
            continue;
          }
          byId[stroke.id] = stroke;
        }
      }
      if (incomingSheet != null) {
        for (final stroke in incomingSheet.inkStrokes) {
          final shouldTake = stroke.scope != InkStrokeScope.canvas &&
              stroke.anchorNodeId != null &&
              incomingSelectedNodeIds.contains(stroke.anchorNodeId);
          if (shouldTake) {
            byId[stroke.id] = stroke;
          }
        }
      }
    }

    final out = <MindInkStroke>[];
    for (final stroke in byId.values) {
      if (stroke.scope == InkStrokeScope.canvas) {
        out.add(stroke);
        continue;
      }
      final anchorId = stroke.anchorNodeId;
      if (anchorId != null && validNodeIds.contains(anchorId)) {
        out.add(stroke);
      } else {
        onDropped();
      }
    }
    return out;
  }
}

class _MergedSheetOutput {
  const _MergedSheetOutput({
    required this.sheet,
    required this.adoptedIncomingNodes,
    required this.keptBaseNodes,
    required this.droppedAnnotations,
    required this.droppedInk,
  });

  final MindCanvasSheet sheet;
  final int adoptedIncomingNodes;
  final int keptBaseNodes;
  final int droppedAnnotations;
  final int droppedInk;
}
