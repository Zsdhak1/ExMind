import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../canvas/tree_layout_engine.dart';
import '../models/mind_map_project.dart';
import '../models/mind_node.dart';
import '../theme/node_palette.dart';
import 'mind_map_svg_exporter.dart';
import 'pdf_document_writer.dart';

/// 标准打印纸张尺寸（单位：PDF 点，1 inch = 72 pt）。
class PdfPageFormat {
  const PdfPageFormat(this.widthPt, this.heightPt, {this.name = 'Custom'});

  final double widthPt;
  final double heightPt;
  final String name;

  static const PdfPageFormat a4 = PdfPageFormat(595.28, 841.89, name: 'A4');
  static const PdfPageFormat a3 = PdfPageFormat(841.89, 1190.55, name: 'A3');
  static const PdfPageFormat letter = PdfPageFormat(612.0, 792.0, name: 'Letter');

  Size resolveSize({
    required PdfPageOrientation orientation,
    required Rect contentBounds,
  }) {
    final shortSide = math.min(widthPt, heightPt);
    final longSide = math.max(widthPt, heightPt);
    final bool landscape = switch (orientation) {
      PdfPageOrientation.landscape => true,
      PdfPageOrientation.portrait => false,
      PdfPageOrientation.auto => contentBounds.width >= contentBounds.height,
    };
    return landscape ? Size(longSide, shortSide) : Size(shortSide, longSide);
  }
}

/// PDF 页面方向策略。
enum PdfPageOrientation {
  auto,
  landscape,
  portrait,
}

/// PDF 分页排版模式：
/// - `fitToPage`：每张画布自适应缩放为单页；
/// - `tiled`：大图按真实比例平铺切分为多页（适合 6000px+ 巨型导图拼接打印）。
enum PdfPaginationMode {
  fitToPage,
  tiled,
}

/// PDF 导出配置项。
class PdfExportOptions {
  const PdfExportOptions({
    this.pageFormat = PdfPageFormat.a4,
    this.orientation = PdfPageOrientation.auto,
    this.paginationMode = PdfPaginationMode.fitToPage,
    this.marginPt = 36.0,
    this.tileScale = 0.72,
    this.maxTilesPerSheet = 64,
    this.exportAllSheets = true,
    this.includeBackground = true,
    this.darkMode = false,
    this.rootPrimary = const Color(0xFF2563EB),
    this.regularFontBytes,
    this.semiboldFontBytes,
  });

  final PdfPageFormat pageFormat;
  final PdfPageOrientation orientation;
  final PdfPaginationMode paginationMode;
  final double marginPt;
  final double tileScale;
  final int maxTilesPerSheet;
  final bool exportAllSheets;
  final bool includeBackground;
  final bool darkMode;
  final Color rootPrimary;
  final Uint8List? regularFontBytes;
  final Uint8List? semiboldFontBytes;
}

/// PDF 导出结果，附带页数与画布数摘要供 UI 提示与测试校验。
class PdfExportResult {
  const PdfExportResult({
    required this.bytes,
    required this.pageCount,
    required this.sheetCount,
  });

  final Uint8List bytes;
  final int pageCount;
  final int sheetCount;
}

/// 纯 Dart 矢量 PDF 导出器：
/// 直接复用 `TreeLayoutEngine` 计算的 `LayoutResult` 与标注几何，支持单页自适应与多页平铺打印。
class MindMapPdfExporter {
  const MindMapPdfExporter._();

  static const double _contentPadWorld = 32.0;
  static const double _footerHeightPt = 18.0;

  /// 将项目导出为矢量 PDF 文档字节流。
  static PdfExportResult exportProjectToPdf(
    MindMapProject project, {
    LayoutResult? activeSheetLayout,
    PdfExportOptions options = const PdfExportOptions(),
  }) {
    final regularFont = options.regularFontBytes != null
        ? PdfTrueTypeFont.tryParse(
            options.regularFontBytes!,
            fallbackName: 'MiSans-Regular',
          )
        : null;
    final semiboldFont = options.semiboldFontBytes != null
        ? PdfTrueTypeFont.tryParse(
            options.semiboldFontBytes!,
            fallbackName: 'MiSans-Semibold',
          )
        : null;

    final doc = PdfDocumentWriter(
      title: project.name,
      regularFont: regularFont,
      semiboldFont: semiboldFont,
    );

    final allSheets = project.resolvedSheets;
    final targetSheets = allSheets.isEmpty
        ? const <MindCanvasSheet>[]
        : (options.exportAllSheets
            ? allSheets
            : <MindCanvasSheet>[
                allSheets.firstWhere(
                  (s) => s.id == project.activeSheetId,
                  orElse: () => allSheets.first,
                ),
              ]);

    if (targetSheets.isEmpty) {
      final size = options.pageFormat.resolveSize(
        orientation: options.orientation,
        contentBounds: const Rect.fromLTWH(0, 0, 800, 600),
      );
      doc.addPage(width: size.width, height: size.height);
      return PdfExportResult(bytes: doc.save(), pageCount: 1, sheetCount: 0);
    }

    for (var i = 0; i < targetSheets.length; i++) {
      final sheet = targetSheets[i];
      final scene = VectorSheetScene.build(
        sourceProject: project,
        sheet: sheet,
        precomputedLayout:
            sheet.id == project.activeSheetId ? activeSheetLayout : null,
        rootPrimary: options.rootPrimary,
        darkMode: options.darkMode,
      );
      _renderSheetPages(
        doc,
        scene,
        sheetIndex: i,
        totalSheets: targetSheets.length,
        options: options,
      );
    }

    return PdfExportResult(
      bytes: doc.save(),
      pageCount: doc.pageCount,
      sheetCount: targetSheets.length,
    );
  }

