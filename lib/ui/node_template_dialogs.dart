import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/functional_node_bodies.dart';
import '../canvas/rich_node_body.dart';
import '../models/mind_node.dart';
import '../models/node_template.dart';

/// 节点模板选择器弹窗（内置单节点形态 + 常用子树结构 + 我的自定义模板）。
class NodeTemplatePickerDialog extends StatefulWidget {
  const NodeTemplatePickerDialog({
    super.key,
    required this.customTemplates,
    required this.onDeleteCustomTemplate,
  });

  final List<NodeTemplate> customTemplates;
  final ValueChanged<String> onDeleteCustomTemplate;

  @override
  State<NodeTemplatePickerDialog> createState() =>
      _NodeTemplatePickerDialogState();
}

class _NodeTemplatePickerDialogState extends State<NodeTemplatePickerDialog> {
  final TextEditingController _searchController = TextEditingController();
  late List<NodeTemplate> _customList;
  String _query = '';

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

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final single = BuiltinNodeTemplates.all
        .where((t) => t.category == NodeTemplateCategory.single && _matches(t))
        .toList();
    final subtree = BuiltinNodeTemplates.all
        .where((t) => t.category == NodeTemplateCategory.subtree && _matches(t))
        .toList();
    final custom = _customList.where(_matches).toList();

