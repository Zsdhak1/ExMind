import 'dart:math' as math;
import 'dart:ui';

import '../models/mind_map_project.dart';
import '../models/mind_node.dart';

/// 整图配色方案（供画布全局风格切换）。
class MapColorScheme {
  const MapColorScheme({
    required this.id,
    required this.name,
    required this.rootFill,
    required this.rootText,
    required this.canvasBgLight,
    required this.canvasBgDark,
    required this.branchColors,
  });

  final String id;
  final String name;
  final Color rootFill;
  final Color rootText;
  final Color canvasBgLight;
  final Color canvasBgDark;
  final List<Color> branchColors;

  /// 用于色板「当前风格」一行展示的预览色。
  List<Color> get previewSwatches => <Color>[
        rootFill,
        ...branchColors.take(5),
      ];
}

/// 彩虹分支色盘。
class RainbowPalette {
  const RainbowPalette({
    required this.id,
    required this.name,
    required this.colors,
  });

  final String id;
  final String name;
  final List<Color> colors;
}

/// 次级节点快捷语义预设。
enum TopicQuickPreset {
  extremelyImportant,
  important,
  crossedOut,
  defaultStyle,
}

/// 节点形状的内接安全框与外框尺寸换算（`NodeCard` 与 `TreeLayoutEngine` 共享单一数据源）。
class NodeShapeGeometry {
  const NodeShapeGeometry._();

  /// 胶囊节点最大圆角半径：单行节点保持完整半圆胶囊，展开长备注或变高时封顶，防止畸变成圆把四角按钮挤出底色。
  static const double capsuleMaxCornerRadius = 24.0;

  /// 椭圆最大轴对齐内接矩形为 W/sqrt(2) x H/sqrt(2) (~0.7071)；取 0.70 x 0.70 时 (0.70)^2 + (0.70)^2 = 0.98 < 1.0。
  static const double ellipseInnerWidthRatio = 0.70;
  static const double ellipseInnerHeightRatio = 0.70;

  /// 菱形内接矩形满足 u + v < 1；取 0.56 x 0.42 时 0.56 + 0.42 = 0.98 < 1.0，兼顾横向单行观感与高卡片严格包含。
  static const double diamondInnerWidthRatio = 0.56;
  static const double diamondInnerHeightRatio = 0.42;

  /// 椭圆三段式异形备注布局参数：外环同心内缩 8px，上下拱顶/拱底占内半高 85%。
  static const double ellipseBandedRim = 8.0;
  static const double ellipseBandedCapRatio = 0.85;
  static const double ellipseNoteFilletSafety = 8.0;

  /// 归一化纵坐标 `y/b` 对应的椭圆弦宽系数 `sqrt(1 - u^2)`。
  static double ellipseChordRatio(double normalizedY) {
    final u = normalizedY.abs().clamp(0.0, 0.96);
    return math.sqrt(math.max(0.0, 1.0 - u * u));
  }

  /// 给定三段式内容总高（标题 + 备注 + 间距 + 页脚），推导椭圆外框高度。
  static double ellipseBandedOuterHeight(double stackHeight) {
    return stackHeight / ellipseBandedCapRatio + ellipseBandedRim * 2;
  }

  /// 计算三段式同心椭圆的关键几何量（内椭圆半轴、上下拱留白与拱顶弦宽）。
  static ({
    double rim,
    double aIn,
    double bIn,
    double capPad,
    double capChordWidth,
  }) ellipseBandedMetrics({
    required double width,
    required double height,
  }) {
    final rim = math.min(ellipseBandedRim, math.min(width, height) * 0.08);
    final aIn = math.max(16.0, width / 2 - rim);
    final bIn = math.max(16.0, height / 2 - rim);
    final capSpanHalf = bIn * ellipseBandedCapRatio;
    final capPad = math.max(rim, height / 2 - capSpanHalf);
    final capChordWidth = math.max(
      48.0,
      2.0 * aIn * ellipseChordRatio(ellipseBandedCapRatio),
    );
    return (
      rim: rim,
      aIn: aIn,
      bIn: bIn,
      capPad: capPad,
      capChordWidth: capChordWidth,
    );
  }

