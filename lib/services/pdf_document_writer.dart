import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:archive/archive.dart';

/// 解析 TrueType (.ttf) 字体表，用于 PDF Type0 / CIDFontType2 内嵌与精确字宽测量（支持 CJK）。
class PdfTrueTypeFont {
  PdfTrueTypeFont._({
    required this.rawBytes,
    required this.postScriptName,
    required this.unitsPerEm,
    required this.ascent,
    required this.descent,
    required this.xMin,
    required this.yMin,
    required this.xMax,
    required this.yMax,
    required this.numGlyphs,
    required this.advanceWidths,
    required this.cmap,
  });

  final Uint8List rawBytes;
  final String postScriptName;
  final int unitsPerEm;
  final int ascent;
  final int descent;
  final int xMin;
  final int yMin;
  final int xMax;
  final int yMax;
  final int numGlyphs;
  final List<int> advanceWidths;
  final Map<int, int> cmap;

  /// 本次 PDF 文档中实际使用到的 `gid -> unicodeRune` 映射，用于生成紧凑 `/W` 与 `/ToUnicode`。
  final Map<int, int> usedGlyphs = <int, int>{};

  static PdfTrueTypeFont? tryParse(
    Uint8List bytes, {
    String fallbackName = 'ExMindFont',
  }) {
    try {
      if (bytes.length < 12) return null;
      final bd = ByteData.sublistView(bytes);
      final numTables = bd.getUint16(4, Endian.big);
      if (bytes.length < 12 + numTables * 16) return null;

      final tables = <String, ({int offset, int length})>{};
      for (var i = 0; i < numTables; i++) {
        final base = 12 + i * 16;
        final tag = String.fromCharCodes(bytes.sublist(base, base + 4));
        final offset = bd.getUint32(base + 8, Endian.big);
        final length = bd.getUint32(base + 12, Endian.big);
        if (offset + length <= bytes.length) {
          tables[tag] = (offset: offset, length: length);
        }
      }

      final head = tables['head'];
      final hhea = tables['hhea'];
      final maxp = tables['maxp'];
      final hmtx = tables['hmtx'];
      final cmapTable = tables['cmap'];
      if (head == null ||
          hhea == null ||
          maxp == null ||
          hmtx == null ||
          cmapTable == null) {
        return null;
      }

      final unitsPerEm = bd.getUint16(head.offset + 18, Endian.big);
      if (unitsPerEm <= 0) return null;
      final xMin = bd.getInt16(head.offset + 36, Endian.big);
      final yMin = bd.getInt16(head.offset + 38, Endian.big);
      final xMax = bd.getInt16(head.offset + 40, Endian.big);
      final yMax = bd.getInt16(head.offset + 42, Endian.big);

      final ascent = bd.getInt16(hhea.offset + 4, Endian.big);
      final descent = bd.getInt16(hhea.offset + 6, Endian.big);
      final numberOfHMetrics = bd.getUint16(hhea.offset + 34, Endian.big);
      final numGlyphs = bd.getUint16(maxp.offset + 4, Endian.big);
      if (numGlyphs <= 0 || numberOfHMetrics <= 0) return null;

      final advanceWidths = List<int>.filled(numGlyphs, unitsPerEm ~/ 2);
      var lastAdvance = unitsPerEm ~/ 2;
      for (var i = 0; i < numGlyphs; i++) {
        if (i < numberOfHMetrics &&
            hmtx.offset + i * 4 + 2 <= bytes.length) {
          lastAdvance = bd.getUint16(hmtx.offset + i * 4, Endian.big);
        }
        advanceWidths[i] = lastAdvance;
      }

      final cmap = _parseCmap(bd, cmapTable.offset, bytes.length);
      final psName = _parsePostScriptName(bd, bytes, tables['name']) ??
          fallbackName;

      return PdfTrueTypeFont._(
        rawBytes: bytes,
        postScriptName: psName,
        unitsPerEm: unitsPerEm,
        ascent: ascent,
        descent: descent,
        xMin: xMin,
        yMin: yMin,
        xMax: xMax,
        yMax: yMax,
        numGlyphs: numGlyphs,
        advanceWidths: advanceWidths,
        cmap: cmap,
      );
    } catch (_) {
      return null;
    }
  }

