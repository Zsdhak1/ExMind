import 'dart:math' as math;

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../canvas/markdown_node_content.dart';
import '../models/internal_node_link.dart';
import '../models/mind_map_project.dart';
import '../models/project_index.dart';
import '../state/mind_map_controller.dart';

enum GlobalSearchFilter { all, titles, notes, tasks, files }

class GlobalSearchHit {
  const GlobalSearchHit({
    required this.projectId,
    required this.projectName,
    required this.sheetId,
    required this.sheetTitle,
    required this.nodeId,
    required this.nodeTitle,
    required this.fieldLabel,
    required this.snippet,
    required this.matchStart,
    required this.matchEnd,
    required this.isTask,
    required this.isDone,
    required this.isActiveProject,
    required this.score,
  });

  final String projectId;
  final String projectName;
  final String sheetId;
  final String sheetTitle;
  final String nodeId;
  final String nodeTitle;
  final String fieldLabel;
  final String snippet;
  final int matchStart;
  final int matchEnd;
  final bool isTask;
  final bool isDone;
  final bool isActiveProject;
  final int score;
}

/// 内部链接解析结果（指向跨画布/跨项目的目标节点）。
class ResolvedNodeLinkTarget {
  const ResolvedNodeLinkTarget({
    required this.projectId,
    required this.projectName,
    required this.sheetId,
    required this.sheetTitle,
    required this.nodeId,
    required this.nodeTitle,
    required this.isActiveProject,
  });

  final String projectId;
  final String projectName;
  final String sheetId;
  final String sheetTitle;
  final String nodeId;
  final String nodeTitle;
  final bool isActiveProject;
}

/// 指向当前选中节点的反向链接条目。
class NodeBacklinkItem {
  const NodeBacklinkItem({
    required this.sourceProjectId,
    required this.sourceProjectName,
    required this.sourceSheetId,
    required this.sourceSheetTitle,
    required this.sourceNodeId,
    required this.sourceNodeTitle,
    required this.snippet,
    required this.linkText,
    required this.isActiveProject,
  });

  final String sourceProjectId;
  final String sourceProjectName;
  final String sourceSheetId;
  final String sourceSheetTitle;
  final String sourceNodeId;
  final String sourceNodeTitle;
  final String snippet;
  final String linkText;
  final bool isActiveProject;

  ResolvedNodeLinkTarget toNavigationTarget() {
    return ResolvedNodeLinkTarget(
      projectId: sourceProjectId,
      projectName: sourceProjectName,
      sheetId: sourceSheetId,
      sheetTitle: sourceSheetTitle,
      nodeId: sourceNodeId,
      nodeTitle: sourceNodeTitle,
      isActiveProject: isActiveProject,
    );
  }
}

class _CachedSearchNode {
  const _CachedSearchNode({
    required this.sheetId,
    required this.sheetTitle,
    required this.nodeId,
    required this.nodeTitle,
    required this.plainTitleLower,
    required this.isTask,
    required this.isDone,
    required this.normalizedTitle,
    required this.checklistTexts,
    required this.fileTexts,
    required this.normalizedNote,
    required this.rawNote,
    required this.outgoingLinks,
    required this.notePayloadFields,
  });

  final String sheetId;
  final String sheetTitle;
  final String nodeId;
  final String nodeTitle;
  final String plainTitleLower;
  final bool isTask;
  final bool isDone;
  final String normalizedTitle;
  final List<String> checklistTexts;
  final List<String> fileTexts;
  final String normalizedNote;
  final String rawNote;
  final List<ParsedInternalNodeLink> outgoingLinks;
  final List<({String label, String text})> notePayloadFields;
}

class _CachedProjectSearch {
  const _CachedProjectSearch({
    required this.projectId,
    required this.projectName,
    required this.summaryName,
    required this.updatedAt,
    required this.revision,
    required this.nodes,
    this.sourceProject,
  });

  final String projectId;
  final String projectName;
  final String summaryName;
  final DateTime updatedAt;
  final int revision;
  final List<_CachedSearchNode> nodes;
  final MindMapProject? sourceProject;
}