  /// 计算椭圆中腹备注带 `[noteTop, noteBottom]` 上下两端最窄的内椭圆弦宽。
  static double ellipseBandNoteChordWidth({
    required double width,
    required double height,
    required double noteTop,
    required double noteBottom,
  }) {
    final m = ellipseBandedMetrics(width: width, height: height);
    final cy = height / 2;
    final uTop = ((noteTop - cy) / m.bIn).clamp(-0.96, 0.96);
    final uBot = ((noteBottom - cy) / m.bIn).clamp(-0.96, 0.96);
    final ratio = math.min(ellipseChordRatio(uTop), ellipseChordRatio(uBot));
    return math.max(48.0, 2.0 * m.aIn * ratio);
  }

  /// 按外框宽高计算单侧形状安全内边距。
  static ({double horizontal, double vertical}) perSideInsets(
    NodeShape shape, {
    required double width,
    required double height,
  }) {
    return switch (shape) {
      NodeShape.ellipse => (horizontal: width * 0.15, vertical: height * 0.15),
      NodeShape.diamond => (horizontal: width * 0.22, vertical: height * 0.29),
      NodeShape.hexagon => (
          horizontal: math.min(14.0, width * 0.16) + 2.0,
          vertical: 2.0,
        ),
      NodeShape.parallelogram => (
          horizontal: math.min(13.0, width * 0.14) + 2.0,
          vertical: 1.0,
        ),
      NodeShape.capsule => (horizontal: 6.0, vertical: 2.0),
      _ => (horizontal: 0.0, vertical: 0.0),
    };
  }

  /// 已知外框宽度时，扣除左右形状安全边距后的可用内部宽度。
  static double availableInnerWidth(NodeShape shape, double outerWidth) {
    final insetX =
        perSideInsets(shape, width: outerWidth, height: 0.0).horizontal;
    return math.max(48.0, outerWidth - insetX * 2);
  }

  /// 已知内部内容盒宽度时，推导可完整包裹该宽度的形状外框宽度。
  static double expandWidth(NodeShape shape, double innerWidth) {
    return switch (shape) {
      NodeShape.ellipse => innerWidth / ellipseInnerWidthRatio,
      NodeShape.diamond => innerWidth / diamondInnerWidthRatio,
      NodeShape.hexagon =>
        math.max(innerWidth + 32.0, (innerWidth + 4.0) / 0.68),
      NodeShape.parallelogram =>
        math.max(innerWidth + 30.0, (innerWidth + 4.0) / 0.72),
      NodeShape.capsule => innerWidth + 12.0,
      _ => innerWidth,
    };
  }

  /// 已知内部内容盒高度时，推导可完整包裹该高度的形状外框高度。
  static double expandHeight(NodeShape shape, double innerHeight) {
    return switch (shape) {
      NodeShape.ellipse => innerHeight / ellipseInnerHeightRatio,
      NodeShape.diamond => innerHeight / diamondInnerHeightRatio,
      NodeShape.hexagon => innerHeight + 4.0,
      NodeShape.parallelogram => innerHeight + 2.0,
      NodeShape.capsule => innerHeight + 4.0,
      _ => innerHeight,
    };
  }

  /// 已知内部内容盒宽高时，推导形状外框尺寸。
  static Size expandSize(
    NodeShape shape, {
    required double innerWidth,
    required double innerHeight,
  }) {
    return Size(
      expandWidth(shape, innerWidth),
      expandHeight(shape, innerHeight),
    );
  }
}

/// 导图配色方案、彩虹色盘、50 色网格、编号格式化与样式解析器。
class NodePalette {
  const NodePalette._();