  static Map<int, int> _parseCmap(ByteData bd, int tableOffset, int totalLen) {
    final result = <int, int>{};
    if (tableOffset + 4 > totalLen) return result;
    final numSubtables = bd.getUint16(tableOffset + 2, Endian.big);

    int? format12Offset;
    int? format4Offset;

    for (var i = 0; i < numSubtables; i++) {
      final rec = tableOffset + 4 + i * 8;
      if (rec + 8 > totalLen) break;
      final platformId = bd.getUint16(rec, Endian.big);
      final encodingId = bd.getUint16(rec + 2, Endian.big);
      final subOffset = tableOffset + bd.getUint32(rec + 4, Endian.big);
      if (subOffset + 2 > totalLen) continue;
      final format = bd.getUint16(subOffset, Endian.big);
      if (format == 12 &&
          ((platformId == 3 && encodingId == 10) ||
              (platformId == 0 && encodingId >= 4))) {
        format12Offset ??= subOffset;
      } else if (format == 4 &&
          ((platformId == 3 && encodingId == 1) || platformId == 0)) {
        format4Offset ??= subOffset;
      }
    }

    if (format12Offset != null && format12Offset + 16 <= totalLen) {
      final nGroups = bd.getUint32(format12Offset + 12, Endian.big);
      for (var i = 0; i < nGroups; i++) {
        final base = format12Offset + 16 + i * 12;
        if (base + 12 > totalLen) break;
        final startChar = bd.getUint32(base, Endian.big);
        final endChar = bd.getUint32(base + 4, Endian.big);
        final startGid = bd.getUint32(base + 8, Endian.big);
        final count = endChar - startChar + 1;
        if (count <= 0 || count > 65536) continue;
        for (var c = 0; c < count; c++) {
          result[startChar + c] = startGid + c;
        }
      }
      if (result.isNotEmpty) return result;
    }

    if (format4Offset != null && format4Offset + 14 <= totalLen) {
      final segCountX2 = bd.getUint16(format4Offset + 6, Endian.big);
      final segCount = segCountX2 ~/ 2;
      final endCodesOff = format4Offset + 14;
      final startCodesOff = endCodesOff + segCountX2 + 2;
      final idDeltaOff = startCodesOff + segCountX2;
      final idRangeOff = idDeltaOff + segCountX2;

      for (var i = 0; i < segCount; i++) {
        final idxOff = i * 2;
        if (idRangeOff + idxOff + 2 > totalLen) break;
        final endCode = bd.getUint16(endCodesOff + idxOff, Endian.big);
        final startCode = bd.getUint16(startCodesOff + idxOff, Endian.big);
        if (startCode == 0xFFFF && endCode == 0xFFFF) break;
        final idDelta = bd.getInt16(idDeltaOff + idxOff, Endian.big);
        final rangeOffset = bd.getUint16(idRangeOff + idxOff, Endian.big);

        for (var code = startCode; code <= endCode; code++) {
          int gid;
          if (rangeOffset == 0) {
            gid = (code + idDelta) & 0xFFFF;
          } else {
            final glyphAddr =
                idRangeOff + idxOff + rangeOffset + (code - startCode) * 2;
            if (glyphAddr + 2 > totalLen) continue;
            final rawGid = bd.getUint16(glyphAddr, Endian.big);
            gid = rawGid == 0 ? 0 : (rawGid + idDelta) & 0xFFFF;
          }
          if (gid != 0) result[code] = gid;
        }
      }
    }

    return result;
  }

