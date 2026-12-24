/// 单条节点 AI 对话消息（预留给阶段二，独立存放在 `chats/<nodeId>.json`）。
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.role,
    required this.content,
    required this.createdAt,
  });

  final String id;

  /// 例如 `user` / `assistant` / `system`。
  final String role;
  final String content;
  final DateTime createdAt;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'role': role,
      'content': content,
      'createdAt': createdAt.toUtc().toIso8601String(),
    };
  }

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    return ChatMessage(
      id: json['id'] as String? ?? '',
      role: json['role'] as String? ?? 'user',
      content: json['content'] as String? ?? '',
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '')?.toUtc() ??
              DateTime.now().toUtc(),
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
