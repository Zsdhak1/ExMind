/// 内部节点链接协议常量与纯解析工具。
///
/// 严格仅匹配 `exmind://node/<projectId>/<sheetId>/<nodeId>` 与 `[[wikilink]]`，
/// 与 `exmind://auth/...` OAuth 回调路由完全隔离。
const String kInternalNodeLinkPrefix = 'exmind://node/';
const String kWikilinkHrefPrefix = 'exmind-wiki://';

/// 解析后的内部节点链接引用（支持 `exmind://node/...` 与 `[[wikilink]]` 两种形式）。
class ParsedInternalNodeLink {
  const ParsedInternalNodeLink({
    required this.isWikilink,
    required this.rawUrl,
    required this.displayText,
    this.projectId,
    this.sheetId,
    this.nodeId,
    this.targetQuery,
    this.startOffset = 0,
    this.endOffset = 0,
  });

  final bool isWikilink;
  final String rawUrl;
  final String displayText;
  final String? projectId;
  final String? sheetId;
  final String? nodeId;
  final String? targetQuery;
  final int startOffset;
  final int endOffset;

  bool get hasExplicitTarget =>
      !isWikilink &&
      projectId != null &&
      projectId!.isNotEmpty &&
      sheetId != null &&
      sheetId!.isNotEmpty &&
      nodeId != null &&
      nodeId!.isNotEmpty;
}

/// 判断给定链接是否为 ExMind 内部节点链接（显式排除 `exmind://auth` 等 OAuth 路由）。
bool isInternalNodeLinkUrl(String url) {
  final trimmed = url.trim();
  if (trimmed.isEmpty) return false;
  final lower = trimmed.toLowerCase();
  if (lower.startsWith('exmind://auth')) return false;
  return lower.startsWith(kInternalNodeLinkPrefix) ||
      lower.startsWith(kWikilinkHrefPrefix);
}

/// 构建指向指定项目/画布/节点的标准内部 URI。
String buildInternalNodeUri({
  required String projectId,
  required String sheetId,
  required String nodeId,
}) {
  return '$kInternalNodeLinkPrefix'
      '${Uri.encodeComponent(projectId)}/'
      '${Uri.encodeComponent(sheetId)}/'
      '${Uri.encodeComponent(nodeId)}';
}

/// 构建 `[[wikilink]]` 在 Markdown 片段中使用的规范内部 href。
String buildWikilinkHref(String target) {
  return '$kWikilinkHrefPrefix${Uri.encodeComponent(target.trim())}';
}

String _safeDecodeComponent(String raw) {
  try {
    return Uri.decodeComponent(raw);
  } catch (_) {
    return raw;
  }
}

/// 解析单个内部链接 URL（支持 `exmind://node/<projectId>/<sheetId>/<nodeId>` 与 `exmind-wiki://...`）。
ParsedInternalNodeLink? parseInternalNodeLinkUrl(
  String url, {
  String? displayText,
  int startOffset = 0,
  int endOffset = 0,
}) {
  final trimmed = url.trim();
  if (!isInternalNodeLinkUrl(trimmed)) return null;
  final lower = trimmed.toLowerCase();

  if (lower.startsWith(kWikilinkHrefPrefix)) {
    final encoded = trimmed.substring(kWikilinkHrefPrefix.length);
    final target = _safeDecodeComponent(encoded).trim();
    if (target.isEmpty) return null;
    return ParsedInternalNodeLink(
      isWikilink: true,
      rawUrl: trimmed,
      displayText: (displayText != null && displayText.trim().isNotEmpty)
          ? displayText.trim()
          : target,
      targetQuery: target,
      startOffset: startOffset,
      endOffset: endOffset,
    );
  }

  // exmind://node/<projectId>/<sheetId>/<nodeId>
  final rest = trimmed.substring(kInternalNodeLinkPrefix.length);
  final queryIdx = rest.indexOf('?');
  final fragmentIdx = rest.indexOf('#');
  var endIdx = rest.length;
  if (queryIdx >= 0 && queryIdx < endIdx) endIdx = queryIdx;
  if (fragmentIdx >= 0 && fragmentIdx < endIdx) endIdx = fragmentIdx;
  final pathPart = rest.substring(0, endIdx);
  final segments = pathPart
      .split('/')
      .where((s) => s.isNotEmpty)
      .map(_safeDecodeComponent)
      .toList(growable: false);
  if (segments.length < 3) return null;

  final projectId = segments[0].trim();
  final sheetId = segments[1].trim();
  final nodeId = segments[2].trim();
  if (projectId.isEmpty || sheetId.isEmpty || nodeId.isEmpty) return null;

  return ParsedInternalNodeLink(
    isWikilink: false,
    rawUrl: trimmed,
    displayText: (displayText != null && displayText.trim().isNotEmpty)
        ? displayText.trim()
        : nodeId,
    projectId: projectId,
    sheetId: sheetId,
    nodeId: nodeId,
    startOffset: startOffset,
    endOffset: endOffset,
  );
}

final RegExp _kExtractWikiPattern = RegExp(r'\[\[([^\[\]\r\n]+)\]\]');
final RegExp _kExtractNodeUriPattern = RegExp(
  r'exmind://node/[^\s<>)\]]+',
  caseSensitive: false,
);
final RegExp _kExtractMdLinkPattern = RegExp(
  r'\[([^\[\]\r\n]+)\]\((exmind://node/[^\s<>)]+)\)',
  caseSensitive: false,
);

