import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/functional_node_bodies.dart';
import '../canvas/rich_node_body.dart';
import '../models/mind_node.dart';
import '../models/node_template.dart';
import '../state/mind_map_controller.dart';
import 'node_gallery_preview.dart';

enum _TemplateFilter {
  all('全部'),
  single('单节点'),
  subtree('子树'),
  custom('我的模板');

  const _TemplateFilter(this.label);
  final String label;
}

/// 弹出「从模板插入节点」模态框（基于官方 `showAetherDialog`，支持 3/2 列可视化预览画廊）。
Future<NodeTemplate?> showNodeTemplatePickerDialog(
  BuildContext context, {
  required List<NodeTemplate> customTemplates,
  required ValueChanged<String> onDeleteCustomTemplate,
  Color? accentColor,
}) {
  return showAetherDialog<NodeTemplate>(
    context: context,
    width: 700,
    adaptToBottomSheet: true,
    header: const Text('从模板插入节点'),
    builder: (_) => NodeTemplatePickerDialog(
      customTemplates: customTemplates,
      onDeleteCustomTemplate: onDeleteCustomTemplate,
      accentColor: accentColor,
    ),
  );
}

/// 节点模板选择器弹窗内容体（内置单节点形态 + 常用子树结构 + 我的自定义模板）。
class NodeTemplatePickerDialog extends StatefulWidget {
  const NodeTemplatePickerDialog({
    super.key,
    required this.customTemplates,
    required this.onDeleteCustomTemplate,
    this.accentColor,
  });

  final List<NodeTemplate> customTemplates;
  final ValueChanged<String> onDeleteCustomTemplate;
  final Color? accentColor;

  @override
  State<NodeTemplatePickerDialog> createState() =>
      _NodeTemplatePickerDialogState();
}

class _NodeTemplatePickerDialogState extends State<NodeTemplatePickerDialog> {
  final TextEditingController _searchController = TextEditingController();
  late List<NodeTemplate> _customList;
  String _query = '';
  _TemplateFilter _filter = _TemplateFilter.all;

  @override
  void initState() {
    super.initState();
    _customList = List<NodeTemplate>.from(widget.customTemplates);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool _matches(NodeTemplate t) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return t.name.toLowerCase().contains(q) ||
        t.description.toLowerCase().contains(q) ||
        t.primaryKind.label.toLowerCase().contains(q);
  }

