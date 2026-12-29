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
    if (args.containsKey('stageForReview') && args['stageForReview'] is! bool) {
      return {
        'ok': false,
        'code': 'INVALID_ARGUMENT',
        'error': 'stageForReview 必须为布尔值',
      };
    }

    return _withLockedTargetSheet(
      args,
      action: (project, sheet, _) async {
        final isActiveView =
            project.id == _activeProject?.id &&
            sheet.id == project.activeSheetId;
        final editing = isActiveView ? editingNodeId : null;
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

        final shouldStage = _shouldStageMcpReview(args);
        var staged = false;
        var pendingBadgeRecorded = false;
        if (batch.changed.isNotEmpty) {
          final preSnapshot = isActiveView ? _activeProject : null;
          await _applySheetMutationToProject(
            project: project,
            targetSheet: sheet,
            updatedNodes: batch.nodes,
            recordUndo: true,
            eventType: 'project_updated',
            changedNodeId: batch.changed.first,
          );
          final firstHarness =
              batch.nodes[batch.changed.first]?.harness?.harnessName;
          final sourceLabel =
              (firstHarness != null && firstHarness.trim().isNotEmpty)
              ? firstHarness.trim()
              : 'MCP Agent';
          if (shouldStage) {
            final outcome = _recordMcpStagingOrBadge(
              project: project,
              sheet: sheet,
              parentNodeId: batch.nodes[batch.changed.first]?.parentId ??
                  sheet.rootNodeId,
              addedNodeIds: const <String>{},
              modifiedNodeIds: batch.changed,
              summary: '$sourceLabel 修改了 ${batch.changed.length} 个节点',
              sourceLabel: sourceLabel,
              preSnapshot: preSnapshot,
            );
            staged = outcome.staged;
            pendingBadgeRecorded = outcome.badgeRecorded;
          }
          emitAiCanvasEffect(
            kind: AiCanvasEffectKind.nodesUpdated,
            projectId: project.id,
            sheetId: sheet.id,
            nodeIds: batch.changed.toList(growable: false),
            sourceLabel: sourceLabel,
            actionSummary: '更新 ${batch.changed.length} 项',
            isFromMcp: true,
          );
        }
        return {
          'ok': true,
          'projectId': project.id,
          'sheetId': sheet.id,
          'updatedNodeIds': batch.changed.toList(),
          'staged': staged,
          if (pendingBadgeRecorded) 'pendingReviewBadgeRecorded': true,
          'revision': _bridgeRevision,
          'projectRevision': projectRevisionOf(project.id),
        };
      },
    );
  }
}

