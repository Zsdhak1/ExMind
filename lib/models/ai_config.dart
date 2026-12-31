/// AI 思考/推理强度档位（兼容支持 `reasoning_effort` 参数的 OpenAI 兼容接口）。
enum AiReasoningEffort {
  off,
  low,
  medium,
  high,
}

extension AiReasoningEffortX on AiReasoningEffort {
  String get label => switch (this) {
        AiReasoningEffort.off => '关闭',
        AiReasoningEffort.low => '低',
        AiReasoningEffort.medium => '中',
        AiReasoningEffort.high => '高',
      };

  /// 传入请求体 `reasoning_effort` 字段的值；关闭时返回 null（不附加该字段）。
  String? get apiValue => switch (this) {
        AiReasoningEffort.off => null,
        AiReasoningEffort.low => 'low',
        AiReasoningEffort.medium => 'medium',
        AiReasoningEffort.high => 'high',
      };

  static AiReasoningEffort fromRaw(Object? raw) {
    final lower = (raw ?? '').toString().trim().toLowerCase();
    return switch (lower) {
      'low' => AiReasoningEffort.low,
      'medium' => AiReasoningEffort.medium,
      'high' => AiReasoningEffort.high,
      _ => AiReasoningEffort.off,
    };
  }
}

/// AI 自动生成/拆解节点写入画布时的确认策略。
enum AiEditConfirmationMode {
  reviewBeforeApply,
  directApplyWithUndo,
}

extension AiEditConfirmationModeX on AiEditConfirmationMode {
  String get label => switch (this) {
        AiEditConfirmationMode.reviewBeforeApply => '先审阅再应用',
        AiEditConfirmationMode.directApplyWithUndo => '直接写入',
      };

  bool get requiresReview =>
      this == AiEditConfirmationMode.reviewBeforeApply;

  static AiEditConfirmationMode fromRaw(Object? raw) {
    final lower = (raw ?? '').toString().trim().toLowerCase();
    return switch (lower) {
      'directapplywithundo' => AiEditConfirmationMode.directApplyWithUndo,
      'reviewbeforeapply' => AiEditConfirmationMode.reviewBeforeApply,
      _ => AiEditConfirmationMode.reviewBeforeApply,
    };
  }
}

/// 根据模型 ID 启发式推断常见视觉/推理能力（用户仍可手动覆盖）。
({bool supportsVision, bool supportsReasoning}) inferAiModelCapabilities(
  String modelId,
) {
  final lower = modelId.trim().toLowerCase();
  final vision = lower.contains('-vl') ||
      lower.contains('_vl') ||
      lower.contains('vision') ||
      lower.contains('gpt-4o') ||
      lower.contains('gpt-4.1') ||
      lower.contains('o4-mini') ||
      lower.contains('o3') ||
      lower.contains('pixtral') ||
      lower.contains('qvq') ||
      lower.contains('llava');
  final reasoning = lower.contains('reasoner') ||
      lower.contains('-r1') ||
      lower.contains('/r1') ||
      lower.contains('deepseek-r1') ||
      lower.contains('qwq') ||
      lower.contains('qvq') ||
      lower.contains('thinking') ||
      RegExp(r'(^|[/\-_])o[134]($|[\-_])').hasMatch(lower);
  return (supportsVision: vision, supportsReasoning: reasoning);
}

/// 单个模型条目定义（UI 直接展示真实模型名，不做模糊重命名）。
class AiModelEntry {
  const AiModelEntry({
    required this.id,
    this.displayName = '',
    this.supportsVision = false,
    this.supportsStreaming = true,
    this.supportsReasoning = false,
  });

  final String id;
  final String displayName;
  final bool supportsVision;
  final bool supportsStreaming;
  final bool supportsReasoning;

  /// 若未单独设置展示名，则直接显示精确模型 ID。
  String get effectiveLabel =>
      displayName.trim().isNotEmpty ? displayName.trim() : id.trim();

  AiModelEntry copyWith({
    String? id,
    String? displayName,
    bool? supportsVision,
    bool? supportsStreaming,
    bool? supportsReasoning,
  }) {
    return AiModelEntry(
      id: id ?? this.id,
      displayName: displayName ?? this.displayName,
      supportsVision: supportsVision ?? this.supportsVision,
      supportsStreaming: supportsStreaming ?? this.supportsStreaming,
      supportsReasoning: supportsReasoning ?? this.supportsReasoning,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      if (displayName.trim().isNotEmpty) 'displayName': displayName.trim(),
      'supportsVision': supportsVision,
      'supportsStreaming': supportsStreaming,
      'supportsReasoning': supportsReasoning,
    };
  }

