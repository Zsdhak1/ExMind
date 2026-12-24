import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/node_palette.dart';
import 'exmind_dialog.dart';

/// 弹出 XMind 风格颜色选择器：
/// 返回选中的 `#RRGGBB`；返回 `''` 表示清除/恢复默认；返回 `null` 表示取消。
Future<String?> showXMindColorPicker(
  BuildContext context, {
  String? currentHex,
  required List<Color> schemeColors,
  required List<String> recentHexes,
  String title = '选择颜色',
  bool allowClear = true,
}) {
  return showExMindDialog<String>(
    context: context,
    builder: (_) => _XMindColorPickerDialog(
      title: title,
      currentHex: currentHex,
      schemeColors: schemeColors,
      recentHexes: recentHexes,
      allowClear: allowClear,
    ),
  );
}

class _XMindColorPickerDialog extends StatefulWidget {
  const _XMindColorPickerDialog({
    required this.title,
    required this.currentHex,
    required this.schemeColors,
    required this.recentHexes,
    required this.allowClear,
  });

  final String title;
  final String? currentHex;
  final List<Color> schemeColors;
  final List<String> recentHexes;
  final bool allowClear;

  @override
  State<_XMindColorPickerDialog> createState() =>
      _XMindColorPickerDialogState();
}

class _XMindColorPickerDialogState extends State<_XMindColorPickerDialog> {
  late final TextEditingController _hexController;
  int _tab = 0;
  bool _showScheme = true;
  bool _showRecent = true;
  Color _advancedColor = const Color(0xFF3B6EF5);

  @override
  void initState() {
    super.initState();
    _hexController = TextEditingController(
      text: (widget.currentHex ?? '').replaceAll('#', '').toUpperCase(),
    );
    _advancedColor = NodePalette.parseHex(widget.currentHex) ??
        (widget.schemeColors.isNotEmpty
            ? widget.schemeColors.first
            : const Color(0xFF3B6EF5));
  }

  @override
  void dispose() {
    _hexController.dispose();
    super.dispose();
  }

  Color? get _previewColor {
    final raw = _hexController.text.trim();
    if (raw.length != 6) return null;
    return NodePalette.parseHex('#$raw');
  }

  void _pickHex(String hex) {
    Navigator.of(context).pop(hex.toUpperCase());
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final activeHex = widget.currentHex?.toUpperCase();

    return Dialog(
      backgroundColor: colors.surfaceContainerHigh,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 364),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    widget.title,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  if (widget.allowClear)
                    AetherButton(
                      label: '默认/清除',
                      variant: AetherButtonVariant.text,
                      tone: AetherTone.neutral,
                      size: AetherControlSize.small,
                      onPressed: () => Navigator.of(context).pop(''),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              AetherSegmentedControl<int>(
                size: AetherControlSize.small,
                dynamicLift: true,
                value: _tab,
                onChanged: (v) => setState(() => _tab = v),
                segments: const [
                  AetherSegment(value: 0, label: '预设色板'),
                  AetherSegment(value: 1, label: '高级取色'),
                ],
              ),
              const SizedBox(height: 12),

              if (_tab == 1) ...[
                AetherColorPicker(
                  value: _advancedColor,
                  alphaEnabled: false,
                  swatches: widget.schemeColors.take(8).toList(),
                  onChanged: (c) => setState(() => _advancedColor = c),
                ),
                const SizedBox(height: 12),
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
                    const SizedBox(width: 8),
                    AetherButton(
                      label: '应用颜色',
                      size: AetherControlSize.small,
                      onPressed: () =>
                          _pickHex(NodePalette.colorToHex(_advancedColor)),
                    ),
                  ],
                ),
              ] else ...[
              // 5×10 颜色网格
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: NodePalette.colorGrid50.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 10,
                  mainAxisSpacing: 5,
                  crossAxisSpacing: 5,
                ),
                itemBuilder: (context, index) {
                  final hex = NodePalette.colorGrid50[index];
                  final color = NodePalette.parseHex(hex)!;
                  final selected = activeHex == hex;
                  return InkWell(
                    onTap: () => _pickHex(hex),
                    borderRadius: BorderRadius.circular(5),
                    child: Container(
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(
                          color: selected
                              ? scheme.primary
                              : (hex == '#FFFFFF'
                                  ? scheme.outlineVariant
                                  : Colors.black.withValues(alpha: 0.08)),
                          width: selected ? 2.2 : 1.0,
                        ),
                      ),
                      child: selected
                          ? Icon(
                              Icons.check_rounded,
                              size: 13,
                              color: color.computeLuminance() > 0.6
                                  ? Colors.black87
                                  : Colors.white,
                            )
                          : null,
                    ),
                  );
                },
              ),
              const SizedBox(height: 12),

              // #HEX 输入框 + 确认按钮
              Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: _previewColor ??
                          NodePalette.parseHex(activeHex) ??
                          Colors.transparent,
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: AetherTextField(
                      controller: _hexController,
                      maxLength: 6,
                      prefix: '#',
                      hintText: 'RRGGBB',
                      size: AetherControlSize.small,
                      tabularFigures: true,
                      onChanged: (_) => setState(() {}),
                      onSubmitted: (_) {
                        if (_previewColor != null) {
                          _pickHex('#${_hexController.text.trim()}');
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  AetherButton(
                    label: '应用',
                    size: AetherControlSize.small,
                    onPressed: _previewColor == null
                        ? null
                        : () => _pickHex('#${_hexController.text.trim()}'),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // 当前风格色（可折叠）
              _FoldHeader(
                label: '当前风格',
                expanded: _showScheme,
                onTap: () => setState(() => _showScheme = !_showScheme),
              ),
              if (_showScheme) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final c in widget.schemeColors)
                      _SwatchDot(
                        color: c,
                        selected: activeHex == NodePalette.colorToHex(c),
                        onTap: () => _pickHex(NodePalette.colorToHex(c)),
                      ),
                  ],
                ),
              ],

              // 最近使用色（可折叠）
              if (widget.recentHexes.isNotEmpty) ...[
                const SizedBox(height: 10),
                _FoldHeader(
                  label: '最近使用',
                  expanded: _showRecent,
                  onTap: () => setState(() => _showRecent = !_showRecent),
                ),
                if (_showRecent) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final hex in widget.recentHexes)
                        if (NodePalette.parseHex(hex) != null)
                          _SwatchDot(
                            color: NodePalette.parseHex(hex)!,
                            selected: activeHex == hex.toUpperCase(),
                            onTap: () => _pickHex(hex),
                          ),
                    ],
                  ),
                ],
              ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _FoldHeader extends StatelessWidget {
  const _FoldHeader({
    required this.label,
    required this.expanded,
    required this.onTap,
  });

  final String label;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(5),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Icon(
              expanded
                  ? Icons.arrow_drop_down_rounded
                  : Icons.arrow_right_rounded,
              size: 18,
              color: scheme.onSurfaceVariant,
            ),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SwatchDot extends StatelessWidget {
  const _SwatchDot({
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: selected
                ? Theme.of(context).colorScheme.primary
                : Colors.black.withValues(alpha: 0.14),
            width: selected ? 2.2 : 1.0,
          ),
        ),
      ),
    );
  }
}