  /// 8 套内置整图配色方案。
  static const List<MapColorScheme> colorSchemes = <MapColorScheme>[
    MapColorScheme(
      id: 'colorful',
      name: '多彩',
      rootFill: Color(0xFF1E293B),
      rootText: Color(0xFFFFFFFF),
      canvasBgLight: Color(0xFFF6F7F9),
      canvasBgDark: Color(0xFF121316),
      branchColors: <Color>[
        Color(0xFF3B6EF5),
        Color(0xFF0D9488),
        Color(0xFF6366F1),
        Color(0xFFD97706),
        Color(0xFFE11D48),
        Color(0xFF059669),
        Color(0xFF7C3AED),
        Color(0xFF475569),
      ],
    ),
    MapColorScheme(
      id: 'dawn',
      name: '晨曦',
      rootFill: Color(0xFF334155),
      rootText: Color(0xFFFFFFFF),
      canvasBgLight: Color(0xFFFFFBF7),
      canvasBgDark: Color(0xFF151418),
      branchColors: <Color>[
        Color(0xFFEA7B66),
        Color(0xFFF3A77C),
        Color(0xFF6BB5A2),
        Color(0xFF5DA3C7),
        Color(0xFF9C89D1),
        Color(0xFFE07A9A),
      ],
    ),
    MapColorScheme(
      id: 'vibrant',
      name: '活力',
      rootFill: Color(0xFF111827),
      rootText: Color(0xFFFFFFFF),
      canvasBgLight: Color(0xFFFAFBFD),
      canvasBgDark: Color(0xFF0E1117),
      branchColors: <Color>[
        Color(0xFFDC2626),
        Color(0xFF2563EB),
        Color(0xFFCA8A04),
        Color(0xFF16A34A),
        Color(0xFFEA580C),
        Color(0xFF7C3AED),
      ],
    ),
    MapColorScheme(
      id: 'code',
      name: '代码',
      rootFill: Color(0xFF1E293B),
      rootText: Color(0xFFF8FAFC),
      canvasBgLight: Color(0xFFF4F6F9),
      canvasBgDark: Color(0xFF0D1117),
      branchColors: <Color>[
        Color(0xFF3B82F6),
        Color(0xFF10B981),
        Color(0xFFA855F7),
        Color(0xFFF59E0B),
        Color(0xFFEC4899),
        Color(0xFF06B6D4),
      ],
    ),
    MapColorScheme(
      id: 'japanese',
      name: '和风',
      rootFill: Color(0xFF2B3A67),
      rootText: Color(0xFFFFFFFF),
      canvasBgLight: Color(0xFFFAF8F3),
      canvasBgDark: Color(0xFF141720),
      branchColors: <Color>[
        Color(0xFFC85A48),
        Color(0xFFD98A36),
        Color(0xFF5D7FA3),
        Color(0xFF4A6B5D),
        Color(0xFF8C5877),
        Color(0xFF6B7085),
      ],
    ),
    MapColorScheme(
      id: 'mint',
      name: '薄荷',
      rootFill: Color(0xFF0F766E),
      rootText: Color(0xFFFFFFFF),
      canvasBgLight: Color(0xFFF2FBF9),
      canvasBgDark: Color(0xFF0D1918),
      branchColors: <Color>[
        Color(0xFF0D9488),
        Color(0xFF0891B2),
        Color(0xFF059669),
        Color(0xFF0284C7),
        Color(0xFF14B8A6),
        Color(0xFF15803D),
      ],
    ),
    MapColorScheme(
      id: 'matcha',
      name: '绿茶',
      rootFill: Color(0xFF3F6212),
      rootText: Color(0xFFFFFFFF),
      canvasBgLight: Color(0xFFF7F8F2),
      canvasBgDark: Color(0xFF131710),
      branchColors: <Color>[
        Color(0xFF4D7C0F),
        Color(0xFF65A30D),
        Color(0xFF5E7E60),
        Color(0xFF856B45),
        Color(0xFF3D6E59),
        Color(0xFF7B8C52),
      ],
    ),
    MapColorScheme(
      id: 'rose',
      name: '玫瑰',
      rootFill: Color(0xFF881337),
      rootText: Color(0xFFFFFFFF),
      canvasBgLight: Color(0xFFFFF7F8),
      canvasBgDark: Color(0xFF1A1115),
      branchColors: <Color>[
        Color(0xFFE11D48),
        Color(0xFFDB2777),
        Color(0xFFBE185D),
        Color(0xFF9D174D),
        Color(0xFFF43F5E),
        Color(0xFF9333EA),
      ],
    ),
  ];

