import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:aether_ui/surface_lab.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/ai_config.dart';
import '../models/mind_node.dart';
import '../services/harness_bridge_service.dart';
import '../state/mind_map_controller.dart';
import '../theme/app_theme.dart';

/// 设置页左侧分类导航枚举。
enum SettingsCategory {
  appearance,
  surface,
  aiModel,
  localMcp,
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

/// 外观、光影、AI 模型与本地 MCP/Hook 设置浮层（左侧分类导航 + 右侧对应设置内容）。
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.controller,
    this.focusAiSection = false,
    this.focusMcpSection = false,
    this.onClose,
  });

  final MindMapController controller;
  final bool focusAiSection;
  final bool focusMcpSection;
  final VoidCallback? onClose;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  static const List<_SettingsNavItem> _navItems = <_SettingsNavItem>[
    _SettingsNavItem(
      category: SettingsCategory.appearance,
      group: '界面',
      label: '外观与布局',
      subtitle: '调整明暗主题、整体缩放、控件密度与全局强调色',
      icon: AetherIcons.palette,
      keyName: 'settings_nav_appearance',
    ),
    _SettingsNavItem(
      category: SettingsCategory.surface,
      group: '界面',
      label: '光影与手感',
      subtitle: '配置立体光影材质、阻尼回弹并在下方实时试玩对比',
      icon: AetherIcons.autoAwesome,
      keyName: 'settings_nav_surface',
    ),
    _SettingsNavItem(
      category: SettingsCategory.aiModel,
      group: 'AI 与联动',
      label: 'AI 模型',
      subtitle: '配置 OpenAI 兼容接口地址、密钥与模型参数（仅存本机）',
      icon: AetherIcons.key,
      keyName: 'settings_nav_ai',
    ),
    _SettingsNavItem(
      category: SettingsCategory.localMcp,
      group: 'AI 与联动',
      label: '本地 MCP',
      subtitle: '管理本机回环 MCP / Hook 服务，联动外部 AI Harness',
      icon: AetherIcons.hub,
      keyName: 'settings_nav_mcp',
    ),
  ];

  late SettingsCategory _selectedCategory;
  final ScrollController _contentScrollController = ScrollController();

  int _previewSegment = 1;
  int _mcpConfigTab = 0;
  bool _previewSwitch = true;
  bool _testingAi = false;
  String? _aiTestResult;
  bool _aiTestSuccess = false;

  final TextEditingController _previewField = TextEditingController(
    text: 'ExMind 工作台',
  );
  late final TextEditingController _aiBaseUrlField;
  late final TextEditingController _aiApiKeyField;
  late final TextEditingController _aiModelField;
  late final TextEditingController _mcpPortField;

  @override
  void initState() {
    super.initState();
    _selectedCategory = _resolveInitialCategory(
      focusAi: widget.focusAiSection,
      focusMcp: widget.focusMcpSection,
    );
    final ai = widget.controller.aiConfig;
    _aiBaseUrlField = TextEditingController(text: ai.baseUrl);
    _aiApiKeyField = TextEditingController(text: ai.apiKey);
    _aiModelField = TextEditingController(text: ai.model);
    _mcpPortField = TextEditingController(
      text: widget.controller.mcpConfiguredPort.toString(),
    );
  }

  @override
  void didUpdateWidget(covariant SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusMcpSection && !oldWidget.focusMcpSection) {
      _selectCategory(SettingsCategory.localMcp);
    } else if (widget.focusAiSection && !oldWidget.focusAiSection) {
      _selectCategory(SettingsCategory.aiModel);
    }
  }

  @override
  void dispose() {
    _contentScrollController.dispose();
    _previewField.dispose();
    _aiBaseUrlField.dispose();
    _aiApiKeyField.dispose();
    _aiModelField.dispose();
    _mcpPortField.dispose();
    super.dispose();
  }

  SettingsCategory _resolveInitialCategory({
    required bool focusAi,
    required bool focusMcp,
  }) {
    if (focusMcp) return SettingsCategory.localMcp;
    if (focusAi) return SettingsCategory.aiModel;
    return SettingsCategory.appearance;
  }

  void _selectCategory(SettingsCategory category) {
    if (_selectedCategory == category) return;
    setState(() => _selectedCategory = category);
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

  void _simulateHarnessPush(BuildContext toastCtx) {
    final ctrl = widget.controller;
    final targetId = ctrl.selectedNodeId ?? ctrl.activeProject?.rootNodeId;
    if (targetId == null) return;
    ctrl.bindHarnessSession(
      nodeId: targetId,
      harnessName: 'Antigravity',
      sessionId: 'demo-session-01',
      sessionTitle: 'ExMind 阶段二联调对话',
      status: 'running',
      summary: '本地 MCP 联动模拟：正在联调核心模块与单元测试',
      todos: const <HarnessTodoItem>[
        HarnessTodoItem(
          id: 't1',
          title: '读取导图节点上下文与备注',
          isDone: true,
          status: 'done',
        ),
        HarnessTodoItem(
          id: 't2',
          title: '实时推送当前执行 TodoList',
          isDone: false,
          status: 'in_progress',
        ),
        HarnessTodoItem(
          id: 't3',
          title: '完成后回写摘要并勾选节点',
          isDone: false,
          status: 'pending',
        ),
      ],
    );
    AetherToastManager.of(toastCtx).show(
      '已向当前选中节点模拟推送 Harness 进度，返回画布即可查看卡片效果',
      tone: AetherFeedbackTone.success,
    );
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

  Future<void> _runAiConnectionTest(BuildContext toastCtx) async {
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

  Color? _navStatusDotColor(
    SettingsCategory category,
    MindMapController ctrl,
    AetherColorPalette colors,
  ) {
    switch (category) {
      case SettingsCategory.aiModel:
        return ctrl.isAiConfigured ? const Color(0xFF10B981) : null;
      case SettingsCategory.localMcp:
        return switch (ctrl.mcpServerState) {
          HarnessServerState.running => const Color(0xFF10B981),
          HarnessServerState.error => colors.semantic.danger.base,
          _ => null,
        };
      default:
        return null;
    }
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
        final activeNav = _navItems.firstWhere(
          (item) => item.category == _selectedCategory,
        );

        return Material(
          color: colors.surface,
          child: Column(
            children: [
              // 顶部浮层标题栏
              Container(
                height: 56,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  border: Border(
                    bottom: BorderSide(
                      color: scheme.onSurface.withValues(alpha: 0.07),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    AetherIcon(
                      AetherIcons.settings,
                      size: 18,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: AetherText(
                        '外观与光影设置',
                        role: AetherTypeRole.titleMedium,
                        emphasized: true,
                        color: colors.onSurface,
                        maxLines: 1,
                      ),
                    ),
                    Builder(
                      builder: (toastCtx) => AetherButton(
                        label: '恢复默认',
                        leadingIcon: AetherIcons.restartAlt,
                        variant: AetherButtonVariant.outlined,
                        tone: AetherTone.neutral,
                        size: AetherControlSize.small,
                        onPressed: () {
                          ctrl.resetAppearanceSettings();
                          AetherToastManager.of(toastCtx).show(
                            '已恢复默认外观与光影设置',
                            tone: AetherFeedbackTone.info,
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    AetherTooltip(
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
              ),
              // 主体两栏结构：左侧分类导航 + 右侧当前分类内容
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final navWidth = constraints.maxWidth >= 720
                        ? 196.0
                        : (constraints.maxWidth >= 560 ? 160.0 : 140.0);
                    final contentWidth = constraints.maxWidth - navWidth;
                    final compactContent = contentWidth < 470;

                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // 左栏：按设置类型分组的分类导航列表
                        Container(
                          key: const ValueKey('settings_category_sidebar'),
                          width: navWidth,
                          decoration: BoxDecoration(
                            color: colors.surfaceContainerLow,
                            border: Border(
                              right: BorderSide(
                                color: scheme.onSurface.withValues(alpha: 0.07),
                              ),
                            ),
                          ),
                          child: ListView(
                            padding: const EdgeInsets.fromLTRB(8, 12, 8, 16),
                            children: _buildGroupedNavWidgets(
                              ctrl: ctrl,
                              colors: colors,
                              scheme: scheme,
                              isDark: isDark,
                            ),
                          ),
                        ),
                        // 右栏：当前选中分类的设置内容区
                        Expanded(
                          child: SingleChildScrollView(
                            key: const ValueKey('settings_content_scroll'),
                            controller: _contentScrollController,
                            padding: EdgeInsets.symmetric(
                              horizontal: compactContent ? 16 : 24,
                              vertical: 20,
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
                                    key: ValueKey(_selectedCategory),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        _buildCategoryHeader(
                                          activeNav,
                                          ctrl,
                                          colors,
                                        ),
                                        const SizedBox(height: 16),
                                        switch (_selectedCategory) {
                                          SettingsCategory.appearance =>
                                            _buildAppearanceSection(
                                              ctrl,
                                              colors,
                                              compact: compactContent,
                                            ),
                                          SettingsCategory.surface =>
                                            _buildSurfaceSection(
                                              ctrl,
                                              colors,
                                              compact: compactContent,
                                            ),
                                          SettingsCategory.aiModel =>
                                            _buildAiModelSection(
                                              ctrl,
                                              colors,
                                            ),
                                          SettingsCategory.localMcp =>
                                            _buildLocalMcpSection(
                                              ctrl,
                                              colors,
                                            ),
                                        },
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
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

  List<Widget> _buildGroupedNavWidgets({
    required MindMapController ctrl,
    required AetherColorPalette colors,
    required ColorScheme scheme,
    required bool isDark,
  }) {
    final widgets = <Widget>[];
    String? lastGroup;

    for (final item in _navItems) {
      if (item.group != lastGroup) {
        if (lastGroup != null) {
          widgets.add(const SizedBox(height: 16));
        }
        widgets.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 8, 6),
            child: Text(
              item.group,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant.withValues(alpha: 0.78),
              ),
            ),
          ),
        );
        lastGroup = item.group;
      }

      final selected = _selectedCategory == item.category;
      final statusDot = _navStatusDotColor(item.category, ctrl, colors);
      widgets.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Material(
            color: selected
                ? scheme.primary.withValues(alpha: isDark ? 0.16 : 0.10)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              key: ValueKey(item.keyName),
              borderRadius: BorderRadius.circular(8),
              onTap: () => _selectCategory(item.category),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 140),
                      width: 3,
                      height: selected ? 16 : 0,
                      margin: const EdgeInsets.only(right: 8),
                      decoration: BoxDecoration(
                        color: selected ? scheme.primary : Colors.transparent,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                    AetherIcon(
                      item.icon,
                      size: 16,
                      color:
                          selected ? scheme.primary : scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        item.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight:
                              selected ? FontWeight.w600 : FontWeight.w400,
                          color: selected ? scheme.primary : scheme.onSurface,
                        ),
                      ),
                    ),
                    if (statusDot != null)
                      Container(
                        width: 6.5,
                        height: 6.5,
                        margin: const EdgeInsets.only(left: 6),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: statusDot,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return widgets;
  }

  Widget _buildCategoryHeader(
    _SettingsNavItem item,
    MindMapController ctrl,
    AetherColorPalette colors,
  ) {
    Widget? badge;
    if (item.category == SettingsCategory.aiModel) {
      badge = AetherTag(
        label: ctrl.isAiConfigured ? '已就绪' : '未配置密钥',
        dot: true,
        tone: ctrl.isAiConfigured ? AetherTone.success : AetherTone.neutral,
      );
    } else if (item.category == SettingsCategory.localMcp) {
      badge = AetherTag(
        label: switch (ctrl.mcpServerState) {
          HarnessServerState.running => '运行中 :${ctrl.mcpActivePort}',
          HarnessServerState.error => '端口启动异常',
          HarnessServerState.unsupported => '网页端只读快照',
          HarnessServerState.stopped => '已停止',
        },
        dot: true,
        tone: switch (ctrl.mcpServerState) {
          HarnessServerState.running => AetherTone.success,
          HarnessServerState.error => AetherTone.danger,
          _ => AetherTone.neutral,
        },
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
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: colors.onSurfaceVariant.withValues(alpha: 0.78),
              ),
            ),
            AetherIcon(
              AetherIcons.chevronRight,
              size: 13,
              color: colors.onSurfaceVariant.withValues(alpha: 0.48),
            ),
            Text(
              item.group,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: colors.onSurfaceVariant.withValues(alpha: 0.78),
              ),
            ),
            AetherIcon(
              AetherIcons.chevronRight,
              size: 13,
              color: colors.onSurfaceVariant.withValues(alpha: 0.48),
            ),
            Text(
              item.label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: colors.onSurface,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            AetherText(
              item.label,
              role: AetherTypeRole.titleMedium,
              emphasized: true,
              color: colors.onSurface,
            ),
            ?badge,
          ],
        ),
        const SizedBox(height: 4),
        AetherText(
          item.subtitle,
          role: AetherTypeRole.bodySmall,
          color: colors.onSurfaceVariant,
        ),
      ],
    );
  }

  Widget _buildAppearanceSection(
    MindMapController ctrl,
    AetherColorPalette colors, {
    required bool compact,
  }) {
    final accent = ctrl.accentSeed.toARGB32();
    final themeSegWidth = compact ? 184.0 : 216.0;
    final scaleWidth = compact ? 196.0 : 240.0;
    final densityWidth = compact ? 176.0 : 204.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AetherSettingGroup(
          children: [
            AetherSettingRow(
              title: '明暗主题',
              icon: AetherIcons.contrast,
              trailing: SizedBox(
                width: themeSegWidth,
                child: AetherSegmentedControl<ThemeMode>(
                  size: AetherControlSize.small,
                  value: ctrl.themeMode,
                  onChanged: ctrl.setThemeMode,
                  segments: const [
                    AetherSegment(value: ThemeMode.light, label: '浅色'),
                    AetherSegment(value: ThemeMode.dark, label: '深色'),
                    AetherSegment(value: ThemeMode.system, label: '跟随系统'),
                  ],
                ),
              ),
            ),
            AetherSettingRow(
              title: '界面整体缩放',
              subtitle: '等比缩放整个窗口的界面元素（双击滑杆或点击百分比恢复 100%）',
              icon: AetherIcons.zoomIn,
              trailing: ValueListenableBuilder<double>(
                valueListenable: ctrl.uiScaleListenable,
                builder: (context, uiScale, _) => SizedBox(
                  width: scaleWidth,
                  child: Row(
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
                      AetherTooltip(
                        message: '点击恢复 100%',
                        child: AetherButton(
                          label: '${(uiScale * 100).round()}%',
                          variant: AetherButtonVariant.outlined,
                          tone: AetherTone.neutral,
                          size: AetherControlSize.small,
                          pill: false,
                          onPressed: () => ctrl.setUiScale(1.0),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            AetherSettingRow(
              title: '界面密度',
              subtitle: '调整按钮与控件的高度和间距',
              icon: AetherIcons.formatSize,
              trailing: SizedBox(
                width: densityWidth,
                child: AetherSegmentedControl<AetherDensity>(
                  size: AetherControlSize.small,
                  value: ctrl.density,
                  onChanged: ctrl.setDensity,
                  segments: const [
                    AetherSegment(value: AetherDensity.compact, label: '紧凑'),
                    AetherSegment(value: AetherDensity.standard, label: '标准'),
                    AetherSegment(value: AetherDensity.touch, label: '舒展'),
                  ],
                ),
              ),
            ),
            AetherSettingRow(
              title: '强调色',
              subtitle: '自动重新生成整套浅/深色容器色阶',
              icon: AetherIcons.palette,
              trailing: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final preset in AppTheme.accentPresets)
                    AetherTooltip(
                      message: preset.name,
                      child: GestureDetector(
                        onTap: () => ctrl.setAccentSeed(preset.color),
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: preset.color,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: accent == preset.color.toARGB32()
                                  ? colors.onSurface
                                  : Colors.transparent,
                              width: 2,
                            ),
                          ),
                          child: accent == preset.color.toARGB32()
                              ? const AetherIcon(
                                  AetherIcons.check,
                                  size: 13,
                                  color: Colors.white,
                                )
                              : null,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSurfaceSection(
    MindMapController ctrl,
    AetherColorPalette colors, {
    required bool compact,
  }) {
    final finishWidth = compact ? 204.0 : 264.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AetherSettingGroup(
          children: [
            AetherSettingRow(
              title: '开启立体光影质感',
              subtitle: '为按钮、分段滑块和开关启用边缘高光、立体厚度与动态阴影',
              icon: AetherIcons.autoAwesome,
              trailing: AetherSwitch(
                value: ctrl.surfaceLightingEnabled,
                onChanged: ctrl.setSurfaceLightingEnabled,
              ),
            ),
            if (ctrl.surfaceLightingEnabled)
              AetherSettingRow(
                title: '表面材质模式',
                subtitle: '切换不同程度的光影与立体表现',
                icon: AetherIcons.layers,
                trailing: SizedBox(
                  width: finishWidth,
                  child: AetherSegmentedControl<AetherFinish>(
                    size: AetherControlSize.small,
                    dynamicLift: true,
                    value: ctrl.surfaceFinish,
                    onChanged: ctrl.setSurfaceFinish,
                    segments: const [
                      AetherSegment(value: AetherFinish.dynamic, label: '动感'),
                      AetherSegment(value: AetherFinish.relief, label: '浮雕'),
                      AetherSegment(value: AetherFinish.shadow, label: '投影'),
                      AetherSegment(value: AetherFinish.flat, label: '纯平'),
                    ],
                  ),
                ),
              ),
            if (ctrl.surfaceLightingEnabled)
              AetherSettingRow(
                title: '阻尼与弹性手感',
                subtitle: '拖动开关和分段滑块时启用档位吸附与弹簧回弹',
                icon: AetherIcons.touchApp,
                trailing: AetherSwitch(
                  value: ctrl.tactileMotionEnabled,
                  onChanged: ctrl.setTactileMotionEnabled,
                ),
              ),
          ],
        ),
        const SizedBox(height: 20),
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: AetherText(
            '实时手感试玩区',
            role: AetherTypeRole.labelLarge,
            emphasized: true,
            color: colors.onSurfaceVariant,
          ),
        ),
        AetherCard(
          variant: AetherCardVariant.elevated,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              AetherText(
                '切换上方光影开关或材质模式后，直接拖动滑块、拨动开关或按住按钮即可对比手感与投影变化。',
                role: AetherTypeRole.bodySmall,
                color: colors.onSurfaceVariant,
              ),
              Row(
                children: [
                  Expanded(
                    child: AetherSegmentedControl<int>(
                      dynamicLift: true,
                      value: _previewSegment,
                      onChanged: (v) => setState(() => _previewSegment = v),
                      segments: const [
                        AetherSegment(value: 0, label: '平面'),
                        AetherSegment(value: 1, label: '浮雕'),
                        AetherSegment(value: 2, label: '动感'),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  AetherSwitch(
                    value: _previewSwitch,
                    onChanged: (v) => setState(() => _previewSwitch = v),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  AetherButton(
                    label: '主按钮',
                    leadingIcon: AetherIcons.bolt,
                    onPressed: () {},
                  ),
                  AetherButton(
                    label: '次按钮',
                    variant: AetherButtonVariant.tonal,
                    onPressed: () {},
                  ),
                  AetherButton(
                    label: '描边按钮',
                    variant: AetherButtonVariant.outlined,
                    tone: AetherTone.neutral,
                    onPressed: () {},
                  ),
                ],
              ),
              AetherTextField(
                controller: _previewField,
                leadingIcon: AetherIcons.edit,
                hintText: '输入内容查看内阴影与聚焦环效果',
                clearable: true,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAiModelSection(
    MindMapController ctrl,
    AetherColorPalette colors,
  ) {
    return AetherCard(
      variant: AetherCardVariant.elevated,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          AetherText(
            '兼容所有 OpenAI 接口协议（DeepSeek、OpenAI、中转站或本地 Ollama）。密钥仅保存在你的本机配置里，不会写入导图文件。',
            role: AetherTypeRole.bodySmall,
            color: colors.onSurfaceVariant,
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final preset in AiProviderPreset.presets)
                AetherTag(
                  label: preset.name,
                  checked: ctrl.aiConfig.baseUrl.trim() == preset.baseUrl,
                  onPressed: () => _applyAiPreset(preset),
                ),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              AetherText(
                '接口地址 (Base URL)',
                role: AetherTypeRole.labelMedium,
                color: colors.onSurfaceVariant,
              ),
              AetherTextField(
                controller: _aiBaseUrlField,
                hintText: '例如 https://api.deepseek.com/v1',
                leadingIcon: AetherIcons.link,
                onChanged: (_) => _syncAiConfig(),
              ),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              AetherText(
                'API 密钥 (API Key)',
                role: AetherTypeRole.labelMedium,
                color: colors.onSurfaceVariant,
              ),
              AetherTextField(
                controller: _aiApiKeyField,
                hintText: ctrl.aiConfig.isLocalEndpoint
                    ? '本地 Ollama 可留空'
                    : '输入 sk-... 密钥',
                leadingIcon: AetherIcons.key,
                password: true,
                onChanged: (_) => _syncAiConfig(),
              ),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              AetherText(
                '模型名称 (Model)',
                role: AetherTypeRole.labelMedium,
                color: colors.onSurfaceVariant,
              ),
              AetherTextField(
                controller: _aiModelField,
                hintText: '例如 deepseek-chat / gpt-4o-mini',
                leadingIcon: AetherIcons.autoAwesome,
                onChanged: (_) => _syncAiConfig(),
              ),
            ],
          ),
          Row(
            children: [
              AetherText(
                '发散程度',
                role: AetherTypeRole.bodySmall,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AetherSlider(
                  value: ctrl.aiConfig.temperature,
                  min: 0.0,
                  max: 1.0,
                  divisions: 10,
                  defaultValue: 0.4,
                  onChanged: (v) => ctrl.updateAiConfig(
                    ctrl.aiConfig.copyWith(temperature: v),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 34,
                child: Text(
                  ctrl.aiConfig.temperature.toStringAsFixed(1),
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
          Row(
            children: [
              Builder(
                builder: (toastCtx) => AetherButton(
                  label: _testingAi ? '正在测试...' : '测试连接',
                  leadingIcon: AetherIcons.bolt,
                  variant: AetherButtonVariant.tonal,
                  size: AetherControlSize.small,
                  onPressed:
                      _testingAi ? null : () => _runAiConnectionTest(toastCtx),
                ),
              ),
              const SizedBox(width: 12),
              if (_aiTestResult != null)
                Expanded(
                  child: Text(
                    _aiTestResult!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: _aiTestSuccess
                          ? colors.semantic.success.base
                          : colors.semantic.danger.base,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLocalMcpSection(
    MindMapController ctrl,
    AetherColorPalette colors,
  ) {
    return AetherCard(
      variant: AetherCardVariant.elevated,
      padding: const EdgeInsets.all(16),
      child: Builder(
        builder: (toastCtx) {
          final snippet = switch (_mcpConfigTab) {
            1 => ExMindMcpProtocol.buildCodexTomlConfig(ctrl.mcpEndpointUrl),
            2 => ExMindMcpProtocol.buildHookCurlSnippet(
                ctrl.hookBaseUrl,
                nodeId: ctrl.selectedNodeId,
              ),
            _ => ExMindMcpProtocol.buildMcpClientConfigJson(
                ctrl.mcpEndpointUrl,
              ),
          };
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              AetherText(
                ctrl.supportsLocalMcpServer
                    ? '仅监听本机回环 127.0.0.1，对外提供极简 MCP 工具与 HTTP Hook，支持 Antigravity、Codex CLI、DeepSeek Harness 实时回传 TodoList 与状态。'
                    : '浏览器端无法开启本地监听服务，但会完整只读展示桌面端同步来的 Harness 快照与时间戳。',
                role: AetherTypeRole.bodySmall,
                color: colors.onSurfaceVariant,
              ),
              if (ctrl.supportsLocalMcpServer) ...[
                Row(
                  children: [
                    Expanded(
                      child: AetherText(
                        '启用本地 MCP / Hook 服务',
                        role: AetherTypeRole.bodyMedium,
                        color: colors.onSurface,
                      ),
                    ),
                    AetherSwitch(
                      value: ctrl.mcpServerEnabled,
                      onChanged: (v) => unawaited(ctrl.setMcpServerEnabled(v)),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: 140,
                      child: AetherTextField(
                        controller: _mcpPortField,
                        hintText: '47831',
                        prefix: '端口 ',
                        size: AetherControlSize.small,
                        tabularFigures: true,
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
                    AetherText(
                      ctrl.mcpEndpointUrl,
                      role: AetherTypeRole.bodySmall,
                      color: colors.onSurfaceVariant,
                    ),
                  ],
                ),
                if (ctrl.mcpServerError != null)
                  Text(
                    ctrl.mcpServerError!,
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.semantic.danger.base,
                    ),
                  ),
              ],
              AetherSegmentedControl<int>(
                size: AetherControlSize.small,
                value: _mcpConfigTab,
                onChanged: (v) => setState(() => _mcpConfigTab = v),
                segments: const [
                  AetherSegment(value: 0, label: 'Antigravity / MCP'),
                  AetherSegment(value: 1, label: 'Codex CLI'),
                  AetherSegment(value: 2, label: 'HTTP Hook'),
                ],
              ),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SelectableText(
                  snippet,
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.45,
                    fontFamily: 'Consolas',
                    color: colors.onSurface,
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
                  AetherButton(
                    label: '模拟上报到当前节点',
                    leadingIcon: AetherIcons.bolt,
                    variant: AetherButtonVariant.outlined,
                    tone: AetherTone.neutral,
                    size: AetherControlSize.small,
                    onPressed: () => _simulateHarnessPush(toastCtx),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
