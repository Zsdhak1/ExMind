import 'ai_config.dart';

final RegExp _aiColorHexPattern = RegExp(
  r'^#(?:[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$',
);

/// 校验 AI 提案中的十六进制颜色字符串（仅允许 `#RRGGBB` 或 `#AARRGGBB`）。
/// 非法格式或非字符串返回 `null`，交由渲染层回退默认主题色。
String? sanitizeAiColorHex(Object? raw) {
  if (raw is! String) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  return _aiColorHexPattern.hasMatch(trimmed) ? trimmed : null;
}

/// AI 提案中的单条节点移动/重挂操作（仅作用于当前活动画布）。
class AiMoveNodeAction {
  const AiMoveNodeAction({
    required this.nodeId,
    required this.targetParentId,
    this.index,
  });

  final String nodeId;
  final String targetParentId;
  final int? index;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'nodeId': nodeId,
      'targetParentId': targetParentId,
      if (index != null) 'index': index,
    };
  }

  factory AiMoveNodeAction.fromJson(Map<String, dynamic> json) {
    final rawNodeId = (json['nodeId'] as String?)?.trim() ?? '';
    final rawParentId =
        ((json['targetParentId'] ?? json['parentId']) as String?)?.trim() ?? '';
    final rawIndex = json['index'];
    return AiMoveNodeAction(
      nodeId: rawNodeId,
      targetParentId: rawParentId,
      index: rawIndex is int
          ? rawIndex
          : (rawIndex is num ? rawIndex.toInt() : null),
    );
  }
}

/// AI 提案中的单条跨分支联系线创建操作。
class AiRelationshipAction {
  const AiRelationshipAction({
    required this.sourceNodeId,
    required this.targetNodeId,
    this.label = '',
    this.colorHex,
    this.dashed = true,
  });

  final String sourceNodeId;
  final String targetNodeId;
  final String label;
  final String? colorHex;
  final bool dashed;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'sourceNodeId': sourceNodeId,
      'targetNodeId': targetNodeId,
      if (label.trim().isNotEmpty) 'label': label.trim(),
      if (colorHex != null && colorHex!.trim().isNotEmpty)
        'colorHex': colorHex!.trim(),
      if (!dashed) 'dashed': dashed,
    };
  }

  factory AiRelationshipAction.fromJson(Map<String, dynamic> json) {
    return AiRelationshipAction(
      sourceNodeId: (json['sourceNodeId'] as String?)?.trim() ?? '',
      targetNodeId: (json['targetNodeId'] as String?)?.trim() ?? '',
      label: (json['label'] as String?)?.trim() ?? '',
      colorHex: sanitizeAiColorHex(json['colorHex']),
      dashed: json['dashed'] is bool ? json['dashed'] as bool : true,
    );
  }
}

/// AI 提案中的单条节点外框创建操作。
class AiBoundaryAction {
  AiBoundaryAction({
    required List<String> nodeIds,
    this.title = '外框分组',
    this.colorHex,
  }) : nodeIds = List<String>.unmodifiable(nodeIds);

  final List<String> nodeIds;
  final String title;
  final String? colorHex;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'nodeIds': nodeIds,
      if (title.trim().isNotEmpty) 'title': title.trim(),
      if (colorHex != null && colorHex!.trim().isNotEmpty)
        'colorHex': colorHex!.trim(),
    };
  }

  factory AiBoundaryAction.fromJson(Map<String, dynamic> json) {
    final rawIds = json['nodeIds'];
    final ids = rawIds is List
        ? rawIds
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toSet()
            .toList()
        : const <String>[];
    final rawTitle = (json['title'] as String?)?.trim() ?? '';
    return AiBoundaryAction(
      nodeIds: ids,
      title: rawTitle.isEmpty ? '外框分组' : rawTitle,
      colorHex: sanitizeAiColorHex(json['colorHex']),
    );
  }
}

/// AI 提案中的单条同级节点概要创建操作。
class AiSummaryAction {
  AiSummaryAction({
    required List<String> nodeIds,
    this.title = '概要',
    this.colorHex,
  }) : nodeIds = List<String>.unmodifiable(nodeIds);

