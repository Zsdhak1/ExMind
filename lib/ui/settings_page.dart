import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../services/app_release_update_service.dart';
import '../services/harness_bridge_service.dart';
import '../state/mind_map_controller.dart';
import 'exmind_tooltip.dart';
import 'settings/ai_settings_section.dart';
import 'settings/appearance_settings_section.dart';
import 'settings/general_settings_section.dart';
import 'settings/local_mcp_settings_section.dart';
import 'settings/privacy_about_settings_section.dart';
import 'settings/settings_shared.dart';
import 'settings/sync_backup_settings_section.dart';

/// 设置页左侧分类导航枚举。
enum SettingsCategory {
  general,
  appearance,
  aiModel,
  localMcp,
  syncBackup,
  privacyAbout,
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

/// 偏好设置浮层导航壳（左侧分类导航 / 移动端横向分类条 + 右侧模块化设置分区）。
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
  static const List<_SettingsNavItem> _navItems = <_SettingsNavItem>[
    _SettingsNavItem(
      category: SettingsCategory.general,
      group: '常规与界面',
      label: '通用与编辑',
      subtitle: '启动视图、画布键盘交互与编辑行为偏好',
      icon: AetherIcons.tune,
      keyName: 'settings_nav_general',
    ),
    _SettingsNavItem(
      category: SettingsCategory.appearance,
      group: '常规与界面',
      label: '外观与光影',
      subtitle: '主题模式、窗口缩放、控件密度、强调色与立体光影手感',
      icon: AetherIcons.palette,
      keyName: 'settings_nav_appearance',
    ),
    _SettingsNavItem(
      category: SettingsCategory.aiModel,
      group: 'AI 与联动',
      label: 'AI 助手',
      subtitle: '多服务商模型统一管理、思考强度、上下文偏好与 AI 画布动效',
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
      category: SettingsCategory.syncBackup,
      group: '数据与系统',
      label: '同步与备份',
      subtitle: 'GitHub 私有库云端同步、本地历史快照与整库 .zip 备份',
      icon: AetherIcons.cloudSync,
      keyName: 'settings_nav_cloud_sync',
    ),
    _SettingsNavItem(
      category: SettingsCategory.privacyAbout,
      group: '数据与系统',
      label: '隐私与关于',
      subtitle: '凭证存储安全模式、应用版本与测试版更新通道',
      icon: AetherIcons.info,
      keyName: 'settings_nav_privacy_about',
    ),
  ];

