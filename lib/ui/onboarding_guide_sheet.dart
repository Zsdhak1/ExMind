import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/harness_bridge_service.dart';
import '../services/harness_prompt_builder.dart';
import '../state/mind_map_controller.dart';
import 'exmind_brand_mark.dart';
import 'exmind_tooltip.dart';
import 'github_auth_dialog.dart';

class _OnboardingStepMeta {
  const _OnboardingStepMeta({
    required this.index,
    required this.shortTitle,
    required this.title,
    required this.subtitle,
    required this.icon,
  });

  final int index;
  final String shortTitle;
  final String title;
  final String subtitle;
  final AetherIconName icon;
}

class _ShortcutItem {
  const _ShortcutItem(this.keys, this.desc);

  final String keys;
  final String desc;
}

/// 首次启动与快速上手引导浮层（适配 WorkbenchCenterOverlay，兼顾桌面宽屏与窄屏滚动）。
///
/// - [onClose]：关闭浮层（右上角关闭按钮、以及点击「跳过引导」或「开始使用 ExMind」完成收尾时调用）。
/// - [onComplete]：用户点击「开始使用 ExMind」或「跳过引导」时触发，用于持久化已完成首次引导标记。
class OnboardingGuideSheet extends StatefulWidget {
  const OnboardingGuideSheet({
    super.key,
    required this.controller,
    required this.onClose,
    this.onComplete,
    this.onOpenGitHubAuth,
    this.onOpenAiSettings,
    this.onOpenMcpSettings,
    this.onStartInteractiveTutorial,
  });

  final MindMapController controller;
  final VoidCallback onClose;
  final VoidCallback? onComplete;
  final VoidCallback? onOpenGitHubAuth;
  final VoidCallback? onOpenAiSettings;
  final VoidCallback? onOpenMcpSettings;
  final VoidCallback? onStartInteractiveTutorial;

  @override
  State<OnboardingGuideSheet> createState() => _OnboardingGuideSheetState();
}

class _OnboardingGuideSheetState extends State<OnboardingGuideSheet> {
  static const List<String> _monoFontFallback = <String>[
    'JetBrains Mono',
    'Cascadia Mono',
    'Geist Mono',
    'Consolas',
    'Roboto Mono',
    'monospace',
  ];

  static const List<_OnboardingStepMeta> _steps = <_OnboardingStepMeta>[
    _OnboardingStepMeta(
      index: 0,
      shortTitle: '画布操作',
      title: '30 秒上手画布操作',
      subtitle: '用键盘像大纲一样高效展开结构，用鼠标自由拖拽、框选与跨分支连线。',
      icon: AetherIcons.keyboard,
    ),
    _OnboardingStepMeta(
      index: 1,
      shortTitle: 'AI 助手',
      title: 'AI 助手快速启用',
      subtitle: '点选常用服务商一键填好接口与模型，粘入密钥即可拆解任务、生成导图与节点对话。',
      icon: AetherIcons.autoAwesome,
    ),
    _OnboardingStepMeta(
      index: 2,
      shortTitle: '本地 Harness',
      title: '一键让本地 AI Harness 自行接入',
      subtitle: '不用手写 JSON 或 TOML —— 选好你的本地 Agent，复制一条提示词发给它即可自动完成配置。',
      icon: AetherIcons.hub,
    ),
    _OnboardingStepMeta(
      index: 3,
      shortTitle: '主页与同步',
      title: '项目主页与云端同步',
      subtitle: '统一管理多张项目导图、沉淀跨项目核心交付物，并可选接入 GitHub 私有库跨设备接力。',
      icon: AetherIcons.cloudDone,
    ),
  ];

  static const List<_ShortcutItem> _editingShortcuts = <_ShortcutItem>[
    _ShortcutItem('Tab', '新建子节点'),
    _ShortcutItem('Enter', '下方新建同级 / 编辑提交'),
    _ShortcutItem('Ctrl + Enter', '节点行内插入换行'),
    _ShortcutItem('双击 / F2', '进入行内编辑'),
  ];

  static const List<_ShortcutItem> _navigationShortcuts = <_ShortcutItem>[
    _ShortcutItem('Ctrl + H', '打开 / 关闭项目主页'),
    _ShortcutItem('右键拖动', '平移无限画布'),
    _ShortcutItem('左键框选', '批量框选多个节点'),
    _ShortcutItem('Ctrl + K', '全局命令面板与搜索'),
  ];