  final List<String> nodeIds;
  final String title;
  final String? colorHex;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'nodeIds': nodeIds,
      if (title.trim().isNotEmpty) 'title': title.trim(),
      if (colorHex != null && colorHex!.trim().isNotEmpty)
        'colorHex': colorHex!.trim(),
    };
  }

  factory AiSummaryAction.fromJson(Map<String, dynamic> json) {
    final rawIds = json['nodeIds'] ?? json['childIds'];
    final ids = rawIds is List
        ? rawIds
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toSet()
            .toList()
        : const <String>[];
    final rawTitle = (json['title'] as String?)?.trim() ?? '';
    return AiSummaryAction(
      nodeIds: ids,
      title: rawTitle.isEmpty ? '概要' : rawTitle,
      colorHex: sanitizeAiColorHex(json['colorHex']),
    );
  }
}

/// 附着在 AI 助手回复上的结构化导图改动提案，支持前端预览与一键应用。
class AiActionProposal {
  const AiActionProposal({
    required this.id,
    required this.summary,
    this.addChildren = const <AiDraftNode>[],
    this.updateTitle,
    this.appendNote,
    this.upsertProps = const <String, String>{},
    this.moveNodes = const <AiMoveNodeAction>[],
    this.addRelationships = const <AiRelationshipAction>[],
    this.addBoundary = const <AiBoundaryAction>[],
    this.addSummary = const <AiSummaryAction>[],
    this.applied = false,
  });

  /// 单次 AI 提案各类操作的条数安全上限，防止异常超长 JSON 造成批量图污染或卡顿。
  static const int maxChildrenPerProposal = 40;
  static const int maxPropsPerProposal = 20;
  static const int maxMovesPerProposal = 30;
  static const int maxRelationshipsPerProposal = 20;
  static const int maxBoundariesPerProposal = 10;
  static const int maxSummariesPerProposal = 10;

  final String id;
  final String summary;
  final List<AiDraftNode> addChildren;
  final String? updateTitle;
  final String? appendNote;
  final Map<String, String> upsertProps;
  final List<AiMoveNodeAction> moveNodes;
  final List<AiRelationshipAction> addRelationships;
  final List<AiBoundaryAction> addBoundary;
  final List<AiSummaryAction> addSummary;
  final bool applied;

  bool get hasStructuralOrAnnotationActions =>
      moveNodes.isNotEmpty ||
      addRelationships.isNotEmpty ||
      addBoundary.isNotEmpty ||
      addSummary.isNotEmpty;

  bool get hasActions =>
      addChildren.isNotEmpty ||
      (updateTitle?.trim().isNotEmpty ?? false) ||
      (appendNote?.trim().isNotEmpty ?? false) ||
      upsertProps.isNotEmpty ||
      hasStructuralOrAnnotationActions;

  AiActionProposal copyWith({
    String? id,
    String? summary,
    List<AiDraftNode>? addChildren,
    String? updateTitle,
    String? appendNote,
    Map<String, String>? upsertProps,
    List<AiMoveNodeAction>? moveNodes,
    List<AiRelationshipAction>? addRelationships,
    List<AiBoundaryAction>? addBoundary,
    List<AiSummaryAction>? addSummary,
    bool? applied,
  }) {
    return AiActionProposal(
      id: id ?? this.id,
      summary: summary ?? this.summary,
      addChildren: addChildren ?? this.addChildren,
      updateTitle: updateTitle ?? this.updateTitle,
      appendNote: appendNote ?? this.appendNote,
      upsertProps: upsertProps ?? this.upsertProps,
      moveNodes: moveNodes ?? this.moveNodes,
      addRelationships: addRelationships ?? this.addRelationships,
      addBoundary: addBoundary ?? this.addBoundary,
      addSummary: addSummary ?? this.addSummary,
      applied: applied ?? this.applied,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'summary': summary,
      if (addChildren.isNotEmpty)
        'addChildren': addChildren.map((c) => c.toJson()).toList(),
      if (updateTitle != null && updateTitle!.trim().isNotEmpty)
        'updateTitle': updateTitle!.trim(),
      if (appendNote != null && appendNote!.trim().isNotEmpty)
        'appendNote': appendNote!.trim(),
      if (upsertProps.isNotEmpty) 'upsertProps': upsertProps,
      if (moveNodes.isNotEmpty)
        'moveNodes': moveNodes.map((m) => m.toJson()).toList(),
      if (addRelationships.isNotEmpty)
        'addRelationships': addRelationships.map((r) => r.toJson()).toList(),
      if (addBoundary.isNotEmpty)
        'addBoundary': addBoundary.map((b) => b.toJson()).toList(),
      if (addSummary.isNotEmpty)
        'addSummary': addSummary.map((s) => s.toJson()).toList(),
      if (applied) 'applied': applied,
    };
  }

