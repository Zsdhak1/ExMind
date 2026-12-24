import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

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
    return Tooltip(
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
