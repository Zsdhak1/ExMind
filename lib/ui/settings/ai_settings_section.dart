import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../models/ai_config.dart';
import '../../state/mind_map_controller.dart';
import '../exmind_tooltip.dart';
import 'settings_shared.dart';

/// AI 助手设置分区：统一模型切换、多供应商配置、上下文偏好与 AI 画布协作动效。
class AiSettingsSection extends StatefulWidget {
  const AiSettingsSection({
    super.key,
    required this.controller,
    required this.isDark,
    required this.compact,
  });

  final MindMapController controller;
  final bool isDark;
  final bool compact;

  @override
  State<AiSettingsSection> createState() => _AiSettingsSectionState();
}

class _AiSettingsSectionState extends State<AiSettingsSection> {
  bool _testingAi = false;
  String? _aiTestResult;
  bool _aiTestSuccess = false;
  late String _editingProviderId;
  String _editingModelId = '';
  bool _fetchingAiModels = false;
  List<String> _fetchedRemoteModels = const <String>[];
  String? _fetchedRemoteModelsError;
  String? _fetchedForProviderId;

  late final TextEditingController _aiProviderNameField;
  late final TextEditingController _aiBaseUrlField;
  late final TextEditingController _aiApiKeyField;
  late final TextEditingController _aiModelField;
  final TextEditingController _aiNewModelField = TextEditingController();
  late final AetherTextFieldController _aiCustomSystemPromptField;

  @override
  void initState() {
    super.initState();
    final ai = widget.controller.aiConfig;
    final activeProvider = ai.activeProvider;
    final activeModel = ai.activeModel;
    _editingProviderId = activeProvider.id;
    _editingModelId = activeModel.id;
    _aiProviderNameField = TextEditingController(text: activeProvider.name);
    _aiBaseUrlField = TextEditingController(text: activeProvider.baseUrl);
    _aiApiKeyField = TextEditingController(text: activeProvider.apiKey);
    _aiModelField = TextEditingController(text: activeModel.id);
    _aiCustomSystemPromptField = AetherTextFieldController(
      text: ai.customSystemPrompt,
    );
  }

  @override
  void dispose() {
    _aiProviderNameField.dispose();
    _aiBaseUrlField.dispose();
    _aiApiKeyField.dispose();
    _aiModelField.dispose();
    _aiNewModelField.dispose();
    _aiCustomSystemPromptField.dispose();
    super.dispose();
  }

  AiProviderProfile _resolveEditingProvider(AiConfig ai) {
    for (final profile in ai.resolvedProviders) {
      if (profile.id == _editingProviderId) return profile;
    }
    return ai.activeProvider;
  }

  String _providerDisplayName(AiProviderProfile profile) {
    final trimmed = profile.name.trim();
    return trimmed.isEmpty ? '未命名供应商' : trimmed;
  }

  int _nearestContextBudget(int raw) {
    const presets = <int>[8000, 16000, 32000, 64000];
    var best = presets.first;
    var bestDiff = (raw - best).abs();
    for (final value in presets.skip(1)) {
      final diff = (raw - value).abs();
      if (diff < bestDiff) {
        best = value;
        bestDiff = diff;
      }
    }
    return best;
  }

  void _loadProviderIntoForm(
    AiProviderProfile profile, {
    String? preferredModelId,
  }) {
    _editingProviderId = profile.id;
    _aiProviderNameField.text = profile.name;
    _aiBaseUrlField.text = profile.baseUrl;
    _aiApiKeyField.text = profile.apiKey;
    final ai = widget.controller.aiConfig;
    var modelId = (preferredModelId ?? '').trim();
    if (modelId.isEmpty && ai.activeProvider.id == profile.id) {
      modelId = ai.activeModel.id;
    }
    if (modelId.isEmpty && profile.models.isNotEmpty) {
      modelId = profile.models.first.id;
    }
    _editingModelId = modelId;
    _aiModelField.text = modelId;
    _aiNewModelField.clear();
    if (_fetchedForProviderId != profile.id) {
      _fetchedRemoteModels = const <String>[];
      _fetchedRemoteModelsError = null;
    }
    _aiTestResult = null;
  }

