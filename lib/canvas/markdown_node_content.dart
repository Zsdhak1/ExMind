import 'dart:math' as math;

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/contrast_colors.dart';
import 'math_formula_widget.dart';

/// 双向联动 Markdown 格式开关（对应右侧面板 `B / I / S / U / Code` 按钮）。
enum MdInlineFormat {
  bold,
  italic,
  strikethrough,
  underline,
  code,
}

/// 行内 Markdown 片段。
class MdInlineSegment {
  const MdInlineSegment({
    required this.text,
    this.bold = false,
    this.italic = false,
    this.strikethrough = false,
    this.underline = false,
    this.code = false,
    this.highlight = false,
    this.math = false,
    this.linkUrl,
    this.isImage = false,
  });

  final String text;
  final bool bold;
  final bool italic;
  final bool strikethrough;
  final bool underline;
  final bool code;
  final bool highlight;
  final bool math;
  final String? linkUrl;
  final bool isImage;
}

enum MdBlockType {
  heading,
  paragraph,
  bullet,
  ordered,
  task,
  quote,
  codeBlock,
  mathBlock,
  divider,
  table,
}

/// 块级 Markdown 元素。
class MdBlock {
  const MdBlock({
    required this.type,
    this.level = 0,
    this.marker,
    this.checked,
    this.segments = const <MdInlineSegment>[],
    this.codeLines = const <String>[],
    this.language,
    this.hasTopGap = false,
    this.children = const <MdBlock>[],
    this.tableHeaders = const <List<MdInlineSegment>>[],
    this.tableRows = const <List<List<MdInlineSegment>>>[],
    this.tableAlignments = const <TextAlign>[],
  });

  final MdBlockType type;
  final int level;
  final String? marker;
  final bool? checked;
  final List<MdInlineSegment> segments;
  final List<String> codeLines;
  final String? language;
  final bool hasTopGap;
  final List<MdBlock> children;
  final List<List<MdInlineSegment>> tableHeaders;
  final List<List<List<MdInlineSegment>>> tableRows;
  final List<TextAlign> tableAlignments;
}

const double _kBlockGap = 4.0;
const double _kParagraphGap = 8.0;
const double _kCodePadH = 8.0;
const double _kCodePadV = 6.0;
const double _kCodeLangHeaderHeight = 20.0;
const double _kQuotePadLeft = 10.0;
const double _kQuotePadRight = 8.0;
const double _kQuotePadV = 5.0;
const double _kQuoteBorderWidth = 3.0;
const double _kQuoteIndent = _kQuoteBorderWidth + _kQuotePadLeft + _kQuotePadRight;
const double _kListIndent = 16.0;
const double _kNestedListStep = 12.0;
const double _kDividerHeight = 9.0;
const double _kTableCellPadH = 8.0;
const double _kTableCellPadV = 5.0;
const double _kTableMinCellWidth = 44.0;
const double _kTableMaxCellWidth = 260.0;
const double _kHeightSafetyBuffer = 2.5;

/// 节点内展开 Markdown 备注区域的布局常量（`TreeLayoutEngine` 与 `NodeCard` 严格同源）。
const double kNodeInlineNoteFontSize = 11.5;
const double kNodeInlineNoteMaxHeight = 240.0;
const double kNodeInlineNoteTopGap = 6.0;
const double kNodeInlineNotePadH = 8.0;
const double kNodeInlineNotePadV = 6.0;
const double kNodeInlineNoteBorderChrome = 2.0;
const double kNodeInlineNoteMinExpandedWidth = 224.0;

const List<String> _kMonoFallback = <String>[
  'Consolas',
  'JetBrains Mono',
  'Courier New',
  'monospace',
];

final RegExp _kHeadingPattern = RegExp(r'^(#{1,6})\s+(.*?)(?:\s+#+\s*)?$');
final RegExp _kDividerPattern =
    RegExp(r'^\s*(?:(?:-\s*){3,}|(?:\*\s*){3,}|(?:_\s*){3,})$');
final RegExp _kSetextH1Pattern = RegExp(r'^\s*={3,}\s*$');
final RegExp _kSetextH2Pattern = RegExp(r'^\s*-{3,}\s*$');
final RegExp _kTableDelimiterMultiPattern =
    RegExp(r'^\s*\|?\s*:?-{2,}:?\s*(?:\|\s*:?-{2,}:?\s*)+\|?\s*$');
final RegExp _kTableDelimiterSinglePattern = RegExp(r'^\s*\|:?-+:?\|\s*$');
final RegExp _kFenceOpenPattern = RegExp(r'^ {0,3}(`{3,}|~{3,})(.*)$');
final RegExp _kQuoteLinePattern = RegExp(r'^ {0,3}> ?(.*)$');
final RegExp _kTaskPattern = RegExp(r'^[-*+]\s+\[([ xX])\]\s*(.*)$');
final RegExp _kBulletPattern = RegExp(r'^[-*+]\s+(.*)$');
final RegExp _kOrderedPattern = RegExp(r'^(\d+[.)])\s+(.*)$');
final RegExp _kBlockPrefixPattern = RegExp(
  r'^(#{1,6}\s+|>\s?|[-*+]\s+\[[ xX]\]\s*|[-*+]\s+|\d+[.)]\s+)',
);
final RegExp _kWordCharPattern = RegExp(r'[A-Za-z0-9]');
final RegExp _kHtmlTagPattern = RegExp(
  r'^<(br\s*/?|/?(?:u|b|strong|i|em|code|kbd|del|s|mark))>',
  caseSensitive: false,
);
final RegExp _kAutoLinkPattern =
    RegExp(r'^<((?:https?://|mailto:)[^<>\s]+)>', caseSensitive: false);
final RegExp _kBareUrlPattern =
    RegExp(r'^https?://[^\s<>]+', caseSensitive: false);
const String _kEscapableChars = r'\`*_{}[]()#+-.!~|=<>' r'$';
const String _kTrailingUrlPunct = '.,;:!?\'")）】。，、；：！？';

/// 判断当前节点正文的非空文本行是否已统一应用指定 Markdown 格式（支持任意嵌套顺序）。
bool isMarkdownFormatActive(String source, MdInlineFormat format) {
  final lines = source.replaceAll('\r\n', '\n').split('\n');
  var sawContent = false;
  var inFence = false;

  for (final line in lines) {
    if (line.trimLeft().startsWith('```')) {
      inFence = !inFence;
      continue;
    }
    if (inFence || line.trim().isEmpty) continue;

    final prefixMatch = _kBlockPrefixPattern.firstMatch(line);
    final body = prefixMatch != null
        ? line.substring(prefixMatch.end).trim()
        : line.trim();
    if (body.isEmpty) continue;

    sawContent = true;
    final peeled = _peelWholeLineFormats(body);
    if (!peeled.formats.contains(format)) {
      return false;
    }
  }
  return sawContent;
}

/// 切换节点正文的 Markdown 标记（保留 `# `、`- `、`> `、`- [ ] ` 等块前缀，
/// 并在多格式组合嵌套时统一按规范层级剥离与重组，避免内层标记被外层遮挡）。
String toggleMarkdownFormat(String source, MdInlineFormat format) {
  final shouldUnwrap = isMarkdownFormatActive(source, format);
  final lines = source.replaceAll('\r\n', '\n').split('\n');
  final result = <String>[];
  var inFence = false;

  for (final line in lines) {
    if (line.trimLeft().startsWith('```')) {
      inFence = !inFence;
      result.add(line);
      continue;
    }
    if (inFence || line.trim().isEmpty) {
      result.add(line);
      continue;
    }

    final prefixMatch = _kBlockPrefixPattern.firstMatch(line);
    final prefix = prefixMatch != null ? line.substring(0, prefixMatch.end) : '';
    final body =
        prefixMatch != null ? line.substring(prefixMatch.end) : line;
    final trimmedBody = body.trim();
    if (trimmedBody.isEmpty) {
      result.add(line);
      continue;
    }

    final peeled = _peelWholeLineFormats(trimmedBody);
    final nextFormats = Set<MdInlineFormat>.from(peeled.formats);
    if (shouldUnwrap) {
      nextFormats.remove(format);
    } else {
      nextFormats.add(format);
    }

    if (nextFormats.length == peeled.formats.length &&
        nextFormats.containsAll(peeled.formats)) {
      result.add(line);
    } else {
      result.add('$prefix${_wrapWithFormats(peeled.core, nextFormats)}');
    }
  }
  return result.join('\n');
}

final RegExp _kPureInlineMarkersPattern = RegExp(r'^(?:\*|~|</?u>)+$');

bool _wrapsWholeLineSymmetric(String text, String marker) {
  if (text.length <= marker.length * 2) return false;
  if (!text.startsWith(marker) || !text.endsWith(marker)) return false;
  final inner = text.substring(marker.length, text.length - marker.length);
  if (inner.isEmpty) return false;
  final firstInner = inner.indexOf(marker);
  if (firstInner == -1) return true;
  // 仅当内部同名标记前后完全是其他行内格式符（如旧版重复嵌套 `**~~**字**~~**`）才视为整行包裹，
  // 从而避免把 `**甲** 乙 **丙**` 误判为整行粗体。
  final lastInner = inner.lastIndexOf(marker);
  final lead = inner.substring(0, firstInner);
  final trail = inner.substring(lastInner + marker.length);
  return lead.isNotEmpty &&
      trail.isNotEmpty &&
      _kPureInlineMarkersPattern.hasMatch(lead) &&
      _kPureInlineMarkersPattern.hasMatch(trail);
}

bool _wrapsWholeLineUnderline(String text) {
  if (text.length <= 7) return false;
  if (!text.startsWith('<u>') || !text.endsWith('</u>')) return false;
  var depth = 0;
  var i = 0;
  while (i < text.length) {
    if (text.startsWith('<u>', i)) {
      depth++;
      i += 3;
    } else if (text.startsWith('</u>', i)) {
      depth--;
      i += 4;
      if (depth == 0) {
        return i == text.length;
      }
      if (depth < 0) return false;
    } else {
      i++;
    }
  }
  return false;
}

