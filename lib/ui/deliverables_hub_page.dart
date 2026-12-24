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
  });

  final MindMapController controller;
  final VoidCallback onOpenAiSettings;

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

    return AetherOverlayHost(
      child: Builder(
        builder: (toastCtx) => Scaffold(
          backgroundColor: colors.surface,
          body: SafeArea(
            child: Column(
              children: [
                // 顶部栏
                Container(
                  height: 54,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerLow,
                    border: Border(
                      bottom: BorderSide(
                        color: colors.outlineVariant.withValues(alpha: 0.65),
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      AetherTooltip(
                        message: '返回工作台',
                        child: AetherIconButton(
                          icon: AetherIcons.arrowBack,
                          semanticLabel: '返回工作台',
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Icon(
                        Icons.star_rounded,
                        size: 20,
                        color: Color(0xFFF59E0B),
                      ),
                      const SizedBox(width: 6),
                      const Expanded(
                        child: Text(
                          '跨项目核心交付物汇总 & AI STAR 总结',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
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
                      const SizedBox(width: 6),
                      AetherButton(
                        key: const ValueKey('export_offline_digest_btn'),
                        label: '离线导出 Markdown',
                        leadingIcon: AetherIcons.contentCopy,
                        variant: AetherButtonVariant.outlined,
                        tone: AetherTone.neutral,
                        size: AetherControlSize.small,
                        onPressed: () =>
                            unawaited(_generateOfflineDigest(toastCtx)),
                      ),
                    ],
                  ),
                ),
                // 顶部概览指标条
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: _MetricTile(
                          label: '核心交付物 ★',
                          value: '${_items.length}',
                          accent: const Color(0xFFF59E0B),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _MetricTile(
                          label: '覆盖项目',
                          value: '${distinctProjects.length}',
                          accent: scheme.primary,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _MetricTile(
                          label: '已完成',
                          value: '$completedCount',
                          accent: const Color(0xFF10B981),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _MetricTile(
                          label: '已选参与总结',
                          value: '${_selectedItems.length}',
                          accent: const Color(0xFF7C3AED),
                        ),
                      ),
                    ],
                  ),
                ),
                // 主体双栏区
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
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
                                  16,
                                  4,
                                  16,
                                  16,
                                ),
                                child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Expanded(flex: 6, child: listPane),
                                    const SizedBox(width: 14),
                                    Expanded(flex: 5, child: starPane),
                                  ],
                                ),
                              );
                            }
                            return ListView(
                              padding: const EdgeInsets.fromLTRB(
                                16,
                                4,
                                16,
                                16,
                              ),
                              children: [
                                SizedBox(height: 360, child: listPane),
                                const SizedBox(height: 14),
                                SizedBox(height: 440, child: starPane),
                              ],
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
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
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AetherTextField(
                  controller: _searchController,
                  size: AetherControlSize.small,
                  hintText: '搜索交付物标题、项目、自定义属性或备注...',
                  leadingIcon: AetherIcons.search,
                  onChanged: (v) => setState(() => _query = v),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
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
                const SizedBox(height: 6),
                Row(
                  children: [
                    _HubFilterChip(
                      label: '全部状态',
                      selected: _statusFilter == 'all',
                      onTap: () => setState(() => _statusFilter = 'all'),
                    ),
                    const SizedBox(width: 6),
                    _HubFilterChip(
                      label: '已完成',
                      selected: _statusFilter == 'done',
                      onTap: () => setState(() => _statusFilter = 'done'),
                    ),
                    const SizedBox(width: 6),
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
          const Divider(height: 1),
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.star_border_rounded,
                            size: 36,
                            color: Color(0xFFF59E0B),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            _items.isEmpty
                                ? '还没有标记任何核心交付物 ★'
                                : '当前筛选条件下没有交付物',
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '在导图中右键任意节点选择「标记为核心交付物 ★」，或在右侧「详情」面板开启标星开关，所有跨项目关键成果会自动汇总在这里。',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                              height: 1.45,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(12),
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
                        onJump: () => Navigator.of(context).pop(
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
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    AetherIcon(
                      AetherIcons.autoAwesome,
                      size: 16,
                      color: colors.primary,
                    ),
                    const SizedBox(width: 6),
                    const Text(
                      'AI STAR 成果总结工作室',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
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
                  hintText: '可选侧重点（如：突出性能优化、跨端架构与量化收益）...',
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: AetherButton(
                        key: const ValueKey('generate_star_summary_btn'),
                        label: _generating
                            ? 'AI 正在提炼 STAR 总结...'
                            : 'AI 生成 STAR 总结 (${_selectedItems.length} 项)',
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
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 10, 6),
            child: Row(
              children: [
                SizedBox(
                  width: 146,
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
                        '勾选左侧的核心交付物后，点击「AI 生成 STAR 总结」自动提炼结构化亮点，或点击顶部「离线导出 Markdown」立即生成标准归档文本。',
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
                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 16),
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
    required this.accent,
  });

  final String label;
  final String value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 3.5,
            height: 26,
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    fontFeatures: [FontFeature.tabularFigures()],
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
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: checked
            ? scheme.primary.withValues(alpha: 0.05)
            : scheme.surfaceContainerHighest.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: checked
              ? scheme.primary.withValues(alpha: 0.35)
              : scheme.outlineVariant.withValues(alpha: 0.45),
        ),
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
              const SizedBox(width: 6),
              const Padding(
                padding: EdgeInsets.only(top: 2),
                child: Icon(
                  Icons.star_rounded,
                  size: 16,
                  color: Color(0xFFF59E0B),
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.nodeTitle.isEmpty ? '未命名交付物' : item.nodeTitle,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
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
            const SizedBox(height: 7),
            Wrap(
              spacing: 6,
              runSpacing: 5,
              children: [
                if (item.isTask)
                  _MetaPill(
                    text: item.isDone ? '已完成' : '进行中',
                    color: item.isDone
                        ? const Color(0xFF10B981)
                        : const Color(0xFFF59E0B),
                  ),
                if (item.dueDate != null && item.dueDate!.isNotEmpty)
                  _MetaPill(
                    text: '截止 ${item.dueDate}',
                    color: scheme.secondary,
                  ),
                for (final entry in item.customProps.entries)
                  _MetaPill(
                    text: '${entry.key}: ${entry.value}',
                    color: scheme.primary,
                  ),
                if (item.attachments.isNotEmpty)
                  _MetaPill(
                    text: '附件 ${item.attachments.length}',
                    color: scheme.tertiary,
                  ),
              ],
            ),
          ],
          if (item.note.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              item.note.trim(),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                color: scheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MetaPill extends StatelessWidget {
  const _MetaPill({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: color,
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
    return Material(
      color: selected
          ? scheme.primary.withValues(alpha: 0.14)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: selected
                  ? scheme.primary.withValues(alpha: 0.45)
                  : scheme.outlineVariant.withValues(alpha: 0.5),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              color: selected ? scheme.primary : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}