  factory AiModelEntry.fromJson(Map<String, dynamic> json) {
    final id = (json['id'] ?? '').toString().trim();
    final inferred = inferAiModelCapabilities(id);
    return AiModelEntry(
      id: id,
      displayName: (json['displayName'] ?? '').toString().trim(),
      supportsVision: json['supportsVision'] is bool
          ? json['supportsVision'] as bool
          : inferred.supportsVision,
      supportsStreaming: json['supportsStreaming'] is bool
          ? json['supportsStreaming'] as bool
          : true,
      supportsReasoning: json['supportsReasoning'] is bool
          ? json['supportsReasoning'] as bool
          : inferred.supportsReasoning,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AiModelEntry &&
          id == other.id &&
          displayName == other.displayName &&
          supportsVision == other.supportsVision &&
          supportsStreaming == other.supportsStreaming &&
          supportsReasoning == other.supportsReasoning;

  @override
  int get hashCode => Object.hash(
        id,
        displayName,
        supportsVision,
        supportsStreaming,
        supportsReasoning,
      );
}

/// 单个 AI 服务商配置档案（可包含多个模型条目，全部兼容 OpenAI Chat Completions 协议）。
class AiProviderProfile {
  const AiProviderProfile({
    required this.id,
    required this.name,
    required this.baseUrl,
    this.apiKey = '',
    this.models = const <AiModelEntry>[],
  });

  final String id;
  final String name;
  final String baseUrl;
  final String apiKey;
  final List<AiModelEntry> models;

  /// 本地回环地址（如 Ollama / LM Studio）允许不填 API Key。
  bool get isLocalEndpoint {
    final lower = baseUrl.trim().toLowerCase();
    return lower.startsWith('http://localhost') ||
        lower.startsWith('http://127.0.0.1') ||
        lower.startsWith('http://0.0.0.0');
  }

  /// 该服务商是否已具备发起请求的基本条件。
  bool get isConfigured =>
      baseUrl.trim().isNotEmpty &&
      models.isNotEmpty &&
      (isLocalEndpoint || apiKey.trim().isNotEmpty);

  AiProviderProfile copyWith({
    String? id,
    String? name,
    String? baseUrl,
    String? apiKey,
    List<AiModelEntry>? models,
  }) {
    return AiProviderProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      baseUrl: baseUrl ?? this.baseUrl,
      apiKey: apiKey ?? this.apiKey,
      models: models ?? this.models,
    );
  }

  Map<String, dynamic> toJson({bool includeSecrets = false}) {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'baseUrl': baseUrl,
      if (includeSecrets) 'apiKey': apiKey,
      'models': models.map((m) => m.toJson()).toList(),
    };
  }

