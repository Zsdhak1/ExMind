/// 内置 AI 服务提供商快捷预设（全部兼容 OpenAI Chat Completions 协议）。
class AiProviderPreset {
  const AiProviderPreset({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.defaultModel,
    this.requiresApiKey = true,
  });

  final String id;
  final String name;
  final String baseUrl;
  final String defaultModel;
  final bool requiresApiKey;

  static const List<AiProviderPreset> presets = <AiProviderPreset>[
    AiProviderPreset(
      id: 'deepseek',
      name: 'DeepSeek',
      baseUrl: 'https://api.deepseek.com/v1',
      defaultModel: 'deepseek-chat',
    ),
    AiProviderPreset(
      id: 'openai',
      name: 'OpenAI',
      baseUrl: 'https://api.openai.com/v1',
      defaultModel: 'gpt-4o-mini',
    ),
    AiProviderPreset(
      id: 'siliconflow',
      name: '硅基流动',
      baseUrl: 'https://api.siliconflow.cn/v1',
      defaultModel: 'deepseek-ai/DeepSeek-V3',
    ),
    AiProviderPreset(
      id: 'ollama',
      name: '本地 Ollama',
      baseUrl: 'http://127.0.0.1:11434/v1',
      defaultModel: 'qwen2.5:7b',
      requiresApiKey: false,
    ),
  ];
}

/// 用户的 AI 接口连接配置（本地持久化在 SharedPreferences，不写入导图 JSON 避免泄露密钥）。
class AiConfig {
  const AiConfig({
    this.baseUrl = 'https://api.deepseek.com/v1',
    this.apiKey = '',
    this.model = 'deepseek-chat',
    this.temperature = 0.4,
  });

  final String baseUrl;
  final String apiKey;
  final String model;
  final double temperature;

  /// 本地回环地址（如 Ollama / LM Studio）允许不填 API Key。
  bool get isLocalEndpoint {
    final lower = baseUrl.trim().toLowerCase();
    return lower.startsWith('http://localhost') ||
        lower.startsWith('http://127.0.0.1') ||
        lower.startsWith('http://0.0.0.0');
  }

  /// 是否已满足发起请求的基本条件。
  bool get isConfigured =>
      baseUrl.trim().isNotEmpty &&
      model.trim().isNotEmpty &&
      (isLocalEndpoint || apiKey.trim().isNotEmpty);

  AiConfig copyWith({
    String? baseUrl,
    String? apiKey,
    String? model,
    double? temperature,
  }) {
    return AiConfig(
      baseUrl: baseUrl ?? this.baseUrl,
      apiKey: apiKey ?? this.apiKey,
      model: model ?? this.model,
      temperature: temperature ?? this.temperature,
    );
  }
}

/// AI 生成或拆解出的轻量树形草稿节点，统一转换成正式的 MindNode。
class AiDraftNode {
  const AiDraftNode({
    required this.title,
    this.note = '',
    this.isTask = false,
    this.children = const <AiDraftNode>[],
  });

  final String title;
  final String note;
  final bool isTask;
  final List<AiDraftNode> children;

  factory AiDraftNode.fromJson(
    Map<String, dynamic> json, {
    bool defaultIsTask = false,
  }) {
    final rawChildren = json['children'];
    final parsedChildren = <AiDraftNode>[];
    if (rawChildren is List) {
      for (final item in rawChildren) {
        if (item is Map<String, dynamic>) {
          final child = AiDraftNode.fromJson(
            item,
            defaultIsTask: defaultIsTask,
          );
          if (child.title.isNotEmpty) parsedChildren.add(child);
        } else if (item is String && item.trim().isNotEmpty) {
          parsedChildren.add(
            AiDraftNode(title: item.trim(), isTask: defaultIsTask),
          );
        }
      }
    }
    final title = (json['title'] ?? json['name'] ?? json['topic'] ?? '')
        .toString()
        .trim();
    final note = (json['note'] ?? json['description'] ?? '').toString().trim();
    final isTask = json['isTask'] is bool
        ? json['isTask'] as bool
        : (json['task'] is bool ? json['task'] as bool : defaultIsTask);
    return AiDraftNode(
      title: title,
      note: note,
      isTask: isTask,
      children: parsedChildren,
    );
  }
}

/// 面向用户可读的 AI 请求异常。
class AiServiceException implements Exception {
  const AiServiceException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}
