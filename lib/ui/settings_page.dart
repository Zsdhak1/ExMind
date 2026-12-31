import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/ai_config.dart';
import '../models/mind_map_project.dart';
import '../services/app_release_update_service.dart';
import '../services/desktop_tray_service.dart';
import '../services/github_oauth_helper.dart';
import '../services/github_sync_service.dart';
import '../services/harness_bridge_service.dart';
import '../services/telemetry_service.dart';
import '../services/web_update_service.dart';
import '../state/mind_map_controller.dart';
import '../theme/app_theme.dart';
import '../theme/node_palette.dart';
import '../theme/surface_tuning.dart';
import 'app_update_dialog.dart';
import 'exmind_tooltip.dart';
import 'github_auth_dialog.dart';
import 'harness_self_setup_card.dart';
import 'sync_conflict_audit_dialog.dart';
import 'workbench_chrome.dart';

/// 设置页左侧分类导航枚举。
enum SettingsCategory {
  appearance,
  surface,
  aiModel,
  localMcp,
  cloudSync,
}

class _SettingsNavItem {
  const _SettingsNavItem({
    required this.category,
    required this.group,
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.keyName,
  });

  final SettingsCategory category;
  final String group;
  final String label;
  final String subtitle;
  final AetherIconName icon;
  final String keyName;
}

class _ResponsiveSettingItem {
  const _ResponsiveSettingItem({
    this.rowKey,
    required this.title,
    this.subtitle,
    this.icon,
    required this.trailing,
    this.mobileControl,
    this.stackOnMobile = true,
  });

  final Key? rowKey;
  final String title;
  final String? subtitle;
  final AetherIconName? icon;
  final Widget trailing;
  final Widget? mobileControl;
  final bool stackOnMobile;
}