  factory AiProviderProfile.fromJson(Map<String, dynamic> json) {
    final rawModels = json['models'];
    final parsedModels = <AiModelEntry>[];
    if (rawModels is List) {
      for (final item in rawModels) {
        if (item is Map<String, dynamic>) {
          final entry = AiModelEntry.fromJson(item);
          if (entry.id.isNotEmpty) parsedModels.add(entry);
        } else if (item is String && item.trim().isNotEmpty) {
          final id = item.trim();
          final caps = inferAiModelCapabilities(id);
          parsedModels.add(
            AiModelEntry(
              id: id,
              supportsVision: caps.supportsVision,
              supportsReasoning: caps.supportsReasoning,
            ),
          );
        }
      }
    }
    return AiProviderProfile(
      id: (json['id'] ?? '').toString().trim(),
      name: (json['name'] ?? '').toString().trim(),
      baseUrl: (json['baseUrl'] ?? '').toString().trim(),
      apiKey: (json['apiKey'] ?? '').toString().trim(),
      models: List<AiModelEntry>.unmodifiable(parsedModels),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! AiProviderProfile) return false;
    if (id != other.id ||
        name != other.name ||
        baseUrl != other.baseUrl ||
        apiKey != other.apiKey ||
        models.length != other.models.length) {
      return false;
    }
    for (var i = 0; i < models.length; i++) {
      if (models[i] != other.models[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
        id,
        name,
        baseUrl,
        apiKey,
        Object.hashAll(models),
      );
}

/// 跨服务商扁平化模型引用，供聊天面板/设置页统一下拉切换模型。
class AiModelRef {
  const AiModelRef({
    required this.providerId,
    required this.providerName,
    required this.model,
  });

  final String providerId;
  final String providerName;
  final AiModelEntry model;

  String get key => '$providerId::${model.id}';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AiModelRef &&
          providerId == other.providerId &&
          providerName == other.providerName &&
          model == other.model;

  @override
  int get hashCode => Object.hash(providerId, providerName, model);
}

/// 内置 AI 服务提供商快捷预设（全部兼容 OpenAI Chat Completions 协议）。
class AiProviderPreset {
  const AiProviderPreset({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.defaultModel,
    this.requiresApiKey = true,
    this.hint = '',
    this.defaultModels = const <AiModelEntry>[],
  });

  final String id;
  final String name;
  final String baseUrl;
  final String defaultModel;
  final bool requiresApiKey;
  final String hint;
  final List<AiModelEntry> defaultModels;

  /// 与历史命名保持兼容的别名。
  bool get needsApiKey => requiresApiKey;

  static const List<AiProviderPreset> presets = <AiProviderPreset>[
    AiProviderPreset(
      id: 'deepseek',
      name: 'DeepSeek',
      baseUrl: 'https://api.deepseek.com/v1',
      defaultModel: 'deepseek-chat',
      hint: '高性价比且中文结构拆解表现优秀，填入 DeepSeek API Key 即可开始使用。',
      defaultModels: <AiModelEntry>[
        AiModelEntry(id: 'deepseek-chat', supportsStreaming: true),
        AiModelEntry(
          id: 'deepseek-reasoner',
          supportsStreaming: true,
          supportsReasoning: true,
        ),
      ],
    ),
    AiProviderPreset(
      id: 'openai',
      name: 'OpenAI',
      baseUrl: 'https://api.openai.com/v1',
      defaultModel: 'gpt-4o-mini',
      hint: '官方 OpenAI 兼容接口，默认推荐轻量快速的 gpt-4o-mini。',
      defaultModels: <AiModelEntry>[
        AiModelEntry(
          id: 'gpt-4o-mini',
          supportsVision: true,
          supportsStreaming: true,
        ),
        AiModelEntry(
          id: 'gpt-4o',
          supportsVision: true,
          supportsStreaming: true,
        ),
        AiModelEntry(
          id: 'o4-mini',
          supportsVision: true,
          supportsStreaming: true,
          supportsReasoning: true,
        ),
      ],
    ),
    AiProviderPreset(
      id: 'siliconflow',
      name: '硅基流动',
      baseUrl: 'https://api.siliconflow.cn/v1',
      defaultModel: 'deepseek-ai/DeepSeek-V3',
      hint: '国内直连低延迟，支持一键切换 DeepSeek / Qwen 等开源旗舰模型。',
      defaultModels: <AiModelEntry>[
        AiModelEntry(
          id: 'deepseek-ai/DeepSeek-V3',
          supportsStreaming: true,
        ),
        AiModelEntry(
          id: 'deepseek-ai/DeepSeek-R1',
          supportsStreaming: true,
          supportsReasoning: true,
        ),
        AiModelEntry(
          id: 'Qwen/Qwen2.5-VL-72B-Instruct',
          supportsVision: true,
          supportsStreaming: true,
        ),
      ],
    ),
    AiProviderPreset(
      id: 'dashscope',
      name: '通义千问',
      baseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
      defaultModel: 'qwen-plus',
      hint: '阿里云百炼 DashScope OpenAI 兼容模式，默认推荐均衡的 qwen-plus。',
      defaultModels: <AiModelEntry>[
        AiModelEntry(id: 'qwen-plus', supportsStreaming: true),
        AiModelEntry(
          id: 'qwen-vl-max',
          supportsVision: true,
          supportsStreaming: true,
        ),
        AiModelEntry(
          id: 'qwq-32b',
          supportsStreaming: true,
          supportsReasoning: true,
        ),
      ],
    ),
    AiProviderPreset(
      id: 'ollama',
      name: '本地 Ollama',
      baseUrl: 'http://127.0.0.1:11434/v1',
      defaultModel: 'qwen2.5:7b',
      requiresApiKey: false,
      hint: '本机离线推理，无需填写 API Key；使用前请确认本地 Ollama 服务已启动。',
      defaultModels: <AiModelEntry>[
        AiModelEntry(id: 'qwen2.5:7b', supportsStreaming: true),
        AiModelEntry(
          id: 'deepseek-r1:8b',
          supportsStreaming: true,
          supportsReasoning: true,
        ),
      ],
    ),
  ];

  /// 根据 Base URL 匹配内置预设（忽略大小写与尾部斜杠）。
  static AiProviderPreset? matchByBaseUrl(String baseUrl) {
    final normalized =
        baseUrl.trim().toLowerCase().replaceAll(RegExp(r'/+$'), '');
    if (normalized.isEmpty) return null;
    for (final preset in presets) {
      final presetUrl =
          preset.baseUrl.trim().toLowerCase().replaceAll(RegExp(r'/+$'), '');
      if (presetUrl == normalized) return preset;
    }
    return null;
  }

  /// 将预设快速转换为可编辑的服务商档案。
  AiProviderProfile toProfile({String apiKey = ''}) {
    final models = defaultModels.isNotEmpty
        ? defaultModels
        : <AiModelEntry>[AiModelEntry(id: defaultModel)];
    return AiProviderProfile(
      id: id,
      name: name,
      baseUrl: baseUrl,
      apiKey: apiKey,
      models: models,
    );
  }
}

/// 用户的 AI 接口连接配置（本地持久化在 SharedPreferences，不写入导图 JSON 避免泄露密钥）。
/// 支持多服务商 / 多模型切换与推理强度设置，同时保持对旧版单配置调用方的 100% 兼容。
class AiConfig {
  const AiConfig({
    this._baseUrl = 'https://api.deepseek.com/v1',
    this._apiKey = '',
    this._model = 'deepseek-chat',
    this.temperature = 0.4,
    this._providers,
    this.activeProviderId,
    this.activeModelId,
    this.reasoningEffort = AiReasoningEffort.off,
    this.contextCharBudget = 16000,
    this.customSystemPrompt = '',
    this.enableStreaming = true,
    this.editConfirmationMode = AiEditConfirmationMode.reviewBeforeApply,
  });

  final String _baseUrl;
  final String _apiKey;
  final String _model;
  final List<AiProviderProfile>? _providers;

  final double temperature;
  final String? activeProviderId;
  final String? activeModelId;
  final AiReasoningEffort reasoningEffort;
  final int contextCharBudget;
  final String customSystemPrompt;
  final bool enableStreaming;
  final AiEditConfirmationMode editConfirmationMode;

  bool get _hasCustomProviders => _providers != null && _providers.isNotEmpty;

  /// 归一化后的服务商列表：旧版单配置构造时会自动合成包含 1 个服务商的列表。
  List<AiProviderProfile> get resolvedProviders {
    if (_hasCustomProviders) {
      return List<AiProviderProfile>.unmodifiable(_providers!);
    }
    return List<AiProviderProfile>.unmodifiable(
      <AiProviderProfile>[_synthesizeLegacyProvider()],
    );
  }

  /// 当前激活的服务商档案。
  AiProviderProfile get activeProvider {
    final list = resolvedProviders;
    final targetId = activeProviderId?.trim();
    if (targetId != null && targetId.isNotEmpty) {
      for (final profile in list) {
        if (profile.id == targetId) return profile;
      }
    }
    return list.first;
  }

  /// 当前激活的模型条目。
  AiModelEntry get activeModel {
    final provider = activeProvider;
    final targetModel = activeModelId?.trim();
    if (targetModel != null && targetModel.isNotEmpty) {
      for (final entry in provider.models) {
        if (entry.id == targetModel) return entry;
      }
    }
    if (provider.models.isNotEmpty) {
      return provider.models.first;
    }
    final fallbackId = _model.trim().isEmpty ? 'deepseek-chat' : _model.trim();
    final caps = inferAiModelCapabilities(fallbackId);
    return AiModelEntry(
      id: fallbackId,
      supportsVision: caps.supportsVision,
      supportsReasoning: caps.supportsReasoning,
    );
  }

  /// 跨所有服务商的扁平化模型列表。
  List<AiModelRef> get allModels {
    final refs = <AiModelRef>[];
    for (final provider in resolvedProviders) {
      for (final entry in provider.models) {
        refs.add(
          AiModelRef(
            providerId: provider.id,
            providerName: provider.name,
            model: entry,
          ),
        );
      }
    }
    return List<AiModelRef>.unmodifiable(refs);
  }

  /// 同步反映当前激活服务商的 Base URL。
  String get baseUrl => _hasCustomProviders ? activeProvider.baseUrl : _baseUrl;

  /// 同步反映当前激活服务商的 API Key。
  String get apiKey => _hasCustomProviders ? activeProvider.apiKey : _apiKey;

  /// 同步反映当前激活模型的精确 ID。
  String get model => _hasCustomProviders ? activeModel.id : _model;

  String get effectiveBaseUrl => baseUrl.trim();
  String get effectiveApiKey => apiKey.trim();
  String get effectiveModelId => model.trim();

  /// 当前激活模型的真实展示名称（不做抽象重命名）。
  String get activeModelDisplayName => activeModel.effectiveLabel;

  /// 当前激活模型是否支持图像视觉输入。
  bool get activeSupportsVision => activeModel.supportsVision;

  /// 本地回环地址（如 Ollama / LM Studio）允许不填 API Key。
  bool get isLocalEndpoint {
    final lower = effectiveBaseUrl.toLowerCase();
    return lower.startsWith('http://localhost') ||
        lower.startsWith('http://127.0.0.1') ||
        lower.startsWith('http://0.0.0.0');
  }

  /// 是否已满足发起请求的基本条件。
  bool get isConfigured =>
      effectiveBaseUrl.isNotEmpty &&
      effectiveModelId.isNotEmpty &&
      (isLocalEndpoint || effectiveApiKey.isNotEmpty);

  AiProviderProfile _synthesizeLegacyProvider() {
    final matched = AiProviderPreset.matchByBaseUrl(_baseUrl);
    final trimmedModel =
        _model.trim().isEmpty ? (matched?.defaultModel ?? 'deepseek-chat') : _model.trim();
    final caps = inferAiModelCapabilities(trimmedModel);
    return AiProviderProfile(
      id: matched?.id ?? 'default',
      name: matched?.name ?? '默认服务商',
      baseUrl: _baseUrl.trim(),
      apiKey: _apiKey.trim(),
      models: <AiModelEntry>[
        AiModelEntry(
          id: trimmedModel,
          supportsVision: caps.supportsVision,
          supportsStreaming: true,
          supportsReasoning: caps.supportsReasoning,
        ),
      ],
    );
  }

  /// 切换当前激活的服务商与模型。
  AiConfig selectModel(String providerId, String modelId) {
    final list = resolvedProviders;
    AiProviderProfile? targetProvider;
    for (final profile in list) {
      if (profile.id == providerId) {
        targetProvider = profile;
        break;
      }
    }
    if (targetProvider == null) return this;

    AiModelEntry? targetModel;
    for (final entry in targetProvider.models) {
      if (entry.id == modelId) {
        targetModel = entry;
        break;
      }
    }
    final resolvedModel = targetModel ??
        (targetProvider.models.isNotEmpty
            ? targetProvider.models.first
            : AiModelEntry(id: modelId.trim()));

    return AiConfig(
      baseUrl: targetProvider.baseUrl,
      apiKey: targetProvider.apiKey,
      model: resolvedModel.id,
      temperature: temperature,
      providers: list,
      activeProviderId: targetProvider.id,
      activeModelId: resolvedModel.id,
      reasoningEffort: reasoningEffort,
      contextCharBudget: contextCharBudget,
      customSystemPrompt: customSystemPrompt,
      enableStreaming: enableStreaming,
      editConfirmationMode: editConfirmationMode,
    );
  }

  /// 新增或更新一个服务商档案，可选立即设为激活项。
  AiConfig upsertProvider(
    AiProviderProfile profile, {
    bool activate = false,
  }) {
    final nextList = List<AiProviderProfile>.from(resolvedProviders);
    final idx = nextList.indexWhere((p) => p.id == profile.id);
    if (idx >= 0) {
      nextList[idx] = profile;
    } else {
      nextList.add(profile);
    }

    final shouldActivate =
        activate || activeProvider.id == profile.id || nextList.length == 1;
    final nextProvider = shouldActivate ? profile : activeProvider;
    final candidateModelId = shouldActivate
        ? (profile.models.any((m) => m.id == activeModelId)
            ? activeModelId
            : (profile.models.isNotEmpty ? profile.models.first.id : ''))
        : activeModel.id;
    final resolvedModelId = (candidateModelId ?? '').trim();

    return AiConfig(
      baseUrl: nextProvider.baseUrl,
      apiKey: nextProvider.apiKey,
      model: resolvedModelId.isNotEmpty ? resolvedModelId : model,
      temperature: temperature,
      providers: List<AiProviderProfile>.unmodifiable(nextList),
      activeProviderId: nextProvider.id,
      activeModelId: resolvedModelId.isNotEmpty ? resolvedModelId : null,
      reasoningEffort: reasoningEffort,
      contextCharBudget: contextCharBudget,
      customSystemPrompt: customSystemPrompt,
      enableStreaming: enableStreaming,
      editConfirmationMode: editConfirmationMode,
    );
  }

  /// 删除指定服务商档案；若删除的是当前激活项则自动切换到剩余首个服务商。
  AiConfig removeProvider(String providerId) {
    final remaining =
        resolvedProviders.where((p) => p.id != providerId).toList();
    if (remaining.isEmpty) {
      return AiConfig(
        temperature: temperature,
        reasoningEffort: reasoningEffort,
        contextCharBudget: contextCharBudget,
        customSystemPrompt: customSystemPrompt,
        enableStreaming: enableStreaming,
        editConfirmationMode: editConfirmationMode,
      );
    }
    final keepActive = remaining.any((p) => p.id == activeProvider.id);
    final nextProvider = keepActive ? activeProvider : remaining.first;
    final nextModelId = keepActive
        ? activeModel.id
        : (nextProvider.models.isNotEmpty
            ? nextProvider.models.first.id
            : '');

    return AiConfig(
      baseUrl: nextProvider.baseUrl,
      apiKey: nextProvider.apiKey,
      model: nextModelId.isNotEmpty ? nextModelId : 'deepseek-chat',
      temperature: temperature,
      providers: List<AiProviderProfile>.unmodifiable(remaining),
      activeProviderId: nextProvider.id,
      activeModelId: nextModelId.isNotEmpty ? nextModelId : null,
      reasoningEffort: reasoningEffort,
      contextCharBudget: contextCharBudget,
      customSystemPrompt: customSystemPrompt,
      enableStreaming: enableStreaming,
      editConfirmationMode: editConfirmationMode,
    );
  }

  AiConfig copyWith({
    String? baseUrl,
    String? apiKey,
    String? model,
    double? temperature,
    List<AiProviderProfile>? providers,
    String? activeProviderId,
    String? activeModelId,
    AiReasoningEffort? reasoningEffort,
    int? contextCharBudget,
    String? customSystemPrompt,
    bool? enableStreaming,
    AiEditConfirmationMode? editConfirmationMode,
  }) {
    final nextTemp = temperature ?? this.temperature;
    final nextEffort = reasoningEffort ?? this.reasoningEffort;
    final nextBudget = contextCharBudget ?? this.contextCharBudget;
    final nextPrompt = customSystemPrompt ?? this.customSystemPrompt;
    final nextStreaming = enableStreaming ?? this.enableStreaming;
    final nextEditConfirmationMode =
        editConfirmationMode ?? this.editConfirmationMode;

    // 显式传入 providers 时直接使用新列表并对齐激活指针。
    if (providers != null) {
      final hasProviders = providers.isNotEmpty;
      final effectiveProviders = hasProviders
          ? List<AiProviderProfile>.unmodifiable(providers)
          : null;
      final nextPid = activeProviderId ?? this.activeProviderId;
      final nextMid = activeModelId ?? this.activeModelId;
      return AiConfig(
        baseUrl: baseUrl ?? this.baseUrl,
        apiKey: apiKey ?? this.apiKey,
        model: model ?? this.model,
        temperature: nextTemp,
        providers: effectiveProviders,
        activeProviderId: nextPid,
        activeModelId: nextMid,
        reasoningEffort: nextEffort,
        contextCharBudget: nextBudget,
        customSystemPrompt: nextPrompt,
        enableStreaming: nextStreaming,
        editConfirmationMode: nextEditConfirmationMode,
      );
    }

    // 已有自定义多服务商列表时，旧式 copyWith(baseUrl/apiKey/model) 同步更新当前激活服务商与模型；
    // 仅切换 activeProviderId 时保留目标服务商自身的 baseUrl/apiKey/model，不拿旧服务商字段覆盖。
    if (_hasCustomProviders) {
      final targetPid = activeProviderId ?? activeProvider.id;
      final providerChanged = targetPid != activeProvider.id;
      AiProviderProfile targetProfile = activeProvider;
      if (providerChanged) {
        for (final profile in _providers!) {
          if (profile.id == targetPid) {
            targetProfile = profile;
            break;
          }
        }
      }
      final updatedBaseUrl = baseUrl ?? targetProfile.baseUrl;
      final updatedApiKey = apiKey ?? targetProfile.apiKey;
      final updatedModelId = model ??
          activeModelId ??
          (providerChanged
              ? (targetProfile.models.isNotEmpty
                  ? targetProfile.models.first.id
                  : '')
              : this.model);

      final nextList = _providers!.map((profile) {
        if (profile.id != targetPid) return profile;
        var nextModels = profile.models;
        final trimmedModel = updatedModelId.trim();
        if (trimmedModel.isNotEmpty &&
            !nextModels.any((m) => m.id == trimmedModel)) {
          final caps = inferAiModelCapabilities(trimmedModel);
          nextModels = <AiModelEntry>[
            ...nextModels,
            AiModelEntry(
              id: trimmedModel,
              supportsVision: caps.supportsVision,
              supportsStreaming: true,
              supportsReasoning: caps.supportsReasoning,
            ),
          ];
        }
        return profile.copyWith(
          baseUrl: updatedBaseUrl,
          apiKey: updatedApiKey,
          models: List<AiModelEntry>.unmodifiable(nextModels),
        );
      }).toList();

      return AiConfig(
        baseUrl: updatedBaseUrl,
        apiKey: updatedApiKey,
        model: updatedModelId,
        temperature: nextTemp,
        providers: List<AiProviderProfile>.unmodifiable(nextList),
        activeProviderId: targetPid,
        activeModelId: updatedModelId.trim().isNotEmpty
            ? updatedModelId.trim()
            : (targetProfile.models.isNotEmpty
                ? targetProfile.models.first.id
                : activeModel.id),
        reasoningEffort: nextEffort,
        contextCharBudget: nextBudget,
        customSystemPrompt: nextPrompt,
        enableStreaming: nextStreaming,
        editConfirmationMode: nextEditConfirmationMode,
      );
    }

    return AiConfig(
      baseUrl: baseUrl ?? _baseUrl,
      apiKey: apiKey ?? _apiKey,
      model: model ?? _model,
      temperature: nextTemp,
      providers: null,
      activeProviderId: activeProviderId ?? this.activeProviderId,
      activeModelId: activeModelId ?? this.activeModelId,
      reasoningEffort: nextEffort,
      contextCharBudget: nextBudget,
      customSystemPrompt: nextPrompt,
      enableStreaming: nextStreaming,
      editConfirmationMode: nextEditConfirmationMode,
    );
  }

  /// 将安全存储中读取到的各服务商 API Key 合并回配置模型。
  AiConfig withProviderApiKeys(Map<String, String> apiKeysByProviderId) {
    if (apiKeysByProviderId.isEmpty) return this;
    final list = resolvedProviders;
    final updatedList = list.map((profile) {
      final secret = apiKeysByProviderId[profile.id];
      if (secret == null) return profile;
      return profile.copyWith(apiKey: secret);
    }).toList(growable: false);
    final activeId = activeProvider.id;
    final nextActive = updatedList.firstWhere(
      (p) => p.id == activeId,
      orElse: () => updatedList.first,
    );
    return AiConfig(
      baseUrl: nextActive.baseUrl,
      apiKey: nextActive.apiKey,
      model: effectiveModelId,
      temperature: temperature,
      providers: List<AiProviderProfile>.unmodifiable(updatedList),
      activeProviderId: nextActive.id,
      activeModelId: activeModel.id,
      reasoningEffort: reasoningEffort,
      contextCharBudget: contextCharBudget,
      customSystemPrompt: customSystemPrompt,
      enableStreaming: enableStreaming,
      editConfirmationMode: editConfirmationMode,
    );
  }

  Map<String, dynamic> toJson({bool includeSecrets = false}) {
    final list = resolvedProviders;
    return <String, dynamic>{
      'baseUrl': effectiveBaseUrl,
      if (includeSecrets) 'apiKey': effectiveApiKey,
      'model': effectiveModelId,
      'temperature': temperature,
      'providers':
          list.map((p) => p.toJson(includeSecrets: includeSecrets)).toList(),
      'activeProviderId': activeProvider.id,
      'activeModelId': activeModel.id,
      'reasoningEffort': reasoningEffort.name,
      'contextCharBudget': contextCharBudget,
      'customSystemPrompt': customSystemPrompt,
      'enableStreaming': enableStreaming,
      'editConfirmationMode': editConfirmationMode.name,
    };
  }

  factory AiConfig.fromJson(Map<String, dynamic> json) {
    final rawBaseUrl =
        (json['baseUrl'] as String?)?.trim() ?? 'https://api.deepseek.com/v1';
    final rawApiKey = (json['apiKey'] as String?)?.trim() ?? '';
    final rawModel = (json['model'] as String?)?.trim() ?? 'deepseek-chat';
    final temperature = ((json['temperature'] as num?)?.toDouble() ?? 0.4)
        .clamp(0.0, 1.5);
    final effort = AiReasoningEffortX.fromRaw(json['reasoningEffort']);
    final budget = ((json['contextCharBudget'] as num?)?.toInt() ?? 16000)
        .clamp(2000, 128000);
    final customPrompt = (json['customSystemPrompt'] as String?) ?? '';
    final enableStreaming = json['enableStreaming'] is bool
        ? json['enableStreaming'] as bool
        : true;
    final editConfirmationMode =
        AiEditConfirmationModeX.fromRaw(json['editConfirmationMode']);

    final rawProviders = json['providers'];
    final parsedProviders = <AiProviderProfile>[];
    if (rawProviders is List) {
      for (final item in rawProviders) {
        if (item is Map<String, dynamic>) {
          final profile = AiProviderProfile.fromJson(item);
          if (profile.id.isNotEmpty && profile.baseUrl.isNotEmpty) {
            parsedProviders.add(profile);
          }
        }
      }
    }

    if (parsedProviders.isEmpty) {
      return AiConfig(
        baseUrl: rawBaseUrl.isEmpty ? 'https://api.deepseek.com/v1' : rawBaseUrl,
        apiKey: rawApiKey,
        model: rawModel.isEmpty ? 'deepseek-chat' : rawModel,
        temperature: temperature,
        reasoningEffort: effort,
        contextCharBudget: budget,
        customSystemPrompt: customPrompt,
        enableStreaming: enableStreaming,
        editConfirmationMode: editConfirmationMode,
      );
    }

    final rawPid = (json['activeProviderId'] as String?)?.trim();
    final activeProvider = parsedProviders.firstWhere(
      (p) => p.id == rawPid,
      orElse: () => parsedProviders.first,
    );
    final rawMid = (json['activeModelId'] as String?)?.trim();
    final activeModelId = activeProvider.models.any((m) => m.id == rawMid)
        ? rawMid
        : (activeProvider.models.isNotEmpty
            ? activeProvider.models.first.id
            : rawModel);

    return AiConfig(
      baseUrl: activeProvider.baseUrl,
      apiKey: activeProvider.apiKey,
      model: activeModelId ?? rawModel,
      temperature: temperature,
      providers: List<AiProviderProfile>.unmodifiable(parsedProviders),
      activeProviderId: activeProvider.id,
      activeModelId: activeModelId,
      reasoningEffort: effort,
      contextCharBudget: budget,
      customSystemPrompt: customPrompt,
      enableStreaming: enableStreaming,
      editConfirmationMode: editConfirmationMode,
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
    this.kind = 'topic',
    this.codeLanguage,
    this.codeContent,
    this.checklistItems = const <String>[],
    this.calloutTone,
    this.metricValue,
    this.metricTarget,
    this.metricUnit,
  });

  final String title;
  final String note;
  final bool isTask;
  final List<AiDraftNode> children;

  /// 与 `NodeKind.name` 兼容的可选富节点类型（默认 `'topic'`）。
  final String kind;
  final String? codeLanguage;
  final String? codeContent;
  final List<String> checklistItems;
  final String? calloutTone;
  final String? metricValue;
  final String? metricTarget;
  final String? metricUnit;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'title': title,
      if (note.isNotEmpty) 'note': note,
      if (isTask) 'isTask': isTask,
      if (kind != 'topic') 'kind': kind,
      if (codeLanguage != null && codeLanguage!.isNotEmpty)
        'codeLanguage': codeLanguage,
      if (codeContent != null && codeContent!.isNotEmpty)
        'codeContent': codeContent,
      if (checklistItems.isNotEmpty) 'checklistItems': checklistItems,
      if (calloutTone != null && calloutTone!.isNotEmpty)
        'calloutTone': calloutTone,
      if (metricValue != null && metricValue!.isNotEmpty)
        'metricValue': metricValue,
      if (metricTarget != null && metricTarget!.isNotEmpty)
        'metricTarget': metricTarget,
      if (metricUnit != null && metricUnit!.isNotEmpty)
        'metricUnit': metricUnit,
      if (children.isNotEmpty)
        'children': children.map((c) => c.toJson()).toList(),
    };
  }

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

    final rawChecklist = json['checklistItems'] ?? json['checklist'];
    final checklist = <String>[];
    if (rawChecklist is List) {
      for (final item in rawChecklist) {
        if (item is String && item.trim().isNotEmpty) {
          checklist.add(item.trim());
        } else if (item is Map<String, dynamic>) {
          final text = (item['text'] ?? item['title'] ?? '').toString().trim();
          if (text.isNotEmpty) checklist.add(text);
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

    final rawKind = (json['kind'] ?? 'topic').toString().trim().toLowerCase();
    const allowedKinds = <String>{
      'topic',
      'checklist',
      'code',
      'metric',
      'callout',
      'link',
    };
    final kind = allowedKinds.contains(rawKind) ? rawKind : 'topic';

    String? optStr(String key) {
      final value = json[key];
      if (value == null) return null;
      final str = value.toString().trim();
      return str.isEmpty ? null : str;
    }

    return AiDraftNode(
      title: title,
      note: note,
      isTask: isTask,
      children: parsedChildren,
      kind: kind,
      codeLanguage: optStr('codeLanguage'),
      codeContent: json['codeContent']?.toString(),
      checklistItems: List<String>.unmodifiable(checklist),
      calloutTone: optStr('calloutTone'),
      metricValue: optStr('metricValue'),
      metricTarget: optStr('metricTarget'),
      metricUnit: optStr('metricUnit'),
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