  void _syncEditingProviderFromFields({bool modelFieldChanged = false}) {
    final ai = widget.controller.aiConfig;
    final current = _resolveEditingProvider(ai);
    final isEditingActive = ai.activeProvider.id == current.id;
    final nextModels = List<AiModelEntry>.from(current.models);
    var targetModelId = _editingModelId;

    if (modelFieldChanged) {
      final typed = _aiModelField.text.trim();
      if (typed.isNotEmpty) {
        final existingIdx = nextModels.indexWhere((m) => m.id == typed);
        if (existingIdx >= 0) {
          targetModelId = typed;
        } else {
          var replaceIdx = nextModels.indexWhere(
            (m) => m.id == _editingModelId,
          );
          if (replaceIdx < 0 && nextModels.isNotEmpty) {
            replaceIdx = 0;
          }
          final caps = inferAiModelCapabilities(typed);
          if (replaceIdx >= 0) {
            nextModels[replaceIdx] = nextModels[replaceIdx].copyWith(
              id: typed,
              supportsVision: caps.supportsVision,
              supportsReasoning: caps.supportsReasoning,
            );
          } else {
            nextModels.add(
              AiModelEntry(
                id: typed,
                supportsVision: caps.supportsVision,
                supportsStreaming: true,
                supportsReasoning: caps.supportsReasoning,
              ),
            );
          }
          targetModelId = typed;
        }
        _editingModelId = targetModelId;
      }
    }

    final updated = current.copyWith(
      name: _aiProviderNameField.text.trim(),
      baseUrl: _aiBaseUrlField.text.trim(),
      apiKey: _aiApiKeyField.text.trim(),
      models: List<AiModelEntry>.unmodifiable(nextModels),
    );
    widget.controller.upsertAiProvider(updated, activate: isEditingActive);
    if (isEditingActive &&
        targetModelId.isNotEmpty &&
        widget.controller.aiConfig.activeModel.id != targetModelId) {
      widget.controller.selectAiModel(updated.id, targetModelId);
    }
  }

  void _selectUnifiedModel(AiModelRef ref) {
    widget.controller.selectAiModel(ref.providerId, ref.model.id);
    final ai = widget.controller.aiConfig;
    AiProviderProfile target = ai.activeProvider;
    for (final profile in ai.resolvedProviders) {
      if (profile.id == ref.providerId) {
        target = profile;
        break;
      }
    }
    setState(() {
      _loadProviderIntoForm(target, preferredModelId: ref.model.id);
    });
  }

  void _addAiProvider() {
    final providers = widget.controller.aiConfig.resolvedProviders;
    final newProfile = AiProviderProfile(
      id: 'provider_${DateTime.now().microsecondsSinceEpoch}',
      name: '新供应商 ${providers.length + 1}',
      baseUrl: '',
      apiKey: '',
      models: const <AiModelEntry>[
        AiModelEntry(
          id: 'gpt-4o-mini',
          supportsVision: true,
          supportsStreaming: true,
        ),
      ],
    );
    widget.controller.upsertAiProvider(newProfile, activate: false);
    setState(() {
      _loadProviderIntoForm(newProfile, preferredModelId: 'gpt-4o-mini');
    });
  }

  void _removeEditingProvider(BuildContext toastCtx) {
    final ai = widget.controller.aiConfig;
    if (ai.resolvedProviders.length <= 1) return;
    final current = _resolveEditingProvider(ai);
    final removedName = _providerDisplayName(current);
    widget.controller.removeAiProvider(current.id);
    final nextProvider = widget.controller.aiConfig.activeProvider;
    setState(() {
      _loadProviderIntoForm(nextProvider);
    });
    showSettingsToast(
      toastCtx,
      '已删除供应商「$removedName」',
      tone: AetherFeedbackTone.info,
    );
  }

  void _applyAiPreset(AiProviderPreset preset) {
    final ai = widget.controller.aiConfig;
    final current = _resolveEditingProvider(ai);
    final isEditingActive = ai.activeProvider.id == current.id;

    final presetModels = preset.defaultModels.isNotEmpty
        ? preset.defaultModels
        : <AiModelEntry>[
            () {
              final caps = inferAiModelCapabilities(preset.defaultModel);
              return AiModelEntry(
                id: preset.defaultModel,
                supportsVision: caps.supportsVision,
                supportsStreaming: true,
                supportsReasoning: caps.supportsReasoning,
              );
            }(),
          ];

    final nextApiKey = preset.requiresApiKey ? _aiApiKeyField.text.trim() : '';
    final updated = current.copyWith(
      name: preset.name,
      baseUrl: preset.baseUrl,
      apiKey: nextApiKey,
      models: List<AiModelEntry>.unmodifiable(presetModels),
    );
    _aiProviderNameField.text = updated.name;
    _aiBaseUrlField.text = updated.baseUrl;
    _aiApiKeyField.text = updated.apiKey;
    _aiModelField.text = preset.defaultModel;
    _editingModelId = preset.defaultModel;
    widget.controller.upsertAiProvider(updated, activate: isEditingActive);
    if (isEditingActive) {
      widget.controller.selectAiModel(updated.id, preset.defaultModel);
    }
    setState(() {
      _aiTestResult = null;
      _fetchedRemoteModels = const <String>[];
      _fetchedRemoteModelsError = null;
    });
  }