class _ControllerSearchCache {
  final Map<String, _CachedProjectSearch> entries =
      <String, _CachedProjectSearch>{};
  _CachedProjectSearch? activeEntry;
  int totalNodes = 0;
}

class GlobalSearchService {
  static final _spaces = RegExp(r'\s+');
  static const int _maxConcurrentLoads = 5;
  static const int _maxCachedProjects = 48;
  static const int _maxCachedNodes = 60000;

  static final Expando<_ControllerSearchCache> _cacheByController =
      Expando<_ControllerSearchCache>('globalSearchCache');

  @visibleForTesting
  static int debugActiveBuildCount = 0;

  @visibleForTesting
  static int debugCachedEntryCount(MindMapController controller) =>
      _cacheByController[controller]?.entries.length ?? 0;

  @visibleForTesting
  static bool debugHasActiveEntry(MindMapController controller) =>
      _cacheByController[controller]?.activeEntry != null;

  @visibleForTesting
  static List<String> debugCachedProjectIds(MindMapController controller) =>
      _cacheByController[controller]?.entries.keys.toList(growable: false) ??
      const <String>[];

  static _ControllerSearchCache _cacheFor(MindMapController controller) {
    return _cacheByController[controller] ??= _ControllerSearchCache();
  }

  static void _removeEntry(_ControllerSearchCache cache, String projectId) {
    final removed = cache.entries.remove(projectId);
    if (removed != null) {
      cache.totalNodes -= removed.nodes.length;
    }
  }

  static void _touchEntry(
    _ControllerSearchCache cache,
    String projectId,
    _CachedProjectSearch entry,
  ) {
    cache.entries.remove(projectId);
    cache.entries[projectId] = entry;
  }

  static void _putEntry(
    _ControllerSearchCache cache,
    String projectId,
    _CachedProjectSearch entry,
  ) {
    _removeEntry(cache, projectId);
    cache.entries[projectId] = entry;
    cache.totalNodes += entry.nodes.length;
    while (cache.entries.length > _maxCachedProjects ||
        cache.totalNodes > _maxCachedNodes) {
      if (cache.entries.isEmpty) break;
      final oldestKey = cache.entries.keys.first;
      _removeEntry(cache, oldestKey);
    }
  }

  /// 移除指定项目的搜索缓存（如快照恢复、重命名、拉取更新或删除项目时）。
  static void invalidateProjectCache(
    MindMapController controller,
    String projectId,
  ) {
    final cache = _cacheByController[controller];
    if (cache == null) return;
    _removeEntry(cache, projectId);
    if (cache.activeEntry?.projectId == projectId) {
      cache.activeEntry = null;
    }
  }

  /// 清空指定控制器的全部搜索缓存（如重载工作区或释放控制器时）。
  static void clearCache(MindMapController controller) {
    final cache = _cacheByController[controller];
    if (cache == null) return;
    cache.entries.clear();
    cache.totalNodes = 0;
    cache.activeEntry = null;
  }

  static String _normalize(String? value) {
    if (value == null || value.isEmpty) return '';
    return value.replaceAll(_spaces, ' ').trim();
  }

