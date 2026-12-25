import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/functional_node_bodies.dart';
import '../canvas/rich_node_body.dart';
import '../models/mind_node.dart';
import '../models/node_template.dart';

/// 弹出「从模板插入节点」模态框（基于官方 `showAetherDialog`）。
Future<NodeTemplate?> showNodeTemplatePickerDialog(
  BuildContext context, {
  required List<NodeTemplate> customTemplates,
  required ValueChanged<String> onDeleteCustomTemplate,
}) {
  return showAetherDialog<NodeTemplate>(
    context: context,
    width: 560,
    adaptToBottomSheet: true,
    header: const Text('从模板插入节点'),
    builder: (_) => NodeTemplatePickerDialog(
      customTemplates: customTemplates,
      onDeleteCustomTemplate: onDeleteCustomTemplate,
    ),
  );
}

/// 节点模板选择器弹窗内容体（内置单节点形态 + 常用子树结构 + 我的自定义模板）。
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

    return Column(
      key: const ValueKey('node_template_picker_dialog'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        AetherTextField(
          controller: _searchController,
          size: AetherControlSize.small,
          hintText: '搜索模板名称或类型...',
          leadingIcon: AetherIcons.search,
          textInputAction: TextInputAction.search,
          onChanged: (v) => setState(() => _query = v),
        ),
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 400),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final availW = constraints.maxWidth.isFinite
                    ? constraints.maxWidth
                    : 504.0;
                final cardWidth =
                    availW >= 460.0 ? (availW - 8.0) / 2.0 : availW;
                return SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (single.isNotEmpty) ...[
                        _sectionLabel('单节点形态', scheme),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final tpl in single)
                              _buildCard(tpl, scheme, width: cardWidth),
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
                            for (final tpl in subtree)
                              _buildCard(tpl, scheme, width: cardWidth),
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
                              _buildCard(
                                tpl,
                                scheme,
                                width: cardWidth,
                                allowDelete: true,
                              ),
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
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        color: scheme.onSurfaceVariant,
      ),
    );
  }

  Widget _buildCard(
    NodeTemplate tpl,
    ColorScheme scheme, {
    double width = 248,
    bool allowDelete = false,
  }) {
    return SizedBox(
      width: width,
      child: AetherCard(
        key: ValueKey('template_item_${tpl.id}'),
        variant: AetherCardVariant.outlined,
        compact: true,
        elevateOnHover: false,
        magneticHover: false,
        padding: const EdgeInsets.all(10),
        onPressed: () => Navigator.of(context).pop(tpl),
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
              AetherPopconfirm(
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
                  });
                },
                trigger: (_, open) => AetherIconButton(
                  icon: AetherIcons.delete,
                  semanticLabel: '删除模板 ${tpl.name}',
                  size: AetherControlSize.small,
                  onPressed: open,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 弹出「转换节点类型」模态框（基于官方 `showAetherDialog`）。
Future<NodeKind?> showConvertNodeKindDialog(
  BuildContext context, {
  required NodeKind currentKind,
}) {
  return showAetherDialog<NodeKind>(
    context: context,
    width: 480,
    adaptToBottomSheet: true,
    header: const Text('转换节点类型'),
    builder: (_) => ConvertNodeKindDialog(currentKind: currentKind),
  );
}

/// 现有节点无损类型转换弹窗内容体。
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
    return Column(
      key: const ValueKey('convert_node_kind_dialog'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final opt in _options)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: AetherListItem(
                      key: ValueKey('convert_kind_${opt.kind.name}'),
                      title: opt.kind == currentKind
                          ? '${opt.kind.label}（当前）'
                          : opt.kind.label,
                      subtitle: opt.hint,
                      selected: opt.kind == currentKind,
                      leading: AetherIcon(
                        iconForNodeKind(opt.kind),
                        size: 16,
                        color: opt.kind == currentKind
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                      ),
                      onPressed: opt.kind == currentKind
                          ? null
                          : () => Navigator.of(context).pop(opt.kind),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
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
                child: AetherSlider(
                  value: _metricProgress,
                  min: 0,
                  max: 1,
                  size: AetherControlSize.small,
                  onChanged: (v) => setState(() => _metricProgress = v),
                ),
              ),
              const SizedBox(width: 8),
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
