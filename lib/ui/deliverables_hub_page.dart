import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/markdown_node_content.dart';
import '../models/mind_map_project.dart';
import '../state/mind_map_controller.dart';
import 'app_update_dialog.dart';
import 'exmind_tooltip.dart';

/// 点击交付物「定位到导图」时返回给工作台的跨项目跳转目标。
class DeliverableJumpTarget {
  const DeliverableJumpTarget({
    required this.projectId,
    required this.nodeId,
  });

  final String projectId;
  final String nodeId;
}

/// 跨项目核心交付物（★）汇总与 AI STAR 总结工作室。
class DeliverablesHubPage extends StatefulWidget {
  const DeliverablesHubPage({
    super.key,
    required this.controller,
    required this.onOpenAiSettings,
    this.onClose,
    this.onJumpToDeliverable,
  });

  final MindMapController controller;
  final VoidCallback onOpenAiSettings;
  final VoidCallback? onClose;
  final ValueChanged<DeliverableJumpTarget>? onJumpToDeliverable;

  @override
  State<DeliverablesHubPage> createState() => _DeliverablesHubPageState();
}

class _DeliverablesHubPageState extends State<DeliverablesHubPage> {
  static const List<String> _starStyles = <String>[
    '简历 STAR 亮点',
    '周/月报复盘',
    '项目结项汇报',
  ];

  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _focusController = TextEditingController();

  bool _loading = true;
  bool _generating = false;
  bool _previewMarkdown = true;
  int _styleIndex = 0;
  String _query = '';
  String? _projectFilterId;
  String _statusFilter = 'all'; // all / done / active
  List<DeliverableSummaryItem> _items = const <DeliverableSummaryItem>[];
  final Set<String> _selectedKeys = <String>{};
  String _outputMarkdown = '';

  @override
  void initState() {
    super.initState();
    unawaited(_reload());
  }