  static _CachedProjectSearch _buildProjectIndex(
    MindMapProject project, {
    required DateTime updatedAt,
    required String summaryName,
    required int revision,
    MindMapProject? sourceProject,
  }) {
    final entries = <_CachedSearchNode>[];
    for (final sheet in project.resolvedSheets) {
      for (final node in sheet.nodes.values) {
        final payload = node.payload;

        List<String> checklistTexts = const <String>[];
        final rawChecklist = payload?.checklistItems;
        if (rawChecklist != null && rawChecklist.isNotEmpty) {
          final list = <String>[];
          for (final item in rawChecklist) {
            final clean = _normalize(item.text);
            if (clean.isNotEmpty) list.add(clean);
          }
          if (list.isNotEmpty) checklistTexts = list;
        }

        List<String> fileTexts = const <String>[];
        final refName = _normalize(payload?.fileRef?.name);
        if (refName.isNotEmpty || node.attachments.isNotEmpty) {
          final list = <String>[];
          if (refName.isNotEmpty) list.add(refName);
          for (final file in node.attachments) {
            final name = _normalize(file.name);
            if (name.isNotEmpty) list.add(name);
            final localPath = _normalize(file.localPath);
            if (localPath.isNotEmpty) list.add(localPath);
            final webUrl = _normalize(file.webFallbackUrl);
            if (webUrl.isNotEmpty) list.add(webUrl);
          }
          if (list.isNotEmpty) fileTexts = list;
        }

        List<({String label, String text})> notePayloadFields =
            const <({String label, String text})>[];
        if (payload != null ||
            node.customProps.isNotEmpty ||
            node.tags.isNotEmpty) {
          final list = <({String label, String text})>[];
          final code = _normalize(payload?.codeContent);
          if (code.isNotEmpty) list.add((label: '代码', text: code));
          final linkUrl = _normalize(payload?.linkUrl);
          if (linkUrl.isNotEmpty) list.add((label: '链接', text: linkUrl));
          final linkDesc = _normalize(payload?.linkDescription);
          if (linkDesc.isNotEmpty) list.add((label: '链接', text: linkDesc));
          for (final tag in node.tags) {
            final cleanTag = _normalize(tag);
            if (cleanTag.isNotEmpty) list.add((label: '标签', text: cleanTag));
          }
          for (final entry in node.customProps.entries) {
            final k = _normalize(entry.key);
            if (k.isNotEmpty) list.add((label: '属性', text: k));
            final v = _normalize(entry.value);
            if (v.isNotEmpty) list.add((label: '属性', text: v));
          }
          if (list.isNotEmpty) notePayloadFields = list;
        }

        final plainTitle = _normalize(
          stripMarkdownToPlainText(extractPlainFirstLine(node.title)),
        ).toLowerCase();
        final outgoingLinks = extractInternalNodeLinks(node.note);

        entries.add(
          _CachedSearchNode(
            sheetId: sheet.id,
            sheetTitle: sheet.title,
            nodeId: node.id,
            nodeTitle: node.title,
            plainTitleLower: plainTitle,
            isTask: node.isTask,
            isDone: node.isDone,
            normalizedTitle: _normalize(node.title),
            checklistTexts: checklistTexts,
            fileTexts: fileTexts,
            normalizedNote: _normalize(node.note),
            rawNote: node.note,
            outgoingLinks: outgoingLinks,
            notePayloadFields: notePayloadFields,
          ),
        );
      }
    }
    return _CachedProjectSearch(
      projectId: project.id,
      projectName: project.name,
      summaryName: summaryName,
      updatedAt: updatedAt,
      revision: revision,
      nodes: entries,
      sourceProject: sourceProject,
    );
  }