bool _wrapsWholeLineSingleItalic(String text) {
  if (text.length <= 2) return false;
  if (!text.startsWith('*') || text.startsWith('**')) return false;
  if (!text.endsWith('*') || text.endsWith('**')) return false;
  // 跳过内部成对的 `**`，仅检查是否存在提前闭合的独立单 `*`
  var i = 1;
  final last = text.length - 1;
  while (i < last) {
    if (text[i] == '*') {
      var run = 1;
      while (i + run < last && text[i + run] == '*') {
        run++;
      }
      if (run == 1) {
        return false;
      }
      i += run;
    } else {
      i++;
    }
  }
  return true;
}

bool _wrapsWholeLineInlineCode(String text) {
  if (text.length <= 2) return false;
  if (!text.startsWith('`') || !text.endsWith('`')) return false;
  // 排除围栏代码块 ```...``` 与双反引号包裹，避免误剥离代码围栏
  if (text.startsWith('``') || text.endsWith('``')) return false;
  final inner = text.substring(1, text.length - 1);
  return inner.isNotEmpty && !inner.contains('`');
}

int _countTrailingChar(String text, int endExclusive, String ch) {
  var count = 0;
  var i = endExclusive - 1;
  while (i >= 0 && text[i] == ch) {
    count++;
    i--;
  }
  return count;
}

int _countLeadingChar(String text, int startInclusive, String ch) {
  var count = 0;
  var i = startInclusive;
  while (i < text.length && text[i] == ch) {
    count++;
    i++;
  }
  return count;
}

({Set<MdInlineFormat> formats, String core}) _peelWholeLineFormats(
  String body,
) {
  final formats = <MdInlineFormat>{};
  var current = body;
  var changed = true;

  while (changed && current.isNotEmpty) {
    changed = false;
    if (_wrapsWholeLineUnderline(current)) {
      formats.add(MdInlineFormat.underline);
      current = current.substring(3, current.length - 4);
      changed = true;
      continue;
    }
    if (_wrapsWholeLineSymmetric(current, '~~')) {
      formats.add(MdInlineFormat.strikethrough);
      current = current.substring(2, current.length - 2);
      changed = true;
      continue;
    }
    if (_wrapsWholeLineSymmetric(current, '***')) {
      formats.add(MdInlineFormat.bold);
      formats.add(MdInlineFormat.italic);
      current = current.substring(3, current.length - 3);
      changed = true;
      continue;
    }
    if (_wrapsWholeLineSymmetric(current, '**')) {
      formats.add(MdInlineFormat.bold);
      current = current.substring(2, current.length - 2);
      changed = true;
      continue;
    }
    if (_wrapsWholeLineSingleItalic(current)) {
      formats.add(MdInlineFormat.italic);
      current = current.substring(1, current.length - 1);
      changed = true;
      continue;
    }
    if (_wrapsWholeLineInlineCode(current)) {
      formats.add(MdInlineFormat.code);
      current = current.substring(1, current.length - 1);
      // 行内代码内部为字面量，停止继续剥离外层格式符
      break;
    }
  }

  return (formats: formats, core: current);
}

String _wrapWithFormats(String core, Set<MdInlineFormat> formats) {
  var out = core;
  if (formats.contains(MdInlineFormat.code)) {
    out = '`$out`';
  }
  if (formats.contains(MdInlineFormat.italic)) {
    out = '*$out*';
  }
  if (formats.contains(MdInlineFormat.bold)) {
    out = '**$out**';
  }
  if (formats.contains(MdInlineFormat.strikethrough)) {
    out = '~~$out~~';
  }
  if (formats.contains(MdInlineFormat.underline)) {
    out = '<u>$out</u>';
  }
  return out;
}

/// 在节点内联编辑选区上直接包裹或剥离指定行内 Markdown 标记（保持选区与光标位置稳定）。
TextEditingValue applyInlineMarkdownToTextSelection(
  TextEditingValue value,
  MdInlineFormat format,
) {
  final (String open, String close) = switch (format) {
    MdInlineFormat.bold => ('**', '**'),
    MdInlineFormat.italic => ('*', '*'),
    MdInlineFormat.strikethrough => ('~~', '~~'),
    MdInlineFormat.underline => ('<u>', '</u>'),
    MdInlineFormat.code => ('`', '`'),
  };

  final text = value.text;
  final sel = value.selection.isValid
      ? value.selection
      : TextSelection.collapsed(offset: text.length);
  final start = math.min(sel.start, sel.end).clamp(0, text.length);
  final end = math.max(sel.start, sel.end).clamp(0, text.length);

  // 避免斜体操作误拆成对的 `**...**` 粗体定界符
  bool isItalicBoundaryOfBold(int beforeEnd, int afterStart) {
    if (format != MdInlineFormat.italic) return false;
    final beforeCount = _countTrailingChar(text, beforeEnd, '*');
    final afterCount = _countLeadingChar(text, afterStart, '*');
    return beforeCount >= 2 &&
        afterCount >= 2 &&
        beforeCount.isEven &&
        afterCount.isEven;
  }

  if (start == end) {
    final hasBefore =
        start >= open.length && text.substring(start - open.length, start) == open;
    final hasAfter = end + close.length <= text.length &&
        text.substring(end, end + close.length) == close;
    if (hasBefore && hasAfter && !isItalicBoundaryOfBold(start, end)) {
      final nextText = text.substring(0, start - open.length) +
          text.substring(end + close.length);
      return TextEditingValue(
        text: nextText,
        selection: TextSelection.collapsed(offset: start - open.length),
      );
    }
    final nextText = text.replaceRange(start, end, '$open$close');
    return TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: start + open.length),
    );
  }

  final selected = text.substring(start, end);
  final hasOuterBefore =
      start >= open.length && text.substring(start - open.length, start) == open;
  final hasOuterAfter = end + close.length <= text.length &&
      text.substring(end, end + close.length) == close;
  if (hasOuterBefore &&
      hasOuterAfter &&
      !isItalicBoundaryOfBold(start, end)) {
    final nextText = text.substring(0, start - open.length) +
        selected +
        text.substring(end + close.length);
    return TextEditingValue(
      text: nextText,
      selection: TextSelection(
        baseOffset: start - open.length,
        extentOffset: end - open.length,
      ),
    );
  }

  final hasBoldOuterOnly = format == MdInlineFormat.italic &&
      ((selected.startsWith('**') && !selected.startsWith('***')) ||
          (selected.endsWith('**') && !selected.endsWith('***')));
  final hasInner = selected.length >= open.length + close.length &&
      selected.startsWith(open) &&
      selected.endsWith(close) &&
      !hasBoldOuterOnly;
  if (hasInner) {
    final inner =
        selected.substring(open.length, selected.length - close.length);
    final nextText = text.replaceRange(start, end, inner);
    return TextEditingValue(
      text: nextText,
      selection: TextSelection(
        baseOffset: start,
        extentOffset: start + inner.length,
      ),
    );
  }

  final nextText = text.replaceRange(start, end, '$open$selected$close');
  return TextEditingValue(
    text: nextText,
    selection: TextSelection(
      baseOffset: start + open.length,
      extentOffset: end + open.length,
    ),
  );
}

/// 将节点文本解析为轻量 Markdown 块列表，保留每一行有意换行。
List<MdBlock> parseNodeMarkdown(String source) {
  return _parseNodeMarkdownImpl(source, quoteDepth: 0);
}

bool _isTableDelimiterLine(String line) {
  return _kTableDelimiterMultiPattern.hasMatch(line) ||
      _kTableDelimiterSinglePattern.hasMatch(line);
}

List<String> _splitTableRow(String line) {
  var trimmed = line.trim();
  if (trimmed.startsWith('|')) trimmed = trimmed.substring(1);
  if (trimmed.endsWith('|') && !trimmed.endsWith(r'\|')) {
    trimmed = trimmed.substring(0, trimmed.length - 1);
  }
  final cells = <String>[];
  final buf = StringBuffer();
  var i = 0;
  var backtickRun = 0;
  while (i < trimmed.length) {
    final ch = trimmed[i];
    if (ch == r'\' && i + 1 < trimmed.length && backtickRun == 0) {
      final next = trimmed[i + 1];
      if (next == '|') {
        buf.write('|');
        i += 2;
        continue;
      }
      buf.write(ch);
      buf.write(next);
      i += 2;
      continue;
    }
    if (ch == '`') {
      var run = 1;
      while (i + run < trimmed.length && trimmed[i + run] == '`') {
        run++;
      }
      if (backtickRun == 0) {
        backtickRun = run;
      } else if (run == backtickRun) {
        backtickRun = 0;
      }
      buf.write(trimmed.substring(i, i + run));
      i += run;
      continue;
    }
    if (ch == '|' && backtickRun == 0) {
      cells.add(buf.toString().trim());
      buf.clear();
      i += 1;
      continue;
    }
    buf.write(ch);
    i += 1;
  }
  cells.add(buf.toString().trim());
  return cells;
}

TextAlign _parseTableAlignment(String cell) {
  final t = cell.trim();
  final left = t.startsWith(':');
  final right = t.endsWith(':');
  if (left && right) return TextAlign.center;
  if (right) return TextAlign.right;
  return TextAlign.left;
}

List<MdInlineSegment> _firstSegmentsOfBlocks(List<MdBlock> blocks) {
  for (final b in blocks) {
    if (b.segments.isNotEmpty) return b.segments;
    if (b.children.isNotEmpty) {
      final nested = _firstSegmentsOfBlocks(b.children);
      if (nested.isNotEmpty) return nested;
    }
  }
  return const <MdInlineSegment>[];
}

int _countExpandedLeadingSpaces(String line) {
  var spaces = 0;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (ch == ' ') {
      spaces += 1;
    } else if (ch == '\t') {
      spaces += 2;
    } else {
      break;
    }
  }
  return spaces;
}