  /// 4 套彩虹分支色盘。
  static const List<RainbowPalette> rainbowPalettes = <RainbowPalette>[
    RainbowPalette(
      id: 'classic',
      name: '经典彩虹',
      colors: <Color>[
        Color(0xFF2563EB),
        Color(0xFF0D9488),
        Color(0xFF4F46E5),
        Color(0xFFD97706),
        Color(0xFFE11D48),
        Color(0xFF059669),
        Color(0xFF7C3AED),
        Color(0xFF475569),
      ],
    ),
    RainbowPalette(
      id: 'vivid',
      name: '鲜艳光谱',
      colors: <Color>[
        Color(0xFFEF4444),
        Color(0xFFF97316),
        Color(0xFFEAB308),
        Color(0xFF22C55E),
        Color(0xFF06B6D4),
        Color(0xFF3B82F6),
        Color(0xFF8B5CF6),
        Color(0xFFEC4899),
      ],
    ),
    RainbowPalette(
      id: 'pastel',
      name: '马卡龙',
      colors: <Color>[
        Color(0xFF60A5FA),
        Color(0xFF34D399),
        Color(0xFFA78BFA),
        Color(0xFFFBBF24),
        Color(0xFFFB7185),
        Color(0xFF38BDF8),
      ],
    ),
    RainbowPalette(
      id: 'sunset',
      name: '暖阳日落',
      colors: <Color>[
        Color(0xFFBE123C),
        Color(0xFFE11D48),
        Color(0xFFEA580C),
        Color(0xFFD97706),
        Color(0xFFCA8A04),
        Color(0xFF9333EA),
      ],
    ),
  ];

  /// 5 行 × 10 列弹出色板。
  static const List<String> colorGrid50 = <String>[
    // 灰阶（白 → 黑）
    '#FFFFFF', '#E5E7EB', '#D1D5DB', '#9CA3AF', '#6B7280',
    '#4B5563', '#374151', '#1F2937', '#111827', '#000000',
    // 柔和浅色
    '#FDE68A', '#FECACA', '#BBF7D0', '#99F6E4', '#BAE6FD',
    '#BFDBFE', '#C7D2FE', '#DDD6FE', '#F5D0FE', '#FBCFE8',
    // 明亮标准
    '#FBBF24', '#F87171', '#4ADE80', '#2DD4BF', '#38BDF8',
    '#60A5FA', '#818CF8', '#A78BFA', '#E879F9', '#F472B6',
    // 饱和主色
    '#EA580C', '#DC2626', '#16A34A', '#0D9488', '#0284C7',
    '#2563EB', '#4F46E5', '#7C3AED', '#C026D3', '#DB2777',
    // 沉稳深色
    '#9A3412', '#991B1B', '#166534', '#115E59', '#075985',
    '#1E3A8A', '#3730A3', '#5B21B6', '#86198F', '#9D174D',
  ];

  /// 常用语义 Emoji 快捷标记。
  static const List<String> quickEmojis = <String>[
    '🎯',
    '🔥',
    '⭐',
    '✅',
    '⚠️',
    '💡',
    '🚀',
    '📌',
    '📝',
    '🔒',
    '🎉',
    '❓',
  ];

  static const List<Color> branchColors = <Color>[
    Color(0xFF2563EB),
    Color(0xFF0D9488),
    Color(0xFF4F46E5),
    Color(0xFFD97706),
    Color(0xFFE11D48),
    Color(0xFF059669),
    Color(0xFF7C3AED),
    Color(0xFF475569),
  ];

  static MapColorScheme schemeById(String id) {
    return colorSchemes.firstWhere(
      (s) => s.id == id,
      orElse: () => colorSchemes.first,
    );
  }

  static RainbowPalette rainbowById(String id) {
    return rainbowPalettes.firstWhere(
      (p) => p.id == id,
      orElse: () => rainbowPalettes.first,
    );
  }

  static Color? parseHex(String? hex) {
    if (hex == null || hex.isEmpty) return null;
    final cleaned = hex.replaceAll('#', '').trim();
    if (cleaned.length != 6 && cleaned.length != 8) return null;
    final value = int.tryParse(
      cleaned.length == 6 ? 'FF$cleaned' : cleaned,
      radix: 16,
    );
    return value == null ? null : Color(value);
  }

