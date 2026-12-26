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
