import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'package:archive/archive.dart';
import 'package:uuid/uuid.dart';

import '../models/mind_map_project.dart';
import '../models/mind_node.dart';
import 'bounded_zip_reader.dart';
import 'file_path_security.dart';

/// ExMind 通用导图导入/导出编解码器：
/// - 导出：标准 Markdown 大纲（保留任务复选框、核心交付物、备注、链接）与 ExMind 完整 JSON 备份；
/// - 导入：Markdown 标题/缩进列表、ExMind JSON 备份、以及 `.xmind` 归档（`content.json` 与 `content.xml`）。
class MindMapIoCodec {
  static const Uuid _uuid = Uuid();

  static String? _safeExportUrl(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.hasScheme) return null;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return null;
    return trimmed;
  }

  static String? _safeLocalDisplayPath(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    if (FilePathSecurity.isBlockedUncOrDevicePath(trimmed)) return null;
    return trimmed;
  }

  static String _escapeHtmlAttr(String value) {
    return value
        .replaceAll('&', '&amp;')
        .replaceAll('"', '&quot;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('\r', ' ')
        .replaceAll('\n', ' ');
  }

  static String _unescapeHtmlAttr(String value) {
    return value
        .replaceAll('&quot;', '"')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&amp;', '&');
  }

  /// 将项目导出为结构清晰的标准 Markdown 文档（支持多画布与全部 8 种富内容节点）。
  static String exportProjectToMarkdown(MindMapProject project) {
    final sheets = project.resolvedSheets;
    if (sheets.isEmpty) return '';

    final buf = StringBuffer();
    final isMultiSheet = sheets.length > 1;

    for (var sheetIdx = 0; sheetIdx < sheets.length; sheetIdx++) {
      final sheet = sheets[sheetIdx];
      final root = sheet.nodes[sheet.rootNodeId];
      if (root == null) continue;

      if (sheetIdx > 0) {
        buf.writeln();
        buf.writeln('---');
        buf.writeln();
      }
      if (isMultiSheet) {
        final activeAttr =
            sheet.id == project.activeSheetId ? ' active="true"' : '';
        buf.writeln(
          '<!-- exmind:sheet id="${_escapeHtmlAttr(sheet.id)}" '
          'title="${_escapeHtmlAttr(sheet.title)}"$activeAttr -->',
        );
      }

      _writeSheetMarkdown(buf, sheet);
    }
    return buf.toString();
  }

  static void _writeSheetMarkdown(StringBuffer buf, MindCanvasSheet sheet) {
    final root = sheet.nodes[sheet.rootNodeId];
    if (root == null) return;

    final visited = <String>{};
    void writeNode(String nodeId, int depth) {
      if (!visited.add(nodeId)) return;
      final node = sheet.nodes[nodeId];
      if (node == null) return;

      final cleanTitle = node.title.replaceAll('\r\n', '\n').trim();
      final lines = cleanTitle.split('\n');
      final firstLine = lines.isEmpty ? '未命名主题' : lines.first.trim();
      final extraLines =
          lines.length > 1 ? lines.sublist(1) : const <String>[];

      final prefixBadge = StringBuffer();
      if (node.isDeliverable) prefixBadge.write('⭐ ');
      if (node.isFloating) prefixBadge.write('[自由主题] ');

      if (depth == 0) {
        buf.writeln('# ${prefixBadge.toString()}$firstLine');
        buf.writeln();
      } else {
        final indent = '  ' * (depth - 1);
        final checkbox = node.isTask ? (node.isDone ? '[x] ' : '[ ] ') : '';
        buf.writeln('$indent- $checkbox${prefixBadge.toString()}$firstLine');
      }

      final metaIndent = depth == 0 ? '' : '  ' * depth;
      for (final extra in extraLines) {
        if (extra.trim().isNotEmpty) {
          buf.writeln('$metaIndent${extra.trim()}');
        }
      }

      _writeNodeKindPayloadMarkdown(buf, node, metaIndent);

      if (node.hasNote) {
        for (final line in node.note.replaceAll('\r\n', '\n').split('\n')) {
          buf.writeln('$metaIndent> $line');
        }
      }

      for (final cid in node.childrenIds) {
        writeNode(cid, depth + 1);
      }
    }

    writeNode(root.id, 0);

    if (sheet.relationships.isNotEmpty) {
      buf.writeln();
      buf.writeln('---');
      buf.writeln('## 跨分支联系');
      for (final rel in sheet.relationships) {
        final src =
            sheet.nodes[rel.sourceNodeId]?.title.replaceAll('\n', ' ') ??
                rel.sourceNodeId;
        final dst =
            sheet.nodes[rel.targetNodeId]?.title.replaceAll('\n', ' ') ??
                rel.targetNodeId;
        final label = rel.label.isEmpty ? '关联' : rel.label;
        buf.writeln('- $src --($label)--> $dst');
      }
    }
  }

  static void _writeNodeKindPayloadMarkdown(
    StringBuffer buf,
    MindNode node,
    String metaIndent,
  ) {
    final p = node.payload;
    switch (node.kind) {
      case NodeKind.topic:
        return;
      case NodeKind.link:
        final url = _safeExportUrl(p?.linkUrl) ?? p?.linkUrl?.trim();
        if (url != null && url.isNotEmpty) {
          buf.writeln('$metaIndent> 链接: $url');
        }
        final desc = p?.linkDescription?.trim();
        if (desc != null && desc.isNotEmpty) {
          buf.writeln('$metaIndent> 链接说明: $desc');
        }
      case NodeKind.checklist:
        buf.writeln('$metaIndent> [清单]');
        for (final item in p?.checklistItems ?? const <NodeChecklistItem>[]) {
          buf.writeln('$metaIndent- [${item.isDone ? 'x' : ' '}] ${item.text}');
        }
      case NodeKind.code:
        final lang = (p?.codeLanguage ?? '').trim();
        final content = (p?.codeContent ?? '').replaceAll('\r\n', '\n');
        final fence = content.contains('```') ? '~~~~' : '```';
        buf.writeln('$metaIndent$fence$lang');
        if (content.isNotEmpty) {
          for (final codeLine in content.split('\n')) {
            buf.writeln('$metaIndent$codeLine');
          }
        }
        buf.writeln('$metaIndent$fence');
      case NodeKind.metric:
        final parts = <String>[];
        if (p?.metricValue?.trim().isNotEmpty ?? false) {
          parts.add('值=${p!.metricValue!.trim()}');
        }
        if (p?.metricTarget?.trim().isNotEmpty ?? false) {
          parts.add('目标=${p!.metricTarget!.trim()}');
        }
        if (p?.metricUnit?.trim().isNotEmpty ?? false) {
          parts.add('单位=${p!.metricUnit!.trim()}');
        }
        if (p?.metricProgress != null) {
          final pct = (p!.metricProgress!.clamp(0.0, 1.0) * 100)
              .toStringAsFixed(1);
          parts.add('进度=$pct%');
        }
        buf.writeln(
          '$metaIndent> [指标] ${parts.isEmpty ? '待填' : parts.join(' | ')}',
        );
      case NodeKind.callout:
        final tone = (p?.calloutTone ?? 'idea').trim().isEmpty
            ? 'idea'
            : p!.calloutTone!.trim();
        buf.writeln('$metaIndent> [!$tone]');
      case NodeKind.image:
        final parts = <String>[];
        final safeUrl = _safeExportUrl(p?.imageWebUrl);
        if (safeUrl != null) parts.add('url=$safeUrl');
        final local = _safeLocalDisplayPath(p?.effectiveImageLocalPath);
        if (local != null) parts.add('path=$local');
        if (p?.imageNaturalWidth != null && p?.imageNaturalHeight != null) {
          parts.add(
            'size=${p!.imageNaturalWidth!.round()}x${p.imageNaturalHeight!.round()}',
          );
        }
        buf.writeln(
          '$metaIndent> [图片] ${parts.isEmpty ? node.title : parts.join(' | ')}',
        );
      case NodeKind.file:
        final parts = <String>[];
        final fileName = p?.fileRef?.name.trim();
        if (fileName != null && fileName.isNotEmpty) {
          parts.add('name=$fileName');
        }
        final mime = p?.fileRef?.mimeType?.trim();
        if (mime != null && mime.isNotEmpty) parts.add('mime=$mime');
        if (p?.fileSizeBytes != null && p!.fileSizeBytes! >= 0) {
          parts.add('bytes=${p.fileSizeBytes}');
        }
        final safeUrl = _safeExportUrl(p?.effectiveOnlineViewUrl);
        if (safeUrl != null) parts.add('url=$safeUrl');
        final local = _safeLocalDisplayPath(p?.fileRef?.localPath);
        if (local != null) parts.add('path=$local');
        buf.writeln(
          '$metaIndent> [文件] ${parts.isEmpty ? node.title : parts.join(' | ')}',
        );
    }
  }

  /// 将项目导出为带缩进的完整 ExMind JSON 字符串。
  static String exportProjectToJson(MindMapProject project) {
    return const JsonEncoder.withIndent('  ').convert(project.toJson());
  }

  /// 从 ExMind JSON 字符串导入为新项目（自动分配新项目 ID，避免覆盖本地同名项目）。
  static MindMapProject importProjectFromJson(
    String jsonText, {
    String? fallbackName,
  }) {
    final decoded = jsonDecode(jsonText);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('JSON 格式不正确，根节点应为对象');
    }
    final sanitized =
        FilePathSecurity.sanitizeProjectJsonForLocalBackup(decoded);
    final parsed = MindMapProject.fromJson(sanitized);
    if (parsed.nodes.isEmpty || !parsed.nodes.containsKey(parsed.rootNodeId)) {
      throw const FormatException('JSON 缺少有效的 nodes 或 rootNodeId');
    }
    final now = DateTime.now().toUtc();
    return parsed.copyWith(
      id: 'proj_${_uuid.v4().substring(0, 8)}',
      name: parsed.name.trim().isEmpty
          ? (fallbackName ?? '导入项目')
          : parsed.name.trim(),
      updatedAt: now,
    );
  }

  /// 从标准 Markdown（支持多画布、标题层级、缩进列表、任务与全部富内容节点）导入为新项目。
  static MindMapProject importProjectFromMarkdown(
    String markdown, {
    String fallbackTitle = '导入的 Markdown 导图',
  }) {
    final now = DateTime.now().toUtc();
    final rawLines = markdown.replaceAll('\r\n', '\n').split('\n');

    final sheetMarkerRe = RegExp(
      r'^<!--\s*exmind:sheet\b(.*?)-->$',
      caseSensitive: false,
    );
    final attrRe = RegExp(r'(\w+)\s*=\s*"([^"]*)"');
    final h1Re = RegExp(r'^#\s+(.+)$');
    final fenceOpenRe = RegExp(r'^(\s*)(`{3,}|~{3,})(.*)$');

    // 1. 按画布分隔切分原始行段（同时兼容显式 exmind:sheet 标记与 `---` 后跟 `# 一级标题`）
    final rawSegments = <({String? id, String? title, bool isActive, List<String> lines})>[];
    String? curId;
    String? curTitle;
    var curActive = false;
    var curLines = <String>[];
    var seenH1InSegment = false;
    var pendingRule = false;
    String? openFenceMarker;

    void flushSegment() {
      if (curLines.any((l) => l.trim().isNotEmpty)) {
        rawSegments.add((
          id: curId,
          title: curTitle,
          isActive: curActive,
          lines: curLines,
        ));
      }
      curId = null;
      curTitle = null;
      curActive = false;
      curLines = <String>[];
      seenH1InSegment = false;
      pendingRule = false;
    }

    for (final raw in rawLines) {
      final trimmed = raw.trim();

      if (openFenceMarker != null) {
        curLines.add(raw);
        if (trimmed.startsWith(openFenceMarker) &&
            trimmed.substring(openFenceMarker.length).trim().isEmpty) {
          openFenceMarker = null;
        }
        continue;
      }

      final fMatch = fenceOpenRe.firstMatch(raw);
      if (fMatch != null) {
        openFenceMarker = fMatch.group(2)!;
        pendingRule = false;
        curLines.add(raw);
        continue;
      }

      final sm = sheetMarkerRe.firstMatch(trimmed);
      if (sm != null) {
        flushSegment();
        final attrs = <String, String>{};
        for (final am in attrRe.allMatches(sm.group(1)!)) {
          attrs[am.group(1)!.toLowerCase()] = _unescapeHtmlAttr(am.group(2)!);
        }
        curId = attrs['id']?.trim();
        curTitle = attrs['title']?.trim();
        curActive = attrs['active']?.toLowerCase() == 'true';
        continue;
      }

      if (trimmed == '---') {
        pendingRule = true;
        curLines.add(raw);
        continue;
      }

      if (pendingRule && trimmed.isNotEmpty) {
        if (h1Re.hasMatch(trimmed) && seenH1InSegment) {
          // 移除段尾用于分隔画布的 `---`
          while (curLines.isNotEmpty &&
              (curLines.last.trim().isEmpty || curLines.last.trim() == '---')) {
            curLines.removeLast();
          }
          flushSegment();
        }
        pendingRule = false;
      }

      if (h1Re.hasMatch(trimmed)) {
        seenH1InSegment = true;
      }
      curLines.add(raw);
    }
    flushSegment();

    if (rawSegments.isEmpty) {
      rawSegments.add((
        id: null,
        title: null,
        isActive: true,
        lines: const <String>[],
      ));
    }

    final parsedSheets = <MindCanvasSheet>[];
    final usedSheetIds = <String>{};
    String? activeSheetId;

    for (var i = 0; i < rawSegments.length; i++) {
      final seg = rawSegments[i];
      var sheetId = (seg.id != null && seg.id!.isNotEmpty)
          ? seg.id!
          : 'sheet_${i + 1}';
      if (!usedSheetIds.add(sheetId)) {
        sheetId = 'sheet_${i + 1}_${_uuid.v4().substring(0, 6)}';
        usedSheetIds.add(sheetId);
      }
      final parsed = _parseMarkdownSheet(
        seg.lines,
        sheetId: sheetId,
        sheetTitle: (seg.title != null && seg.title!.isNotEmpty)
            ? seg.title!
            : '画布 ${i + 1}',
        fallbackTitle: i == 0 ? fallbackTitle : '画布 ${i + 1}',
        now: now,
      );
      parsedSheets.add(parsed);
      if (seg.isActive && activeSheetId == null) {
        activeSheetId = parsed.id;
      }
    }

    activeSheetId ??= parsedSheets.first.id;
    final activeSheet = parsedSheets.firstWhere(
      (s) => s.id == activeSheetId,
      orElse: () => parsedSheets.first,
    );
    final rootTitle = activeSheet.nodes[activeSheet.rootNodeId]?.title ?? '';

    return MindMapProject(
      id: 'proj_${_uuid.v4().substring(0, 8)}',
      name: rootTitle.isEmpty ? fallbackTitle : rootTitle,
      rootNodeId: activeSheet.rootNodeId,
      nodes: activeSheet.nodes,
      relationships: activeSheet.relationships,
      boundaries: activeSheet.boundaries,
      summaries: activeSheet.summaries,
      activeSheetId: activeSheet.id,
      sheets: parsedSheets.length > 1 ? parsedSheets : const <MindCanvasSheet>[],
      createdAt: now,
      updatedAt: now,
    );
  }

  static MindCanvasSheet _parseMarkdownSheet(
    List<String> rawLines, {
    required String sheetId,
    required String sheetTitle,
    required String fallbackTitle,
    required DateTime now,
  }) {
    final nodes = <String, MindNode>{};
    final childrenMap = <String, List<String>>{};
    final noteMap = <String, List<String>>{};
    final checklistMap = <String, List<NodeChecklistItem>>{};
    final pendingRels = <(String, String, String)>[];

    String? rootId;
    // 栈项：(depth, nodeId)
    final stack = <(int, String)>[];
    String? lastNodeId;
    var lastNodeDepth = 0;
    var lastHeadingDepth = 0;
    String? activeChecklistNodeId;
    var activeChecklistDepth = -1;
    var inRelationshipsSection = false;

    String allocId(bool isRoot) =>
        isRoot ? 'root' : 'node_${_uuid.v4().substring(0, 8)}';

    void ensureRoot(String title) {
      if (rootId != null) return;
      rootId = allocId(true);
      nodes[rootId!] = MindNode(
        id: rootId!,
        title: title.trim().isEmpty ? fallbackTitle : title.trim(),
        createdAt: now,
        updatedAt: now,
      );
      childrenMap[rootId!] = <String>[];
      stack.add((0, rootId!));
      lastNodeId = rootId;
      lastNodeDepth = 0;
    }

    final headingRe = RegExp(r'^(#{1,6})\s+(.+)$');
    final listRe = RegExp(r'^(\s*)(?:[-*+]|\d+\.)\s+(.+)$');
    final taskRe = RegExp(r'^\[([ xX])\]\s+(.+)$');
    final fenceOpenRe = RegExp(r'^(\s*)(`{3,}|~{3,})(.*)$');
    final relRe = RegExp(r'^(.+?)\s+--\((.*?)\)-->\s+(.+)$');
    final calloutRe = RegExp(r'^\[!([A-Za-z0-9_-]+)\]\s*(.*)$');

    for (var idx = 0; idx < rawLines.length; idx++) {
      final raw = rawLines[idx];
      final trimmed = raw.trim();
      if (trimmed.isEmpty || trimmed == '---') continue;

      // 1. 围栏代码块（```lang ... ``` 或 ~~~lang ... ~~~）
      final fMatch = fenceOpenRe.firstMatch(raw);
      if (fMatch != null && lastNodeId != null && !inRelationshipsSection) {
        final fenceIndent = fMatch.group(1)!;
        final fenceMarker = fMatch.group(2)!;
        final lang = fMatch.group(3)!.trim();
        final codeLines = <String>[];
        while (idx + 1 < rawLines.length) {
          idx++;
          final nextRaw = rawLines[idx];
          final nextTrim = nextRaw.trim();
          if (nextTrim.startsWith(fenceMarker) &&
              nextTrim.substring(fenceMarker.length).trim().isEmpty) {
            break;
          }
          if (fenceIndent.isNotEmpty && nextRaw.startsWith(fenceIndent)) {
            codeLines.add(nextRaw.substring(fenceIndent.length));
          } else {
            codeLines.add(nextRaw);
          }
        }
        final target = nodes[lastNodeId!]!;
        final payload = (target.payload ?? NodePayload()).copyWith(
          codeLanguage: lang.isEmpty ? 'text' : lang,
          codeContent: codeLines.join('\n'),
        );
        nodes[lastNodeId!] = target.copyWith(
          kind: NodeKind.code,
          payload: payload,
        );
        activeChecklistNodeId = null;
        continue;
      }

      // 2. 跨分支联系段中的条目
      if (inRelationshipsSection) {
        final lMatch = listRe.firstMatch(raw);
        if (lMatch != null) {
          final rMatch = relRe.firstMatch(lMatch.group(2)!.trim());
          if (rMatch != null) {
            pendingRels.add((
              rMatch.group(1)!.trim(),
              rMatch.group(2)!.trim(),
              rMatch.group(3)!.trim(),
            ));
          }
          continue;
        }
        inRelationshipsSection = false;
      }

      // 3. 引用行（备注与结构化富节点元数据）
      if (trimmed.startsWith('>') && lastNodeId != null) {
        final content = trimmed.substring(1).trim();
        if (_tryApplyRichBlockquote(
          nodes: nodes,
          nodeId: lastNodeId!,
          content: content,
          calloutRe: calloutRe,
          onChecklistMarker: () {
            activeChecklistNodeId = lastNodeId;
            activeChecklistDepth = lastNodeDepth + 1;
            checklistMap.putIfAbsent(lastNodeId!, () => <NodeChecklistItem>[]);
          },
        )) {
          continue;
        }
        noteMap.putIfAbsent(lastNodeId!, () => <String>[]).add(content);
        continue;
      }

      // 4. Markdown 标题
      final hMatch = headingRe.firstMatch(trimmed);
      if (hMatch != null) {
        final level = hMatch.group(1)!.length;
        final text = hMatch.group(2)!.trim();
        if (level == 2 && text == '跨分支联系') {
          inRelationshipsSection = true;
          activeChecklistNodeId = null;
          continue;
        }
        activeChecklistNodeId = null;
        if (rootId == null && level == 1) {
          ensureRoot(text);
          lastHeadingDepth = 0;
          continue;
        }
        ensureRoot(fallbackTitle);
        final depth = level;
        lastHeadingDepth = depth;
        while (stack.length > 1 && stack.last.$1 >= depth) {
          stack.removeLast();
        }
        final parentId = stack.last.$2;
        final id = allocId(false);
        nodes[id] = MindNode(
          id: id,
          parentId: parentId,
          title: text,
          createdAt: now,
          updatedAt: now,
        );
        childrenMap[parentId]!.add(id);
        childrenMap[id] = <String>[];
        stack.add((depth, id));
        lastNodeId = id;
        lastNodeDepth = depth;
        continue;
      }

      // 5. 列表项（含微型清单项与普通任务/主题节点）
      final lMatch = listRe.firstMatch(raw);
      if (lMatch != null) {
        ensureRoot(fallbackTitle);
        final indentStr = lMatch.group(1)!.replaceAll('\t', '  ');
        final indentLevel = indentStr.length ~/ 2;
        final depth = lastHeadingDepth + 1 + indentLevel;
        var text = lMatch.group(2)!.trim();

        var isTask = false;
        var isDone = false;
        final tMatch = taskRe.firstMatch(text);
        if (tMatch != null) {
          isTask = true;
          isDone = tMatch.group(1)!.toLowerCase() == 'x';
          text = tMatch.group(2)!.trim();
        }

        if (activeChecklistNodeId != null &&
            isTask &&
            depth == activeChecklistDepth) {
          final items = checklistMap.putIfAbsent(
            activeChecklistNodeId!,
            () => <NodeChecklistItem>[],
          );
          items.add(
            NodeChecklistItem(
              id: 'chk_${_uuid.v4().substring(0, 8)}',
              text: text,
              isDone: isDone,
            ),
          );
          continue;
        }
        activeChecklistNodeId = null;

        var isDeliverable = false;
        if (text.startsWith('⭐')) {
          isDeliverable = true;
          text = text.substring(1).trim();
        }
        var isFloating = false;
        if (text.startsWith('[自由主题]')) {
          isFloating = true;
          text = text.substring('[自由主题]'.length).trim();
        }

        while (stack.length > 1 && stack.last.$1 >= depth) {
          stack.removeLast();
        }
        final parentId = stack.last.$2;
        final id = allocId(false);
        nodes[id] = MindNode(
          id: id,
          parentId: parentId,
          title: text.isEmpty ? '新主题' : text,
          isTask: isTask,
          isDone: isDone,
          isDeliverable: isDeliverable,
          freePosition: isFloating ? const Offset(240, -100) : null,
          style: isFloating
              ? const NodeStyle(edgeStyle: EdgeStyle.none)
              : const NodeStyle(),
          createdAt: now,
          updatedAt: now,
        );
        childrenMap[parentId]!.add(id);
        childrenMap[id] = <String>[];
        stack.add((depth, id));
        lastNodeId = id;
        lastNodeDepth = depth;
        continue;
      }

      // 6. 普通段落：若尚无根节点则作根标题，否则挂为子节点
      activeChecklistNodeId = null;
      if (rootId == null) {
        ensureRoot(trimmed);
      } else {
        final parentId = stack.last.$2;
        final id = allocId(false);
        nodes[id] = MindNode(
          id: id,
          parentId: parentId,
          title: trimmed,
          createdAt: now,
          updatedAt: now,
        );
        childrenMap[parentId]!.add(id);
        childrenMap[id] = <String>[];
        lastNodeId = id;
        lastNodeDepth = stack.last.$1 + 1;
      }
    }

    ensureRoot(fallbackTitle);

    final finalNodes = <String, MindNode>{};
    final titleToNodeId = <String, String>{};
    for (final entry in nodes.entries) {
      var node = entry.value;
      final notes = noteMap[entry.key];
      final chk = checklistMap[entry.key];
      if (chk != null) {
        node = node.copyWith(
          kind: NodeKind.checklist,
          payload: (node.payload ?? NodePayload()).copyWith(checklistItems: chk),
        );
      }
      node = node.copyWith(
        childrenIds: childrenMap[entry.key] ?? const <String>[],
        note: notes == null ? node.note : notes.join('\n'),
      );
      finalNodes[entry.key] = node;
      titleToNodeId.putIfAbsent(
        node.title.replaceAll('\n', ' ').trim(),
        () => entry.key,
      );
    }

    final relationships = <MindRelationship>[];
    for (final (srcTitle, label, dstTitle) in pendingRels) {
      final srcId = finalNodes.containsKey(srcTitle)
          ? srcTitle
          : titleToNodeId[srcTitle];
      final dstId = finalNodes.containsKey(dstTitle)
          ? dstTitle
          : titleToNodeId[dstTitle];
      if (srcId == null || dstId == null || srcId == dstId) continue;
      relationships.add(
        MindRelationship(
          id: 'rel_${_uuid.v4().substring(0, 8)}',
          sourceNodeId: srcId,
          targetNodeId: dstId,
          label: label == '关联' ? '' : label,
        ),
      );
    }

    return MindCanvasSheet(
      id: sheetId,
      title: sheetTitle,
      rootNodeId: rootId!,
      nodes: finalNodes,
      relationships: relationships,
    );
  }

  static Map<String, String> _parsePipeKv(String raw) {
    final map = <String, String>{};
    for (final part in raw.split('|')) {
      final trimmed = part.trim();
      final eq = trimmed.indexOf('=');
      if (eq <= 0) continue;
      final key = trimmed.substring(0, eq).trim();
      final val = trimmed.substring(eq + 1).trim();
      if (key.isNotEmpty && val.isNotEmpty) {
        map[key] = val;
      }
    }
    return map;
  }

  static bool _tryApplyRichBlockquote({
    required Map<String, MindNode> nodes,
    required String nodeId,
    required String content,
    required RegExp calloutRe,
    required void Function() onChecklistMarker,
  }) {
    final node = nodes[nodeId];
    if (node == null) return false;

    if (content == '[清单]') {
      nodes[nodeId] = node.copyWith(
        kind: NodeKind.checklist,
        payload: node.payload ?? NodePayload(),
      );
      onChecklistMarker();
      return true;
    }

    if (content.startsWith('链接:') || content.startsWith('链接：')) {
      final url = content.substring(3).trim();
      final safeUrl = _safeExportUrl(url) ?? url;
      if (safeUrl.isNotEmpty) {
        final uri = Uri.tryParse(safeUrl);
        nodes[nodeId] = node.copyWith(
          kind: NodeKind.link,
          payload: (node.payload ?? NodePayload()).copyWith(
            linkUrl: safeUrl,
            linkDomain: uri?.host.isNotEmpty == true ? uri!.host : null,
          ),
        );
        return true;
      }
    }

    if (content.startsWith('链接说明:') || content.startsWith('链接说明：')) {
      final desc = content.substring(5).trim();
      if (desc.isNotEmpty) {
        nodes[nodeId] = node.copyWith(
          kind: NodeKind.link,
          payload: (node.payload ?? NodePayload()).copyWith(
            linkDescription: desc,
          ),
        );
        return true;
      }
    }

    final cMatch = calloutRe.firstMatch(content);
    if (cMatch != null) {
      final tone = cMatch.group(1)!.toLowerCase();
      nodes[nodeId] = node.copyWith(
        kind: NodeKind.callout,
        payload: (node.payload ?? NodePayload()).copyWith(calloutTone: tone),
      );
      return true;
    }

    if (content.startsWith('[指标]')) {
      final kv = _parsePipeKv(content.substring(4).trim());
      double? progress;
      final rawPct = kv['进度']?.replaceAll('%', '').trim();
      if (rawPct != null) {
        final parsed = double.tryParse(rawPct);
        if (parsed != null) progress = (parsed / 100.0).clamp(0.0, 1.0);
      }
      nodes[nodeId] = node.copyWith(
        kind: NodeKind.metric,
        payload: (node.payload ?? NodePayload()).copyWith(
          metricValue: kv['值'],
          metricTarget: kv['目标'],
          metricUnit: kv['单位'],
          metricProgress: progress,
        ),
      );
      return true;
    }

    if (content.startsWith('[图片]')) {
      final kv = _parsePipeKv(content.substring(4).trim());
      double? w;
      double? h;
      final sizeStr = kv['size'];
      if (sizeStr != null && sizeStr.contains('x')) {
        final dims = sizeStr.split('x');
        if (dims.length == 2) {
          w = double.tryParse(dims[0].trim());
          h = double.tryParse(dims[1].trim());
        }
      }
      nodes[nodeId] = node.copyWith(
        kind: NodeKind.image,
        payload: (node.payload ?? NodePayload()).copyWith(
          imageWebUrl: _safeExportUrl(kv['url']),
          imageLocalPath: _safeLocalDisplayPath(kv['path']),
          imageNaturalWidth: w,
          imageNaturalHeight: h,
        ),
      );
      return true;
    }

    if (content.startsWith('[文件]')) {
      final kv = _parsePipeKv(content.substring(4).trim());
      final fileName = kv['name'] ?? node.title;
      final safeUrl = _safeExportUrl(kv['url']);
      final localPath = _safeLocalDisplayPath(kv['path']);
      final bytes = kv['bytes'] != null ? int.tryParse(kv['bytes']!) : null;
      nodes[nodeId] = node.copyWith(
        kind: NodeKind.file,
        payload: (node.payload ?? NodePayload()).copyWith(
          fileRef: AttachmentRef(
            id: 'file_${_uuid.v4().substring(0, 8)}',
            name: fileName,
            localPath: localPath,
            webFallbackUrl: safeUrl,
            mimeType: kv['mime'],
          ),
          onlineViewUrl: safeUrl,
          onlineViewable: safeUrl != null,
          fileSizeBytes: bytes,
        ),
      );
      return true;
    }

    return false;
  }

  /// 将多画布项目导出为标准 `.xmind` ZIP 压缩包（含 `content.json`、`manifest.json`、`metadata.json`）。
  static Uint8List exportProjectToXmind(MindMapProject project) {
    final sheets = project.resolvedSheets;
    final contentSheets = <Map<String, dynamic>>[];

    for (var sIdx = 0; sIdx < sheets.length; sIdx++) {
      final sheet = sheets[sIdx];
      final root = sheet.nodes[sheet.rootNodeId];
      if (root == null) continue;

      final visited = <String>{};
      final nodeToXmindId = <String, String>{};
      String xmindIdFor(String nodeId) =>
          nodeToXmindId.putIfAbsent(nodeId, () => '${sheet.id}_$nodeId');

      Map<String, dynamic> buildTopic(MindNode node, {bool isRoot = false}) {
        visited.add(node.id);
        final topic = <String, dynamic>{
          'id': xmindIdFor(node.id),
          'class': 'topic',
          'title': node.title,
        };

        // 备注（包含结构化摘要，不内嵌远程二进制）
        final noteLines = <String>[];
        if (node.hasNote) noteLines.add(node.note.trim());
        final p = node.payload;
        switch (node.kind) {
          case NodeKind.code:
            if (p?.codeContent?.trim().isNotEmpty ?? false) {
              final lang = (p?.codeLanguage ?? '').trim();
              noteLines.add('```$lang\n${p!.codeContent}\n```');
            }
          case NodeKind.metric:
            final metricParts = <String>[
              if (p?.metricValue?.isNotEmpty ?? false) '值: ${p!.metricValue}',
              if (p?.metricTarget?.isNotEmpty ?? false) '目标: ${p!.metricTarget}',
              if (p?.metricUnit?.isNotEmpty ?? false) '单位: ${p!.metricUnit}',
            ];
            if (metricParts.isNotEmpty) {
              noteLines.add('[指标] ${metricParts.join(' / ')}');
            }
          case NodeKind.callout:
            if (p?.calloutTone?.isNotEmpty ?? false) {
              noteLines.add('[标注: ${p!.calloutTone}]');
            }
          case NodeKind.checklist:
            for (final item in p?.checklistItems ?? const <NodeChecklistItem>[]) {
              noteLines.add('- [${item.isDone ? 'x' : ' '}] ${item.text}');
            }
          case NodeKind.image:
          case NodeKind.file:
          case NodeKind.link:
          case NodeKind.topic:
            break;
        }
        if (noteLines.isNotEmpty) {
          topic['notes'] = <String, dynamic>{
            'plain': <String, String>{'content': noteLines.join('\n')},
          };
        }

        // 安全外部链接
        final href = switch (node.kind) {
          NodeKind.link => _safeExportUrl(p?.linkUrl),
          NodeKind.image => _safeExportUrl(p?.imageWebUrl),
          NodeKind.file => _safeExportUrl(p?.effectiveOnlineViewUrl),
          _ => null,
        };
        if (href != null) {
          topic['href'] = href;
        }

        // 任务与核心交付物标记
        final markers = <Map<String, String>>[];
        if (node.isTask) {
          markers.add(<String, String>{
            'markerId': node.isDone ? 'task-done' : 'task-start',
          });
        }
        if (node.isDeliverable) {
          markers.add(const <String, String>{'markerId': 'star-orange'});
        }
        if (markers.isNotEmpty) {
          topic['markers'] = markers;
        }

        // 自由主题坐标
        if (node.isFloating && node.freePosition != null) {
          topic['position'] = <String, double>{
            'x': node.freePosition!.dx,
            'y': node.freePosition!.dy,
          };
        }

        // 子主题拆分为 attached 与 detached（自由主题）
        final attachedNodes = <MindNode>[];
        final detachedNodes = <MindNode>[];
        for (final cid in node.childrenIds) {
          if (visited.contains(cid)) continue;
          final child = sheet.nodes[cid];
          if (child == null) continue;
          if (isRoot && child.isFloating) {
            detachedNodes.add(child);
          } else {
            attachedNodes.add(child);
          }
        }

        final attachedIds = attachedNodes.map((n) => n.id).toList();
        final childrenObj = <String, dynamic>{};
        if (attachedNodes.isNotEmpty) {
          childrenObj['attached'] =
              attachedNodes.map((c) => buildTopic(c)).toList();
        }
        if (detachedNodes.isNotEmpty) {
          childrenObj['detached'] =
              detachedNodes.map((c) => buildTopic(c)).toList();
        }

        // 外框（匹配本节点下 attached 子主题范围）
        final topicBoundaries = <Map<String, dynamic>>[];
        for (final b in sheet.boundaries) {
          final indices = <int>[];
          for (final bid in b.nodeIds) {
            final idx = attachedIds.indexOf(bid);
            if (idx >= 0) indices.add(idx);
          }
          if (indices.isNotEmpty && indices.length == b.nodeIds.length) {
            indices.sort();
            topicBoundaries.add(<String, dynamic>{
              'id': b.id,
              'range': '(${indices.first},${indices.last})',
              'title': b.title,
            });
          }
        }
        if (topicBoundaries.isNotEmpty) {
          topic['boundaries'] = topicBoundaries;
        }

        // 概要（summaries + summary topics）
        final topicSummaries = <Map<String, dynamic>>[];
        final summaryTopics = <Map<String, dynamic>>[];
        for (final s in sheet.summaries) {
          if (s.parentId != node.id) continue;
          final indices = <int>[];
          for (final cid in s.childIds) {
            final idx = attachedIds.indexOf(cid);
            if (idx >= 0) indices.add(idx);
          }
          if (indices.isEmpty) continue;
          indices.sort();
          final sumTopicId = 'sum_topic_${s.id}';
          summaryTopics.add(<String, dynamic>{
            'id': sumTopicId,
            'class': 'topic',
            'title': s.title,
          });
          topicSummaries.add(<String, dynamic>{
            'id': s.id,
            'range': '(${indices.first},${indices.last})',
            'topicId': sumTopicId,
          });
        }
        if (summaryTopics.isNotEmpty) {
          childrenObj['summary'] = summaryTopics;
          topic['summaries'] = topicSummaries;
        }

        if (childrenObj.isNotEmpty) {
          topic['children'] = childrenObj;
        }
        return topic;
      }

      final rootTopic = buildTopic(root, isRoot: true);

      final rels = <Map<String, dynamic>>[];
      for (final rel in sheet.relationships) {
        final end1 = nodeToXmindId[rel.sourceNodeId];
        final end2 = nodeToXmindId[rel.targetNodeId];
        if (end1 == null || end2 == null || end1 == end2) continue;
        rels.add(<String, dynamic>{
          'id': rel.id,
          'end1Id': end1,
          'end2Id': end2,
          if (rel.label.isNotEmpty) 'title': rel.label,
        });
      }

      contentSheets.add(<String, dynamic>{
        'id': sheet.id,
        'class': 'sheet',
        'title': sheet.title.trim().isEmpty ? '画布 ${sIdx + 1}' : sheet.title,
        'rootTopic': rootTopic,
        if (rels.isNotEmpty) 'relationships': rels,
      });
    }

    final manifest = <String, dynamic>{
      'file-entries': <String, dynamic>{
        'content.json': <String, dynamic>{},
        'metadata.json': <String, dynamic>{},
      },
    };
    final metadata = <String, dynamic>{
      'creator': <String, String>{
        'name': 'ExMind',
        'version': '1.0.0',
      },
      'activeSheetId': project.activeSheetId,
    };

    final archive = Archive()
      ..addFile(ArchiveFile.string('content.json', jsonEncode(contentSheets)))
      ..addFile(ArchiveFile.string('manifest.json', jsonEncode(manifest)))
      ..addFile(ArchiveFile.string('metadata.json', jsonEncode(metadata)));
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  /// 解析 `.xmind` 压缩包字节流：同时支持新版 JSON (`content.json`) 与旧版 XML (`content.xml`) 格式。
  static MindMapProject importProjectFromXmindBytes(
    Uint8List bytes, {
    String fallbackName = '导入的导图',
  }) {
    final archive = decodeZipArchiveBounded(bytes);
    final budget = ZipBudgetTracker();
    ArchiveFile? jsonEntry;
    ArchiveFile? xmlEntry;
    ArchiveFile? metaEntry;
    for (final f in archive) {
      if (!f.isFile) continue;
      final lower = f.name.toLowerCase();
      if (lower == 'content.json' || lower.endsWith('/content.json')) {
        jsonEntry = f;
      } else if (lower == 'content.xml' || lower.endsWith('/content.xml')) {
        xmlEntry = f;
      } else if (lower == 'metadata.json' || lower.endsWith('/metadata.json')) {
        metaEntry = f;
      }
    }

    String? preferredActiveSheetId;
    if (metaEntry != null) {
      try {
        final metaText = utf8.decode(
          readZipEntryBytesBounded(metaEntry, budget: budget),
          allowMalformed: true,
        );
        final metaDecoded = jsonDecode(metaText);
        if (metaDecoded is Map) {
          final active = metaDecoded['activeSheetId']?.toString().trim();
          if (active != null && active.isNotEmpty) {
            preferredActiveSheetId = active;
          }
        }
      } catch (_) {
        // 忽略格式异常的可选 metadata.json
      }
    }

    if (jsonEntry != null) {
      final text = utf8.decode(
        readZipEntryBytesBounded(jsonEntry, budget: budget),
        allowMalformed: true,
      );
      return _parseArchiveContentJson(
        text,
        fallbackName: fallbackName,
        preferredActiveSheetId: preferredActiveSheetId,
      );
    }
    if (xmlEntry != null) {
      final text = utf8.decode(
        readZipEntryBytesBounded(xmlEntry, budget: budget),
        allowMalformed: true,
      );
      return _parseArchiveContentXml(text, fallbackName: fallbackName);
    }
    throw const FormatException('无法在 .xmind 文件中找到 content.json 或 content.xml');
  }

  static MindMapProject _parseArchiveContentJson(
    String jsonText, {
    required String fallbackName,
    String? preferredActiveSheetId,
  }) {
    final decoded = jsonDecode(jsonText);
    final rawSheetMaps = <Map<String, dynamic>>[];
    if (decoded is List) {
      for (final item in decoded) {
        if (item is Map) {
          final map = Map<String, dynamic>.from(item);
          if (map['rootTopic'] is Map) {
            rawSheetMaps.add(map);
          }
        }
      }
    } else if (decoded is Map) {
      final map = Map<String, dynamic>.from(decoded);
      if (map['rootTopic'] is Map) {
        rawSheetMaps.add(map);
      }
    }
    if (rawSheetMaps.isEmpty) {
      throw const FormatException('.xmind content.json 缺少有效的 rootTopic');
    }

    final now = DateTime.now().toUtc();
    final parsedSheets = <MindCanvasSheet>[];
    final usedSheetIds = <String>{};

    for (var sIdx = 0; sIdx < rawSheetMaps.length; sIdx++) {
      final sheet = rawSheetMaps[sIdx];
      var sheetId = (sheet['id']?.toString() ?? '').trim();
      if (sheetId.isEmpty) sheetId = 'sheet_${sIdx + 1}';
      if (!usedSheetIds.add(sheetId)) {
        sheetId = 'sheet_${sIdx + 1}_${_uuid.v4().substring(0, 6)}';
        usedSheetIds.add(sheetId);
      }
      final rawSheetTitle = (sheet['title']?.toString() ?? '').trim();
      final sheetTitle =
          rawSheetTitle.isNotEmpty ? rawSheetTitle : '画布 ${sIdx + 1}';

      parsedSheets.add(
        _parseXmindJsonSheet(
          sheet,
          sheetId: sheetId,
          sheetTitle: sheetTitle,
          fallbackName: sIdx == 0 ? fallbackName : sheetTitle,
          now: now,
        ),
      );
    }

    final activeSheet = (preferredActiveSheetId != null
            ? parsedSheets.where((s) => s.id == preferredActiveSheetId).firstOrNull
            : null) ??
        parsedSheets.first;
    final rootTitle = activeSheet.nodes[activeSheet.rootNodeId]?.title ?? '';

    return MindMapProject(
      id: 'proj_${_uuid.v4().substring(0, 8)}',
      name: rootTitle.isNotEmpty
          ? rootTitle
          : (activeSheet.title.isNotEmpty ? activeSheet.title : fallbackName),
      rootNodeId: activeSheet.rootNodeId,
      nodes: activeSheet.nodes,
      relationships: activeSheet.relationships,
      boundaries: activeSheet.boundaries,
      summaries: activeSheet.summaries,
      activeSheetId: activeSheet.id,
      sheets: parsedSheets.length > 1 ? parsedSheets : const <MindCanvasSheet>[],
      createdAt: now,
      updatedAt: now,
    );
  }

  static MindCanvasSheet _parseXmindJsonSheet(
    Map<String, dynamic> sheet, {
    required String sheetId,
    required String sheetTitle,
    required String fallbackName,
    required DateTime now,
  }) {
    final nodes = <String, MindNode>{};
    final childrenMap = <String, List<String>>{};
    final sourceToNodeId = <String, String>{};
    final boundaries = <MindBoundary>[];
    final summaries = <MindSummary>[];

    String parseTopic(
      Map<String, dynamic> topic, {
      required String? parentId,
      bool isRoot = false,
      bool isFloating = false,
      int floatingIndex = 0,
      int depth = 0,
    }) {
      if (depth > 128) {
        throw const FormatException('导图层级过深（超过 128 层）');
      }
      final id = isRoot ? 'root' : 'node_${_uuid.v4().substring(0, 8)}';
      final rawId = topic['id']?.toString();
      if (rawId != null && rawId.isNotEmpty) {
        sourceToNodeId[rawId] = id;
      }
      final title = (topic['title']?.toString() ?? '').trim();
      final notePlain = ((topic['notes'] as Map?)?['plain'] as Map?)?['content']
              ?.toString() ??
          '';

      var isTask = false;
      var isDone = false;
      var isDeliverable = false;
      final markers = topic['markers'] as List<dynamic>? ?? const <dynamic>[];
      for (final m in markers) {
        final mid = (m is Map ? m['markerId']?.toString() : null) ?? '';
        if (mid.startsWith('task-')) {
          isTask = true;
          if (mid == 'task-done') isDone = true;
        }
        if (mid.startsWith('star-')) {
          isDeliverable = true;
        }
      }

      Offset? freePos;
      if (isFloating) {
        final pos = topic['position'] as Map?;
        final px = (pos?['x'] as num?)?.toDouble();
        final py = (pos?['y'] as num?)?.toDouble();
        freePos = (px != null && py != null)
            ? Offset(px, py)
            : Offset(260.0, -140.0 + floatingIndex * 90.0);
      }

      final safeHref = _safeExportUrl(topic['href']?.toString());
      final nodeKind = safeHref != null ? NodeKind.link : NodeKind.topic;
      final nodePayload = safeHref != null
          ? NodePayload(
              linkUrl: safeHref,
              linkDomain: Uri.tryParse(safeHref)?.host,
            )
          : null;

      nodes[id] = MindNode(
        id: id,
        parentId: parentId,
        title: title.isEmpty ? (isRoot ? fallbackName : '主题') : title,
        kind: nodeKind,
        payload: nodePayload,
        isTask: isTask,
        isDone: isDone,
        isDeliverable: isDeliverable,
        note: notePlain.trim(),
        freePosition: freePos,
        style: isFloating
            ? const NodeStyle(edgeStyle: EdgeStyle.none)
            : const NodeStyle(),
        createdAt: now,
        updatedAt: now,
      );
      childrenMap[id] = <String>[];

      final rawChildren = topic['children'] as Map?;
      final attached =
          rawChildren?['attached'] as List<dynamic>? ?? const <dynamic>[];
      final attachedIds = <String>[];
      for (final c in attached) {
        if (c is Map) {
          final cid = parseTopic(
            Map<String, dynamic>.from(c),
            parentId: id,
            depth: depth + 1,
          );
          childrenMap[id]!.add(cid);
          attachedIds.add(cid);
        }
      }

      // 自由主题（detached）挂载在根节点下并设为无线条自由定位
      final detached =
          rawChildren?['detached'] as List<dynamic>? ?? const <dynamic>[];
      for (var i = 0; i < detached.length; i++) {
        final d = detached[i];
        if (d is Map) {
          final did = parseTopic(
            Map<String, dynamic>.from(d),
            parentId: 'root',
            isFloating: true,
            floatingIndex: i,
            depth: depth + 1,
          );
          childrenMap.putIfAbsent('root', () => <String>[]).add(did);
        }
      }

      // 解析外框（boundaries）
      final rawBounds =
          topic['boundaries'] as List<dynamic>? ?? const <dynamic>[];
      for (final b in rawBounds) {
        if (b is! Map) continue;
        final range = b['range']?.toString() ?? '';
        final targetIds = _sliceRange(attachedIds, range);
        if (targetIds.isEmpty) continue;
        boundaries.add(
          MindBoundary(
            id: 'bnd_${_uuid.v4().substring(0, 8)}',
            nodeIds: targetIds,
            title: (b['title']?.toString() ?? '外框分组').trim().isEmpty
                ? '外框分组'
                : b['title'].toString().trim(),
          ),
        );
      }

      // 解析概要（summaries + summary topics）
      final summaryTopics =
          rawChildren?['summary'] as List<dynamic>? ?? const <dynamic>[];
      final summaryTopicTitles = <String, String>{};
      for (final st in summaryTopics) {
        if (st is Map && st['id'] != null) {
          summaryTopicTitles[st['id'].toString()] =
              (st['title']?.toString() ?? '概要').trim();
        }
      }
      final rawSums =
          topic['summaries'] as List<dynamic>? ?? const <dynamic>[];
      for (final s in rawSums) {
        if (s is! Map) continue;
        final range = s['range']?.toString() ?? '';
        final targetIds = _sliceRange(attachedIds, range);
        if (targetIds.isEmpty) continue;
        final refTopicId = s['topicId']?.toString();
        final sumTitle =
            (refTopicId != null ? summaryTopicTitles[refTopicId] : null) ?? '概要';
        summaries.add(
          MindSummary(
            id: 'sum_${_uuid.v4().substring(0, 8)}',
            parentId: id,
            childIds: targetIds,
            title: sumTitle.isEmpty ? '概要' : sumTitle,
          ),
        );
      }

      return id;
    }

    final rootTopic = Map<String, dynamic>.from(sheet['rootTopic'] as Map);
    final rootId = parseTopic(rootTopic, parentId: null, isRoot: true);

    // 解析跨分支联系线（relationships）
    final relationships = <MindRelationship>[];
    final rawRels =
        sheet['relationships'] as List<dynamic>? ?? const <dynamic>[];
    for (final r in rawRels) {
      if (r is! Map) continue;
      final end1 = sourceToNodeId[r['end1Id']?.toString()];
      final end2 = sourceToNodeId[r['end2Id']?.toString()];
      if (end1 == null || end2 == null || end1 == end2) continue;
      relationships.add(
        MindRelationship(
          id: 'rel_${_uuid.v4().substring(0, 8)}',
          sourceNodeId: end1,
          targetNodeId: end2,
          label: (r['title']?.toString() ?? '').trim(),
        ),
      );
    }

    final finalNodes = <String, MindNode>{
      for (final entry in nodes.entries)
        entry.key: entry.value.copyWith(
          childrenIds: childrenMap[entry.key] ?? const <String>[],
        ),
    };

    return MindCanvasSheet(
      id: sheetId,
      title: sheetTitle,
      rootNodeId: rootId,
      nodes: finalNodes,
      relationships: relationships,
      boundaries: boundaries,
      summaries: summaries,
    );
  }

  static List<String> _sliceRange(List<String> ids, String range) {
    final m = RegExp(r'\((\d+),(\d+)\)').firstMatch(range);
    if (m == null || ids.isEmpty) return const <String>[];
    final start = int.tryParse(m.group(1)!) ?? 0;
    final end = int.tryParse(m.group(2)!) ?? 0;
    final s = start.clamp(0, ids.length - 1);
    final e = end.clamp(s, ids.length - 1);
    return ids.sublist(s, e + 1);
  }

  /// 轻量解析旧版 `.xmind` 归档 `content.xml` 中的 `<topic>` 嵌套树结构。
  static MindMapProject _parseArchiveContentXml(
    String xml, {
    required String fallbackName,
  }) {
    final now = DateTime.now().toUtc();
    final nodes = <String, MindNode>{};
    final childrenMap = <String, List<String>>{};
    final topicStack = <String>[];
    final topicHasTitle = <String>{};
    String? rootId;

    final tagRe = RegExp(
      r'<(/?)(topic|title|boundary|relationship|summary|notes|labels)\b[^>]*>|([^<]+)',
      caseSensitive: false,
    );
    var inTitle = false;
    var ignoredDepth = 0;
    final titleBuf = StringBuffer();

    for (final m in tagRe.allMatches(xml)) {
      final rawMatch = m.group(0)!;
      final isClosing = m.group(1) == '/';
      final tagName = m.group(2)?.toLowerCase();
      final textChunk = m.group(3);
      final isSelfClosing =
          tagName != null && !isClosing && rawMatch.trimRight().endsWith('/>');

      if (tagName == 'boundary' ||
          tagName == 'relationship' ||
          tagName == 'summary' ||
          tagName == 'notes' ||
          tagName == 'labels') {
        if (!isClosing && !isSelfClosing) {
          ignoredDepth++;
        } else if (isClosing && ignoredDepth > 0) {
          ignoredDepth--;
        }
      } else if (tagName == 'topic') {
        if (!isClosing) {
          final isRoot = rootId == null;
          final id = isRoot ? 'root' : 'node_${_uuid.v4().substring(0, 8)}';
          final parentId = topicStack.isEmpty ? null : topicStack.last;
          rootId ??= id;
          nodes[id] = MindNode(
            id: id,
            parentId: parentId,
            title: isRoot ? fallbackName : '主题',
            createdAt: now,
            updatedAt: now,
          );
          childrenMap[id] = <String>[];
          if (parentId != null) {
            childrenMap[parentId]!.add(id);
          }
          if (!isSelfClosing) {
            topicStack.add(id);
          }
        } else if (topicStack.isNotEmpty) {
          topicStack.removeLast();
        }
      } else if (tagName == 'title') {
        if (!isClosing) {
          if (ignoredDepth == 0 && !isSelfClosing) {
            inTitle = true;
            titleBuf.clear();
          }
        } else if (inTitle) {
          inTitle = false;
          if (ignoredDepth == 0 && topicStack.isNotEmpty) {
            final curId = topicStack.last;
            if (!topicHasTitle.contains(curId)) {
              final decodedTitle = _unescapeXml(titleBuf.toString()).trim();
              if (decodedTitle.isNotEmpty) {
                nodes[curId] = nodes[curId]!.copyWith(title: decodedTitle);
                topicHasTitle.add(curId);
              }
            }
          }
        }
      } else if (textChunk != null && inTitle && ignoredDepth == 0) {
        titleBuf.write(textChunk);
      }
    }

    if (rootId == null || !nodes.containsKey(rootId)) {
      throw const FormatException('无法从 .xmind XML 解析有效主题');
    }
    final finalNodes = <String, MindNode>{
      for (final entry in nodes.entries)
        entry.key: entry.value.copyWith(
          childrenIds: childrenMap[entry.key] ?? const <String>[],
        ),
    };
    return MindMapProject(
      id: 'proj_${_uuid.v4().substring(0, 8)}',
      name: finalNodes[rootId]!.title,
      rootNodeId: rootId,
      nodes: finalNodes,
      createdAt: now,
      updatedAt: now,
    );
  }

  static String _unescapeXml(String input) {
    return input
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&amp;', '&');
  }
}