  static void _renderSheetPages(
    PdfDocumentWriter doc,
    VectorSheetScene scene, {
    required int sheetIndex,
    required int totalSheets,
    required PdfExportOptions options,
  }) {
    final paddedWorld = scene.contentBounds.inflate(_contentPadWorld);
    final pageSize = options.pageFormat.resolveSize(
      orientation: options.orientation,
      contentBounds: paddedWorld,
    );
    final margin = options.marginPt.clamp(8.0, math.min(pageSize.width, pageSize.height) * 0.25);
    final printableW = math.max(72.0, pageSize.width - margin * 2);
    final printableH = math.max(72.0, pageSize.height - margin * 2 - _footerHeightPt);
    final printableRect = Rect.fromLTWH(margin, margin, printableW, printableH);

    final sheetTitle = scene.sheet.title.trim().isEmpty
        ? '画布 ${sheetIndex + 1}'
        : scene.sheet.title;

    if (options.paginationMode == PdfPaginationMode.fitToPage) {
      final scale = math.min(
        printableW / math.max(1.0, paddedWorld.width),
        printableH / math.max(1.0, paddedWorld.height),
      );
      final drawnW = paddedWorld.width * scale;
      final drawnH = paddedWorld.height * scale;
      final offsetX = printableRect.left + (printableW - drawnW) * 0.5;
      final offsetY = printableRect.top + (printableH - drawnH) * 0.5;

      final page = doc.addPage(width: pageSize.width, height: pageSize.height);
      _paintPageBackground(page, scene, options);
      page.save();
      page.clipRect(printableRect);
      _paintScene(
        page,
        scene,
        options: options,
        worldOrigin: paddedWorld.topLeft,
        pageOrigin: Offset(offsetX, offsetY),
        scale: scale,
      );
      page.restore();
      _paintFooter(
        page,
        label: totalSheets > 1
            ? '$sheetTitle (${sheetIndex + 1}/$totalSheets)'
            : sheetTitle,
        margin: margin,
        pageSize: pageSize,
        darkMode: options.darkMode,
      );
      return;
    }

    // 平铺分页模式（Tiled Multi-Page）
    var effectiveScale = options.tileScale.clamp(0.15, 2.0);
    var cols = math.max(1, (paddedWorld.width * effectiveScale / printableW).ceil());
    var rows = math.max(1, (paddedWorld.height * effectiveScale / printableH).ceil());
    final maxTiles = math.max(1, options.maxTilesPerSheet);
    if (cols * rows > maxTiles) {
      final shrink = math.sqrt(maxTiles / (cols * rows));
      effectiveScale *= shrink;
      cols = math.max(1, (paddedWorld.width * effectiveScale / printableW).ceil());
      rows = math.max(1, (paddedWorld.height * effectiveScale / printableH).ceil());
    }

    final tileWorldW = printableW / effectiveScale;
    final tileWorldH = printableH / effectiveScale;
    final totalTiles = cols * rows;
    var tileNum = 0;

    for (var row = 0; row < rows; row++) {
      for (var col = 0; col < cols; col++) {
        tileNum++;
        final page = doc.addPage(width: pageSize.width, height: pageSize.height);
        _paintPageBackground(page, scene, options);

        final tileOriginWorld = Offset(
          paddedWorld.left + col * tileWorldW,
          paddedWorld.top + row * tileWorldH,
        );

        page.save();
        page.clipRect(printableRect);
        _paintScene(
          page,
          scene,
          options: options,
          worldOrigin: tileOriginWorld,
          pageOrigin: printableRect.topLeft,
          scale: effectiveScale,
        );
        page.restore();

        // 绘制细微可打印裁切边框（便于多页拼接）
        if (totalTiles > 1) {
          page.setStrokeColor(
            options.darkMode ? const Color(0xFF475569) : const Color(0xFFCBD5E1),
            opacity: 0.7,
          );
          page.setLineWidth(0.5);
          page.setDash(const <double>[3, 3]);
          page.drawRect(printableRect, stroke: true);
          page.setDash(null);
        }

        _paintFooter(
          page,
          label: '$sheetTitle · 第 $tileNum/$totalTiles 页 (R${row + 1}C${col + 1})',
          margin: margin,
          pageSize: pageSize,
          darkMode: options.darkMode,
        );
      }
    }
  }