  late SettingsCategory _selectedCategory;
  final ScrollController _contentScrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _selectedCategory = _resolveInitialCategory(
      focusAi: widget.focusAiSection,
      focusMcp: widget.focusMcpSection,
      focusCloudSync: widget.focusCloudSyncSection,
    );
  }

  @override
  void didUpdateWidget(covariant SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusCloudSyncSection && !oldWidget.focusCloudSyncSection) {
      _selectCategory(SettingsCategory.syncBackup);
    } else if (widget.focusMcpSection && !oldWidget.focusMcpSection) {
      _selectCategory(
        _normalizeCategory(SettingsCategory.localMcp, widget.controller),
      );
    } else if (widget.focusAiSection && !oldWidget.focusAiSection) {
      _selectCategory(SettingsCategory.aiModel);
    } else if (_selectedCategory == SettingsCategory.localMcp &&
        !widget.controller.supportsLocalMcpServer) {
      _selectCategory(SettingsCategory.general);
    }
  }

  @override
  void dispose() {
    _contentScrollController.dispose();
    super.dispose();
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
      return SettingsCategory.general;
    }
    return category;
  }

  SettingsCategory _resolveInitialCategory({
    required bool focusAi,
    required bool focusMcp,
    required bool focusCloudSync,
  }) {
    if (focusCloudSync) return SettingsCategory.syncBackup;
    if (focusMcp) {
      return _normalizeCategory(SettingsCategory.localMcp, widget.controller);
    }
    if (focusAi) return SettingsCategory.aiModel;
    return SettingsCategory.general;
  }

  void _selectCategory(SettingsCategory category) {
    final resolved = _normalizeCategory(category, widget.controller);
    if (_selectedCategory == resolved) return;
    setState(() => _selectedCategory = resolved);
    if (_contentScrollController.hasClients) {
      _contentScrollController.jumpTo(0);
    }
  }

  void _handleClose() {
    if (widget.onClose != null) {
      widget.onClose!();
    } else {
      Navigator.of(context).maybePop();
    }
  }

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
      case SettingsCategory.syncBackup:
        if (ctrl.hasPendingSyncConflict) return AetherTone.danger;
        return (ctrl.githubSyncConfig.enabled &&
                ctrl.githubSyncConfig.isConfigured)
            ? AetherTone.success
            : null;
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
        final isTouch =
            AetherTheme.metricsOf(context).density == AetherDensity.touch;
        final scheme = colors.scheme;
        final isDark = scheme.brightness == Brightness.dark;
        final hairline = settingsHairlineColor(scheme, isDark);
        final visibleNavItems = _visibleNavItems(ctrl);
        final effectiveCategory = _normalizeCategory(_selectedCategory, ctrl);
        final activeNav = visibleNavItems.firstWhere(
          (item) => item.category == effectiveCategory,
          orElse: () => visibleNavItems.first,
        );

        return Material(
          color: settingsCanvasBg(colors, isDark),
          child: Column(
            children: [
              // 顶部浮层标题栏（仅含标题与关闭按钮，重置操作下沉至各分区）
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
                      color: settingsChromeBg(colors, isDark),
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
                                    SettingsCategory.general =>
                                      GeneralSettingsSection(
                                        controller: ctrl,
                                        compact: compactContent,
                                        mobileStacked: mobileStacked,
                                      ),
                                    SettingsCategory.appearance =>
                                      AppearanceSettingsSection(
                                        controller: ctrl,
                                        compact: compactContent,
                                        mobileStacked: mobileStacked,
                                      ),
                                    SettingsCategory.aiModel =>
                                      AiSettingsSection(
                                        controller: ctrl,
                                        isDark: isDark,
                                        compact: compactContent,
                                      ),
                                    SettingsCategory.localMcp =>
                                      LocalMcpSettingsSection(
                                        controller: ctrl,
                                        isDark: isDark,
                                        compact: compactContent,
                                        isTouch: isTouch,
                                      ),
                                    SettingsCategory.syncBackup =>
                                      SyncBackupSettingsSection(
                                        controller: ctrl,
                                        isDark: isDark,
                                        compact: compactContent,
                                        onOpenProjectHistory:
                                            widget.onOpenProjectHistory,
                                        onExportWorkspaceBackup:
                                            widget.onExportWorkspaceBackup,
                                        onRestoreWorkspaceBackup:
                                            widget.onRestoreWorkspaceBackup,
                                      ),
                                    SettingsCategory.privacyAbout =>
                                      PrivacyAboutSettingsSection(
                                        controller: ctrl,
                                        mobileStacked: mobileStacked,
                                        appUpdateService:
                                            widget.appUpdateService,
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
                            color: settingsChromeBg(colors, isDark),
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
        color: settingsChromeBg(colors, isDark),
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
    final positive = settingsMutedPositiveColor(isDark);
    final danger = settingsMutedDangerColor(isDark);
    final neutralBg =
        colors.scheme.onSurface.withValues(alpha: isDark ? 0.08 : 0.06);

    Widget? badge;
    if (item.category == SettingsCategory.aiModel) {
      final ready = ctrl.isAiConfigured;
      badge = _buildStatusPill(
        label: ready ? '已配置' : '未配置密钥',
        dotColor: ready ? positive : colors.onSurfaceVariant,
        textColor: ready ? positive : colors.onSurfaceVariant,
        backgroundColor: ready
            ? positive.withValues(alpha: isDark ? 0.14 : 0.10)
            : neutralBg,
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
    } else if (item.category == SettingsCategory.syncBackup) {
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
}