  factory AiActionProposal.fromJson(Map<String, dynamic> json) {
    final rawChildren = json['addChildren'];
    final children = <AiDraftNode>[];
    if (rawChildren is List) {
      for (final item in rawChildren) {
        if (children.length >= maxChildrenPerProposal) break;
        if (item is Map<String, dynamic>) {
          final draft = AiDraftNode.fromJson(item);
          if (draft.title.isNotEmpty) children.add(draft);
        } else if (item is String && item.trim().isNotEmpty) {
          children.add(AiDraftNode(title: item.trim()));
        }
      }
    }

    final rawProps = json['upsertProps'];
    final props = <String, String>{};
    if (rawProps is Map) {
      for (final entry in rawProps.entries) {
        if (props.length >= maxPropsPerProposal) break;
        final key = entry.key.toString().trim();
        final value = entry.value?.toString().trim() ?? '';
        if (key.isNotEmpty && value.isNotEmpty) {
          props[key] = value;
        }
      }
    }

    final rawMoves = json['moveNodes'];
    final moves = <AiMoveNodeAction>[];
    if (rawMoves is List) {
      for (final item in rawMoves) {
        if (moves.length >= maxMovesPerProposal) break;
        if (item is Map<String, dynamic>) {
          final action = AiMoveNodeAction.fromJson(item);
          if (action.nodeId.isNotEmpty && action.targetParentId.isNotEmpty) {
            moves.add(action);
          }
        }
      }
    }

    final rawRels = json['addRelationships'];
    final rels = <AiRelationshipAction>[];
    if (rawRels is List) {
      for (final item in rawRels) {
        if (rels.length >= maxRelationshipsPerProposal) break;
        if (item is Map<String, dynamic>) {
          final action = AiRelationshipAction.fromJson(item);
          if (action.sourceNodeId.isNotEmpty &&
              action.targetNodeId.isNotEmpty) {
            rels.add(action);
          }
        }
      }
    }

    final rawBoundaries = json['addBoundary'] ?? json['addBoundaries'];
    final boundaries = <AiBoundaryAction>[];
    if (rawBoundaries is Map<String, dynamic>) {
      final action = AiBoundaryAction.fromJson(rawBoundaries);
      if (action.nodeIds.isNotEmpty) boundaries.add(action);
    } else if (rawBoundaries is List) {
      for (final item in rawBoundaries) {
        if (boundaries.length >= maxBoundariesPerProposal) break;
        if (item is Map<String, dynamic>) {
          final action = AiBoundaryAction.fromJson(item);
          if (action.nodeIds.isNotEmpty) boundaries.add(action);
        }
      }
    }

    final rawSummaries = json['addSummary'] ?? json['addSummaries'];
    final summaries = <AiSummaryAction>[];
    if (rawSummaries is Map<String, dynamic>) {
      final action = AiSummaryAction.fromJson(rawSummaries);
      if (action.nodeIds.isNotEmpty) summaries.add(action);
    } else if (rawSummaries is List) {
      for (final item in rawSummaries) {
        if (summaries.length >= maxSummariesPerProposal) break;
        if (item is Map<String, dynamic>) {
          final action = AiSummaryAction.fromJson(item);
          if (action.nodeIds.isNotEmpty) summaries.add(action);
        }
      }
    }

    String? optStr(String key) {
      final value = json[key];
      if (value == null) return null;
      final str = value.toString().trim();
      return str.isEmpty ? null : str;
    }

    final rawId = (json['id'] as String?)?.trim();
    return AiActionProposal(
      id: (rawId != null && rawId.isNotEmpty)
          ? rawId
          : 'prop_${DateTime.now().microsecondsSinceEpoch}',
      summary: (json['summary'] as String?)?.trim() ?? '',
      addChildren: List<AiDraftNode>.unmodifiable(children),
      updateTitle: optStr('updateTitle'),
      appendNote: optStr('appendNote'),
      upsertProps: Map<String, String>.unmodifiable(props),
      moveNodes: List<AiMoveNodeAction>.unmodifiable(moves),
      addRelationships: List<AiRelationshipAction>.unmodifiable(rels),
      addBoundary: List<AiBoundaryAction>.unmodifiable(boundaries),
      addSummary: List<AiSummaryAction>.unmodifiable(summaries),
      applied: json['applied'] is bool ? json['applied'] as bool : false,
    );
  }
}

