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

class GlobalSearchService {
  static final _spaces = RegExp(r'\s+');

  static Future<List<GlobalSearchHit>> searchAllProjects({
    required MindMapController controller,
    required String query,
    GlobalSearchFilter filter = GlobalSearchFilter.all,
    int maxResults = 120,
  }) async {
    final term = query.trim().replaceAll(_spaces, ' ');
    if (term.isEmpty || maxResults <= 0) return const [];
    final pattern = RegExp(
      RegExp.escape(term),
      caseSensitive: false,
      unicode: true,
    );
    final hits = <GlobalSearchHit>[];
    final active = controller.activeProject;
    final all = filter == GlobalSearchFilter.all;
    final tasks = filter == GlobalSearchFilter.tasks;
    final notes = filter == GlobalSearchFilter.notes;

    for (final summary in controller.projects.toList()) {
      final current = summary.id == active?.id;
      final project = current
          ? active
          : await controller.loadProjectSnapshot(summary.id);
      if (project == null) continue;
      for (final sheet in project.resolvedSheets) {
        for (final node in sheet.nodes.values) {
          // 按权重从高到低检查，首个命中即为该节点的最佳结果。
          bool match(String? value, String label, int weight) {
            if (value == null || value.isEmpty) return false;
            final clean = value.replaceAll(_spaces, ' ').trim();
            final found = pattern.firstMatch(clean);
            if (found == null) return false;
            // 在原文上匹配，避免大小写转换改变 UTF-16 偏移。
            var start = (found.start - 24).clamp(0, clean.length);
            var end = (found.end + 24).clamp(0, clean.length);
            if (start > 0 && (clean.codeUnitAt(start) & 0xfc00) == 0xdc00) {
              start--;
            }
            if (end < clean.length &&
                (clean.codeUnitAt(end) & 0xfc00) == 0xdc00) {
              end++;
            }
            final prefix = start > 0 ? '…' : '';
            final suffix = end < clean.length ? '…' : '';
            hits.add(
              GlobalSearchHit(
                projectId: project.id,
                projectName: project.name,
                sheetId: sheet.id,
                sheetTitle: sheet.title,
                nodeId: node.id,
                nodeTitle: node.title,
                fieldLabel: label,
                snippet: '$prefix${clean.substring(start, end)}$suffix',
                matchStart: found.start - start + prefix.length,
                matchEnd: found.end - start + prefix.length,
                isTask: node.isTask,
                isDone: node.isDone,
                isActiveProject: current,
                score: weight + (current ? 1 : 0),
              ),
            );
            return true;
          }

          final payload = node.payload;
          final taskNode = tasks && node.isTask;
          if ((all || filter == GlobalSearchFilter.titles || taskNode) &&
              match(node.title, '标题', 30)) {
            continue;
          }
          if ((all || tasks) &&
              payload?.checklistItems.any(
                    (item) => match(item.text, '清单', 20),
                  ) ==
                  true) {
            continue;
          }
          if (all || filter == GlobalSearchFilter.files) {
            if (match(payload?.fileRef?.name, '文件', 20) ||
                node.attachments.any(
                  (file) =>
                      match(file.name, '文件', 20) ||
                      match(file.localPath, '文件', 20) ||
                      match(file.webFallbackUrl, '文件', 20),
                )) {
              continue;
            }
          }
          if ((all || notes || taskNode) && match(node.note, '备注', 10)) {
            continue;
          }
          if (all || notes) {
            if (match(payload?.codeContent, '代码', 10) ||
                match(payload?.linkUrl, '链接', 10) ||
                match(payload?.linkDescription, '链接', 10)) {
              continue;
            }
            for (final entry in node.customProps.entries) {
              if (match(entry.key, '属性', 10) || match(entry.value, '属性', 10)) {
                break;
              }
            }
          }
        }
      }
    }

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
