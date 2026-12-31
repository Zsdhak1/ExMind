import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'mind_map_project.dart';
import 'mind_node.dart';

/// 规范化 JSON（递归按键排序，剥离易变的 `updatedAt` 时间戳），用于跨端语义内容比对。
Object? _canonicalizeValue(Object? value, {bool stripUpdatedAt = true}) {
  if (value is Map) {
    final sortedKeys = value.keys
        .map((k) => k.toString())
        .where((k) => !(stripUpdatedAt && k == 'updatedAt'))
        .toList()
      ..sort();
    return <String, Object?>{
      for (final key in sortedKeys)
        key: _canonicalizeValue(value[key], stripUpdatedAt: stripUpdatedAt),
    };
  }
  if (value is List) {
    return value
        .map((item) => _canonicalizeValue(item, stripUpdatedAt: stripUpdatedAt))
        .toList(growable: false);
  }
  return value;
}

/// 计算导图项目的语义内容 SHA-256 哈希（忽略项目与节点上的易变 `updatedAt`）。
String computeProjectSemanticHash(MindMapProject project) {
  final canonical = _canonicalizeValue(project.toJson(), stripUpdatedAt: true);
  final encoded = utf8.encode(jsonEncode(canonical));
  return sha256.convert(encoded).toString();
}

/// 单节点冲突变更类型。
enum SyncNodeChangeKind {
  addedLocal,
  addedRemote,
  modified,
}

/// 结构化字段差异类型，供界面按组件（状态标签、色点、文件名芯片等）直观呈现。
enum SyncFieldDiffKind {
  text,
  taskStatus,
  styleColor,
  attachmentCount,
  children,
  flag,
}

/// 单个字段在本地与云端之间的结构化差异。
class SyncFieldDiff {
  const SyncFieldDiff({
    required this.field,
    required this.kind,
    this.localText,
    this.remoteText,
    this.localBool,
    this.remoteBool,
    this.localColorHex,
    this.remoteColorHex,
    this.localItems = const <String>[],
    this.remoteItems = const <String>[],
  });

  final String field;
  final SyncFieldDiffKind kind;
  final String? localText;
  final String? remoteText;
  final bool? localBool;
  final bool? remoteBool;
  final String? localColorHex;
  final String? remoteColorHex;
  final List<String> localItems;
  final List<String> remoteItems;
}

/// 冲突差异中的单条节点变动明细。
class SyncNodeDiffItem {
  const SyncNodeDiffItem({
    required this.sheetId,
    required this.sheetTitle,
    required this.nodeId,
    required this.kind,
    this.localTitle,
    this.remoteTitle,
    this.changedFields = const <String>[],
    this.fieldDiffs = const <SyncFieldDiff>[],
    this.localDetail,
    this.remoteDetail,
  });

  final String sheetId;
  final String sheetTitle;
  final String nodeId;
  final SyncNodeChangeKind kind;
  final String? localTitle;
  final String? remoteTitle;
  final List<String> changedFields;
  final List<SyncFieldDiff> fieldDiffs;
  final String? localDetail;
  final String? remoteDetail;

  String get displayTitle => switch (kind) {
        SyncNodeChangeKind.addedLocal => localTitle ?? nodeId,
        SyncNodeChangeKind.addedRemote => remoteTitle ?? nodeId,
        SyncNodeChangeKind.modified => localTitle ?? remoteTitle ?? nodeId,
      };
}

/// 单张画布的非节点级语义差异（画布标题、排版模式、画布样式、标注与墨迹）。
class SyncSheetMetaDiff {
  const SyncSheetMetaDiff({
    required this.sheetId,
    required this.localTitle,
    required this.remoteTitle,
    this.titleChanged = false,
    this.layoutModeChanged = false,
    this.canvasStyleChanged = false,
    this.annotationsChanged = false,
    this.inkStrokesChanged = false,
  });

  final String sheetId;
  final String localTitle;
  final String remoteTitle;
  final bool titleChanged;
  final bool layoutModeChanged;
  final bool canvasStyleChanged;
  final bool annotationsChanged;
  final bool inkStrokesChanged;

  bool get hasAnyChange =>
      titleChanged ||
      layoutModeChanged ||
      canvasStyleChanged ||
      annotationsChanged ||
      inkStrokesChanged;

  String get displayTitle =>
      localTitle == remoteTitle ? localTitle : '$localTitle / $remoteTitle';

