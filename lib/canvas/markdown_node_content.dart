import 'dart:math' as math;

import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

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
    this.linkUrl,
  });

  final String text;
  final bool bold;
  final bool italic;
  final bool strikethrough;
  final bool underline;
  final bool code;
  final bool highlight;
  final String? linkUrl;
}

enum MdBlockType {
  heading,
  paragraph,
  bullet,
  ordered,
  task,
  quote,
  codeBlock,
  divider,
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
  });

  final MdBlockType type;
  final int level;
  final String? marker;
  final bool? checked;
  final List<MdInlineSegment> segments;
  final List<String> codeLines;
  final String? language;
}

const double _kBlockGap = 4.0;
const double _kCodePadH = 8.0;
const double _kCodePadV = 6.0;
const double _kQuoteIndent = 10.0;
const double _kListIndent = 16.0;
const double _kNestedListStep = 12.0;
const double _kDividerHeight = 9.0;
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

final RegExp _kHeadingPattern = RegExp(r'^(#{1,6})\s+(.*)$');
final RegExp _kDividerPattern = RegExp(r'^(?:---+|\*\*\*+|___+)$');
final RegExp _kTaskPattern = RegExp(r'^[-*+]\s+\[([ xX])\]\s*(.*)$');
final RegExp _kBulletPattern = RegExp(r'^[-*+]\s+(.*)$');
final RegExp _kOrderedPattern = RegExp(r'^(\d+\.)\s+(.*)$');
final RegExp _kBlockPrefixPattern = RegExp(
  r'^(#{1,6}\s+|>\s?|[-*+]\s+\[[ xX]\]\s*|[-*+]\s+|\d+\.\s+)',
);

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
  final normalized = source.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final lines = normalized.split('\n');
  final blocks = <MdBlock>[];

  var i = 0;
  while (i < lines.length) {
    final line = lines[i];

    // 围栏代码块
    final trimmed = line.trimLeft();
    if (trimmed.startsWith('```')) {
      final lang = trimmed.substring(3).trim();
      final codeLines = <String>[];
      i += 1;
      while (i < lines.length && !lines[i].trimLeft().startsWith('```')) {
        codeLines.add(lines[i]);
        i += 1;
      }
      if (i < lines.length) i += 1;
      blocks.add(
        MdBlock(
          type: MdBlockType.codeBlock,
          codeLines: codeLines.isEmpty ? const <String>[''] : codeLines,
          language: lang.isEmpty ? null : lang,
        ),
      );
      continue;
    }

    if (line.trim().isEmpty) {
      i += 1;
      continue;
    }

    if (_kDividerPattern.hasMatch(line.trim())) {
      blocks.add(const MdBlock(type: MdBlockType.divider));
      i += 1;
      continue;
    }

    final headingMatch = _kHeadingPattern.firstMatch(trimmed);
    if (headingMatch != null) {
      blocks.add(
        MdBlock(
          type: MdBlockType.heading,
          level: headingMatch.group(1)!.length,
          segments: parseInlineMarkdown(headingMatch.group(2)!),
        ),
      );
      i += 1;
      continue;
    }

    if (trimmed.startsWith('>')) {
      final content = trimmed.length > 1 && trimmed[1] == ' '
          ? trimmed.substring(2)
          : trimmed.substring(1);
      blocks.add(
        MdBlock(
          type: MdBlockType.quote,
          segments: parseInlineMarkdown(content),
        ),
      );
      i += 1;
      continue;
    }

    final leadingSpaces = line.length - trimmed.length;
    final listLevel = (leadingSpaces ~/ 2).clamp(0, 3);

    final taskMatch = _kTaskPattern.firstMatch(trimmed);
    if (taskMatch != null) {
      blocks.add(
        MdBlock(
          type: MdBlockType.task,
          level: listLevel,
          checked: taskMatch.group(1)!.toLowerCase() == 'x',
          segments: parseInlineMarkdown(taskMatch.group(2)!),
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
        ),
      );
      i += 1;
      continue;
    }

    blocks.add(
      MdBlock(
        type: MdBlockType.paragraph,
        segments: parseInlineMarkdown(line),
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

/// 单遍扫描行内 Markdown 语法：`code`、**粗体**、__粗体__、*斜体*、_斜体_、
/// ~~删除线~~、<u>下划线</u>、==高亮==、[链接](url)。支持常见嵌套（如 ***粗斜*** 或 <u>**字**</u>）。
List<MdInlineSegment> parseInlineMarkdown(String line) {
  return _parseInlineWithFlags(line);
}

List<MdInlineSegment> _parseInlineWithFlags(
  String line, {
  bool bold = false,
  bool italic = false,
  bool strikethrough = false,
  bool underline = false,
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
        ),
      );
      buffer.clear();
    }
  }

  var i = 0;
  while (i < line.length) {
    // <u>...</u> 下划线
    if (line.startsWith('<u>', i)) {
      final end = line.indexOf('</u>', i + 3);
      if (end > i + 3) {
        flushPlain();
        segments.addAll(
          _parseInlineWithFlags(
            line.substring(i + 3, end),
            bold: bold,
            italic: italic,
            strikethrough: strikethrough,
            underline: true,
          ),
        );
        i = end + 4;
        continue;
      }
    }

    // 行内代码 `...`
    if (line[i] == '`') {
      final end = line.indexOf('`', i + 1);
      if (end > i + 1) {
        flushPlain();
        segments.add(
          MdInlineSegment(
            text: line.substring(i + 1, end),
            bold: bold,
            italic: italic,
            strikethrough: strikethrough,
            underline: underline,
            code: true,
          ),
        );
        i = end + 1;
        continue;
      }
    }

    // 链接 [label](url)
    if (line[i] == '[') {
      final closeBracket = line.indexOf(']', i + 1);
      if (closeBracket > i + 1 &&
          closeBracket + 1 < line.length &&
          line[closeBracket + 1] == '(') {
        final closeParen = line.indexOf(')', closeBracket + 2);
        if (closeParen > closeBracket + 2) {
          flushPlain();
          segments.add(
            MdInlineSegment(
              text: line.substring(i + 1, closeBracket),
              bold: bold,
              italic: italic,
              strikethrough: strikethrough,
              underline: underline,
              linkUrl: line.substring(closeBracket + 2, closeParen),
            ),
          );
          i = closeParen + 1;
          continue;
        }
      }
    }

    // 三字符 ***粗斜体***
    if (line.startsWith('***', i)) {
      final end = line.indexOf('***', i + 3);
      if (end > i + 3) {
        flushPlain();
        segments.addAll(
          _parseInlineWithFlags(
            line.substring(i + 3, end),
            bold: true,
            italic: true,
            strikethrough: strikethrough,
            underline: underline,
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
        final end = line.indexOf(pair, i + 2);
        if (end > i + 2) {
          flushPlain();
          final inner = line.substring(i + 2, end);
          if (pair == '==') {
            segments.add(
              MdInlineSegment(
                text: inner,
                bold: bold,
                italic: italic,
                strikethrough: strikethrough,
                underline: underline,
                highlight: true,
              ),
            );
          } else {
            segments.addAll(
              _parseInlineWithFlags(
                inner,
                bold: bold || pair == '**' || pair == '__',
                italic: italic,
                strikethrough: strikethrough || pair == '~~',
                underline: underline,
              ),
            );
          }
          i = end + 2;
          continue;
        }
      }
    }

    // 单字符斜体：*斜体* / _斜体_
    if (line[i] == '*' || line[i] == '_') {
      final delim = line[i];
      final end = line.indexOf(delim, i + 1);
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
            ),
          );
          i = end + 1;
          continue;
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
      ),
    ];
  }
  return segments;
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
    1 => 1.28,
    2 => 1.15,
    _ => 1.06,
  };
  return base.copyWith(
    fontSize: (base.fontSize ?? 13.5) * factor,
    fontWeight: FontWeight.w700,
    height: 1.28,
  );
}