List<MdBlock> _parseNodeMarkdownImpl(String source, {required int quoteDepth}) {
  final normalized = source.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final lines = normalized.split('\n');
  final blocks = <MdBlock>[];
  var hadBlankLine = false;

  bool takeTopGap() {
    final gap = blocks.isNotEmpty && hadBlankLine;
    hadBlankLine = false;
    return gap;
  }

  var i = 0;
  while (i < lines.length) {
    final line = lines[i];

    // 围栏代码块（``` 或 ~~~）
    final fenceMatch = _kFenceOpenPattern.firstMatch(line);
    if (fenceMatch != null) {
      final fence = fenceMatch.group(1)!;
      final fenceChar = fence[0];
      final fenceLen = fence.length;
      final lang = fenceMatch.group(2)!.trim();
      final codeLines = <String>[];
      final closeRe = RegExp('^ {0,3}${RegExp.escape(fenceChar)}{$fenceLen,}\\s*\$');
      i += 1;
      while (i < lines.length && !closeRe.hasMatch(lines[i])) {
        codeLines.add(lines[i]);
        i += 1;
      }
      if (i < lines.length) i += 1;
      blocks.add(
        MdBlock(
          type: MdBlockType.codeBlock,
          codeLines: codeLines.isEmpty ? const <String>[''] : codeLines,
          language: lang.isEmpty ? null : lang,
          hasTopGap: takeTopGap(),
        ),
      );
      continue;
    }

    // 块级 LaTeX 数学公式（单行 $$...$$ 或多行 $$\n...\n$$）
    final trimmedForMath = line.trim();
    if (trimmedForMath.startsWith(r'$$')) {
      final afterOpen = trimmedForMath.substring(2);
      if (afterOpen.endsWith(r'$$') && afterOpen.length > 2) {
        final expr = afterOpen.substring(0, afterOpen.length - 2).trim();
        if (expr.isNotEmpty) {
          blocks.add(
            MdBlock(
              type: MdBlockType.mathBlock,
              segments: <MdInlineSegment>[MdInlineSegment(text: expr, math: true)],
              hasTopGap: takeTopGap(),
            ),
          );
          i += 1;
          continue;
        }
      } else if (afterOpen.trim().isEmpty) {
        final mathLines = <String>[];
        var j = i + 1;
        var foundClose = false;
        while (j < lines.length) {
          final lTrim = lines[j].trim();
          if (lTrim == r'$$') {
            foundClose = true;
            j += 1;
            break;
          }
          if (lTrim.endsWith(r'$$') && lTrim.length > 2) {
            mathLines.add(lTrim.substring(0, lTrim.length - 2));
            foundClose = true;
            j += 1;
            break;
          }
          mathLines.add(lines[j]);
          j += 1;
        }
        if (foundClose) {
          final expr = mathLines.join('\n').trim();
          if (expr.isNotEmpty) {
            blocks.add(
              MdBlock(
                type: MdBlockType.mathBlock,
                segments: <MdInlineSegment>[MdInlineSegment(text: expr, math: true)],
                hasTopGap: takeTopGap(),
              ),
            );
            i = j;
            continue;
          }
        }
      }
    }

    if (line.trim().isEmpty) {
      if (blocks.isNotEmpty) hadBlankLine = true;
      i += 1;
      continue;
    }

    // GFM 管道表格
    if (line.contains('|') &&
        i + 1 < lines.length &&
        _isTableDelimiterLine(lines[i + 1])) {
      final rawHeaders = _splitTableRow(line);
      final rawDelims = _splitTableRow(lines[i + 1]);
      final colCount = rawHeaders.length;
      if (colCount > 0) {
        final alignments = <TextAlign>[
          for (var c = 0; c < colCount; c++)
            c < rawDelims.length
                ? _parseTableAlignment(rawDelims[c])
                : TextAlign.left,
        ];
        final headers = <List<MdInlineSegment>>[
          for (final h in rawHeaders) parseInlineMarkdown(h),
        ];
        final rows = <List<List<MdInlineSegment>>>[];
        i += 2;
        while (i < lines.length &&
            lines[i].trim().isNotEmpty &&
            lines[i].contains('|')) {
          final rawRow = _splitTableRow(lines[i]);
          final rowCells = <List<MdInlineSegment>>[
            for (var c = 0; c < colCount; c++)
              parseInlineMarkdown(c < rawRow.length ? rawRow[c] : ''),
          ];
          rows.add(rowCells);
          i += 1;
        }
        blocks.add(
          MdBlock(
            type: MdBlockType.table,
            tableHeaders: headers,
            tableRows: rows,
            tableAlignments: alignments,
            hasTopGap: takeTopGap(),
          ),
        );
        continue;
      }
    }

    // 连续引用块（支持多行合并与嵌套）
    final quoteMatch = _kQuoteLinePattern.firstMatch(line);
    if (quoteMatch != null) {
      final quoteLines = <String>[quoteMatch.group(1)!];
      i += 1;
      while (i < lines.length) {
        final nextQ = _kQuoteLinePattern.firstMatch(lines[i]);
        if (nextQ == null) break;
        quoteLines.add(nextQ.group(1)!);
        i += 1;
      }
      final joined = quoteLines.join('\n');
      final children = quoteDepth < 3
          ? _parseNodeMarkdownImpl(joined, quoteDepth: quoteDepth + 1)
          : <MdBlock>[
              for (final ql in quoteLines)
                if (ql.trim().isNotEmpty)
                  MdBlock(
                    type: MdBlockType.paragraph,
                    segments: parseInlineMarkdown(ql),
                  ),
            ];
      blocks.add(
        MdBlock(
          type: MdBlockType.quote,
          segments: _firstSegmentsOfBlocks(children),
          children: children,
          hasTopGap: takeTopGap(),
        ),
      );
      continue;
    }

    // 水平分隔线（支持 --- / *** / ___ / - - -）
    if (_kDividerPattern.hasMatch(line)) {
      blocks.add(
        MdBlock(
          type: MdBlockType.divider,
          hasTopGap: takeTopGap(),
        ),
      );
      i += 1;
      continue;
    }

    final trimmed = line.trimLeft();

    // ATX 标题（支持 H1–H6 与可选尾部闭合 #）
    final headingMatch = _kHeadingPattern.firstMatch(trimmed);
    if (headingMatch != null) {
      blocks.add(
        MdBlock(
          type: MdBlockType.heading,
          level: headingMatch.group(1)!.length,
          segments: parseInlineMarkdown(headingMatch.group(2)!),
          hasTopGap: takeTopGap(),
        ),
      );
      i += 1;
      continue;
    }

    final leadingSpaces = _countExpandedLeadingSpaces(line);
    final listLevel = (leadingSpaces ~/ 2).clamp(0, 4);

    final taskMatch = _kTaskPattern.firstMatch(trimmed);
    if (taskMatch != null) {
      blocks.add(
        MdBlock(
          type: MdBlockType.task,
          level: listLevel,
          checked: taskMatch.group(1)!.toLowerCase() == 'x',
          segments: parseInlineMarkdown(taskMatch.group(2)!),
          hasTopGap: takeTopGap(),
        ),
      );
      i += 1;
      continue;
    }

    final bulletMatch = _kBulletPattern.firstMatch(trimmed);
    if (bulletMatch != null) {
      blocks.add(
        MdBlock(
          type: MdBlockType.bullet,
          level: listLevel,
          segments: parseInlineMarkdown(bulletMatch.group(1)!),
          hasTopGap: takeTopGap(),
        ),
      );
      i += 1;
      continue;
    }

    final orderedMatch = _kOrderedPattern.firstMatch(trimmed);
    if (orderedMatch != null) {
      blocks.add(
        MdBlock(
          type: MdBlockType.ordered,
          level: listLevel,
          marker: orderedMatch.group(1),
          segments: parseInlineMarkdown(orderedMatch.group(2)!),
          hasTopGap: takeTopGap(),
        ),
      );
      i += 1;
      continue;
    }

    // Setext 标题（普通段落行后紧跟 === 或 ---）
    if (i + 1 < lines.length) {
      final nextLine = lines[i + 1];
      final setextLevel = _kSetextH1Pattern.hasMatch(nextLine)
          ? 1
          : (_kSetextH2Pattern.hasMatch(nextLine) ? 2 : 0);
      if (setextLevel > 0) {
        blocks.add(
          MdBlock(
            type: MdBlockType.heading,
            level: setextLevel,
            segments: parseInlineMarkdown(trimmed),
            hasTopGap: takeTopGap(),
          ),
        );
        i += 2;
        continue;
      }
    }

    blocks.add(
      MdBlock(
        type: MdBlockType.paragraph,
        segments: parseInlineMarkdown(line),
        hasTopGap: takeTopGap(),
      ),
    );
    i += 1;
  }

  if (blocks.isEmpty) {
    return const <MdBlock>[
      MdBlock(
        type: MdBlockType.paragraph,
        segments: <MdInlineSegment>[MdInlineSegment(text: '')],
      ),
    ];
  }
  return blocks;
}

bool _isWordCharAt(String s, int index) {
  if (index < 0 || index >= s.length) return false;
  return _kWordCharPattern.hasMatch(s[index]);
}

/// 在 [line] 中从 [start] 查找匹配的行内闭合分隔符，跳过反斜杠转义与反引号代码跨度，
/// 并在 `**a *b***` 这类三连星闭合中优先匹配内层结束位置。
int _findClosingDelimiter(String line, int start, String delim) {
  final delimLen = delim.length;
  final isUnderscore = delim == '_' || delim == '__';
  var i = start;
  while (i < line.length) {
    final ch = line[i];
    if (ch == r'\' && i + 1 < line.length) {
      i += 2;
      continue;
    }
    if (ch == '`') {
      final tickEnd = _skipInlineCodeSpan(line, i);
      if (tickEnd > i) {
        i = tickEnd;
        continue;
      }
    }
    if (line.startsWith(delim, i)) {
      if (isUnderscore) {
        final prevWord = _isWordCharAt(line, i - 1);
        final nextWord = _isWordCharAt(line, i + delimLen);
        if (prevWord && nextWord) {
          i += delimLen;
          continue;
        }
      }
      if (delim == '*') {
        // 跳过成对的 `**`，仅以独立单 `*` 作为闭合斜体分隔符
        var run = 1;
        while (i + run < line.length && line[i + run] == '*') {
          run++;
        }
        if (run == 2) {
          i += 2;
          continue;
        }
        if (run >= 3) {
          // 例如 `**a *b***` 中的 `***` 可先闭合 `*`
          return i;
        }
      }
      if (delim == '**') {
        var run = 1;
        while (i + run < line.length && line[i + run] == '*') {
          run++;
        }
        if (run == 3) {
          // 优先让内层 `*` 留在内部（`**a *b***` -> `a *b*`）
          return i + 1;
        }
      }
      return i;
    }
    i += 1;
  }
  return -1;
}