  @override
  void dispose() {
    _searchController.dispose();
    _focusController.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    try {
      final loaded = await widget.controller.loadAllProjectsDeliverables();
      if (!mounted) return;
      setState(() {
        _items = loaded;
        _selectedKeys
          ..clear()
          ..addAll(loaded.map((e) => e.selectionKey));
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<DeliverableSummaryItem> get _filteredItems {
    final q = _query.trim().toLowerCase();
    return _items.where((item) {
      if (_projectFilterId != null && item.projectId != _projectFilterId) {
        return false;
      }
      if (_statusFilter == 'done' && !item.isDone) return false;
      if (_statusFilter == 'active' && item.isDone) return false;
      if (q.isEmpty) return true;
      if (item.nodeTitle.toLowerCase().contains(q)) return true;
      if (item.projectName.toLowerCase().contains(q)) return true;
      if (item.note.toLowerCase().contains(q)) return true;
      for (final entry in item.customProps.entries) {
        if (entry.key.toLowerCase().contains(q) ||
            entry.value.toLowerCase().contains(q)) {
          return true;
        }
      }
      return false;
    }).toList();
  }

  List<DeliverableSummaryItem> get _selectedItems =>
      _items.where((e) => _selectedKeys.contains(e.selectionKey)).toList();

  Future<void> _generateOfflineDigest(BuildContext toastCtx) async {
    final chosen = _selectedItems;
    if (chosen.isEmpty) {
      AetherToastManager.of(toastCtx).show(
        '请至少勾选 1 个核心交付物',
        tone: AetherFeedbackTone.warning,
      );
      return;
    }
    final md = widget.controller.buildDeliverablesMarkdownDigest(chosen);
    setState(() {
      _outputMarkdown = md;
      _previewMarkdown = true;
    });
    await Clipboard.setData(ClipboardData(text: md));
    if (!toastCtx.mounted) return;
    AetherToastManager.of(toastCtx).show(
      '已整理 ${chosen.length} 项交付物为 Markdown 并复制到剪贴板',
      tone: AetherFeedbackTone.success,
    );
  }

  Future<void> _generateAiStarSummary(BuildContext toastCtx) async {
    if (_generating) return;
    final chosen = _selectedItems;
    if (chosen.isEmpty) {
      AetherToastManager.of(toastCtx).show(
        '请至少勾选 1 个核心交付物后再生成 STAR 总结',
        tone: AetherFeedbackTone.warning,
      );
      return;
    }
    if (!widget.controller.isAiConfigured) {
      AetherToastManager.of(toastCtx).show(
        '请先配置 AI 接口密钥后再生成 STAR 总结（也可先使用离线 Markdown 导出）',
        tone: AetherFeedbackTone.warning,
      );
      widget.onOpenAiSettings();
      return;
    }
    setState(() => _generating = true);
    try {
      final result = await widget.controller.generateDeliverablesStarSummary(
        items: chosen,
        styleLabel: _starStyles[_styleIndex],
        customFocus: _focusController.text,
      );
      if (!mounted) return;
      setState(() {
        _outputMarkdown = result;
        _previewMarkdown = true;
      });
      if (toastCtx.mounted) {
        AetherToastManager.of(toastCtx).show(
          'AI STAR 总结已生成（覆盖 ${chosen.length} 项核心交付物）',
          tone: AetherFeedbackTone.success,
        );
      }
    } catch (error) {
      if (!mounted) return;
      if (toastCtx.mounted) {
        AetherToastManager.of(toastCtx).show(
          error.toString(),
          tone: AetherFeedbackTone.danger,
        );
      }
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _copyOutput(BuildContext toastCtx) async {
    if (_outputMarkdown.trim().isEmpty) return;
    await Clipboard.setData(ClipboardData(text: _outputMarkdown));
    if (!toastCtx.mounted) return;
    AetherToastManager.of(toastCtx).show(
      '已复制总结 Markdown 到剪贴板',
      tone: AetherFeedbackTone.success,
    );
  }

  void _handleClose() {
    if (widget.onClose != null) {
      widget.onClose!();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  void _handleJump(DeliverableJumpTarget target) {
    if (widget.onJumpToDeliverable != null) {
      widget.onJumpToDeliverable!(target);
    } else {
      Navigator.of(context).maybePop(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final isTouch =
        AetherTheme.metricsOf(context).density == AetherDensity.touch;
    final scheme = colors.scheme;
    final filtered = _filteredItems;
    final distinctProjects = <String, String>{};
    for (final item in _items) {
      distinctProjects[item.projectId] = item.projectName;
    }
    final completedCount = _items.where((e) => e.isDone).length;

    return Builder(
      builder: (toastCtx) => Material(
        color: colors.surface,
        child: LayoutBuilder(
          builder: (context, outerConstraints) {
            final isCompact = outerConstraints.maxWidth < 600;
            final outerPadH = isCompact ? 12.0 : 24.0;

            return Column(
              children: [
                // 顶部栏（居中悬浮层规范：左侧标识标题，右侧操作 + 关闭按钮）
                Container(
                  height: 56,
                  padding: EdgeInsets.symmetric(horizontal: isCompact ? 12 : 16),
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
                        AetherIcons.workspacePremium,
                        size: 18,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isCompact
                              ? '核心交付物'
                              : '跨项目核心交付物汇总 & AI STAR 总结',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ),
                      if (isCompact)
                        ExMindTooltip(
                          message: '刷新',
                          child: AetherIconButton(
                            icon: AetherIcons.refresh,
                            semanticLabel: '刷新',
                            size: AetherControlSize.small,
                            onPressed: _loading ? null : _reload,
                          ),
                        )
                      else
                        AetherButton(
                          label: '刷新',
                          leadingIcon: AetherIcons.refresh,
                          variant: AetherButtonVariant.text,
                          tone: AetherTone.neutral,
                          size: AetherControlSize.small,
                          onPressed: _loading ? null : _reload,
                        ),
                      SizedBox(width: isCompact ? 6 : 8),
                      AetherButton(
                        key: const ValueKey('export_offline_digest_btn'),
                        label: isCompact ? '导出 MD' : '离线导出 Markdown',
                        leadingIcon: AetherIcons.contentCopy,
                        variant: AetherButtonVariant.outlined,
                        tone: AetherTone.neutral,
                        size: AetherControlSize.small,
                        onPressed: () =>
                            unawaited(_generateOfflineDigest(toastCtx)),
                      ),
                      SizedBox(width: isCompact ? 6 : 8),
                      ExMindTooltip(
                        message: '关闭 (Esc)',
                        child: AetherIconButton(
                          key: const ValueKey('close_deliverables_overlay_btn'),
                          icon: AetherIcons.close,
                          semanticLabel: '返回工作台',
                          size: AetherControlSize.small,
                          onPressed: _handleClose,
                        ),
                      ),
                    ],
                  ),
                ),
                // 顶部等宽 KPI 概览条（纯中性表面 + 8px 栅格 + 等宽数字，窄屏自动切 2×2）
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    outerPadH,
                    isCompact ? 12 : 16,
                    outerPadH,
                    8,
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final tiles = <Widget>[
                        _MetricTile(
                          label: '核心交付物',
                          value: '${_items.length}',
                          emphasize: true,
                        ),
                        _MetricTile(
                          label: '覆盖项目',
                          value: '${distinctProjects.length}',
                        ),
                        _MetricTile(
                          label: '已完成',
                          value: '$completedCount',
                        ),
                        _MetricTile(
                          label: '已选汇总',
                          value: '${_selectedItems.length}',
                        ),
                      ];
                      if (constraints.maxWidth >= 640) {
                        return Row(
                          children: [
                            Expanded(child: tiles[0]),
                            const SizedBox(width: 12),
                            Expanded(child: tiles[1]),
                            const SizedBox(width: 12),
                            Expanded(child: tiles[2]),
                            const SizedBox(width: 12),
                            Expanded(child: tiles[3]),
                          ],
                        );
                      }
                      return Column(
                        children: [
                          Row(
                            children: [
                              Expanded(child: tiles[0]),
                              const SizedBox(width: 12),
                              Expanded(child: tiles[1]),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(child: tiles[2]),
                              const SizedBox(width: 12),
                              Expanded(child: tiles[3]),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
                ),
                // 主体双栏区（宽屏 24px 外边距双栏；窄屏 12px 外边距纵向滚动）
                Expanded(
                  child: _loading
                      ? const Center(child: AetherBusyIndicator(size: 26))
                      : LayoutBuilder(
                          builder: (context, constraints) {
                            final wide = constraints.maxWidth >= 900;
                            final listPane = _buildDeliverablesListPane(
                              context,
                              filtered: filtered,
                              distinctProjects: distinctProjects,
                            );
                            final starPane = _buildStarStudioPane(
                              context,
                              toastCtx: toastCtx,
                            );
                            if (wide) {
                              return Padding(
                                padding: EdgeInsets.fromLTRB(
                                  outerPadH,
                                  8,
                                  outerPadH,
                                  24,
                                ),
                                child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Expanded(flex: 6, child: listPane),
                                    const SizedBox(width: 16),
                                    Expanded(flex: 5, child: starPane),
                                  ],
                                ),
                              );
                            }
                            return ListView(
                              padding: EdgeInsets.fromLTRB(
                                outerPadH,
                                8,
                                outerPadH,
                                isCompact ? 16 : 24,
                              ),
                              children: [
                                SizedBox(
                                  height: isTouch ? 420 : 360,
                                  child: listPane,
                                ),
                                const SizedBox(height: 16),
                                SizedBox(
                                  height: isTouch ? 480 : 440,
                                  child: starPane,
                                ),
                              ],
                            );
                          },
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildDeliverablesListPane(
    BuildContext context, {
    required List<DeliverableSummaryItem> filtered,
    required Map<String, String> distinctProjects,
  }) {
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;

    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: scheme.onSurface.withValues(alpha: 0.07),
        ),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AetherTextField(
                  controller: _searchController,
                  size: AetherControlSize.small,
                  hintText: '搜索交付物、项目、属性或备注...',
                  leadingIcon: AetherIcons.search,
                  clearable: true,
                  textInputAction: TextInputAction.search,
                  scrollPadding: const EdgeInsets.only(bottom: 96),
                  onChanged: (v) => setState(() => _query = v),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    AetherTag(
                      label: '全部项目',
                      checked: _projectFilterId == null,
                      onChanged: (_) => setState(() => _projectFilterId = null),
                      showCheckmark: false,
                      size: AetherControlSize.small,
                    ),
                    for (final entry in distinctProjects.entries)
                      AetherTag(
                        label: entry.value,
                        checked: _projectFilterId == entry.key,
                        onChanged: (_) =>
                            setState(() => _projectFilterId = entry.key),
                        showCheckmark: false,
                        size: AetherControlSize.small,
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          AetherTag(
                            label: '全部状态',
                            checked: _statusFilter == 'all',
                            onChanged: (_) =>
                                setState(() => _statusFilter = 'all'),
                            showCheckmark: false,
                            size: AetherControlSize.small,
                          ),
                          AetherTag(
                            label: '已完成',
                            checked: _statusFilter == 'done',
                            onChanged: (_) =>
                                setState(() => _statusFilter = 'done'),
                            showCheckmark: false,
                            size: AetherControlSize.small,
                          ),
                          AetherTag(
                            label: '进行中',
                            checked: _statusFilter == 'active',
                            onChanged: (_) =>
                                setState(() => _statusFilter = 'active'),
                            showCheckmark: false,
                            size: AetherControlSize.small,
                          ),
                        ],
                      ),
                      Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          AetherButton(
                            label: '全选当前',
                            variant: AetherButtonVariant.text,
                            tone: AetherTone.neutral,
                            size: AetherControlSize.small,
                            onPressed: filtered.isEmpty
                                ? null
                                : () => setState(() {
                                      _selectedKeys.addAll(
                                        filtered.map((e) => e.selectionKey),
                                      );
                                    }),
                          ),
                          AetherButton(
                            label: '清空',
                            variant: AetherButtonVariant.text,
                            tone: AetherTone.neutral,
                            size: AetherControlSize.small,
                            onPressed: _selectedKeys.isEmpty
                                ? null
                                : () => setState(_selectedKeys.clear),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const AetherDivider(),
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: AetherEmptyState(
                        illustration: AetherIcon(
                          AetherIcons.workspacePremium,
                          size: 32,
                          color:
                              scheme.onSurfaceVariant.withValues(alpha: 0.45),
                        ),
                        title: _items.isEmpty ? '暂无核心交付物' : '当前筛选无结果',
                        description:
                            '在节点右键菜单或右侧「详情」中开启核心交付物标记，跨项目成果将自动汇总至此。',
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final item = filtered[index];
                      final checked = _selectedKeys.contains(item.selectionKey);
                      return _DeliverableCard(
                        item: item,
                        checked: checked,
                        onToggleChecked: () {
                          setState(() {
                            if (!checked) {
                              _selectedKeys.add(item.selectionKey);
                            } else {
                              _selectedKeys.remove(item.selectionKey);
                            }
                          });
                        },
                        onJump: () => _handleJump(
                          DeliverableJumpTarget(
                            projectId: item.projectId,
                            nodeId: item.nodeId,
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildStarStudioPane(
    BuildContext context, {
    required BuildContext toastCtx,
  }) {
    final colors = AetherTheme.colorsOf(context);
    final isTouch =
        AetherTheme.metricsOf(context).density == AetherDensity.touch;
    final scheme = colors.scheme;

    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: scheme.onSurface.withValues(alpha: 0.07),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    AetherIcon(
                      AetherIcons.description,
                      size: 16,
                      color: colors.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'STAR 总结',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                AetherSegmentedControl<int>(
                  size: AetherControlSize.small,
                  value: _styleIndex,
                  onChanged: (idx) => setState(() => _styleIndex = idx),
                  segments: const [
                    AetherSegment<int>(value: 0, label: '简历 STAR'),
                    AetherSegment<int>(value: 1, label: '周/月报'),
                    AetherSegment<int>(value: 2, label: '结项汇报'),
                  ],
                ),
                const SizedBox(height: 8),
                AetherTextField(
                  controller: _focusController,
                  size: AetherControlSize.small,
                  hintText: '可选侧重点（如：性能优化、跨端架构与量化结果）',
                  clearable: true,
                  textInputAction: TextInputAction.done,
                  scrollPadding: const EdgeInsets.only(bottom: 96),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: AetherButton(
                        key: const ValueKey('generate_star_summary_btn'),
                        label: _generating
                            ? '正在生成 STAR 总结...'
                            : '生成 STAR 总结 (${_selectedItems.length} 项)',
                        leadingIcon: AetherIcons.autoAwesome,
                        variant: AetherButtonVariant.filled,
                        size: AetherControlSize.small,
                        loading: _generating,
                        onPressed: _generating
                            ? null
                            : () => unawaited(_generateAiStarSummary(toastCtx)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const AetherDivider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: isTouch ? 196 : 184,
                    child: AetherSegmentedControl<bool>(
                      size: AetherControlSize.small,
                      value: _previewMarkdown,
                      onChanged: (v) => setState(() => _previewMarkdown = v),
                      segments: const [
                        AetherSegment<bool>(value: true, label: '渲染预览'),
                        AetherSegment<bool>(value: false, label: 'Markdown'),
                      ],
                    ),
                  ),
                  AetherButton(
                    label: '复制结果',
                    leadingIcon: AetherIcons.contentCopy,
                    variant: AetherButtonVariant.text,
                    tone: AetherTone.neutral,
                    size: AetherControlSize.small,
                    onPressed: _outputMarkdown.trim().isEmpty
                        ? null
                        : () => unawaited(_copyOutput(toastCtx)),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: _outputMarkdown.trim().isEmpty
                ? Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: AetherEmptyState(
                        illustration: AetherIcon(
                          AetherIcons.autoAwesome,
                          size: 32,
                          color:
                              scheme.onSurfaceVariant.withValues(alpha: 0.45),
                        ),
                        title: '尚未生成总结',
                        description:
                            '勾选左侧交付物后点击「生成 STAR 总结」，或点击右上角「离线导出 Markdown」导出归档。',
                      ),
                    ),
                  )
                : SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: _previewMarkdown
                        ? MarkdownNodeContent(
                            source: _outputMarkdown,
                            baseStyle: TextStyle(
                              fontSize: 13,
                              height: 1.55,
                              color: scheme.onSurface,
                            ),
                            accentColor: scheme.primary,
                            selectable: true,
                            onTapLink: (url) => unawaited(
                              openMarkdownExternalLink(context, url),
                            ),
                          )
                        : SelectableText(
                            _outputMarkdown,
                            style: TextStyle(
                              fontSize: 12.2,
                              fontFamily: 'monospace',
                              height: 1.5,
                              color: scheme.onSurface,
                            ),
                          ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    this.emphasize = false,
  });

  final String label;
  final String value;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    final scheme = AetherTheme.colorsOf(context).scheme;
    return AetherCard(
      variant: AetherCardVariant.filled,
      compact: true,
      magneticHover: false,
      elevateOnHover: false,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
                color: emphasize ? scheme.primary : scheme.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DeliverableCard extends StatelessWidget {
  const _DeliverableCard({
    required this.item,
    required this.checked,
    required this.onToggleChecked,
    required this.onJump,
  });

  final DeliverableSummaryItem item;
  final bool checked;
  final VoidCallback onToggleChecked;
  final VoidCallback onJump;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isTouch =
        AetherTheme.metricsOf(context).density == AetherDensity.touch;

    return AetherCard(
      variant: AetherCardVariant.outlined,
      selected: checked,
      magneticHover: false,
      elevateOnHover: false,
      padding: const EdgeInsets.all(12),
      onPressed: onToggleChecked,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.only(top: isTouch ? 2 : 1),
                child: AetherCheckBox(
                  value: checked,
                  size: AetherControlSize.small,
                  onChanged: (_) => onToggleChecked(),
                ),
              ),
              SizedBox(width: isTouch ? 10 : 8),
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: AetherIcon(
                  AetherIcons.workspacePremium,
                  size: 14,
                  color: scheme.primary,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.nodeTitle.isEmpty ? '未命名交付物' : item.nodeTitle,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${item.projectName}${item.pathTitles.length > 1 ? ' · ${item.pathTitles.join(' > ')}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              AetherButton(
                label: '定位',
                leadingIcon: AetherIcons.myLocation,
                variant: AetherButtonVariant.text,
                tone: AetherTone.neutral,
                size: AetherControlSize.small,
                onPressed: onJump,
              ),
            ],
          ),
          if (item.customProps.isNotEmpty ||
              item.isTask ||
              item.dueDate != null ||
              item.attachments.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (item.isTask)
                  AetherTag(
                    label: item.isDone ? '已完成' : '进行中',
                    size: AetherControlSize.small,
                    tone: item.isDone ? AetherTone.success : AetherTone.warning,
                  ),
                if (item.dueDate != null && item.dueDate!.isNotEmpty)
                  AetherTag(
                    label: '截止 ${item.dueDate}',
                    size: AetherControlSize.small,
                    tone: AetherTone.neutral,
                  ),
                for (final entry in item.customProps.entries)
                  AetherTag(
                    label: '${entry.key}: ${entry.value}',
                    size: AetherControlSize.small,
                    tone: AetherTone.neutral,
                  ),
                if (item.attachments.isNotEmpty)
                  AetherTag(
                    label: '附件 ${item.attachments.length}',
                    size: AetherControlSize.small,
                    tone: AetherTone.neutral,
                  ),
              ],
            ),
          ],
          if (item.note.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              stripMarkdownToPlainText(item.note),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                color: scheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