  static String? _parsePostScriptName(
    ByteData bd,
    Uint8List bytes,
    ({int offset, int length})? nameTable,
  ) {
    if (nameTable == null || nameTable.offset + 6 > bytes.length) return null;
    final count = bd.getUint16(nameTable.offset + 2, Endian.big);
    final strStorage =
        nameTable.offset + bd.getUint16(nameTable.offset + 4, Endian.big);
    for (var i = 0; i < count; i++) {
      final rec = nameTable.offset + 6 + i * 12;
      if (rec + 12 > bytes.length) break;
      final platformId = bd.getUint16(rec, Endian.big);
      final nameId = bd.getUint16(rec + 6, Endian.big);
      if (nameId != 6) continue;
      final len = bd.getUint16(rec + 8, Endian.big);
      final off = strStorage + bd.getUint16(rec + 10, Endian.big);
      if (off + len > bytes.length || len <= 0) continue;
      String raw;
      if (platformId == 3 || platformId == 0) {
        final codes = <int>[];
        for (var j = 0; j + 1 < len; j += 2) {
          codes.add(bd.getUint16(off + j, Endian.big));
        }
        raw = String.fromCharCodes(codes);
      } else {
        raw = latin1.decode(bytes.sublist(off, off + len), allowInvalid: true);
      }
      final sanitized = raw.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
      if (sanitized.isNotEmpty) return sanitized;
    }
    return null;
  }

  int glyphIdForRune(int rune) => cmap[rune] ?? 0;

  int scaledWidth1000(int gid) {
    final raw = (gid >= 0 && gid < advanceWidths.length)
        ? advanceWidths[gid]
        : unitsPerEm ~/ 2;
    return (raw * 1000.0 / unitsPerEm).round();
  }

  double measureTextWidth(String text, double fontSize) {
    var totalUnits = 0;
    for (final rune in text.runes) {
      final gid = glyphIdForRune(rune);
      final raw = (gid >= 0 && gid < advanceWidths.length)
          ? advanceWidths[gid]
          : unitsPerEm ~/ 2;
      totalUnits += raw;
    }
    return totalUnits * fontSize / unitsPerEm;
  }

  String encodeTextHex(String text) {
    final buf = StringBuffer('<');
    for (final rune in text.runes) {
      final gid = glyphIdForRune(rune);
      if (gid > 0) {
        usedGlyphs.putIfAbsent(gid, () => rune);
      }
      buf.write(gid.toRadixString(16).padLeft(4, '0').toUpperCase());
    }
    buf.write('>');
    return buf.toString();
  }

  String buildToUnicodeCMap() {
    final entries = usedGlyphs.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final buf = StringBuffer()
      ..writeln('/CIDInit /ProcSet findresource begin')
      ..writeln('12 dict begin')
      ..writeln('begincmap')
      ..writeln('/CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def')
      ..writeln('/CMapName /Adobe-Identity-UCS def')
      ..writeln('/CMapType 2 def')
      ..writeln('1 begincodespacerange')
      ..writeln('<0000> <FFFF>')
      ..writeln('endcodespacerange');

    for (var i = 0; i < entries.length; i += 100) {
      final chunk = entries.sublist(i, math.min(i + 100, entries.length));
      buf.writeln('${chunk.length} beginbfchar');
      for (final e in chunk) {
        final gidHex = e.key.toRadixString(16).padLeft(4, '0').toUpperCase();
        final rune = e.value;
        final uniHex = rune <= 0xFFFF
            ? rune.toRadixString(16).padLeft(4, '0').toUpperCase()
            : _surrogatePairHex(rune);
        buf.writeln('<$gidHex> <$uniHex>');
      }
      buf.writeln('endbfchar');
    }

    buf
      ..writeln('endcmap')
      ..writeln('CMapName currentdict /CMap defineresource pop')
      ..writeln('end')
      ..writeln('end');
    return buf.toString();
  }

  static String _surrogatePairHex(int rune) {
    final v = rune - 0x10000;
    final hi = 0xD800 + ((v >> 10) & 0x3FF);
    final lo = 0xDC00 + (v & 0x3FF);
    return '${hi.toRadixString(16).padLeft(4, '0').toUpperCase()}'
        '${lo.toRadixString(16).padLeft(4, '0').toUpperCase()}';
  }
}