int _skipInlineCodeSpan(String line, int start) {
  var tickLen = 0;
  while (start + tickLen < line.length && line[start + tickLen] == '`') {
    tickLen++;
  }
  if (tickLen == 0) return start;
  var i = start + tickLen;
  while (i < line.length) {
    if (line[i] == '`') {
      var run = 0;
      while (i + run < line.length && line[i + run] == '`') {
        run++;
      }
      if (run == tickLen) {
        return i + run;
      }
      i += run;
    } else {
      i += 1;
    }
  }
  return start;
}

int _findBalancedParenEnd(String line, int openParenIndex) {
  var depth = 0;
  for (var i = openParenIndex; i < line.length; i++) {
    final ch = line[i];
    if (ch == r'\' && i + 1 < line.length) {
      i += 1;
      continue;
    }
    if (ch == '(') {
      depth += 1;
    } else if (ch == ')') {
      depth -= 1;
      if (depth == 0) return i;
    }
  }
  return -1;
}

String _trimTrailingUrlPunctuation(String url) {
  var out = url;
  while (out.isNotEmpty) {
    final last = out[out.length - 1];
    if (!_kTrailingUrlPunct.contains(last)) break;
    if (last == ')') {
      final opens = '('.allMatches(out).length;
      final closes = ')'.allMatches(out).length;
      if (closes <= opens) break;
    }
    out = out.substring(0, out.length - 1);
  }
  return out;
}

int _findMatchingHtmlClose(String line, int afterOpen, String tagName) {
  final openRe = RegExp('<$tagName>', caseSensitive: false);
  final closeRe = RegExp('</$tagName>', caseSensitive: false);
  var depth = 1;
  var pos = afterOpen;
  while (pos < line.length) {
    final nextOpen = openRe.firstMatch(line.substring(pos));
    final nextClose = closeRe.firstMatch(line.substring(pos));
    if (nextClose == null) return -1;
    if (nextOpen != null && nextOpen.start < nextClose.start) {
      depth += 1;
      pos += nextOpen.end;
    } else {
      depth -= 1;
      if (depth == 0) return pos + nextClose.start;
      pos += nextClose.end;
    }
  }
  return -1;
}

/// 单遍扫描行内 Markdown 语法：转义符、多反引号 `code`、**粗体**、__粗体__、
/// *斜体*、_斜体_（保护 `cmd_id` 等词内下划线）、~~删除线~~、<u>下划线</u>、
/// ==高亮==、行内 HTML、![图片](url)、[链接](url)、`<https://...>` 与裸链接。
List<MdInlineSegment> parseInlineMarkdown(String line) {
  return _parseInlineWithFlags(line);
}

List<MdInlineSegment> _parseInlineWithFlags(
  String line, {
  bool bold = false,
  bool italic = false,
  bool strikethrough = false,
  bool underline = false,
  bool highlight = false,
  String? linkUrl,
}) {
  final segments = <MdInlineSegment>[];
  final buffer = StringBuffer();

  void flushPlain() {
    if (buffer.isNotEmpty) {
      segments.add(
        MdInlineSegment(
          text: buffer.toString(),
          bold: bold,
          italic: italic,
          strikethrough: strikethrough,
          underline: underline,
          highlight: highlight,
          linkUrl: linkUrl,
        ),
      );
      buffer.clear();
    }
  }

  var i = 0;
  while (i < line.length) {
    // 反斜杠转义（\*、\_、\`、\| 等）
    if (line[i] == r'\' &&
        i + 1 < line.length &&
        _kEscapableChars.contains(line[i + 1])) {
      buffer.write(line[i + 1]);
      i += 2;
      continue;
    }

    // 行内 LaTeX 数学公式 $$...$$ 或 $...$（避开价格如 $50 and $100）
    if (line[i] == r'$') {
      final isDouble = i + 1 < line.length && line[i + 1] == r'$';
      final delimLen = isDouble ? 2 : 1;
      final contentStart = i + delimLen;
      if (contentStart < line.length &&
          (isDouble || !_isInlineMathBlank(line[contentStart]))) {
        final closeIdx = _findInlineMathClose(line, contentStart, isDouble: isDouble);
        if (closeIdx > contentStart) {
          final expr = line.substring(contentStart, closeIdx).trim();
          if (expr.isNotEmpty) {
            flushPlain();
            segments.add(
              MdInlineSegment(
                text: expr,
                bold: bold,
                italic: italic,
                strikethrough: strikethrough,
                underline: underline,
                highlight: highlight,
                math: true,
                linkUrl: linkUrl,
              ),
            );
            i = closeIdx + delimLen;
            continue;
          }
        }
      }
      buffer.write(line.substring(i, contentStart));
      i = contentStart;
      continue;
    }

    // 多反引号行内代码 `` `code` `` 或 `code`
    if (line[i] == '`') {
      var tickLen = 0;
      while (i + tickLen < line.length && line[i + tickLen] == '`') {
        tickLen++;
      }
      final closeEnd = _skipInlineCodeSpan(line, i);
      if (closeEnd > i) {
        flushPlain();
        var rawCode = line.substring(i + tickLen, closeEnd - tickLen);
        if (rawCode.length >= 2 &&
            rawCode.startsWith(' ') &&
            rawCode.endsWith(' ') &&
            rawCode.trim().isNotEmpty) {
          rawCode = rawCode.substring(1, rawCode.length - 1);
        }
        segments.add(
          MdInlineSegment(
            text: rawCode,
            bold: bold,
            italic: italic,
            strikethrough: strikethrough,
            underline: underline,
            code: true,
            highlight: highlight,
            linkUrl: linkUrl,
          ),
        );
        i = closeEnd;
        continue;
      }
      buffer.write(line.substring(i, i + tickLen));
      i += tickLen;
      continue;
    }

    // 自动链接 <https://...> / <mailto:...>
    if (line[i] == '<') {
      final autoMatch = _kAutoLinkPattern.firstMatch(line.substring(i));
      if (autoMatch != null) {
        final rawUrl = autoMatch.group(1)!;
        final display = rawUrl.toLowerCase().startsWith('mailto:')
            ? rawUrl.substring(7)
            : rawUrl;
        flushPlain();
        segments.add(
          MdInlineSegment(
            text: display,
            bold: bold,
            italic: italic,
            strikethrough: strikethrough,
            underline: underline,
            highlight: highlight,
            linkUrl: rawUrl,
          ),
        );
        i += autoMatch.end;
        continue;
      }

      // 行内 HTML 标签（<br> / <u> / <b> / <strong> / <i> / <em> / <code> / <kbd> / <del> / <s> / <mark>）
      final tagMatch = _kHtmlTagPattern.firstMatch(line.substring(i));
      if (tagMatch != null) {
        final rawTag = tagMatch.group(1)!.toLowerCase();
        if (rawTag.startsWith('br')) {
          buffer.write('\n');
          i += tagMatch.end;
          continue;
        }
        if (!rawTag.startsWith('/')) {
          final closeIdx = _findMatchingHtmlClose(line, i + tagMatch.end, rawTag);
          if (closeIdx >= i + tagMatch.end) {
            final inner = line.substring(i + tagMatch.end, closeIdx);
            flushPlain();
            if (rawTag == 'code' || rawTag == 'kbd') {
              segments.add(
                MdInlineSegment(
                  text: inner,
                  bold: bold,
                  italic: italic,
                  strikethrough: strikethrough,
                  underline: underline,
                  code: true,
                  highlight: highlight,
                  linkUrl: linkUrl,
                ),
              );
            } else {
              segments.addAll(
                _parseInlineWithFlags(
                  inner,
                  bold: bold || rawTag == 'b' || rawTag == 'strong',
                  italic: italic || rawTag == 'i' || rawTag == 'em',
                  strikethrough:
                      strikethrough || rawTag == 'del' || rawTag == 's',
                  underline: underline || rawTag == 'u',
                  highlight: highlight || rawTag == 'mark',
                  linkUrl: linkUrl,
                ),
              );
            }
            i = closeIdx + '</$rawTag>'.length;
            continue;
          }
        }
      }
    }

    // 图片 ![alt](url)
    if (line[i] == '!' && i + 1 < line.length && line[i + 1] == '[') {
      final closeBracket = line.indexOf(']', i + 2);
      if (closeBracket >= i + 2 &&
          closeBracket + 1 < line.length &&
          line[closeBracket + 1] == '(') {
        final closeParen = _findBalancedParenEnd(line, closeBracket + 1);
        if (closeParen > closeBracket + 2) {
          final alt = line.substring(i + 2, closeBracket).trim();
          final url = line.substring(closeBracket + 2, closeParen).trim();
          flushPlain();
          segments.add(
            MdInlineSegment(
              text: alt.isEmpty ? '图片' : alt,
              bold: bold,
              italic: italic,
              strikethrough: strikethrough,
              underline: underline,
              highlight: highlight,
              linkUrl: url,
              isImage: true,
            ),
          );
          i = closeParen + 1;
          continue;
        }
      }
    }

    // 链接 [label](url)（支持括号嵌套与标签内部富文本）
    if (line[i] == '[') {
      final closeBracket = line.indexOf(']', i + 1);
      if (closeBracket > i + 1 &&
          closeBracket + 1 < line.length &&
          line[closeBracket + 1] == '(') {
        final closeParen = _findBalancedParenEnd(line, closeBracket + 1);
        if (closeParen > closeBracket + 2) {
          final label = line.substring(i + 1, closeBracket);
          final url = line.substring(closeBracket + 2, closeParen).trim();
          flushPlain();
          segments.addAll(
            _parseInlineWithFlags(
              label,
              bold: bold,
              italic: italic,
              strikethrough: strikethrough,
              underline: underline,
              highlight: highlight,
              linkUrl: url,
            ),
          );
          i = closeParen + 1;
          continue;
        }
      }
    }

    // 三字符 ***粗斜体***
    if (line.startsWith('***', i)) {
      final end = _findClosingDelimiter(line, i + 3, '***');
      if (end > i + 3) {
        flushPlain();
        segments.addAll(
          _parseInlineWithFlags(
            line.substring(i + 3, end),
            bold: true,
            italic: true,
            strikethrough: strikethrough,
            underline: underline,
            highlight: highlight,
            linkUrl: linkUrl,
          ),
        );
        i = end + 3;
        continue;
      }
    }

    // 双字符标记：**粗体** / __粗体__ / ~~删除线~~ / ==高亮==
    if (i + 1 < line.length) {
      final pair = line.substring(i, i + 2);
      if (pair == '**' || pair == '__' || pair == '~~' || pair == '==') {
        final canOpen = pair != '__' ||
            !(_isWordCharAt(line, i - 1) && _isWordCharAt(line, i + 2));
        if (canOpen) {
          final end = _findClosingDelimiter(line, i + 2, pair);
          if (end > i + 2) {
            flushPlain();
            final inner = line.substring(i + 2, end);
            segments.addAll(
              _parseInlineWithFlags(
                inner,
                bold: bold || pair == '**' || pair == '__',
                italic: italic,
                strikethrough: strikethrough || pair == '~~',
                underline: underline,
                highlight: highlight || pair == '==',
                linkUrl: linkUrl,
              ),
            );
            i = end + 2;
            continue;
          }
        }
      }
    }

    // 单字符斜体：*斜体* / _斜体_（词内下划线如 cmd_id / arm64_v8a 保持字面量）
    if (line[i] == '*' || line[i] == '_') {
      final delim = line[i];
      final canOpen = delim != '_' ||
          !(_isWordCharAt(line, i - 1) && _isWordCharAt(line, i + 1));
      if (canOpen) {
        final end = _findClosingDelimiter(line, i + 1, delim);
        if (end > i + 1) {
          final inner = line.substring(i + 1, end);
          if (inner.trim().isNotEmpty && !inner.startsWith(' ')) {
            flushPlain();
            segments.addAll(
              _parseInlineWithFlags(
                inner,
                bold: bold,
                italic: true,
                strikethrough: strikethrough,
                underline: underline,
                highlight: highlight,
                linkUrl: linkUrl,
              ),
            );
            i = end + 1;
            continue;
          }
        }
      }
    }

    // 裸 URL（https://... / http://...）
    if (linkUrl == null &&
        (line.startsWith('http://', i) || line.startsWith('https://', i))) {
      final prevIsWord = _isWordCharAt(line, i - 1);
      if (!prevIsWord) {
        final match = _kBareUrlPattern.firstMatch(line.substring(i));
        if (match != null) {
          final cleaned = _trimTrailingUrlPunctuation(match.group(0)!);
          if (cleaned.length > 'https://'.length ||
              (cleaned.startsWith('http://') && cleaned.length > 7)) {
            flushPlain();
            segments.add(
              MdInlineSegment(
                text: cleaned,
                bold: bold,
                italic: italic,
                strikethrough: strikethrough,
                underline: underline,
                highlight: highlight,
                linkUrl: cleaned,
              ),
            );
            i += cleaned.length;
            continue;
          }
        }
      }
    }

    buffer.write(line[i]);
    i += 1;
  }

  flushPlain();
  if (segments.isEmpty) {
    return <MdInlineSegment>[
      MdInlineSegment(
        text: line,
        bold: bold,
        italic: italic,
        strikethrough: strikethrough,
        underline: underline,
        highlight: highlight,
        linkUrl: linkUrl,
      ),
    ];
  }
  return segments;
}

