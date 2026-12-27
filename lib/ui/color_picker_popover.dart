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

/// 将 [Color] 格式化为 `#RRGGBB` 大写十六进制字符串（忽略 Alpha 通道）。
String colorToHexString(Color color) => NodePalette.colorToHex(color);

/// 合并「固定方案色 + 标准精选色 + 尾部自定义最近用色」并按 `#RRGGBB` 去重，供 `AetherColorWell` 展示。
///
/// 固定预设色始终排在前部且顺序不变，自定义最近用色最多追加 6 个在末尾，
/// 避免点选或拖拽取色时色块网格整体位移导致误选相邻颜色。
List<Color> buildCanvasColorSwatches(
  CanvasStyle canvasStyle, {
  Iterable<String> recentHexes = const <String>[],
  int maxExtraRecent = 6,
}) {
  final scheme = NodePalette.schemeById(canvasStyle.colorSchemeId);
  final seen = <String>{};
  final swatches = <Color>[];

  bool addUnique(Color color) {
    final opaque = color.withValues(alpha: 1.0);
    if (seen.add(colorToHexString(opaque))) {
      swatches.add(opaque);
      return true;
    }
    return false;
  }

  // 1) 固定预设：当前配色方案色 + 标准精选色（顺序始终稳定）
  for (final c in scheme.previewSwatches) {
    addUnique(c);
  }
  for (final c in kCanvasStandardSwatches) {
    addUnique(c);
  }

  // 2) 尾部追加：不在固定预设内的自定义最近用色（最多 maxExtraRecent 个）
  var extraCount = 0;
  for (final hex in recentHexes) {
    if (extraCount >= maxExtraRecent) break;
    final parsed = NodePalette.parseHex(hex);
    if (parsed != null && addUnique(parsed)) {
      extraCount++;
    }
  }
  return swatches;
}