TextSpan _buildInlineSpan(
  List<MdInlineSegment> segments, {
  required TextStyle baseStyle,
  required Color accentColor,
  required bool isInverted,
  bool forceStrikethrough = false,
}) {
  final baseFontSize = baseStyle.fontSize ?? 13.5;
  final codeBg = isInverted
      ? Colors.white.withValues(alpha: 0.22)
      : accentColor.withValues(alpha: 0.11);
  final highlightBg = isInverted
      ? const Color(0xFFFDE047).withValues(alpha: 0.42)
      : const Color(0xFFFEF08A).withValues(alpha: 0.78);
  final linkColor = isInverted ? Colors.white : accentColor;

  return TextSpan(
    style: baseStyle,
    children: [
      for (final seg in segments)
        TextSpan(
          text: seg.text,
          style: baseStyle.copyWith(
            fontWeight: seg.bold ? FontWeight.w700 : baseStyle.fontWeight,
            fontStyle: seg.italic ? FontStyle.italic : baseStyle.fontStyle,
            fontFamily: seg.code ? _kMonoFallback.first : baseStyle.fontFamily,
            fontFamilyFallback:
                seg.code ? _kMonoFallback : baseStyle.fontFamilyFallback,
            fontSize: seg.code
                ? math.max(10.5, baseFontSize - 1.2)
                : baseStyle.fontSize,
            color: seg.linkUrl != null ? linkColor : baseStyle.color,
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
  var maxWidth = 0.0;
  var totalHeight = 0.0;

  for (var i = 0; i < blocks.length; i++) {
    final block = blocks[i];
    if (i > 0) totalHeight += _kBlockGap;

    if (block.type == MdBlockType.divider) {
      maxWidth = math.max(maxWidth, 64.0);
      totalHeight += _kDividerHeight;
      continue;
    }

    if (block.type == MdBlockType.codeBlock) {
      final availW = math.max(20.0, safeMaxW - _kCodePadH * 2);
      final tp = TextPainter(
        text: TextSpan(text: block.codeLines.join('\n'), style: codeStyle),
        textDirection: TextDirection.ltr,
        textAlign: textAlign,
      )..layout(maxWidth: availW);
      maxWidth = math.max(maxWidth, tp.width + _kCodePadH * 2);
      totalHeight += tp.height + _kCodePadV * 2;
      tp.dispose();
      continue;
    }

    final indent = switch (block.type) {
      MdBlockType.quote => _kQuoteIndent,
      MdBlockType.bullet || MdBlockType.ordered || MdBlockType.task =>
        _kListIndent + block.level * _kNestedListStep,
      _ => 0.0,
    };
    final style = block.type == MdBlockType.heading
        ? _headingStyleFor(baseStyle, block.level)
        : (block.type == MdBlockType.quote
            ? baseStyle.copyWith(fontStyle: FontStyle.italic)
            : baseStyle);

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
    )..layout(maxWidth: availW);

    maxWidth = math.max(maxWidth, tp.width + indent);
    totalHeight += math.max(
      tp.height,
      block.type == MdBlockType.task ? 16.0 : 0.0,
    );
    tp.dispose();
  }

  return Size(
    math.min(safeMaxW, math.max(32.0, maxWidth.ceilToDouble())),
    totalHeight.ceilToDouble() + _kHeightSafetyBuffer,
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

/// 节点内嵌 Markdown 富文本渲染组件。
class MarkdownNodeContent extends StatelessWidget {
  const MarkdownNodeContent({
    super.key,
    required this.source,
    required this.baseStyle,
    required this.accentColor,
    this.isInverted = false,
    this.textAlign = TextAlign.left,
  });

  final String source;
  final TextStyle baseStyle;
  final Color accentColor;
  final bool isInverted;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) {
    final blocks = parseNodeMarkdown(source);
    final effectiveBase = baseStyle.copyWith(height: 1.35);

    // 单行纯文本快速路径，保持最佳渲染性能与 find.text() 兼容
    if (blocks.length == 1 &&
        blocks.first.type == MdBlockType.paragraph &&
        blocks.first.segments.length == 1) {
      final seg = blocks.first.segments.first;
      if (!seg.bold &&
          !seg.italic &&
          !seg.strikethrough &&
          !seg.underline &&
          !seg.code &&
          !seg.highlight &&
          seg.linkUrl == null) {
        return SizedBox(
          width: textAlign == TextAlign.left ? null : double.infinity,
          child: Text(
            seg.text,
            style: effectiveBase,
            textAlign: textAlign,
          ),
        );
      }
    }

    final scheme = Theme.of(context).colorScheme;
    final muted = isInverted
        ? Colors.white.withValues(alpha: 0.85)
        : scheme.onSurfaceVariant;
    final codeBg = isInverted
        ? Colors.black.withValues(alpha: 0.24)
        : scheme.surfaceContainerHighest.withValues(alpha: 0.72);
    final quoteBarColor = isInverted
        ? Colors.white.withValues(alpha: 0.72)
        : accentColor.withValues(alpha: 0.85);

    final crossAlign = switch (textAlign) {
      TextAlign.center => CrossAxisAlignment.center,
      TextAlign.right => CrossAxisAlignment.end,
      _ => CrossAxisAlignment.start,
    };

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: crossAlign,
      children: [
        for (var i = 0; i < blocks.length; i++) ...[
          if (i > 0) const SizedBox(height: _kBlockGap),
          _buildBlock(
            blocks[i],
            effectiveBase: effectiveBase,
            muted: muted,
            codeBg: codeBg,
            quoteBarColor: quoteBarColor,
          ),
        ],
      ],
    );
  }

  Widget _buildBlock(
    MdBlock block, {
    required TextStyle effectiveBase,
    required Color muted,
    required Color codeBg,
    required Color quoteBarColor,
  }) {
    switch (block.type) {
      case MdBlockType.heading:
        return Text.rich(
          _buildInlineSpan(
            block.segments,
            baseStyle: _headingStyleFor(effectiveBase, block.level),
            accentColor: accentColor,
            isInverted: isInverted,
          ),
          textAlign: textAlign,
        );

      case MdBlockType.paragraph:
        return Text.rich(
          _buildInlineSpan(
            block.segments,
            baseStyle: effectiveBase,
            accentColor: accentColor,
            isInverted: isInverted,
          ),
          textAlign: textAlign,
        );

      case MdBlockType.quote:
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                width: 3,
                margin: const EdgeInsets.only(right: 7),
                decoration: BoxDecoration(
                  color: quoteBarColor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Expanded(
                child: Text.rich(
                  _buildInlineSpan(
                    block.segments,
                    baseStyle: effectiveBase.copyWith(
                      color: muted,
                      fontStyle: FontStyle.italic,
                    ),
                    accentColor: accentColor,
                    isInverted: isInverted,
                  ),
                  textAlign: textAlign,
                ),
              ),
            ],
          ),
        );

      case MdBlockType.divider:
        return SizedBox(
          height: _kDividerHeight,
          width: double.infinity,
          child: Center(
            child: Container(
              height: 1,
              color: muted.withValues(alpha: isInverted ? 0.36 : 0.28),
            ),
          ),
        );

      case MdBlockType.bullet:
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
                    color: isInverted ? Colors.white : accentColor,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Expanded(
                child: Text.rich(
                  _buildInlineSpan(
                    block.segments,
                    baseStyle: effectiveBase,
                    accentColor: accentColor,
                    isInverted: isInverted,
                  ),
                  textAlign: textAlign,
                ),
              ),
            ],
          ),
        );

      case MdBlockType.ordered:
        return Padding(
          padding: EdgeInsets.only(left: block.level * _kNestedListStep),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: _kListIndent,
                child: Text(
                  block.marker ?? '1.',
                  style: effectiveBase.copyWith(
                    color: muted,
                    fontWeight: FontWeight.w600,
                    fontSize:
                        math.max(10.5, (effectiveBase.fontSize ?? 13.5) - 1),
                  ),
                ),
              ),
              Expanded(
                child: Text.rich(
                  _buildInlineSpan(
                    block.segments,
                    baseStyle: effectiveBase,
                    accentColor: accentColor,
                    isInverted: isInverted,
                  ),
                  textAlign: textAlign,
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
                    color: isInverted
                        ? Colors.white
                        : (isChecked ? accentColor : muted),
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
                    accentColor: accentColor,
                    isInverted: isInverted,
                    forceStrikethrough: isChecked,
                  ),
                  textAlign: textAlign,
                ),
              ),
            ],
          ),
        );

      case MdBlockType.codeBlock:
        final codeStyle = effectiveBase.copyWith(
          fontSize: math.max(10.5, (effectiveBase.fontSize ?? 13.5) - 1.5),
          fontWeight: FontWeight.w400,
          fontFamilyFallback: _kMonoFallback,
        );
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(
            horizontal: _kCodePadH,
            vertical: _kCodePadV,
          ),
          decoration: BoxDecoration(
            color: codeBg,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            block.codeLines.join('\n'),
            style: codeStyle,
            textAlign: textAlign,
          ),
        );
    }
  }
}