/// 将任意 Markdown 文本压平为单行可读纯文本摘要（剥离标题/粗体/反引号/表格分隔符等原始标记）。
String stripMarkdownToPlainText(String source) {
  final trimmed = source.trim();
  if (trimmed.isEmpty) return '';
  final blocks = parseNodeMarkdown(trimmed);
  final parts = <String>[];

  String flattenSegments(List<MdInlineSegment> segs) {
    return segs
        .map((s) => s.isImage ? '[图片: ${s.text}]' : s.text)
        .join()
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  void collectBlock(MdBlock block) {
    switch (block.type) {
      case MdBlockType.divider:
        return;
      case MdBlockType.mathBlock:
        final text = flattenSegments(block.segments);
        if (text.isNotEmpty) parts.add(text);
      case MdBlockType.codeBlock:
        final joined = block.codeLines
            .join(' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        if (joined.isNotEmpty) parts.add(joined);
      case MdBlockType.quote:
        if (block.children.isNotEmpty) {
          for (final child in block.children) {
            collectBlock(child);
          }
        } else {
          final text = flattenSegments(block.segments);
          if (text.isNotEmpty) parts.add(text);
        }
      case MdBlockType.table:
        final headerText = block.tableHeaders
            .map(flattenSegments)
            .where((s) => s.isNotEmpty)
            .join(' · ');
        if (headerText.isNotEmpty) parts.add(headerText);
        for (final row in block.tableRows) {
          final rowText = row
              .map(flattenSegments)
              .where((s) => s.isNotEmpty)
              .join(' · ');
          if (rowText.isNotEmpty) parts.add(rowText);
        }
      case MdBlockType.heading:
      case MdBlockType.paragraph:
      case MdBlockType.bullet:
      case MdBlockType.ordered:
      case MdBlockType.task:
        final text = flattenSegments(block.segments);
        if (text.isNotEmpty) parts.add(text);
    }
  }

  for (final block in blocks) {
    collectBlock(block);
  }
  return parts.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// 从节点正文中提取首行纯文本（去掉标题 `#` 与多余换行），用于项目名称展示。
String extractPlainFirstLine(String source) {
  final lines = source.replaceAll('\r\n', '\n').split('\n');
  for (final line in lines) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    final heading = _kHeadingPattern.firstMatch(trimmed);
    final cleaned = heading != null ? heading.group(2)!.trim() : trimmed;
    if (cleaned.isNotEmpty) return cleaned;
  }
  return source.trim();
}

TextStyle _headingStyleFor(TextStyle base, int level) {
  final factor = switch (level) {
    1 => 1.34,
    2 => 1.20,
    3 => 1.10,
    4 => 1.04,
    5 => 1.00,
    _ => 0.95,
  };
  return base.copyWith(
    fontSize: (base.fontSize ?? 13.5) * factor,
    fontWeight: FontWeight.w700,
    height: 1.3,
  );
}

double _orderedMarkerWidth(String marker, double baseFontSize) {
  return math.max(_kListIndent, marker.length * baseFontSize * 0.62 + 6.0);
}

TextSpan _buildInlineSpan(
  List<MdInlineSegment> segments, {
  required TextStyle baseStyle,
  required Color accentColor,
  required bool isInverted,
  bool? fillIsDark,
  Color? surfaceColor,
  ColorScheme? scheme,
  bool forceStrikethrough = false,
  GestureRecognizer? Function(String url)? linkRecognizerFactory,
}) {
  final baseFontSize = baseStyle.fontSize ?? 13.5;
  final isDark = scheme?.brightness == Brightness.dark;
  final effectiveFillIsDark = fillIsDark ??
      (isInverted ? (baseStyle.color?.computeLuminance() ?? 1.0) > 0.5 : isDark);
  final resolvedInk = baseStyle.color ??
      (effectiveFillIsDark ? Colors.white : ExMindContrast.darkInk);
  final codeBg = isInverted
      ? (effectiveFillIsDark
          ? Colors.white.withValues(alpha: 0.18)
          : Colors.black.withValues(alpha: 0.08))
      : (isDark
          ? (scheme?.surfaceContainerHighest ?? const Color(0xFF334155))
              .withValues(alpha: 0.95)
          : accentColor.withValues(alpha: 0.12));
  final codeFg = isInverted
      ? (surfaceColor != null
          ? ExMindContrast.resolveMutedInk(
              resolvedInk,
              AetherColorMath.composite(codeBg, surfaceColor),
              alpha: 1.0,
            )
          : resolvedInk)
      : (isDark
          ? Color.lerp(accentColor, Colors.white, 0.45)
          : Color.lerp(accentColor, Colors.black, 0.28));
  final highlightBg = isInverted
      ? const Color(0xFFFDE047).withValues(alpha: 0.42)
      : (isDark
          ? const Color(0xFFFACC15).withValues(alpha: 0.28)
          : const Color(0xFFFEF08A).withValues(alpha: 0.78));
  final rawLinkColor = isInverted
      ? resolvedInk
      : (isDark
          ? (Color.lerp(accentColor, Colors.white, 0.35) ?? accentColor)
          : accentColor);
  final linkColor = isInverted
      ? resolvedInk
      : (surfaceColor != null
          ? ExMindContrast.onBackdrop(rawLinkColor, surfaceColor)
          : rawLinkColor);

  return TextSpan(
    style: baseStyle,
    children: [
      for (final seg in segments)
        if (seg.math)
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1.5),
              child: MathFormulaWidget(
                source: seg.text,
                baseStyle: baseStyle.copyWith(
                  color: seg.linkUrl != null ? linkColor : baseStyle.color,
                ),
                displayMode: false,
              ),
            ),
          )
        else
          TextSpan(
            text: seg.isImage ? '🖼 ${seg.text}' : seg.text,
            recognizer: (seg.linkUrl != null && linkRecognizerFactory != null)
                ? linkRecognizerFactory(seg.linkUrl!)
                : null,
            mouseCursor: (seg.linkUrl != null && linkRecognizerFactory != null)
                ? SystemMouseCursors.click
                : null,
            style: baseStyle.copyWith(
              fontWeight: seg.bold ? FontWeight.w700 : baseStyle.fontWeight,
              fontStyle: seg.italic ? FontStyle.italic : baseStyle.fontStyle,
              fontFamily: seg.code ? _kMonoFallback.first : baseStyle.fontFamily,
              fontFamilyFallback:
                  seg.code ? _kMonoFallback : baseStyle.fontFamilyFallback,
              fontSize: seg.code
                  ? math.max(10.5, baseFontSize - 1.2)
                  : baseStyle.fontSize,
              color: seg.linkUrl != null
                  ? linkColor
                  : (seg.code ? codeFg : baseStyle.color),
              backgroundColor:
                  seg.code ? codeBg : (seg.highlight ? highlightBg : null),
              decoration: _combineDecorations(
                strikethrough: seg.strikethrough ||
                    forceStrikethrough ||
                    baseStyle.decoration == TextDecoration.lineThrough,
                underline: seg.underline || seg.linkUrl != null,
              ),
            ),
          ),
    ],
  );
}