  Widget _buildGrid({
    required List<NodeTemplate> items,
    required double availW,
    required Color accentColor,
    bool allowDelete = false,
  }) {
    final cols = availW >= 540 ? 3 : 2;
    final spacing = availW >= 540 ? 16.0 : 8.0;
    final tileW = (availW - spacing * (cols - 1)) / cols;
    return Wrap(
      spacing: spacing,
      runSpacing: spacing,
      children: [
        for (final tpl in items)
          SizedBox(
            width: tileW,
            child: NodeGalleryTile(
              key: ValueKey('template_item_${tpl.id}'),
              previewHeight: 96,
              preview: MiniNodeSpecPreview(
                spec: tpl.rootSpec,
                accentColor: accentColor,
              ),
              title: tpl.name,
              onTap: () => Navigator.of(context).pop(tpl),
              trailing: allowDelete
                  ? AetherPopconfirm(
                      key: ValueKey('delete_template_popconfirm_${tpl.id}'),
                      destructive: true,
                      title: '删除自定义模板',
                      description: '确定删除模板「${tpl.name}」吗？',
                      confirmText: '删除',
                      cancelText: '取消',
                      onConfirm: () {
                        widget.onDeleteCustomTemplate(tpl.id);
                        setState(() {
                          _customList.removeWhere((e) => e.id == tpl.id);
                          if (_customList.isEmpty &&
                              _filter == _TemplateFilter.custom) {
                            _filter = _TemplateFilter.all;
                          }
                        });
                      },
                      trigger: (_, open) => AetherIconButton(
                        icon: AetherIcons.delete,
                        semanticLabel: '删除模板 ${tpl.name}',
                        size: AetherControlSize.small,
                        onPressed: open,
                      ),
                    )
                  : null,
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = AetherTheme.colorsOf(context).scheme;
    final effectiveAccent = widget.accentColor ?? scheme.primary;
    final single = BuiltinNodeTemplates.all
        .where((t) => t.category == NodeTemplateCategory.single && _matches(t))
        .toList();
    final subtree = BuiltinNodeTemplates.all
        .where((t) => t.category == NodeTemplateCategory.subtree && _matches(t))
        .toList();
    final custom = _customList.where(_matches).toList();

    final showSingle =
        (_filter == _TemplateFilter.all || _filter == _TemplateFilter.single) &&
            single.isNotEmpty;
    final showSubtree =
        (_filter == _TemplateFilter.all ||
                _filter == _TemplateFilter.subtree) &&
            subtree.isNotEmpty;
    final showCustom =
        (_filter == _TemplateFilter.all || _filter == _TemplateFilter.custom) &&
            custom.isNotEmpty;

    final availableFilters = <_TemplateFilter>[
      _TemplateFilter.all,
      _TemplateFilter.single,
      _TemplateFilter.subtree,
      if (_customList.isNotEmpty) _TemplateFilter.custom,
    ];

    final maxGridH = MediaQuery.sizeOf(context).height * 0.56;

    return Column(
      key: const ValueKey('node_template_picker_dialog'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        AetherTextField(
          controller: _searchController,
          size: AetherControlSize.small,
          hintText: '搜索模板',
          leadingIcon: AetherIcons.search,
          textInputAction: TextInputAction.search,
          onChanged: (v) => setState(() => _query = v),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final f in availableFilters)
              AetherTag(
                key: ValueKey('template_filter_${f.name}'),
                label: f.label,
                size: AetherControlSize.small,
                checked: _filter == f,
                showCheckmark: false,
                onChanged: (_) => setState(() => _filter = f),
              ),
          ],
        ),
        Flexible(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxGridH),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final availW = constraints.maxWidth.isFinite
                    ? constraints.maxWidth
                    : 640.0;
                return SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (showSingle) ...[
                        if (_filter == _TemplateFilter.all) ...[
                          _sectionLabel('单节点', scheme),
                          const SizedBox(height: 8),
                        ],
                        _buildGrid(
                          items: single,
                          availW: availW,
                          accentColor: effectiveAccent,
                        ),
                        const SizedBox(height: 16),
                      ],
                      if (showSubtree) ...[
                        if (_filter == _TemplateFilter.all) ...[
                          _sectionLabel('子树', scheme),
                          const SizedBox(height: 8),
                        ],
                        _buildGrid(
                          items: subtree,
                          availW: availW,
                          accentColor: effectiveAccent,
                        ),
                        const SizedBox(height: 16),
                      ],
                      if (showCustom) ...[
                        if (_filter == _TemplateFilter.all) ...[
                          _sectionLabel('我的模板', scheme),
                          const SizedBox(height: 8),
                        ],
                        _buildGrid(
                          items: custom,
                          availW: availW,
                          accentColor: effectiveAccent,
                          allowDelete: true,
                        ),
                      ],
                      if (!showSingle && !showSubtree && !showCustom)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 40),
                          child: Center(
                            child: Text(
                              '没有匹配的模板',
                              style: TextStyle(
                                fontSize: 13,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            AetherButton(
              label: '取消',
              variant: AetherButtonVariant.text,
              tone: AetherTone.neutral,
              size: AetherControlSize.small,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ],
    );
  }

  Widget _sectionLabel(String title, ColorScheme scheme) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: scheme.onSurfaceVariant,
      ),
    );
  }
}

/// 弹出「转换节点类型」可视化预览画廊模态框（基于官方 `showAetherDialog`）。
Future<NodeKind?> showConvertNodeKindDialog(
  BuildContext context, {
  required NodeKind currentKind,
  MindNode? sourceNode,
  Color? accentColor,
}) {
  return showAetherDialog<NodeKind>(
    context: context,
    width: 700,
    adaptToBottomSheet: true,
    header: const Text('转换节点类型'),
    builder: (_) => ConvertNodeKindDialog(
      currentKind: currentKind,
      sourceNode: sourceNode,
      accentColor: accentColor,
    ),
  );
}

/// 现有节点无损类型转换画廊弹窗（支持实时预览转换结果、双击直达确认及变更说明条）。
class ConvertNodeKindDialog extends StatefulWidget {
  const ConvertNodeKindDialog({
    super.key,
    required this.currentKind,
    this.sourceNode,
    this.accentColor,
  });

  final NodeKind currentKind;
  final MindNode? sourceNode;
  final Color? accentColor;

  @override
  State<ConvertNodeKindDialog> createState() => _ConvertNodeKindDialogState();
}

class _ConvertNodeKindDialogState extends State<ConvertNodeKindDialog> {
  static const List<NodeKind> _orderedKinds = <NodeKind>[
    NodeKind.topic,
    NodeKind.checklist,
    NodeKind.code,
    NodeKind.link,
    NodeKind.metric,
    NodeKind.callout,
    NodeKind.file,
    NodeKind.image,
  ];

  late NodeKind _selectedKind;
  late Map<NodeKind, NodeKindConversionPreview> _previews;
  NodeKind? _lastTapKind;
  DateTime? _lastTapAt;

  @override
  void initState() {
    super.initState();
    _selectedKind = widget.currentKind;
    _rebuildPreviews();
  }

  @override
  void didUpdateWidget(covariant ConvertNodeKindDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentKind != widget.currentKind ||
        oldWidget.sourceNode != widget.sourceNode) {
      _selectedKind = widget.currentKind;
      _rebuildPreviews();
    }
  }

  void _rebuildPreviews() {
    final effectiveSource = widget.sourceNode ??
        MindNode(
          id: 'preview_source',
          title: '示例节点标题',
          kind: widget.currentKind,
        );
    _previews = {
      for (final kind in _orderedKinds)
        kind: previewConvertNodeKind(effectiveSource, kind),
    };
  }

  void _handleTileTap(NodeKind kind) {
    final now = DateTime.now();
    final isDoubleTap = _lastTapKind == kind &&
        _lastTapAt != null &&
        now.difference(_lastTapAt!) <= const Duration(milliseconds: 350);
    _lastTapKind = kind;
    _lastTapAt = now;

    if (isDoubleTap && kind != widget.currentKind) {
      Navigator.of(context).pop(kind);
      return;
    }
    if (_selectedKind != kind) {
      setState(() => _selectedKind = kind);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final isDark = scheme.brightness == Brightness.dark;
    final effectiveAccent = widget.accentColor ?? scheme.primary;
    final selectedPreview = _previews[_selectedKind]!;
    final canConfirm = _selectedKind != widget.currentKind;
    final maxGridH = MediaQuery.sizeOf(context).height * 0.62;
    final warnColor = isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309);

    return Column(
      key: const ValueKey('convert_node_kind_dialog'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxGridH),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final availW = constraints.maxWidth.isFinite
                    ? constraints.maxWidth
                    : 640.0;
                final cols = availW >= 540 ? 3 : 2;
                final spacing = availW >= 540 ? 16.0 : 8.0;
                final tileW = (availW - spacing * (cols - 1)) / cols;
                return SingleChildScrollView(
                  child: Wrap(
                    spacing: spacing,
                    runSpacing: spacing,
                    children: [
                      for (final kind in _orderedKinds)
                        SizedBox(
                          width: tileW,
                          child: NodeGalleryTile(
                            key: ValueKey('convert_kind_${kind.name}'),
                            previewHeight: 104,
                            selected: kind == _selectedKind,
                            preview: MiniNodeCardPreview(
                              node: _previews[kind]!.node,
                              accentColor: effectiveAccent,
                            ),
                            title: kind.label,
                            badge: kind == widget.currentKind
                                ? const AetherTag(
                                    label: '当前',
                                    size: AetherControlSize.small,
                                    outlined: true,
                                  )
                                : null,
                            onTap: () => _handleTileTap(kind),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: selectedPreview.impactSummary.isEmpty
                  ? const SizedBox.shrink()
                  : Row(
                      key: const ValueKey('convert_kind_impact_strip'),
                      children: [
                        AetherIcon(
                          iconForNodeKind(_selectedKind),
                          size: 14,
                          color: selectedPreview.usesPlaceholder
                              ? warnColor
                              : scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            selectedPreview.impactSummary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
            const SizedBox(width: 8),
            AetherButton(
              label: '取消',
              variant: AetherButtonVariant.text,
              tone: AetherTone.neutral,
              size: AetherControlSize.small,
              onPressed: () => Navigator.of(context).pop(),
            ),
            const SizedBox(width: 8),
            AetherButton(
              key: const ValueKey('confirm_convert_kind_btn'),
              label: '转换',
              size: AetherControlSize.small,
              onPressed: canConfirm
                  ? () => Navigator.of(context).pop(_selectedKind)
                  : null,
            ),
          ],
        ),
      ],
    );
  }
}

/// 功能性节点内容编辑器返回结果。
class RichNodeEditResult {
  const RichNodeEditResult({
    required this.title,
    required this.payload,
    this.note,
  });

  final String title;
  final NodePayload payload;
  final String? note;
}

/// 弹出功能性节点内容编辑模态框（基于官方 `showAetherDialog`）。
Future<RichNodeEditResult?> showRichNodeEditorDialog(
  BuildContext context, {
  required MindNode node,
}) {
  return showAetherDialog<RichNodeEditResult>(
    context: context,
    width: 480,
    adaptToBottomSheet: true,
    header: Text('编辑${node.kind.label}'),
    builder: (_) => RichNodeEditorDialog(node: node),
  );
}

/// 统一功能节点内容编辑弹窗内容体（StatefulWidget 内部托管 Controller 生命周期，杜绝退出动画期间释放报错）。
class RichNodeEditorDialog extends StatefulWidget {
  const RichNodeEditorDialog({
    super.key,
    required this.node,
  });

  final MindNode node;

  @override
  State<RichNodeEditorDialog> createState() => _RichNodeEditorDialogState();
}

class _RichNodeEditorDialogState extends State<RichNodeEditorDialog> {
  late final TextEditingController _titleCtrl;
  late final AetherTextFieldController _field1Ctrl;
  late final AetherTextFieldController _field2Ctrl;
  late final AetherTextFieldController _field3Ctrl;
  late final TextEditingController _newItemCtrl;
  late List<NodeChecklistItem> _items;
  late double _metricProgress;
  late String _calloutTone;

  @override
  void initState() {
    super.initState();
    final n = widget.node;
    final p = n.payload ?? NodePayload();
    _titleCtrl = TextEditingController(text: n.title);
    _items = List<NodeChecklistItem>.from(p.checklistItems);
    _metricProgress = (p.metricProgress ?? 0.5).clamp(0.0, 1.0);
    _calloutTone = p.calloutTone ?? 'decision';
    _newItemCtrl = TextEditingController();

    switch (n.kind) {
      case NodeKind.code:
        _field1Ctrl = AetherTextFieldController(text: p.codeLanguage ?? 'bash');
        _field2Ctrl = AetherTextFieldController(text: p.codeContent ?? '');
        _field3Ctrl = AetherTextFieldController();
      case NodeKind.link:
        _field1Ctrl = AetherTextFieldController(text: p.linkUrl ?? '');
        _field2Ctrl = AetherTextFieldController(text: p.linkDescription ?? '');
        _field3Ctrl = AetherTextFieldController();
      case NodeKind.metric:
        _field1Ctrl = AetherTextFieldController(text: p.metricValue ?? '');
        _field2Ctrl = AetherTextFieldController(text: p.metricTarget ?? '');
        _field3Ctrl = AetherTextFieldController(text: p.metricUnit ?? '');
      case NodeKind.callout:
        _field1Ctrl = AetherTextFieldController(text: n.note);
        _field2Ctrl = AetherTextFieldController();
        _field3Ctrl = AetherTextFieldController();
      default:
        _field1Ctrl = AetherTextFieldController();
        _field2Ctrl = AetherTextFieldController();
        _field3Ctrl = AetherTextFieldController();
    }
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _field1Ctrl.dispose();
    _field2Ctrl.dispose();
    _field3Ctrl.dispose();
    _newItemCtrl.dispose();
    super.dispose();
  }

  void _addChecklistItem() {
    final text = _newItemCtrl.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _items.add(
        NodeChecklistItem(
          id: 'i_${DateTime.now().microsecondsSinceEpoch}',
          text: text,
        ),
      );
      _newItemCtrl.clear();
    });
  }

  void _save() {
    final n = widget.node;
    final p = n.payload ?? NodePayload();
    final nextTitle =
        _titleCtrl.text.trim().isEmpty ? n.title : _titleCtrl.text.trim();

    switch (n.kind) {
      case NodeKind.checklist:
        if (_newItemCtrl.text.trim().isNotEmpty) {
          _addChecklistItem();
        }
        Navigator.of(context).pop(
          RichNodeEditResult(
            title: nextTitle,
            payload: p.copyWith(checklistItems: _items),
          ),
        );
      case NodeKind.code:
        Navigator.of(context).pop(
          RichNodeEditResult(
            title: nextTitle,
            payload: p.copyWith(
              codeLanguage: _field1Ctrl.text.trim().isEmpty
                  ? 'text'
                  : _field1Ctrl.text.trim(),
              codeContent: _field2Ctrl.text,
            ),
          ),
        );
      case NodeKind.link:
        final rawUrl = _field1Ctrl.text.trim();
        final parsedHost = Uri.tryParse(rawUrl)?.host ?? '';
        Navigator.of(context).pop(
          RichNodeEditResult(
            title: nextTitle,
            payload: p.copyWith(
              linkUrl: rawUrl,
              linkDomain: parsedHost.isEmpty ? null : parsedHost,
              linkDescription: _field2Ctrl.text.trim(),
            ),
          ),
        );
      case NodeKind.metric:
        Navigator.of(context).pop(
          RichNodeEditResult(
            title: nextTitle,
            payload: p.copyWith(
              metricValue: _field1Ctrl.text.trim(),
              metricTarget: _field2Ctrl.text.trim(),
              metricUnit: _field3Ctrl.text.trim(),
              metricProgress: _metricProgress,
            ),
          ),
        );
      case NodeKind.callout:
        Navigator.of(context).pop(
          RichNodeEditResult(
            title: nextTitle,
            payload: p.copyWith(calloutTone: _calloutTone),
            note: _field1Ctrl.text.trim(),
          ),
        );
      default:
        Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.node;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      key: const ValueKey('rich_node_editor_dialog'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        AetherTextField(
          controller: _titleCtrl,
          hintText: '节点标题',
          textInputAction: TextInputAction.next,
        ),
        if (n.kind == NodeKind.checklist) ...[
          Row(
            children: [
              Expanded(
                child: AetherTextField(
                  controller: _newItemCtrl,
                  hintText: '输入新清单项并按回车添加...',
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _addChecklistItem(),
                ),
              ),
              const SizedBox(width: 8),
              AetherButton(
                label: '添加',
                size: AetherControlSize.small,
                onPressed: _addChecklistItem,
              ),
            ],
          ),
          for (var i = 0; i < _items.length; i++)
            Row(
              children: [
                AetherCheckBox(
                  value: _items[i].isDone,
                  size: AetherControlSize.small,
                  onChanged: (v) => setState(() {
                    _items[i] = _items[i].copyWith(isDone: v ?? false);
                  }),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(_items[i].text)),
                AetherIconButton(
                  icon: AetherIcons.delete,
                  semanticLabel: '删除清单项',
                  size: AetherControlSize.small,
                  onPressed: () => setState(() => _items.removeAt(i)),
                ),
              ],
            ),
        ],
        if (n.kind == NodeKind.code) ...[
          AetherTextField(
            controller: _field1Ctrl,
            label: '语言标识',
            hintText: 'dart / bash / sql / json',
            textInputAction: TextInputAction.next,
          ),
          AetherTextArea(
            controller: _field2Ctrl,
            label: '代码或命令片段',
            monospace: true,
            autoGrow: true,
            minLines: 4,
            maxLines: 8,
            showCounter: false,
            hintText: '输入代码或命令片段...',
          ),
        ],
        if (n.kind == NodeKind.link) ...[
          AetherTextField(
            controller: _field1Ctrl,
            hintText: 'https://...',
            leadingIcon: AetherIcons.link,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.next,
          ),
          AetherTextArea(
            controller: _field2Ctrl,
            autoGrow: true,
            minLines: 2,
            maxLines: 4,
            showCounter: false,
            hintText: '简短摘要或用途说明（可选）',
          ),
        ],
        if (n.kind == NodeKind.metric) ...[
          Row(
            children: [
              Expanded(
                child: AetherTextField(
                  controller: _field1Ctrl,
                  hintText: '当前值（如 98.5）',
                  textInputAction: TextInputAction.next,
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 100,
                child: AetherTextField(
                  controller: _field3Ctrl,
                  hintText: '单位（%）',
                  textInputAction: TextInputAction.next,
                ),
              ),
            ],
          ),
          AetherTextField(
            controller: _field2Ctrl,
            hintText: '目标值（如 99.9，可选）',
            textInputAction: TextInputAction.done,
          ),
          Row(
            children: [
              const Text('达成进度', style: TextStyle(fontSize: 12)),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: AetherSlider(
                  value: _metricProgress,
                  min: 0,
                  max: 1,
                  size: AetherControlSize.small,
                  onChanged: (v) => setState(() => _metricProgress = v),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  '${(_metricProgress * 100).round()}%',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        ],
        if (n.kind == NodeKind.callout) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final tone in const ['decision', 'risk', 'blocked', 'idea'])
                AetherTag(
                  label: describeCalloutTone(tone, isDark).label,
                  checked: _calloutTone == tone,
                  onPressed: () => setState(() => _calloutTone = tone),
                ),
            ],
          ),
          AetherTextArea(
            controller: _field1Ctrl,
            autoGrow: true,
            minLines: 3,
            maxLines: 6,
            showCounter: false,
            hintText: '输入决策依据、风险点或待确认事项...',
          ),
        ],
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          spacing: 8,
          children: [
            AetherButton(
              label: '取消',
              variant: AetherButtonVariant.text,
              tone: AetherTone.neutral,
              size: AetherControlSize.small,
              onPressed: () => Navigator.of(context).pop(),
            ),
            AetherButton(
              label: '保存',
              variant: AetherButtonVariant.filled,
              size: AetherControlSize.small,
              onPressed: _save,
            ),
          ],
        ),
      ],
    );
  }
}