  static void _paintPageBackground(
    PdfPageCanvas page,
    VectorSheetScene scene,
    PdfExportOptions options,
  ) {
    if (!options.includeBackground) return;
    page.setFillColor(scene.backgroundColor);
    page.drawRect(Rect.fromLTWH(0, 0, page.width, page.height), fill: true);
  }

  static void _paintFooter(
    PdfPageCanvas page, {
    required String label,
    required double margin,
    required Size pageSize,
    required bool darkMode,
  }) {
    final footerColor =
        darkMode ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    page.drawText(
      label,
      margin,
      pageSize.height - margin * 0.45,
      fontSize: 8.5,
      color: footerColor,
    );
  }

  static void _paintScene(
    PdfPageCanvas page,
    VectorSheetScene scene, {
    required PdfExportOptions options,
    required Offset worldOrigin,
    required Offset pageOrigin,
    required double scale,
  }) {
    Offset pt(Offset w) => Offset(
          pageOrigin.dx + (w.dx - worldOrigin.dx) * scale,
          pageOrigin.dy + (w.dy - worldOrigin.dy) * scale,
        );
    Rect rect(Rect r) => Rect.fromLTRB(
          pageOrigin.dx + (r.left - worldOrigin.dx) * scale,
          pageOrigin.dy + (r.top - worldOrigin.dy) * scale,
          pageOrigin.dx + (r.right - worldOrigin.dx) * scale,
          pageOrigin.dy + (r.bottom - worldOrigin.dy) * scale,
        );
    double sw(double w) => math.max(0.35, w * scale);

    page.setRoundCapJoin();

    // 1. 外框（Boundaries）
    for (final b in scene.boundaries) {
      final br = rect(b.rect);
      page.setFillColor(b.color, opacity: 0.065);
      page.drawRRect(br, 14.0 * scale, fill: true);

      page.setStrokeColor(b.color, opacity: 0.62);
      page.setLineWidth(sw(1.6));
      page.setDash(<double>[7.0 * scale, 5.0 * scale]);
      page.drawRRect(br, 14.0 * scale, stroke: true);
      page.setDash(null);

      final title = b.boundary.title.trim();
      if (title.isNotEmpty) {
        final fs = math.max(4.5, 11.5 * scale);
        final pillW = math.max(54.0, title.length * 10.5 + 18.0) * scale;
        final pillH = 22.0 * scale;
        final pillRect = Rect.fromLTWH(
          br.left + 12.0 * scale,
          br.top - 11.0 * scale,
          pillW,
          pillH,
        );
        page.setFillColor(b.color);
        page.drawRRect(pillRect, pillH * 0.5, fill: true);
        page.drawText(
          title,
          pillRect.center.dx,
          pillRect.top + pillH * 0.68,
          fontSize: fs,
          color: const Color(0xFFFFFFFF),
          bold: true,
          align: 'middle',
        );
      }
    }

    // 2. 概要（Summaries）
    for (final s in scene.summaries) {
      final dir = s.isLeftSide ? -1.0 : 1.0;
      final x0 = s.braceX - dir * 8.0;
      final xMid = s.braceX;
      final xTip = s.tipPoint.dx;
      final topY = s.topY;
      final botY = s.bottomY;
      final midY = s.tipPoint.dy;
      final span = math.max(12.0, botY - topY);
      final r = math.min(12.0, span * 0.22);

      page.setStrokeColor(s.color, opacity: 0.78);
      page.setLineWidth(sw(1.8));
      page.drawPathSegments((p) {
        final p0 = pt(Offset(x0, topY));
        final pMidTop = pt(Offset(xMid, topY));
        final pTopR = pt(Offset(xMid, topY + r));
        final pMidUp = pt(Offset(xMid, midY - r));
        final pMidC = pt(Offset(xMid, midY));
        final pTip = pt(Offset(xTip, midY));
        final pMidDn = pt(Offset(xMid, midY + r));
        final pBotR = pt(Offset(xMid, botY - r));
        final pMidBot = pt(Offset(xMid, botY));
        final pEnd = pt(Offset(x0, botY));
        p
          ..moveTo(p0.dx, p0.dy)
          ..quadTo(pMidTop.dx, pMidTop.dy, pTopR.dx, pTopR.dy)
          ..lineTo(pMidUp.dx, pMidUp.dy)
          ..quadTo(pMidC.dx, pMidC.dy, pTip.dx, pTip.dy)
          ..quadTo(pMidC.dx, pMidC.dy, pMidDn.dx, pMidDn.dy)
          ..lineTo(pBotR.dx, pBotR.dy)
          ..quadTo(pMidBot.dx, pMidBot.dy, pEnd.dx, pEnd.dy);
      });

      final title = s.summary.title.trim().isEmpty ? '概要' : s.summary.title;
      final cardW = math.max(64.0, title.length * 11.5 + 22.0);
      const cardH = 30.0;
      final cardWorld = Rect.fromLTWH(
        s.isLeftSide ? xTip - cardW - 6.0 : xTip + 6.0,
        midY - cardH * 0.5,
        cardW,
        cardH,
      );
      final cr = rect(cardWorld);
      page.setFillColor(
        options.darkMode ? const Color(0xFF1E293B) : const Color(0xFFFFFFFF),
      );
      page.setStrokeColor(s.color);
      page.setLineWidth(sw(1.5));
      page.drawRRect(cr, 8.0 * scale, fill: true, stroke: true);
      page.drawText(
        title,
        cr.center.dx,
        cr.top + cr.height * 0.65,
        fontSize: math.max(4.5, 12.5 * scale),
        color: options.darkMode
            ? const Color(0xFFF8FAFC)
            : const Color(0xFF1E293B),
        bold: true,
        align: 'middle',
      );
    }

    // 3. 结构连线（Edges）
    final defaultEdgeColor =
        options.darkMode ? const Color(0xFF64748B) : const Color(0xFF94A3B8);
    for (final edge in scene.layout.edges) {
      if (edge.style == EdgeStyle.none) continue;
      final color = edge.color ?? defaultEdgeColor;
      page.setStrokeColor(color, opacity: 0.82);
      page.setLineWidth(sw(edge.strokeWidth));
      if (edge.style == EdgeStyle.dashed) {
        page.setDash(<double>[6.0 * scale, 4.0 * scale]);
      } else {
        page.setDash(null);
      }

      _drawEdgePdf(page, edge, pt);
      page.setDash(null);

      if (edge.endpoint != BranchEndpointStyle.none) {
        final dir = edge.isVertical
            ? const Offset(0, 1)
            : (edge.isLeftward ? const Offset(-1, 0) : const Offset(1, 0));
        _drawEndpointPdf(
          page,
          edge.endpoint,
          pt(edge.end),
          dir,
          color,
          sw(edge.strokeWidth),
        );
      }
    }

    // 4. 括号图花括号（BraceGroups）
    for (final group in scene.layout.braceGroups) {
      final anchors = group.childAnchors;
      if (anchors.isEmpty) continue;
      page.setStrokeColor(group.color, opacity: 0.82);
      page.setLineWidth(sw(group.strokeWidth));

      final p = group.parentAnchor;
      final bx = group.bracketX;
      if (anchors.length == 1) {
        final a = anchors.first;
        page.drawCubicBezier(
          pt(p),
          pt(Offset(bx, p.dy)),
          pt(Offset(bx, a.dy)),
          pt(a),
        );
        continue;
      }

      final topY = anchors.first.dy;
      final botY = anchors.last.dy;
      final midY = (topY + botY) / 2;
      final r = math.min(12.0, (botY - topY) * 0.18);

      page.drawLine(pt(p), pt(Offset(bx - r * 0.7, midY)));
      page.drawPathSegments((b) {
        final s0 = pt(Offset(bx - r * 0.7, midY));
        final q1 = pt(Offset(bx, midY));
        final e1 = pt(Offset(bx, midY - r));
        final l1 = pt(Offset(bx, topY + r));
        final q2 = pt(Offset(bx, topY));
        final e2 = pt(Offset(bx + r, topY));
        final a0 = pt(Offset(anchors.first.dx, topY));
        b
          ..moveTo(s0.dx, s0.dy)
          ..quadTo(q1.dx, q1.dy, e1.dx, e1.dy)
          ..lineTo(l1.dx, l1.dy)
          ..quadTo(q2.dx, q2.dy, e2.dx, e2.dy)
          ..lineTo(a0.dx, a0.dy);
      });
      page.drawPathSegments((b) {
        final s0 = pt(Offset(bx - r * 0.7, midY));
        final q1 = pt(Offset(bx, midY));
        final e1 = pt(Offset(bx, midY + r));
        final l1 = pt(Offset(bx, botY - r));
        final q2 = pt(Offset(bx, botY));
        final e2 = pt(Offset(bx + r, botY));
        final aLast = pt(Offset(anchors.last.dx, botY));
        b
          ..moveTo(s0.dx, s0.dy)
          ..quadTo(q1.dx, q1.dy, e1.dx, e1.dy)
          ..lineTo(l1.dx, l1.dy)
          ..quadTo(q2.dx, q2.dy, e2.dx, e2.dy)
          ..lineTo(aLast.dx, aLast.dy);
      });
      for (var i = 1; i < anchors.length - 1; i++) {
        page.drawLine(pt(Offset(bx, anchors[i].dy)), pt(anchors[i]));
      }
    }

    // 5. 节点卡片（Nodes）
    for (final entry in scene.layout.nodeRects.entries) {
      final node = scene.sheet.nodes[entry.key];
      if (node == null) continue;
      final depth = scene.layout.depths[entry.key] ?? 1;
      _drawNodePdf(
        page,
        scene: scene,
        node: node,
        worldRect: entry.value,
        pageRect: rect(entry.value),
        depth: depth,
        scale: scale,
        options: options,
      );
    }

    // 6. 跨分支联系线（Relationships）
    for (final rel in scene.relationships) {
      page.setStrokeColor(rel.color, opacity: 0.88);
      page.setLineWidth(sw(1.85));
      if (rel.relationship.dashed) {
        page.setDash(<double>[6.5 * scale, 4.5 * scale]);
      } else {
        page.setDash(null);
      }
      page.drawCubicBezier(
        pt(rel.start),
        pt(rel.control1),
        pt(rel.control2),
        pt(rel.end),
      );
      page.setDash(null);

      page.setFillColor(rel.color);
      page.drawCircle(pt(rel.start), 3.4 * scale, fill: true);

      final t = rel.tangentAtEnd;
      final len = t.distance;
      if (len > 0.001) {
        final u = Offset(t.dx / len, t.dy / len);
        final perp = Offset(-u.dy, u.dx);
        final tip = rel.end;
        final p1 = tip - u * 9.0 + perp * 4.6;
        final p2 = tip - u * 9.0 - perp * 4.6;
        page.drawPolygon(<Offset>[pt(tip), pt(p1), pt(p2)], fill: true);
      }

      final label = rel.relationship.label.trim();
      if (label.isNotEmpty) {
        final lw = math.max(36.0, label.length * 10.5 + 16.0);
        const lh = 22.0;
        final lr = rect(
          Rect.fromCenter(center: rel.midpoint, width: lw, height: lh),
        );
        page.setFillColor(
          options.darkMode ? const Color(0xFF1E293B) : const Color(0xFFFFFFFF),
        );
        page.setStrokeColor(rel.color);
        page.setLineWidth(sw(1.2));
        page.drawRRect(lr, lr.height * 0.5, fill: true, stroke: true);
        page.drawText(
          label,
          lr.center.dx,
          lr.top + lr.height * 0.68,
          fontSize: math.max(4.5, 11.5 * scale),
          color: rel.color,
          bold: true,
          align: 'middle',
        );
      }
    }

    // 7. 手绘墨迹（Ink Strokes）
    for (final stroke in scene.sheet.inkStrokes) {
      if (stroke.tool == InkToolKind.eraser ||
          stroke.points.isEmpty ||
          stroke.scope == InkStrokeScope.pdfPage) {
        continue;
      }
      final anchorRect = stroke.scope == InkStrokeScope.node &&
              stroke.anchorNodeId != null
          ? scene.layout.nodeRects[stroke.anchorNodeId!]
          : null;
      if (stroke.scope == InkStrokeScope.node && anchorRect == null) continue;

      final pts = stroke.points.map((p) {
        final world = stroke.scope == InkStrokeScope.node
            ? Offset(
                anchorRect!.left + p.x * anchorRect.width,
                anchorRect.top + p.y * anchorRect.height,
              )
            : p.toOffset();
        return pt(world);
      }).toList();
      final color = NodePalette.parseHex(stroke.colorHex) ??
          const Color(0xFF1E293B);
      final opacity = stroke.tool == InkToolKind.highlighter
          ? stroke.opacity.clamp(0.25, 0.55)
          : stroke.opacity.clamp(0.05, 1.0);
      if (pts.length == 1) {
        page.setFillColor(color, opacity: opacity);
        page.drawCircle(pts.first, math.max(0.6, stroke.strokeWidth * 0.5 * scale), fill: true);
      } else {
        page.setStrokeColor(color, opacity: opacity);
        page.setLineWidth(sw(stroke.strokeWidth));
        page.drawPolyline(pts);
      }
    }
  }