List<PlaceholderDimensions> _buildPlaceholderDimensions(
  List<MdInlineSegment> segments,
  TextStyle baseStyle,
) {
  final dims = <PlaceholderDimensions>[];
  for (final seg in segments) {
    if (!seg.math) continue;
    final sz = measureMathFormula(
      seg.text,
      baseStyle: baseStyle,
      displayMode: false,
    );
    dims.add(
      PlaceholderDimensions(
        size: Size(sz.width + 3.0, sz.height),
        alignment: PlaceholderAlignment.middle,
      ),
    );
  }
  return dims;
}

bool _isInlineMathBlank(String ch) =>
    ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r';

int _findInlineMathClose(String line, int start, {required bool isDouble}) {
  var i = start;
  while (i < line.length) {
    if (line[i] == r'\' && i + 1 < line.length) {
      i += 2;
      continue;
    }
    if (isDouble) {
      if (line[i] == r'$' && i + 1 < line.length && line[i + 1] == r'$') {
        return i;
      }
    } else if (line[i] == r'$') {
      final prev = line[i - 1];
      final nextIsDigit =
          i + 1 < line.length && RegExp(r'[0-9]').hasMatch(line[i + 1]);
      if (!_isInlineMathBlank(prev) && !nextIsDigit) {
        return i;
      }
    }
    i += 1;
  }
  return -1;
}

TextDecoration? _combineDecorations({
  required bool strikethrough,
  required bool underline,
}) {
  if (strikethrough && underline) {
    return TextDecoration.combine(
      const <TextDecoration>[
        TextDecoration.lineThrough,
        TextDecoration.underline,
      ],
    );
  }
  if (strikethrough) return TextDecoration.lineThrough;
  if (underline) return TextDecoration.underline;
  return null;
}

Size _measureBlocks(
  List<MdBlock> blocks, {
  required double safeMaxW,
  required TextStyle baseStyle,
  required TextStyle codeStyle,
  required TextAlign textAlign,
}) {
  var maxWidth = 0.0;
  var totalHeight = 0.0;
  final baseFontSize = baseStyle.fontSize ?? 13.5;

  for (var i = 0; i < blocks.length; i++) {
    final block = blocks[i];
    if (i > 0) {
      totalHeight += (block.hasTopGap || block.type == MdBlockType.heading)
          ? _kParagraphGap
          : _kBlockGap;
    }

    if (block.type == MdBlockType.divider) {
      maxWidth = math.max(maxWidth, 64.0);
      totalHeight += _kDividerHeight;
      continue;
    }

    if (block.type == MdBlockType.mathBlock) {
      final expr = block.segments.isNotEmpty ? block.segments.first.text : '';
      final sz = measureMathFormula(
        expr,
        baseStyle: baseStyle,
        displayMode: true,
      );
      maxWidth = math.max(maxWidth, math.min(safeMaxW, sz.width + 16.0));
      totalHeight += sz.height + 14.0;
      continue;
    }

    if (block.type == MdBlockType.codeBlock) {
      final availW = math.max(20.0, safeMaxW - _kCodePadH * 2);
      final tp = TextPainter(
        text: TextSpan(text: block.codeLines.join('\n'), style: codeStyle),
        textDirection: TextDirection.ltr,
        textAlign: textAlign,
      )..layout(maxWidth: availW);
      final langBarH = block.language != null ? _kCodeLangHeaderHeight : 0.0;
      maxWidth = math.max(maxWidth, tp.width + _kCodePadH * 2);
      totalHeight += tp.height + _kCodePadV * 2 + langBarH;
      tp.dispose();
      continue;
    }

    if (block.type == MdBlockType.quote) {
      final innerMaxW = math.max(20.0, safeMaxW - _kQuoteIndent);
      final innerSize = block.children.isNotEmpty
          ? _measureBlocks(
              block.children,
              safeMaxW: innerMaxW,
              baseStyle: baseStyle.copyWith(fontStyle: FontStyle.italic),
              codeStyle: codeStyle,
              textAlign: textAlign,
            )
          : () {
              final tp = TextPainter(
                text: _buildInlineSpan(
                  block.segments,
                  baseStyle: baseStyle.copyWith(fontStyle: FontStyle.italic),
                  accentColor: Colors.blue,
                  isInverted: false,
                ),
                textDirection: TextDirection.ltr,
                textAlign: textAlign,
              )..layout(maxWidth: innerMaxW);
              final s = Size(tp.width, tp.height);
              tp.dispose();
              return s;
            }();
      maxWidth = math.max(maxWidth, innerSize.width + _kQuoteIndent);
      totalHeight += innerSize.height + _kQuotePadV * 2;
      continue;
    }

    if (block.type == MdBlockType.table) {
      final colCount = block.tableHeaders.length;
      if (colCount == 0) continue;
      final colWidths = List<double>.filled(colCount, _kTableMinCellWidth);
      double measureCellHeight(
        List<MdInlineSegment> segs,
        double maxCellW,
        bool isHeader,
      ) {
        final effectiveCellStyle = isHeader
            ? baseStyle.copyWith(fontWeight: FontWeight.w700)
            : baseStyle;
        final tp = TextPainter(
          text: _buildInlineSpan(
            segs,
            baseStyle: effectiveCellStyle,
            accentColor: Colors.blue,
            isInverted: false,
          ),
          textDirection: TextDirection.ltr,
        )
          ..setPlaceholderDimensions(
            _buildPlaceholderDimensions(segs, effectiveCellStyle),
          )
          ..layout(maxWidth: math.max(20.0, maxCellW));
        final h = tp.height;
        tp.dispose();
        return h;
      }

      for (var c = 0; c < colCount; c++) {
        final headerStyle = baseStyle.copyWith(fontWeight: FontWeight.w700);
        final tp = TextPainter(
          text: _buildInlineSpan(
            block.tableHeaders[c],
            baseStyle: headerStyle,
            accentColor: Colors.blue,
            isInverted: false,
          ),
          textDirection: TextDirection.ltr,
        )
          ..setPlaceholderDimensions(
            _buildPlaceholderDimensions(block.tableHeaders[c], headerStyle),
          )
          ..layout(maxWidth: _kTableMaxCellWidth - _kTableCellPadH * 2);
        colWidths[c] = math.max(
          colWidths[c],
          (tp.width + _kTableCellPadH * 2).clamp(
            _kTableMinCellWidth,
            _kTableMaxCellWidth,
          ),
        );
        tp.dispose();
        for (final row in block.tableRows) {
          final cellSegs = c < row.length ? row[c] : const <MdInlineSegment>[];
          final cellTp = TextPainter(
            text: _buildInlineSpan(
              cellSegs,
              baseStyle: baseStyle,
              accentColor: Colors.blue,
              isInverted: false,
            ),
            textDirection: TextDirection.ltr,
          )
            ..setPlaceholderDimensions(
              _buildPlaceholderDimensions(cellSegs, baseStyle),
            )
            ..layout(maxWidth: _kTableMaxCellWidth - _kTableCellPadH * 2);
          colWidths[c] = math.max(
            colWidths[c],
            (cellTp.width + _kTableCellPadH * 2).clamp(
              _kTableMinCellWidth,
              _kTableMaxCellWidth,
            ),
          );
          cellTp.dispose();
        }
      }

      final naturalTableW =
          colWidths.fold<double>(0.0, (sum, w) => sum + w) + 2.0;
      maxWidth = math.max(maxWidth, math.min(safeMaxW, naturalTableW));

      var headerH = 0.0;
      for (var c = 0; c < colCount; c++) {
        headerH = math.max(
          headerH,
          measureCellHeight(
            block.tableHeaders[c],
            colWidths[c] - _kTableCellPadH * 2,
            true,
          ),
        );
      }
      var tableH = headerH + _kTableCellPadV * 2;
      for (final row in block.tableRows) {
        var rowH = 0.0;
        for (var c = 0; c < colCount; c++) {
          rowH = math.max(
            rowH,
            measureCellHeight(
              c < row.length ? row[c] : const <MdInlineSegment>[],
              colWidths[c] - _kTableCellPadH * 2,
              false,
            ),
          );
        }
        tableH += rowH + _kTableCellPadV * 2;
      }
      totalHeight += tableH + 2.0;
      continue;
    }

    final indent = switch (block.type) {
      MdBlockType.ordered =>
        _orderedMarkerWidth(block.marker ?? '1.', baseFontSize) +
            block.level * _kNestedListStep,
      MdBlockType.bullet || MdBlockType.task =>
        _kListIndent + block.level * _kNestedListStep,
      _ => 0.0,
    };
    final style = block.type == MdBlockType.heading
        ? _headingStyleFor(baseStyle, block.level)
        : baseStyle;

    final availW = math.max(20.0, safeMaxW - indent);
    final span = _buildInlineSpan(
      block.segments,
      baseStyle: style,
      accentColor: Colors.blue,
      isInverted: false,
      forceStrikethrough: block.type == MdBlockType.task && block.checked == true,
    );
    final tp = TextPainter(
      text: span,
      textDirection: TextDirection.ltr,
      textAlign: textAlign,
    )
      ..setPlaceholderDimensions(
        _buildPlaceholderDimensions(block.segments, style),
      )
      ..layout(maxWidth: availW);

    maxWidth = math.max(maxWidth, tp.width + indent);
    totalHeight += math.max(
      tp.height,
      block.type == MdBlockType.task ? 16.0 : 0.0,
    );
    tp.dispose();
  }

  return Size(maxWidth, totalHeight);
}