  void _addModelToEditingProvider(
    BuildContext toastCtx, {
    String? explicitModelId,
  }) {
    final rawId = (explicitModelId ?? _aiNewModelField.text).trim();
    if (rawId.isEmpty) {
      showSettingsToast(
        toastCtx,
        '请输入模型 ID 后再添加',
        tone: AetherFeedbackTone.warning,
      );
      return;
    }
    final ai = widget.controller.aiConfig;
    final current = _resolveEditingProvider(ai);
    if (current.models.any((m) => m.id == rawId)) {
      showSettingsToast(
        toastCtx,
        '模型 $rawId 已在当前供应商列表中',
        tone: AetherFeedbackTone.info,
      );
      return;
    }
    final caps = inferAiModelCapabilities(rawId);
    final nextModels = <AiModelEntry>[
      ...current.models,
      AiModelEntry(
        id: rawId,
        supportsVision: caps.supportsVision,
        supportsStreaming: true,
        supportsReasoning: caps.supportsReasoning,
      ),
    ];
    final updated = current.copyWith(
      models: List<AiModelEntry>.unmodifiable(nextModels),
    );
    widget.controller.upsertAiProvider(
      updated,
      activate: ai.activeProvider.id == current.id,
    );
    if (explicitModelId == null) {
      _aiNewModelField.clear();
    }
    showSettingsToast(
      toastCtx,
      '已添加模型 $rawId',
      tone: AetherFeedbackTone.success,
    );
  }

  void _toggleModelCapability(
    AiProviderProfile provider,
    String modelId, {
    bool? supportsVision,
    bool? supportsReasoning,
  }) {
    final ai = widget.controller.aiConfig;
    final nextModels = provider.models.map((entry) {
      if (entry.id != modelId) return entry;
      return entry.copyWith(
        supportsVision: supportsVision ?? entry.supportsVision,
        supportsReasoning: supportsReasoning ?? entry.supportsReasoning,
      );
    }).toList();
    final updated = provider.copyWith(
      models: List<AiModelEntry>.unmodifiable(nextModels),
    );
    widget.controller.upsertAiProvider(
      updated,
      activate: ai.activeProvider.id == provider.id,
    );
  }

  void _removeModelFromEditingProvider(
    AiProviderProfile provider,
    String modelId,
  ) {
    if (provider.models.length <= 1) return;
    final ai = widget.controller.aiConfig;
    final isEditingActive = ai.activeProvider.id == provider.id;
    final remaining = provider.models.where((m) => m.id != modelId).toList();
    if (remaining.isEmpty) return;
    final updated = provider.copyWith(
      models: List<AiModelEntry>.unmodifiable(remaining),
    );
    widget.controller.upsertAiProvider(updated, activate: isEditingActive);
    if (_editingModelId == modelId) {
      final fallbackId = remaining.first.id;
      setState(() {
        _editingModelId = fallbackId;
        _aiModelField.text = fallbackId;
      });
    }
  }

  Future<void> _fetchModelsForEditingProvider(BuildContext toastCtx) async {
    if (_fetchingAiModels) return;
    _syncEditingProviderFromFields();
    final provider = _resolveEditingProvider(widget.controller.aiConfig);
    setState(() {
      _fetchingAiModels = true;
      _fetchedRemoteModelsError = null;
      _fetchedForProviderId = provider.id;
    });
    try {
      final fetched = await widget.controller.fetchAvailableModelsForProvider(
        provider,
      );
      if (!mounted) return;
      setState(() {
        _fetchedRemoteModels = fetched;
        _fetchedRemoteModelsError =
            fetched.isEmpty ? '远端接口未返回可用模型列表，可手动输入模型 ID 添加。' : null;
      });
      if (toastCtx.mounted) {
        showSettingsToast(
          toastCtx,
          fetched.isEmpty
              ? '未发现远端模型条目'
              : '已拉取 ${fetched.length} 个远端模型，点击即可添加',
          tone: fetched.isEmpty
              ? AetherFeedbackTone.info
              : AetherFeedbackTone.success,
        );
      }
    } catch (error) {
      if (!mounted) return;
      final msg = error.toString();
      setState(() {
        _fetchedRemoteModels = const <String>[];
        _fetchedRemoteModelsError = msg;
      });
      if (toastCtx.mounted) {
        showSettingsToast(toastCtx, msg, tone: AetherFeedbackTone.danger);
      }
    } finally {
      if (mounted) {
        setState(() => _fetchingAiModels = false);
      }
    }
  }

  Future<void> _runAiConnectionTest(BuildContext toastCtx) async {
    if (_testingAi) return;
    _syncEditingProviderFromFields();
    final provider = _resolveEditingProvider(widget.controller.aiConfig);
    final typedModel = _aiModelField.text.trim();
    final modelId = typedModel.isNotEmpty
        ? typedModel
        : (provider.models.isNotEmpty ? provider.models.first.id : null);
    setState(() {
      _testingAi = true;
      _aiTestResult = null;
    });
    try {
      final msg = await widget.controller.testProviderConnection(
        provider,
        modelId: modelId,
      );
      if (!mounted) return;
      setState(() {
        _aiTestSuccess = true;
        _aiTestResult = msg;
      });
      if (toastCtx.mounted) {
        showSettingsToast(toastCtx, msg, tone: AetherFeedbackTone.success);
      }
    } catch (error) {
      if (!mounted) return;
      final msg = error.toString();
      setState(() {
        _aiTestSuccess = false;
        _aiTestResult = msg;
      });
      if (toastCtx.mounted) {
        showSettingsToast(toastCtx, msg, tone: AetherFeedbackTone.danger);
      }
    } finally {
      if (mounted) {
        setState(() => _testingAi = false);
      }
    }
  }