/// 单页 PDF 矢量画布（内部自动处理顶部原点到 PDF 底部原点的 Y 轴翻转与透明度 ExtGState）。
class PdfPageCanvas {
  PdfPageCanvas._(
    this._doc, {
    required this.width,
    required this.height,
  });

  final double width;
  final double height;
  final PdfDocumentWriter _doc;
  final StringBuffer _ops = StringBuffer();

  double _fy(double y) => height - y;

  static String _n(double v) {
    if (!v.isFinite) return '0';
    final rounded = (v * 1000).roundToDouble() / 1000;
    if (rounded == rounded.roundToDouble()) return rounded.toInt().toString();
    return rounded
        .toStringAsFixed(3)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  String _rgb(Color c) {
    final r = ((c.toARGB32() >> 16) & 0xFF) / 255.0;
    final g = ((c.toARGB32() >> 8) & 0xFF) / 255.0;
    final b = (c.toARGB32() & 0xFF) / 255.0;
    return '${_n(r)} ${_n(g)} ${_n(b)}';
  }

  void save() => _ops.writeln('q');
  void restore() => _ops.writeln('Q');

  void clipRect(Rect rect) {
    _ops.writeln(
      '${_n(rect.left)} ${_n(_fy(rect.bottom))} '
      '${_n(rect.width)} ${_n(rect.height)} re W n',
    );
  }

  void setFillColor(Color color, {double? opacity}) {
    final alpha = (opacity ?? color.a).clamp(0.0, 1.0);
    final gs = _doc.registerAlphaState(fillAlpha: alpha);
    _ops.writeln('/$gs gs');
    _ops.writeln('${_rgb(color)} rg');
  }

  void setStrokeColor(Color color, {double? opacity}) {
    final alpha = (opacity ?? color.a).clamp(0.0, 1.0);
    final gs = _doc.registerAlphaState(strokeAlpha: alpha);
    _ops.writeln('/$gs gs');
    _ops.writeln('${_rgb(color)} RG');
  }

  void setLineWidth(double w) {
    _ops.writeln('${_n(math.max(0.1, w))} w');
  }

  void setRoundCapJoin() {
    _ops.writeln('1 J 1 j');
  }

  void setDash(List<double>? dash) {
    if (dash == null || dash.isEmpty) {
      _ops.writeln('[] 0 d');
    } else {
      _ops.writeln('[${dash.map(_n).join(' ')}] 0 d');
    }
  }

  void drawRect(Rect rect, {bool fill = false, bool stroke = false}) {
    if (!fill && !stroke) return;
    _ops.writeln(
      '${_n(rect.left)} ${_n(_fy(rect.bottom))} '
      '${_n(rect.width)} ${_n(rect.height)} re ${_paintOp(fill, stroke)}',
    );
  }

  void drawRRect(
    Rect rect,
    double radius, {
    bool fill = false,
    bool stroke = false,
  }) {
    if (!fill && !stroke) return;
    final r = math.min(radius, math.min(rect.width, rect.height) * 0.5);
    if (r <= 0.1) {
      drawRect(rect, fill: fill, stroke: stroke);
      return;
    }
    const k = 0.55228475;
    final kr = r * k;
    final l = rect.left;
    final t = rect.top;
    final ri = rect.right;
    final b = rect.bottom;

    _moveTo(l + r, t);
    _lineTo(ri - r, t);
    _cubicTo(ri - r + kr, t, ri, t + r - kr, ri, t + r);
    _lineTo(ri, b - r);
    _cubicTo(ri, b - r + kr, ri - r + kr, b, ri - r, b);
    _lineTo(l + r, b);
    _cubicTo(l + r - kr, b, l, b - r + kr, l, b - r);
    _lineTo(l, t + r);
    _cubicTo(l, t + r - kr, l + r - kr, t, l + r, t);
    _ops.writeln('h ${_paintOp(fill, stroke)}');
  }

  void drawEllipse(Rect rect, {bool fill = false, bool stroke = false}) {
    if (!fill && !stroke) return;
    const k = 0.55228475;
    final cx = rect.center.dx;
    final cy = rect.center.dy;
    final rx = rect.width * 0.5;
    final ry = rect.height * 0.5;
    final kx = rx * k;
    final ky = ry * k;

    _moveTo(cx, cy - ry);
    _cubicTo(cx + kx, cy - ry, cx + rx, cy - ky, cx + rx, cy);
    _cubicTo(cx + rx, cy + ky, cx + kx, cy + ry, cx, cy + ry);
    _cubicTo(cx - kx, cy + ry, cx - rx, cy + ky, cx - rx, cy);
    _cubicTo(cx - rx, cy - ky, cx - kx, cy - ry, cx, cy - ry);
    _ops.writeln('h ${_paintOp(fill, stroke)}');
  }

  void drawCircle(
    Offset center,
    double radius, {
    bool fill = false,
    bool stroke = false,
  }) {
    drawEllipse(
      Rect.fromCircle(center: center, radius: radius),
      fill: fill,
      stroke: stroke,
    );
  }

  void drawPolygon(
    List<Offset> pts, {
    bool fill = false,
    bool stroke = false,
  }) {
    if (pts.length < 3 || (!fill && !stroke)) return;
    _moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      _lineTo(pts[i].dx, pts[i].dy);
    }
    _ops.writeln('h ${_paintOp(fill, stroke)}');
  }

