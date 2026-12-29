import 'dart:math' as math;
import 'dart:ui';

import '../canvas/annotations_painter.dart';
import '../canvas/tree_layout_engine.dart';
import '../models/mind_map_project.dart';
import '../models/mind_node.dart';
import '../theme/node_palette.dart';

/// SVG 导出配置项（纯世界坐标矢量输出，不受视口缩放或 GPU 纹理上限限制）。
class SvgExportOptions {
  const SvgExportOptions({
    this.padding = 48.0,
    this.includeBackground = true,
    this.darkMode = false,
    this.rootPrimary = const Color(0xFF2563EB),
    this.exportAllSheets = false,
    this.sheetGap = 72.0,
  });

  final double padding;
  final bool includeBackground;
  final bool darkMode;
  final Color rootPrimary;
  final bool exportAllSheets;
  final double sheetGap;
}

/// 单个画布的预计算矢量场景快照（供 SVG 与 PDF 导出器共享几何）。
class VectorSheetScene {
  const VectorSheetScene({
    required this.sheet,
    required this.sheetProject,
    required this.layout,
    required this.boundaries,
    required this.summaries,
    required this.relationships,
    required this.contentBounds,
    required this.backgroundColor,
    required this.topBranchIndexMap,
  });

  final MindCanvasSheet sheet;
  final MindMapProject sheetProject;
  final LayoutResult layout;
  final List<ResolvedBoundaryGeometry> boundaries;
  final List<ResolvedSummaryGeometry> summaries;
  final List<ResolvedRelationshipGeometry> relationships;
  final Rect contentBounds;
  final Color backgroundColor;
  final Map<String, int> topBranchIndexMap;

  /// 为指定画布构造完整的世界坐标矢量场景。
  static VectorSheetScene build({
    required MindMapProject sourceProject,
    required MindCanvasSheet sheet,
    LayoutResult? precomputedLayout,
    Color rootPrimary = const Color(0xFF2563EB),
    bool darkMode = false,
  }) {
    final sheetProject = MindMapProject(
      id: sourceProject.id,
      name: sheet.title.isNotEmpty ? sheet.title : sourceProject.name,
      rootNodeId: sheet.rootNodeId,
      layoutMode: sheet.layoutMode,
      canvasStyle: sheet.canvasStyle,
      nodes: sheet.nodes,
      relationships: sheet.relationships,
      boundaries: sheet.boundaries,
      summaries: sheet.summaries,
      inkStrokes: sheet.inkStrokes,
      activeSheetId: sheet.id,
      createdAt: sourceProject.createdAt,
      updatedAt: sourceProject.updatedAt,
    );

    final layout = precomputedLayout ??
        const TreeLayoutEngine().compute(
          sheetProject,
          rootPrimary: rootPrimary,
        );
    final boundaries = MindAnnotationsResolver.resolveBoundaries(
      sheetProject,
      layout,
      rootPrimary,
    );
    final summaries = MindAnnotationsResolver.resolveSummaries(
      sheetProject,
      layout,
      rootPrimary,
    );
    final relationships = MindAnnotationsResolver.resolveRelationships(
      sheetProject,
      layout,
      rootPrimary,
    );

    Rect? acc = layout.nodeRects.isEmpty ? null : layout.bounds;
    void includeRect(Rect r) {
      if (!r.left.isFinite ||
          !r.top.isFinite ||
          !r.right.isFinite ||
          !r.bottom.isFinite) {
        return;
      }
      acc = acc == null ? r : acc!.expandToInclude(r);
    }

    for (final b in boundaries) {
      includeRect(b.rect.inflate(14));
    }
    for (final s in summaries) {
      final labelW = math.max(72.0, s.summary.title.length * 11.0 + 24.0);
      final left = s.isLeftSide ? s.tipPoint.dx - labelW - 10 : s.tipPoint.dx;
      includeRect(
        Rect.fromLTRB(
          math.min(left, s.braceX - 12),
          s.topY - 8,
          math.max(left + labelW + 10, s.braceX + 12),
          s.bottomY + 8,
        ),
      );
    }
    for (final r in relationships) {
      includeRect(Rect.fromPoints(r.start, r.end).inflate(16));
      includeRect(Rect.fromPoints(r.control1, r.control2).inflate(16));
      includeRect(
        Rect.fromCenter(center: r.midpoint, width: 120, height: 32),
      );
    }
    for (final stroke in sheet.inkStrokes) {
      if (stroke.tool == InkToolKind.eraser || stroke.points.isEmpty) continue;
      if (stroke.scope == InkStrokeScope.pdfPage) continue;
      final anchorRect = stroke.scope == InkStrokeScope.node &&
              stroke.anchorNodeId != null
          ? layout.nodeRects[stroke.anchorNodeId!]
          : null;
      if (stroke.scope == InkStrokeScope.node && anchorRect == null) continue;
      for (final pt in stroke.points) {
        final world = stroke.scope == InkStrokeScope.node
            ? Offset(
                anchorRect!.left + pt.x * anchorRect.width,
                anchorRect.top + pt.y * anchorRect.height,
              )
            : pt.toOffset();
        includeRect(
          Rect.fromCircle(
            center: world,
            radius: math.max(2.0, stroke.strokeWidth * 0.5),
          ),
        );
      }
    }

    final scheme = NodePalette.schemeById(sheet.canvasStyle.colorSchemeId);
    final bgColor = NodePalette.parseHex(sheet.canvasStyle.backgroundColorHex) ??
        (darkMode ? scheme.canvasBgDark : scheme.canvasBgLight);

    return VectorSheetScene(
      sheet: sheet,
      sheetProject: sheetProject,
      layout: layout,
      boundaries: boundaries,
      summaries: summaries,
      relationships: relationships,
      contentBounds: acc ?? const Rect.fromLTWH(0, 0, 320, 180),
      backgroundColor: bgColor,
      topBranchIndexMap: NodePalette.buildTopBranchIndexMap(sheetProject),
    );
  }
}

/// 纯 Dart SVG 1.1 矢量导出器：
/// 直接基于 `TreeLayoutEngine` 计算的 `LayoutResult` 与标注几何生成标准 SVG 文本。
class MindMapSvgExporter {
  const MindMapSvgExporter._();