  static const List<_ShortcutItem> _freeformShortcuts = <_ShortcutItem>[
    _ShortcutItem('双击空白画布', '创建独立自由节点'),
    _ShortcutItem('拖连线手柄', '将自由节点挂回父节点'),
    _ShortcutItem('Ctrl + Shift + R', '添加跨分支联系线'),
    _ShortcutItem('Space', '快速勾选 / 取消任务完成'),
  ];

  int _currentStep = 0;
  final ScrollController _scrollController = ScrollController();

  late final TextEditingController _aiBaseUrlField;
  late final TextEditingController _aiApiKeyField;
  late final TextEditingController _aiModelField;
  bool _testingAi = false;
  String? _aiTestResult;
  bool _aiTestSuccess = false;

  HarnessClientKind _selectedHarnessClient = HarnessClientKind.universal;
  bool _copiedHarnessPrompt = false;

  @override
  void initState() {
    super.initState();
    final ai = widget.controller.aiConfig;
    _aiBaseUrlField = TextEditingController(text: ai.baseUrl);
    _aiApiKeyField = TextEditingController(text: ai.apiKey);
    _aiModelField = TextEditingController(text: ai.model);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _aiBaseUrlField.dispose();
    _aiApiKeyField.dispose();
    _aiModelField.dispose();
    super.dispose();
  }