String? _nonEmptyId(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;

final RegExp _isoDatePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');
const Set<String> _validCalloutTones = <String>{
  'decision',
  'risk',
  'blocked',
  'idea',
};

NodeKind _parseStrictNodeKind(Object? raw) {
  if (raw is! String || raw.trim().isEmpty) {
    throw const _InvalidEdit('INVALID_ARGUMENT', 'kind 必须为有效的节点类型字符串');
  }
  final name = raw.trim();
  for (final value in NodeKind.values) {
    if (value.name == name) return value;
  }
  throw _InvalidEdit('INVALID_ARGUMENT', '不支持的节点类型：$name');
}

String? _parseStrictDueDate(Object? raw) {
  if (raw == null) return null;
  if (raw is! String) {
    throw const _InvalidEdit('INVALID_ARGUMENT', 'dueDate 必须为 YYYY-MM-DD 字符串或 null');
  }
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  if (!_isoDatePattern.hasMatch(trimmed)) {
    throw _InvalidEdit('INVALID_ARGUMENT', 'dueDate 格式无效（应为 YYYY-MM-DD）：$trimmed');
  }
  final parts = trimmed.split('-');
  final year = int.parse(parts[0]);
  final month = int.parse(parts[1]);
  final day = int.parse(parts[2]);
  final parsed = DateTime.utc(year, month, day);
  if (parsed.year != year || parsed.month != month || parsed.day != day) {
    throw _InvalidEdit('INVALID_ARGUMENT', 'dueDate 日期不存在：$trimmed');
  }
  return trimmed;
}

Map<String, String> _parseStrictCustomProps(Object? raw) {
  if (raw is! Map) {
    throw const _InvalidEdit('INVALID_ARGUMENT', 'customProps 必须为字符串键值对对象');
  }
  final result = <String, String>{};
  for (final entry in raw.entries) {
    if (entry.key is! String || (entry.key as String).trim().isEmpty) {
      throw const _InvalidEdit('INVALID_ARGUMENT', 'customProps 的键必须为非空字符串');
    }
    if (entry.value is! String) {
      throw _InvalidEdit(
        'INVALID_ARGUMENT',
        'customProps[${entry.key}] 的值必须为字符串',
      );
    }
    result[(entry.key as String).trim()] = entry.value as String;
  }
  return result;
}

NodePayload? _parseStrictNodePayload(
  Object? raw, {
  required NodeKind kind,
  NodePayload? base,
}) {
  if (raw == null) return null;
  if (raw is! Map<String, dynamic>) {
    throw const _InvalidEdit('INVALID_ARGUMENT', 'payload 必须为对象或 null');
  }
  final merged = <String, dynamic>{
    if (base != null) ...base.toJson(),
  };

  for (final entry in raw.entries) {
    final k = entry.key;
    final v = entry.value;
    switch (k) {
      case 'checklistItems':
        if (v is! List) {
          throw const _InvalidEdit('INVALID_ARGUMENT', 'payload.checklistItems 必须为数组');
        }
        final parsedItems = <Map<String, dynamic>>[];
        for (var i = 0; i < v.length; i++) {
          final item = v[i];
          if (item is! Map<String, dynamic>) {
            throw const _InvalidEdit('INVALID_ARGUMENT', 'checklistItems 项必须为对象');
          }
          final text = (item['text'] ?? item['title']);
          if (text is! String || text.trim().isEmpty) {
            throw const _InvalidEdit('INVALID_ARGUMENT', 'checklistItems 项缺少非空 text');
          }
          if (item.containsKey('isDone') && item['isDone'] is! bool) {
            throw const _InvalidEdit('INVALID_ARGUMENT', 'checklistItems.isDone 必须为布尔值');
          }
          final id = (item['id'] is String && (item['id'] as String).trim().isNotEmpty)
              ? (item['id'] as String).trim()
              : 'chk_${i + 1}';
          parsedItems.add(<String, dynamic>{
            'id': id,
            'text': text.trim(),
            'isDone': item['isDone'] == true,
          });
        }
        merged['checklistItems'] = parsedItems;
      case 'codeLanguage':
      case 'codeContent':
      case 'linkDomain':
      case 'linkDescription':
      case 'metricValue':
      case 'metricTarget':
      case 'metricUnit':
      case 'imageLocalPath':
      case 'imageManagedPath':
      case 'imageWebUrl':
      case 'remoteRepoPath':
      case 'onlineViewUrl':
      case 'onlineDownloadUrl':
        if (v != null && v is! String) {
          throw _InvalidEdit('INVALID_ARGUMENT', 'payload.$k 必须为字符串');
        }
        if (v == null) {
          merged.remove(k);
        } else {
          merged[k] = v;
        }
      case 'linkUrl':
        if (v != null && v is! String) {
          throw const _InvalidEdit('INVALID_ARGUMENT', 'payload.linkUrl 必须为字符串');
        }
        if (v == null || (v as String).trim().isEmpty) {
          merged.remove('linkUrl');
        } else {
          final trimmed = v.trim();
          final uri = Uri.tryParse(trimmed);
          final scheme = uri?.scheme.toLowerCase() ?? '';
          if (uri == null || (scheme != 'http' && scheme != 'https')) {
            throw _InvalidEdit(
              'INVALID_ARGUMENT',
              'payload.linkUrl 必须为有效的 http/https 链接：$trimmed',
            );
          }
          merged['linkUrl'] = trimmed;
          merged.putIfAbsent('linkDomain', () => uri.host);
        }
      case 'calloutTone':
        if (v == null) {
          merged.remove('calloutTone');
        } else if (v is! String || !_validCalloutTones.contains(v.trim())) {
          throw _InvalidEdit(
            'INVALID_ARGUMENT',
            'payload.calloutTone 必须为 decision / risk / blocked / idea 之一',
          );
        } else {
          merged['calloutTone'] = v.trim();
        }
      case 'metricProgress':
        if (v == null) {
          merged.remove('metricProgress');
        } else if (v is! num || v.isNaN || v < 0 || v > 1) {
          throw const _InvalidEdit(
            'INVALID_ARGUMENT',
            'payload.metricProgress 必须为 0.0 到 1.0 之间的数字',
          );
        } else {
          merged['metricProgress'] = v.toDouble();
        }
      case 'displayWidth':
      case 'imageNaturalWidth':
      case 'imageNaturalHeight':
      case 'previewAspectRatio':
        if (v == null) {
          merged.remove(k);
        } else if (v is! num || v.isNaN || v <= 0) {
          throw _InvalidEdit('INVALID_ARGUMENT', 'payload.$k 必须为正数');
        } else {
          merged[k] = v.toDouble();
        }
      case 'previewPage':
      case 'pageCount':
      case 'fileSizeBytes':
        if (v == null) {
          merged.remove(k);
        } else if (v is! int || v < 0) {
          throw _InvalidEdit('INVALID_ARGUMENT', 'payload.$k 必须为非负整数');
        } else {
          merged[k] = v;
        }
      case 'fileDisplayMode':
        if (v == null) {
          merged.remove('fileDisplayMode');
        } else if (v is! String ||
            !FileNodeDisplayMode.values.any((e) => e.name == v.trim())) {
          throw const _InvalidEdit(
            'INVALID_ARGUMENT',
            'payload.fileDisplayMode 必须为 badgeCard 或 inlinePreview',
          );
        } else {
          merged['fileDisplayMode'] = v.trim();
        }
      case 'onlineViewable':
        if (v is! bool) {
          throw const _InvalidEdit('INVALID_ARGUMENT', 'payload.onlineViewable 必须为布尔值');
        }
        merged['onlineViewable'] = v;
      case 'fileRef':
        if (v == null) {
          merged.remove('fileRef');
        } else if (v is! Map<String, dynamic>) {
          throw const _InvalidEdit('INVALID_ARGUMENT', 'payload.fileRef 必须为对象');
        } else {
          final name = v['name'];
          if (name is! String || name.trim().isEmpty) {
            throw const _InvalidEdit('INVALID_ARGUMENT', 'payload.fileRef.name 必须为非空字符串');
          }
          merged['fileRef'] = <String, dynamic>{
            'id': (v['id'] is String && (v['id'] as String).trim().isNotEmpty)
                ? (v['id'] as String).trim()
                : 'att_${MindMapController._uuid.v4().substring(0, 8)}',
            'name': name.trim(),
            if (v['localPath'] is String) 'localPath': v['localPath'],
            if (v['webFallbackUrl'] is String) 'webFallbackUrl': v['webFallbackUrl'],
            if (v['kind'] is String) 'kind': v['kind'],
          };
        }
      default:
        throw _InvalidEdit('INVALID_ARGUMENT', '未知的 payload 字段：$k');
    }
  }

  if (kind == NodeKind.topic && merged.isEmpty) {
    return null;
  }
  return NodePayload.fromJson(merged);
}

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
  static const fields = {
    'nodeId',
    'title',
    'parentId',
    'index',
    'isCollapsed',
    'kind',
    'payload',
    'isContentCollapsed',
    'note',
    'isTask',
    'isDone',
    'dueDate',
    'isDeliverable',
    'customProps',
  };

  void apply(Object? raw) {
    if (raw is! Map<String, dynamic> ||
        raw.length < 2 ||
        raw.keys.any((k) => !fields.contains(k)) ||
        _nonEmptyId(raw['nodeId']) == null ||
        (raw.containsKey('parentId') && _nonEmptyId(raw['parentId']) == null) ||
        (raw.containsKey('index') && raw['index'] is! int) ||
        (raw.containsKey('isCollapsed') && raw['isCollapsed'] is! bool) ||
        (raw.containsKey('isContentCollapsed') &&
            raw['isContentCollapsed'] is! bool) ||
        (raw.containsKey('isTask') && raw['isTask'] is! bool) ||
        (raw.containsKey('isDone') && raw['isDone'] is! bool) ||
        (raw.containsKey('isDeliverable') && raw['isDeliverable'] is! bool) ||
        (raw.containsKey('note') && raw['note'] is! String) ||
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
    final contentCollapsed =
        raw['isContentCollapsed'] as bool? ?? node.isContentCollapsed;
    final nextKind = raw.containsKey('kind')
        ? _parseStrictNodeKind(raw['kind'])
        : node.kind;
    final nextPayload = raw.containsKey('payload')
        ? _parseStrictNodePayload(
            raw['payload'],
            kind: nextKind,
            base: raw['payload'] == null ? null : node.payload,
          )
        : (nextKind == NodeKind.topic && raw.containsKey('kind')
              ? null
              : node.payload);
    final nextNote = raw.containsKey('note')
        ? (raw['note'] as String).replaceAll('\r\n', '\n').replaceAll('\r', '\n')
        : node.note;
    final nextDone = raw['isDone'] as bool? ?? node.isDone;
    final nextTask = raw.containsKey('isTask')
        ? raw['isTask'] as bool
        : (raw.containsKey('isDone') && nextDone ? true : node.isTask);
    final nextDueDate = raw.containsKey('dueDate')
        ? _parseStrictDueDate(raw['dueDate'])
        : node.dueDate;
    final nextDeliverable =
        raw['isDeliverable'] as bool? ?? node.isDeliverable;
    final nextCustomProps = raw.containsKey('customProps')
        ? _parseStrictCustomProps(raw['customProps'])
        : node.customProps;

    if (id == editingId && title != node.title) {
      throw const _InvalidEdit('NODE_EDITING', '节点正在编辑，请结束编辑后重试');
    }
    if (raw.containsKey('parentId') || raw.containsKey('index')) {
      _move(node, _nonEmptyId(raw['parentId']), raw['index'] as int?);
    }
    final current = nodes[id]!;
    final propsChanged =
        title != current.title ||
        collapsed != current.isCollapsed ||
        contentCollapsed != current.isContentCollapsed ||
        nextKind != current.kind ||
        nextPayload != current.payload ||
        nextNote != current.note ||
        nextTask != current.isTask ||
        nextDone != current.isDone ||
        nextDueDate != current.dueDate ||
        nextDeliverable != current.isDeliverable ||
        !_mapsEqual(nextCustomProps, current.customProps);

    if (propsChanged) {
      nodes[id] = current.copyWith(
        title: title,
        isCollapsed: collapsed,
        isContentCollapsed: contentCollapsed,
        kind: nextKind,
        payload: nextPayload,
        note: nextNote,
        isTask: nextTask,
        isDone: nextDone,
        dueDate: nextDueDate,
        isDeliverable: nextDeliverable,
        customProps: nextCustomProps,
        updatedAt: now,
      );
      changed.add(id);
    }
  }

  static bool _mapsEqual(Map<String, String> a, Map<String, String> b) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (b[entry.key] != entry.value) return false;
    }
    return true;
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
