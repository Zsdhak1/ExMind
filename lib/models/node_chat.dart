import 'ai_config.dart';

/// 附着在 AI 助手回复上的结构化导图改动提案，支持前端预览与一键应用。
class AiActionProposal {
  const AiActionProposal({
    required this.id,
    required this.summary,
    this.addChildren = const <AiDraftNode>[],
    this.updateTitle,
    this.appendNote,
    this.upsertProps = const <String, String>{},
    this.applied = false,
  });

  final String id;
  final String summary;
  final List<AiDraftNode> addChildren;
  final String? updateTitle;
  final String? appendNote;
  final Map<String, String> upsertProps;
  final bool applied;

  bool get hasActions =>
      addChildren.isNotEmpty ||
      (updateTitle?.trim().isNotEmpty ?? false) ||
      (appendNote?.trim().isNotEmpty ?? false) ||
      upsertProps.isNotEmpty;

  AiActionProposal copyWith({
    String? id,
    String? summary,
    List<AiDraftNode>? addChildren,
    String? updateTitle,
    String? appendNote,
    Map<String, String>? upsertProps,
    bool? applied,
  }) {
    return AiActionProposal(
      id: id ?? this.id,
      summary: summary ?? this.summary,
      addChildren: addChildren ?? this.addChildren,
      updateTitle: updateTitle ?? this.updateTitle,
      appendNote: appendNote ?? this.appendNote,
      upsertProps: upsertProps ?? this.upsertProps,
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
      if (applied) 'applied': applied,
    };
  }

  factory AiActionProposal.fromJson(Map<String, dynamic> json) {
    final rawChildren = json['addChildren'];
    final children = <AiDraftNode>[];
    if (rawChildren is List) {
      for (final item in rawChildren) {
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
        final key = entry.key.toString().trim();
        final value = entry.value?.toString().trim() ?? '';
        if (key.isNotEmpty && value.isNotEmpty) {
          props[key] = value;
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