  void drawLine(Offset a, Offset b) {
    _moveTo(a.dx, a.dy);
    _lineTo(b.dx, b.dy);
    _ops.writeln('S');
  }

  void drawPolyline(List<Offset> pts) {
    if (pts.length < 2) return;
    _moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      _lineTo(pts[i].dx, pts[i].dy);
    }
    _ops.writeln('S');
  }

  void drawCubicBezier(Offset p0, Offset c1, Offset c2, Offset p3) {
    _moveTo(p0.dx, p0.dy);
    _cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p3.dx, p3.dy);
    _ops.writeln('S');
  }

  void drawPathSegments(void Function(PdfPathBuilder b) build) {
    final builder = PdfPathBuilder._(this);
    build(builder);
    _ops.writeln('S');
  }

  void drawText(
    String text,
    double x,
    double baselineY, {
    required double fontSize,
    required Color color,
    bool bold = false,
    String align = 'start',
  }) {
    if (text.isEmpty || fontSize <= 0.1) return;
    final ttf = bold
        ? (_doc.semiboldFont ?? _doc.regularFont)
        : _doc.regularFont;
    final fontKey = ttf == null
        ? (bold ? 'F2' : 'F1')
        : (identical(ttf, _doc.semiboldFont) ? 'F4' : 'F3');

    var drawX = x;
    if (align == 'middle' || align == 'end') {
      final w = ttf != null
          ? ttf.measureTextWidth(text, fontSize)
          : _estimateLatinWidth(text, fontSize);
      if (align == 'middle') {
        drawX -= w * 0.5;
      } else {
        drawX -= w;
      }
    }

    setFillColor(color);
    _ops.writeln('BT');
    _ops.writeln('/$fontKey ${_n(fontSize)} Tf');
    _ops.writeln('${_n(drawX)} ${_n(_fy(baselineY))} Td');
    if (ttf != null) {
      _ops.writeln('${ttf.encodeTextHex(text)} Tj');
    } else {
      _ops.writeln('(${_escapePdfString(text)}) Tj');
    }
    _ops.writeln('ET');
  }

  static double _estimateLatinWidth(String text, double fontSize) {
    var w = 0.0;
    for (final rune in text.runes) {
      w += rune > 0x2E80 ? fontSize * 1.0 : fontSize * 0.55;
    }
    return w;
  }

  static String _escapePdfString(String text) {
    final buf = StringBuffer();
    for (final rune in text.runes) {
      if (rune == 0x28 || rune == 0x29 || rune == 0x5C) {
        buf.write('\\');
        buf.writeCharCode(rune);
      } else if (rune >= 0x20 && rune <= 0x7E) {
        buf.writeCharCode(rune);
      } else {
        buf.write('?');
      }
    }
    return buf.toString();
  }

  void _moveTo(double x, double y) => _ops.writeln('${_n(x)} ${_n(_fy(y))} m');
  void _lineTo(double x, double y) => _ops.writeln('${_n(x)} ${_n(_fy(y))} l');
  void _cubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) {
    _ops.writeln(
      '${_n(x1)} ${_n(_fy(y1))} ${_n(x2)} ${_n(_fy(y2))} '
      '${_n(x3)} ${_n(_fy(y3))} c',
    );
  }

  void _quadTo(double prevX, double prevY, double cx, double cy, double x, double y) {
    final c1x = prevX + (cx - prevX) * (2.0 / 3.0);
    final c1y = prevY + (cy - prevY) * (2.0 / 3.0);
    final c2x = x + (cx - x) * (2.0 / 3.0);
    final c2y = y + (cy - y) * (2.0 / 3.0);
    _cubicTo(c1x, c1y, c2x, c2y, x, y);
  }

  static String _paintOp(bool fill, bool stroke) {
    if (fill && stroke) return 'B';
    if (fill) return 'f';
    return 'S';
  }

  String buildContentString() => _ops.toString();
}