  static void _searchProjectIndex(
    _CachedProjectSearch project, {
    required RegExp pattern,
    required GlobalSearchFilter filter,
    required bool isActiveProject,
    required List<GlobalSearchHit> hits,
  }) {
    final all = filter == GlobalSearchFilter.all;
    final titles = filter == GlobalSearchFilter.titles;
    final tasks = filter == GlobalSearchFilter.tasks;
    final files = filter == GlobalSearchFilter.files;
    final notes = filter == GlobalSearchFilter.notes;

    for (final node in project.nodes) {
      // 按权重从高到低检查，首个命中即为该节点的最佳结果。
      bool match(String clean, String label, int weight) {
        if (clean.isEmpty) return false;
        final found = pattern.firstMatch(clean);
        if (found == null) return false;
        // 在原文上匹配，避免大小写转换改变 UTF-16 偏移。
        var start = (found.start - 24).clamp(0, clean.length);
        var end = (found.end + 24).clamp(0, clean.length);
        if (start > 0 && (clean.codeUnitAt(start) & 0xfc00) == 0xdc00) {
          start--;
        }
        if (end < clean.length && (clean.codeUnitAt(end) & 0xfc00) == 0xdc00) {
          end++;
        }
        final prefix = start > 0 ? '…' : '';
        final suffix = end < clean.length ? '…' : '';
        hits.add(
          GlobalSearchHit(
            projectId: project.projectId,
            projectName: project.projectName,
            sheetId: node.sheetId,
            sheetTitle: node.sheetTitle,
            nodeId: node.nodeId,
            nodeTitle: node.nodeTitle,
            fieldLabel: label,
            snippet: '$prefix${clean.substring(start, end)}$suffix',
            matchStart: found.start - start + prefix.length,
            matchEnd: found.end - start + prefix.length,
            isTask: node.isTask,
            isDone: node.isDone,
            isActiveProject: isActiveProject,
            score: weight + (isActiveProject ? 1 : 0),
          ),
        );
        return true;
      }

      final taskNode = tasks && node.isTask;
      if ((all || titles || taskNode) && match(node.normalizedTitle, '标题', 30)) {
        continue;
      }
      if (all || tasks) {
        var matchedChecklist = false;
        for (final text in node.checklistTexts) {
          if (match(text, '清单', 20)) {
            matchedChecklist = true;
            break;
          }
        }
        if (matchedChecklist) continue;
      }
      if (all || files) {
        var matchedFile = false;
        for (final text in node.fileTexts) {
          if (match(text, '文件', 20)) {
            matchedFile = true;
            break;
          }
        }
        if (matchedFile) continue;
      }
      if ((all || notes || taskNode) && match(node.normalizedNote, '备注', 10)) {
        continue;
      }
      if (all || notes) {
        for (final field in node.notePayloadFields) {
          if (match(field.text, field.label, 10)) {
            break;
          }
        }
      }
    }
  }