/// 单条节点 AI 对话消息（独立存放在 `chats/<projectId>__<nodeId>.json`）。
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.role,
    required this.content,
    required this.createdAt,
    this.reasoning,
    this.modelName,
    this.attachedContextLabels = const <String>[],
    this.actionProposal,
  });

  final String id;

  /// 例如 `user` / `assistant` / `system`。
  final String role;
  final String content;
  final DateTime createdAt;

  /// 推理模型产生的可折叠思考过程文本。
  final String? reasoning;

  /// 生成该条回复的真实模型名称。
  final String? modelName;

  /// 随本条消息注入的上下文来源标签（如 `['📄 需求.pdf (6页)', '🖼️ 架构图.png']`）。
  final List<String> attachedContextLabels;

  /// 助手附带的可选结构化导图变更提案。
  final AiActionProposal? actionProposal;

  ChatMessage copyWith({
    String? id,
    String? role,
    String? content,
    DateTime? createdAt,
    String? reasoning,
    String? modelName,
    List<String>? attachedContextLabels,
    AiActionProposal? actionProposal,
  }) {
    return ChatMessage(
      id: id ?? this.id,
      role: role ?? this.role,
      content: content ?? this.content,
      createdAt: createdAt ?? this.createdAt,
      reasoning: reasoning ?? this.reasoning,
      modelName: modelName ?? this.modelName,
      attachedContextLabels:
          attachedContextLabels ?? this.attachedContextLabels,
      actionProposal: actionProposal ?? this.actionProposal,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'role': role,
      'content': content,
      'createdAt': createdAt.toUtc().toIso8601String(),
      if (reasoning != null && reasoning!.trim().isNotEmpty)
        'reasoning': reasoning,
      if (modelName != null && modelName!.trim().isNotEmpty)
        'modelName': modelName,
      if (attachedContextLabels.isNotEmpty)
        'attachedContextLabels': attachedContextLabels,
      if (actionProposal != null) 'actionProposal': actionProposal!.toJson(),
    };
  }

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final rawLabels = json['attachedContextLabels'];
    final labels = rawLabels is List
        ? rawLabels
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList()
        : const <String>[];
    final rawProposal = json['actionProposal'];
    final proposal = rawProposal is Map<String, dynamic>
        ? AiActionProposal.fromJson(rawProposal)
        : null;

    return ChatMessage(
      id: json['id'] as String? ?? '',
      role: json['role'] as String? ?? 'user',
      content: json['content'] as String? ?? '',
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '')?.toUtc() ??
              DateTime.now().toUtc(),
      reasoning: json['reasoning'] as String?,
      modelName: json['modelName'] as String?,
      attachedContextLabels: List<String>.unmodifiable(labels),
      actionProposal: proposal,
    );
  }
}

/// 某个节点的独立对话记录文件，避免把长对话塞进导图主文件。
class NodeChatHistory {
  NodeChatHistory({
    required this.nodeId,
    List<ChatMessage> messages = const <ChatMessage>[],
    DateTime? updatedAt,
  })  : messages = List<ChatMessage>.unmodifiable(messages),
        updatedAt = (updatedAt ?? DateTime.now()).toUtc();

  final String nodeId;
  final List<ChatMessage> messages;
  final DateTime updatedAt;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'nodeId': nodeId,
      'updatedAt': updatedAt.toUtc().toIso8601String(),
      'messages': messages.map((e) => e.toJson()).toList(),
    };
  }

  factory NodeChatHistory.fromJson(Map<String, dynamic> json) {
    final rawMessages =
        json['messages'] as List<dynamic>? ?? const <dynamic>[];
    return NodeChatHistory(
      nodeId: json['nodeId'] as String? ?? '',
      messages: rawMessages
          .whereType<Map<String, dynamic>>()
          .map(ChatMessage.fromJson)
          .toList(),
      updatedAt:
          DateTime.tryParse(json['updatedAt'] as String? ?? '')?.toUtc(),
    );
  }
}
