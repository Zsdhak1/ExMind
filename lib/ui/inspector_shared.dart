import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'exmind_dialog.dart';
import 'exmind_tooltip.dart';

/// 检查器内可折叠分组容器。
class InspectorCollapsibleSection extends StatelessWidget {
  const InspectorCollapsibleSection({
    super.key,
    required this.title,
    required this.expanded,
    required this.onToggle,
    required this.children,
  });

  final String title;
  final bool expanded;
  final VoidCallback onToggle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 10),
        const AetherDivider(),
        const SizedBox(height: 8),
        InkWell(
          onTap: onToggle,
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                AetherIcon(
                  expanded
                      ? AetherIcons.expandMore
                      : AetherIcons.chevronRight,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (expanded) ...[
          const SizedBox(height: 8),
          ...children,
        ],
      ],
    );
  }
}

/// 检查器内左标签 + 右控件标准行。
class InspectorLabeledRow extends StatelessWidget {
  const InspectorLabeledRow({
    super.key,
    required this.label,
    required this.child,
  });

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 34,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(child: child),
      ],
    );
  }
}

/// 检查器内色块按钮（点击弹出取色器）。
class InspectorColorTile extends StatelessWidget {
  const InspectorColorTile({
    super.key,
    required this.color,
    required this.onTap,
  });

  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ExMindTooltip(
      message: '点击选择颜色',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 52,
          height: 28,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: Colors.black.withValues(alpha: 0.16),
            ),
          ),
        ),
      ),
    );
  }
}

/// 检查器内区块小标题。
class InspectorSectionLabel extends StatelessWidget {
  const InspectorSectionLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// 检查器内标签 + Aether 开关行。
class InspectorAetherSwitchRow extends StatelessWidget {
  const InspectorAetherSwitchRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.fontSize = 12.5,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: TextStyle(fontSize: fontSize)),
          ),
          const SizedBox(width: 8),
          AetherSwitch(
            value: value,
            onChanged: onChanged,
            size: AetherControlSize.small,
          ),
        ],
      ),
    );
  }
}

/// 节点与项目共用的自定义键值属性编辑器（支持预设快捷字段、新增、行内点击编辑与删除）。
class InspectorCustomPropsSection extends StatelessWidget {
  const InspectorCustomPropsSection({
    super.key,
    required this.title,
    required this.props,
    required this.presetKeys,
    required this.emptyHint,
    required this.onUpsert,
    required this.onRemove,
  });

  final String title;
  final Map<String, String> props;
  final List<String> presetKeys;
  final String emptyHint;
  final void Function(String key, String value, {String? previousKey}) onUpsert;
  final ValueChanged<String> onRemove;

  Future<void> _openEditorDialog(
    BuildContext context, {
    String? initialKey,
    String? initialValue,
  }) async {
    final result = await showExMindDialog<({String key, String value})>(
      context: context,
      builder: (_) => _CustomPropEditorDialog(
        initialKey: initialKey,
        initialValue: initialValue,
      ),
    );
    if (result != null && result.key.trim().isNotEmpty) {
      onUpsert(result.key, result.value, previousKey: initialKey);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final availablePresets =
        presetKeys.where((k) => !props.containsKey(k)).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            InspectorSectionLabel(
              props.isEmpty ? title : '$title (${props.length})',
            ),
            const Spacer(),
            AetherButton(
              label: '添加属性',
              leadingIcon: AetherIcons.add,
              variant: AetherButtonVariant.outlined,
              tone: AetherTone.neutral,
              size: AetherControlSize.small,
              onPressed: () => _openEditorDialog(context),
            ),
          ],
        ),
        if (availablePresets.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final preset in availablePresets)
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => _openEditorDialog(context, initialKey: preset),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color:
                          scheme.surfaceContainerHighest.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '+ $preset',
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        if (props.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.34),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              emptyHint,
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          )
        else
          Column(
            spacing: 8,
            children: [
              for (final entry in props.entries)
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _openEditorDialog(
                    context,
                    initialKey: entry.key,
                    initialValue: entry.value,
                  ),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest
                          .withValues(alpha: 0.38),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        AetherIcon(
                          AetherIcons.tag,
                          size: 13.5,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          entry.key,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            entry.value.isEmpty ? '（待填写）' : entry.value,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        ExMindTooltip(
                          message: '删除属性',
                          child: AetherIconButton(
                            icon: AetherIcons.close,
                            semanticLabel: '删除属性 ${entry.key}',
                            size: AetherControlSize.small,
                            onPressed: () => onRemove(entry.key),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}


class _CustomPropEditorDialog extends StatefulWidget {
  const _CustomPropEditorDialog({
    this.initialKey,
    this.initialValue,
  });

  final String? initialKey;
  final String? initialValue;

  @override
  State<_CustomPropEditorDialog> createState() =>
      _CustomPropEditorDialogState();
}

class _CustomPropEditorDialogState extends State<_CustomPropEditorDialog> {
  late final TextEditingController _keyCtrl;
  late final TextEditingController _valueCtrl;

  @override
  void initState() {
    super.initState();
    _keyCtrl = TextEditingController(text: widget.initialKey ?? '');
    _valueCtrl = TextEditingController(text: widget.initialValue ?? '');
  }

  @override
  void dispose() {
    _keyCtrl.dispose();
    _valueCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.of(context).pop((key: _keyCtrl.text, value: _valueCtrl.text));
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.initialKey != null;
    final colors = AetherTheme.colorsOf(context);
    return ExMindDialog(
      titleText: isEdit ? '编辑属性「${widget.initialKey}」' : '添加自定义属性',
      width: 400,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '属性名（Key）',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
          AetherTextField(
            controller: _keyCtrl,
            size: AetherControlSize.small,
            hintText: '例如：指标、负责人、技术栈、优先级',
            clearOnEscape: false,
          ),
          const SizedBox(height: 12),
          Text(
            '属性值（Value）',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
          AetherTextField(
            controller: _valueCtrl,
            size: AetherControlSize.small,
            hintText: '例如：首屏提速 3x / Flutter + Rust',
            clearOnEscape: false,
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: [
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
          onPressed: _submit,
        ),
      ],
    );
  }
}