  static Future<List<GlobalSearchHit>> searchAllProjects({
    required MindMapController controller,
    required String query,
    GlobalSearchFilter filter = GlobalSearchFilter.all,
    int maxResults = 120,
    bool Function()? isCancelled,
  }) async {
    bool cancelled() => isCancelled?.call() ?? false;

    final term = query.trim().replaceAll(_spaces, ' ');
    if (term.isEmpty || maxResults <= 0 || cancelled()) return const [];
    final pattern = RegExp(
      RegExp.escape(term),
      caseSensitive: false,
      unicode: true,
    );

    final summaries = controller.projects.toList(growable: false);
    final active = controller.activeProject;
    final cache = _cacheFor(controller);

    final validIds = <String>{for (final s in summaries) s.id};
    final staleKeys = cache.entries.keys
        .where((projectId) => !validIds.contains(projectId))
        .toList(growable: false);
    for (final key in staleKeys) {
      _removeEntry(cache, key);
    }
    if (active == null || !validIds.contains(active.id)) {
      cache.activeEntry = null;
    }

    final hits = <GlobalSearchHit>[];
    final coldMisses = <ProjectSummary>[];

    for (final summary in summaries) {
      if (cancelled()) return const [];
      if (summary.id == active?.id && active != null) {
        _removeEntry(cache, summary.id);
        final cachedActive = cache.activeEntry;
        final _CachedProjectSearch liveIndex;
        if (cachedActive != null &&
            identical(cachedActive.sourceProject, active) &&
            cachedActive.projectId == active.id &&
            cachedActive.summaryName == summary.name) {
          liveIndex = cachedActive;
        } else {
          liveIndex = _buildProjectIndex(
            active,
            updatedAt: active.updatedAt,
            summaryName: summary.name,
            revision: controller.projectRevisionOf(active.id),
            sourceProject: active,
          );
          cache.activeEntry = liveIndex;
          assert(() {
            debugActiveBuildCount++;
            return true;
          }());
        }
        _searchProjectIndex(
          liveIndex,
          pattern: pattern,
          filter: filter,
          isActiveProject: true,
          hits: hits,
        );
        continue;
      }
      final currentRev = controller.projectRevisionOf(summary.id);
      final cached = cache.entries[summary.id];
      if (cached != null &&
          cached.updatedAt == summary.updatedAt &&
          cached.summaryName == summary.name &&
          cached.revision == currentRev) {
        _touchEntry(cache, summary.id, cached);
        _searchProjectIndex(
          cached,
          pattern: pattern,
          filter: filter,
          isActiveProject: false,
          hits: hits,
        );
      } else {
        coldMisses.add(summary);
      }
    }

    if (cancelled()) return const [];

    if (coldMisses.isNotEmpty) {
      final loadedIndexes = List<_CachedProjectSearch?>.filled(
        coldMisses.length,
        null,
      );
      var nextIndex = 0;
      final workerCount = math.min(_maxConcurrentLoads, coldMisses.length);
      await Future.wait<void>(
        List<Future<void>>.generate(workerCount, (_) async {
          while (!cancelled()) {
            final i = nextIndex++;
            if (i >= coldMisses.length) break;
            final summary = coldMisses[i];
            final revisionBefore = controller.projectRevisionOf(summary.id);
            final project = await controller.loadProjectSnapshot(
              summary.id,
              cachePreview: false,
            );
            if (cancelled()) break;
            if (project == null) continue;
            final index = _buildProjectIndex(
              project,
              updatedAt: summary.updatedAt,
              summaryName: summary.name,
              revision: revisionBefore,
            );
            final latestSummary = controller.findProjectSummary(summary.id);
            final revisionAfter = controller.projectRevisionOf(summary.id);
            final stillCurrentNonActive =
                controller.activeProject?.id != summary.id &&
                latestSummary != null &&
                latestSummary.isActive &&
                latestSummary.updatedAt == summary.updatedAt &&
                latestSummary.name == summary.name &&
                revisionAfter == revisionBefore;
            if (stillCurrentNonActive) {
              _putEntry(cache, summary.id, index);
            }
            loadedIndexes[i] = index;
          }
        }),
      );

      if (cancelled()) return const [];

      for (final index in loadedIndexes) {
        if (cancelled()) return const [];
        if (index == null) continue;
        _searchProjectIndex(
          index,
          pattern: pattern,
          filter: filter,
          isActiveProject: false,
          hits: hits,
        );
      }
    }

    if (cancelled()) return const [];

    hits.sort((a, b) {
      var order = b.score.compareTo(a.score);
      if (order == 0) order = a.projectName.compareTo(b.projectName);
      if (order == 0) order = a.nodeTitle.compareTo(b.nodeTitle);
      if (order == 0) order = a.projectId.compareTo(b.projectId);
      if (order == 0) order = a.sheetId.compareTo(b.sheetId);
      if (order == 0) order = a.nodeId.compareTo(b.nodeId);
      return order;
    });
    return hits.take(maxResults).toList(growable: false);
  }

  /// 收集当前已就绪（当前活动项目 + 缓存命中）的全部项目索引；同步无 I/O，用于实时断链样式判断。
  static List<({_CachedProjectSearch index, bool isActiveProject})>
      _collectLoadedProjectIndexes(MindMapController controller) {
    final summaries = controller.projects.toList(growable: false);
    final active = controller.activeProject;
    final cache = _cacheFor(controller);
    final result = <({_CachedProjectSearch index, bool isActiveProject})>[];

    if (active != null) {
      final summaryName =
          controller.findProjectSummary(active.id)?.name ?? active.name;
      final cachedActive = cache.activeEntry;
      final _CachedProjectSearch liveIndex;
      if (cachedActive != null &&
          identical(cachedActive.sourceProject, active) &&
          cachedActive.projectId == active.id &&
          cachedActive.summaryName == summaryName) {
        liveIndex = cachedActive;
      } else {
        liveIndex = _buildProjectIndex(
          active,
          updatedAt: active.updatedAt,
          summaryName: summaryName,
          revision: controller.projectRevisionOf(active.id),
          sourceProject: active,
        );
        cache.activeEntry = liveIndex;
      }
      result.add((index: liveIndex, isActiveProject: true));
    }

    for (final summary in summaries) {
      if (summary.id == active?.id) continue;
      final currentRev = controller.projectRevisionOf(summary.id);
      final cached = cache.entries[summary.id];
      if (cached != null &&
          cached.updatedAt == summary.updatedAt &&
          cached.summaryName == summary.name &&
          cached.revision == currentRev) {
        result.add((index: cached, isActiveProject: false));
      }
    }
    return result;
  }

