import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/contrast_colors.dart';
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
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AetherExpander(
        title: title,
        expanded: expanded,
        paddingSize: 12,
        onChanged: (_) => onToggle(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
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
          width: isTouch ? 44 : 40,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: isTouch ? 12.5 : 12,
              color: AetherTheme.colorsOf(context).onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(child: child),
      ],
    );
  }
}

/// 检查器内色块按钮（基于 AetherColorWell，点击就近弹出弹簧取色 Popover）。
///
/// 交互期间会冻结当前展示的色板顺序、对同色重复回调去重，并将最近用色记录延后防抖至
/// [onCommitColor]，避免点击底部预设或连续拖拽取色时色块位移覆盖为相邻颜色。
class InspectorColorTile extends StatefulWidget {
  const InspectorColorTile({
    super.key,
    required this.value,
    required this.onChanged,
    this.onCommitColor,
    this.swatches,
    this.isDefault = false,
    this.onClear,
    this.clearLabel = '恢复默认',
    this.tooltip = '点击选择颜色',
    this.referenceBackground,
  });

  final Color value;
  final ValueChanged<Color> onChanged;
  final ValueChanged<Color>? onCommitColor;
  final List<Color>? swatches;
  final bool isDefault;
  final VoidCallback? onClear;
  final String clearLabel;
  final String tooltip;
  final Color? referenceBackground;

  @override
  State<InspectorColorTile> createState() => _InspectorColorTileState();
}

class _InspectorColorTileState extends State<InspectorColorTile> {
  List<Color>? _displaySwatches;
  Timer? _commitTimer;
  Color? _pendingCommitColor;
  bool _popoverSessionFrozen = false;

  @override
  void initState() {
    super.initState();
    _displaySwatches = widget.swatches;
  }

  @override
  void didUpdateWidget(covariant InspectorColorTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_commitTimer == null && !_popoverSessionFrozen) {
      _displaySwatches = widget.swatches;
    }
  }

  void _refreshSwatchesForNextOpen() {
    if (_popoverSessionFrozen && _commitTimer == null) {
      setState(() {
        _popoverSessionFrozen = false;
        _displaySwatches = widget.swatches;
      });
    }
  }

  void _handleChanged(Color color) {
    _popoverSessionFrozen = true;
    widget.onChanged(color);
    if (widget.onCommitColor != null) {
      _pendingCommitColor = color;
      _commitTimer?.cancel();
      _commitTimer = Timer(
        const Duration(milliseconds: 600),
        _flushPendingCommit,
      );
    }
  }

  void _handleClear() {
    _commitTimer?.cancel();
    _commitTimer = null;
    _pendingCommitColor = null;
    _popoverSessionFrozen = false;
    setState(() => _displaySwatches = widget.swatches);
    widget.onClear?.call();
  }

  void _flushPendingCommit() {
    final pending = _pendingCommitColor;
    _pendingCommitColor = null;
    _commitTimer = null;
    if (pending != null) {
      widget.onCommitColor?.call(pending);
    }
    if (mounted && !_popoverSessionFrozen) {
      setState(() => _displaySwatches = widget.swatches);
    }
  }

  @override
  void dispose() {
    _commitTimer?.cancel();
    _commitTimer = null;
    final pending = _pendingCommitColor;
    _pendingCommitColor = null;
    final commit = widget.onCommitColor;
    if (pending != null && commit != null) {
      scheduleMicrotask(() => commit(pending));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ExMindTooltip(
      message: widget.tooltip,
      child: Listener(
        onPointerDown: (_) => _refreshSwatchesForNextOpen(),
        child: AetherColorWell(
          value: widget.value,
          onChanged: _handleChanged,
          alphaEnabled: false,
          showHex: false,
          size: AetherControlSize.small,
          swatches: _displaySwatches,
          isDefault: widget.isDefault,
          onClear: widget.onClear == null ? null : _handleClear,
          clearLabel: widget.clearLabel,
          referenceBackground: widget.referenceBackground,
        ),
      ),
    );
  }
}