  List<String> get changedLabels => <String>[
        if (titleChanged) '画布标题',
        if (layoutModeChanged) '排版模式',
        if (canvasStyleChanged) '画布样式',
        if (annotationsChanged) '关系/外框/概要标注',
        if (inkStrokesChanged) '画布墨迹',
      ];
}

/// 本地与云端两份导图快照之间的完整结构化差异摘要。
class SyncProjectDiff {
  const SyncProjectDiff({
    required this.localName,
    required this.remoteName,
    required this.nameChanged,
    required this.layoutModeChanged,
    required this.localUpdatedAt,
    required this.remoteUpdatedAt,
    required this.localNodeCount,
    required this.remoteNodeCount,
    required this.localSheetCount,
    required this.remoteSheetCount,
    this.addedSheetsLocal = const <String>[],
    this.addedSheetsRemote = const <String>[],
    this.nodeChanges = const <SyncNodeDiffItem>[],
    this.sheetMetaChanges = const <SyncSheetMetaDiff>[],
  });

  final String localName;
  final String remoteName;
  final bool nameChanged;
  final bool layoutModeChanged;
  final DateTime localUpdatedAt;
  final DateTime remoteUpdatedAt;
  final int localNodeCount;
  final int remoteNodeCount;
  final int localSheetCount;
  final int remoteSheetCount;
  final List<String> addedSheetsLocal;
  final List<String> addedSheetsRemote;
  final List<SyncNodeDiffItem> nodeChanges;
  final List<SyncSheetMetaDiff> sheetMetaChanges;

  int get localOnlyCount => nodeChanges
      .where((e) => e.kind == SyncNodeChangeKind.addedLocal)
      .length;

  int get remoteOnlyCount => nodeChanges
      .where((e) => e.kind == SyncNodeChangeKind.addedRemote)
      .length;

  int get modifiedCount =>
      nodeChanges.where((e) => e.kind == SyncNodeChangeKind.modified).length;

  bool get hasSemanticChanges =>
      nameChanged ||
      layoutModeChanged ||
      addedSheetsLocal.isNotEmpty ||
      addedSheetsRemote.isNotEmpty ||
      nodeChanges.isNotEmpty ||
      sheetMetaChanges.isNotEmpty;

  String get humanSummary {
    if (!hasSemanticChanges) {
      return '本地与云端内容实质一致（仅元数据或同步版本号不同）';
    }
    final hasSheetTitleDiff = sheetMetaChanges.any((e) => e.titleChanged);
    final hasSheetStyleDiff = sheetMetaChanges.any((e) => e.canvasStyleChanged);
    final hasAnnotationOrInkDiff = sheetMetaChanges.any(
      (e) => e.annotationsChanged || e.inkStrokesChanged,
    );
    final parts = <String>[
      if (nameChanged) '项目名已变更',
      if (layoutModeChanged) '排版模式已变更',
      if (hasSheetTitleDiff) '画布标题已变更',
      if (hasSheetStyleDiff) '画布样式已变更',
      if (hasAnnotationOrInkDiff) '标注/墨迹已变更',
      if (addedSheetsLocal.isNotEmpty) '本地新增 ${addedSheetsLocal.length} 个画布',
      if (addedSheetsRemote.isNotEmpty) '云端新增 ${addedSheetsRemote.length} 个画布',
      if (modifiedCount > 0) '$modifiedCount 个节点被修改',
      if (localOnlyCount > 0) '本地多出 $localOnlyCount 个节点',
      if (remoteOnlyCount > 0) '云端多出 $remoteOnlyCount 个节点',
    ];
    return parts.join('，');
  }
}