  static void _drawEdgePdf(
    PdfPageCanvas page,
    LayoutEdge edge,
    Offset Function(Offset) pt,
  ) {
    final s = edge.start;
    final e = edge.end;
    if (edge.isVertical) {
      final midY = (s.dy + e.dy) / 2;
      final dyHalf = (e.dy - s.dy).abs() / 2;
      final dx = e.dx - s.dx;
      if (edge.style == EdgeStyle.bezier) {
        final handle = math.max(24.0, dyHalf * 0.9);
        final dirY = e.dy >= s.dy ? 1.0 : -1.0;
        page.drawCubicBezier(
          pt(s),
          pt(Offset(s.dx, s.dy + handle * dirY)),
          pt(Offset(e.dx, e.dy - handle * dirY)),
          pt(e),
        );
        return;
      }
      final r = math.min(10.0, math.min(dyHalf, dx.abs() / 2));
      if (r < 1.0) {
        page.drawPolyline(<Offset>[
          pt(s),
          pt(Offset(s.dx, midY)),
          pt(Offset(e.dx, midY)),
          pt(e),
        ]);
        return;
      }
      final dirY = e.dy >= s.dy ? 1.0 : -1.0;
      final dirX = dx >= 0 ? 1.0 : -1.0;
      page.drawPathSegments((b) {
        final p0 = pt(s);
        final p1 = pt(Offset(s.dx, midY - r * dirY));
        final q1 = pt(Offset(s.dx, midY));
        final p2 = pt(Offset(s.dx + r * dirX, midY));
        final p3 = pt(Offset(e.dx - r * dirX, midY));
        final q2 = pt(Offset(e.dx, midY));
        final p4 = pt(Offset(e.dx, midY + r * dirY));
        final p5 = pt(e);
        b
          ..moveTo(p0.dx, p0.dy)
          ..lineTo(p1.dx, p1.dy)
          ..quadTo(q1.dx, q1.dy, p2.dx, p2.dy)
          ..lineTo(p3.dx, p3.dy)
          ..quadTo(q2.dx, q2.dy, p4.dx, p4.dy)
          ..lineTo(p5.dx, p5.dy);
      });
      return;
    }

    if (edge.style == EdgeStyle.orthogonal) {
      final midX = (s.dx + e.dx) / 2;
      final dxHalf = (e.dx - s.dx).abs() / 2;
      final dy = e.dy - s.dy;
      final r = math.min(10.0, math.min(dxHalf, dy.abs() / 2));
      if (r < 1.0) {
        page.drawPolyline(<Offset>[
          pt(s),
          pt(Offset(midX, s.dy)),
          pt(Offset(midX, e.dy)),
          pt(e),
        ]);
        return;
      }
      final dirX = e.dx >= s.dx ? 1.0 : -1.0;
      final dirY = dy >= 0 ? 1.0 : -1.0;
      page.drawPathSegments((b) {
        final p0 = pt(s);
        final p1 = pt(Offset(midX - r * dirX, s.dy));
        final q1 = pt(Offset(midX, s.dy));
        final p2 = pt(Offset(midX, s.dy + r * dirY));
        final p3 = pt(Offset(midX, e.dy - r * dirY));
        final q2 = pt(Offset(midX, e.dy));
        final p4 = pt(Offset(midX + r * dirX, e.dy));
        final p5 = pt(e);
        b
          ..moveTo(p0.dx, p0.dy)
          ..lineTo(p1.dx, p1.dy)
          ..quadTo(q1.dx, q1.dy, p2.dx, p2.dy)
          ..lineTo(p3.dx, p3.dy)
          ..quadTo(q2.dx, q2.dy, p4.dx, p4.dy)
          ..lineTo(p5.dx, p5.dy);
      });
      return;
    }

    final dx = (e.dx - s.dx).abs();
    final handle = math.max(32.0, dx * 0.48);
    final dir = edge.isLeftward ? -1.0 : 1.0;
    page.drawCubicBezier(
      pt(s),
      pt(Offset(s.dx + handle * dir, s.dy)),
      pt(Offset(e.dx - handle * dir, e.dy)),
      pt(e),
    );
  }