/// 辅助构建复合矢量路径（支持直线、二次/三次贝塞尔曲线）。
class PdfPathBuilder {
  PdfPathBuilder._(this._canvas);

  final PdfPageCanvas _canvas;
  double _curX = 0;
  double _curY = 0;

  void moveTo(double x, double y) {
    _canvas._moveTo(x, y);
    _curX = x;
    _curY = y;
  }

  void lineTo(double x, double y) {
    _canvas._lineTo(x, y);
    _curX = x;
    _curY = y;
  }

  void quadTo(double cx, double cy, double x, double y) {
    _canvas._quadTo(_curX, _curY, cx, cy, x, y);
    _curX = x;
    _curY = y;
  }

  void cubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) {
    _canvas._cubicTo(x1, y1, x2, y2, x3, y3);
    _curX = x3;
    _curY = y3;
  }
}

/// 纯 Dart PDF 1.4 文档生成器（使用 `archive` ZLib 压缩流，支持桌面/移动/Web 全端）。
class PdfDocumentWriter {
  PdfDocumentWriter({
    this.title = 'ExMind',
    this.regularFont,
    this.semiboldFont,
  });

  final String title;
  final PdfTrueTypeFont? regularFont;
  final PdfTrueTypeFont? semiboldFont;

  final List<PdfPageCanvas> _pages = <PdfPageCanvas>[];
  final Map<String, ({double? fillAlpha, double? strokeAlpha})> _alphaStates =
      <String, ({double? fillAlpha, double? strokeAlpha})>{};

  int get pageCount => _pages.length;

  PdfPageCanvas addPage({required double width, required double height}) {
    final page = PdfPageCanvas._(this, width: width, height: height);
    _pages.add(page);
    return page;
  }

  String registerAlphaState({double? fillAlpha, double? strokeAlpha}) {
    final fa = fillAlpha == null ? null : (fillAlpha * 1000).round() / 1000.0;
    final sa =
        strokeAlpha == null ? null : (strokeAlpha * 1000).round() / 1000.0;
    final key =
        'GS_${fa == null ? 'x' : (fa * 1000).round()}_${sa == null ? 'x' : (sa * 1000).round()}';
    _alphaStates.putIfAbsent(key, () => (fillAlpha: fa, strokeAlpha: sa));
    return key;
  }