  Widget _buildUnifiedModelChip({
    required AiModelRef ref,
    required bool isActive,
    required bool isConfigured,
    required AetherColorPalette colors,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    final scheme = colors.scheme;
    final providerLabel =
        ref.providerName.trim().isEmpty ? '未命名供应商' : ref.providerName.trim();
    final bg = isActive
        ? colors.primaryContainer
        : scheme.onSurface.withValues(alpha: isDark ? 0.06 : 0.04);
    final borderColor = isActive
        ? scheme.primary.withValues(alpha: isDark ? 0.52 : 0.40)
        : scheme.onSurface.withValues(alpha: isDark ? 0.12 : 0.09);
    final textColor = isActive
        ? colors.onPrimaryContainer
        : (isConfigured ? colors.onSurface : colors.onSurfaceVariant);

    return Semantics(
      button: true,
      selected: isActive,
      label: '${ref.model.effectiveLabel} · $providerLabel',
      child: Material(
        key: ValueKey(
          'settings_ai_unified_model_${ref.providerId}_${ref.model.id}',
        ),
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: borderColor),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isActive) ...[
                  AetherIcon(
                    AetherIcons.check,
                    size: 13,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 4),
                ],
                Flexible(
                  child: Text(
                    '${ref.model.effectiveLabel} · $providerLabel',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                      color: textColor,
                    ),
                  ),
                ),
                if (ref.model.supportsVision) ...[
                  const SizedBox(width: 5),
                  const AetherBadge(
                    label: '视觉',
                    tone: AetherTone.secondary,
                    bordered: false,
                  ),
                ],
                if (ref.model.supportsReasoning) ...[
                  const SizedBox(width: 4),
                  const AetherBadge(
                    label: '推理',
                    tone: AetherTone.warning,
                    bordered: false,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildProviderModelRow({
    required AiProviderProfile provider,
    required AiModelEntry model,
    required bool isActive,
    required bool canDelete,
    required bool compact,
    required AetherColorPalette colors,
    required bool isDark,
    required VoidCallback onSelect,
  }) {
    final scheme = colors.scheme;
    final nameWidget = Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onSelect,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AetherIcon(
                isActive ? AetherIcons.checkCircle : AetherIcons.smartToy,
                size: 14,
                color: isActive ? scheme.primary : colors.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  model.effectiveLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                    color: isActive ? scheme.primary : colors.onSurface,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final capabilityTags = Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        AetherTag(
          key: ValueKey('settings_ai_model_vision_${provider.id}_${model.id}'),
          label: '视觉',
          size: AetherControlSize.small,
          checked: model.supportsVision,
          tone:
              model.supportsVision ? AetherTone.secondary : AetherTone.neutral,
          onChanged: (v) => _toggleModelCapability(
            provider,
            model.id,
            supportsVision: v,
          ),
        ),
        AetherTag(
          key: ValueKey(
            'settings_ai_model_reasoning_${provider.id}_${model.id}',
          ),
          label: '推理',
          size: AetherControlSize.small,
          checked: model.supportsReasoning,
          tone: model.supportsReasoning
              ? AetherTone.warning
              : AetherTone.neutral,
          onChanged: (v) => _toggleModelCapability(
            provider,
            model.id,
            supportsReasoning: v,
          ),
        ),
      ],
    );

    final deleteBtn = canDelete
        ? ExMindTooltip(
            message: '移除模型',
            child: AetherIconButton(
              key: ValueKey(
                'settings_ai_model_delete_${provider.id}_${model.id}',
              ),
              icon: AetherIcons.close,
              semanticLabel: '移除模型 ${model.effectiveLabel}',
              size: AetherControlSize.small,
              onPressed: () =>
                  _removeModelFromEditingProvider(provider, model.id),
            ),
          )
        : null;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: settingsInsetBg(colors, isDark),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isActive
              ? scheme.primary.withValues(alpha: isDark ? 0.36 : 0.28)
              : settingsHairlineColor(scheme, isDark),
        ),
      ),
      child: compact
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [
                Row(
                  children: [
                    Expanded(child: nameWidget),
                    ?deleteBtn,
                  ],
                ),
                capabilityTags,
              ],
            )
          : Row(
              children: [
                Expanded(child: nameWidget),
                const SizedBox(width: 8),
                capabilityTags,
                if (deleteBtn != null) ...[
                  const SizedBox(width: 4),
                  deleteBtn,
                ],
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final colors = AetherTheme.colorsOf(context);
    final isDark = widget.isDark;
    final compact = widget.compact;

    final ai = ctrl.aiConfig;
    final providers = ai.resolvedProviders;
    final editingProvider = _resolveEditingProvider(ai);
    final allModels = ai.allModels;
    final providerConfiguredMap = <String, bool>{
      for (final p in providers) p.id: p.isConfigured,
    };
    final matchedPreset =
        AiProviderPreset.matchByBaseUrl(editingProvider.baseUrl);
    final editingProviderName = _providerDisplayName(editingProvider);
    final fetchedVisible = _fetchedForProviderId == editingProvider.id;

    final reasoningControl = AetherSegmentedControl<AiReasoningEffort>(
      key: const ValueKey('settings_ai_reasoning_effort'),
      size: AetherControlSize.small,
      value: ai.reasoningEffort,
      onChanged: ctrl.setAiReasoningEffort,
      segments: [
        for (final effort in AiReasoningEffort.values)
          AetherSegment(value: effort, label: effort.label),
      ],
    );

    final contextBudgetControl = AetherSegmentedControl<int>(
      key: const ValueKey('settings_ai_context_budget'),
      size: AetherControlSize.small,
      value: _nearestContextBudget(ai.contextCharBudget),
      onChanged: (v) => ctrl.updateAiConfig(
        ctrl.aiConfig.copyWith(contextCharBudget: v),
      ),
      segments: const [
        AetherSegment(value: 8000, label: '8K'),
        AetherSegment(value: 16000, label: '16K'),
        AetherSegment(value: 32000, label: '32K'),
        AetherSegment(value: 64000, label: '64K'),
      ],
    );

    final editConfirmationControl =
        AetherSegmentedControl<AiEditConfirmationMode>(
      key: const ValueKey('settings_ai_edit_confirmation_mode'),
      size: AetherControlSize.small,
      value: ai.editConfirmationMode,
      onChanged: ctrl.setAiEditConfirmationMode,
      segments: [
        for (final mode in AiEditConfirmationMode.values)
          AetherSegment(value: mode, label: mode.label),
      ],
    );

    final nameFieldBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 5,
      children: [
        buildSettingsFieldLabel('供应商名称', colors),
        AetherTextField(
          key: const ValueKey('settings_ai_provider_name_field'),
          controller: _aiProviderNameField,
          size: AetherControlSize.small,
          hintText: '例如 DeepSeek / OpenAI',
          leadingIcon: AetherIcons.widgets,
          textInputAction: TextInputAction.next,
          scrollPadding: const EdgeInsets.only(bottom: 96),
          onChanged: (_) => _syncEditingProviderFromFields(),
        ),
      ],
    );

    final baseUrlFieldBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 5,
      children: [
        buildSettingsFieldLabel('接口地址 (Base URL)', colors),
        AetherTextField(
          controller: _aiBaseUrlField,
          size: AetherControlSize.small,
          hintText: 'https://api.deepseek.com/v1',
          leadingIcon: AetherIcons.link,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.next,
          scrollPadding: const EdgeInsets.only(bottom: 96),
          onChanged: (_) => _syncEditingProviderFromFields(),
        ),
      ],
    );

