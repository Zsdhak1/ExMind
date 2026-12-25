import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 6),
        const AetherDivider(),
        const SizedBox(height: 4),
        AetherExpander(
          title: title,
          expanded: expanded,
          onChanged: (_) => onToggle(),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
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
    final isTouch =
        AetherTheme.metricsOf(context).density == AetherDensity.touch;
    return Row(
      children: [
        SizedBox(
          width: isTouch ? 40 : 34,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: isTouch ? 12 : 11.5,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        SizedBox(width: isTouch ? 8 : 6),
        Expanded(child: child),
      ],
    );
  }
}

/// 检查器内色块按钮（基于 AetherColorWell，点击就近弹出弹簧取色 Popover）。
class InspectorColorTile extends StatelessWidget {
  const InspectorColorTile({
    super.key,
    required this.value,
    required this.onChanged,
    this.swatches,
    this.isDefault = false,
    this.onClear,
    this.clearLabel = '恢复默认',
    this.tooltip = '点击选择颜色',
    this.referenceBackground,
  });

  final Color value;
  final ValueChanged<Color> onChanged;
  final List<Color>? swatches;
  final bool isDefault;
  final VoidCallback? onClear;
  final String clearLabel;
  final String tooltip;
  final Color? referenceBackground;

  @override
  Widget build(BuildContext context) {
    return ExMindTooltip(
      message: tooltip,
      child: AetherColorWell(
        value: value,
        onChanged: onChanged,
        alphaEnabled: false,
        showHex: false,
        size: AetherControlSize.small,
        swatches: swatches,
        isDefault: isDefault,
        onClear: onClear,
        clearLabel: clearLabel,
        referenceBackground: referenceBackground,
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
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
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
    final isTouch =
        AetherTheme.metricsOf(context).density == AetherDensity.touch;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: isTouch ? 6 : 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: fontSize),
            ),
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
    final isEdit = initialKey != null;
    final result = await showAetherDialog<({String key, String value})>(
      context: context,
      width: 400,
      adaptToBottomSheet: true,
      header: Text(isEdit ? '编辑属性「$initialKey」' : '添加自定义属性'),
      builder: (_) => _CustomPropEditorDialog(
        key: const ValueKey('custom_prop_editor_dialog'),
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
            Expanded(
              child: InspectorSectionLabel(
                props.isEmpty ? title : '$title (${props.length})',
              ),
            ),
            const SizedBox(width: 8),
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
                AetherTag(
                  label: '+ $preset',
                  size: AetherControlSize.small,
                  outlined: true,
                  onPressed: () =>
                      _openEditorDialog(context, initialKey: preset),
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
                AetherCard(
                  compact: true,
                  variant: AetherCardVariant.filled,
                  elevateOnHover: false,
                  magneticHover: false,
                  borderRadius: BorderRadius.circular(8),
                  padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
                  onPressed: () => _openEditorDialog(
                    context,
                    initialKey: entry.key,
                    initialValue: entry.value,
                  ),
                  child: Row(
                    children: [
                      AetherIcon(
                        AetherIcons.tag,
                        size: 13.5,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        flex: 2,
                        child: Text(
                          entry.key,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        flex: 3,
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
            ],
          ),
      ],
    );
  }
}


class _CustomPropEditorDialog extends StatefulWidget {
  const _CustomPropEditorDialog({
    super.key,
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
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        AetherTextField(
          controller: _keyCtrl,
          autofocus: !isEdit,
          size: AetherControlSize.small,
          label: '属性名（Key）',
          hintText: '例如：指标、负责人、技术栈、优先级',
          textInputAction: TextInputAction.next,
          scrollPadding: const EdgeInsets.only(bottom: 96),
          clearOnEscape: false,
        ),
        AetherTextField(
          controller: _valueCtrl,
          autofocus: isEdit,
          size: AetherControlSize.small,
          label: '属性值（Value）',
          hintText: '例如：首屏提速 3x / Flutter + Rust',
          textInputAction: TextInputAction.done,
          scrollPadding: const EdgeInsets.only(bottom: 96),
          clearOnEscape: false,
          onSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: 4),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 8,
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
              onPressed: _submit,
            ),
          ],
        ),
      ],
    );
  }
}
