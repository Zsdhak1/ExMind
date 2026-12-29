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

  /// 将项目导出为结构清晰的标准 Markdown 文档。
  static String exportProjectToMarkdown(MindMapProject project) {
    final buf = StringBuffer();
    final root = project.rootNode;
    if (root == null) return '';

    final visited = <String>{};
    void writeNode(String nodeId, int depth) {
      if (!visited.add(nodeId)) return;
      final node = project.nodes[nodeId];
      if (node == null) return;

      final cleanTitle = node.title.replaceAll('\r\n', '\n').trim();
      final lines = cleanTitle.split('\n');
      final firstLine = lines.isEmpty ? '未命名主题' : lines.first.trim();
      final extraLines = lines.length > 1 ? lines.sublist(1) : const <String>[];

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

      if (node.kind == NodeKind.link &&
          (node.payload?.linkUrl?.trim().isNotEmpty ?? false)) {
        buf.writeln('$metaIndent> 链接: ${node.payload!.linkUrl!.trim()}');
      }
      if (node.kind == NodeKind.checklist) {
        for (final item in node.payload?.checklistItems ?? const <NodeChecklistItem>[]) {
          buf.writeln('$metaIndent- [${item.isDone ? 'x' : ' '}] ${item.text}');
        }
      }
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

    if (project.relationships.isNotEmpty) {
      buf.writeln();
      buf.writeln('---');
      buf.writeln('## 跨分支联系');
      for (final rel in project.relationships) {
        final src = project.nodes[rel.sourceNodeId]?.title.replaceAll('\n', ' ') ??
            rel.sourceNodeId;
        final dst = project.nodes[rel.targetNodeId]?.title.replaceAll('\n', ' ') ??
            rel.targetNodeId;
        final label = rel.label.isEmpty ? '关联' : rel.label;
        buf.writeln('- $src --($label)--> $dst');
      }
    }
    return buf.toString();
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
        FilePathSecurity.sanitizeProjectJsonForUntrustedInput(decoded);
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

  /// 从标准 Markdown（支持 `#` 标题层级与 `-`/`*`/`1.` 缩进列表及 `[x]` 任务）导入为新项目。
  static MindMapProject importProjectFromMarkdown(
    String markdown, {
    String fallbackTitle = '导入的 Markdown 导图',
  }) {
    final now = DateTime.now().toUtc();
    final rawLines = markdown.replaceAll('\r\n', '\n').split('\n');

    final nodes = <String, MindNode>{};
    final childrenMap = <String, List<String>>{};
    final noteMap = <String, List<String>>{};

    String? rootId;
    // 栈项：(depth, nodeId)
    final stack = <(int, String)>[];
    String? lastNodeId;
    var lastHeadingDepth = 0;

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
    }

    final headingRe = RegExp(r'^(#{1,6})\s+(.+)$');
    final listRe = RegExp(r'^(\s*)(?:[-*+]|\d+\.)\s+(.+)$');
    final taskRe = RegExp(r'^\[([ xX])\]\s+(.+)$');

    for (final raw in rawLines) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty || trimmed == '---') continue;

      if (trimmed.startsWith('>') && lastNodeId != null) {
        final noteLine = trimmed.substring(1).trim();
        noteMap.putIfAbsent(lastNodeId!, () => <String>[]).add(noteLine);
        continue;
      }

      final hMatch = headingRe.firstMatch(trimmed);
      if (hMatch != null) {
        final level = hMatch.group(1)!.length;
        final text = hMatch.group(2)!.trim();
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
        continue;
      }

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
        final isDeliverable = text.startsWith('⭐');
        if (isDeliverable) {
          text = text.substring(1).trim();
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
          createdAt: now,
          updatedAt: now,
        );
        childrenMap[parentId]!.add(id);
        childrenMap[id] = <String>[];
        stack.add((depth, id));
        lastNodeId = id;
        continue;
      }

      // 普通段落：若尚无根节点则作根标题，否则挂为子节点或追加备注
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
      }
    }

    ensureRoot(fallbackTitle);

    final finalNodes = <String, MindNode>{};
    for (final entry in nodes.entries) {
      final notes = noteMap[entry.key];
      finalNodes[entry.key] = entry.value.copyWith(
        childrenIds: childrenMap[entry.key] ?? const <String>[],
        note: notes == null ? entry.value.note : notes.join('\n'),
      );
    }

    final rootTitle = finalNodes[rootId!]!.title;
    return MindMapProject(
      id: 'proj_${_uuid.v4().substring(0, 8)}',
      name: rootTitle.isEmpty ? fallbackTitle : rootTitle,
      rootNodeId: rootId!,
      nodes: finalNodes,
      createdAt: now,
      updatedAt: now,
    );
  }

  /// 解析 `.xmind` 压缩包字节流：同时支持新版 JSON (`content.json`) 与旧版 XML (`content.xml`) 格式。
  static MindMapProject importProjectFromXmindBytes(
    Uint8List bytes, {
    String fallbackName = '导入的导图',
  }) {
    final archive = decodeZipArchiveBounded(bytes);
    ArchiveFile? jsonEntry;
    ArchiveFile? xmlEntry;
    for (final f in archive) {
      if (!f.isFile) continue;
      final lower = f.name.toLowerCase();
      if (lower == 'content.json' || lower.endsWith('/content.json')) {
        jsonEntry = f;
      } else if (lower == 'content.xml' || lower.endsWith('/content.xml')) {
        xmlEntry = f;
      }
    }

    if (jsonEntry != null) {
      final text = utf8.decode(
        readZipEntryBytesBounded(jsonEntry),
        allowMalformed: true,
      );
      return _parseArchiveContentJson(text, fallbackName: fallbackName);
    }
    if (xmlEntry != null) {
      final text = utf8.decode(
        readZipEntryBytesBounded(xmlEntry),
        allowMalformed: true,
      );
      return _parseArchiveContentXml(text, fallbackName: fallbackName);
    }
    throw const FormatException('无法在 .xmind 文件中找到 content.json 或 content.xml');
  }

  static MindMapProject _parseArchiveContentJson(
    String jsonText, {
    required String fallbackName,
  }) {
    final decoded = jsonDecode(jsonText);
    Map<String, dynamic>? sheet;
    if (decoded is List && decoded.isNotEmpty && decoded.first is Map) {
      sheet = Map<String, dynamic>.from(decoded.first as Map);
    } else if (decoded is Map) {
      sheet = Map<String, dynamic>.from(decoded);
    }
    if (sheet == null || sheet['rootTopic'] is! Map) {
      throw const FormatException('.xmind content.json 缺少有效的 rootTopic');
    }

    final now = DateTime.now().toUtc();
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

      nodes[id] = MindNode(
        id: id,
        parentId: parentId,
        title: title.isEmpty ? (isRoot ? fallbackName : '主题') : title,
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
    final sheetTitle = (sheet['title']?.toString() ?? '').trim();
    final rootTitle = finalNodes[rootId]!.title;

    return MindMapProject(
      id: 'proj_${_uuid.v4().substring(0, 8)}',
      name: rootTitle.isNotEmpty
          ? rootTitle
          : (sheetTitle.isNotEmpty ? sheetTitle : fallbackName),
      rootNodeId: rootId,
      nodes: finalNodes,
      relationships: relationships,
      boundaries: boundaries,
      summaries: summaries,
      createdAt: now,
      updatedAt: now,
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