  /// 输出完整的二进制 PDF 1.4 文件字节。
  Uint8List save() {
    final objects = <int, Uint8List>{};
    var nextId = 1;
    int alloc() => nextId++;

    final catalogId = alloc();
    final pagesId = alloc();
    final infoId = alloc();

    // 标准 Type1 回退字体
    final f1Id = alloc();
    final f2Id = alloc();
    objects[f1Id] = _asciiBytes(
      '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>',
    );
    objects[f2Id] = _asciiBytes(
      '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>',
    );

    // 内嵌 TrueType CJK 字体（Type0 + CIDFontType2 + ToUnicode）
    final f3Id = regularFont != null
        ? _embedTrueTypeFont(regularFont!, alloc, objects)
        : null;
    final f4Id = semiboldFont != null
        ? _embedTrueTypeFont(semiboldFont!, alloc, objects)
        : null;

    // ExtGState 透明度状态表
    final gsIds = <String, int>{};
    for (final entry in _alphaStates.entries) {
      final id = alloc();
      gsIds[entry.key] = id;
      final parts = <String>['/Type /ExtGState'];
      if (entry.value.fillAlpha != null) {
        parts.add('/ca ${entry.value.fillAlpha!.toStringAsFixed(3)}');
      }
      if (entry.value.strokeAlpha != null) {
        parts.add('/CA ${entry.value.strokeAlpha!.toStringAsFixed(3)}');
      }
      objects[id] = _asciiBytes('<< ${parts.join(' ')} >>');
    }

    final fontDictEntries = <String>[
      '/F1 $f1Id 0 R',
      '/F2 $f2Id 0 R',
      if (f3Id != null) '/F3 $f3Id 0 R',
      if (f4Id != null) '/F4 $f4Id 0 R',
    ].join(' ');
    final gsDict = gsIds.isEmpty
        ? ''
        : ' /ExtGState << ${gsIds.entries.map((e) => '/${e.key} ${e.value} 0 R').join(' ')} >>';
    final resourcesId = alloc();
    objects[resourcesId] =
        _asciiBytes('<< /Font << $fontDictEntries >>$gsDict >>');

    // 页面与内容流
    final pageIds = <int>[];
    for (final page in _pages) {
      final contentId = alloc();
      final pageId = alloc();
      pageIds.add(pageId);

      final rawContent = utf8.encode(page.buildContentString());
      final compressed = const ZLibEncoder().encode(rawContent);
      objects[contentId] = _streamObj(
        '/Filter /FlateDecode /Length ${compressed.length}',
        Uint8List.fromList(compressed),
      );
      objects[pageId] = _asciiBytes(
        '<< /Type /Page /Parent $pagesId 0 R '
        '/MediaBox [0 0 ${PdfPageCanvas._n(page.width)} ${PdfPageCanvas._n(page.height)}] '
        '/Resources $resourcesId 0 R /Contents $contentId 0 R >>',
      );
    }

    objects[pagesId] = _asciiBytes(
      '<< /Type /Pages /Kids [${pageIds.map((id) => '$id 0 R').join(' ')}] '
      '/Count ${pageIds.length} >>',
    );
    objects[catalogId] = _asciiBytes(
      '<< /Type /Catalog /Pages $pagesId 0 R >>',
    );
    objects[infoId] = _asciiBytes(
      '<< /Title ${_encodeUtf16PdfString(title)} /Producer (ExMind Pure-Dart PDF Exporter) >>',
    );

    // 组装最终 PDF 字节流与精确字节偏移 xref 表
    final out = BytesBuilder(copy: false);
    out.add(_asciiBytes('%PDF-1.4\n%\xE2\xE3\xCF\xD3\n'));

    final offsets = List<int>.filled(nextId, 0);
    for (var id = 1; id < nextId; id++) {
      offsets[id] = out.length;
      out.add(_asciiBytes('$id 0 obj\n'));
      out.add(objects[id]!);
      out.add(_asciiBytes('\nendobj\n'));
    }

    final xrefOffset = out.length;
    final xrefBuf = StringBuffer()
      ..writeln('xref')
      ..writeln('0 $nextId')
      ..writeln('0000000000 65535 f ');
    for (var id = 1; id < nextId; id++) {
      xrefBuf.writeln('${offsets[id].toString().padLeft(10, '0')} 00000 n ');
    }
    xrefBuf
      ..writeln('trailer')
      ..writeln('<< /Size $nextId /Root $catalogId 0 R /Info $infoId 0 R >>')
      ..writeln('startxref')
      ..writeln('$xrefOffset')
      ..writeln('%%EOF');
    out.add(_asciiBytes(xrefBuf.toString()));

    return out.toBytes();
  }

