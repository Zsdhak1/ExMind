import 'dart:math' as math;

import 'package:flutter/foundation.dart' show visibleForTesting;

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

class _CachedSearchNode {
  const _CachedSearchNode({
    required this.sheetId,
    required this.sheetTitle,
    required this.nodeId,
    required this.nodeTitle,
    required this.isTask,
    required this.isDone,
    required this.normalizedTitle,
    required this.checklistTexts,
    required this.fileTexts,
    required this.normalizedNote,
    required this.notePayloadFields,
  });

  final String sheetId;
  final String sheetTitle;
  final String nodeId;
  final String nodeTitle;
  final bool isTask;
  final bool isDone;
  final String normalizedTitle;
  final List<String> checklistTexts;
  final List<String> fileTexts;
  final String normalizedNote;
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
        if (payload != null || node.customProps.isNotEmpty) {
          final list = <({String label, String text})>[];
          final code = _normalize(payload?.codeContent);
          if (code.isNotEmpty) list.add((label: '代码', text: code));
          final linkUrl = _normalize(payload?.linkUrl);
          if (linkUrl.isNotEmpty) list.add((label: '链接', text: linkUrl));
          final linkDesc = _normalize(payload?.linkDescription);
          if (linkDesc.isNotEmpty) list.add((label: '链接', text: linkDesc));
          for (final entry in node.customProps.entries) {
            final k = _normalize(entry.key);
            if (k.isNotEmpty) list.add((label: '属性', text: k));
            final v = _normalize(entry.value);
            if (v.isNotEmpty) list.add((label: '属性', text: v));
          }
          if (list.isNotEmpty) notePayloadFields = list;
        }

        entries.add(
          _CachedSearchNode(
            sheetId: sheet.id,
            sheetTitle: sheet.title,
            nodeId: node.id,
            nodeTitle: node.title,
            isTask: node.isTask,
            isDone: node.isDone,
            normalizedTitle: _normalize(node.title),
            checklistTexts: checklistTexts,
            fileTexts: fileTexts,
            normalizedNote: _normalize(node.note),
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
}