  static void _drawEndpointPdf(
    PdfPageCanvas page,
    BranchEndpointStyle style,
    Offset tip,
    Offset dir,
    Color color,
    double strokeWidth,
  ) {
    final len = math.max(3.5, strokeWidth * 3.4);
    final perp = Offset(-dir.dy, dir.dx);
    page.setFillColor(color);
    page.setStrokeColor(color);
    switch (style) {
      case BranchEndpointStyle.none:
        return;
      case BranchEndpointStyle.dot:
        page.drawCircle(tip - dir * (len * 0.35), len * 0.42, fill: true);
      case BranchEndpointStyle.arrow:
        final back = tip - dir * len;
        page.setLineWidth(math.max(0.8, strokeWidth));
        page.drawPolyline(<Offset>[
          back + perp * (len * 0.55),
          tip,
          back - perp * (len * 0.55),
        ]);
      case BranchEndpointStyle.triangle:
        final back = tip - dir * len;
        page.drawPolygon(
          <Offset>[
            tip,
            back + perp * (len * 0.52),
            back - perp * (len * 0.52),
          ],
          fill: true,
        );
      case BranchEndpointStyle.square:
        final center = tip - dir * (len * 0.45);
        final half = len * 0.38;
        page.drawRect(
          Rect.fromCenter(center: center, width: half * 2, height: half * 2),
          fill: true,
        );
      case BranchEndpointStyle.diamond:
        final half = len * 0.52;
        final mid = tip - dir * half;
        page.drawPolygon(
          <Offset>[
            tip,
            mid + perp * half,
            tip - dir * (half * 2),
            mid - perp * half,
          ],
          fill: true,
        );
    }
  }