  /// 加载工作区中所有项目的索引（复用 `_buildProjectIndex` 与控制器级缓存）。
  static Future<List<({_CachedProjectSearch index, bool isActiveProject})>>
      _ensureAllProjectIndexes(
    MindMapController controller, {
    bool Function()? isCancelled,
  }) async {
    bool cancelled() => isCancelled?.call() ?? false;
    final summaries = controller.projects.toList(growable: false);
    final active = controller.activeProject;
    final cache = _cacheFor(controller);

    final validIds = <String>{for (final s in summaries) s.id};
    final staleKeys = cache.entries.keys
        .where((projectId) => !validIds.contains(projectId))
        .toList(growable: false);
    for (final key in staleKeys) {
      _removeEntry(cache, key);
    }
    if (active == null || !validIds.contains(active.id)) {
      cache.activeEntry = null;
    }

    final result = <({_CachedProjectSearch index, bool isActiveProject})>[];
    final coldMisses = <ProjectSummary>[];

    if (active != null) {
      final summaryName =
          controller.findProjectSummary(active.id)?.name ?? active.name;
      _removeEntry(cache, active.id);
      final cachedActive = cache.activeEntry;
      final _CachedProjectSearch liveIndex;
      if (cachedActive != null &&
          identical(cachedActive.sourceProject, active) &&
          cachedActive.projectId == active.id &&
          cachedActive.summaryName == summaryName) {
        liveIndex = cachedActive;
      } else {
        liveIndex = _buildProjectIndex(
          active,
          updatedAt: active.updatedAt,
          summaryName: summaryName,
          revision: controller.projectRevisionOf(active.id),
          sourceProject: active,
        );
        cache.activeEntry = liveIndex;
      }
      result.add((index: liveIndex, isActiveProject: true));
    }

    for (final summary in summaries) {
      if (cancelled()) return const [];
      if (summary.id == active?.id) continue;
      final currentRev = controller.projectRevisionOf(summary.id);
      final cached = cache.entries[summary.id];
      if (cached != null &&
          cached.updatedAt == summary.updatedAt &&
          cached.summaryName == summary.name &&
          cached.revision == currentRev) {
        _touchEntry(cache, summary.id, cached);
        result.add((index: cached, isActiveProject: false));
      } else {
        coldMisses.add(summary);
      }
    }

    if (coldMisses.isNotEmpty && !cancelled()) {
      final loadedIndexes = List<_CachedProjectSearch?>.filled(
        coldMisses.length,
        null,
      );
      var nextIndex = 0;
      final workerCount = math.min(_maxConcurrentLoads, coldMisses.length);
      await Future.wait<void>(
        List<Future<void>>.generate(workerCount, (_) async {
          while (!cancelled()) {
            final i = nextIndex++;
            if (i >= coldMisses.length) break;
            final summary = coldMisses[i];
            final revisionBefore = controller.projectRevisionOf(summary.id);
            final project = await controller.loadProjectSnapshot(
              summary.id,
              cachePreview: false,
            );
            if (cancelled() || project == null) continue;
            final index = _buildProjectIndex(
              project,
              updatedAt: summary.updatedAt,
              summaryName: summary.name,
              revision: revisionBefore,
            );
            final latestSummary = controller.findProjectSummary(summary.id);
            final revisionAfter = controller.projectRevisionOf(summary.id);
            final stillCurrentNonActive =
                controller.activeProject?.id != summary.id &&
                latestSummary != null &&
                latestSummary.isActive &&
                latestSummary.updatedAt == summary.updatedAt &&
                latestSummary.name == summary.name &&
                revisionAfter == revisionBefore;
            if (stillCurrentNonActive) {
              _putEntry(cache, summary.id, index);
            }
            loadedIndexes[i] = index;
          }
        }),
      );
      if (cancelled()) return const [];
      for (final index in loadedIndexes) {
        if (index != null) {
          result.add((index: index, isActiveProject: false));
        }
      }
    }

    return result;
  }

