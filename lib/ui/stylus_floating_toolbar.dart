import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/stylus_state.dart';
import '../models/mind_ink_stroke.dart';
import 'exmind_glyphs.dart';
import 'exmind_tooltip.dart';
import 'workbench_chrome_metrics.dart';

class StylusFloatingToolbar extends StatelessWidget {
  const StylusFloatingToolbar({
    super.key,
    required this.controller,
    required this.canUndo,
    required this.canRedo,
    required this.onUndo,
    required this.onRedo,
    this.onClearCanvasInk,
    this.onClose,
  });
  final StylusController controller;
  final bool canUndo, canRedo;
  final VoidCallback onUndo, onRedo;
  final VoidCallback? onClearCanvasInk, onClose;

  Widget _button(
    String key,
    String label,
    VoidCallback? tap, {
    AetherIconName? icon,
    ExMindGlyph? glyph,
    bool? selected,
  }) => ExMindTooltip(
    message: label,
    child: AetherIconButton(
      key: ValueKey(key),
      semanticLabel: label,
      icon: icon,
      iconWidget: glyph == null ? null : ExMindGlyphIcon(glyph, size: 20),
      onPressed: tap,
      selected: selected,
      size: AetherControlSize.small,
      tone: selected == true ? AetherTone.primary : AetherTone.neutral,
      variant: selected == true
          ? AetherIconButtonVariant.tonal
          : AetherIconButtonVariant.standard,
    ),
  );

  Widget _dot(
    String label,
    Color color,
    double diameter,
    bool selected,
    Color accent,
    VoidCallback tap,
  ) => ExMindTooltip(
    message: label,
    child: Semantics(
      selected: selected,
      child: AetherIconButton(
        semanticLabel: label,
        onPressed: tap,
        size: AetherControlSize.small,
        iconWidget: Container(
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: selected ? Border.all(color: accent, width: 1.5) : null,
          ),
          child: Container(
            width: diameter,
            height: diameter,
            decoration: BoxDecoration(shape: BoxShape.circle, color: color),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final c = controller;
      final scheme = AetherTheme.colorsOf(context).scheme;
      final pen =
          c.activeTool == InkToolKind.pen ||
          c.activeTool == InkToolKind.ballpoint;
      final colors = pen ? penColorPresets : highlighterColorPresets;
      final names = pen
          ? const ['墨黑', '钴蓝', '松绿', '琥珀棕', '朱砂红']
          : const ['柠檬黄', '薄荷绿', '天空蓝'];
      Widget divider() => Container(
        width: 1,
        height: 16,
        margin: const EdgeInsets.symmetric(horizontal: 8),
        color: scheme.outlineVariant,
      );
      Widget tool(InkToolKind kind, ExMindGlyph glyph, String label) => _button(
        'stylus_tool_${kind.name}',
        label,
        () => c.setActiveTool(kind),
        glyph: glyph,
        selected: c.activeTool == kind,
      );
      final barHeight = stylusToolbarHeight(context);
      return IgnorePointer(
        key: const ValueKey('stylus_floating_toolbar'),
        ignoring: c.isActivelyDrawing,
        child: AnimatedOpacity(
          opacity: c.isActivelyDrawing ? 0.22 : 1,
          duration: const Duration(milliseconds: 140),
          child: c.toolbarCollapsed
              ? AetherFloatingBar(
                  height: barHeight,
                  padding: EdgeInsets.zero,
                  children: [
                    SizedBox.square(
                      dimension: barHeight,
                      child: _button(
                        'stylus_collapsed_orb',
                        '展开笔盒',
                        c.toggleToolbarCollapsed,
                        glyph: ExMindGlyph.stylusPen,
                      ),
                    ),
                  ],
                )
              : ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width,
                  ),
                  child: AetherFloatingBar(
                    height: barHeight,
                    pill: false,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    children: [
                      Flexible(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          primary: false,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              tool(
                                InkToolKind.ballpoint,
                                ExMindGlyph.ballpointPen,
                                '中性笔',
                              ),
                              tool(
                                InkToolKind.pen,
                                ExMindGlyph.stylusPen,
                                '钢笔',
                              ),
                              tool(
                                InkToolKind.highlighter,
                                ExMindGlyph.highlighterPen,
                                '荧光笔',
                              ),
                              tool(
                                InkToolKind.eraser,
                                ExMindGlyph.inkEraser,
                                '橡皮',
                              ),
                              divider(),
                              if (c.activeTool == InkToolKind.eraser) ...[
                                const Text(
                                  '涂抹擦除',
                                  style: TextStyle(fontSize: 12),
                                ),
                                const SizedBox(width: 8),
                                AetherSwitch(
                                  value: c.scribbleEraseEnabled,
                                  onChanged: c.setScribbleEraseEnabled,
                                  size: AetherControlSize.small,
                                ),
                              ] else ...[
                                for (int i = 0; i < colors.length; i++)
                                  _dot(
                                    names[i],
                                    StylusController.resolveDisplayColor(
                                      colors[i],
                                      isDark:
                                          scheme.brightness == Brightness.dark,
                                      tool: c.activeTool,
                                    ),
                                    14,
                                    c.activeStrokeColorHex == colors[i],
                                    scheme.primary,
                                    () => pen
                                        ? c.setPenColorHex(colors[i])
                                        : c.setHighlighterColorHex(colors[i]),
                                  ),
                                if (pen) ...[
                                  divider(),
                                  for (final width in penWidthPresets)
                                    _dot(
                                      '线宽 $width',
                                      scheme.onSurface,
                                      width * 2,
                                      c.penWidth == width,
                                      scheme.primary,
                                      () => c.setPenWidth(width),
                                    ),
                                ],
                              ],
                              divider(),
                              _button(
                                'stylus_only_toggle',
                                c.stylusOnlyDrawing
                                    ? '仅笔书写，点击允许手指书写'
                                    : '允许手指书写，点击切换为仅笔书写',
                                c.toggleStylusOnlyDrawing,
                                icon: AetherIcons.touchApp,
                                selected: c.stylusOnlyDrawing,
                              ),
                              _button(
                                'stylus_visibility_toggle',
                                c.inkVisible ? '隐藏墨迹' : '显示墨迹',
                                c.toggleInkVisible,
                                icon: c.inkVisible
                                    ? AetherIcons.visibility
                                    : AetherIcons.visibilityOff,
                              ),
                              _button(
                                'stylus_undo',
                                '撤销',
                                canUndo ? onUndo : null,
                                icon: AetherIcons.undo,
                              ),
                              _button(
                                'stylus_redo',
                                '重做',
                                canRedo ? onRedo : null,
                                icon: AetherIcons.redo,
                              ),
                              if (onClearCanvasInk != null)
                                _button(
                                  'stylus_clear',
                                  '清空画布墨迹',
                                  onClearCanvasInk,
                                  icon: AetherIcons.clearAll,
                                ),
                              _button(
                                'stylus_collapse_btn',
                                '收起笔盒',
                                c.toggleToolbarCollapsed,
                                icon: AetherIcons.expandLess,
                              ),
                              _button('stylus_close_btn', '退出书写', () {
                                c.setMode(StylusInteractionMode.navigate);
                                onClose?.call();
                              }, icon: AetherIcons.close),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      );
    },
  );
}