    final apiKeyFieldBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 5,
      children: [
        buildSettingsFieldLabel('API 密钥 (API Key)', colors),
        AetherTextField(
          controller: _aiApiKeyField,
          size: AetherControlSize.small,
          hintText: editingProvider.isLocalEndpoint
              ? '本地 Ollama 可留空'
              : 'sk-...（仅存本机，不写入导图）',
          leadingIcon: AetherIcons.key,
          password: true,
          textInputAction: TextInputAction.next,
          scrollPadding: const EdgeInsets.only(bottom: 96),
          onChanged: (_) => _syncEditingProviderFromFields(),
        ),
      ],
    );

    final primaryModelFieldBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 5,
      children: [
        buildSettingsFieldLabel('模型名称 (Model)', colors),
        AetherTextField(
          controller: _aiModelField,
          size: AetherControlSize.small,
          hintText: 'deepseek-chat / gpt-4o-mini',
          leadingIcon: AetherIcons.smartToy,
          textInputAction: TextInputAction.done,
          scrollPadding: const EdgeInsets.only(bottom: 96),
          onChanged: (_) =>
              _syncEditingProviderFromFields(modelFieldChanged: true),
        ),
      ],
    );

    return Builder(
      builder: (toastCtx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          // 1. 统一模型切换与思考强度卡片
          buildSettingsSectionCard(
            key: const ValueKey('settings_ai_unified_models_card'),
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AetherIcon(
                          AetherIcons.autoAwesome,
                          size: 15,
                          color: colors.scheme.primary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '统一模型切换',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: colors.onSurface,
                          ),
                        ),
                      ],
                    ),
                    AetherBadge(
                      count: allModels.length,
                      tone: AetherTone.neutral,
                      bordered: false,
                    ),
                    Text(
                      '当前启用：${ai.activeModelDisplayName}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                if (allModels.isEmpty)
                  Text(
                    '暂未配置可用模型，请在下方供应商中添加模型。',
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.onSurfaceVariant,
                    ),
                  )
                else
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final ref in allModels)
                        _buildUnifiedModelChip(
                          ref: ref,
                          isActive: ai.activeProvider.id == ref.providerId &&
                              ai.activeModel.id == ref.model.id,
                          isConfigured:
                              providerConfiguredMap[ref.providerId] ?? false,
                          colors: colors,
                          isDark: isDark,
                          onTap: () => _selectUnifiedModel(ref),
                        ),
                    ],
                  ),
                const AetherDivider(),
                if (compact)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 6,
                    children: [
                      buildSettingsFieldLabel('思考强度（Reasoning Effort）', colors),
                      reasoningControl,
                    ],
                  )
                else
                  Row(
                    children: [
                      Expanded(
                        child: buildSettingsFieldLabel(
                          '思考强度（Reasoning Effort）',
                          colors,
                        ),
                      ),
                      const SizedBox(width: 12),
                      SizedBox(width: 224, child: reasoningControl),
                    ],
                  ),
                Text(
                  '向支持推理思考的模型传递 reasoning_effort 参数；不支持该参数的模型会自动回退。',
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.4,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),

          // 2. 多供应商与模型管理卡片
          buildSettingsSectionCard(
            key: const ValueKey('settings_ai_providers_card'),
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'AI 供应商管理 (${providers.length})',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: colors.onSurface,
                      ),
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (providers.length > 1)
                          AetherButton(
                            key: const ValueKey(
                              'settings_ai_delete_provider_btn',
                            ),
                            label: '删除供应商',
                            leadingIcon: AetherIcons.delete,
                            variant: AetherButtonVariant.text,
                            tone: AetherTone.danger,
                            size: AetherControlSize.small,
                            onPressed: () => _removeEditingProvider(toastCtx),
                          ),
                        AetherButton(
                          key: const ValueKey('settings_ai_add_provider_btn'),
                          label: '添加供应商',
                          leadingIcon: AetherIcons.add,
                          variant: AetherButtonVariant.tonal,
                          size: AetherControlSize.small,
                          onPressed: _addAiProvider,
                        ),
                      ],
                    ),
                  ],
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final p in providers)
                      AetherTag(
                        key: ValueKey('settings_ai_provider_chip_${p.id}'),
                        label: '${_providerDisplayName(p)} (${p.models.length})',
                        size: AetherControlSize.small,
                        checked: p.id == editingProvider.id,
                        onPressed: () => setState(() => _loadProviderIntoForm(p)),
                      ),
                  ],
                ),
                const AetherDivider(),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    buildSettingsFieldLabel('一键填充常用服务商预设', colors),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final preset in AiProviderPreset.presets)
                          AetherTag(
                            key: ValueKey('settings_ai_preset_${preset.id}'),
                            label: preset.name,
                            size: AetherControlSize.small,
                            checked: matchedPreset?.id == preset.id,
                            onPressed: () => _applyAiPreset(preset),
                          ),
                      ],
                    ),
                    if (matchedPreset != null)
                      Text(
                        matchedPreset.hint,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
                if (compact) ...[
                  nameFieldBlock,
                  baseUrlFieldBlock,
                  apiKeyFieldBlock,
                  primaryModelFieldBlock,
                ] else ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 2, child: nameFieldBlock),
                      const SizedBox(width: 10),
                      Expanded(flex: 3, child: baseUrlFieldBlock),
                    ],
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 3, child: apiKeyFieldBlock),
                      const SizedBox(width: 10),
                      Expanded(flex: 2, child: primaryModelFieldBlock),
                    ],
                  ),
                ],
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    AetherButton(
                      label: _testingAi ? '测试中...' : '测试连接',
                      leadingIcon: AetherIcons.sync,
                      variant: AetherButtonVariant.tonal,
                      size: AetherControlSize.small,
                      onPressed: _testingAi
                          ? null
                          : () => _runAiConnectionTest(toastCtx),
                    ),
                    Text(
                      '测试对象：$editingProviderName · ${_aiModelField.text.trim().isEmpty ? (editingProvider.models.isNotEmpty ? editingProvider.models.first.effectiveLabel : '未填模型') : _aiModelField.text.trim()}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                if (_aiTestResult != null)
                  AetherInlineAlert(
                    tone: _aiTestSuccess
                        ? AetherFeedbackTone.success
                        : AetherFeedbackTone.danger,
                    message: _aiTestResult!,
                  ),
                const AetherDivider(),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        buildSettingsFieldLabel(
                          '模型列表 (${editingProvider.models.length})',
                          colors,
                        ),
                        Text(
                          '点击模型名切换启用，点击标签设置视觉 / 推理能力',
                          style: TextStyle(
                            fontSize: 11,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    for (final model in editingProvider.models)
                      _buildProviderModelRow(
                        provider: editingProvider,
                        model: model,
                        isActive: ai.activeProvider.id == editingProvider.id &&
                            ai.activeModel.id == model.id,
                        canDelete: editingProvider.models.length > 1,
                        compact: compact,
                        colors: colors,
                        isDark: isDark,
                        onSelect: () {
                          ctrl.selectAiModel(editingProvider.id, model.id);
                          setState(() {
                            _editingModelId = model.id;
                            _aiModelField.text = model.id;
                          });
                        },
                      ),
                    if (compact)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 8,
                        children: [
                          AetherTextField(
                            key: const ValueKey('settings_ai_new_model_field'),
                            controller: _aiNewModelField,
                            size: AetherControlSize.small,
                            hintText: '添加模型 ID（如 gpt-4o / qwen-vl-max）',
                            textInputAction: TextInputAction.done,
                            scrollPadding: const EdgeInsets.only(bottom: 96),
                            onSubmitted: (_) =>
                                _addModelToEditingProvider(toastCtx),
                          ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              AetherButton(
                                key: const ValueKey(
                                  'settings_ai_add_model_btn',
                                ),
                                label: '添加模型',
                                leadingIcon: AetherIcons.add,
                                variant: AetherButtonVariant.outlined,
                                tone: AetherTone.neutral,
                                size: AetherControlSize.small,
                                onPressed: () =>
                                    _addModelToEditingProvider(toastCtx),
                              ),
                              AetherButton(
                                key: const ValueKey(
                                  'settings_ai_fetch_models_btn',
                                ),
                                label: _fetchingAiModels ? '拉取中...' : '拉取列表',
                                leadingIcon: AetherIcons.download,
                                variant: AetherButtonVariant.outlined,
                                tone: AetherTone.neutral,
                                size: AetherControlSize.small,
                                onPressed: _fetchingAiModels
                                    ? null
                                    : () => unawaited(
                                          _fetchModelsForEditingProvider(
                                            toastCtx,
                                          ),
                                        ),
                              ),
                            ],
                          ),
                        ],
                      )
                    else
                      Row(
                        children: [
                          Expanded(
                            child: AetherTextField(
                              key: const ValueKey(
                                'settings_ai_new_model_field',
                              ),
                              controller: _aiNewModelField,
                              size: AetherControlSize.small,
                              hintText: '添加模型 ID（如 gpt-4o / qwen-vl-max）',
                              textInputAction: TextInputAction.done,
                              scrollPadding: const EdgeInsets.only(bottom: 96),
                              onSubmitted: (_) =>
                                  _addModelToEditingProvider(toastCtx),
                            ),
                          ),
                          const SizedBox(width: 8),
                          AetherButton(
                            key: const ValueKey('settings_ai_add_model_btn'),
                            label: '添加模型',
                            leadingIcon: AetherIcons.add,
                            variant: AetherButtonVariant.outlined,
                            tone: AetherTone.neutral,
                            size: AetherControlSize.small,
                            onPressed: () =>
                                _addModelToEditingProvider(toastCtx),
                          ),
                          const SizedBox(width: 6),
                          AetherButton(
                            key: const ValueKey('settings_ai_fetch_models_btn'),
                            label: _fetchingAiModels ? '拉取中...' : '拉取列表',
                            leadingIcon: AetherIcons.download,
                            variant: AetherButtonVariant.outlined,
                            tone: AetherTone.neutral,
                            size: AetherControlSize.small,
                            onPressed: _fetchingAiModels
                                ? null
                                : () => unawaited(
                                      _fetchModelsForEditingProvider(toastCtx),
                                    ),
                          ),
                        ],
                      ),
                    if (fetchedVisible && _fetchedRemoteModelsError != null)
                      AetherInlineAlert(
                        tone: AetherFeedbackTone.warning,
                        message: _fetchedRemoteModelsError!,
                      ),
                    if (fetchedVisible && _fetchedRemoteModels.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: settingsInsetBg(colors, isDark),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 8,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '远端可用模型（点击添加，共 ${_fetchedRemoteModels.length} 项）',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w500,
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                                AetherButton(
                                  label: '收起',
                                  variant: AetherButtonVariant.text,
                                  tone: AetherTone.neutral,
                                  size: AetherControlSize.small,
                                  onPressed: () => setState(() {
                                    _fetchedRemoteModels = const <String>[];
                                    _fetchedRemoteModelsError = null;
                                  }),
                                ),
                              ],
                            ),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxHeight: 140),
                              child: SingleChildScrollView(
                                child: Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    for (final remoteId in _fetchedRemoteModels)
                                      () {
                                        final exists = editingProvider.models
                                            .any((m) => m.id == remoteId);
                                        return AetherTag(
                                          key: ValueKey(
                                            'settings_ai_fetched_model_$remoteId',
                                          ),
                                          label: remoteId,
                                          size: AetherControlSize.small,
                                          checked: exists,
                                          leadingIcon:
                                              exists ? null : AetherIcons.add,
                                          onPressed: exists
                                              ? null
                                              : () =>
                                                  _addModelToEditingProvider(
                                                    toastCtx,
                                                    explicitModelId: remoteId,
                                                  ),
                                        );
                                      }(),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),

          // 3. 生成与上下文偏好卡片（含 AI 画布协作动效）
          buildSettingsSectionCard(
            key: const ValueKey('settings_ai_preferences_card'),
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Text(
                  '生成与上下文偏好',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface,
                  ),
                ),
                Row(
                  children: [
                    buildSettingsFieldLabel('发散程度', colors),
                    const SizedBox(width: 14),
                    Expanded(
                      child: AetherSlider(
                        key: const ValueKey('settings_ai_temperature_slider'),
                        value: ai.temperature.clamp(0.0, 1.5),
                        min: 0.0,
                        max: 1.5,
                        divisions: 15,
                        defaultValue: 0.4,
                        onChanged: (v) => ctrl.updateAiConfig(
                          ctrl.aiConfig.copyWith(temperature: v),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 36,
                      child: Text(
                        ai.temperature.toStringAsFixed(1),
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colors.onSurface,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
                const AetherDivider(),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          Text(
                            '流式逐字输出',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: colors.onSurface,
                            ),
                          ),
                          Text(
                            '启用 SSE 流式响应，实时逐字呈现推理思考与回复内容',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    AetherSwitch(
                      key: const ValueKey('settings_ai_streaming_switch'),
                      value: ai.enableStreaming,
                      onChanged: (v) => ctrl.updateAiConfig(
                        ctrl.aiConfig.copyWith(enableStreaming: v),
                      ),
                    ),
                  ],
                ),
                const AetherDivider(),
                if (compact)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 8,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          Text(
                            'AI 修改写入方式',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: colors.onSurface,
                            ),
                          ),
                          Text(
                            '控制 AI 拆解、转子节点与文档提炼是否先进入待审阅，直接写入仍支持 Ctrl+Z 一步撤销',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                      editConfirmationControl,
                    ],
                  )
                else
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 2,
                          children: [
                            Text(
                              'AI 修改写入方式',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: colors.onSurface,
                              ),
                            ),
                            Text(
                              '控制 AI 拆解、转子节点与文档提炼是否先进入待审阅，直接写入仍支持 Ctrl+Z 一步撤销',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      SizedBox(width: 224, child: editConfirmationControl),
                    ],
                  ),
                const AetherDivider(),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          Text(
                            'AI 画布协作动效',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: colors.onSurface,
                            ),
                          ),
                          Text(
                            'AI 生成拆解或外部 Agent 编辑画布时展示潮汐生长脉冲与协作提示',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    AetherSwitch(
                      key: const ValueKey('ai_canvas_effects_switch'),
                      value: ctrl.aiCanvasEffectsEnabled,
                      onChanged: ctrl.setAiCanvasEffectsEnabled,
                    ),
                  ],
                ),
                const AetherDivider(),
                if (compact)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 8,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          Text(
                            '上下文字符预算',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: colors.onSurface,
                            ),
                          ),
                          Text(
                            '控制每次对话自动注入的节点、备注与文档字符上限',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                      contextBudgetControl,
                    ],
                  )
                else
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 2,
                          children: [
                            Text(
                              '上下文字符预算',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: colors.onSurface,
                              ),
                            ),
                            Text(
                              '控制每次对话自动注入的节点、备注与文档字符上限',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      SizedBox(width: 224, child: contextBudgetControl),
                    ],
                  ),
                const AetherDivider(),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    buildSettingsFieldLabel('自定义系统指令（可选）', colors),
                    AetherTextArea(
                      key: const ValueKey('settings_ai_custom_system_prompt'),
                      controller: _aiCustomSystemPromptField,
                      hintText: '附加在系统提示词末尾的个性化要求，如输出风格、术语规范或语言偏好…',
                      autoGrow: true,
                      minLines: 2,
                      maxLines: 4,
                      showCounter: false,
                      textInputAction: TextInputAction.newline,
                      scrollPadding: const EdgeInsets.only(bottom: 96),
                      onChanged: (v) => ctrl.updateAiConfig(
                        ctrl.aiConfig.copyWith(customSystemPrompt: v),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // 4. 分区级恢复默认
          SettingsScopedResetCard(
            buttonKey: const ValueKey('settings_reset_ai_btn'),
            title: '恢复 AI 协作动效默认',
            description: '仅恢复 AI 画布协作动效为开启状态，不会清除已配置的供应商或 API 密钥。',
            buttonLabel: '恢复默认',
            dialogTitle: '恢复 AI 助手默认设置？',
            resetFields: const <String>[
              'AI 画布协作动效（恢复为开启）',
            ],
            unchangedHint: '已配置的 AI 供应商、模型列表、API 密钥以及外观和键盘设置均会保留。',
            successToast: '已恢复 AI 助手默认设置',
            onConfirmReset: ctrl.resetAiCanvasEffectsSettings,
          ),
        ],
      ),
    );
  }
}