  static void _drawNodePdf(
    PdfPageCanvas page, {
    required VectorSheetScene scene,
    required MindNode node,
    required Rect worldRect,
    required Rect pageRect,
    required int depth,
    required double scale,
    required PdfExportOptions options,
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
    final strokeW =
        math.max(0.35, (node.style.borderWidth ?? NodeLineWeight.thin).strokeWidth * scale);
    final radius = (node.style.borderRadius ??
            (shape == NodeShape.rect
                ? 2.0
                : (shape == NodeShape.capsule ? worldRect.height * 0.5 : 10.0))) *
        scale;

    final bool hasFill = shape != NodeShape.underline &&
        shape != NodeShape.doubleUnderline;
    final bool hasStroke = borderStyle != NodeBorderStyle.none;

    if (hasFill) {
      if (fillMode == NodeFillMode.solid) {
        page.setFillColor(explicitFill ?? branchColor);
      } else if (fillMode == NodeFillMode.soft) {
        page.setFillColor(
          explicitFill ?? branchColor,
          opacity: options.darkMode ? 0.22 : 0.12,
        );
      } else {
        page.setFillColor(
          options.darkMode ? const Color(0xFF1E293B) : const Color(0xFFFFFFFF),
        );
      }
    }

    if (hasStroke) {
      final borderColor = explicitBorder ??
          (fillMode == NodeFillMode.solid
              ? branchColor
              : (options.darkMode
                  ? const Color(0xFF334155)
                  : const Color(0xFFD1D5DB)));
      page.setStrokeColor(borderColor);
      page.setLineWidth(strokeW);
      if (borderStyle == NodeBorderStyle.dashed) {
        page.setDash(<double>[5.0 * scale, 3.0 * scale]);
      } else {
        page.setDash(null);
      }
    }

    switch (shape) {
      case NodeShape.roundedRect:
      case NodeShape.rect:
      case NodeShape.capsule:
        page.drawRRect(pageRect, radius, fill: hasFill, stroke: hasStroke);
      case NodeShape.ellipse:
        page.drawEllipse(pageRect, fill: hasFill, stroke: hasStroke);
      case NodeShape.diamond:
        page.drawPolygon(
          <Offset>[
            Offset(pageRect.center.dx, pageRect.top),
            Offset(pageRect.right, pageRect.center.dy),
            Offset(pageRect.center.dx, pageRect.bottom),
            Offset(pageRect.left, pageRect.center.dy),
          ],
          fill: hasFill,
          stroke: hasStroke,
        );
      case NodeShape.parallelogram:
        final skew = math.min(14.0 * scale, pageRect.width * 0.14);
        page.drawPolygon(
          <Offset>[
            Offset(pageRect.left + skew, pageRect.top),
            Offset(pageRect.right, pageRect.top),
            Offset(pageRect.right - skew, pageRect.bottom),
            Offset(pageRect.left, pageRect.bottom),
          ],
          fill: hasFill,
          stroke: hasStroke,
        );
      case NodeShape.hexagon:
        final cut = math.min(14.0 * scale, pageRect.width * 0.14);
        page.drawPolygon(
          <Offset>[
            Offset(pageRect.left + cut, pageRect.top),
            Offset(pageRect.right - cut, pageRect.top),
            Offset(pageRect.right, pageRect.center.dy),
            Offset(pageRect.right - cut, pageRect.bottom),
            Offset(pageRect.left + cut, pageRect.bottom),
            Offset(pageRect.left, pageRect.center.dy),
          ],
          fill: hasFill,
          stroke: hasStroke,
        );
      case NodeShape.underline:
        page.setStrokeColor(explicitBorder ?? branchColor);
        page.setLineWidth(math.max(0.6, math.max(1.8, strokeW)));
        page.drawLine(
          Offset(pageRect.left, pageRect.bottom - scale),
          Offset(pageRect.right, pageRect.bottom - scale),
        );
      case NodeShape.doubleUnderline:
        page.setStrokeColor(explicitBorder ?? branchColor);
        page.setLineWidth(math.max(0.5, 1.4 * scale));
        page.drawLine(
          Offset(pageRect.left, pageRect.bottom - 4.0 * scale),
          Offset(pageRect.right, pageRect.bottom - 4.0 * scale),
        );
        page.drawLine(
          Offset(pageRect.left, pageRect.bottom - scale),
          Offset(pageRect.right, pageRect.bottom - scale),
        );
    }
    page.setDash(null);

    if (node.style.variant == NodeCardVariant.accentBar &&
        shape == NodeShape.roundedRect) {
      page.setFillColor(branchColor);
      page.drawRRect(
        Rect.fromLTWH(
          pageRect.left + 2.0 * scale,
          pageRect.top + 5.0 * scale,
          3.5 * scale,
          math.max(4.0 * scale, pageRect.height - 10.0 * scale),
        ),
        1.75 * scale,
        fill: true,
      );
    }

    // 文本绘制
    final textColor = explicitText ??
        (fillMode == NodeFillMode.solid
            ? const Color(0xFFFFFFFF)
            : (options.darkMode
                ? const Color(0xFFF1F5F9)
                : const Color(0xFF0F172A)));
    final secondaryColor = fillMode == NodeFillMode.solid
        ? const Color(0xFFE2E8F0)
        : (options.darkMode
            ? const Color(0xFF94A3B8)
            : const Color(0xFF475569));
    final worldFontSize = node.style.fontSize ??
        (depth == 0 ? 16.0 : (depth == 1 ? 14.0 : 13.0));
    final fontSize = worldFontSize * scale;
    final isBold = depth == 0 || node.style.fontWeightName == 'bold';

    final prefixParts = <String>[];
    final numLabel = scene.layout.numberLabels[node.id];
    if (numLabel != null && numLabel.isNotEmpty) prefixParts.add(numLabel);
    if (node.isTask) prefixParts.add(node.isDone ? '[x]' : '[ ]');
    if (node.isDeliverable) prefixParts.add('*');
    final displayTitle = prefixParts.isEmpty
        ? node.title
        : '${prefixParts.join(' ')} ${node.title}';

    final detailLines = MindMapSvgExporter.buildRichDetailLines(
      node,
      taskProgress: scene.layout.taskProgressMap[node.id],
      showNotes: node.isNoteExpanded || scene.sheet.canvasStyle.showAllNotes,
    );

    final innerPadWorld = depth == 0 ? 16.0 : 12.0;
    final maxTextWorld = math.max(40.0, worldRect.width - innerPadWorld * 2);
    final titleLines = MindMapSvgExporter.wrapTextLines(
      displayTitle,
      maxTextWorld,
      worldFontSize,
    );

    final align = node.style.textAlign ??
        (depth == 0 ? NodeTextAlign.center : NodeTextAlign.left);
    final alignStr = switch (align) {
      NodeTextAlign.center => 'middle',
      NodeTextAlign.right => 'end',
      NodeTextAlign.left => 'start',
    };
    final textX = switch (align) {
      NodeTextAlign.center => pageRect.center.dx,
      NodeTextAlign.right => pageRect.right - innerPadWorld * scale,
      NodeTextAlign.left => pageRect.left + innerPadWorld * scale,
    };

    final lineH = fontSize * 1.32;
    final detailFs = 11.0 * scale;
    final detailLineH = 15.0 * scale;
    final totalBlockH = titleLines.length * lineH +
        (detailLines.isEmpty ? 0.0 : 4.0 * scale + detailLines.length * detailLineH);
    var curY = pageRect.top +
        math.max(6.0 * scale, (pageRect.height - totalBlockH) * 0.5) +
        fontSize * 0.88;

    for (final line in titleLines) {
      if (curY > pageRect.bottom - 1.5 * scale) break;
      page.drawText(
        line,
        textX,
        curY,
        fontSize: fontSize,
        color: textColor,
        bold: isBold,
        align: alignStr,
      );
      curY += lineH;
    }

    if (detailLines.isNotEmpty) {
      curY += 2.0 * scale;
      for (final dLine in detailLines) {
        if (curY > pageRect.bottom - 2.0 * scale) break;
        final clipped =
            MindMapSvgExporter.clipTextToWidth(dLine, maxTextWorld, 11.0);
        page.drawText(
          clipped,
          pageRect.left + innerPadWorld * scale,
          curY,
          fontSize: detailFs,
          color: secondaryColor,
        );
        curY += detailLineH;
      }
    }
  }
}