/// 检查器内统一中性 L1 表面容器（去色偏、极弱描边、12px 同心圆角）。
class InspectorSurfaceCard extends StatelessWidget {
  const InspectorSurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(12),
    this.minHeight,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double? minHeight;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final box = Container(
      width: double.infinity,
      constraints:
          minHeight == null ? null : BoxConstraints(minHeight: minHeight!),
      padding: padding,
      decoration: BoxDecoration(
        color: isDark ? colors.surfaceContainer : colors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colors.onSurface.withValues(alpha: isDark ? 0.06 : 0.07),
        ),
      ),
      child: child,
    );
    return box;
  }
}

/// 检查器内统一区块标题行（统一字号字重、基线对齐与右侧轻量操作区）。
class InspectorSectionHeader extends StatelessWidget {
  const InspectorSectionHeader({
    super.key,
    required this.title,
    this.trailing,
  });

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 28),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.1,
                color: colors.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            trailing!,
          ],
        ],
      ),
    );
  }
}

/// 检查器内紧凑 3px 圆角进度条（供详情页清单与 AI Harness 进度条共用）。
class InspectorMiniProgressBar extends StatelessWidget {
  const InspectorMiniProgressBar({
    super.key,
    required this.value,
    required this.color,
  });

  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: SizedBox(
        height: 3,
        width: double.infinity,
        child: Stack(
          children: [
            ColoredBox(
              color: colors.onSurface.withValues(alpha: isDark ? 0.08 : 0.07),
              child: const SizedBox.expand(),
            ),
            FractionallySizedBox(
              widthFactor: value.clamp(0.0, 1.0),
              child: ColoredBox(
                color: color,
                child: const SizedBox.expand(),
              ),
            ),
          ],
        ),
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
      padding: EdgeInsets.symmetric(vertical: isTouch ? 8 : 6),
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
    final colors = AetherTheme.colorsOf(context);
    final entries = props.entries.toList(growable: false);
    final availablePresets =
        presetKeys.where((k) => !props.containsKey(k)).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InspectorSectionHeader(
          title: entries.isEmpty ? title : '$title (${entries.length})',
          trailing: AetherButton(
            label: '添加属性',
            leadingIcon: AetherIcons.add,
            variant: AetherButtonVariant.text,
            tone: AetherTone.neutral,
            size: AetherControlSize.small,
            onPressed: () => _openEditorDialog(context),
          ),
        ),
        const SizedBox(height: 8),
        InspectorSurfaceCard(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (entries.isEmpty)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    12,
                    10,
                    12,
                    availablePresets.isNotEmpty ? 8 : 10,
                  ),
                  child: Text(
                    emptyHint,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.45,
                      color: colors.onSurfaceVariant.withValues(alpha: 0.78),
                    ),
                  ),
                )
              else
                for (var i = 0; i < entries.length; i++) ...[
                  if (i > 0)
                    const AetherDivider(insetStart: 12, insetEnd: 12),
                  Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => _openEditorDialog(
                        context,
                        initialKey: entries[i].key,
                        initialValue: entries[i].value,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: Text(
                                entries[i].key,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 3,
                              child: Text(
                                entries[i].value.isEmpty
                                    ? '待填写'
                                    : entries[i].value,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  color: entries[i].value.isEmpty
                                      ? ExMindContrast.mutedText(
                                          base: colors.onSurfaceVariant,
                                          surface:
                                              Theme.of(context).brightness ==
                                                      Brightness.dark
                                                  ? colors.surfaceContainer
                                                  : colors.surface,
                                        )
                                      : colors.onSurface,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 2),
                            ExMindTooltip(
                              message: '删除属性',
                              child: AetherIconButton(
                                icon: AetherIcons.close,
                                semanticLabel: '删除属性 ${entries[i].key}',
                                size: AetherControlSize.small,
                                onPressed: () => onRemove(entries[i].key),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              if (availablePresets.isNotEmpty) ...[
                if (entries.isNotEmpty)
                  const AetherDivider(insetStart: 12, insetEnd: 12),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    12,
                    entries.isEmpty ? 0 : 8,
                    12,
                    12,
                  ),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final preset in availablePresets)
                        AetherTag(
                          label: '+ $preset',
                          size: AetherControlSize.small,
                          tone: AetherTone.neutral,
                          outlined: false,
                          onPressed: () =>
                              _openEditorDialog(context, initialKey: preset),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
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