/// 外观、光影、AI 模型与本地 MCP/Hook 设置浮层（左侧分类导航 + 右侧对应设置内容）。
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.controller,
    this.focusAiSection = false,
    this.focusMcpSection = false,
    this.focusCloudSyncSection = false,
    this.onOpenProjectHistory,
    this.onExportWorkspaceBackup,
    this.onRestoreWorkspaceBackup,
    this.onClose,
    this.appUpdateService,
  });

  final MindMapController controller;
  final bool focusAiSection;
  final bool focusMcpSection;
  final bool focusCloudSyncSection;
  final VoidCallback? onOpenProjectHistory;
  final VoidCallback? onExportWorkspaceBackup;
  final VoidCallback? onRestoreWorkspaceBackup;
  final VoidCallback? onClose;
  final AppReleaseUpdateService? appUpdateService;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  static const List<String> _monoFontFallback = <String>[
    'JetBrains Mono',
    'Cascadia Mono',
    'Geist Mono',
    'Consolas',
    'Roboto Mono',
    'monospace',
  ];

  static const List<_SettingsNavItem> _navItems = <_SettingsNavItem>[
    _SettingsNavItem(
      category: SettingsCategory.appearance,
      group: '界面',
      label: '外观与布局',
      subtitle: '主题模式、窗口缩放、控件密度与强调色',
      icon: AetherIcons.palette,
      keyName: 'settings_nav_appearance',
    ),
    _SettingsNavItem(
      category: SettingsCategory.surface,
      group: '界面',
      label: '光影与手感',
      subtitle: '控件光影风格、阻尼手感与画布协作动效',
      icon: AetherIcons.layers,
      keyName: 'settings_nav_surface',
    ),
    _SettingsNavItem(
      category: SettingsCategory.aiModel,
      group: 'AI 与联动',
      label: 'AI 模型',
      subtitle: '多服务商模型统一管理、思考强度、接口密钥与上下文偏好',
      icon: AetherIcons.smartToy,
      keyName: 'settings_nav_ai',
    ),
    _SettingsNavItem(
      category: SettingsCategory.localMcp,
      group: 'AI 与联动',
      label: '本地 MCP',
      subtitle: '本机 127.0.0.1 回环 MCP / Hook 联动服务',
      icon: AetherIcons.hub,
      keyName: 'settings_nav_mcp',
    ),
    _SettingsNavItem(
      category: SettingsCategory.cloudSync,
      group: '数据与同步',
      label: '云端同步',
      subtitle: 'GitHub 私有库直连备份、自动防抖提交与 SHA 冲突检测',
      icon: AetherIcons.cloudSync,
      keyName: 'settings_nav_cloud_sync',
    ),
  ];

  late SettingsCategory _selectedCategory;
  final ScrollController _contentScrollController = ScrollController();

  int _mcpConfigTab = 0;
  bool _testingAi = false;
  String? _aiTestResult;
  bool _aiTestSuccess = false;
  late String _editingProviderId;
  String _editingModelId = '';
  bool _fetchingAiModels = false;
  List<String> _fetchedRemoteModels = const <String>[];
  String? _fetchedRemoteModelsError;
  String? _fetchedForProviderId;
  bool _testingGitHub = false;
  String? _githubTestResult;
  bool _githubTestSuccess = false;
  late bool _ghManualConfigExpanded;
  bool _defaultCanvasExpanded = false;

  late final TextEditingController _aiProviderNameField;
  late final TextEditingController _aiBaseUrlField;
  late final TextEditingController _aiApiKeyField;
  late final TextEditingController _aiModelField;
  final TextEditingController _aiNewModelField = TextEditingController();
  late final AetherTextFieldController _aiCustomSystemPromptField;
  late final TextEditingController _mcpPortField;
  late final TextEditingController _ghOwnerField;
  late final TextEditingController _ghRepoField;
  late final TextEditingController _ghBranchField;
  late final TextEditingController _ghBasePathField;
  late final TextEditingController _ghTokenField;

  @override
  void initState() {
    super.initState();
    _selectedCategory = _resolveInitialCategory(
      focusAi: widget.focusAiSection,
      focusMcp: widget.focusMcpSection,
      focusCloudSync: widget.focusCloudSyncSection,
    );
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
    _mcpPortField = TextEditingController(
      text: widget.controller.mcpConfiguredPort.toString(),
    );
    final gh = widget.controller.githubSyncConfig;
    _ghManualConfigExpanded = !(gh.hasAccount && gh.authMethod == 'oauth');
    _ghOwnerField = TextEditingController(text: gh.owner);
    _ghRepoField = TextEditingController(text: gh.repo);
    _ghBranchField = TextEditingController(text: gh.branch);
    _ghBasePathField = TextEditingController(text: gh.basePath);
    _ghTokenField = TextEditingController(text: gh.token);
    unawaited(
      (widget.appUpdateService ?? AppReleaseUpdateService.instance)
          .loadPreferences(),
    );
    if (DesktopTrayService.instance.isSupported) {
      unawaited(DesktopTrayService.instance.refreshLaunchAtStartup());
      unawaited(DesktopTrayService.instance.refreshMemoryUsage());
    }
  }

  @override
  void didUpdateWidget(covariant SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusCloudSyncSection && !oldWidget.focusCloudSyncSection) {
      _selectCategory(SettingsCategory.cloudSync);
    } else if (widget.focusMcpSection && !oldWidget.focusMcpSection) {
      _selectCategory(
        _normalizeCategory(SettingsCategory.localMcp, widget.controller),
      );
    } else if (widget.focusAiSection && !oldWidget.focusAiSection) {
      _selectCategory(SettingsCategory.aiModel);
    } else if (_selectedCategory == SettingsCategory.localMcp &&
        !widget.controller.supportsLocalMcpServer) {
      _selectCategory(SettingsCategory.appearance);
    }
  }

  @override
  void dispose() {
    _contentScrollController.dispose();
    _aiProviderNameField.dispose();
    _aiBaseUrlField.dispose();
    _aiApiKeyField.dispose();
    _aiModelField.dispose();
    _aiNewModelField.dispose();
    _aiCustomSystemPromptField.dispose();
    _mcpPortField.dispose();
    _ghOwnerField.dispose();
    _ghRepoField.dispose();
    _ghBranchField.dispose();
    _ghBasePathField.dispose();
    _ghTokenField.dispose();
    super.dispose();
  }

  void _syncGitHubConfig() {
    final cur = widget.controller.githubSyncConfig;
    widget.controller.updateGitHubSyncConfig(
      cur.copyWith(
        owner: _ghOwnerField.text.trim(),
        repo: _ghRepoField.text.trim(),
        branch: _ghBranchField.text.trim().isEmpty
            ? 'main'
            : _ghBranchField.text.trim(),
        basePath: _ghBasePathField.text.trim(),
        token: _ghTokenField.text.trim(),
      ),
    );
  }

  Future<void> _runGitHubConnectionTest(BuildContext toastCtx) async {
    if (_testingGitHub) return;
    _syncGitHubConfig();
    setState(() {
      _testingGitHub = true;
      _githubTestResult = null;
    });
    try {
      final msg = await widget.controller.testGitHubSyncConnection();
      if (!mounted) return;
      setState(() {
        _githubTestSuccess = true;
        _githubTestResult = msg;
      });
      if (toastCtx.mounted) {
        AetherToastManager.of(toastCtx).show(
          msg,
          tone: AetherFeedbackTone.success,
        );
      }
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString();
      setState(() {
        _githubTestSuccess = false;
        _githubTestResult = msg;
      });
      if (toastCtx.mounted) {
        AetherToastManager.of(toastCtx).show(
          msg,
          tone: AetherFeedbackTone.danger,
        );
      }
    } finally {
      if (mounted) setState(() => _testingGitHub = false);
    }
  }

  void _refreshGitHubFieldsFromConfig() {
    final gh = widget.controller.githubSyncConfig;
    _ghOwnerField.text = gh.owner;
    _ghRepoField.text = gh.repo;
    _ghBranchField.text = gh.branch;
    _ghBasePathField.text = gh.basePath;
    _ghTokenField.text = gh.token;
  }

  Future<void> _openGitHubAuthFromSettings(BuildContext toastCtx) async {
    final summary = await showGitHubAuthDialog(
      context,
      controller: widget.controller,
    );
    if (!mounted || summary == null) return;
    _refreshGitHubFieldsFromConfig();
    final updatedGh = widget.controller.githubSyncConfig;
    setState(() {
      if (updatedGh.hasAccount && updatedGh.authMethod == 'oauth') {
        _ghManualConfigExpanded = false;
      }
      _githubTestSuccess = true;
      _githubTestResult = summary.repoCreated
          ? '已登录 @${summary.accountLogin} 并自动创建私有库 ${summary.repoFullName}'
          : '已登录 @${summary.accountLogin} 并连接 ${summary.repoFullName}';
    });
    if (toastCtx.mounted) {
      AetherToastManager.of(toastCtx).show(
        summary.initialSyncMessage,
        tone: AetherFeedbackTone.success,
      );
    }
  }

  List<_SettingsNavItem> _visibleNavItems(MindMapController ctrl) {
    if (ctrl.supportsLocalMcpServer) return _navItems;
    return _navItems
        .where((item) => item.category != SettingsCategory.localMcp)
        .toList(growable: false);
  }

  SettingsCategory _normalizeCategory(
    SettingsCategory category,
    MindMapController ctrl,
  ) {
    if (category == SettingsCategory.localMcp &&
        !ctrl.supportsLocalMcpServer) {
      return SettingsCategory.appearance;
    }
    return category;
  }

  SettingsCategory _resolveInitialCategory({
    required bool focusAi,
    required bool focusMcp,
    required bool focusCloudSync,
  }) {
    if (focusCloudSync) return SettingsCategory.cloudSync;
    if (focusMcp) {
      return _normalizeCategory(SettingsCategory.localMcp, widget.controller);
    }
    if (focusAi) return SettingsCategory.aiModel;
    return SettingsCategory.appearance;
  }

  void _selectCategory(SettingsCategory category) {
    final resolved = _normalizeCategory(category, widget.controller);
    if (_selectedCategory == resolved) return;
    setState(() => _selectedCategory = resolved);
    if (_contentScrollController.hasClients) {
      _contentScrollController.jumpTo(0);
    }
  }

  Future<void> _applyMcpPort(BuildContext toastCtx) async {
    final parsed = int.tryParse(_mcpPortField.text.trim());
    if (parsed == null || parsed < 1024 || parsed > 65535) {
      AetherToastManager.of(toastCtx).show(
        '端口需在 1024 ~ 65535 之间',
        tone: AetherFeedbackTone.warning,
      );
      return;
    }
    await widget.controller.setMcpPort(parsed);
    if (!toastCtx.mounted) return;
    final err = widget.controller.mcpServerError;
    AetherToastManager.of(toastCtx).show(
      err ?? '本地 MCP 服务已监听 127.0.0.1:${widget.controller.mcpActivePort}',
      tone: err == null ? AetherFeedbackTone.success : AetherFeedbackTone.danger,
    );
  }

  Future<void> _copyMcpSnippet(BuildContext toastCtx, String snippet) async {
    await Clipboard.setData(ClipboardData(text: snippet));
    if (!toastCtx.mounted) return;
    AetherToastManager.of(toastCtx).show(
      '已复制接入配置到剪贴板',
      tone: AetherFeedbackTone.success,
    );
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
    if (toastCtx.mounted) {
      AetherToastManager.of(toastCtx).show(
        '已删除供应商「$removedName」',
        tone: AetherFeedbackTone.info,
      );
    }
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
      if (toastCtx.mounted) {
        AetherToastManager.of(toastCtx).show(
          '请输入模型 ID 后再添加',
          tone: AetherFeedbackTone.warning,
        );
      }
      return;
    }
    final ai = widget.controller.aiConfig;
    final current = _resolveEditingProvider(ai);
    if (current.models.any((m) => m.id == rawId)) {
      if (toastCtx.mounted) {
        AetherToastManager.of(toastCtx).show(
          '模型 $rawId 已在当前供应商列表中',
          tone: AetherFeedbackTone.info,
        );
      }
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
    if (toastCtx.mounted) {
      AetherToastManager.of(toastCtx).show(
        '已添加模型 $rawId',
        tone: AetherFeedbackTone.success,
      );
    }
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
        AetherToastManager.of(toastCtx).show(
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
        AetherToastManager.of(toastCtx).show(
          msg,
          tone: AetherFeedbackTone.danger,
        );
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
        AetherToastManager.of(toastCtx).show(
          msg,
          tone: AetherFeedbackTone.success,
        );
      }
    } catch (error) {
      if (!mounted) return;
      final msg = error.toString();
      setState(() {
        _aiTestSuccess = false;
        _aiTestResult = msg;
      });
      if (toastCtx.mounted) {
        AetherToastManager.of(toastCtx).show(
          msg,
          tone: AetherFeedbackTone.danger,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _testingAi = false);
      }
    }
  }

  void _handleClose() {
    if (widget.onClose != null) {
      widget.onClose!();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  Color _mutedPositiveColor(bool isDark) =>
      isDark ? const Color(0xFF34D399) : const Color(0xFF047857);

  Color _mutedDangerColor(bool isDark) =>
      isDark ? const Color(0xFFF87171) : const Color(0xFFBE123C);

  AetherTone? _navStatusDotTone(
    SettingsCategory category,
    MindMapController ctrl,
  ) {
    switch (category) {
      case SettingsCategory.aiModel:
        return ctrl.isAiConfigured ? AetherTone.success : null;
      case SettingsCategory.localMcp:
        return switch (ctrl.mcpServerState) {
          HarnessServerState.running => AetherTone.success,
          HarnessServerState.error => AetherTone.danger,
          _ => null,
        };
      case SettingsCategory.cloudSync:
        if (ctrl.hasPendingSyncConflict) return AetherTone.danger;
        return (ctrl.githubSyncConfig.enabled &&
                ctrl.githubSyncConfig.isConfigured)
            ? AetherTone.success
            : null;
      default:
        return null;
    }
  }

  /// 纯中性灰阶：保留原深/浅主题极性，仅靠克制明度差拉开 L0 / L1 / L2 层级。
  Color _canvasBg(AetherColorPalette colors, bool isDark) =>
      isDark ? colors.surface : colors.surfaceContainerLow;

  Color _chromeBg(AetherColorPalette colors, bool isDark) =>
      isDark ? colors.surfaceContainerLow : colors.surface;

  Color _insetBg(AetherColorPalette colors, bool isDark) =>
      isDark ? colors.surfaceContainerHigh : colors.surfaceContainerLow;

  Color _hairlineColor(ColorScheme scheme, bool isDark) =>
      scheme.onSurface.withValues(alpha: isDark ? 0.06 : 0.07);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final colors = AetherTheme.colorsOf(context);
        final isTouch =
            AetherTheme.metricsOf(context).density == AetherDensity.touch;
        final scheme = colors.scheme;
        final isDark = scheme.brightness == Brightness.dark;
        final hairline = _hairlineColor(scheme, isDark);
        final visibleNavItems = _visibleNavItems(ctrl);
        final effectiveCategory = _normalizeCategory(_selectedCategory, ctrl);
        final activeNav = visibleNavItems.firstWhere(
          (item) => item.category == effectiveCategory,
          orElse: () => visibleNavItems.first,
        );

        return Material(
          color: _canvasBg(colors, isDark),
          child: Column(
            children: [
              // 顶部浮层标题栏（56px，统一 8px 栅格与极弱中性底线）
              LayoutBuilder(
                builder: (context, headerConstraints) {
                  final narrowHeader =
                      headerConstraints.maxWidth < (isTouch ? 480 : 420);
                  return Container(
                    height: 56,
                    padding: EdgeInsets.symmetric(
                      horizontal: narrowHeader ? 12 : 16,
                    ),
                    decoration: BoxDecoration(
                      color: _chromeBg(colors, isDark),
                      border: Border(bottom: BorderSide(color: hairline)),
                    ),
                    child: Row(
                      children: [
                        AetherIcon(
                          AetherIcons.settings,
                          size: 16,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '偏好设置',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.15,
                              color: colors.onSurface,
                            ),
                          ),
                        ),
                        Builder(
                          builder: (toastCtx) {
                            void handleReset() {
                              ctrl.resetAppearanceSettings();
                              AetherToastManager.of(toastCtx).show(
                                '已恢复默认外观设置',
                                tone: AetherFeedbackTone.info,
                              );
                            }

                            if (narrowHeader) {
                              return ExMindTooltip(
                                message: '恢复默认外观',
                                child: AetherIconButton(
                                  icon: AetherIcons.restartAlt,
                                  semanticLabel: '恢复默认外观',
                                  size: AetherControlSize.small,
                                  onPressed: handleReset,
                                ),
                              );
                            }
                            return AetherButton(
                              label: '恢复默认',
                              leadingIcon: AetherIcons.restartAlt,
                              variant: AetherButtonVariant.text,
                              tone: AetherTone.neutral,
                              size: AetherControlSize.small,
                              onPressed: handleReset,
                            );
                          },
                        ),
                        SizedBox(width: narrowHeader ? 4 : 8),
                        ExMindTooltip(
                          message: '关闭 (Esc)',
                          child: AetherIconButton(
                            key: const ValueKey('close_settings_overlay_btn'),
                            icon: AetherIcons.close,
                            semanticLabel: '返回工作台',
                            size: AetherControlSize.small,
                            onPressed: _handleClose,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
              // 主体响应式布局：桌面端 >= 560px（触控态 >= 600px）保持左导航+右内容两栏；窄屏切为顶部横向分类胶囊栏 + 全宽内容区
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isMobileSingleCol =
                        constraints.maxWidth < (isTouch ? 600.0 : 560.0);
                    final navWidth = constraints.maxWidth >= 720
                        ? 200.0
                        : (constraints.maxWidth >= 560 ? 168.0 : 144.0);
                    final contentWidth = isMobileSingleCol
                        ? constraints.maxWidth
                        : constraints.maxWidth - navWidth;
                    final compactContent =
                        contentWidth < (isTouch ? 520.0 : 472.0);
                    final mobileStacked =
                        contentWidth < (isTouch ? 480.0 : 430.0);

                    final contentScroll = SingleChildScrollView(
                      key: const ValueKey('settings_content_scroll'),
                      controller: _contentScrollController,
                      padding: EdgeInsets.all(
                        isMobileSingleCol ? 12 : (compactContent ? 16 : 24),
                      ),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxWidth: 640,
                          ),
                          child: AnimatedSwitcher(
                            duration:
                                AetherTheme.motionOf(context).reduceMotion
                                    ? Duration.zero
                                    : const Duration(milliseconds: 140),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            child: KeyedSubtree(
                              key: ValueKey(effectiveCategory),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _buildCategoryHeader(
                                    activeNav,
                                    ctrl,
                                    colors,
                                    isDark,
                                  ),
                                  const SizedBox(height: 16),
                                  switch (effectiveCategory) {
                                    SettingsCategory.appearance =>
                                      _buildAppearanceSection(
                                        ctrl,
                                        colors,
                                        isDark: isDark,
                                        compact: compactContent,
                                        mobileStacked: mobileStacked,
                                      ),
                                    SettingsCategory.surface =>
                                      _buildSurfaceSection(
                                        ctrl,
                                        colors,
                                        isDark: isDark,
                                        compact: compactContent,
                                        mobileStacked: mobileStacked,
                                      ),
                                    SettingsCategory.aiModel =>
                                      _buildAiModelSection(
                                        ctrl,
                                        colors,
                                        isDark: isDark,
                                        compact: compactContent,
                                      ),
                                    SettingsCategory.localMcp =>
                                      _buildLocalMcpSection(
                                        ctrl,
                                        colors,
                                        isDark: isDark,
                                        compact: compactContent,
                                        isTouch: isTouch,
                                      ),
                                    SettingsCategory.cloudSync =>
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.stretch,
                                        children: [
                                          _buildCloudSyncSection(
                                            ctrl,
                                            colors,
                                            isDark: isDark,
                                            compact: compactContent,
                                          ),
                                          const SizedBox(height: 16),
                                          _buildBackupSection(),
                                        ],
                                      ),
                                  },
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );

                    if (isMobileSingleCol) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildMobileCategoryBar(
                            items: visibleNavItems,
                            selectedCategory: effectiveCategory,
                            ctrl: ctrl,
                            colors: colors,
                            scheme: scheme,
                            isDark: isDark,
                            isTouch: isTouch,
                            hairline: hairline,
                          ),
                          Expanded(child: contentScroll),
                        ],
                      );
                    }

                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // 左栏：按设置类型分组的分类导航列表
                        Container(
                          key: const ValueKey('settings_category_sidebar'),
                          width: navWidth,
                          decoration: BoxDecoration(
                            color: _chromeBg(colors, isDark),
                            border: Border(right: BorderSide(color: hairline)),
                          ),
                          child: ListView(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 12,
                            ),
                            children: _buildGroupedNavWidgets(
                              items: visibleNavItems,
                              selectedCategory: effectiveCategory,
                              ctrl: ctrl,
                              scheme: scheme,
                            ),
                          ),
                        ),
                        // 右栏：当前选中分类的设置内容区
                        Expanded(child: contentScroll),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildMobileCategoryBar({
    required List<_SettingsNavItem> items,
    required SettingsCategory selectedCategory,
    required MindMapController ctrl,
    required AetherColorPalette colors,
    required ColorScheme scheme,
    required bool isDark,
    required bool isTouch,
    required Color hairline,
  }) {
    return Container(
      key: const ValueKey('settings_mobile_category_bar'),
      height: isTouch ? 54 : 48,
      decoration: BoxDecoration(
        color: _chromeBg(colors, isDark),
        border: Border(bottom: BorderSide(color: hairline)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              _buildMobileNavPill(
                item: items[i],
                selectedCategory: selectedCategory,
                ctrl: ctrl,
                colors: colors,
                scheme: scheme,
                isDark: isDark,
                isTouch: isTouch,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildMobileNavPill({
    required _SettingsNavItem item,
    required SettingsCategory selectedCategory,
    required MindMapController ctrl,
    required AetherColorPalette colors,
    required ColorScheme scheme,
    required bool isDark,
    required bool isTouch,
  }) {
    final selected = selectedCategory == item.category;
    final statusTone = _navStatusDotTone(item.category, ctrl);
    final bg = selected
        ? colors.primaryContainer
        : scheme.onSurface.withValues(alpha: isDark ? 0.06 : 0.045);
    final borderColor = selected
        ? scheme.primary.withValues(alpha: isDark ? 0.45 : 0.35)
        : scheme.onSurface.withValues(alpha: isDark ? 0.10 : 0.08);
    final fg = selected ? colors.onPrimaryContainer : colors.onSurfaceVariant;
    final pillHeight = isTouch ? 38.0 : 32.0;

    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      child: Material(
        key: ValueKey(item.keyName),
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(pillHeight / 2),
          onTap: () => _selectCategory(item.category),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            height: pillHeight,
            padding: EdgeInsets.symmetric(horizontal: isTouch ? 13 : 11),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(pillHeight / 2),
              border: Border.all(color: borderColor),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AetherIcon(
                  item.icon,
                  size: isTouch ? 15 : 14,
                  color: selected ? scheme.primary : fg,
                ),
                const SizedBox(width: 6),
                Text(
                  item.label,
                  style: TextStyle(
                    fontSize: isTouch ? 13 : 12.5,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected
                        ? colors.onPrimaryContainer
                        : colors.onSurface,
                  ),
                ),
                if (statusTone != null) ...[
                  const SizedBox(width: 6),
                  AetherBadge(
                    dot: true,
                    tone: statusTone,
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

  List<Widget> _buildGroupedNavWidgets({
    required List<_SettingsNavItem> items,
    required SettingsCategory selectedCategory,
    required MindMapController ctrl,
    required ColorScheme scheme,
  }) {
    final widgets = <Widget>[];
    String? lastGroup;

    for (final item in items) {
      if (item.group != lastGroup) {
        if (lastGroup != null) {
          widgets.add(const SizedBox(height: 16));
        }
        widgets.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 8, 6),
            child: Text(
              item.group,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                letterSpacing: 0.3,
                color: scheme.onSurfaceVariant.withValues(alpha: 0.72),
              ),
            ),
          ),
        );
        lastGroup = item.group;
      }

      final selected = selectedCategory == item.category;
      final statusTone = _navStatusDotTone(item.category, ctrl);

      widgets.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: AetherListItem(
            key: ValueKey(item.keyName),
            title: item.label,
            selected: selected,
            leading: AetherIcon(
              item.icon,
              size: 16,
              color: selected
                  ? scheme.primary
                  : scheme.onSurfaceVariant.withValues(alpha: 0.85),
            ),
            trailing: statusTone == null
                ? null
                : AetherBadge(
                    dot: true,
                    tone: statusTone,
                    bordered: false,
                  ),
            onPressed: () => _selectCategory(item.category),
          ),
        ),
      );
    }

    return widgets;
  }

  Widget _buildStatusPill({
    required String label,
    required Color dotColor,
    required Color textColor,
    required Color backgroundColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: dotColor,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: textColor,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryHeader(
    _SettingsNavItem item,
    MindMapController ctrl,
    AetherColorPalette colors,
    bool isDark,
  ) {
    final positive = _mutedPositiveColor(isDark);
    final danger = _mutedDangerColor(isDark);
    final neutralBg =
        colors.scheme.onSurface.withValues(alpha: isDark ? 0.08 : 0.06);

    Widget? badge;
    if (item.category == SettingsCategory.aiModel) {
      final ready = ctrl.isAiConfigured;
      badge = _buildStatusPill(
        label: ready ? '已配置' : '未配置密钥',
        dotColor: ready ? positive : colors.onSurfaceVariant,
        textColor: ready ? positive : colors.onSurfaceVariant,
        backgroundColor:
            ready ? positive.withValues(alpha: isDark ? 0.14 : 0.10) : neutralBg,
      );
    } else if (item.category == SettingsCategory.localMcp) {
      final state = ctrl.mcpServerState;
      final label = switch (state) {
        HarnessServerState.running => '运行中 :${ctrl.mcpActivePort}',
        HarnessServerState.error => '端口异常',
        HarnessServerState.unsupported => '网页只读',
        HarnessServerState.stopped => '已停止',
      };
      final toneColor = switch (state) {
        HarnessServerState.running => positive,
        HarnessServerState.error => danger,
        _ => colors.onSurfaceVariant,
      };
      final bgColor = switch (state) {
        HarnessServerState.running =>
          positive.withValues(alpha: isDark ? 0.14 : 0.10),
        HarnessServerState.error =>
          danger.withValues(alpha: isDark ? 0.14 : 0.10),
        _ => neutralBg,
      };
      badge = _buildStatusPill(
        label: label,
        dotColor: toneColor,
        textColor: toneColor,
        backgroundColor: bgColor,
      );
    } else if (item.category == SettingsCategory.cloudSync) {
      final hasConflict = ctrl.hasPendingSyncConflict;
      final ready = ctrl.githubSyncConfig.enabled &&
          ctrl.githubSyncConfig.isConfigured;
      badge = _buildStatusPill(
        label: hasConflict ? '存在冲突' : (ready ? '已启用' : '未启用'),
        dotColor: hasConflict
            ? danger
            : (ready ? positive : colors.onSurfaceVariant),
        textColor: hasConflict
            ? danger
            : (ready ? positive : colors.onSurfaceVariant),
        backgroundColor: hasConflict
            ? danger.withValues(alpha: isDark ? 0.14 : 0.10)
            : (ready
                ? positive.withValues(alpha: isDark ? 0.14 : 0.10)
                : neutralBg),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 顶部简短面包屑：设置 › 分组 › 当前分类
        Wrap(
          key: const ValueKey('settings_category_breadcrumb'),
          spacing: 4,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '设置',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w400,
                color: colors.onSurfaceVariant.withValues(alpha: 0.72),
              ),
            ),
            AetherIcon(
              AetherIcons.chevronRight,
              size: 13,
              color: colors.onSurfaceVariant.withValues(alpha: 0.44),
            ),
            Text(
              item.group,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w400,
                color: colors.onSurfaceVariant.withValues(alpha: 0.72),
              ),
            ),
            AetherIcon(
              AetherIcons.chevronRight,
              size: 13,
              color: colors.onSurfaceVariant.withValues(alpha: 0.44),
            ),
            Text(
              item.label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: colors.onSurface,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              item.label,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.25,
                color: colors.onSurface,
              ),
            ),
            ?badge,
          ],
        ),
        const SizedBox(height: 4),
        Text(
          item.subtitle,
          style: TextStyle(
            fontSize: 13,
            height: 1.45,
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  /// 统一的 L1 中性卡片容器：基于 AetherCard(outlined) 承载设置区块，统一圆角、描边与光影材质。
  Widget _buildSectionCard({
    Key? key,
    required Widget child,
    EdgeInsetsGeometry padding = const EdgeInsets.all(16),
  }) {
    return AetherCard(
      key: key,
      variant: AetherCardVariant.outlined,
      padding: padding,
      magneticHover: false,
      elevateOnHover: false,
      child: child,
    );
  }

  /// 响应式设置组：桌面端沿用 `AetherSettingGroup` 单行排布；窄屏（< 430px）自动将宽控件下沉到标题下方全宽展示。
  Widget _buildResponsiveSettingGroup({
    required bool stacked,
    required AetherColorPalette colors,
    required List<_ResponsiveSettingItem> items,
  }) {
    if (!stacked) {
      return AetherSettingGroup(
        children: [
          for (final item in items)
            AetherSettingRow(
              key: item.rowKey,
              title: item.title,
              subtitle: item.subtitle,
              icon: item.icon,
              trailing: item.trailing,
            ),
        ],
      );
    }

    return _buildSectionCard(
      padding: const EdgeInsets.all(4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const AetherDivider(insetStart: 12, insetEnd: 12),
            if (items[i].stackOnMobile)
              Padding(
                key: items[i].rowKey,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 11,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (items[i].icon != null) ...[
                          Padding(
                            padding: const EdgeInsets.only(top: 1),
                            child: AetherIcon(
                              items[i].icon,
                              size: 18,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              AetherText(
                                items[i].title,
                                color: colors.onSurface,
                              ),
                              if (items[i].subtitle != null) ...[
                                const SizedBox(height: 2),
                                AetherText(
                                  items[i].subtitle!,
                                  role: AetherTypeRole.bodySmall,
                                  color: colors.onSurfaceVariant,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    items[i].mobileControl ?? items[i].trailing,
                  ],
                ),
              )
            else
              AetherSettingRow(
                key: items[i].rowKey,
                title: items[i].title,
                subtitle: items[i].subtitle,
                icon: items[i].icon,
                trailing: items[i].trailing,
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildSubSectionLabel(String title, AetherColorPalette colors) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: colors.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _buildScaleValueChip({
    required double uiScale,
    required VoidCallback onReset,
  }) {
    final percentText = '${(uiScale * 100).round()}%';
    return ExMindTooltip(
      message: '点击恢复 100%',
      child: AetherButton(
        label: percentText,
        variant: AetherButtonVariant.outlined,
        tone: AetherTone.neutral,
        size: AetherControlSize.small,
        pill: false,
        onPressed: onReset,
      ),
    );
  }

  Widget _buildAppearanceSection(
    MindMapController ctrl,
    AetherColorPalette colors, {
    required bool isDark,
    required bool compact,
    required bool mobileStacked,
  }) {
    final accent = ctrl.accentSeed.toARGB32();
    final themeSegWidth = compact ? 184.0 : 216.0;
    final startupViewWidth = compact ? 172.0 : 196.0;
    final scaleWidth = compact ? 200.0 : 240.0;
    final densityWidth = compact ? 176.0 : 204.0;
    final defaultCanvasComboWidth = compact ? 160.0 : 188.0;
    final wheelModeSegWidth = compact ? 164.0 : 188.0;
    final blankDoubleClickSegWidth = compact ? 228.0 : 264.0;
    final defaultCanvas = ctrl.defaultCanvasStyle;
    final defaultCanvasSummary = <String>[
      defaultCanvas.structure.label,
      NodePalette.schemeById(defaultCanvas.colorSchemeId).name,
      CanvasStyle.globalFontFamilyLabel(defaultCanvas.globalFontFamily),
      if (!defaultCanvas.showGrid) '无网格',
      if (defaultCanvas.compactLayout) '紧凑布局',
    ].join(' · ');

    final defaultStructureControl = AetherComboBox<MapStructure>(
      key: const ValueKey('settings_default_canvas_structure_combo'),
      size: AetherControlSize.small,
      adaptToMobileSheet: true,
      searchHintText: '筛选...',
      items: MapStructure.values,
      value: defaultCanvas.structure,
      labelFor: (st) => st.label,
      onChanged: (v) {
        if (v != null) {
          ctrl.updateDefaultCanvasStyle((c) => c.copyWith(structure: v));
        }
      },
    );
    final defaultSchemeControl = AetherComboBox<String>(
      key: const ValueKey('settings_default_canvas_scheme_combo'),
      size: AetherControlSize.small,
      adaptToMobileSheet: true,
      searchHintText: '筛选...',
      items: [for (final s in NodePalette.colorSchemes) s.id],
      value: NodePalette.schemeById(defaultCanvas.colorSchemeId).id,
      labelFor: (id) => NodePalette.schemeById(id).name,
      onChanged: (v) {
        if (v != null) {
          ctrl.updateDefaultCanvasStyle((c) => c.copyWith(colorSchemeId: v));
        }
      },
    );
    final defaultFontControl = AetherComboBox<String>(
      key: const ValueKey('settings_default_canvas_font_combo'),
      size: AetherControlSize.small,
      adaptToMobileSheet: true,
      searchHintText: '筛选...',
      items: CanvasStyle.globalFontFamilies,
      value: defaultCanvas.globalFontFamily,
      labelFor: CanvasStyle.globalFontFamilyLabel,
      onChanged: (v) {
        if (v != null) {
          ctrl.updateDefaultCanvasStyle((c) => c.copyWith(globalFontFamily: v));
        }
      },
    );

    final themeControl = AetherSegmentedControl<ThemeMode>(
      size: AetherControlSize.small,
      value: ctrl.themeMode,
      onChanged: ctrl.setThemeMode,
      segments: const [
        AetherSegment(value: ThemeMode.light, label: '浅色'),
        AetherSegment(value: ThemeMode.dark, label: '深色'),
        AetherSegment(value: ThemeMode.system, label: '跟随系统'),
      ],
    );
    final startupViewControl = AetherSegmentedControl<StartupViewMode>(
      key: const ValueKey('settings_startup_view_segmented'),
      size: AetherControlSize.small,
      value: ctrl.startupView,
      onChanged: ctrl.setStartupView,
      segments: const [
        AetherSegment(value: StartupViewMode.lastProject, label: '上次项目'),
        AetherSegment(value: StartupViewMode.projectHome, label: '项目主页'),
      ],
    );
    final scaleControl = ValueListenableBuilder<double>(
      valueListenable: ctrl.uiScaleListenable,
      builder: (context, uiScale, _) => Row(
        children: [
          Expanded(
            child: AetherSlider(
              value: uiScale * 100,
              min: 75,
              max: 150,
              divisions: 15,
              defaultValue: 100,
              suffix: '%',
              size: AetherControlSize.small,
              semanticLabel: '界面整体缩放比例',
              onChanged: (v) => ctrl.setUiScale(v / 100.0),
            ),
          ),
          const SizedBox(width: 8),
          _buildScaleValueChip(
            uiScale: uiScale,
            onReset: () => ctrl.setUiScale(1.0),
          ),
        ],
      ),
    );
    final viewportWidth = MediaQuery.sizeOf(context).width;
    final isCompactDensityViewport =
        AppTheme.isCompactDensityViewport(viewportWidth);
    final effectiveDensity = AppTheme.resolveEffectiveDensity(
      ctrl.density,
      viewportWidth: viewportWidth,
    );
    final densityControl = AetherSegmentedControl<AetherDensity>(
      key: const ValueKey('settings_density_segmented_control'),
      size: AetherControlSize.small,
      value: isCompactDensityViewport ? effectiveDensity : ctrl.density,
      onChanged: ctrl.setDensity,
      segments: isCompactDensityViewport
          ? const [
              AetherSegment(value: AetherDensity.compact, label: '紧凑'),
              AetherSegment(value: AetherDensity.touch, label: '舒展'),
            ]
          : const [
              AetherSegment(value: AetherDensity.compact, label: '紧凑'),
              AetherSegment(value: AetherDensity.standard, label: '标准'),
              AetherSegment(value: AetherDensity.touch, label: '舒展'),
            ],
    );
    final wheelModeControl = AetherSegmentedControl<CanvasWheelMode>(
      key: const ValueKey('canvas_wheel_mode_segmented'),
      size: AetherControlSize.small,
      value: ctrl.canvasWheelMode,
      onChanged: ctrl.setCanvasWheelMode,
      segments: const [
        AetherSegment(value: CanvasWheelMode.zoom, label: '缩放画布'),
        AetherSegment(value: CanvasWheelMode.pan, label: '平移画布'),
      ],
    );
    final blankDoubleClickControl =
        AetherSegmentedControl<CanvasBlankDoubleClickAction>(
          key: const ValueKey('canvas_blank_double_click_segmented'),
          size: AetherControlSize.small,
          value: ctrl.canvasBlankDoubleClickAction,
          onChanged: ctrl.setCanvasBlankDoubleClickAction,
          segments: const [
            AetherSegment(
              value: CanvasBlankDoubleClickAction.createFloatingNode,
              label: '自由主题',
            ),
            AetherSegment(
              value: CanvasBlankDoubleClickAction.fitToScreen,
              label: '适应屏幕',
            ),
            AetherSegment(
              value: CanvasBlankDoubleClickAction.none,
              label: '无动作',
            ),
          ],
        );
    final isTouch =
        AetherTheme.metricsOf(context).density == AetherDensity.touch;
    final swatchDim = isTouch ? 32.0 : 24.0;
    final accentSwatches = Wrap(
      spacing: (mobileStacked || isTouch) ? 10 : 8,
      runSpacing: isTouch ? 10 : 8,
      children: [
        for (final preset in AppTheme.accentPresets)
          ExMindTooltip(
            message: preset.name,
            child: GestureDetector(
              onTap: () => ctrl.setAccentSeed(preset.color),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                width: swatchDim,
                height: swatchDim,
                padding: EdgeInsets.all(isTouch ? 3 : 2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: accent == preset.color.toARGB32()
                        ? preset.color
                        : Colors.transparent,
                    width: 1.5,
                  ),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: preset.color,
                    shape: BoxShape.circle,
                  ),
                  child: accent == preset.color.toARGB32()
                      ? Center(
                          child: AetherIcon(
                            AetherIcons.check,
                            size: isTouch ? 14 : 11,
                            color: Colors.white,
                          ),
                        )
                      : null,
                ),
              ),
            ),
          ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildResponsiveSettingGroup(
          stacked: mobileStacked,
          colors: colors,
          items: [
            _ResponsiveSettingItem(
              title: '明暗主题',
              subtitle: '切换浅色、深色或跟随系统外观',
              icon: AetherIcons.contrast,
              trailing: SizedBox(width: themeSegWidth, child: themeControl),
              mobileControl: themeControl,
            ),
            _ResponsiveSettingItem(
              title: '界面整体缩放',
              subtitle: '等比调节窗口界面，点击数值恢复 100%',
              icon: AetherIcons.zoomIn,
              trailing: SizedBox(width: scaleWidth, child: scaleControl),
              mobileControl: scaleControl,
            ),
            _ResponsiveSettingItem(
              title: '界面密度',
              subtitle: isCompactDensityViewport
                  ? '窄屏默认采用舒展触控密度，可按需切换为紧凑'
                  : '调节控件高度与留白紧凑度',
              icon: AetherIcons.densityMedium,
              trailing: SizedBox(width: densityWidth, child: densityControl),
              mobileControl: densityControl,
            ),
            _ResponsiveSettingItem(
              title: '强调色',
              subtitle: '仅用于激活态、主按钮与焦点高亮',
              icon: AetherIcons.palette,
              trailing: accentSwatches,
              mobileControl: accentSwatches,
            ),
            _ResponsiveSettingItem(
              rowKey: const ValueKey('settings_startup_view_row'),
              title: '启动视图',
              subtitle: '选择启动应用时默认进入上次项目或项目主页',
              icon: AetherIcons.home,
              trailing: SizedBox(
                width: startupViewWidth,
                child: startupViewControl,
              ),
              mobileControl: startupViewControl,
            ),
          ],
        ),
        const SizedBox(height: 16),
        AetherExpander(
          key: const ValueKey('settings_default_canvas_expander'),
          title: '新建项目默认画布',
          subtitle: defaultCanvasSummary,
          icon: AetherIcons.accountTree,
          paddingSize: 12,
          expanded: _defaultCanvasExpanded,
          onChanged: (expanded) =>
              setState(() => _defaultCanvasExpanded = expanded),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildResponsiveSettingGroup(
                stacked: mobileStacked,
                colors: colors,
                items: [
                  _ResponsiveSettingItem(
                    rowKey: const ValueKey(
                      'settings_default_canvas_structure_row',
                    ),
                    title: '导图结构',
                    subtitle: '新建项目时默认采用的整体排布结构',
                    icon: AetherIcons.accountTree,
                    trailing: SizedBox(
                      width: defaultCanvasComboWidth,
                      child: defaultStructureControl,
                    ),
                    mobileControl: defaultStructureControl,
                  ),
                  _ResponsiveSettingItem(
                    rowKey: const ValueKey(
                      'settings_default_canvas_scheme_row',
                    ),
                    title: '配色方案',
                    subtitle: '新建项目时默认采用的分支与画布配色',
                    icon: AetherIcons.palette,
                    trailing: SizedBox(
                      width: defaultCanvasComboWidth,
                      child: defaultSchemeControl,
                    ),
                    mobileControl: defaultSchemeControl,
                  ),
                  _ResponsiveSettingItem(
                    rowKey: const ValueKey('settings_default_canvas_font_row'),
                    title: '全局字体',
                    subtitle: '新建项目时默认的节点正文字体风格',
                    icon: AetherIcons.formatSize,
                    trailing: SizedBox(
                      width: defaultCanvasComboWidth,
                      child: defaultFontControl,
                    ),
                    mobileControl: defaultFontControl,
                  ),
                  _ResponsiveSettingItem(
                    rowKey: const ValueKey('settings_default_canvas_grid_row'),
                    title: '点阵网格',
                    subtitle: '新建项目时默认显示画布背景点阵网格',
                    icon: AetherIcons.gridView,
                    stackOnMobile: false,
                    trailing: AetherSwitch(
                      key: const ValueKey(
                        'settings_default_canvas_grid_switch',
                      ),
                      value: defaultCanvas.showGrid,
                      onChanged: (v) => ctrl.updateDefaultCanvasStyle(
                        (c) => c.copyWith(showGrid: v),
                      ),
                    ),
                  ),
                  _ResponsiveSettingItem(
                    rowKey: const ValueKey(
                      'settings_default_canvas_compact_row',
                    ),
                    title: '紧凑型布局',
                    subtitle: '新建项目时默认使用更紧凑的节点间距',
                    icon: AetherIcons.densityMedium,
                    stackOnMobile: false,
                    trailing: AetherSwitch(
                      key: const ValueKey(
                        'settings_default_canvas_compact_switch',
                      ),
                      value: defaultCanvas.compactLayout,
                      onChanged: (v) => ctrl.updateDefaultCanvasStyle(
                        (c) => c.copyWith(compactLayout: v),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: Builder(
                  builder: (toastCtx) => AetherButton(
                    key: const ValueKey(
                      'settings_reset_default_canvas_style_btn',
                    ),
                    label: '恢复默认',
                    leadingIcon: AetherIcons.restartAlt,
                    variant: AetherButtonVariant.text,
                    tone: AetherTone.neutral,
                    size: AetherControlSize.small,
                    onPressed: () {
                      ctrl.resetDefaultCanvasStyle();
                      _showToastIfAvailable(
                        toastCtx,
                        '已恢复新建项目默认画布',
                        tone: AetherFeedbackTone.info,
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _buildSubSectionLabel('键盘与交互', colors),
        _buildResponsiveSettingGroup(
          stacked: mobileStacked,
          colors: colors,
          items: [
            _ResponsiveSettingItem(
              rowKey: const ValueKey('settings_single_char_type_to_edit_row'),
              title: '选中节点直接打字编辑',
              subtitle: '关闭后，在画布按单字符键不会直接覆盖节点标题（仍可按 F2 或双击进入编辑）',
              icon: AetherIcons.keyboard,
              stackOnMobile: false,
              trailing: AetherSwitch(
                key: const ValueKey('single_char_type_to_edit_switch'),
                value: ctrl.singleCharTypeToEditEnabled,
                onChanged: ctrl.setSingleCharTypeToEditEnabled,
              ),
            ),
            _ResponsiveSettingItem(
              rowKey: const ValueKey('settings_canvas_wheel_mode_row'),
              title: '滚轮默认行为',
              subtitle: '平移模式下按住 Ctrl / Command + 滚轮缩放，Shift + 滚轮横向平移',
              icon: AetherIcons.mouse,
              trailing: SizedBox(
                width: wheelModeSegWidth,
                child: wheelModeControl,
              ),
              mobileControl: wheelModeControl,
            ),
            _ResponsiveSettingItem(
              rowKey: const ValueKey('settings_canvas_blank_double_click_row'),
              title: '双击空白画布',
              subtitle: '自定义双击空白画布时的默认动作',
              icon: AetherIcons.touchApp,
              trailing: SizedBox(
                width: blankDoubleClickSegWidth,
                child: blankDoubleClickControl,
              ),
              mobileControl: blankDoubleClickControl,
            ),
          ],
        ),
        const SizedBox(height: 16),
        ListenableBuilder(
          listenable: Listenable.merge(<Listenable>[
            WebUpdateService.instance,
            widget.appUpdateService ?? AppReleaseUpdateService.instance,
          ]),
          builder: (ctx, _) {
            final webUpdater = WebUpdateService.instance;
            final nativeUpdater =
                widget.appUpdateService ?? AppReleaseUpdateService.instance;
            final current = kIsWeb
                ? webUpdater.currentVersion
                : nativeUpdater.currentVersion;
            final webAvailable = webUpdater.availableUpdate;
            final nativeAvailable = nativeUpdater.availableRelease;

            final isNative = !kIsWeb && nativeUpdater.isSupported;
            final pct = (nativeUpdater.downloadProgress * 100).round();
            final channelLabel = nativeUpdater.updateChannel.label;
            final subtitle = webAvailable != null
                ? '发现新版本 ${webAvailable.displayLabel}，点击更新前会自动保存本地更改'
                : (nativeAvailable != null
                    ? (nativeUpdater.isDownloading
                        ? '正在下载${nativeAvailable.isPrerelease ? '测试版' : ''} ${nativeAvailable.displayLabel}（$pct%）'
                        : '发现${nativeAvailable.isPrerelease ? '测试版' : '新'}版本 ${nativeAvailable.displayLabel}，支持一键下载并自动更新')
                    : (kIsWeb
                        ? '当前 ${current.displayLabel} · 自动检测远端版本并无打扰提示'
                        : (nativeUpdater.statusMessage ??
                            '当前 ${current.displayLabel}（${nativeUpdater.platformLabel} · $channelLabel）')));

            final versionActions = Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (nativeAvailable != null && nativeAvailable.isPrerelease)
                  const AetherTag(
                    key: ValueKey('settings_beta_available_tag'),
                    label: '测试版 Beta',
                    tone: AetherTone.warning,
                    size: AetherControlSize.small,
                  ),
                if (nativeAvailable != null && nativeAvailable.notes.isNotEmpty)
                  AetherButton(
                    key: const ValueKey('settings_view_release_notes_btn'),
                    label: '更新日志',
                    variant: AetherButtonVariant.text,
                    tone: AetherTone.neutral,
                    size: AetherControlSize.small,
                    onPressed: () => unawaited(
                      showAppReleaseUpdateDialog(
                        ctx,
                        updater: nativeUpdater,
                        beforeInstall: ctrl.flushSave,
                      ),
                    ),
                  ),
                if (webAvailable != null)
                  AetherButton(
                    key: const ValueKey('settings_apply_update_btn'),
                    label: webUpdater.isApplying ? '更新中...' : '立即更新',
                    leadingIcon: AetherIcons.refresh,
                    variant: AetherButtonVariant.filled,
                    size: AetherControlSize.small,
                    onPressed: webUpdater.isApplying
                        ? null
                        : () => unawaited(
                              webUpdater.applyUpdate(
                                beforeReload: ctrl.flushSave,
                              ),
                            ),
                  )
                else if (nativeAvailable != null)
                  Builder(
                    builder: (toastCtx) => AetherButton(
                      key: const ValueKey('settings_apply_update_btn'),
                      label: nativeUpdater.isDownloading
                          ? '下载 $pct%'
                          : (nativeUpdater.isInstalling
                              ? '安装中...'
                              : (nativeUpdater.isReadyToInstall
                                  ? (nativeUpdater.isWindows
                                      ? '重启安装'
                                      : '安装 APK')
                                  : (nativeAvailable.isPrerelease
                                      ? '下载测试版'
                                      : '下载更新'))),
                      leadingIcon: AetherIcons.download,
                      variant: AetherButtonVariant.filled,
                      size: AetherControlSize.small,
                      onPressed: (nativeUpdater.isDownloading ||
                              nativeUpdater.isInstalling)
                          ? null
                          : () async {
                              final res =
                                  await nativeUpdater.downloadAndInstall(
                                beforeInstall: ctrl.flushSave,
                              );
                              if (!toastCtx.mounted) return;
                              if (!res.started) {
                                AetherToastManager.of(toastCtx).show(
                                  res.message,
                                  tone: AetherFeedbackTone.warning,
                                );
                              }
                            },
                    ),
                  ),
                if (webUpdater.isSupported || isNative)
                  Builder(
                    builder: (toastCtx) => AetherButton(
                      key: const ValueKey('settings_check_update_btn'),
                      label:
                          (webUpdater.isChecking || nativeUpdater.isChecking)
                              ? '检查中...'
                              : '检查更新',
                      variant: AetherButtonVariant.outlined,
                      tone: AetherTone.neutral,
                      size: AetherControlSize.small,
                      onPressed: (webUpdater.isChecking ||
                              nativeUpdater.isChecking ||
                              nativeUpdater.isDownloading)
                          ? null
                          : () async {
                              if (webUpdater.isSupported) {
                                final found = await webUpdater.checkForUpdate(
                                  forceCheckDev: true,
                                );
                                if (!toastCtx.mounted) return;
                                final toast = AetherToastManager.of(toastCtx);
                                if (found &&
                                    webUpdater.availableUpdate != null) {
                                  toast.show(
                                    '发现新版本 ${webUpdater.availableUpdate!.displayLabel}',
                                    tone: AetherFeedbackTone.info,
                                  );
                                } else if (webUpdater.lastError != null) {
                                  toast.show(
                                    webUpdater.lastError!,
                                    tone: AetherFeedbackTone.warning,
                                  );
                                } else {
                                  toast.show(
                                    '已是最新版本（${current.displayLabel}）',
                                    tone: AetherFeedbackTone.success,
                                  );
                                }
                              } else {
                                final found = await nativeUpdater
                                    .checkForUpdate(silent: false);
                                if (!toastCtx.mounted) return;
                                final toast = AetherToastManager.of(toastCtx);
                                if (found &&
                                    nativeUpdater.availableRelease != null) {
                                  final rel = nativeUpdater.availableRelease!;
                                  toast.show(
                                    rel.isPrerelease
                                        ? '发现测试版更新 ${rel.displayLabel}'
                                        : '发现正式版更新 ${rel.displayLabel}',
                                    tone: AetherFeedbackTone.info,
                                  );
                                } else if (nativeUpdater.lastError != null) {
                                  toast.show(
                                    nativeUpdater.lastError!,
                                    tone: AetherFeedbackTone.warning,
                                  );
                                } else {
                                  toast.show(
                                    nativeUpdater.statusMessage ??
                                        '已是最新版本（${current.displayLabel}）',
                                    tone: AetherFeedbackTone.success,
                                  );
                                }
                              }
                            },
                    ),
                  )
                else
                  Text(
                    current.displayLabel,
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.onSurfaceVariant,
                      fontFeatures: const [
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
              ],
            );

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildResponsiveSettingGroup(
                  stacked: mobileStacked,
                  colors: colors,
                  items: [
                    _ResponsiveSettingItem(
                      rowKey: const ValueKey('settings_version_update_row'),
                      title: '应用版本与更新',
                      subtitle: subtitle,
                      icon: AetherIcons.info,
                      trailing: versionActions,
                      mobileControl: versionActions,
                    ),
                    if (!kIsWeb)
                      _ResponsiveSettingItem(
                        rowKey: const ValueKey('settings_beta_channel_row'),
                        title: '接收测试版（Beta）更新',
                        subtitle: nativeUpdater.includeBetaUpdates
                            ? '已开启：检查并接收测试版（Beta）及更高正式版更新，随时可切回正式版'
                            : '默认关闭，仅接收正式版（Stable）更新；开启后可提前体验包含不稳定改动的测试版',
                        icon: AetherIcons.autoAwesome,
                        stackOnMobile: false,
                        trailing: Builder(
                          builder: (toastCtx) => AetherSwitch(
                            key: const ValueKey('settings_beta_channel_switch'),
                            value: nativeUpdater.includeBetaUpdates,
                            onChanged: nativeUpdater.isInstalling
                                ? null
                                : (enabled) async {
                                    await nativeUpdater.setIncludeBetaUpdates(
                                      enabled,
                                      recheck: isNative,
                                    );
                                    if (!toastCtx.mounted) return;
                                    try {
                                      AetherToastManager.of(toastCtx).show(
                                        enabled
                                            ? '已切换至测试版（Beta）更新通道'
                                            : (nativeUpdater
                                                    .isCurrentVersionPrerelease
                                                ? '已切回正式版通道；不支持自动降级，将等待不低于当前版本的正式版发布'
                                                : '已切回正式版（Stable）更新通道'),
                                        tone: AetherFeedbackTone.info,
                                      );
                                    } catch (_) {
                                      // 允许无 Toast 宿主的单测环境安全忽略提示
                                    }
                                  },
                          ),
                        ),
                      ),
                    _ResponsiveSettingItem(
                      rowKey: const ValueKey('settings_telemetry_row'),
                      title: '匿名版本统计与崩溃日志',
                      subtitle:
                          '仅上报版本号、系统平台与脱敏报错堆栈，不含任何导图内容与个人账号信息，可随时关闭',
                      icon: AetherIcons.shield,
                      stackOnMobile: false,
                      trailing: ListenableBuilder(
                        listenable: TelemetryService.instance,
                        builder: (context, _) => AetherSwitch(
                          key: const ValueKey('settings_telemetry_switch'),
                          value: TelemetryService.instance.enabled,
                          onChanged: (v) =>
                              unawaited(TelemetryService.instance.setEnabled(v)),
                        ),
                      ),
                    ),
                    if (kIsWeb || ctrl.usesEphemeralCredentialStore)
                      _ResponsiveSettingItem(
                        rowKey: const ValueKey(
                          'settings_web_ephemeral_credentials_row',
                        ),
                        title: '仅在当前标签页保留敏感凭证（安全模式）',
                        subtitle: ctrl.webEphemeralCredentials
                            ? '已开启：AI Key、GitHub Token 与分享撤销令牌仅存于 sessionStorage，关闭标签页后自动清除'
                            : '默认关闭：凭证保留在浏览器本地存储，关闭标签页后仍维持登录态与 72 小时分享管理权限；公共设备建议开启',
                        icon: AetherIcons.lock,
                        stackOnMobile: false,
                        trailing: Builder(
                          builder: (toastCtx) => AetherSwitch(
                            key: const ValueKey(
                              'settings_web_ephemeral_credentials_switch',
                            ),
                            value: ctrl.webEphemeralCredentials,
                            onChanged: (enabled) {
                              ctrl.setWebEphemeralCredentials(enabled);
                              if (!toastCtx.mounted) return;
                              try {
                                AetherToastManager.of(toastCtx).show(
                                  enabled
                                      ? '已开启仅当前标签页保留凭证：关闭标签页后将自动登出并清除本地密钥'
                                      : '已切回跨标签页保留凭证：重新打开标签页将保持登录态',
                                  tone: AetherFeedbackTone.info,
                                );
                              } catch (_) {
                                // 允许无 Toast 宿主的单测环境安全忽略提示
                              }
                            },
                          ),
                        ),
                      ),
                  ],
                ),
                if ((kIsWeb || ctrl.usesEphemeralCredentialStore) &&
                    ctrl.webEphemeralCredentials)
                  const Padding(
                    padding: EdgeInsets.only(top: 10),
                    child: AetherInlineAlert(
                      key: ValueKey('settings_web_ephemeral_notice'),
                      tone: AetherFeedbackTone.info,
                      title: '当前标签页会话存储模式已开启',
                      message:
                          '关闭此浏览器标签页后，AI API Key、GitHub 登录凭证以及已创建分享链接的撤销令牌将被浏览器自动清除，下次访问需重新登录或填写。',
                    ),
                  ),
                if (ctrl.credentialStorageWarning != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: AetherInlineAlert(
                      key: const ValueKey('settings_credential_warning_alert'),
                      tone: AetherFeedbackTone.warning,
                      title: '安全存储写入受限',
                      message: ctrl.credentialStorageWarning!,
                    ),
                  ),
                if (!kIsWeb && nativeUpdater.includeBetaUpdates)
                  const Padding(
                    padding: EdgeInsets.only(top: 10),
                    child: AetherInlineAlert(
                      key: ValueKey('settings_beta_warning_alert'),
                      tone: AetherFeedbackTone.warning,
                      title: '测试版通道风险与切换说明',
                      message:
                          '测试版（Beta）包含尚在验证中的新特性与调整，可能存在不稳定或交互变更。随时可关闭上方开关切回正式版通道；程序不支持从测试版自动降级到旧正式版，切回后将在发布版本号不低于当前测试版的正式版时自动过渡。',
                    ),
                  )
                else if (!kIsWeb &&
                    !nativeUpdater.includeBetaUpdates &&
                    nativeUpdater.isCurrentVersionPrerelease)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: AetherInlineAlert(
                      key: const ValueKey('settings_beta_downgrade_notice'),
                      tone: AetherFeedbackTone.info,
                      title:
                          '当前安装版本为测试版（v${nativeUpdater.currentVersion.version}）',
                      message:
                          '已切回正式版（Stable）更新通道。当前更新机制不支持从测试版自动回退到旧版本正式版，将在后续发布版本号不低于当前测试版的正式版后自动推送升级。',
                    ),
                  ),
                if (nativeUpdater.lastError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: AetherInlineAlert(
                      tone: AetherFeedbackTone.danger,
                      message: nativeUpdater.lastError!,
                    ),
                  ),
                if (nativeUpdater.isDownloading)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: AetherProgressBar(
                      value: nativeUpdater.totalBytes > 0
                          ? nativeUpdater.downloadProgress
                          : null,
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildSurfaceSection(
    MindMapController ctrl,
    AetherColorPalette colors, {
    required bool isDark,
    required bool compact,
    required bool mobileStacked,
  }) {
    final styleWidth = compact ? 204.0 : 256.0;
    final styleControl = AetherSegmentedControl<SurfaceStyle>(
      key: const ValueKey('surface_style_selector'),
      size: AetherControlSize.small,
      dynamicLift: true,
      value: ctrl.surfaceStyle,
      onChanged: ctrl.setSurfaceStyle,
      segments: const [
        AetherSegment(value: SurfaceStyle.flat, label: '纯平'),
        AetherSegment(value: SurfaceStyle.subtle, label: '轻柔'),
        AetherSegment(value: SurfaceStyle.standard, label: '标准'),
        AetherSegment(value: SurfaceStyle.expressive, label: '灵动'),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildResponsiveSettingGroup(
          stacked: mobileStacked,
          colors: colors,
          items: [
            _ResponsiveSettingItem(
              title: '表面光影风格',
              subtitle: '统一控制按钮、滑块与开关的立体光影与层次表现，选择纯平可关闭立体光影',
              icon: AetherIcons.layers,
              trailing: SizedBox(width: styleWidth, child: styleControl),
              mobileControl: styleControl,
            ),
            if (ctrl.surfaceStyle != SurfaceStyle.flat)
              _ResponsiveSettingItem(
                title: '阻尼与弹性手感',
                subtitle: '拖动开关和分段滑块时启用档位吸附回弹',
                icon: AetherIcons.touchApp,
                stackOnMobile: false,
                trailing: AetherSwitch(
                  key: const ValueKey('tactile_motion_switch'),
                  value: ctrl.tactileMotionEnabled,
                  onChanged: ctrl.setTactileMotionEnabled,
                ),
              ),
            _ResponsiveSettingItem(
              title: 'AI 画布协作动效',
              subtitle: 'AI 生成拆解或外部 Agent 编辑画布时展示潮汐生长脉冲与协作提示',
              icon: AetherIcons.autoAwesome,
              stackOnMobile: false,
              trailing: AetherSwitch(
                key: const ValueKey('ai_canvas_effects_switch'),
                value: ctrl.aiCanvasEffectsEnabled,
                onChanged: ctrl.setAiCanvasEffectsEnabled,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildFieldLabel(String text, AetherColorPalette colors) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: colors.onSurfaceVariant,
      ),
    );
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
          tone: model.supportsVision ? AetherTone.secondary : AetherTone.neutral,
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
        color: _insetBg(colors, isDark),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isActive
              ? scheme.primary.withValues(alpha: isDark ? 0.36 : 0.28)
              : _hairlineColor(scheme, isDark),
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

  Widget _buildAiModelSection(
    MindMapController ctrl,
    AetherColorPalette colors, {
    required bool isDark,
    required bool compact,
  }) {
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
        _buildFieldLabel('供应商名称', colors),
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
        _buildFieldLabel('接口地址 (Base URL)', colors),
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
        _buildFieldLabel('API 密钥 (API Key)', colors),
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
        _buildFieldLabel('模型名称 (Model)', colors),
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
          _buildSectionCard(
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
                      _buildFieldLabel('思考强度（Reasoning Effort）', colors),
                      reasoningControl,
                    ],
                  )
                else
                  Row(
                    children: [
                      Expanded(
                        child: _buildFieldLabel(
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
          _buildSectionCard(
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
                    _buildFieldLabel('一键填充常用服务商预设', colors),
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
                        _buildFieldLabel(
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
                          color: _insetBg(colors, isDark),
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

          // 3. 生成与上下文偏好卡片
          _buildSectionCard(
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
                    _buildFieldLabel('发散程度', colors),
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
                    _buildFieldLabel('自定义系统指令（可选）', colors),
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
        ],
      ),
    );
  }

  Widget _buildLocalMcpSection(
    MindMapController ctrl,
    AetherColorPalette colors, {
    required bool isDark,
    required bool compact,
    required bool isTouch,
  }) {
    return Builder(
      builder: (toastCtx) {
        final snippet = switch (_mcpConfigTab) {
          1 => ExMindMcpProtocol.buildCodexTomlConfig(ctrl.mcpEndpointUrl),
          2 => ExMindMcpProtocol.buildHookCurlSnippet(
              ctrl.hookBaseUrl,
              nodeId: ctrl.selectedNodeId,
            ),
          3 => ExMindMcpProtocol.buildAgentRulesSnippet(ctrl.mcpEndpointUrl),
          _ => ExMindMcpProtocol.buildMcpClientConfigJson(
              ctrl.mcpEndpointUrl,
            ),
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (ctrl.supportsLocalMcpServer) ...[
              _buildSectionCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 12,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 2,
                            children: [
                              Text(
                                '启用本地 MCP / Hook 服务',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w500,
                                  color: colors.onSurface,
                                ),
                              ),
                              Text(
                                '仅监听 127.0.0.1 本机地址，供本地工具回传状态与清单',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 16),
                        AetherSwitch(
                          value: ctrl.mcpServerEnabled,
                          onChanged: (v) =>
                              unawaited(ctrl.setMcpServerEnabled(v)),
                        ),
                      ],
                    ),
                    const AetherDivider(),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: 144,
                          child: AetherTextField(
                            controller: _mcpPortField,
                            hintText: '47831',
                            prefix: '端口 ',
                            size: AetherControlSize.small,
                            keyboardType: TextInputType.number,
                            textInputAction: TextInputAction.done,
                            scrollPadding: const EdgeInsets.only(bottom: 96),
                            tabularFigures: true,
                            onSubmitted: (_) =>
                                unawaited(_applyMcpPort(toastCtx)),
                          ),
                        ),
                        AetherButton(
                          label: '应用并重启',
                          leadingIcon: AetherIcons.refresh,
                          variant: AetherButtonVariant.outlined,
                          tone: AetherTone.neutral,
                          size: AetherControlSize.small,
                          onPressed: () => unawaited(_applyMcpPort(toastCtx)),
                        ),
                        Text(
                          ctrl.mcpEndpointUrl,
                          style: TextStyle(
                            fontSize: 12,
                            fontFamilyFallback: _monoFontFallback,
                            color: colors.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    if (ctrl.mcpServerError != null)
                      AetherInlineAlert(
                        tone: AetherFeedbackTone.danger,
                        message: ctrl.mcpServerError!,
                      ),
                  ],
                ),
              ),
              if (DesktopTrayService.instance.isSupported) ...[
                const SizedBox(height: 12),
                ListenableBuilder(
                  listenable: DesktopTrayService.instance,
                  builder: (trayCtx, _) {
                    final tray = DesktopTrayService.instance;
                    final memBytes = tray.lastMemoryUsageBytes;
                    final memLabel = memBytes != null && memBytes > 0
                        ? '当前内存：${(memBytes / (1024 * 1024)).toStringAsFixed(1)} MB'
                        : '当前内存：--';
                    return _buildSectionCard(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 12,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: 2,
                                  children: [
                                    Text(
                                      '关闭窗口时最小化到托盘保活',
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w500,
                                        color: colors.onSurface,
                                      ),
                                    ),
                                    Text(
                                      '关闭后卸载画布并释放缓存，本地 MCP 保持运行以便 AI 随时操作',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: colors.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 16),
                              AetherSwitch(
                                key: const ValueKey(
                                  'settings_tray_keep_alive_switch',
                                ),
                                value: ctrl.trayKeepAliveEnabled,
                                onChanged: ctrl.setTrayKeepAliveEnabled,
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
                                      '开机静默自启到系统托盘',
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w500,
                                        color: colors.onSurface,
                                      ),
                                    ),
                                    Text(
                                      '登录 Windows 后以 --background 静默启动，不弹出主窗口直接保活 MCP',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: colors.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 16),
                              AetherSwitch(
                                key: const ValueKey(
                                  'settings_launch_at_startup_switch',
                                ),
                                value: tray.launchAtStartup,
                                onChanged: (enabled) async {
                                  final ok =
                                      await tray.setLaunchAtStartup(enabled);
                                  if (!toastCtx.mounted) return;
                                  if (!ok) {
                                    AetherToastManager.of(toastCtx).show(
                                      '更新开机启动项失败，请检查系统权限',
                                      tone: AetherFeedbackTone.danger,
                                    );
                                  }
                                },
                              ),
                            ],
                          ),
                          const AetherDivider(),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              AetherBadge(
                                label: memLabel,
                                tone: AetherTone.neutral,
                              ),
                              AetherButton(
                                key: const ValueKey(
                                  'settings_minimize_to_tray_now_btn',
                                ),
                                label: '立即退入托盘保活',
                                leadingIcon: AetherIcons.minimize,
                                variant: AetherButtonVariant.outlined,
                                tone: AetherTone.neutral,
                                size: AetherControlSize.small,
                                onPressed: () => unawaited(
                                  tray.enterHeadlessTrayMode(
                                    ctrl,
                                    hideNativeWindow: true,
                                  ),
                                ),
                              ),
                              AetherButton(
                                key: const ValueKey('settings_quit_app_btn'),
                                label: '彻底退出应用',
                                variant: AetherButtonVariant.text,
                                tone: AetherTone.danger,
                                size: AetherControlSize.small,
                                onPressed: () =>
                                    unawaited(tray.quitApplication(ctrl)),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
              const SizedBox(height: 12),
              HarnessSelfSetupCard(
                controller: ctrl,
                keyPrefix: 'settings',
                cardKey: const ValueKey('settings_harness_self_setup_card'),
              ),
              const SizedBox(height: 10),
              _buildSubSectionLabel('手动接入配置片段', colors),
              _buildSectionCard(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 10,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: AetherSegmentedControl<int>(
                        size: AetherControlSize.small,
                        value: _mcpConfigTab,
                        onChanged: (v) => setState(() => _mcpConfigTab = v),
                        segments: [
                          const AetherSegment(value: 0, label: 'MCP'),
                          const AetherSegment(value: 1, label: 'Codex'),
                          const AetherSegment(value: 2, label: 'Hook'),
                          AetherSegment(
                            value: 3,
                            label: (compact && isTouch) ? '规则' : 'Agent 规则',
                          ),
                        ],
                      ),
                    ),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: _insetBg(colors, isDark),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: SelectableText(
                        snippet,
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.45,
                          fontFamily: _monoFontFallback.first,
                          fontFamilyFallback: _monoFontFallback,
                          color: colors.onSurface,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        AetherButton(
                          label: '复制接入配置',
                          leadingIcon: AetherIcons.contentCopy,
                          variant: AetherButtonVariant.tonal,
                          size: AetherControlSize.small,
                          onPressed: () =>
                              unawaited(_copyMcpSnippet(toastCtx, snippet)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ] else ...[
              const AetherInlineAlert(
                tone: AetherFeedbackTone.info,
                message: '网页端不支持本机监听，仅只读展示桌面端同步的联动快照。',
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildBackupSection() => AetherCard(
        magneticHover: false,
        elevateOnHover: false,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('本地备份与历史快照',
                style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            AetherListItem(
              title: '项目历史快照',
              leading: const AetherIcon(AetherIcons.history),
              onPressed: widget.onOpenProjectHistory,
            ),
            AetherListItem(
              title: '导出整库备份 (.zip)',
              leading: const AetherIcon(AetherIcons.download),
              onPressed: widget.onExportWorkspaceBackup,
            ),
            AetherListItem(
              title: '恢复整库备份 (.zip)',
              leading: const AetherIcon(AetherIcons.upload),
              onPressed: widget.onRestoreWorkspaceBackup,
            ),
          ],
        ),
      );

  Widget _buildCloudSyncSection(
    MindMapController ctrl,
    AetherColorPalette colors, {
    required bool isDark,
    required bool compact,
  }) {
    final gh = ctrl.githubSyncConfig;
    final positive = _mutedPositiveColor(isDark);
    final conflict = ctrl.pendingSyncConflict;

    final ownerField = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildFieldLabel('仓库所有者 (Owner)', colors),
        const SizedBox(height: 6),
        AetherTextField(
          key: const ValueKey('gh_owner_input'),
          controller: _ghOwnerField,
          hintText: '例如 Zsdhak1',
          textInputAction: TextInputAction.next,
          scrollPadding: const EdgeInsets.only(bottom: 96),
          onChanged: (_) => _syncGitHubConfig(),
        ),
      ],
    );
    final repoField = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildFieldLabel('私有仓库名 (Repo)', colors),
        const SizedBox(height: 6),
        AetherTextField(
          key: const ValueKey('gh_repo_input'),
          controller: _ghRepoField,
          hintText: '例如 exmind-vault',
          textInputAction: TextInputAction.next,
          scrollPadding: const EdgeInsets.only(bottom: 96),
          onChanged: (_) => _syncGitHubConfig(),
        ),
      ],
    );
    final branchField = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildFieldLabel('分支 (Branch)', colors),
        const SizedBox(height: 6),
        AetherTextField(
          controller: _ghBranchField,
          hintText: 'main',
          textInputAction: TextInputAction.next,
          scrollPadding: const EdgeInsets.only(bottom: 96),
          onChanged: (_) => _syncGitHubConfig(),
        ),
      ],
    );
    final basePathField = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildFieldLabel('仓库子目录', colors),
        const SizedBox(height: 6),
        AetherTextField(
          controller: _ghBasePathField,
          hintText: 'exmind-data',
          textInputAction: TextInputAction.next,
          scrollPadding: const EdgeInsets.only(bottom: 96),
          onChanged: (_) => _syncGitHubConfig(),
        ),
      ],
    );

    return Builder(
      builder: (toastCtx) => Column(
        key: const ValueKey('settings_section_cloud_sync'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildSectionCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    AetherIcon(
                      gh.hasAccount
                          ? AetherIcons.cloudDone
                          : AetherIcons.accountCircle,
                      size: 18,
                      color: gh.hasAccount ? positive : colors.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            gh.hasAccount
                                ? '已登录 GitHub：@${gh.displayAccountLogin}'
                                : '一键登录 GitHub 并自动创建私有同步库',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: colors.onSurface,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            gh.hasAccount
                                ? '目标仓库：${gh.repoFullName}（分支 ${gh.branch} · ${switch (gh.authMethod) {
                                    'oauth' => 'OAuth 授权',
                                    'gh_cli' => 'GitHub CLI',
                                    _ => 'Access Token',
                                  }}）'
                                : '弹出浏览器登录自己的 GitHub 账号后，程序自动检查并创建私有仓库（默认 exmind-vault）并开始同步',
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    AetherButton(
                      key: const ValueKey('gh_oauth_login_btn'),
                      label: gh.hasAccount
                          ? '重新登录 / 自动配置仓库'
                          : '使用 GitHub 账号登录',
                      leadingIcon: AetherIcons.login,
                      variant: gh.hasAccount
                          ? AetherButtonVariant.outlined
                          : AetherButtonVariant.filled,
                      tone: gh.hasAccount
                          ? AetherTone.neutral
                          : AetherTone.primary,
                      size: AetherControlSize.small,
                      onPressed: () =>
                          unawaited(_openGitHubAuthFromSettings(toastCtx)),
                    ),
                    if (gh.hasAccount &&
                        gh.repoWebUri != null &&
                        GitHubOAuthHelper.instance.supportsSystemBrowser)
                      AetherButton(
                        label: '在浏览器查看仓库',
                        leadingIcon: AetherIcons.openInNew,
                        variant: AetherButtonVariant.text,
                        tone: AetherTone.neutral,
                        size: AetherControlSize.small,
                        onPressed: () => unawaited(
                          GitHubOAuthHelper.instance
                              .openUrlInBrowser(gh.repoWebUri!),
                        ),
                      ),
                    if (gh.hasAccount)
                      AetherButton(
                        key: const ValueKey('gh_sign_out_btn'),
                        label: '退出登录',
                        leadingIcon: AetherIcons.logout,
                        variant: AetherButtonVariant.text,
                        tone: AetherTone.danger,
                        size: AetherControlSize.small,
                        onPressed: () {
                          ctrl.signOutGitHubSync();
                          _refreshGitHubFieldsFromConfig();
                          setState(() {
                            _githubTestResult = null;
                            _ghManualConfigExpanded = true;
                          });
                          AetherToastManager.of(toastCtx).show(
                            '已退出 GitHub 云端同步账号',
                            tone: AetherFeedbackTone.info,
                          );
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          AetherSettingGroup(
            children: [
              AetherSettingRow(
                title: '启用 GitHub 私有库同步',
                subtitle: '所有导图以明文 JSON 同步到你自己的私有仓库，支持多台电脑无缝接力',
                icon: AetherIcons.cloudSync,
                trailing: AetherSwitch(
                  key: const ValueKey('github_sync_enabled_switch'),
                  value: gh.enabled,
                  onChanged: (v) {
                    _syncGitHubConfig();
                    ctrl.updateGitHubSyncConfig(
                      ctrl.githubSyncConfig.copyWith(enabled: v),
                    );
                  },
                ),
              ),
              AetherSettingRow(
                title: '保存后自动防抖推送',
                subtitle: '每次编辑落盘 6 秒后静默合并提交；若检测到远端冲突则暂停并提示',
                icon: AetherIcons.cloudUpload,
                trailing: AetherSwitch(
                  key: const ValueKey('github_sync_auto_push_switch'),
                  value: gh.autoPushOnSave,
                  onChanged: !gh.enabled
                      ? null
                      : (v) {
                          _syncGitHubConfig();
                          ctrl.updateGitHubSyncConfig(
                            ctrl.githubSyncConfig.copyWith(autoPushOnSave: v),
                          );
                        },
                ),
              ),
              AetherSettingRow(
                title: '启动与切回前台时自动拉取',
                subtitle: '打开应用、切换项目或切回前台时静默检查云端更新；本地无未推送改动时自动快进',
                icon: AetherIcons.cloudDownload,
                trailing: AetherSwitch(
                  key: const ValueKey('github_sync_auto_pull_switch'),
                  value: gh.autoPullOnLaunch,
                  onChanged: !gh.enabled
                      ? null
                      : (v) {
                          _syncGitHubConfig();
                          ctrl.updateGitHubSyncConfig(
                            ctrl.githubSyncConfig.copyWith(autoPullOnLaunch: v),
                          );
                        },
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          AetherExpander(
            key: const ValueKey('gh_manual_config_expander'),
            title: '仓库与访问令牌 (PAT)',
            subtitle: (gh.hasAccount && gh.authMethod == 'oauth')
                ? '已通过 OAuth 授权自动配置，展开可手动调整仓库或改用 PAT'
                : '手动填写仓库地址、分支与 Personal Access Token',
            icon: AetherIcons.key,
            paddingSize: 16,
            expanded: _ghManualConfigExpanded,
            onChanged: (expanded) =>
                setState(() => _ghManualConfigExpanded = expanded),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (compact) ...[
                  ownerField,
                  const SizedBox(height: 12),
                  repoField,
                  const SizedBox(height: 12),
                  branchField,
                  const SizedBox(height: 12),
                  basePathField,
                ] else ...[
                  Row(
                    children: [
                      Expanded(child: ownerField),
                      const SizedBox(width: 12),
                      Expanded(child: repoField),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(child: branchField),
                      const SizedBox(width: 12),
                      Expanded(child: basePathField),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                _buildFieldLabel(
                  'Personal Access Token (需具备 Contents 读写权限)',
                  colors,
                ),
                const SizedBox(height: 6),
                AetherTextField(
                  key: const ValueKey('gh_token_input'),
                  controller: _ghTokenField,
                  leadingIcon: AetherIcons.key,
                  hintText: 'github_pat_... 或 ghp_...',
                  password: true,
                  textInputAction: TextInputAction.done,
                  scrollPadding: const EdgeInsets.only(bottom: 96),
                  onChanged: (_) => _syncGitHubConfig(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _buildSectionCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_githubTestResult != null) ...[
                  AetherInlineAlert(
                    tone: _githubTestSuccess
                        ? AetherFeedbackTone.success
                        : AetherFeedbackTone.danger,
                    message: _githubTestResult!,
                  ),
                  const SizedBox(height: 10),
                ],
                ValueListenableBuilder<bool>(
                  valueListenable: ctrl.isSyncingGitHubListenable,
                  builder: (context, isSyncing, _) {
                    final latestGh = ctrl.githubSyncConfig;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (latestGh.lastSyncMessage != null) ...[
                          const SizedBox(height: 8),
                          AetherInlineAlert(
                            tone: AetherFeedbackTone.info,
                            message: '最近同步状态：${latestGh.lastSyncMessage}',
                          ),
                        ],
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            AetherButton(
                              key: const ValueKey('gh_test_btn'),
                              label: _testingGitHub ? '测试中...' : '测试仓库连接',
                              leadingIcon: AetherIcons.sync,
                              variant: AetherButtonVariant.outlined,
                              tone: AetherTone.neutral,
                              size: AetherControlSize.small,
                              onPressed: _testingGitHub
                                  ? null
                                  : () => unawaited(
                                        _runGitHubConnectionTest(toastCtx),
                                      ),
                            ),
                            AetherButton(
                              key: const ValueKey('gh_push_btn'),
                              label: isSyncing ? '同步中...' : '立即推送当前项目',
                              leadingIcon: AetherIcons.cloudUpload,
                              variant: AetherButtonVariant.tonal,
                              size: AetherControlSize.small,
                              onPressed: isSyncing
                                  ? null
                                  : () async {
                                      _syncGitHubConfig();
                                      final res =
                                          await ctrl.pushActiveProjectToGitHub();
                                      if (!toastCtx.mounted) return;
                                      AetherToastManager.of(toastCtx).show(
                                        res.message,
                                        tone: switch (res.outcome) {
                                          GitHubPushOutcome.synced =>
                                            AetherFeedbackTone.success,
                                          GitHubPushOutcome.conflict =>
                                            AetherFeedbackTone.warning,
                                          GitHubPushOutcome.failed =>
                                            AetherFeedbackTone.danger,
                                        },
                                      );
                                    },
                            ),
                            AetherButton(
                              key: const ValueKey('gh_pull_btn'),
                              label: '从 GitHub 拉取全部',
                              leadingIcon: AetherIcons.cloudDownload,
                              variant: AetherButtonVariant.outlined,
                              tone: AetherTone.neutral,
                              size: AetherControlSize.small,
                              onPressed: isSyncing
                                  ? null
                                  : () {
                                      _syncGitHubConfig();
                                      unawaited(
                                        pullGitHubProjectsWithToast(
                                          toastCtx,
                                          ctrl,
                                        ),
                                      );
                                    },
                            ),
                            AetherButton(
                              key: const ValueKey('gh_force_pull_btn'),
                              label: '强制全量拉取',
                              leadingIcon: AetherIcons.refresh,
                              variant: AetherButtonVariant.text,
                              tone: AetherTone.neutral,
                              size: AetherControlSize.small,
                              onPressed: isSyncing
                                  ? null
                                  : () {
                                      _syncGitHubConfig();
                                      unawaited(
                                        pullGitHubProjectsWithToast(
                                          toastCtx,
                                          ctrl,
                                          forceFullPull: true,
                                        ),
                                      );
                                    },
                            ),
                            AetherButton(
                              key: const ValueKey('gh_open_audit_log_btn'),
                              label: ctrl.hasPendingSyncConflict
                                  ? '冲突差异与审计日志'
                                  : '同步审计日志',
                              leadingIcon: ctrl.hasPendingSyncConflict
                                  ? AetherIcons.warning
                                  : AetherIcons.history,
                              variant: AetherButtonVariant.text,
                              tone: ctrl.hasPendingSyncConflict
                                  ? AetherTone.warning
                                  : AetherTone.neutral,
                              size: AetherControlSize.small,
                              onPressed: () => unawaited(
                                showSyncConflictAuditDialog(
                                  toastCtx,
                                  controller: ctrl,
                                  initialTab:
                                      ctrl.hasPendingSyncConflict ? 0 : 1,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
          if (conflict != null) ...[
            const SizedBox(height: 16),
            GitHubSyncConflictBanner(
              controller: ctrl,
              conflict: conflict,
              compact: compact,
            ),
          ],
        ],
      ),
    );
  }

  void _showToastIfAvailable(
    BuildContext context,
    String message, {
    AetherFeedbackTone tone = AetherFeedbackTone.info,
  }) {
    if (!context.mounted) return;
    if (context.findAncestorWidgetOfExactType<AetherToastManager>() == null) {
      return;
    }
    AetherToastManager.of(context).show(message, tone: tone);
  }
}