/// 精确测量 Markdown 节点正文在给定最大宽度下的宽高（与 `MarkdownNodeContent` 严格同源）。
Size measureNodeMarkdown(
  String source, {
  required double maxTextWidth,
  required double baseFontSize,
  required FontWeight baseWeight,
  String? fontFamily,
  List<String>? fontFamilyFallback,
  TextAlign textAlign = TextAlign.left,
}) {
  final blocks = parseNodeMarkdown(source);
  final baseStyle = TextStyle(
    fontSize: baseFontSize,
    fontWeight: baseWeight,
    height: 1.35,
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
  );
  final codeStyle = TextStyle(
    fontSize: math.max(10.5, baseFontSize - 1.5),
    fontWeight: FontWeight.w400,
    height: 1.35,
    fontFamily: _kMonoFallback.first,
    fontFamilyFallback: _kMonoFallback,
  );

  final safeMaxW = math.max(24.0, maxTextWidth);
  final measured = _measureBlocks(
    blocks,
    safeMaxW: safeMaxW,
    baseStyle: baseStyle,
    codeStyle: codeStyle,
    textAlign: textAlign,
  );

  return Size(
    math.min(safeMaxW, math.max(32.0, measured.width.ceilToDouble())),
    measured.height.ceilToDouble() + _kHeightSafetyBuffer,
  );
}

/// 计算节点内嵌展开 Markdown 备注容器所需的额外总高度（含顶部间距、内边距与边框，并封顶避免超长备注撑爆画布）。
Size measureNodeInlineNoteBox(
  String noteSource, {
  required double maxContainerWidth,
  String? fontFamily,
  List<String>? fontFamilyFallback,
}) {
  final trimmed = noteSource.trim();
  if (trimmed.isEmpty) return Size.zero;
  final safeContainerW = math.max(80.0, maxContainerWidth);
  final maxTextW = math.max(
    48.0,
    safeContainerW - kNodeInlineNotePadH * 2 - kNodeInlineNoteBorderChrome,
  );
  final measured = measureNodeMarkdown(
    trimmed,
    maxTextWidth: maxTextW,
    baseFontSize: kNodeInlineNoteFontSize,
    baseWeight: FontWeight.w400,
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamilyFallback,
    textAlign: TextAlign.left,
  );
  final contentHeight = math.min(measured.height, kNodeInlineNoteMaxHeight);
  final boxWidth = math.min(
    safeContainerW,
    measured.width + kNodeInlineNotePadH * 2 + kNodeInlineNoteBorderChrome,
  );
  final totalHeight = kNodeInlineNoteTopGap +
      contentHeight +
      kNodeInlineNotePadV * 2 +
      kNodeInlineNoteBorderChrome;
  return Size(boxWidth, totalHeight);
}

/// 节点内嵌 Markdown 富文本渲染组件（全站统一解析与排版内核）。
class MarkdownNodeContent extends StatefulWidget {
  const MarkdownNodeContent({
    super.key,
    required this.source,
    required this.baseStyle,
    required this.accentColor,
    this.isInverted = false,
    this.surfaceColor,
    this.isDarkFill,
    this.textAlign = TextAlign.left,
    this.selectable = false,
    this.onTapLink,
  });

  final String source;
  final TextStyle baseStyle;
  final Color accentColor;
  final bool isInverted;
  final Color? surfaceColor;
  final bool? isDarkFill;
  final TextAlign textAlign;
  final bool selectable;
  final ValueChanged<String>? onTapLink;

  @override
  State<MarkdownNodeContent> createState() => _MarkdownNodeContentState();
}

class _MarkdownNodeContentState extends State<MarkdownNodeContent> {
  final List<TapGestureRecognizer> _recognizers = <TapGestureRecognizer>[];

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  GestureRecognizer? _makeLinkRecognizer(String url) {
    final handler = widget.onTapLink;
    if (handler == null) return null;
    final rec = TapGestureRecognizer()..onTap = () => handler(url);
    _recognizers.add(rec);
    return rec;
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _disposeRecognizers();
    final blocks = parseNodeMarkdown(widget.source);
    final effectiveBase = widget.baseStyle.copyWith(height: 1.35);

    // 非可选中模式下的单行纯文本快速路径，保持最佳画布性能与 find.text() 兼容
    if (!widget.selectable &&
        blocks.length == 1 &&
        blocks.first.type == MdBlockType.paragraph &&
        blocks.first.segments.length == 1) {
      final seg = blocks.first.segments.first;
      if (!seg.bold &&
          !seg.italic &&
          !seg.strikethrough &&
          !seg.underline &&
          !seg.code &&
          !seg.highlight &&
          !seg.math &&
          !seg.isImage &&
          seg.linkUrl == null) {
        return SizedBox(
          width: widget.textAlign == TextAlign.left ? null : double.infinity,
          child: Text(
            seg.text,
            style: effectiveBase,
            textAlign: widget.textAlign,
          ),
        );
      }
    }

    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final resolvedInk =
        effectiveBase.color ?? (isDark ? Colors.white : ExMindContrast.darkInk);
    final surfaceColor = widget.surfaceColor;
    final fillIsDark = widget.isDarkFill ??
        (surfaceColor != null
            ? ExMindContrast.isDarkFill(
                resolvedInk: resolvedInk,
                background: surfaceColor,
              )
            : (widget.isInverted
                ? resolvedInk.computeLuminance() > 0.5
                : isDark));
    final muted = widget.isInverted
        ? (surfaceColor != null
            ? ExMindContrast.resolveMutedInk(
                resolvedInk,
                surfaceColor,
                alpha: 0.85,
              )
            : resolvedInk.withValues(alpha: 0.85))
        : (surfaceColor != null
            ? ExMindContrast.onBackdrop(
                scheme.onSurfaceVariant,
                surfaceColor,
              )
            : scheme.onSurfaceVariant);
    final codeBg = widget.isInverted
        ? (fillIsDark
            ? Colors.black.withValues(alpha: 0.24)
            : Colors.black.withValues(alpha: 0.06))
        : (isDark
            ? scheme.surfaceContainerHighest.withValues(alpha: 0.82)
            : scheme.surfaceContainerHighest.withValues(alpha: 0.65));
    final quoteBarColor = widget.isInverted
        ? resolvedInk.withValues(alpha: 0.72)
        : widget.accentColor.withValues(alpha: 0.85);
    final quoteBgColor = widget.isInverted
        ? (fillIsDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.05))
        : widget.accentColor.withValues(alpha: isDark ? 0.08 : 0.05);