  static final RegExp _invalidXmlChars = RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]');

  /// 严格转义 XML 文本与属性值，防止畸形 XML 或脚本注入。
  static String escapeXml(String input) {
    final cleaned = input.replaceAll(_invalidXmlChars, '');
    return cleaned
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  static String _fmt(double v) {
    if (!v.isFinite) return '0';
    final rounded = (v * 100).roundToDouble() / 100;
    if (rounded == rounded.roundToDouble()) {
      return rounded.toInt().toString();
    }
    return rounded.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }

  static String _rgbHex(Color c) {
    final rgb = c.toARGB32() & 0xFFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  /// 导出整个项目（支持单画布或全部画布）为标准 SVG 1.1 字符串。
  static String exportProjectToSvg(
    MindMapProject project, {
    LayoutResult? activeSheetLayout,
    SvgExportOptions options = const SvgExportOptions(),
  }) {
    final allSheets = project.resolvedSheets;
    if (allSheets.isEmpty) {
      return _emptySvg(options);
    }

    final targetSheets = options.exportAllSheets
        ? allSheets
        : <MindCanvasSheet>[
            allSheets.firstWhere(
              (s) => s.id == project.activeSheetId,
              orElse: () => allSheets.first,
            ),
          ];

    final scenes = <VectorSheetScene>[
      for (final sheet in targetSheets)
        VectorSheetScene.build(
          sourceProject: project,
          sheet: sheet,
          precomputedLayout:
              sheet.id == project.activeSheetId ? activeSheetLayout : null,
          rootPrimary: options.rootPrimary,
          darkMode: options.darkMode,
        ),
    ];

    if (scenes.length == 1) {
      return exportSceneToSvg(scenes.first, options: options);
    }

    // 多画布垂直拼合为单张完整 SVG（每张画布附带标题栏与分隔线）
    const headerHeight = 36.0;
    final pad = options.padding;
    var maxW = 320.0;
    var totalH = pad;
    for (var i = 0; i < scenes.length; i++) {
      final b = scenes[i].contentBounds;
      if (b.width + pad * 2 > maxW) maxW = b.width + pad * 2;
      totalH += headerHeight + b.height + pad;
      if (i + 1 < scenes.length) totalH += options.sheetGap;
    }

    final buf = StringBuffer();
    final bgColor = scenes.first.backgroundColor;
    final titleColor =
        options.darkMode ? const Color(0xFFE2E8F0) : const Color(0xFF1E293B);
    final dividerColor =
        options.darkMode ? const Color(0xFF334155) : const Color(0xFFCBD5E1);

    buf.writeln('<?xml version="1.0" encoding="UTF-8"?>');
    buf.writeln(
      '<svg xmlns="http://www.w3.org/2000/svg" version="1.1" '
      'width="${_fmt(maxW)}" height="${_fmt(totalH)}" '
      'viewBox="0 0 ${_fmt(maxW)} ${_fmt(totalH)}">',
    );
    buf.writeln('  <title>${escapeXml(project.name)}</title>');
    if (options.includeBackground) {
      buf.writeln(
        '  <rect x="0" y="0" width="${_fmt(maxW)}" height="${_fmt(totalH)}" '
        'fill="${_rgbHex(bgColor)}" />',
      );
    }

    var cursorY = pad;
    for (var i = 0; i < scenes.length; i++) {
      final scene = scenes[i];
      final b = scene.contentBounds;
      final sheetTitle =
          scene.sheet.title.trim().isEmpty ? '画布 ${i + 1}' : scene.sheet.title;
      final fontStack = escapeXml(
        NodePalette.resolveFontFallback(
          scene.sheet.canvasStyle.globalFontFamily,
        ).join(', '),
      );

      if (i > 0) {
        final sepY = cursorY - options.sheetGap * 0.5;
        buf.writeln(
          '  <line x1="${_fmt(pad)}" y1="${_fmt(sepY)}" '
          'x2="${_fmt(maxW - pad)}" y2="${_fmt(sepY)}" '
          'stroke="${_rgbHex(dividerColor)}" stroke-width="1" '
          'stroke-dasharray="6 4" />',
        );
      }

      buf.writeln(
        '  <text x="${_fmt(pad)}" y="${_fmt(cursorY + 22)}" '
        'font-family="$fontStack" font-size="16" font-weight="700" '
        'fill="${_rgbHex(titleColor)}">${escapeXml(sheetTitle)}</text>',
      );

      final tx = pad - b.left;
      final ty = cursorY + headerHeight - b.top;
      buf.writeln(
        '  <g id="sheet_${escapeXml(scene.sheet.id)}" '
        'transform="translate(${_fmt(tx)}, ${_fmt(ty)})">',
      );
      _writeSceneLayers(buf, scene, options: options, indent: '    ');
      buf.writeln('  </g>');

      cursorY += headerHeight + b.height + pad + options.sheetGap;
    }

    buf.writeln('</svg>');
    return buf.toString();
  }

  /// 将单张已构建的矢量场景导出为 SVG 1.1 字符串。
  static String exportSceneToSvg(
    VectorSheetScene scene, {
    SvgExportOptions options = const SvgExportOptions(),
  }) {
    final pad = options.padding;
    final b = scene.contentBounds;
    final width = math.max(120.0, b.width + pad * 2);
    final height = math.max(80.0, b.height + pad * 2);
    final tx = pad - b.left;
    final ty = pad - b.top;

    final buf = StringBuffer();
    buf.writeln('<?xml version="1.0" encoding="UTF-8"?>');
    buf.writeln(
      '<svg xmlns="http://www.w3.org/2000/svg" version="1.1" '
      'width="${_fmt(width)}" height="${_fmt(height)}" '
      'viewBox="0 0 ${_fmt(width)} ${_fmt(height)}">',
    );
    buf.writeln('  <title>${escapeXml(scene.sheetProject.name)}</title>');
    if (options.includeBackground) {
      buf.writeln(
        '  <rect x="0" y="0" width="${_fmt(width)}" height="${_fmt(height)}" '
        'fill="${_rgbHex(scene.backgroundColor)}" />',
      );
    }
    buf.writeln(
      '  <g id="sheet_${escapeXml(scene.sheet.id)}" '
      'transform="translate(${_fmt(tx)}, ${_fmt(ty)})">',
    );
    _writeSceneLayers(buf, scene, options: options, indent: '    ');
    buf.writeln('  </g>');
    buf.writeln('</svg>');
    return buf.toString();
  }

  static String _emptySvg(SvgExportOptions options) {
    final bg = options.darkMode ? '#121316' : '#F6F7F9';
    return '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<svg xmlns="http://www.w3.org/2000/svg" version="1.1" '
        'width="320" height="180" viewBox="0 0 320 180">\n'
        '  <rect x="0" y="0" width="320" height="180" fill="$bg" />\n'
        '</svg>\n';
  }

  static void _writeSceneLayers(
    StringBuffer buf,
    VectorSheetScene scene, {
    required SvgExportOptions options,
    required String indent,
  }) {
    final fontStack = escapeXml(
      NodePalette.resolveFontFallback(
        scene.sheet.canvasStyle.globalFontFamily,
      ).join(', '),
    );

    // 1. 外框（Boundaries）
    if (scene.boundaries.isNotEmpty) {
      buf.writeln('$indent<g class="boundaries">');
      for (final b in scene.boundaries) {
        final r = b.rect;
        final hex = _rgbHex(b.color);
        buf.writeln(
          '$indent  <rect x="${_fmt(r.left)}" y="${_fmt(r.top)}" '
          'width="${_fmt(r.width)}" height="${_fmt(r.height)}" '
          'rx="14" ry="14" fill="$hex" fill-opacity="0.065" '
          'stroke="$hex" stroke-opacity="0.62" stroke-width="1.6" '
          'stroke-dasharray="7 5" />',
        );
        final title = b.boundary.title.trim();
        if (title.isNotEmpty) {
          final pillW = math.max(54.0, _estimateTextWidth(title, 11.5) + 18.0);
          final pillX = r.left + 12.0;
          final pillY = r.top - 11.0;
          buf.writeln(
            '$indent  <rect x="${_fmt(pillX)}" y="${_fmt(pillY)}" '
            'width="${_fmt(pillW)}" height="22" rx="11" ry="11" '
            'fill="$hex" />',
          );
          buf.writeln(
            '$indent  <text x="${_fmt(pillX + pillW * 0.5)}" '
            'y="${_fmt(pillY + 15)}" text-anchor="middle" '
            'font-family="$fontStack" font-size="11.5" font-weight="600" '
            'fill="#FFFFFF">${escapeXml(title)}</text>',
          );
        }
      }
      buf.writeln('$indent</g>');
    }

    // 2. 概要花括号与标签卡片（Summaries）
    if (scene.summaries.isNotEmpty) {
      buf.writeln('$indent<g class="summaries">');
      for (final s in scene.summaries) {
        final hex = _rgbHex(s.color);
        final dir = s.isLeftSide ? -1.0 : 1.0;
        final x0 = s.braceX - dir * 8.0;
        final xMid = s.braceX;
        final xTip = s.tipPoint.dx;
        final topY = s.topY;
        final botY = s.bottomY;
        final midY = s.tipPoint.dy;
        final span = math.max(12.0, botY - topY);
        final r = math.min(12.0, span * 0.22);

        final d = 'M ${_fmt(x0)} ${_fmt(topY)} '
            'Q ${_fmt(xMid)} ${_fmt(topY)} ${_fmt(xMid)} ${_fmt(topY + r)} '
            'L ${_fmt(xMid)} ${_fmt(midY - r)} '
            'Q ${_fmt(xMid)} ${_fmt(midY)} ${_fmt(xTip)} ${_fmt(midY)} '
            'Q ${_fmt(xMid)} ${_fmt(midY)} ${_fmt(xMid)} ${_fmt(midY + r)} '
            'L ${_fmt(xMid)} ${_fmt(botY - r)} '
            'Q ${_fmt(xMid)} ${_fmt(botY)} ${_fmt(x0)} ${_fmt(botY)}';
        buf.writeln(
          '$indent  <path d="$d" fill="none" stroke="$hex" '
          'stroke-opacity="0.78" stroke-width="1.8" '
          'stroke-linecap="round" stroke-linejoin="round" />',
        );

        final title = s.summary.title.trim().isEmpty ? '概要' : s.summary.title;
        final cardW = math.max(64.0, _estimateTextWidth(title, 12.5) + 22.0);
        const cardH = 30.0;
        final cardX = s.isLeftSide ? xTip - cardW - 6.0 : xTip + 6.0;
        final cardY = midY - cardH * 0.5;
        final cardFill = options.darkMode ? '#1E293B' : '#FFFFFF';
        final textFill = options.darkMode ? '#F8FAFC' : '#1E293B';
        buf.writeln(
          '$indent  <rect x="${_fmt(cardX)}" y="${_fmt(cardY)}" '
          'width="${_fmt(cardW)}" height="${_fmt(cardH)}" rx="8" ry="8" '
          'fill="$cardFill" stroke="$hex" stroke-width="1.5" />',
        );
        buf.writeln(
          '$indent  <text x="${_fmt(cardX + cardW * 0.5)}" '
          'y="${_fmt(cardY + 19.5)}" text-anchor="middle" '
          'font-family="$fontStack" font-size="12.5" font-weight="600" '
          'fill="$textFill">${escapeXml(title)}</text>',
        );
      }
      buf.writeln('$indent</g>');
    }

    // 3. 结构连线（Edges）
    if (scene.layout.edges.isNotEmpty) {
      buf.writeln('$indent<g class="edges">');
      final defaultEdgeColor =
          options.darkMode ? const Color(0xFF64748B) : const Color(0xFF94A3B8);
      for (final edge in scene.layout.edges) {
        if (edge.style == EdgeStyle.none) continue;
        final color = edge.color ?? defaultEdgeColor;
        final hex = _rgbHex(color);
        final d = buildEdgeSvgPath(edge);
        final dashAttr = edge.style == EdgeStyle.dashed
            ? ' stroke-dasharray="6 4"'
            : '';
        buf.writeln(
          '$indent  <path d="$d" fill="none" stroke="$hex" '
          'stroke-opacity="0.82" stroke-width="${_fmt(edge.strokeWidth)}" '
          'stroke-linecap="round" stroke-linejoin="round"$dashAttr />',
        );
        if (edge.endpoint != BranchEndpointStyle.none) {
          final dir = edge.isVertical
              ? const Offset(0, 1)
              : (edge.isLeftward ? const Offset(-1, 0) : const Offset(1, 0));
          _writeEndpointSvg(
            buf,
            edge.endpoint,
            edge.end,
            dir,
            hex,
            edge.strokeWidth,
            '$indent  ',
          );
        }
      }
      buf.writeln('$indent</g>');
    }

    // 4. 括号图花括号（BraceGroups）
    if (scene.layout.braceGroups.isNotEmpty) {
      buf.writeln('$indent<g class="brace-groups">');
      for (final group in scene.layout.braceGroups) {
        final hex = _rgbHex(group.color);
        for (final d in buildBraceGroupSvgPaths(group)) {
          buf.writeln(
            '$indent  <path d="$d" fill="none" stroke="$hex" '
            'stroke-opacity="0.82" stroke-width="${_fmt(group.strokeWidth)}" '
            'stroke-linecap="round" stroke-linejoin="round" />',
          );
        }
      }
      buf.writeln('$indent</g>');
    }

    // 5. 节点卡片（Nodes）
    buf.writeln('$indent<g class="nodes">');
    for (final entry in scene.layout.nodeRects.entries) {
      final node = scene.sheet.nodes[entry.key];
      if (node == null) continue;
      final depth = scene.layout.depths[entry.key] ?? 1;
      _writeNodeSvg(
        buf,
        scene: scene,
        node: node,
        rect: entry.value,
        depth: depth,
        fontStack: fontStack,
        options: options,
        indent: '$indent  ',
      );
    }
    buf.writeln('$indent</g>');

    // 6. 跨分支联系线（Relationships）
    if (scene.relationships.isNotEmpty) {
      buf.writeln('$indent<g class="relationships">');
      for (final rel in scene.relationships) {
        final hex = _rgbHex(rel.color);
        final d = 'M ${_fmt(rel.start.dx)} ${_fmt(rel.start.dy)} '
            'C ${_fmt(rel.control1.dx)} ${_fmt(rel.control1.dy)}, '
            '${_fmt(rel.control2.dx)} ${_fmt(rel.control2.dy)}, '
            '${_fmt(rel.end.dx)} ${_fmt(rel.end.dy)}';
        final dashAttr =
            rel.relationship.dashed ? ' stroke-dasharray="6.5 4.5"' : '';
        buf.writeln(
          '$indent  <path d="$d" fill="none" stroke="$hex" '
          'stroke-opacity="0.88" stroke-width="1.85" '
          'stroke-linecap="round"$dashAttr />',
        );
        buf.writeln(
          '$indent  <circle cx="${_fmt(rel.start.dx)}" '
          'cy="${_fmt(rel.start.dy)}" r="3.4" fill="$hex" />',
        );

        final t = rel.tangentAtEnd;
        final len = t.distance;
        if (len > 0.001) {
          final u = Offset(t.dx / len, t.dy / len);
          final perp = Offset(-u.dy, u.dx);
          const arrowLen = 9.0;
          const arrowHalfW = 4.6;
          final tip = rel.end;
          final p1 = tip - u * arrowLen + perp * arrowHalfW;
          final p2 = tip - u * arrowLen - perp * arrowHalfW;
          buf.writeln(
            '$indent  <polygon points="${_fmt(tip.dx)},${_fmt(tip.dy)} '
            '${_fmt(p1.dx)},${_fmt(p1.dy)} ${_fmt(p2.dx)},${_fmt(p2.dy)}" '
            'fill="$hex" />',
          );
        }

        final label = rel.relationship.label.trim();
        if (label.isNotEmpty) {
          final lw = math.max(36.0, _estimateTextWidth(label, 11.5) + 16.0);
          const lh = 22.0;
          final lx = rel.midpoint.dx - lw * 0.5;
          final ly = rel.midpoint.dy - lh * 0.5;
          final pillBg = options.darkMode ? '#1E293B' : '#FFFFFF';
          buf.writeln(
            '$indent  <rect x="${_fmt(lx)}" y="${_fmt(ly)}" '
            'width="${_fmt(lw)}" height="${_fmt(lh)}" rx="11" ry="11" '
            'fill="$pillBg" stroke="$hex" stroke-width="1.2" />',
          );
          buf.writeln(
            '$indent  <text x="${_fmt(rel.midpoint.dx)}" '
            'y="${_fmt(ly + 15)}" text-anchor="middle" '
            'font-family="$fontStack" font-size="11.5" font-weight="600" '
            'fill="$hex">${escapeXml(label)}</text>',
          );
        }
      }
      buf.writeln('$indent</g>');
    }

    // 7. 手绘墨迹（Ink Strokes）
    final visibleStrokes = scene.sheet.inkStrokes.where(
      (s) =>
          s.tool != InkToolKind.eraser &&
          s.points.isNotEmpty &&
          s.scope != InkStrokeScope.pdfPage,
    );
    if (visibleStrokes.isNotEmpty) {
      buf.writeln('$indent<g class="ink-strokes">');
      for (final stroke in visibleStrokes) {
        final anchorRect = stroke.scope == InkStrokeScope.node &&
                stroke.anchorNodeId != null
            ? scene.layout.nodeRects[stroke.anchorNodeId!]
            : null;
        if (stroke.scope == InkStrokeScope.node && anchorRect == null) continue;
        final pts = stroke.points.map((pt) {
          if (stroke.scope == InkStrokeScope.node) {
            return Offset(
              anchorRect!.left + pt.x * anchorRect.width,
              anchorRect.top + pt.y * anchorRect.height,
            );
          }
          return pt.toOffset();
        }).toList();
        final color = NodePalette.parseHex(stroke.colorHex) ??
            const Color(0xFF1E293B);
        final opacity = stroke.tool == InkToolKind.highlighter
            ? stroke.opacity.clamp(0.25, 0.55)
            : stroke.opacity.clamp(0.05, 1.0);
        if (pts.length == 1) {
          buf.writeln(
            '$indent  <circle cx="${_fmt(pts.first.dx)}" '
            'cy="${_fmt(pts.first.dy)}" '
            'r="${_fmt(math.max(1.0, stroke.strokeWidth * 0.5))}" '
            'fill="${_rgbHex(color)}" fill-opacity="${_fmt(opacity)}" />',
          );
        } else {
          final pathBuf = StringBuffer(
            'M ${_fmt(pts.first.dx)} ${_fmt(pts.first.dy)}',
          );
          for (var i = 1; i < pts.length; i++) {
            pathBuf.write(' L ${_fmt(pts[i].dx)} ${_fmt(pts[i].dy)}');
          }
          buf.writeln(
            '$indent  <path d="${pathBuf.toString()}" fill="none" '
            'stroke="${_rgbHex(color)}" stroke-opacity="${_fmt(opacity)}" '
            'stroke-width="${_fmt(stroke.strokeWidth)}" '
            'stroke-linecap="round" stroke-linejoin="round" />',
          );
        }
      }
      buf.writeln('$indent</g>');
    }
  }

  static void _writeNodeSvg(
    StringBuffer buf, {
    required VectorSheetScene scene,
    required MindNode node,
    required Rect rect,
    required int depth,
    required String fontStack,
    required SvgExportOptions options,
    required String indent,
  }) {
    final branchColor = NodePalette.resolveBranchColor(
      scene.sheetProject,
      node.id,
      options.rootPrimary,
      topBranchIndexMap: scene.topBranchIndexMap,
    );
    final shape = NodePalette.resolveShape(node, depth);
    final fillMode = NodePalette.resolveFillMode(node, depth);
    final borderStyle = NodePalette.resolveBorderStyle(node, depth);
    final explicitFill = NodePalette.parseHex(node.style.fillColorHex);
    final explicitBorder = NodePalette.parseHex(node.style.borderColorHex);
    final explicitText = NodePalette.parseHex(node.style.textColorHex);
    final strokeWidth =
        (node.style.borderWidth ?? NodeLineWeight.thin).strokeWidth;
    final radius = node.style.borderRadius ??
        (shape == NodeShape.rect
            ? 2.0
            : (shape == NodeShape.capsule ? rect.height * 0.5 : 10.0));

    final String fillAttr;
    final String fillOpacityAttr;
    if (fillMode == NodeFillMode.solid) {
      fillAttr = _rgbHex(explicitFill ?? branchColor);
      fillOpacityAttr = '';
    } else if (fillMode == NodeFillMode.soft) {
      fillAttr = _rgbHex(explicitFill ?? branchColor);
      fillOpacityAttr = options.darkMode ? ' fill-opacity="0.22"' : ' fill-opacity="0.12"';
    } else {
      fillAttr = options.darkMode ? '#1E293B' : '#FFFFFF';
      fillOpacityAttr = (shape == NodeShape.underline ||
              shape == NodeShape.doubleUnderline)
          ? ' fill-opacity="0"'
          : '';
    }

    final borderColor = explicitBorder ??
        (fillMode == NodeFillMode.solid
            ? branchColor
            : (options.darkMode
                ? const Color(0xFF334155)
                : const Color(0xFFD1D5DB)));
    final strokeAttr = borderStyle == NodeBorderStyle.none
        ? ' stroke="none"'
        : ' stroke="${_rgbHex(borderColor)}" stroke-width="${_fmt(strokeWidth)}"'
            '${borderStyle == NodeBorderStyle.dashed ? ' stroke-dasharray="5 3"' : ''}';

    buf.writeln('$indent<g data-node-id="${escapeXml(node.id)}">');

    // 节点几何形状
    switch (shape) {
      case NodeShape.roundedRect:
      case NodeShape.rect:
      case NodeShape.capsule:
        buf.writeln(
          '$indent  <rect x="${_fmt(rect.left)}" y="${_fmt(rect.top)}" '
          'width="${_fmt(rect.width)}" height="${_fmt(rect.height)}" '
          'rx="${_fmt(radius)}" ry="${_fmt(radius)}" '
          'fill="$fillAttr"$fillOpacityAttr$strokeAttr />',
        );
      case NodeShape.ellipse:
        buf.writeln(
          '$indent  <ellipse cx="${_fmt(rect.center.dx)}" '
          'cy="${_fmt(rect.center.dy)}" '
          'rx="${_fmt(rect.width * 0.5)}" ry="${_fmt(rect.height * 0.5)}" '
          'fill="$fillAttr"$fillOpacityAttr$strokeAttr />',
        );
      case NodeShape.diamond:
        final pts = '${_fmt(rect.center.dx)},${_fmt(rect.top)} '
            '${_fmt(rect.right)},${_fmt(rect.center.dy)} '
            '${_fmt(rect.center.dx)},${_fmt(rect.bottom)} '
            '${_fmt(rect.left)},${_fmt(rect.center.dy)}';
        buf.writeln(
          '$indent  <polygon points="$pts" '
          'fill="$fillAttr"$fillOpacityAttr$strokeAttr />',
        );
      case NodeShape.parallelogram:
        final skew = math.min(14.0, rect.width * 0.14);
        final pts = '${_fmt(rect.left + skew)},${_fmt(rect.top)} '
            '${_fmt(rect.right)},${_fmt(rect.top)} '
            '${_fmt(rect.right - skew)},${_fmt(rect.bottom)} '
            '${_fmt(rect.left)},${_fmt(rect.bottom)}';
        buf.writeln(
          '$indent  <polygon points="$pts" '
          'fill="$fillAttr"$fillOpacityAttr$strokeAttr />',
        );
      case NodeShape.hexagon:
        final cut = math.min(14.0, rect.width * 0.14);
        final pts = '${_fmt(rect.left + cut)},${_fmt(rect.top)} '
            '${_fmt(rect.right - cut)},${_fmt(rect.top)} '
            '${_fmt(rect.right)},${_fmt(rect.center.dy)} '
            '${_fmt(rect.right - cut)},${_fmt(rect.bottom)} '
            '${_fmt(rect.left + cut)},${_fmt(rect.bottom)} '
            '${_fmt(rect.left)},${_fmt(rect.center.dy)}';
        buf.writeln(
          '$indent  <polygon points="$pts" '
          'fill="$fillAttr"$fillOpacityAttr$strokeAttr />',
        );
      case NodeShape.underline:
        buf.writeln(
          '$indent  <line x1="${_fmt(rect.left)}" y1="${_fmt(rect.bottom - 1)}" '
          'x2="${_fmt(rect.right)}" y2="${_fmt(rect.bottom - 1)}" '
          'stroke="${_rgbHex(explicitBorder ?? branchColor)}" '
          'stroke-width="${_fmt(math.max(1.8, strokeWidth))}" '
          'stroke-linecap="round" />',
        );
      case NodeShape.doubleUnderline:
        buf.writeln(
          '$indent  <line x1="${_fmt(rect.left)}" y1="${_fmt(rect.bottom - 4)}" '
          'x2="${_fmt(rect.right)}" y2="${_fmt(rect.bottom - 4)}" '
          'stroke="${_rgbHex(explicitBorder ?? branchColor)}" '
          'stroke-width="1.4" stroke-linecap="round" />',
        );
        buf.writeln(
          '$indent  <line x1="${_fmt(rect.left)}" y1="${_fmt(rect.bottom - 1)}" '
          'x2="${_fmt(rect.right)}" y2="${_fmt(rect.bottom - 1)}" '
          'stroke="${_rgbHex(explicitBorder ?? branchColor)}" '
          'stroke-width="1.4" stroke-linecap="round" />',
        );
    }

    // 左侧色条（accentBar 风格）
    if (node.style.variant == NodeCardVariant.accentBar &&
        shape == NodeShape.roundedRect) {
      buf.writeln(
        '$indent  <rect x="${_fmt(rect.left + 2)}" y="${_fmt(rect.top + 5)}" '
        'width="3.5" height="${_fmt(math.max(8.0, rect.height - 10))}" '
        'rx="1.75" ry="1.75" fill="${_rgbHex(branchColor)}" />',
      );
    }

    // 文本颜色与字体大小
    final textColor = explicitText ??
        (fillMode == NodeFillMode.solid
            ? const Color(0xFFFFFFFF)
            : (options.darkMode
                ? const Color(0xFFF1F5F9)
                : const Color(0xFF0F172A)));
    final secondaryTextColor = fillMode == NodeFillMode.solid
        ? const Color(0xFFE2E8F0)
        : (options.darkMode
            ? const Color(0xFF94A3B8)
            : const Color(0xFF475569));
    final fontSize = node.style.fontSize ??
        (depth == 0 ? 16.0 : (depth == 1 ? 14.0 : 13.0));
    final fontWeight =
        NodePalette.resolveFontWeight(node.style.fontWeightName, isRoot: depth == 0)
            .value;

    // 组合标题前缀（编号 + 任务标记 + Emoji + 标题）
    final prefixParts = <String>[];
    final numLabel = scene.layout.numberLabels[node.id];
    if (numLabel != null && numLabel.isNotEmpty) prefixParts.add(numLabel);
    if (node.isTask) prefixParts.add(node.isDone ? '☑' : '☐');
    if (node.style.emoji != null && node.style.emoji!.trim().isNotEmpty) {
      prefixParts.add(node.style.emoji!.trim());
    }
    if (node.isDeliverable) prefixParts.add('★');
    final displayTitle = prefixParts.isEmpty
        ? node.title
        : '${prefixParts.join(' ')} ${node.title}';

    final detailLines = buildRichDetailLines(
      node,
      taskProgress: scene.layout.taskProgressMap[node.id],
      showNotes: node.isNoteExpanded || scene.sheet.canvasStyle.showAllNotes,
    );

    final innerPadX = depth == 0 ? 16.0 : 12.0;
    final maxTextW = math.max(40.0, rect.width - innerPadX * 2);
    final titleLines = wrapTextLines(displayTitle, maxTextW, fontSize);

    final align = node.style.textAlign ??
        (depth == 0 ? NodeTextAlign.center : NodeTextAlign.left);
    final textAnchor = switch (align) {
      NodeTextAlign.center => 'middle',
      NodeTextAlign.right => 'end',
      NodeTextAlign.left => 'start',
    };
    final textX = switch (align) {
      NodeTextAlign.center => rect.center.dx,
      NodeTextAlign.right => rect.right - innerPadX,
      NodeTextAlign.left => rect.left + innerPadX,
    };

    final lineHeight = fontSize * 1.32;
    const detailFontSize = 11.0;
    const detailLineH = 15.0;
    final totalBlockH = titleLines.length * lineHeight +
        (detailLines.isEmpty ? 0.0 : 4.0 + detailLines.length * detailLineH);
    var curY = rect.top +
        math.max(8.0, (rect.height - totalBlockH) * 0.5) +
        fontSize * 0.88;

    for (final line in titleLines) {
      if (curY > rect.bottom - 2) break;
      buf.writeln(
        '$indent  <text x="${_fmt(textX)}" y="${_fmt(curY)}" '
        'text-anchor="$textAnchor" font-family="$fontStack" '
        'font-size="${_fmt(fontSize)}" font-weight="$fontWeight" '
        'fill="${_rgbHex(textColor)}">${escapeXml(line)}</text>',
      );
      curY += lineHeight;
    }

    if (detailLines.isNotEmpty) {
      curY += 2.0;
      for (final dLine in detailLines) {
        if (curY > rect.bottom - 3) break;
        final clipped = clipTextToWidth(dLine, maxTextW, detailFontSize);
        buf.writeln(
          '$indent  <text x="${_fmt(rect.left + innerPadX)}" y="${_fmt(curY)}" '
          'text-anchor="start" font-family="$fontStack" '
          'font-size="${_fmt(detailFontSize)}" font-weight="400" '
          'fill="${_rgbHex(secondaryTextColor)}">${escapeXml(clipped)}</text>',
        );
        curY += detailLineH;
      }
    }

    buf.writeln('$indent</g>');
  }

  /// 生成节点富内容摘要行（供 SVG 与 PDF 导出器共享，不内嵌远程文件二进制）。
  static List<String> buildRichDetailLines(
    MindNode node, {
    TaskProgress? taskProgress,
    bool showNotes = false,
  }) {
    final out = <String>[];
    final p = node.payload;
    if (!node.isContentCollapsed) {
      switch (node.kind) {
        case NodeKind.topic:
          break;
        case NodeKind.link:
          final url = p?.linkDomain?.trim().isNotEmpty == true
              ? p!.linkDomain!.trim()
              : p?.linkUrl?.trim();
          if (url != null && url.isNotEmpty) out.add('🔗 $url');
        case NodeKind.checklist:
          for (final item
              in (p?.checklistItems ?? const <NodeChecklistItem>[]).take(4)) {
            out.add('${item.isDone ? '☑' : '☐'} ${item.text}');
          }
        case NodeKind.code:
          final lang = (p?.codeLanguage ?? 'code').trim();
          out.add('[$lang]');
          final code = (p?.codeContent ?? '').replaceAll('\r\n', '\n').trim();
          if (code.isNotEmpty) {
            for (final cl in code.split('\n').take(3)) {
              out.add(cl);
            }
          }
        case NodeKind.metric:
          final val = p?.metricValue?.trim() ?? '';
          final unit = p?.metricUnit?.trim() ?? '';
          final target = p?.metricTarget?.trim() ?? '';
          final summary = [
            if (val.isNotEmpty) '$val$unit',
            if (target.isNotEmpty) '/ $target$unit',
          ].join(' ');
          if (summary.isNotEmpty) out.add('📊 $summary');
        case NodeKind.callout:
          final tone = p?.calloutTone?.trim() ?? 'idea';
          out.add('[$tone]');
        case NodeKind.image:
          final label = p?.imageWebUrl?.trim().isNotEmpty == true
              ? p!.imageWebUrl!.trim()
              : (p?.effectiveImageLocalPath ?? '图片');
          out.add('🖼 $label');
        case NodeKind.file:
          final name = p?.fileRef?.name ?? node.title;
          out.add('📎 $name');
      }
    }
    if (taskProgress != null && taskProgress.hasTasks && node.kind == NodeKind.topic) {
      out.add('任务 ${taskProgress.done}/${taskProgress.total}');
    }
    if (showNotes && node.hasNote) {
      for (final nLine in node.note.replaceAll('\r\n', '\n').split('\n').take(2)) {
        if (nLine.trim().isNotEmpty) out.add(nLine.trim());
      }
    }
    return out;
  }

  /// 计算连线的 SVG path `d` 字符串（与 `MindMapEdgePainter.buildEdgePath` 几何一致）。
  static String buildEdgeSvgPath(LayoutEdge edge) {
    final s = edge.start;
    final e = edge.end;
    if (edge.isVertical) {
      final midY = (s.dy + e.dy) / 2;
      final dyHalf = (e.dy - s.dy).abs() / 2;
      final dx = e.dx - s.dx;
      if (edge.style == EdgeStyle.bezier) {
        final handle = math.max(24.0, dyHalf * 0.9);
        final dirY = e.dy >= s.dy ? 1.0 : -1.0;
        return 'M ${_fmt(s.dx)} ${_fmt(s.dy)} '
            'C ${_fmt(s.dx)} ${_fmt(s.dy + handle * dirY)}, '
            '${_fmt(e.dx)} ${_fmt(e.dy - handle * dirY)}, '
            '${_fmt(e.dx)} ${_fmt(e.dy)}';
      }
      final r = math.min(10.0, math.min(dyHalf, dx.abs() / 2));
      if (r < 1.0) {
        return 'M ${_fmt(s.dx)} ${_fmt(s.dy)} '
            'L ${_fmt(s.dx)} ${_fmt(midY)} '
            'L ${_fmt(e.dx)} ${_fmt(midY)} '
            'L ${_fmt(e.dx)} ${_fmt(e.dy)}';
      }
      final dirY = e.dy >= s.dy ? 1.0 : -1.0;
      final dirX = dx >= 0 ? 1.0 : -1.0;
      return 'M ${_fmt(s.dx)} ${_fmt(s.dy)} '
          'L ${_fmt(s.dx)} ${_fmt(midY - r * dirY)} '
          'Q ${_fmt(s.dx)} ${_fmt(midY)} ${_fmt(s.dx + r * dirX)} ${_fmt(midY)} '
          'L ${_fmt(e.dx - r * dirX)} ${_fmt(midY)} '
          'Q ${_fmt(e.dx)} ${_fmt(midY)} ${_fmt(e.dx)} ${_fmt(midY + r * dirY)} '
          'L ${_fmt(e.dx)} ${_fmt(e.dy)}';
    }

    if (edge.style == EdgeStyle.orthogonal) {
      final midX = (s.dx + e.dx) / 2;
      final dxHalf = (e.dx - s.dx).abs() / 2;
      final dy = e.dy - s.dy;
      final r = math.min(10.0, math.min(dxHalf, dy.abs() / 2));
      if (r < 1.0) {
        return 'M ${_fmt(s.dx)} ${_fmt(s.dy)} '
            'L ${_fmt(midX)} ${_fmt(s.dy)} '
            'L ${_fmt(midX)} ${_fmt(e.dy)} '
            'L ${_fmt(e.dx)} ${_fmt(e.dy)}';
      }
      final dirX = e.dx >= s.dx ? 1.0 : -1.0;
      final dirY = dy >= 0 ? 1.0 : -1.0;
      return 'M ${_fmt(s.dx)} ${_fmt(s.dy)} '
          'L ${_fmt(midX - r * dirX)} ${_fmt(s.dy)} '
          'Q ${_fmt(midX)} ${_fmt(s.dy)} ${_fmt(midX)} ${_fmt(s.dy + r * dirY)} '
          'L ${_fmt(midX)} ${_fmt(e.dy - r * dirY)} '
          'Q ${_fmt(midX)} ${_fmt(e.dy)} ${_fmt(midX + r * dirX)} ${_fmt(e.dy)} '
          'L ${_fmt(e.dx)} ${_fmt(e.dy)}';
    }

    final dx = (e.dx - s.dx).abs();
    final handle = math.max(32.0, dx * 0.48);
    final dir = edge.isLeftward ? -1.0 : 1.0;
    return 'M ${_fmt(s.dx)} ${_fmt(s.dy)} '
        'C ${_fmt(s.dx + handle * dir)} ${_fmt(s.dy)}, '
        '${_fmt(e.dx - handle * dir)} ${_fmt(e.dy)}, '
        '${_fmt(e.dx)} ${_fmt(e.dy)}';
  }

  /// 计算括号图花括号的 SVG path 列表（与 `MindMapEdgePainter._drawBraceGroup` 一致）。
  static List<String> buildBraceGroupSvgPaths(BraceGroup group) {
    final anchors = group.childAnchors;
    if (anchors.isEmpty) return const <String>[];

    final p = group.parentAnchor;
    final bx = group.bracketX;
    if (anchors.length == 1) {
      final a = anchors.first;
      return <String>[
        'M ${_fmt(p.dx)} ${_fmt(p.dy)} '
            'C ${_fmt(bx)} ${_fmt(p.dy)}, ${_fmt(bx)} ${_fmt(a.dy)}, '
            '${_fmt(a.dx)} ${_fmt(a.dy)}',
      ];
    }

    final topY = anchors.first.dy;
    final botY = anchors.last.dy;
    final midY = (topY + botY) / 2;
    final r = math.min(12.0, (botY - topY) * 0.18);

    final paths = <String>[
      'M ${_fmt(p.dx)} ${_fmt(p.dy)} L ${_fmt(bx - r * 0.7)} ${_fmt(midY)}',
      'M ${_fmt(bx - r * 0.7)} ${_fmt(midY)} '
          'Q ${_fmt(bx)} ${_fmt(midY)} ${_fmt(bx)} ${_fmt(midY - r)} '
          'L ${_fmt(bx)} ${_fmt(topY + r)} '
          'Q ${_fmt(bx)} ${_fmt(topY)} ${_fmt(bx + r)} ${_fmt(topY)} '
          'L ${_fmt(anchors.first.dx)} ${_fmt(topY)}',
      'M ${_fmt(bx - r * 0.7)} ${_fmt(midY)} '
          'Q ${_fmt(bx)} ${_fmt(midY)} ${_fmt(bx)} ${_fmt(midY + r)} '
          'L ${_fmt(bx)} ${_fmt(botY - r)} '
          'Q ${_fmt(bx)} ${_fmt(botY)} ${_fmt(bx + r)} ${_fmt(botY)} '
          'L ${_fmt(anchors.last.dx)} ${_fmt(botY)}',
    ];
    for (var i = 1; i < anchors.length - 1; i++) {
      paths.add(
        'M ${_fmt(bx)} ${_fmt(anchors[i].dy)} '
        'L ${_fmt(anchors[i].dx)} ${_fmt(anchors[i].dy)}',
      );
    }
    return paths;
  }

  static void _writeEndpointSvg(
    StringBuffer buf,
    BranchEndpointStyle style,
    Offset tip,
    Offset dir,
    String hex,
    double strokeWidth,
    String indent,
  ) {
    final len = math.max(6.5, strokeWidth * 3.4);
    final perp = Offset(-dir.dy, dir.dx);
    switch (style) {
      case BranchEndpointStyle.none:
        return;
      case BranchEndpointStyle.dot:
        final c = tip - dir * (len * 0.35);
        buf.writeln(
          '$indent<circle cx="${_fmt(c.dx)}" cy="${_fmt(c.dy)}" '
          'r="${_fmt(len * 0.42)}" fill="$hex" />',
        );
      case BranchEndpointStyle.arrow:
        final back = tip - dir * len;
        final p1 = back + perp * (len * 0.55);
        final p2 = back - perp * (len * 0.55);
        buf.writeln(
          '$indent<path d="M ${_fmt(p1.dx)} ${_fmt(p1.dy)} '
          'L ${_fmt(tip.dx)} ${_fmt(tip.dy)} L ${_fmt(p2.dx)} ${_fmt(p2.dy)}" '
          'fill="none" stroke="$hex" '
          'stroke-width="${_fmt(math.max(1.5, strokeWidth))}" '
          'stroke-linecap="round" stroke-linejoin="round" />',
        );
      case BranchEndpointStyle.triangle:
        final back = tip - dir * len;
        final p1 = back + perp * (len * 0.52);
        final p2 = back - perp * (len * 0.52);
        buf.writeln(
          '$indent<polygon points="${_fmt(tip.dx)},${_fmt(tip.dy)} '
          '${_fmt(p1.dx)},${_fmt(p1.dy)} ${_fmt(p2.dx)},${_fmt(p2.dy)}" '
          'fill="$hex" />',
        );
      case BranchEndpointStyle.square:
        final center = tip - dir * (len * 0.45);
        final half = len * 0.38;
        buf.writeln(
          '$indent<rect x="${_fmt(center.dx - half)}" '
          'y="${_fmt(center.dy - half)}" '
          'width="${_fmt(half * 2)}" height="${_fmt(half * 2)}" fill="$hex" />',
        );
      case BranchEndpointStyle.diamond:
        final half = len * 0.52;
        final mid = tip - dir * half;
        final tail = tip - dir * (half * 2);
        final p1 = mid + perp * half;
        final p2 = mid - perp * half;
        buf.writeln(
          '$indent<polygon points="${_fmt(tip.dx)},${_fmt(tip.dy)} '
          '${_fmt(p1.dx)},${_fmt(p1.dy)} ${_fmt(tail.dx)},${_fmt(tail.dy)} '
          '${_fmt(p2.dx)},${_fmt(p2.dy)}" fill="$hex" />',
        );
    }
  }

  static double _estimateCharWidth(int codeUnit, double fontSize) {
    if (codeUnit > 0x2E80) return fontSize * 1.02;
    if (codeUnit == 0x20) return fontSize * 0.32;
    if (codeUnit >= 0x41 && codeUnit <= 0x5A) return fontSize * 0.66;
    return fontSize * 0.56;
  }

  static double _estimateTextWidth(String text, double fontSize) {
    var w = 0.0;
    for (final rune in text.runes) {
      w += _estimateCharWidth(rune, fontSize);
    }
    return w;
  }

  /// 纯 Dart 文本换行估算（支持中英文混排）。
  static List<String> wrapTextLines(
    String text,
    double maxWidth,
    double fontSize,
  ) {
    final result = <String>[];
    for (final rawLine in text.replaceAll('\r\n', '\n').split('\n')) {
      if (rawLine.isEmpty) {
        result.add('');
        continue;
      }
      final current = StringBuffer();
      var width = 0.0;
      for (final rune in rawLine.runes) {
        final ch = String.fromCharCode(rune);
        final cw = _estimateCharWidth(rune, fontSize);
        if (width + cw > maxWidth && current.isNotEmpty) {
          result.add(current.toString());
          current.clear();
          width = 0.0;
        }
        current.write(ch);
        width += cw;
      }
      if (current.isNotEmpty) {
        result.add(current.toString());
      }
    }
    return result.isEmpty ? const <String>[''] : result;
  }

  static String clipTextToWidth(
    String text,
    double maxWidth,
    double fontSize,
  ) {
    if (_estimateTextWidth(text, fontSize) <= maxWidth) return text;
    final buf = StringBuffer();
    var w = 0.0;
    final limit = math.max(fontSize, maxWidth - fontSize);
    for (final rune in text.runes) {
      final cw = _estimateCharWidth(rune, fontSize);
      if (w + cw > limit) break;
      buf.writeCharCode(rune);
      w += cw;
    }
    return '${buf.toString()}…';
  }
}
