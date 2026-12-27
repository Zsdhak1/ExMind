part of 'mind_map_controller.dart';

extension _HarnessTreeEdits on MindMapController {
  Future<Map<String, dynamic>> _handleBridgeUpdateNodes(
    Map<String, dynamic> args,
  ) async {
    final updates = args['updates'];
    if (_nonEmptyId(args['projectId']) == null ||
        _nonEmptyId(args['sheetId']) == null ||
        args['expectedRevision'] is! int ||
        updates is! List ||
        updates.isEmpty) {
      return {
        'ok': false,
        'code': 'INVALID_ARGUMENT',
        'error': '需要 projectId、sheetId、整数 expectedRevision 和非空 updates',
      };
    }

    return _withLockedTargetSheet(
      args,
      action: (project, sheet, _) async {
        final editing =
            project.id == _activeProject?.id &&
                sheet.id == project.activeSheetId
            ? editingNodeId
            : null;
        final batch = _SheetEditBatch(sheet, editing);
        for (var i = 0; i < updates.length; i++) {
          try {
            batch.apply(updates[i]);
          } on _InvalidEdit catch (e) {
            return {
              'ok': false,
              'code': e.code,
              'error': e.message,
              'updateIndex': i,
            };
          }
        }

        if (batch.changed.isNotEmpty) {
          await _applySheetMutationToProject(
            project: project,
            targetSheet: sheet,
            updatedNodes: batch.nodes,
            recordUndo: true,
            eventType: 'project_updated',
            changedNodeId: batch.changed.first,
          );
          final firstHarness = batch.nodes[batch.changed.first]?.harness?.harnessName;
          emitAiCanvasEffect(
            kind: AiCanvasEffectKind.nodesUpdated,
            projectId: project.id,
            sheetId: sheet.id,
            nodeIds: batch.changed.toList(growable: false),
            sourceLabel: (firstHarness != null && firstHarness.trim().isNotEmpty)
                ? firstHarness.trim()
                : 'MCP Agent',
            actionSummary: '更新 ${batch.changed.length} 项',
            isFromMcp: true,
          );
        }
        return {
          'ok': true,
          'projectId': project.id,
          'sheetId': sheet.id,
          'updatedNodeIds': batch.changed.toList(),
          'revision': _bridgeRevision,
          'projectRevision': projectRevisionOf(project.id),
        };
      },
    );
  }
}

String? _nonEmptyId(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;

class _InvalidEdit implements Exception {
  const _InvalidEdit(this.code, this.message);
  final String code, message;
}

/// Work on a private copy. Each insertion sees the preceding edits, and
/// neither parent lists nor the live sheet change until the batch succeeds.
class _SheetEditBatch {
  _SheetEditBatch(this.sheet, this.editingId) : nodes = Map.of(sheet.nodes);
  final MindCanvasSheet sheet;
  final String? editingId;
  final Map<String, MindNode> nodes;
  final changed = <String>{};
  final now = DateTime.now().toUtc();
  static const fields = {'nodeId', 'title', 'parentId', 'index', 'isCollapsed'};

  void apply(Object? raw) {
    if (raw is! Map<String, dynamic> ||
        raw.length < 2 ||
        raw.keys.any((k) => !fields.contains(k)) ||
        _nonEmptyId(raw['nodeId']) == null ||
        (raw.containsKey('parentId') && _nonEmptyId(raw['parentId']) == null) ||
        (raw.containsKey('index') && raw['index'] is! int) ||
        (raw.containsKey('isCollapsed') && raw['isCollapsed'] is! bool) ||
        (raw.containsKey('title') && _nonEmptyId(raw['title']) == null)) {
      throw const _InvalidEdit('INVALID_ARGUMENT', '请提供节点 ID 和有效的编辑字段');
    }
    final id = _nonEmptyId(raw['nodeId'])!;
    final node = nodes[id];
    if (node == null) throw _InvalidEdit('NODE_NOT_FOUND', '未找到节点 $id');
    final title =
        (raw['title'] as String?)
            ?.trim()
            .replaceAll('\r\n', '\n')
            .replaceAll('\r', '\n') ??
        node.title;
    final collapsed = raw['isCollapsed'] as bool? ?? node.isCollapsed;
    if (id == editingId && title != node.title) {
      throw const _InvalidEdit('NODE_EDITING', '节点正在编辑，请结束编辑后重试');
    }
    if (raw.containsKey('parentId') || raw.containsKey('index')) {
      _move(node, _nonEmptyId(raw['parentId']), raw['index'] as int?);
    }
    if (title != node.title || collapsed != node.isCollapsed) {
      nodes[id] = nodes[id]!.copyWith(
        title: title,
        isCollapsed: collapsed,
        updatedAt: now,
      );
      changed.add(id);
    }
  }

  void _move(MindNode node, String? parentId, int? index) {
    if (node.id == sheet.rootNodeId || node.parentId == null) {
      throw const _InvalidEdit('ROOT_MOVE', '根节点不能移动');
    }
    final old = nodes[node.parentId];
    final parent = nodes[parentId ?? node.parentId];
    if (parent == null) {
      throw _InvalidEdit('NODE_NOT_FOUND', '未找到父节点 $parentId');
    }
    if (old == null || !old.childrenIds.contains(node.id)) {
      throw const _InvalidEdit('INVALID_TREE', '原父子关系不完整');
    }
    final same = old.id == parent.id;
    if (!same) {
      final visited = {node.id};
      MindNode? cursor = parent;
      while (cursor != null) {
        if (!visited.add(cursor.id)) {
          throw const _InvalidEdit('CYCLE', '不能移到自身或后代节点下');
        }
        cursor = nodes[cursor.parentId];
      }
      if (parent.childrenIds.contains(node.id)) {
        throw const _InvalidEdit('INVALID_TREE', '目标父节点已有该引用');
      }
    }
    final previous = old.childrenIds.indexOf(node.id);
    final siblings = List.of(old.childrenIds)..removeAt(previous);
    final destination = same ? siblings : List.of(parent.childrenIds);
    final at = index ?? (same ? previous : destination.length);
    if (at < 0 || at > destination.length) {
      throw _InvalidEdit(
        'INVALID_INDEX',
        '插入位置应在 0 至 ${destination.length} 之间',
      );
    }
    if (same && at == previous) return;
    destination.insert(at, node.id);
    if (!same) {
      nodes[old.id] = old.copyWith(childrenIds: siblings, updatedAt: now);
    }
    nodes[parent.id] = parent.copyWith(
      childrenIds: destination,
      updatedAt: now,
    );
    // Reattaching a floating topic restores its edge and automatic layout.
    nodes[node.id] = same
        ? node.copyWith(updatedAt: now)
        : node.copyWith(
            parentId: parent.id,
            branchSide: null,
            freePosition: null,
            style: node.isFloating
                ? node.style.copyWith(edgeStyle: null)
                : node.style,
            updatedAt: now,
          );
    changed.add(node.id);
  }
}