  void _goToStep(int index) {
    final safe = index.clamp(0, _steps.length - 1);
    if (safe == _currentStep) return;
    setState(() => _currentStep = safe);
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  void _finishOnboarding() {
    widget.onComplete?.call();
    widget.onClose();
  }

  void _showToast(
    BuildContext toastCtx,
    String message, {
    AetherFeedbackTone tone = AetherFeedbackTone.info,
  }) {
    if (!toastCtx.mounted) return;
    try {
      AetherToastManager.of(toastCtx).show(message, tone: tone);
    } catch (_) {
      // 允许组件在未包裹 AetherOverlayHost 的独立单测中安全降级。
    }
  }

  void _syncAiConfig() {
    widget.controller.updateAiConfig(
      widget.controller.aiConfig.copyWith(
        baseUrl: _aiBaseUrlField.text,
        apiKey: _aiApiKeyField.text,
        model: _aiModelField.text,
      ),
    );
  }

  void _applyAiPreset(AiProviderPreset preset) {
    _aiBaseUrlField.text = preset.baseUrl;
    _aiModelField.text = preset.defaultModel;
    _syncAiConfig();
    setState(() {
      _aiTestResult = null;
    });
  }

  Future<void> _saveAndTestAi(BuildContext toastCtx) async {
    if (_testingAi) return;
    _syncAiConfig();
    setState(() {
      _testingAi = true;
      _aiTestResult = null;
    });
    try {
      final msg = await widget.controller.testAiConnection();
      if (!mounted) return;
      setState(() {
        _aiTestSuccess = true;
        _aiTestResult = msg;
      });
      if (toastCtx.mounted) {
        _showToast(toastCtx, msg, tone: AetherFeedbackTone.success);
      }
    } catch (error) {
      if (!mounted) return;
      final msg = error.toString();
      setState(() {
        _aiTestSuccess = false;
        _aiTestResult = msg;
      });
      if (toastCtx.mounted) {
        _showToast(toastCtx, msg, tone: AetherFeedbackTone.danger);
      }
    } finally {
      if (mounted) {
        setState(() => _testingAi = false);
      }
    }
  }

  Future<void> _copyHarnessPrompt(
    BuildContext toastCtx,
    String prompt,
  ) async {
    await Clipboard.setData(ClipboardData(text: prompt));
    if (!mounted) return;
    setState(() => _copiedHarnessPrompt = true);
    if (toastCtx.mounted) {
      _showToast(
        toastCtx,
        '已复制 ${_selectedHarnessClient.label} 自接入提示词，直接发送给本地 Agent 即可',
        tone: AetherFeedbackTone.success,
      );
    }
  }

  Future<void> _handleOpenGitHubAuth(BuildContext toastCtx) async {
    if (widget.onOpenGitHubAuth != null) {
      widget.onOpenGitHubAuth!();
      return;
    }
    final summary = await showGitHubAuthDialog(
      context,
      controller: widget.controller,
    );
    if (!mounted || summary == null) return;
    if (toastCtx.mounted) {
      _showToast(
        toastCtx,
        summary.initialSyncMessage,
        tone: AetherFeedbackTone.success,
      );
    }
  }

  Color _mutedPositiveColor(bool isDark) =>
      isDark ? const Color(0xFF34D399) : const Color(0xFF047857);

  Color _canvasBg(AetherColorPalette colors, bool isDark) =>
      isDark ? colors.surface : colors.surfaceContainerLow;

  Color _chromeBg(AetherColorPalette colors, bool isDark) =>
      isDark ? colors.surfaceContainerLow : colors.surface;

  Color _insetBg(AetherColorPalette colors, bool isDark) =>
      isDark ? colors.surfaceContainerHigh : colors.surfaceContainerLow;

  Color _hairlineColor(ColorScheme scheme, bool isDark) =>
      scheme.onSurface.withValues(alpha: isDark ? 0.06 : 0.07);

  bool _isStepReady(int stepIndex, MindMapController ctrl) {
    return switch (stepIndex) {
      1 => ctrl.isAiConfigured,
      2 => ctrl.mcpServerState == HarnessServerState.running,
      3 => ctrl.githubSyncConfig.hasAccount &&
          ctrl.githubSyncConfig.isConfigured,
      _ => false,
    };
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final colors = AetherTheme.colorsOf(context);
        final scheme = colors.scheme;
        final isDark = scheme.brightness == Brightness.dark;
        final hairline = _hairlineColor(scheme, isDark);
        final stepMeta = _steps[_currentStep];
        final reduceMotion = AetherTheme.motionOf(context).reduceMotion;

        return Material(
          key: const ValueKey('onboarding_guide_sheet'),
          color: _canvasBg(colors, isDark),
          child: Column(
            children: [
              // 1. 顶部标题栏（56px）
              Container(
                height: 56,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: _chromeBg(colors, isDark),
                  border: Border(bottom: BorderSide(color: hairline)),
                ),
                child: Row(
                  children: [
                    const ExMindBrandMark(size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              '欢迎使用 ExMind',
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
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.onSurface.withValues(
                                alpha: isDark ? 0.08 : 0.06,
                              ),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '${_currentStep + 1} / ${_steps.length}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: colors.onSurfaceVariant,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    ExMindTooltip(
                      message: '关闭引导 (Esc)',
                      child: AetherIconButton(
                        key: const ValueKey('onboarding_close_btn'),
                        icon: AetherIcons.close,
                        semanticLabel: '关闭快速上手引导',
                        size: AetherControlSize.small,
                        onPressed: widget.onClose,
                      ),
                    ),
                  ],
                ),
              ),
              // 2. 顶部 4 步可点击 Stepper 导航条
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: _chromeBg(colors, isDark),
                  border: Border(bottom: BorderSide(color: hairline)),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final compact = constraints.maxWidth < 560;
                    return Row(
                      children: [
                        for (var i = 0; i < _steps.length; i++) ...[
                          if (i > 0) SizedBox(width: compact ? 6 : 8),
                          Expanded(
                            child: _buildStepPill(
                              meta: _steps[i],
                              selected: i == _currentStep,
                              visited: i < _currentStep,
                              ready: _isStepReady(i, ctrl),
                              compact: compact,
                              colors: colors,
                              isDark: isDark,
                            ),
                          ),
                        ],
                      ],
                    );
                  },
                ),
              ),
              // 3. 中间步骤内容区（自适应滚动 + 平滑切换动画）
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final compact = constraints.maxWidth < 560;
                    return SingleChildScrollView(
                      key: const ValueKey('onboarding_content_scroll'),
                      controller: _scrollController,
                      padding: EdgeInsets.all(compact ? 16 : 24),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 740),
                          child: AnimatedSwitcher(
                            duration: reduceMotion
                                ? Duration.zero
                                : const Duration(milliseconds: 160),
                            switchInCurve: Curves.easeOutCubic,
                            switchOutCurve: Curves.easeInCubic,
                            child: KeyedSubtree(
                              key: ValueKey('onboarding_step_$_currentStep'),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _buildStepHeader(stepMeta, colors),
                                  const SizedBox(height: 16),
                                  switch (_currentStep) {
                                    0 => _buildStep1Canvas(
                                        colors,
                                        compact: compact,
                                      ),
                                    1 => _buildStep2Ai(
                                        ctrl,
                                        colors,
                                        compact: compact,
                                        isDark: isDark,
                                      ),
                                    2 => _buildStep3Harness(
                                        ctrl,
                                        colors,
                                        compact: compact,
                                        isDark: isDark,
                                      ),
                                    _ => _buildStep4HomeAndSync(
                                        ctrl,
                                        colors,
                                        compact: compact,
                                        isDark: isDark,
                                      ),
                                  },
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              // 4. 底部操作栏（跳过引导 / 上一步 / 下一步 / 开始使用 ExMind）
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: _chromeBg(colors, isDark),
                  border: Border(top: BorderSide(color: hairline)),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final narrowFooter = constraints.maxWidth < 380;
                    return Row(
                      children: [
                        AetherButton(
                          key: const ValueKey('onboarding_skip_btn'),
                          label: narrowFooter ? '跳过' : '跳过引导',
                          variant: AetherButtonVariant.text,
                          tone: AetherTone.neutral,
                          size: AetherControlSize.small,
                          onPressed: _finishOnboarding,
                        ),
                        const Spacer(),
                        if (_currentStep > 0) ...[
                          AetherButton(
                            key: const ValueKey('onboarding_prev_btn'),
                            label: '上一步',
                            leadingIcon: AetherIcons.arrowBack,
                            variant: AetherButtonVariant.outlined,
                            tone: AetherTone.neutral,
                            size: AetherControlSize.small,
                            onPressed: () => _goToStep(_currentStep - 1),
                          ),
                          const SizedBox(width: 8),
                        ],
                        if (_currentStep < _steps.length - 1)
                          AetherButton(
                            key: const ValueKey('onboarding_next_btn'),
                            label: '下一步',
                            trailingIcon: AetherIcons.arrowForward,
                            variant: AetherButtonVariant.filled,
                            size: AetherControlSize.small,
                            onPressed: () => _goToStep(_currentStep + 1),
                          )
                        else
                          AetherButton(
                            key: const ValueKey('onboarding_finish_btn'),
                            label: narrowFooter ? '开始使用' : '开始使用 ExMind',
                            leadingIcon: AetherIcons.check,
                            variant: AetherButtonVariant.filled,
                            size: AetherControlSize.small,
                            onPressed: _finishOnboarding,
                          ),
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

  Widget _buildStepPill({
    required _OnboardingStepMeta meta,
    required bool selected,
    required bool visited,
    required bool ready,
    required bool compact,
    required AetherColorPalette colors,
    required bool isDark,
  }) {
    final scheme = colors.scheme;
    final positive = _mutedPositiveColor(isDark);
    final borderColor = selected
        ? scheme.primary.withValues(alpha: isDark ? 0.55 : 0.45)
        : scheme.onSurface.withValues(alpha: isDark ? 0.08 : 0.07);
    final bgColor = selected
        ? scheme.primary.withValues(alpha: isDark ? 0.14 : 0.08)
        : Colors.transparent;
    final badgeBg = selected
        ? scheme.primary
        : (ready
            ? positive.withValues(alpha: isDark ? 0.22 : 0.14)
            : scheme.onSurface.withValues(alpha: isDark ? 0.10 : 0.07));
    final badgeFg = selected
        ? scheme.onPrimary
        : (ready ? positive : colors.onSurfaceVariant);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey('onboarding_stepper_${meta.index}'),
        borderRadius: BorderRadius.circular(10),
        onTap: () => _goToStep(meta.index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 8 : 10,
            vertical: 7,
          ),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: badgeBg,
                ),
                alignment: Alignment.center,
                child: ready && !selected
                    ? AetherIcon(
                        AetherIcons.check,
                        size: 12,
                        color: badgeFg,
                      )
                    : Text(
                        '${meta.index + 1}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: badgeFg,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
              ),
              if (!compact) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    meta.shortTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: selected
                          ? colors.onSurface
                          : (visited
                              ? colors.onSurface.withValues(alpha: 0.85)
                              : colors.onSurfaceVariant),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStepHeader(
    _OnboardingStepMeta meta,
    AetherColorPalette colors,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: colors.scheme.primary.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(10),
          ),
          alignment: Alignment.center,
          child: AetherIcon(
            meta.icon,
            size: 18,
            color: colors.scheme.primary,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                meta.title,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.2,
                  color: colors.onSurface,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                meta.subtitle,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.45,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSectionCard({
    required Widget child,
    EdgeInsetsGeometry padding = const EdgeInsets.all(16),
    Key? key,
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

  Widget _buildShortcutGroupCard({
    required String title,
    required AetherIconName icon,
    required List<_ShortcutItem> items,
    required AetherColorPalette colors,
  }) {
    return _buildSectionCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AetherIcon(icon, size: 15, color: colors.scheme.primary),
              const SizedBox(width: 7),
              Text(
                title,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.onSurface,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 7),
                child: AetherDivider(),
              ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    items[i].desc,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: colors.onSurface,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                _buildKeycaps(items[i].keys, colors),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildKeycaps(String keys, AetherColorPalette colors) {
    final parts = keys
        .split(' / ')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (var i = 0; i < parts.length; i++) ...[
          if (i > 0)
            Text(
              '/',
              style: TextStyle(
                fontSize: 11,
                color: colors.onSurfaceVariant.withValues(alpha: 0.65),
              ),
            ),
          AetherKbd(parts[i], small: true),
        ],
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Step 1: 30 秒上手画布操作
  // ---------------------------------------------------------------------------
  Widget _buildStep1Canvas(
    AetherColorPalette colors, {
    required bool compact,
  }) {
    final editCard = _buildShortcutGroupCard(
      title: '快速创建与编辑',
      icon: AetherIcons.edit,
      items: _editingShortcuts,
      colors: colors,
    );
    final navCard = _buildShortcutGroupCard(
      title: '画布平移与视图',
      icon: AetherIcons.mouse,
      items: _navigationShortcuts,
      colors: colors,
    );
    final freeCard = _buildShortcutGroupCard(
      title: '自由节点与跨分支连线',
      icon: AetherIcons.accountTree,
      items: _freeformShortcuts,
      colors: colors,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (widget.onStartInteractiveTutorial != null)
          _buildSectionCard(
            key: const ValueKey('onboarding_interactive_tutorial_banner'),
            padding: const EdgeInsets.all(16),
            child: compact
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AetherIcon(
                            AetherIcons.lightbulb,
                            size: 18,
                            color: colors.scheme.primary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 2,
                              children: [
                                Text(
                                  '打开上手示例导图',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: colors.onSurface,
                                  ),
                                ),
                                Text(
                                  '在示例项目上完成 5 项核心编辑练习，进度自动同步，随时可重置。',
                                  style: TextStyle(
                                    fontSize: 12,
                                    height: 1.45,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: AetherButton(
                          key: const ValueKey('onboarding_launch_tutorial_btn'),
                          label: '开始练习',
                          leadingIcon: AetherIcons.playArrow,
                          variant: AetherButtonVariant.filled,
                          size: AetherControlSize.small,
                          onPressed: widget.onStartInteractiveTutorial,
                        ),
                      ),
                    ],
                  )
                : Row(
                    children: [
                      AetherIcon(
                        AetherIcons.lightbulb,
                        size: 18,
                        color: colors.scheme.primary,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 2,
                          children: [
                            Text(
                              '打开上手示例导图',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: colors.onSurface,
                              ),
                            ),
                            Text(
                              '在示例项目上完成 5 项核心编辑练习，进度自动同步，随时可重置。',
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.45,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      AetherButton(
                        key: const ValueKey('onboarding_launch_tutorial_btn'),
                        label: '开始练习',
                        leadingIcon: AetherIcons.playArrow,
                        variant: AetherButtonVariant.filled,
                        size: AetherControlSize.small,
                        onPressed: widget.onStartInteractiveTutorial,
                      ),
                    ],
                  ),
          ),
        if (compact) ...[
          editCard,
          navCard,
        ] else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: editCard),
              const SizedBox(width: 12),
              Expanded(child: navCard),
            ],
          ),
        freeCard,
        AetherInlineAlert(
          compact: true,
          tone: AetherFeedbackTone.info,
          message: '随时按 Ctrl + Shift + / 或在顶部帮助菜单中可再次查阅完整快捷键表。',
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Step 2: AI 助手快速启用
  // ---------------------------------------------------------------------------
  Widget _buildStep2Ai(
    MindMapController ctrl,
    AetherColorPalette colors, {
    required bool compact,
    required bool isDark,
  }) {
    final matchedPreset =
        AiProviderPreset.matchByBaseUrl(_aiBaseUrlField.text);
    final positive = _mutedPositiveColor(isDark);
    final isLocal = ctrl.aiConfig.isLocalEndpoint ||
        (matchedPreset != null && !matchedPreset.needsApiKey);

    Widget buildField({
      required String label,
      required Widget field,
    }) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: colors.onSurfaceVariant,
            ),
          ),
          field,
        ],
      );
    }

    final baseUrlField = buildField(
      label: '接口地址 (Base URL)',
      field: AetherTextField(
        key: const ValueKey('onboarding_ai_base_url_input'),
        controller: _aiBaseUrlField,
        hintText: 'https://api.deepseek.com/v1',
        leadingIcon: AetherIcons.link,
        size: AetherControlSize.small,
        onChanged: (_) {
          _syncAiConfig();
          setState(() {});
        },
      ),
    );

    final modelField = buildField(
      label: '模型名称 (Model)',
      field: AetherTextField(
        key: const ValueKey('onboarding_ai_model_input'),
        controller: _aiModelField,
        hintText: 'deepseek-chat / qwen-plus',
        leadingIcon: AetherIcons.tune,
        size: AetherControlSize.small,
        onChanged: (_) => _syncAiConfig(),
      ),
    );

    return Builder(
      builder: (toastCtx) => _buildSectionCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 14,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '1. 一键选择常用服务商预设',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurface,
                    ),
                  ),
                ),
                if (ctrl.isAiConfigured)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AetherIcon(
                        AetherIcons.checkCircle,
                        size: 14,
                        color: positive,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '已配置就绪',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: positive,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final preset in AiProviderPreset.presets)
                  AetherTag(
                    key: ValueKey('onboarding_ai_preset_${preset.id}'),
                    label: preset.name,
                    checked: matchedPreset?.id == preset.id,
                    onPressed: () => _applyAiPreset(preset),
                  ),
              ],
            ),
            if (matchedPreset != null)
              Text(
                matchedPreset.hint,
                style: TextStyle(
                  fontSize: 12,
                  color: colors.onSurfaceVariant,
                ),
              ),
            const AetherDivider(),
            if (compact) ...[
              baseUrlField,
              modelField,
            ] else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: baseUrlField),
                  const SizedBox(width: 12),
                  Expanded(flex: 2, child: modelField),
                ],
              ),
            buildField(
              label: isLocal
                  ? 'API 密钥（本地模型可留空）'
                  : 'API 密钥 (API Key · 仅存本机，不写入导图)',
              field: AetherTextField(
                key: const ValueKey('onboarding_ai_key_input'),
                controller: _aiApiKeyField,
                hintText: isLocal ? '本地 Ollama 无需 API Key' : 'sk-...',
                leadingIcon: AetherIcons.key,
                password: true,
                size: AetherControlSize.small,
                onChanged: (_) => _syncAiConfig(),
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                AetherButton(
                  key: const ValueKey('onboarding_ai_test_btn'),
                  label: _testingAi ? '测试连接中...' : '保存并测试连接',
                  leadingIcon: AetherIcons.sync,
                  variant: AetherButtonVariant.filled,
                  size: AetherControlSize.small,
                  onPressed:
                      _testingAi ? null : () => _saveAndTestAi(toastCtx),
                ),
                AetherButton(
                  key: const ValueKey('onboarding_ai_skip_btn'),
                  label: '稍后再配',
                  variant: AetherButtonVariant.outlined,
                  tone: AetherTone.neutral,
                  size: AetherControlSize.small,
                  onPressed: () => _goToStep(2),
                ),
                if (widget.onOpenAiSettings != null)
                  AetherButton(
                    label: '完整 AI 设置',
                    leadingIcon: AetherIcons.tune,
                    variant: AetherButtonVariant.text,
                    tone: AetherTone.neutral,
                    size: AetherControlSize.small,
                    onPressed: widget.onOpenAiSettings,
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
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Step 3: 一键让本地 AI Harness 自行接入
  // ---------------------------------------------------------------------------
  Widget _buildStep3Harness(
    MindMapController ctrl,
    AetherColorPalette colors, {
    required bool compact,
    required bool isDark,
  }) {
    final positive = _mutedPositiveColor(isDark);
    final mcpPort = ctrl.mcpActivePort > 0
        ? ctrl.mcpActivePort
        : ctrl.mcpConfiguredPort;
    final prompt = HarnessPromptBuilder.buildSelfSetupPrompt(
      client: _selectedHarnessClient,
      mcpEndpointUrl: ctrl.mcpEndpointUrl,
      hookBaseUrl: ctrl.hookBaseUrl,
      mcpPort: mcpPort,
      activeProjectName: ctrl.activeProject?.name,
    );

    return Builder(
      builder: (toastCtx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          // 本地 MCP 状态横幅（桌面端显示实时端口状态，Web 端友好说明）
          if (ctrl.supportsLocalMcpServer)
            _buildSectionCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: ctrl.mcpServerState == HarnessServerState.running
                          ? positive
                          : colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Text(
                          ctrl.mcpServerState == HarnessServerState.running
                              ? '本地 MCP 服务已就绪（监听端口 $mcpPort）'
                              : (ctrl.mcpServerState == HarnessServerState.error
                                  ? '本地 MCP 端口 $mcpPort 启动异常'
                                  : '本地 MCP 服务尚未开启'),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: colors.onSurface,
                          ),
                        ),
                        Text(
                          ctrl.mcpServerError ?? ctrl.mcpEndpointUrl,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontFamilyFallback: _monoFontFallback,
                            color: colors.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (ctrl.mcpServerState != HarnessServerState.running)
                    AetherButton(
                      label: '立即启动',
                      leadingIcon: AetherIcons.playArrow,
                      variant: AetherButtonVariant.tonal,
                      size: AetherControlSize.small,
                      onPressed: () => unawaited(ctrl.setMcpServerEnabled(true)),
                    ),
                ],
              ),
            )
          else
            const AetherInlineAlert(
              compact: true,
              tone: AetherFeedbackTone.info,
              message:
                  '当前为网页端，浏览器无法提供 127.0.0.1 本机回环 MCP 服务；请在 ExMind 桌面端中启用本地 MCP，下方提示词也可先复制备用。',
            ),
          // 客户端选择 + 一键复制 + 实时预览卡片
          _buildSectionCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                Text(
                  '选择你的本地 Agent / Harness',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface,
                  ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final kind in HarnessClientKind.values)
                      AetherTag(
                        key: ValueKey('onboarding_harness_client_${kind.name}'),
                        label: kind.shortLabel,
                        checked: _selectedHarnessClient == kind,
                        onPressed: () => setState(() {
                          _selectedHarnessClient = kind;
                          _copiedHarnessPrompt = false;
                        }),
                      ),
                  ],
                ),
                Text(
                  '${_selectedHarnessClient.description}（目标：${_selectedHarnessClient.configTargetHint}）',
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    AetherButton(
                      key: const ValueKey('onboarding_copy_harness_prompt_btn'),
                      label: compact
                          ? (_copiedHarnessPrompt
                              ? '已复制自接入提示词'
                              : '一键复制自接入提示词')
                          : (_copiedHarnessPrompt
                              ? '已复制提示词，发送给本地 Agent 即可'
                              : '一键复制提示词，发给本地 Agent 即可自动配置'),
                      leadingIcon: _copiedHarnessPrompt
                          ? AetherIcons.check
                          : AetherIcons.contentCopy,
                      variant: AetherButtonVariant.filled,
                      size: AetherControlSize.small,
                      onPressed: () =>
                          unawaited(_copyHarnessPrompt(toastCtx, prompt)),
                    ),
                    if (widget.onOpenMcpSettings != null)
                      AetherButton(
                        label: '本地 MCP 设置',
                        leadingIcon: AetherIcons.hub,
                        variant: AetherButtonVariant.outlined,
                        tone: AetherTone.neutral,
                        size: AetherControlSize.small,
                        onPressed: widget.onOpenMcpSettings,
                      ),
                  ],
                ),
                Container(
                  key: const ValueKey('onboarding_harness_prompt_preview'),
                  width: double.infinity,
                  constraints: const BoxConstraints(maxHeight: 175),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _insetBg(colors, isDark),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: _hairlineColor(colors.scheme, isDark),
                    ),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      prompt,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.5,
                        fontFamily: _monoFontFallback.first,
                        fontFamilyFallback: _monoFontFallback,
                        color: colors.onSurface,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Step 4: 项目主页与云端同步
  // ---------------------------------------------------------------------------
  Widget _buildStep4HomeAndSync(
    MindMapController ctrl,
    AetherColorPalette colors, {
    required bool compact,
    required bool isDark,
  }) {
    final gh = ctrl.githubSyncConfig;
    final positive = _mutedPositiveColor(isDark);
    final isSyncedAccount = gh.hasAccount && gh.isConfigured;

    final features = <({
      AetherIconName icon,
      String title,
      String desc,
    })>[
      (
        icon: AetherIcons.home,
        title: '统一项目主页 (Ctrl + H)',
        desc: '通过实时微缩导图卡片浏览所有项目，一键搜索、新建或切换工作上下文。',
      ),
      (
        icon: AetherIcons.star,
        title: '星标置顶与安全回收站',
        desc: '高频项目可加星固定；删除的项目会先进入回收站，随时可一键还原。',
      ),
      (
        icon: AetherIcons.taskAlt,
        title: '核心交付物 STAR 总结',
        desc: '给关键成果节点标星后，可跨项目汇总并生成结构化周报、述职与简历 STAR 亮点。',
      ),
    ];

    Widget buildFeatureCard(
      ({AetherIconName icon, String title, String desc}) item,
    ) {
      return _buildSectionCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Row(
              children: [
                AetherIcon(item.icon, size: 16, color: colors.scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    item.title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            Text(
              item.desc,
              style: TextStyle(
                fontSize: 12,
                height: 1.45,
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    return Builder(
      builder: (toastCtx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          if (compact)
            for (final item in features) buildFeatureCard(item)
          else
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < features.length; i++) ...[
                    if (i > 0) const SizedBox(width: 10),
                    Expanded(child: buildFeatureCard(features[i])),
                  ],
                ],
              ),
            ),
          _buildSectionCard(
            key: const ValueKey('onboarding_github_sync_card'),
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: (isSyncedAccount ? positive : colors.scheme.primary)
                        .withValues(alpha: isDark ? 0.16 : 0.10),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  alignment: Alignment.center,
                  child: AetherIcon(
                    isSyncedAccount
                        ? AetherIcons.cloudDone
                        : AetherIcons.upload,
                    size: 18,
                    color: isSyncedAccount ? positive : colors.scheme.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 6,
                    children: [
                      Text(
                        isSyncedAccount
                            ? '已绑定 GitHub 私有同步库：${gh.repoFullName}'
                            : 'GitHub 私有库云端同步（可选）',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: colors.onSurface,
                        ),
                      ),
                      Text(
                        isSyncedAccount
                            ? '当前账号 @${gh.displayAccountLogin} · 分支 ${gh.branch}，导图改动会自动防抖提交并具备 SHA 冲突保护。'
                            : '所有导图以清晰明文 JSON 同步到你自己的 GitHub 私有仓库，跨设备无缝接力，数据完全归你所有。',
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.45,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          AetherButton(
                            key: const ValueKey(
                              'onboarding_connect_github_btn',
                            ),
                            label: isSyncedAccount
                                ? '查看 / 管理同步配置'
                                : '连接 GitHub 私有库同步',
                            leadingIcon: AetherIcons.openInNew,
                            variant: isSyncedAccount
                                ? AetherButtonVariant.outlined
                                : AetherButtonVariant.tonal,
                            tone: isSyncedAccount
                                ? AetherTone.neutral
                                : AetherTone.primary,
                            size: AetherControlSize.small,
                            onPressed: () =>
                                unawaited(_handleOpenGitHubAuth(toastCtx)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