    return AlertDialog(
      key: const ValueKey('node_template_picker_dialog'),
      title: const Text('从模板插入节点'),
      content: SizedBox(
        width: 520,
        height: 440,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AetherTextField(
              controller: _searchController,
              size: AetherControlSize.small,
              hintText: '搜索模板名称或类型...',
              leadingIcon: AetherIcons.search,
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: ListView(
                children: [
                  if (single.isNotEmpty) ...[
                    _sectionLabel('单节点形态', scheme),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final tpl in single) _buildCard(tpl, scheme),
                      ],
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (subtree.isNotEmpty) ...[
                    _sectionLabel('常用子树结构', scheme),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final tpl in subtree) _buildCard(tpl, scheme),
                      ],
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (custom.isNotEmpty) ...[
                    _sectionLabel('我的自定义模板', scheme),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final tpl in custom)
                          _buildCard(tpl, scheme, allowDelete: true),
                      ],
                    ),
                  ],
                  if (single.isEmpty && subtree.isEmpty && custom.isEmpty)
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
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
      ],
    );
  }

  Widget _sectionLabel(String title, ColorScheme scheme) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        color: scheme.onSurfaceVariant,
      ),
    );
  }

  Widget _buildCard(
    NodeTemplate tpl,
    ColorScheme scheme, {
    bool allowDelete = false,
  }) {
    final isDark = scheme.brightness == Brightness.dark;
    return SizedBox(
      width: 248,
      child: Material(
        color: isDark
            ? scheme.surfaceContainerHigh
            : scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          key: ValueKey('template_item_${tpl.id}'),
          borderRadius: BorderRadius.circular(10),
          onTap: () => Navigator.of(context).pop(tpl),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: scheme.onSurface.withValues(alpha: 0.07),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: AetherIcon(
                    iconForNodeKind(tpl.primaryKind),
                    size: 15,
                    color: scheme.primary,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tpl.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        tpl.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.35,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (allowDelete)
                  InkWell(
                    onTap: () {
                      widget.onDeleteCustomTemplate(tpl.id);
                      setState(() {
                        _customList.removeWhere((e) => e.id == tpl.id);
                      });
                    },
                    borderRadius: BorderRadius.circular(6),
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: AetherIcon(
                        AetherIcons.delete,
                        size: 14,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 现有节点无损类型转换弹窗。
class ConvertNodeKindDialog extends StatelessWidget {
  const ConvertNodeKindDialog({
    super.key,
    required this.currentKind,
  });

  final NodeKind currentKind;

  static const List<({NodeKind kind, String hint})> _options = [
    (kind: NodeKind.topic, hint: '还原为标准 Markdown 主题（附属内容安全保留至备注或附件）'),
    (kind: NodeKind.checklist, hint: '将多行文本或要点转为节点内可勾选微型清单'),
    (kind: NodeKind.code, hint: '将正文或代码块转为带语言标识的可复制代码卡'),
    (kind: NodeKind.link, hint: '自动提取文本/备注中的网址生成网页书签卡'),
    (kind: NodeKind.metric, hint: '转为带目标值与进度条的量化关键指标卡'),
    (kind: NodeKind.callout, hint: '转为带低饱和语义标签的决策 / 风险 / 阻塞标注卡'),
    (kind: NodeKind.file, hint: '将首个附件升格为独立文件节点（支持双形态预览）'),
    (kind: NodeKind.image, hint: '将首个图片附件升格为独立图片节点'),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      key: const ValueKey('convert_node_kind_dialog'),
      title: const Text('转换节点类型'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final opt in _options)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Material(
                  color: opt.kind == currentKind
                      ? scheme.primary.withValues(alpha: 0.12)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  child: InkWell(
                    key: ValueKey('convert_kind_${opt.kind.name}'),
                    borderRadius: BorderRadius.circular(8),
                    onTap: opt.kind == currentKind
                        ? null
                        : () => Navigator.of(context).pop(opt.kind),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          AetherIcon(
                            iconForNodeKind(opt.kind),
                            size: 16,
                            color: opt.kind == currentKind
                                ? scheme.primary
                                : scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  opt.kind == currentKind
                                      ? '${opt.kind.label}（当前）'
                                      : opt.kind.label,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: opt.kind == currentKind
                                        ? scheme.primary
                                        : scheme.onSurface,
                                  ),
                                ),
                                Text(
                                  opt.hint,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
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

/// 统一功能节点内容编辑弹窗（StatefulWidget 内部托管 Controller 生命周期，杜绝退出动画期间释放报错）。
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
  late final TextEditingController _field1Ctrl;
  late final TextEditingController _field2Ctrl;
  late final TextEditingController _field3Ctrl;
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
        _field1Ctrl = TextEditingController(text: p.codeLanguage ?? 'bash');
        _field2Ctrl = TextEditingController(text: p.codeContent ?? '');
        _field3Ctrl = TextEditingController();
      case NodeKind.link:
        _field1Ctrl = TextEditingController(text: p.linkUrl ?? '');
        _field2Ctrl = TextEditingController(text: p.linkDescription ?? '');
        _field3Ctrl = TextEditingController();
      case NodeKind.metric:
        _field1Ctrl = TextEditingController(text: p.metricValue ?? '');
        _field2Ctrl = TextEditingController(text: p.metricTarget ?? '');
        _field3Ctrl = TextEditingController(text: p.metricUnit ?? '');
      case NodeKind.callout:
        _field1Ctrl = TextEditingController(text: n.note);
        _field2Ctrl = TextEditingController();
        _field3Ctrl = TextEditingController();
      default:
        _field1Ctrl = TextEditingController();
        _field2Ctrl = TextEditingController();
        _field3Ctrl = TextEditingController();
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
    return AlertDialog(
      key: const ValueKey('rich_node_editor_dialog'),
      title: Text('编辑${n.kind.label}'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              AetherTextField(
                controller: _titleCtrl,
                hintText: '节点标题',
              ),
              if (n.kind == NodeKind.checklist) ...[
                Row(
                  children: [
                    Expanded(
                      child: AetherTextField(
                        controller: _newItemCtrl,
                        hintText: '输入新清单项并按回车添加...',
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
                      Checkbox(
                        value: _items[i].isDone,
                        onChanged: (v) => setState(() {
                          _items[i] = _items[i].copyWith(isDone: v ?? false);
                        }),
                      ),
                      Expanded(child: Text(_items[i].text)),
                      IconButton(
                        icon: const AetherIcon(AetherIcons.delete, size: 15),
                        onPressed: () => setState(() => _items.removeAt(i)),
                      ),
                    ],
                  ),
              ],
              if (n.kind == NodeKind.code) ...[
                AetherTextField(
                  controller: _field1Ctrl,
                  hintText: '语言标识（如 dart / bash / sql / json）',
                ),
                TextField(
                  controller: _field2Ctrl,
                  maxLines: 8,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontFamily: 'Consolas',
                    fontFamilyFallback: ['JetBrains Mono', 'monospace'],
                  ),
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    hintText: '输入代码或命令片段...',
                  ),
                ),
              ],
              if (n.kind == NodeKind.link) ...[
                AetherTextField(
                  controller: _field1Ctrl,
                  hintText: 'https://...',
                  leadingIcon: AetherIcons.link,
                ),
                AetherTextField(
                  controller: _field2Ctrl,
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
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 100,
                      child: AetherTextField(
                        controller: _field3Ctrl,
                        hintText: '单位（%）',
                      ),
                    ),
                  ],
                ),
                AetherTextField(
                  controller: _field2Ctrl,
                  hintText: '目标值（如 99.9，可选）',
                ),
                Row(
                  children: [
                    const Text('达成进度', style: TextStyle(fontSize: 12)),
                    Expanded(
                      child: Slider(
                        value: _metricProgress,
                        onChanged: (v) => setState(() => _metricProgress = v),
                      ),
                    ),
                    Text(
                      '${(_metricProgress * 100).round()}%',
                      style: const TextStyle(
                        fontSize: 12,
                        fontFeatures: [FontFeature.tabularFigures()],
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
                TextField(
                  controller: _field1Ctrl,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    hintText: '输入决策依据、风险点或待确认事项...',
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _save,
          child: const Text('保存'),
        ),
      ],
    );
  }
}