  static ResolvedNodeLinkTarget? _resolveParsedLinkInIndexes(
    ParsedInternalNodeLink parsed,
    List<({_CachedProjectSearch index, bool isActiveProject})> indexes, {
    String? preferredSheetId,
  }) {
    if (parsed.hasExplicitTarget) {
      for (final entry in indexes) {
        if (entry.index.projectId != parsed.projectId) continue;
        for (final node in entry.index.nodes) {
          if (node.sheetId == parsed.sheetId && node.nodeId == parsed.nodeId) {
            return ResolvedNodeLinkTarget(
              projectId: entry.index.projectId,
              projectName: entry.index.projectName,
              sheetId: node.sheetId,
              sheetTitle: node.sheetTitle,
              nodeId: node.nodeId,
              nodeTitle: node.nodeTitle,
              isActiveProject: entry.isActiveProject,
            );
          }
        }
      }
      return null;
    }

    final rawQuery = parsed.targetQuery?.trim() ?? '';
    if (rawQuery.isEmpty) return null;

    String? sheetFilterLower;
    var titleQueryLower = _normalize(rawQuery).toLowerCase();
    final slashIdx = rawQuery.indexOf('/');
    if (slashIdx > 0 && slashIdx < rawQuery.length - 1) {
      final candidateSheet = _normalize(rawQuery.substring(0, slashIdx)).toLowerCase();
      final candidateNode = _normalize(rawQuery.substring(slashIdx + 1)).toLowerCase();
      if (candidateSheet.isNotEmpty && candidateNode.isNotEmpty) {
        sheetFilterLower = candidateSheet;
        titleQueryLower = candidateNode;
      }
    }

    ResolvedNodeLinkTarget? best;
    var bestScore = -1;

    for (final entry in indexes) {
      for (final node in entry.index.nodes) {
        if (sheetFilterLower != null &&
            _normalize(node.sheetTitle).toLowerCase() != sheetFilterLower &&
            node.sheetId.toLowerCase() != sheetFilterLower) {
          continue;
        }
        final exactMatch =
            node.plainTitleLower == titleQueryLower ||
            node.normalizedTitle.toLowerCase() == titleQueryLower ||
            node.nodeId == rawQuery;
        if (!exactMatch) continue;

        var score = entry.isActiveProject ? 10 : 0;
        if (entry.isActiveProject &&
            preferredSheetId != null &&
            node.sheetId == preferredSheetId) {
          score += 5;
        }
        if (sheetFilterLower != null) score += 2;
        if (score > bestScore) {
          bestScore = score;
          best = ResolvedNodeLinkTarget(
            projectId: entry.index.projectId,
            projectName: entry.index.projectName,
            sheetId: node.sheetId,
            sheetTitle: node.sheetTitle,
            nodeId: node.nodeId,
            nodeTitle: node.nodeTitle,
            isActiveProject: entry.isActiveProject,
          );
        }
      }
    }

    return best;
  }

  /// 同步解析内部节点链接（基于当前活动项目与已缓存项目索引），用于 Markdown 断链样式即时渲染。
  static ResolvedNodeLinkTarget? resolveInternalLinkSync({
    required MindMapController controller,
    required String url,
  }) {
    final parsed = parseInternalNodeLinkUrl(url);
    if (parsed == null) return null;
    final indexes = _collectLoadedProjectIndexes(controller);
    return _resolveParsedLinkInIndexes(
      parsed,
      indexes,
      preferredSheetId: controller.activeProject?.activeSheetId,
    );
  }

