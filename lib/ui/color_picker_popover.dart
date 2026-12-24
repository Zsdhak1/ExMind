import 'dart:ui';

import '../models/mind_map_project.dart';
import '../theme/node_palette.dart';

/// 检查器 `AetherColorWell` 共用的标准精选色板（兼顾浅色/深色与高辨识度主题色）。
const List<Color> kCanvasStandardSwatches = <Color>[
  Color(0xFF1F2937),
  Color(0xFF6B7280),
  Color(0xFFFFFFFF),
  Color(0xFF2563EB),
  Color(0xFF0D9488),
  Color(0xFF16A34A),
  Color(0xFFD97706),
  Color(0xFFEA580C),
  Color(0xFFDC2626),
  Color(0xFFDB2777),
  Color(0xFF7C3AED),
  Color(0xFF4F46E5),
];

final List<Color> _recentColors = <Color>[];

/// 将 [Color] 格式化为 `#RRGGBB` 大写十六进制字符串（忽略 Alpha 通道）。
String colorToHexString(Color color) => NodePalette.colorToHex(color);

/// 记录最近使用过的颜色（按 `#RRGGBB` 去重并置顶，最多保留 8 个）。
void recordRecentColor(Color color) {
  final opaque = color.withValues(alpha: 1.0);
  final hex = colorToHexString(opaque);
  _recentColors.removeWhere((c) => colorToHexString(c) == hex);
  _recentColors.insert(0, opaque);
  if (_recentColors.length > 8) {
    _recentColors.removeRange(8, _recentColors.length);
  }
}

/// 合并「当前配色方案色 + 最近用色 + 标准色」并按 `#RRGGBB` 去重，供 `AetherColorWell` 展示。
List<Color> buildCanvasColorSwatches(
  CanvasStyle canvasStyle, {
  Iterable<String> recentHexes = const <String>[],
}) {
  final scheme = NodePalette.schemeById(canvasStyle.colorSchemeId);
  final seen = <String>{};
  final swatches = <Color>[];

  void addColor(Color color) {
    final opaque = color.withValues(alpha: 1.0);
    if (seen.add(colorToHexString(opaque))) {
      swatches.add(opaque);
    }
  }

  for (final c in scheme.previewSwatches) {
    addColor(c);
  }
  for (final hex in recentHexes) {
    final parsed = NodePalette.parseHex(hex);
    if (parsed != null) addColor(parsed);
  }
  for (final c in _recentColors) {
    addColor(c);
  }
  for (final c in kCanvasStandardSwatches) {
    addColor(c);
  }
  return swatches;
}