/// 从 Markdown 文本中提取全部内部节点链接（跳过围栏代码块与行内反引号代码）。
List<ParsedInternalNodeLink> extractInternalNodeLinks(String source) {
  if (source.isEmpty) return const <ParsedInternalNodeLink>[];
  if (!source.contains('[[') &&
      !source.toLowerCase().contains(kInternalNodeLinkPrefix)) {
    return const <ParsedInternalNodeLink>[];
  }

  // 构建掩码副本，把围栏代码块与行内代码替换为空格，保留精确字符偏移。
  final chars = source.split('');
  var i = 0;
  var atLineStart = true;
  while (i < chars.length) {
    if (atLineStart) {
      var probe = i;
      var spaces = 0;
      while (probe < chars.length && chars[probe] == ' ' && spaces < 3) {
        probe++;
        spaces++;
      }
      if (probe + 2 < chars.length &&
          ((chars[probe] == '`' &&
                  chars[probe + 1] == '`' &&
                  chars[probe + 2] == '`') ||
              (chars[probe] == '~' &&
                  chars[probe + 1] == '~' &&
                  chars[probe + 2] == '~'))) {
        final fenceChar = chars[probe];
        var fenceLen = 0;
        while (probe + fenceLen < chars.length &&
            chars[probe + fenceLen] == fenceChar) {
          fenceLen++;
        }
        // 屏蔽整段围栏代码块直到闭合围栏行
        var cursor = i;
        while (cursor < chars.length && chars[cursor] != '\n') {
          chars[cursor] = ' ';
          cursor++;
        }
        if (cursor < chars.length) cursor++;
        while (cursor < chars.length) {
          var lineEnd = cursor;
          while (lineEnd < chars.length && chars[lineEnd] != '\n') {
            lineEnd++;
          }
          final lineText = source.substring(cursor, lineEnd).trim();
          final isClosing = lineText.length >= fenceLen &&
              lineText.split('').every((c) => c == fenceChar);
          for (var k = cursor; k < lineEnd; k++) {
            chars[k] = ' ';
          }
          cursor = lineEnd < chars.length ? lineEnd + 1 : lineEnd;
          if (isClosing) break;
        }
        i = cursor;
        atLineStart = true;
        continue;
      }
    }

    if (chars[i] == '`') {
      var tickLen = 0;
      while (i + tickLen < chars.length && chars[i + tickLen] == '`') {
        tickLen++;
      }
      var cursor = i + tickLen;
      var closeStart = -1;
      while (cursor < chars.length) {
        if (chars[cursor] == '`') {
          var run = 0;
          while (cursor + run < chars.length && chars[cursor + run] == '`') {
            run++;
          }
          if (run == tickLen) {
            closeStart = cursor;
            break;
          }
          cursor += run;
        } else {
          cursor++;
        }
      }
      if (closeStart >= 0) {
        for (var k = i; k < closeStart + tickLen; k++) {
          if (chars[k] != '\n') chars[k] = ' ';
        }
        i = closeStart + tickLen;
        atLineStart = false;
        continue;
      }
    }

    atLineStart = chars[i] == '\n';
    i++;
  }

  final masked = chars.join();
  final results = <ParsedInternalNodeLink>[];
  final coveredRanges = <(int, int)>[];

  bool isCovered(int start, int end) {
    for (final range in coveredRanges) {
      if (start < range.$2 && end > range.$1) return true;
    }
    return false;
  }

  for (final m in _kExtractMdLinkPattern.allMatches(masked)) {
    final label = m.group(1)?.trim();
    final url = m.group(2)?.trim() ?? '';
    final parsed = parseInternalNodeLinkUrl(
      url,
      displayText: label,
      startOffset: m.start,
      endOffset: m.end,
    );
    if (parsed != null) {
      results.add(parsed);
      coveredRanges.add((m.start, m.end));
    }
  }

  for (final m in _kExtractWikiPattern.allMatches(masked)) {
    if (isCovered(m.start, m.end)) continue;
    final rawInner = m.group(1)?.trim() ?? '';
    if (rawInner.isEmpty) continue;
    final pipeIdx = rawInner.indexOf('|');
    final target =
        (pipeIdx >= 0 ? rawInner.substring(0, pipeIdx) : rawInner).trim();
    final alias =
        pipeIdx >= 0 ? rawInner.substring(pipeIdx + 1).trim() : '';
    if (target.isEmpty) continue;
    results.add(
      ParsedInternalNodeLink(
        isWikilink: true,
        rawUrl: buildWikilinkHref(target),
        displayText: alias.isNotEmpty ? alias : target,
        targetQuery: target,
        startOffset: m.start,
        endOffset: m.end,
      ),
    );
    coveredRanges.add((m.start, m.end));
  }

  for (final m in _kExtractNodeUriPattern.allMatches(masked)) {
    if (isCovered(m.start, m.end)) continue;
    final url = m.group(0) ?? '';
    final parsed = parseInternalNodeLinkUrl(
      url,
      startOffset: m.start,
      endOffset: m.end,
    );
    if (parsed != null) {
      results.add(parsed);
      coveredRanges.add((m.start, m.end));
    }
  }

  results.sort((a, b) => a.startOffset.compareTo(b.startOffset));
  return results;
}