    final column = _buildBlockColumn(
      blocks,
      effectiveBase: effectiveBase,
      resolvedInk: resolvedInk,
      fillIsDark: fillIsDark,
      surfaceColor: surfaceColor,
      scheme: scheme,
      muted: muted,
      codeBg: codeBg,
      quoteBarColor: quoteBarColor,
      quoteBgColor: quoteBgColor,
    );
    if (widget.selectable) {
      return SelectionArea(child: column);
    }
    return column;
  }

  Widget _buildBlockColumn(
    List<MdBlock> blocks, {
    required TextStyle effectiveBase,
    required Color resolvedInk,
    required bool fillIsDark,
    required Color? surfaceColor,
    required ColorScheme scheme,
    required Color muted,
    required Color codeBg,
    required Color quoteBarColor,
    required Color quoteBgColor,
  }) {
    final crossAlign = switch (widget.textAlign) {
      TextAlign.center => CrossAxisAlignment.center,
      TextAlign.right => CrossAxisAlignment.end,
      _ => CrossAxisAlignment.start,
    };

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: crossAlign,
      children: [
        for (var i = 0; i < blocks.length; i++) ...[
          if (i > 0)
            SizedBox(
              height:
                  (blocks[i].hasTopGap || blocks[i].type == MdBlockType.heading)
                      ? _kParagraphGap
                      : _kBlockGap,
            ),
          _buildBlock(
            blocks[i],
            effectiveBase: effectiveBase,
            resolvedInk: resolvedInk,
            fillIsDark: fillIsDark,
            surfaceColor: surfaceColor,
            scheme: scheme,
            muted: muted,
            codeBg: codeBg,
            quoteBarColor: quoteBarColor,
            quoteBgColor: quoteBgColor,
          ),
        ],
      ],
    );
  }

  Widget _buildBlock(
    MdBlock block, {
    required TextStyle effectiveBase,
    required Color resolvedInk,
    required bool fillIsDark,
    required Color? surfaceColor,
    required ColorScheme scheme,
    required Color muted,
    required Color codeBg,
    required Color quoteBarColor,
    required Color quoteBgColor,
  }) {
    final linkFactory = widget.onTapLink != null ? _makeLinkRecognizer : null;
    final isDark = scheme.brightness == Brightness.dark;

    switch (block.type) {
      case MdBlockType.heading:
        return Text.rich(
          _buildInlineSpan(
            block.segments,
            baseStyle: _headingStyleFor(effectiveBase, block.level),
            accentColor: widget.accentColor,
            isInverted: widget.isInverted,
            fillIsDark: fillIsDark,
            surfaceColor: surfaceColor,
            scheme: scheme,
            linkRecognizerFactory: linkFactory,
          ),
          textAlign: widget.textAlign,
        );

      case MdBlockType.paragraph:
        return Text.rich(
          _buildInlineSpan(
            block.segments,
            baseStyle: effectiveBase,
            accentColor: widget.accentColor,
            isInverted: widget.isInverted,
            fillIsDark: fillIsDark,
            surfaceColor: surfaceColor,
            scheme: scheme,
            linkRecognizerFactory: linkFactory,
          ),
          textAlign: widget.textAlign,
        );

      case MdBlockType.quote:
        return Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: quoteBgColor,
            borderRadius: BorderRadius.circular(6),
            border: Border(
              left: BorderSide(
                color: quoteBarColor,
                width: _kQuoteBorderWidth,
              ),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(
            _kQuotePadLeft,
            _kQuotePadV,
            _kQuotePadRight,
            _kQuotePadV,
          ),
          child: block.children.isNotEmpty
              ? _buildBlockColumn(
                  block.children,
                  effectiveBase: effectiveBase.copyWith(
                    color: muted,
                    fontStyle: FontStyle.italic,
                  ),
                  resolvedInk: resolvedInk,
                  fillIsDark: fillIsDark,
                  surfaceColor: surfaceColor,
                  scheme: scheme,
                  muted: muted,
                  codeBg: codeBg,
                  quoteBarColor: quoteBarColor,
                  quoteBgColor: quoteBgColor,
                )
              : Text.rich(
                  _buildInlineSpan(
                    block.segments,
                    baseStyle: effectiveBase.copyWith(
                      color: muted,
                      fontStyle: FontStyle.italic,
                    ),
                    accentColor: widget.accentColor,
                    isInverted: widget.isInverted,
                    fillIsDark: fillIsDark,
                    surfaceColor: surfaceColor,
                    scheme: scheme,
                    linkRecognizerFactory: linkFactory,
                  ),
                  textAlign: widget.textAlign,
                ),
        );

      case MdBlockType.divider:
        return SizedBox(
          height: _kDividerHeight,
          width: double.infinity,
          child: Center(
            child: Container(
              height: 1,
              color: muted.withValues(alpha: widget.isInverted ? 0.36 : 0.28),
            ),
          ),
        );

      case MdBlockType.mathBlock:
        final expr = block.segments.isNotEmpty ? block.segments.first.text : '';
        final boxBg = widget.isInverted
            ? (fillIsDark
                ? Colors.black.withValues(alpha: 0.16)
                : Colors.black.withValues(alpha: 0.05))
            : (isDark
                ? scheme.surfaceContainerHighest.withValues(alpha: 0.45)
                : scheme.surfaceContainerHighest.withValues(alpha: 0.35));
        final boxBorder = widget.isInverted
            ? resolvedInk.withValues(alpha: 0.18)
            : scheme.outlineVariant.withValues(alpha: isDark ? 0.42 : 0.35);
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: boxBg,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: boxBorder, width: 0.8),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 0),
              child: Center(
                child: MathFormulaWidget(
                  source: expr,
                  baseStyle: effectiveBase,
                  displayMode: true,
                ),
              ),
            ),
          ),
        );

      case MdBlockType.bullet:
        final bulletColor = widget.isInverted
            ? resolvedInk
            : (surfaceColor != null
                ? ExMindContrast.onBackdrop(
                    widget.accentColor,
                    surfaceColor,
                  )
                : widget.accentColor);
        return Padding(
          padding: EdgeInsets.only(left: block.level * _kNestedListStep),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: _kListIndent,
                child: Text(
                  block.level > 0 ? '◦' : '•',
                  style: effectiveBase.copyWith(
                    color: bulletColor,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Expanded(
                child: Text.rich(
                  _buildInlineSpan(
                    block.segments,
                    baseStyle: effectiveBase,
                    accentColor: widget.accentColor,
                    isInverted: widget.isInverted,
                    fillIsDark: fillIsDark,
                    surfaceColor: surfaceColor,
                    scheme: scheme,
                    linkRecognizerFactory: linkFactory,
                  ),
                  textAlign: widget.textAlign,
                ),
              ),
            ],
          ),
        );

      case MdBlockType.ordered:
        final marker = block.marker ?? '1.';
        final baseFontSize = effectiveBase.fontSize ?? 13.5;
        final markerW = _orderedMarkerWidth(marker, baseFontSize);
        return Padding(
          padding: EdgeInsets.only(left: block.level * _kNestedListStep),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: markerW,
                child: Text(
                  marker,
                  maxLines: 1,
                  softWrap: false,
                  style: effectiveBase.copyWith(
                    color: muted,
                    fontWeight: FontWeight.w600,
                    fontSize: math.max(10.5, baseFontSize - 1),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              Expanded(
                child: Text.rich(
                  _buildInlineSpan(
                    block.segments,
                    baseStyle: effectiveBase,
                    accentColor: widget.accentColor,
                    isInverted: widget.isInverted,
                    fillIsDark: fillIsDark,
                    surfaceColor: surfaceColor,
                    scheme: scheme,
                    linkRecognizerFactory: linkFactory,
                  ),
                  textAlign: widget.textAlign,
                ),
              ),
            ],
          ),
        );

      case MdBlockType.task:
        final isChecked = block.checked == true;
        return Padding(
          padding: EdgeInsets.only(left: block.level * _kNestedListStep),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: _kListIndent,
                height: 16,
                child: Center(
                  child: AetherIcon(
                    isChecked
                        ? AetherIcons.checkBox
                        : AetherIcons.checkBoxOutlineBlank,
                    size: 13.5,
                    color: widget.isInverted
                        ? resolvedInk
                        : (isChecked ? widget.accentColor : muted),
                  ),
                ),
              ),
              Expanded(
                child: Text.rich(
                  _buildInlineSpan(
                    block.segments,
                    baseStyle: effectiveBase.copyWith(
                      color: isChecked ? muted : effectiveBase.color,
                    ),
                    accentColor: widget.accentColor,
                    isInverted: widget.isInverted,
                    fillIsDark: fillIsDark,
                    surfaceColor: surfaceColor,
                    scheme: scheme,
                    forceStrikethrough: isChecked,
                    linkRecognizerFactory: linkFactory,
                  ),
                  textAlign: widget.textAlign,
                ),
              ),
            ],
          ),
        );

      case MdBlockType.codeBlock:
        final borderColor = widget.isInverted
            ? resolvedInk.withValues(alpha: 0.22)
            : scheme.outlineVariant.withValues(alpha: isDark ? 0.55 : 0.45);
        final codeEffectiveBg = surfaceColor != null
            ? AetherColorMath.composite(codeBg, surfaceColor)
            : null;
        final codeTextColor = codeEffectiveBg != null
            ? ExMindContrast.resolveMutedInk(
                resolvedInk,
                codeEffectiveBg,
                alpha: 1.0,
              )
            : effectiveBase.color;
        final codeStyle = effectiveBase.copyWith(
          color: codeTextColor,
          fontSize: math.max(10.5, (effectiveBase.fontSize ?? 13.5) - 1.5),
          fontWeight: FontWeight.w400,
          fontFamily: _kMonoFallback.first,
          fontFamilyFallback: _kMonoFallback,
        );
        final headerBg = widget.isInverted
            ? (fillIsDark
                ? Colors.black.withValues(alpha: 0.14)
                : Colors.black.withValues(alpha: 0.05))
            : scheme.onSurface.withValues(alpha: 0.05);
        final headerTextColor = codeEffectiveBg != null
            ? ExMindContrast.resolveMutedInk(
                resolvedInk,
                AetherColorMath.composite(headerBg, codeEffectiveBg),
                alpha: 0.85,
              )
            : muted;
        return Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: codeBg,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: borderColor, width: 0.8),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (block.language != null)
                Container(
                  height: _kCodeLangHeaderHeight,
                  padding: const EdgeInsets.symmetric(horizontal: _kCodePadH),
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(
                    color: headerBg,
                    border: Border(
                      bottom: BorderSide(color: borderColor, width: 0.6),
                    ),
                  ),
                  child: Text(
                    block.language!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      fontFamily: _kMonoFallback.first,
                      fontFamilyFallback: _kMonoFallback,
                      color: headerTextColor,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: _kCodePadH,
                  vertical: _kCodePadV,
                ),
                child: Text(
                  block.codeLines.join('\n'),
                  style: codeStyle,
                  textAlign: widget.textAlign,
                ),
              ),
            ],
          ),
        );

      case MdBlockType.table:
        final colCount = block.tableHeaders.length;
        if (colCount == 0) return const SizedBox.shrink();
        final borderColor = widget.isInverted
            ? resolvedInk.withValues(alpha: 0.26)
            : scheme.outlineVariant.withValues(alpha: isDark ? 0.6 : 0.55);
        final headerBg = widget.isInverted
            ? (fillIsDark
                ? Colors.white.withValues(alpha: 0.14)
                : Colors.black.withValues(alpha: 0.07))
            : scheme.onSurface.withValues(alpha: isDark ? 0.08 : 0.055);
        final stripeBg = widget.isInverted
            ? (fillIsDark
                ? Colors.white.withValues(alpha: 0.05)
                : Colors.black.withValues(alpha: 0.03))
            : scheme.onSurface.withValues(alpha: isDark ? 0.03 : 0.02);

        Alignment alignFor(TextAlign ta) => switch (ta) {
              TextAlign.center => Alignment.center,
              TextAlign.right => Alignment.centerRight,
              _ => Alignment.centerLeft,
            };

        Widget buildCell(
          List<MdInlineSegment> segs,
          int colIdx, {
          required bool isHeader,
        }) {
          final ta = colIdx < block.tableAlignments.length
              ? block.tableAlignments[colIdx]
              : TextAlign.left;
          return ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: _kTableMinCellWidth,
              maxWidth: _kTableMaxCellWidth,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: _kTableCellPadH,
                vertical: _kTableCellPadV,
              ),
              child: Align(
                alignment: alignFor(ta),
                child: Text.rich(
                  _buildInlineSpan(
                    segs,
                    baseStyle: isHeader
                        ? effectiveBase.copyWith(fontWeight: FontWeight.w700)
                        : effectiveBase,
                    accentColor: widget.accentColor,
                    isInverted: widget.isInverted,
                    fillIsDark: fillIsDark,
                    surfaceColor: surfaceColor,
                    scheme: scheme,
                    linkRecognizerFactory: linkFactory,
                  ),
                  textAlign: ta,
                ),
              ),
            ),
          );
        }

        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: borderColor, width: 0.8),
          ),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Table(
              defaultColumnWidth: const IntrinsicColumnWidth(),
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              border: TableBorder.symmetric(
                inside: BorderSide(color: borderColor, width: 0.6),
              ),
              children: [
                TableRow(
                  decoration: BoxDecoration(color: headerBg),
                  children: [
                    for (var c = 0; c < colCount; c++)
                      buildCell(block.tableHeaders[c], c, isHeader: true),
                  ],
                ),
                for (var r = 0; r < block.tableRows.length; r++)
                  TableRow(
                    decoration:
                        r.isOdd ? BoxDecoration(color: stripeBg) : null,
                    children: [
                      for (var c = 0; c < colCount; c++)
                        buildCell(
                          c < block.tableRows[r].length
                              ? block.tableRows[r][c]
                              : const <MdInlineSegment>[],
                          c,
                          isHeader: false,
                        ),
                    ],
                  ),
              ],
            ),
          ),
        );
    }
  }
}