  int _embedTrueTypeFont(
    PdfTrueTypeFont font,
    int Function() alloc,
    Map<int, Uint8List> objects,
  ) {
    final type0Id = alloc();
    final cidFontId = alloc();
    final descriptorId = alloc();
    final fontFileId = alloc();
    final toUnicodeId = alloc();

    final compressedFont = const ZLibEncoder().encode(font.rawBytes);
    objects[fontFileId] = _streamObj(
      '/Filter /FlateDecode /Length ${compressedFont.length} /Length1 ${font.rawBytes.length}',
      Uint8List.fromList(compressedFont),
    );

    final scale = 1000.0 / font.unitsPerEm;
    final bbox =
        '[${(font.xMin * scale).round()} ${(font.yMin * scale).round()} '
        '${(font.xMax * scale).round()} ${(font.yMax * scale).round()}]';
    final asc = (font.ascent * scale).round();
    final desc = (font.descent * scale).round();
    final baseName = font.postScriptName;

    objects[descriptorId] = _asciiBytes(
      '<< /Type /FontDescriptor /FontName /$baseName /Flags 32 '
      '/FontBBox $bbox /ItalicAngle 0 /Ascent $asc /Descent $desc '
      '/CapHeight $asc /StemV 80 /FontFile2 $fontFileId 0 R >>',
    );

    // 构造 /W 字宽数组（仅包含实际使用到的 GID）
    final usedGids = font.usedGlyphs.keys.toList()..sort();
    final wBuf = StringBuffer('[');
    for (final gid in usedGids) {
      wBuf.write('$gid [${font.scaledWidth1000(gid)}] ');
    }
    wBuf.write(']');

    objects[cidFontId] = _asciiBytes(
      '<< /Type /Font /Subtype /CIDFontType2 /BaseFont /$baseName '
      '/CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) /Supplement 0 >> '
      '/FontDescriptor $descriptorId 0 R /DW 1000 /W ${wBuf.toString()} '
      '/CIDToGIDMap /Identity >>',
    );

    final cmapBytes = utf8.encode(font.buildToUnicodeCMap());
    final cmapCompressed = const ZLibEncoder().encode(cmapBytes);
    objects[toUnicodeId] = _streamObj(
      '/Filter /FlateDecode /Length ${cmapCompressed.length}',
      Uint8List.fromList(cmapCompressed),
    );

    objects[type0Id] = _asciiBytes(
      '<< /Type /Font /Subtype /Type0 /BaseFont /$baseName '
      '/Encoding /Identity-H /DescendantFonts [$cidFontId 0 R] '
      '/ToUnicode $toUnicodeId 0 R >>',
    );

    return type0Id;
  }

  static Uint8List _asciiBytes(String s) => Uint8List.fromList(latin1.encode(s));

  static Uint8List _streamObj(String dictEntries, Uint8List streamBytes) {
    final b = BytesBuilder(copy: false)
      ..add(_asciiBytes('<< $dictEntries >>\nstream\n'))
      ..add(streamBytes)
      ..add(_asciiBytes('\nendstream'));
    return b.toBytes();
  }

  static String _encodeUtf16PdfString(String text) {
    final buf = StringBuffer('<FEFF');
    for (final cu in text.codeUnits) {
      buf.write(cu.toRadixString(16).padLeft(4, '0').toUpperCase());
    }
    buf.write('>');
    return buf.toString();
  }
}