String _compactText(String? raw, {int maxLen = 72}) {
  final cleaned = (raw ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (cleaned.isEmpty) return '（空）';
  if (cleaned.length <= maxLen) return cleaned;
  return '${cleaned.substring(0, maxLen)}…';
}

String _canonicalJson(Object? value) {
  return jsonEncode(_canonicalizeValue(value, stripUpdatedAt: true));
}

bool _listEquals(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

String _describeNodeDiffSummary(
  MindNode node,
  MindNode other,
  Map<String, MindNode> ownNodes,
  List<String> fields,
) {
  final snippets = <String>[];
  for (final field in fields) {
    switch (field) {
      case '标题':
        snippets.add('标题：${_compactText(node.title, maxLen: 36)}');
      case '备注':
        snippets.add('备注：${_compactText(node.note, maxLen: 44)}');
      case '任务状态':
        snippets.add(
          node.isTask ? (node.isDone ? '任务：已完成' : '任务：未完成') : '普通节点',
        );
      case '交付物':
        snippets.add(node.isDeliverable ? '星标交付物' : '非交付物');
      case '子节点顺序':
        final otherSet = other.childrenIds.toSet();
        final extra = node.childrenIds
            .where((id) => !otherSet.contains(id))
            .map((id) => _compactText(ownNodes[id]?.title ?? id, maxLen: 20))
            .toList(growable: false);
        if (extra.isNotEmpty) {
          final preview = extra.take(2).join('、');
          final tail = extra.length > 2 ? ' 等 ${extra.length} 项' : '';
          snippets.add('子节点 ${node.childrenIds.length} 个（多出：$preview$tail）');
        } else {
          snippets.add('子节点顺序已调整（共 ${node.childrenIds.length} 个）');
        }
      case '附件':
        snippets.add('附件 ${node.attachments.length} 项');
      default:
        snippets.add(field);
    }
  }
  return snippets.join(' · ');
}

String _taskLabel(MindNode node) {
  if (!node.isTask) return '普通节点';
  return node.isDone ? '已完成' : '未完成';
}

List<SyncFieldDiff> _buildStructuredFieldDiffs(
  MindNode ln,
  MindNode rn,
  Map<String, MindNode> localNodes,
  Map<String, MindNode> remoteNodes,
  List<String> changedFields,
) {
  final out = <SyncFieldDiff>[];
  for (final field in changedFields) {
    switch (field) {
      case '标题':
        out.add(
          SyncFieldDiff(
            field: field,
            kind: SyncFieldDiffKind.text,
            localText: _compactText(ln.title, maxLen: 60),
            remoteText: _compactText(rn.title, maxLen: 60),
          ),
        );
      case '备注':
        out.add(
          SyncFieldDiff(
            field: field,
            kind: SyncFieldDiffKind.text,
            localText: _compactText(ln.note, maxLen: 72),
            remoteText: _compactText(rn.note, maxLen: 72),
          ),
        );
      case '任务状态':
        out.add(
          SyncFieldDiff(
            field: '任务',
            kind: SyncFieldDiffKind.taskStatus,
            localBool: ln.isTask && ln.isDone,
            remoteBool: rn.isTask && rn.isDone,
            localText: _taskLabel(ln),
            remoteText: _taskLabel(rn),
          ),
        );
      case '交付物':
        out.add(
          SyncFieldDiff(
            field: field,
            kind: SyncFieldDiffKind.flag,
            localBool: ln.isDeliverable,
            remoteBool: rn.isDeliverable,
            localText: ln.isDeliverable ? '星标交付物' : '常规节点',
            remoteText: rn.isDeliverable ? '星标交付物' : '常规节点',
          ),
        );
      case '样式':
        out.add(
          SyncFieldDiff(
            field: field,
            kind: SyncFieldDiffKind.styleColor,
            localColorHex: ln.style.fillColorHex,
            remoteColorHex: rn.style.fillColorHex,
            localText: ln.style.fillColorHex ?? '默认',
            remoteText: rn.style.fillColorHex ?? '默认',
          ),
        );
      case '附件':
        out.add(
          SyncFieldDiff(
            field: field,
            kind: SyncFieldDiffKind.attachmentCount,
            localItems: ln.attachments.map((e) => e.name).toList(growable: false),
            remoteItems: rn.attachments.map((e) => e.name).toList(growable: false),
            localText: '${ln.attachments.length} 项',
            remoteText: '${rn.attachments.length} 项',
          ),
        );
      case '子节点顺序':
        final remoteChildSet = rn.childrenIds.toSet();
        final localChildSet = ln.childrenIds.toSet();
        final extraLocal = ln.childrenIds
            .where((id) => !remoteChildSet.contains(id))
            .map((id) => _compactText(localNodes[id]?.title ?? id, maxLen: 24))
            .toList(growable: false);
        final extraRemote = rn.childrenIds
            .where((id) => !localChildSet.contains(id))
            .map((id) => _compactText(remoteNodes[id]?.title ?? id, maxLen: 24))
            .toList(growable: false);
        out.add(
          SyncFieldDiff(
            field: '子节点',
            kind: SyncFieldDiffKind.children,
            localItems: extraLocal,
            remoteItems: extraRemote,
            localText: '${ln.childrenIds.length} 个',
            remoteText: '${rn.childrenIds.length} 个',
          ),
        );
      case '折叠状态':
        out.add(
          SyncFieldDiff(
            field: '折叠',
            kind: SyncFieldDiffKind.flag,
            localBool: ln.isCollapsed,
            remoteBool: rn.isCollapsed,
            localText: ln.isCollapsed ? '已折叠' : '已展开',
            remoteText: rn.isCollapsed ? '已折叠' : '已展开',
          ),
        );
      default:
        out.add(
          SyncFieldDiff(
            field: field,
            kind: SyncFieldDiffKind.text,
            localText: '本地已变更',
            remoteText: '云端版本不同',
          ),
        );
    }
  }
  return out;
}

/// 逐画布、逐节点计算本地与云端导图快照的语义差异。
SyncProjectDiff computeSyncProjectDiff(
  MindMapProject local,
  MindMapProject remote,
) {
  final localSheets = local.resolvedSheets;
  final remoteSheets = remote.resolvedSheets;
  final localSheetMap = <String, MindCanvasSheet>{
    for (final sheet in localSheets) sheet.id: sheet,
  };
  final remoteSheetMap = <String, MindCanvasSheet>{
    for (final sheet in remoteSheets) sheet.id: sheet,
  };

  final addedSheetsLocal = <String>[];
  final addedSheetsRemote = <String>[];
  final nodeChanges = <SyncNodeDiffItem>[];
  final sheetMetaChanges = <SyncSheetMetaDiff>[];

  final seenSheetIds = <String>{
    ...localSheetMap.keys,
    ...remoteSheetMap.keys,
  };

  for (final sheetId in seenSheetIds) {
    final lSheet = localSheetMap[sheetId];
    final rSheet = remoteSheetMap[sheetId];
    if (lSheet != null && rSheet == null) {
      addedSheetsLocal.add(lSheet.title);
      for (final node in lSheet.nodes.values) {
        nodeChanges.add(
          SyncNodeDiffItem(
            sheetId: sheetId,
            sheetTitle: lSheet.title,
            nodeId: node.id,
            kind: SyncNodeChangeKind.addedLocal,
            localTitle: _compactText(node.title, maxLen: 48),
            localDetail: node.hasNote ? _compactText(node.note) : '所在画布仅存在于本地',
          ),
        );
      }
      continue;
    }
    if (lSheet == null && rSheet != null) {
      addedSheetsRemote.add(rSheet.title);
      for (final node in rSheet.nodes.values) {
        nodeChanges.add(
          SyncNodeDiffItem(
            sheetId: sheetId,
            sheetTitle: rSheet.title,
            nodeId: node.id,
            kind: SyncNodeChangeKind.addedRemote,
            remoteTitle: _compactText(node.title, maxLen: 48),
            remoteDetail: node.hasNote ? _compactText(node.note) : '所在画布仅存在于云端',
          ),
        );
      }
      continue;
    }
    if (lSheet == null || rSheet == null) continue;

    final titleChanged = lSheet.title != rSheet.title;
    final sheetLayoutChanged = lSheet.layoutMode != rSheet.layoutMode;
    final canvasStyleChanged = lSheet.canvasStyle != rSheet.canvasStyle;
    final annotationsChanged =
        _canonicalJson(lSheet.relationships.map((e) => e.toJson()).toList()) !=
                _canonicalJson(
                    rSheet.relationships.map((e) => e.toJson()).toList()) ||
            _canonicalJson(lSheet.boundaries.map((e) => e.toJson()).toList()) !=
                _canonicalJson(
                    rSheet.boundaries.map((e) => e.toJson()).toList()) ||
            _canonicalJson(lSheet.summaries.map((e) => e.toJson()).toList()) !=
                _canonicalJson(
                    rSheet.summaries.map((e) => e.toJson()).toList());
    final inkStrokesChanged =
        _canonicalJson(lSheet.inkStrokes.map((e) => e.toJson()).toList()) !=
            _canonicalJson(rSheet.inkStrokes.map((e) => e.toJson()).toList());
    final metaDiff = SyncSheetMetaDiff(
      sheetId: sheetId,
      localTitle: lSheet.title,
      remoteTitle: rSheet.title,
      titleChanged: titleChanged,
      layoutModeChanged: sheetLayoutChanged,
      canvasStyleChanged: canvasStyleChanged,
      annotationsChanged: annotationsChanged,
      inkStrokesChanged: inkStrokesChanged,
    );
    if (metaDiff.hasAnyChange) {
      sheetMetaChanges.add(metaDiff);
    }

    final sheetTitle = lSheet.title == rSheet.title
        ? lSheet.title
        : '${lSheet.title} / ${rSheet.title}';
    final allNodeIds = <String>{
      ...lSheet.nodes.keys,
      ...rSheet.nodes.keys,
    };

    for (final nodeId in allNodeIds) {
      final ln = lSheet.nodes[nodeId];
      final rn = rSheet.nodes[nodeId];
      if (ln != null && rn == null) {
        nodeChanges.add(
          SyncNodeDiffItem(
            sheetId: sheetId,
            sheetTitle: sheetTitle,
            nodeId: nodeId,
            kind: SyncNodeChangeKind.addedLocal,
            localTitle: _compactText(ln.title, maxLen: 48),
            localDetail: ln.hasNote ? _compactText(ln.note) : '仅本地存在该节点',
          ),
        );
        continue;
      }
      if (ln == null && rn != null) {
        nodeChanges.add(
          SyncNodeDiffItem(
            sheetId: sheetId,
            sheetTitle: sheetTitle,
            nodeId: nodeId,
            kind: SyncNodeChangeKind.addedRemote,
            remoteTitle: _compactText(rn.title, maxLen: 48),
            remoteDetail: rn.hasNote ? _compactText(rn.note) : '仅云端存在该节点',
          ),
        );
        continue;
      }
      if (ln == null || rn == null) continue;

      final changedFields = <String>[];
      if (ln.title != rn.title) changedFields.add('标题');
      if (ln.note != rn.note) changedFields.add('备注');
      if (ln.isTask != rn.isTask || ln.isDone != rn.isDone) {
        changedFields.add('任务状态');
      }
      if (ln.isDeliverable != rn.isDeliverable) changedFields.add('交付物');
      if (ln.kind != rn.kind) changedFields.add('节点类型');
      if (ln.parentId != rn.parentId) changedFields.add('层级归属');
      if (!_listEquals(ln.childrenIds, rn.childrenIds)) {
        changedFields.add('子节点顺序');
      }
      if (ln.isCollapsed != rn.isCollapsed) changedFields.add('折叠状态');
      if (_canonicalJson(ln.style.toJson()) !=
          _canonicalJson(rn.style.toJson())) {
        changedFields.add('样式');
      }
      if (_canonicalJson(ln.payload?.toJson()) !=
          _canonicalJson(rn.payload?.toJson())) {
        changedFields.add('载荷内容');
      }
      if (_canonicalJson(ln.attachments.map((e) => e.toJson()).toList()) !=
          _canonicalJson(rn.attachments.map((e) => e.toJson()).toList())) {
        changedFields.add('附件');
      }
      if (ln.freePosition != rn.freePosition) {
        changedFields.add('自由位置');
      }
      if (changedFields.isEmpty &&
          _canonicalJson(ln.toJson()) != _canonicalJson(rn.toJson())) {
        changedFields.add('其他属性');
      }

      if (changedFields.isNotEmpty) {
        final fieldDiffs = _buildStructuredFieldDiffs(
          ln,
          rn,
          lSheet.nodes,
          rSheet.nodes,
          changedFields,
        );
        nodeChanges.add(
          SyncNodeDiffItem(
            sheetId: sheetId,
            sheetTitle: sheetTitle,
            nodeId: nodeId,
            kind: SyncNodeChangeKind.modified,
            localTitle: _compactText(ln.title, maxLen: 48),
            remoteTitle: _compactText(rn.title, maxLen: 48),
            changedFields: List<String>.unmodifiable(changedFields),
            fieldDiffs: List<SyncFieldDiff>.unmodifiable(fieldDiffs),
            localDetail: _describeNodeDiffSummary(ln, rn, lSheet.nodes, changedFields),
            remoteDetail: _describeNodeDiffSummary(rn, ln, rSheet.nodes, changedFields),
          ),
        );
      }
    }
  }

  return SyncProjectDiff(
    localName: local.name,
    remoteName: remote.name,
    nameChanged: local.name != remote.name,
    layoutModeChanged: local.layoutMode != remote.layoutMode,
    localUpdatedAt: local.updatedAt.toLocal(),
    remoteUpdatedAt: remote.updatedAt.toLocal(),
    localNodeCount: localSheets.fold<int>(0, (sum, s) => sum + s.nodes.length),
    remoteNodeCount: remoteSheets.fold<int>(0, (sum, s) => sum + s.nodes.length),
    localSheetCount: localSheets.length,
    remoteSheetCount: remoteSheets.length,
    addedSheetsLocal: List<String>.unmodifiable(addedSheetsLocal),
    addedSheetsRemote: List<String>.unmodifiable(addedSheetsRemote),
    nodeChanges: List<SyncNodeDiffItem>.unmodifiable(nodeChanges),
    sheetMetaChanges: List<SyncSheetMetaDiff>.unmodifiable(sheetMetaChanges),
  );
}