  static String colorToHex(Color color) {
    final rgb = color.toARGB32() & 0xFFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  /// 预计算根下非自由一级分支的索引映射，供批量布局/渲染消除重复 O(N) 扫描。
  static Map<String, int> buildTopBranchIndexMap(MindMapProject project) {
    final root = project.rootNode;
    if (root == null) return const <String, int>{};
    final out = <String, int>{};
    var idx = 0;
    for (final cid in root.childrenIds) {
      if (project.nodes[cid]?.isFloating != true) {
        out[cid] = idx++;
      }
    }
    return out;
  }

  /// 解析节点最终生效的主分支主题色（综合方案、彩虹色盘与显式覆盖）。
  static Color resolveBranchColor(
    MindMapProject project,
    String nodeId,
    Color rootPrimary, {
    Map<String, int>? topBranchIndexMap,
  }) {
    final scheme = schemeById(project.canvasStyle.colorSchemeId);
    final target = project.nodes[nodeId];
    if (target == null) return scheme.rootFill;

    if (nodeId == project.rootNodeId) {
      return parseHex(target.style.fillColorHex) ??
          parseHex(target.style.accentColorHex) ??
          (project.canvasStyle.colorSchemeId == 'colorful'
              ? rootPrimary
              : scheme.rootFill);
    }

    String? currentId = nodeId;
    int? boundSlot;
    String? topBranchId;
    final visited = <String>{};
    while (currentId != null &&
        currentId != project.rootNodeId &&
        visited.add(currentId)) {
      final node = project.nodes[currentId];
      if (node == null) break;
      final explicit = parseHex(node.style.accentColorHex) ??
          parseHex(node.style.branchColorHex);
      if (explicit != null) return explicit;
      if (boundSlot == null && node.style.branchColorSlot != null) {
        boundSlot = node.style.branchColorSlot;
      }
      if (node.parentId == project.rootNodeId) {
        if (!node.isFloating) {
          topBranchId = node.id;
        }
        break;
      }
      currentId = node.parentId;
    }

    final activeColors = project.canvasStyle.rainbowBranch
        ? rainbowById(project.canvasStyle.rainbowPaletteId).colors
        : scheme.branchColors;

    // 优先使用节点绑定的稳定色盘槽位，避免重排/删除/分离导致颜色漂移
    if (boundSlot != null) {
      if (!project.canvasStyle.rainbowBranch) {
        return activeColors.first;
      }
      return activeColors[boundSlot % activeColors.length];
    }

    // 兼容旧版无 branchColorSlot 的 JSON，按非自由一级分支顺序回退取色
    final root = project.rootNode;
    if (root != null && topBranchId != null) {
      if (!project.canvasStyle.rainbowBranch) {
        return activeColors.first;
      }
      final int idx;
      if (topBranchIndexMap != null) {
        idx = topBranchIndexMap[topBranchId] ?? -1;
      } else {
        final nonFloating = root.childrenIds
            .where((cid) => project.nodes[cid]?.isFloating != true)
            .toList();
        idx = nonFloating.indexOf(topBranchId);
      }
      if (idx >= 0) {
        return activeColors[idx % activeColors.length];
      }
    }
    return scheme.rootFill;
  }

  /// 解析卡片形状（兼容旧版 `variant == minimalUnderline`）。
  static NodeShape resolveShape(MindNode node, int depth) {
    if (node.style.shape != null) return node.style.shape!;
    if (node.style.variant == NodeCardVariant.minimalUnderline) {
      return NodeShape.underline;
    }
    return depth == 0 ? NodeShape.capsule : NodeShape.roundedRect;
  }

  /// 解析填充模式（兼容旧版 `variant`）。
  static NodeFillMode resolveFillMode(MindNode node, int depth) {
    if (node.style.fillMode != null) return node.style.fillMode!;
    final shape = resolveShape(node, depth);
    if (shape == NodeShape.underline || shape == NodeShape.doubleUnderline) {
      return NodeFillMode.none;
    }
    return switch (node.style.variant) {
      NodeCardVariant.solidEmphasis => NodeFillMode.solid,
      NodeCardVariant.softFill => NodeFillMode.soft,
      NodeCardVariant.minimalUnderline => NodeFillMode.none,
      NodeCardVariant.accentBar => NodeFillMode.none,
      null => depth == 0
          ? NodeFillMode.solid
          : (depth == 1 ? NodeFillMode.soft : NodeFillMode.none),
    };
  }

  /// 解析边框样式（兼容旧版 `variant`）。
  static NodeBorderStyle resolveBorderStyle(MindNode node, int depth) {
    if (node.style.borderStyle != null) return node.style.borderStyle!;
    final shape = resolveShape(node, depth);
    if (shape == NodeShape.underline || shape == NodeShape.doubleUnderline) {
      return NodeBorderStyle.solid;
    }
    return switch (node.style.variant) {
      NodeCardVariant.minimalUnderline => NodeBorderStyle.none,
      _ => NodeBorderStyle.solid,
    };
  }

  /// 兼容旧代码入口。
  static NodeCardVariant resolveVariant(MindNode node, int depth) {
    if (node.style.variant != null) return node.style.variant!;
    if (node.style.shape == NodeShape.underline ||
        node.style.shape == NodeShape.doubleUnderline) {
      return NodeCardVariant.minimalUnderline;
    }
    return depth == 0
        ? NodeCardVariant.solidEmphasis
        : NodeCardVariant.softFill;
  }

  static FontWeight resolveFontWeight(String? name, {required bool isRoot}) {
    return switch (name) {
      'light' => FontWeight.w300,
      'regular' => FontWeight.w400,
      'medium' => FontWeight.w500,
      'bold' => FontWeight.w700,
      _ => isRoot ? FontWeight.w700 : FontWeight.w500,
    };
  }

  static TextAlign resolveTextAlign(NodeTextAlign? align) {
    return switch (align) {
      NodeTextAlign.center => TextAlign.center,
      NodeTextAlign.right => TextAlign.right,
      _ => TextAlign.left,
    };
  }

  static String? resolveFontFamily(String globalFontFamily) {
    return switch (globalFontFamily) {
      'serif' => 'SimSun',
      'mono' => 'Consolas',
      _ => 'MiSans',
    };
  }

  static List<String> resolveFontFallback(String globalFontFamily) {
    return switch (globalFontFamily) {
      'serif' => const <String>['SimSun', 'Songti SC', 'Georgia', 'serif'],
      'mono' => const <String>[
          'Consolas',
          'JetBrains Mono',
          'Courier New',
          'monospace',
        ],
      _ => const <String>[
          'MiSans',
          'Microsoft YaHei UI',
          'PingFang SC',
          'Segoe UI',
          'sans-serif',
        ],
    };
  }

  /// 格式化次级节点编号（`1.` / `A.` / `a.` / `I.`）。
  static String formatNumber(NodeNumberingStyle style, int oneBasedIndex) {
    if (oneBasedIndex <= 0) return '';
    return switch (style) {
      NodeNumberingStyle.none => '',
      NodeNumberingStyle.decimal => '$oneBasedIndex.',
      NodeNumberingStyle.upperAlpha => '${_toAlpha(oneBasedIndex, upper: true)}.',
      NodeNumberingStyle.lowerAlpha =>
        '${_toAlpha(oneBasedIndex, upper: false)}.',
      NodeNumberingStyle.roman => '${_toRoman(oneBasedIndex)}.',
    };
  }

  static String _toAlpha(int n, {required bool upper}) {
    var value = n;
    final buffer = StringBuffer();
    final baseCode = upper ? 65 : 97;
    while (value > 0) {
      value -= 1;
      buffer.writeCharCode(baseCode + (value % 26));
      value ~/= 26;
    }
    return buffer.toString().split('').reversed.join();
  }

  static String _toRoman(int n) {
    const pairs = <(int, String)>[
      (100, 'C'),
      (90, 'XC'),
      (50, 'L'),
      (40, 'XL'),
      (10, 'X'),
      (9, 'IX'),
      (5, 'V'),
      (4, 'IV'),
      (1, 'I'),
    ];
    var remaining = n.clamp(1, 399);
    final buffer = StringBuffer();
    for (final (val, sym) in pairs) {
      while (remaining >= val) {
        buffer.write(sym);
        remaining -= val;
      }
    }
    return buffer.toString();
  }
}