  /// 异步解析内部节点链接（跨所有项目、画布与节点）。
  static Future<ResolvedNodeLinkTarget?> resolveInternalLink({
    required MindMapController controller,
    required String url,
    bool Function()? isCancelled,
  }) async {
    final parsed = parseInternalNodeLinkUrl(url);
    if (parsed == null) return null;
    final indexes = await _ensureAllProjectIndexes(
      controller,
      isCancelled: isCancelled,
    );
    if (isCancelled?.call() ?? false) return null;
    return _resolveParsedLinkInIndexes(
      parsed,
      indexes,
      preferredSheetId: controller.activeProject?.activeSheetId,
    );
  }

  static String _buildLinkSnippet(String rawNote, ParsedInternalNodeLink link) {
    if (rawNote.isEmpty) return link.displayText;
    final safeStart = link.startOffset.clamp(0, rawNote.length);
    final safeEnd = link.endOffset.clamp(safeStart, rawNote.length);
    var start = (safeStart - 28).clamp(0, rawNote.length);
    var end = (safeEnd + 36).clamp(0, rawNote.length);
    if (start > 0 && (rawNote.codeUnitAt(start) & 0xfc00) == 0xdc00) {
      start--;
    }
    if (end < rawNote.length && (rawNote.codeUnitAt(end) & 0xfc00) == 0xdc00) {
      end++;
    }
    final prefix = start > 0 ? '…' : '';
    final suffix = end < rawNote.length ? '…' : '';
    final slice = _normalize(rawNote.substring(start, end));
    return '$prefix$slice$suffix';
  }

  /// 检索工作区中所有在备注内链接到目标节点的反向链接列表（复用全局项目索引）。
  static Future<List<NodeBacklinkItem>> findBacklinks({
    required MindMapController controller,
    required String projectId,
    required String sheetId,
    required String nodeId,
    bool Function()? isCancelled,
  }) async {
    final indexes = await _ensureAllProjectIndexes(
      controller,
      isCancelled: isCancelled,
    );
    if (isCancelled?.call() ?? false) return const <NodeBacklinkItem>[];

    final activeSheetId = controller.activeProject?.activeSheetId;
    final items = <NodeBacklinkItem>[];
    final seenSources = <String>{};

    for (final entry in indexes) {
      for (final node in entry.index.nodes) {
        if (node.outgoingLinks.isEmpty) continue;
        // 跳过完全自引用，保留同画布其他节点、跨画布与跨项目引用
        if (entry.index.projectId == projectId &&
            node.sheetId == sheetId &&
            node.nodeId == nodeId) {
          continue;
        }
        for (final link in node.outgoingLinks) {
          final target = _resolveParsedLinkInIndexes(
            link,
            indexes,
            preferredSheetId: node.sheetId,
          );
          if (target == null) continue;
          if (target.projectId == projectId &&
              target.sheetId == sheetId &&
              target.nodeId == nodeId) {
            final sourceKey =
                '${entry.index.projectId}::${node.sheetId}::${node.nodeId}';
            if (!seenSources.add(sourceKey)) break;
            items.add(
              NodeBacklinkItem(
                sourceProjectId: entry.index.projectId,
                sourceProjectName: entry.index.projectName,
                sourceSheetId: node.sheetId,
                sourceSheetTitle: node.sheetTitle,
                sourceNodeId: node.nodeId,
                sourceNodeTitle: node.nodeTitle,
                snippet: _buildLinkSnippet(node.rawNote, link),
                linkText: link.displayText,
                isActiveProject: entry.isActiveProject,
              ),
            );
            break;
          }
        }
      }
    }

    items.sort((a, b) {
      if (a.isActiveProject != b.isActiveProject) {
        return a.isActiveProject ? -1 : 1;
      }
      final aSameSheet = a.isActiveProject && a.sourceSheetId == activeSheetId;
      final bSameSheet = b.isActiveProject && b.sourceSheetId == activeSheetId;
      if (aSameSheet != bSameSheet) return aSameSheet ? -1 : 1;
      var cmp = a.sourceProjectName.compareTo(b.sourceProjectName);
      if (cmp == 0) cmp = a.sourceSheetTitle.compareTo(b.sourceSheetTitle);
      if (cmp == 0) cmp = a.sourceNodeTitle.compareTo(b.sourceNodeTitle);
      return cmp;
    });
    return items;
  }
}
