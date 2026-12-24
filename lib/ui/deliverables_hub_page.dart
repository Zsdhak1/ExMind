import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/markdown_node_content.dart';
import '../models/mind_map_project.dart';
import '../state/mind_map_controller.dart';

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
        child: Column(
          children: [
            // 顶部栏（居中悬浮层规范：左侧标识标题，右侧操作 + 关闭按钮）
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
                    AetherIcons.star,
                    size: 18,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      '跨项目核心交付物汇总 & AI STAR 总结',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                  AetherButton(
                    label: '刷新',
                    leadingIcon: AetherIcons.refresh,
                    variant: AetherButtonVariant.text,
                    tone: AetherTone.neutral,
                    size: AetherControlSize.small,
                    onPressed: _loading ? null : _reload,
                  ),
                  const SizedBox(width: 8),
                  AetherButton(
                    key: const ValueKey('export_offline_digest_btn'),
                    label: '离线导出 Markdown',
                    leadingIcon: AetherIcons.contentCopy,
                    variant: AetherButtonVariant.outlined,
                    tone: AetherTone.neutral,
                    size: AetherControlSize.small,
                    onPressed: () => unawaited(_generateOfflineDigest(toastCtx)),
                  ),
                  const SizedBox(width: 8),
                  AetherTooltip(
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
                // 顶部等宽 KPI 概览条（纯中性表面 + 8px 栅格 + 等宽数字，去彩色竖条模板味）
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: _MetricTile(
                          label: '核心交付物',
                          value: '${_items.length}',
                          emphasize: true,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: _MetricTile(
                          label: '覆盖项目',
                          value: '${distinctProjects.length}',
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: _MetricTile(
                          label: '已完成',
                          value: '$completedCount',
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: _MetricTile(
                          label: '已选汇总',
                          value: '${_selectedItems.length}',
                        ),
                      ),
                    ],
                  ),
                ),
                // 主体双栏区（严格 16px 模块间距、24px 外边距）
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
                                padding: const EdgeInsets.fromLTRB(
                                  24,
                                  8,
                                  24,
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
                              padding: const EdgeInsets.fromLTRB(
                                24,
                                8,
                                24,
                                24,
                              ),
                              children: [
                                SizedBox(height: 360, child: listPane),
                                const SizedBox(height: 16),
                                SizedBox(height: 440, child: starPane),
                              ],
                            );
                          },
                        ),
                ),
          ],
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
                  onChanged: (v) => setState(() => _query = v),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _HubFilterChip(
                      label: '全部项目',
                      selected: _projectFilterId == null,
                      onTap: () => setState(() => _projectFilterId = null),
                    ),
                    for (final entry in distinctProjects.entries)
                      _HubFilterChip(
                        label: entry.value,
                        selected: _projectFilterId == entry.key,
                        onTap: () =>
                            setState(() => _projectFilterId = entry.key),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    _HubFilterChip(
                      label: '全部状态',
                      selected: _statusFilter == 'all',
                      onTap: () => setState(() => _statusFilter = 'all'),
                    ),
                    const SizedBox(width: 8),
                    _HubFilterChip(
                      label: '已完成',
                      selected: _statusFilter == 'done',
                      onTap: () => setState(() => _statusFilter = 'done'),
                    ),
                    const SizedBox(width: 8),
                    _HubFilterChip(
                      label: '进行中',
                      selected: _statusFilter == 'active',
                      onTap: () => setState(() => _statusFilter = 'active'),
                    ),
                    const Spacer(),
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
          Divider(
            height: 1,
            color: scheme.onSurface.withValues(alpha: 0.06),
          ),
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AetherIcon(
                            AetherIcons.star,
                            size: 28,
                            color: scheme.onSurfaceVariant
                                .withValues(alpha: 0.45),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _items.isEmpty ? '暂无核心交付物' : '当前筛选无结果',
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '在节点右键菜单或右侧「详情」中开启核心交付物标记，跨项目成果将自动汇总至此。',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                              height: 1.5,
                            ),
                          ),
                        ],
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
                    const Text(
                      'STAR 总结',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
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
          Divider(
            height: 1,
            color: scheme.onSurface.withValues(alpha: 0.06),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
            child: Row(
              children: [
                SizedBox(
                  width: 148,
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
                const Spacer(),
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
          Expanded(
            child: _outputMarkdown.trim().isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        '勾选左侧交付物后点击「生成 STAR 总结」，或点击右上角「离线导出 Markdown」导出归档。',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                          height: 1.5,
                        ),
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
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: scheme.onSurface.withValues(alpha: 0.06),
        ),
      ),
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
    final isDark = scheme.brightness == Brightness.dark;
    final doneColor =
        isDark ? const Color(0xFF34D399) : const Color(0xFF047857);
    final activeColor =
        isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: checked
            ? scheme.primary.withValues(alpha: isDark ? 0.10 : 0.06)
            : scheme.surfaceContainerHighest.withValues(alpha: 0.34),
        borderRadius: BorderRadius.circular(12),
        border: checked
            ? Border.all(
                color: scheme.primary.withValues(alpha: 0.28),
              )
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: AetherCheckBox(
                  value: checked,
                  size: AetherControlSize.small,
                  onChanged: (_) => onToggleChecked(),
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: AetherIcon(
                  AetherIcons.star,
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
              AetherButton(
                label: '定位',
                leadingIcon: AetherIcons.openInNew,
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
                  _MetaPill(
                    text: item.isDone ? '已完成' : '进行中',
                    foreground: item.isDone ? doneColor : activeColor,
                    background: (item.isDone ? doneColor : activeColor)
                        .withValues(alpha: isDark ? 0.14 : 0.10),
                  ),
                if (item.dueDate != null && item.dueDate!.isNotEmpty)
                  _MetaPill(
                    text: '截止 ${item.dueDate}',
                    foreground: scheme.onSurfaceVariant,
                    background:
                        scheme.surfaceContainerHighest.withValues(alpha: 0.7),
                  ),
                for (final entry in item.customProps.entries)
                  _MetaPill(
                    text: '${entry.key}: ${entry.value}',
                    foreground: scheme.onSurface,
                    background:
                        scheme.surfaceContainerHighest.withValues(alpha: 0.7),
                  ),
                if (item.attachments.isNotEmpty)
                  _MetaPill(
                    text: '附件 ${item.attachments.length}',
                    foreground: scheme.onSurfaceVariant,
                    background:
                        scheme.surfaceContainerHighest.withValues(alpha: 0.7),
                  ),
              ],
            ),
          ],
          if (item.note.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              item.note.trim(),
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

class _MetaPill extends StatelessWidget {
  const _MetaPill({
    required this.text,
    required this.foreground,
    required this.background,
  });

  final String text;
  final Color foreground;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          color: foreground,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

class _HubFilterChip extends StatelessWidget {
  const _HubFilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    return Material(
      color: selected
          ? scheme.primary.withValues(alpha: isDark ? 0.18 : 0.12)
          : scheme.surfaceContainerHighest.withValues(alpha: 0.45),
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? scheme.primary : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}
