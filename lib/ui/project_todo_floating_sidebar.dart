import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:aether_ui/aether_ui.dart';
import 'package:aether_ui/surface_lab.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/markdown_node_content.dart';
import '../models/mind_map_project.dart';
import '../models/mind_node.dart';
import '../state/mind_map_controller.dart';
import 'exmind_tooltip.dart';

/// 点击待办/日程条目时返回给工作台的跨项目跨画布定位目标。
class TodoFocusTarget {
  const TodoFocusTarget({
    required this.projectId,
    required this.sheetId,
    required this.nodeId,
  });

  final String projectId;
  final String sheetId;
  final String nodeId;
}

enum _TodoScope {
  currentProject,
  allProjectsAgenda,
}

enum _AgendaBucket {
  overdue,
  today,
  thisWeek,
  waitingOnAgent,
}

enum _TodoFilter {
  all,
  undone,
  done,
  withDue,
}

enum _TodoEntryKind {
  taskNode,
  checklistItem,
  harnessTodo,
  agentWaiting,
}

class _ProjectTodoEntry {
  const _ProjectTodoEntry({
    required this.key,
    required this.kind,
    required this.projectId,
    required this.projectName,
    required this.sheetId,
    required this.sheetTitle,
    required this.nodeId,
    this.itemId,
    required this.title,
    required this.contextLabel,
    required this.isDone,
    this.dueDate,
    this.badge,
    this.harnessStatus,
  });

  final String key;
  final _TodoEntryKind kind;
  final String projectId;
  final String projectName;
  final String sheetId;
  final String sheetTitle;
  final String nodeId;
  final String? itemId;
  final String title;
  final String contextLabel;
  final bool isDone;
  final String? dueDate;
  final String? badge;
  final String? harnessStatus;

  bool get isWaitingOnAgent =>
      kind == _TodoEntryKind.agentWaiting ||
      harnessStatus == 'waiting' ||
      harnessStatus == 'running';
}

/// 左侧独立悬浮项目级 Todo 侧栏：
/// - 独立悬浮于画布左缘（不替代左侧大纲导航栏，展开左侧全局栏时自动向右让位不重叠）；
/// - 实时汇总当前项目所有画布内的任务节点、微型清单子项与可选 AI Harness 待办，并支持切换至跨项目日程模式；
/// - 支持勾选同步、快速新增、搜索筛选，以及点击自动切换项目/画布、展开折叠分支并定位节点；
/// - 点击收起态胶囊时，由单一持久化 [AetherSurfaceBox] 连续形变（Shared-Container Morph）展开为待办面板，收起时平滑回弹为胶囊。
class ProjectTodoFloatingSidebar extends StatefulWidget {
  const ProjectTodoFloatingSidebar({
    super.key,
    required this.controller,
    required this.expanded,
    required this.onToggleExpanded,
    required this.onFocusNode,
    this.onFocusTarget,
    this.maxExpandedHeight,
    this.maxExpandedWidth,
    this.isMobileSheet = false,
  });

  final MindMapController controller;
  final bool expanded;
  final VoidCallback onToggleExpanded;
  final ValueChanged<String> onFocusNode;

  /// 跨项目/跨画布跳转回调；未提供时对同项目自动切画布并回退调用 [onFocusNode]。
  final ValueChanged<TodoFocusTarget>? onFocusTarget;

  /// 展开态面板可用最大高度；未传入时自动适配父级有界高度约束或回退到窗口高度推算值。
  final double? maxExpandedHeight;

  /// 展开态面板可用最大宽度；未传入时自动约束在当前视口安全范围内。
  final double? maxExpandedWidth;

  /// 手机端嵌入 [AetherPersistentBottomSheet] 时开启：铺满抽屉宽度，省去悬浮卡片双层边框。
  final bool isMobileSheet;

  @override
  State<ProjectTodoFloatingSidebar> createState() =>
      _ProjectTodoFloatingSidebarState();
}

class _ProjectTodoFloatingSidebarState extends State<ProjectTodoFloatingSidebar>
    with SingleTickerProviderStateMixin {
  static const Duration _expandDuration = Duration(milliseconds: 300);
  static const Duration _collapseDuration = Duration(milliseconds: 240);
  static const double _collapsedHeight = 34.0;
  static const double _collapsedRadius = 17.0;
  static const double _expandedWidth = 280.0;
  static const double _expandedRadius = 12.0;
  static const double _minPanelLayoutHeight = 220.0;
  static const double _pillFadeEnd = 0.35;
  static const double _panelFadeStart = 0.22;

  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _quickAddCtrl = TextEditingController();
  late final AnimationController _morphCtrl;
  String _query = '';
  _TodoScope _scope = _TodoScope.currentProject;
  _TodoFilter _filter = _TodoFilter.all;
  bool _includeHarness = false;
  bool _reduceMotion = false;
  double? _lastBoundedExpandedHeight;

  bool _agendaLoading = false;
  int _agendaLoadSeq = 0;
  String? _loadedAgendaSignature;
  String? _scheduledAgendaSignature;
  List<_ProjectTodoEntry> _agendaEntries = const <_ProjectTodoEntry>[];

  MindMapProject? _cachedTodosProject;
  bool? _cachedTodosIncludeHarness;
  List<_ProjectTodoEntry> _cachedTodos = const <_ProjectTodoEntry>[];
  int _cachedDoneCount = 0;

  (int, int, TextScaler, TextDirection)? _cachedPillSizeKey;
  double _cachedPillWidth = 108.0;
  double _cachedPillHeight = _collapsedHeight;

  @override
  void initState() {
    super.initState();
    _morphCtrl = AnimationController(
      vsync: this,
      value: widget.expanded ? 1.0 : 0.0,
      duration: _expandDuration,
      reverseDuration: _collapseDuration,
    )..addStatusListener(_handleMorphStatus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AetherTheme.motionOf(context).reduceMotion;
    if (_reduceMotion && _morphCtrl.isAnimating) {
      _morphCtrl.value = widget.expanded ? 1.0 : 0.0;
    }
  }

  @override
  void didUpdateWidget(covariant ProjectTodoFloatingSidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.expanded != oldWidget.expanded) {
      _syncMorphAnimation();
    }
  }

  void _handleMorphStatus(AnimationStatus status) {
    if (!mounted) return;
    if (status == AnimationStatus.dismissed ||
        status == AnimationStatus.completed) {
      setState(() {});
    }
  }

  void _syncMorphAnimation() {
    final target = widget.expanded ? 1.0 : 0.0;
    if (_reduceMotion) {
      _morphCtrl.value = target;
      return;
    }
    final distance = (target - _morphCtrl.value).abs().clamp(0.0, 1.0);
    if (distance <= 0.0) return;
    final baseMs = widget.expanded
        ? _expandDuration.inMilliseconds
        : _collapseDuration.inMilliseconds;
    final scaledDuration = Duration(
      milliseconds: math.max(1, (baseMs * distance).round()),
    );
    if (widget.expanded) {
      _morphCtrl.animateTo(
        1.0,
        duration: scaledDuration,
        curve: Curves.easeOutCubic,
      );
    } else {
      _morphCtrl.animateBack(
        0.0,
        duration: scaledDuration,
        curve: Curves.easeInOutCubic,
      );
    }
  }

  @override
  void dispose() {
    _morphCtrl.removeStatusListener(_handleMorphStatus);
    _morphCtrl.dispose();
    _searchCtrl.dispose();
    _quickAddCtrl.dispose();
    super.dispose();
  }

  (double, double) _measurePillSize(
    BuildContext context,
    int doneCount,
    int totalCount,
  ) {
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);
    final cacheKey = (doneCount, totalCount, textScaler, textDirection);
    if (_cachedPillSizeKey == cacheKey) {
      return (_cachedPillWidth, _cachedPillHeight);
    }
    final baseStyle = DefaultTextStyle.of(context).style;
    final titleStyle = baseStyle.merge(
      const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
    );
    final badgeStyle = AetherTheme.typographyOf(context).style(
      AetherTypeRole.labelSmall,
      emphasized: true,
      tabularNumbers: true,
    );

    final titlePainter = TextPainter(
      text: TextSpan(text: '待办', style: titleStyle),
      maxLines: 1,
      textDirection: textDirection,
      textScaler: textScaler,
    )..layout();
    final badgePainter = TextPainter(
      text: TextSpan(text: '$doneCount/$totalCount', style: badgeStyle),
      maxLines: 1,
      textDirection: textDirection,
      textScaler: textScaler,
    )..layout();

    final badgeWidth = math.max(16.0, badgePainter.width + 8.0);
    final maxPillWidth = math.max(220.0, 220.0 * textScaler.scale(1.0));
    // 水平内边距 (12*2) + 图标 (14) + 间距 (6*2) + 标题 + 计数徽章 + 亚像素余量 (4)
    final measuredWidth =
        (24.0 + 14.0 + 12.0 + titlePainter.width + badgeWidth + 4.0)
            .ceilToDouble()
            .clamp(108.0, maxPillWidth);
    final measuredHeight = math.max(
      _collapsedHeight,
      (math.max(titlePainter.height, badgePainter.height + 4.0) + 12.0)
          .ceilToDouble(),
    );
    titlePainter.dispose();
    badgePainter.dispose();
    _cachedPillSizeKey = cacheKey;
    _cachedPillWidth = measuredWidth;
    _cachedPillHeight = measuredHeight;
    return (measuredWidth, measuredHeight);
  }

  double _resolveExpandedHeight(
    BuildContext context,
    BoxConstraints constraints,
  ) {
    final explicitMax = widget.maxExpandedHeight;
    if (explicitMax != null && explicitMax.isFinite) {
      final requested = explicitMax.clamp(_collapsedHeight, double.infinity);
      if (constraints.hasBoundedHeight && constraints.maxHeight.isFinite) {
        return math
            .min(requested, constraints.maxHeight)
            .clamp(_collapsedHeight, double.infinity);
      }
      return requested;
    }
    if (constraints.hasBoundedHeight && constraints.maxHeight.isFinite) {
      final bounded = constraints.maxHeight
          .clamp(_collapsedHeight, double.infinity);
      _lastBoundedExpandedHeight = bounded;
      return bounded;
    }
    if (_lastBoundedExpandedHeight != null) {
      return _lastBoundedExpandedHeight!;
    }
    final viewportHeight = MediaQuery.sizeOf(context).height;
    return math.max(
      _collapsedHeight,
      math.min(math.max(_collapsedHeight, viewportHeight - 140.0), 520.0),
    );
  }

  List<_ProjectTodoEntry> _collectTodos(MindMapProject project) {
    if (identical(_cachedTodosProject, project) &&
        _cachedTodosIncludeHarness == _includeHarness) {
      return _cachedTodos;
    }
    final out = <_ProjectTodoEntry>[];
    final sheets = project.resolvedSheets;
    final multiSheet = sheets.length > 1;

    for (final sheet in sheets) {
      final visited = <String>{};
      final isActiveSheet = sheet.id == project.activeSheetId;
      final sheetKeyPrefix = isActiveSheet ? '' : '${sheet.id}_';

      void walk(String nodeId, String? parentTitle) {
        if (!visited.add(nodeId)) return;
        final node = sheet.nodes[nodeId];
        if (node == null) return;
        final plainTitle = extractPlainFirstLine(node.title);
        final baseContext = parentTitle ?? project.name;
        final contextLabel = multiSheet
            ? '${sheet.title} · $baseContext'
            : baseContext;

        if (node.isTask) {
          out.add(
            _ProjectTodoEntry(
              key: 'task_$sheetKeyPrefix${node.id}',
              kind: _TodoEntryKind.taskNode,
              projectId: project.id,
              projectName: project.name,
              sheetId: sheet.id,
              sheetTitle: sheet.title,
              nodeId: node.id,
              title: plainTitle,
              contextLabel: contextLabel,
              isDone: node.isDone,
              dueDate: node.dueDate,
              harnessStatus: node.harness?.status,
            ),
          );
        }

        if (node.kind == NodeKind.checklist) {
          final items =
              node.payload?.checklistItems ?? const <NodeChecklistItem>[];
          for (final item in items) {
            out.add(
              _ProjectTodoEntry(
                key: 'chk_$sheetKeyPrefix${node.id}_${item.id}',
                kind: _TodoEntryKind.checklistItem,
                projectId: project.id,
                projectName: project.name,
                sheetId: sheet.id,
                sheetTitle: sheet.title,
                nodeId: node.id,
                itemId: item.id,
                title: item.text,
                contextLabel: multiSheet
                    ? '${sheet.title} · $plainTitle'
                    : plainTitle,
                isDone: item.isDone,
                dueDate: node.dueDate,
                badge: '清单',
                harnessStatus: node.harness?.status,
              ),
            );
          }
        }

        if (_includeHarness && node.harness != null) {
          final h = node.harness!;
          for (var i = 0; i < h.todos.length; i++) {
            final t = h.todos[i];
            out.add(
              _ProjectTodoEntry(
                key: 'harness_$sheetKeyPrefix${node.id}_${t.id}_$i',
                kind: _TodoEntryKind.harnessTodo,
                projectId: project.id,
                projectName: project.name,
                sheetId: sheet.id,
                sheetTitle: sheet.title,
                nodeId: node.id,
                title: t.title,
                contextLabel: multiSheet
                    ? '${sheet.title} · $plainTitle'
                    : plainTitle,
                isDone: t.isDone || t.status == 'done',
                dueDate: node.dueDate,
                badge: h.harnessName,
                harnessStatus: h.status,
              ),
            );
          }
        }

        for (final cid in node.childrenIds) {
          walk(cid, plainTitle);
        }
      }

      walk(sheet.rootNodeId, null);
    }

    _cachedTodosProject = project;
    _cachedTodosIncludeHarness = _includeHarness;
    _cachedTodos = out;
    _cachedDoneCount = out.where((e) => e.isDone).length;
    return out;
  }

  String _computeAgendaSignature(MindMapProject activeProject) {
    final buffer = StringBuffer()
      ..write(activeProject.id)
      ..write(':')
      ..write(activeProject.updatedAt.microsecondsSinceEpoch)
      ..write(':')
      ..write(identityHashCode(activeProject))
      ..write(':')
      ..write(_includeHarness);
    for (final summary in widget.controller.projects) {
      buffer
        ..write('|')
        ..write(summary.id)
        ..write('@')
        ..write(summary.updatedAt.microsecondsSinceEpoch);
    }
    return buffer.toString();
  }

  Future<void> _refreshAgendaEntries(String signature) async {
    final seq = ++_agendaLoadSeq;
    if (mounted) {
      setState(() => _agendaLoading = true);
    }
    try {
      final loaded = await widget.controller.loadAllProjectsTodos(
        includeHarnessTodos: _includeHarness,
      );
      if (!mounted || seq != _agendaLoadSeq) return;
      final converted = loaded.map((item) {
        final kind = switch (item.kind) {
          CrossProjectTodoKind.taskNode => _TodoEntryKind.taskNode,
          CrossProjectTodoKind.checklistItem => _TodoEntryKind.checklistItem,
          CrossProjectTodoKind.harnessTodo => _TodoEntryKind.harnessTodo,
          CrossProjectTodoKind.agentWaiting => _TodoEntryKind.agentWaiting,
        };
        final contextParts = <String>[
          item.projectName,
          if (item.projectHasMultipleSheets && item.sheetTitle.isNotEmpty)
            item.sheetTitle,
          if (item.contextLabel.isNotEmpty &&
              item.contextLabel != item.projectName &&
              !item.contextLabel.startsWith('${item.sheetTitle} ·'))
            item.contextLabel,
        ];
        return _ProjectTodoEntry(
          key: 'agenda_${item.key}',
          kind: kind,
          projectId: item.projectId,
          projectName: item.projectName,
          sheetId: item.sheetId,
          sheetTitle: item.sheetTitle,
          nodeId: item.nodeId,
          itemId: item.itemId,
          title: item.title,
          contextLabel: contextParts.join(' · '),
          isDone: item.isDone,
          dueDate: item.dueDate,
          badge: item.badge,
          harnessStatus: item.harnessStatus,
        );
      }).toList();
      setState(() {
        _agendaEntries = converted;
        _loadedAgendaSignature = signature;
        _scheduledAgendaSignature = null;
        _agendaLoading = false;
      });
    } catch (_) {
      if (mounted && seq == _agendaLoadSeq) {
        setState(() {
          _agendaLoading = false;
          _scheduledAgendaSignature = null;
        });
      }
    }
  }

  DateTime? _parseIsoDate(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    final parsed = DateTime.tryParse(trimmed);
    if (parsed == null) return null;
    return DateTime(parsed.year, parsed.month, parsed.day);
  }

  Map<_AgendaBucket, List<_ProjectTodoEntry>> _groupAgendaEntries(
    List<_ProjectTodoEntry> entries,
  ) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final weekEnd = today.add(const Duration(days: 7));
    final q = _query.trim().toLowerCase();

    final grouped = <_AgendaBucket, List<_ProjectTodoEntry>>{
      _AgendaBucket.overdue: <_ProjectTodoEntry>[],
      _AgendaBucket.today: <_ProjectTodoEntry>[],
      _AgendaBucket.thisWeek: <_ProjectTodoEntry>[],
      _AgendaBucket.waitingOnAgent: <_ProjectTodoEntry>[],
    };

    for (final item in entries) {
      if (q.isNotEmpty &&
          !item.title.toLowerCase().contains(q) &&
          !item.contextLabel.toLowerCase().contains(q) &&
          !item.projectName.toLowerCase().contains(q)) {
        continue;
      }
      if (item.kind == _TodoEntryKind.agentWaiting) {
        grouped[_AgendaBucket.waitingOnAgent]!.add(item);
        continue;
      }
      if (item.isDone) continue;
      final due = _parseIsoDate(item.dueDate);
      if (due == null) continue;
      if (due.isBefore(today)) {
        grouped[_AgendaBucket.overdue]!.add(item);
      } else if (due.isAtSameMomentAs(today)) {
        grouped[_AgendaBucket.today]!.add(item);
      } else if (!due.isAfter(weekEnd)) {
        grouped[_AgendaBucket.thisWeek]!.add(item);
      }
    }

    for (final bucket in const [
      _AgendaBucket.overdue,
      _AgendaBucket.today,
      _AgendaBucket.thisWeek,
    ]) {
      grouped[bucket]!.sort((a, b) {
        final da = a.dueDate ?? '';
        final db = b.dueDate ?? '';
        return da.compareTo(db);
      });
    }
    return grouped;
  }

  void _handleFocusItem(_ProjectTodoEntry item) {
    if (widget.onFocusTarget != null) {
      widget.onFocusTarget!(
        TodoFocusTarget(
          projectId: item.projectId,
          sheetId: item.sheetId,
          nodeId: item.nodeId,
        ),
      );
      return;
    }
    final active = widget.controller.activeProject;
    if (active != null &&
        active.id == item.projectId &&
        active.activeSheetId != item.sheetId) {
      widget.controller.switchSheet(item.sheetId);
    }
    widget.onFocusNode(item.nodeId);
  }

  void _handleToggleChecked(_ProjectTodoEntry item) {
    final active = widget.controller.activeProject;
    if (active == null || active.id != item.projectId) return;
    if (active.activeSheetId != item.sheetId) {
      widget.controller.switchSheet(item.sheetId);
    }
    if (item.kind == _TodoEntryKind.taskNode) {
      widget.controller.toggleDone(item.nodeId);
    } else if (item.kind == _TodoEntryKind.checklistItem &&
        item.itemId != null) {
      widget.controller.toggleChecklistItem(item.nodeId, item.itemId!);
    }
  }

  void _handleQuickAdd() {
    final text = _quickAddCtrl.text.trim();
    if (text.isEmpty) return;
    final ctrl = widget.controller;
    final project = ctrl.activeProject;
    if (project == null) return;
    final parentId = ctrl.selectedNodeId ?? project.rootNodeId;
    final createdId = ctrl.addChildNode(parentId, startEdit: false);
    if (createdId != null) {
      ctrl.renameNode(createdId, text);
      ctrl.toggleTask(createdId);
      _quickAddCtrl.clear();
    }
  }

  Widget _buildAgendaList(
    BuildContext context, {
    required AetherColorPalette colors,
    required ColorScheme scheme,
    required Map<_AgendaBucket, List<_ProjectTodoEntry>> grouped,
  }) {
    final totalAgenda = grouped.values.fold<int>(0, (sum, list) => sum + list.length);
    if (_agendaLoading && _agendaEntries.isEmpty) {
      return const Center(child: AetherBusyIndicator(size: 22));
    }
    if (totalAgenda == 0) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: AetherEmptyState(
            illustration: AetherIcon(
              AetherIcons.calendarToday,
              size: 30,
              color: scheme.onSurfaceVariant.withValues(alpha: 0.55),
            ),
            title: _query.trim().isEmpty ? '暂无跨项目日程' : '没有符合条件的日程',
            description: _query.trim().isEmpty
                ? '为任务设置截止日期或绑定等待中的 Agent 会话后，将自动汇总至此。'
                : '尝试调整搜索关键词。',
          ),
        ),
      );
    }

    final sections = <({
      _AgendaBucket bucket,
      String title,
      AetherTone tone,
      AetherIcons icon,
      List<_ProjectTodoEntry> items,
    })>[
      (
        bucket: _AgendaBucket.overdue,
        title: '已逾期',
        tone: AetherTone.danger,
        icon: AetherIcons.warning,
        items: grouped[_AgendaBucket.overdue]!,
      ),
      (
        bucket: _AgendaBucket.today,
        title: '今天',
        tone: AetherTone.warning,
        icon: AetherIcons.calendarToday,
        items: grouped[_AgendaBucket.today]!,
      ),
      (
        bucket: _AgendaBucket.thisWeek,
        title: '本周',
        tone: AetherTone.primary,
        icon: AetherIcons.calendarToday,
        items: grouped[_AgendaBucket.thisWeek]!,
      ),
      (
        bucket: _AgendaBucket.waitingOnAgent,
        title: '等待 Agent',
        tone: AetherTone.secondary,
        icon: AetherIcons.smartToy,
        items: grouped[_AgendaBucket.waitingOnAgent]!,
      ),
    ];

    final activeProjectId = widget.controller.activeProject?.id;
    final activeSheetId = widget.controller.activeProject?.activeSheetId;

    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      children: [
        for (final section in sections)
          if (section.items.isNotEmpty) ...[
            Padding(
              key: ValueKey('agenda_section_${section.bucket.name}'),
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 4),
              child: Row(
                children: [
                  AetherIcon(
                    section.icon,
                    size: 13,
                    color: section.tone.resolve(colors).base,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      section.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  AetherBadge(
                    label: '${section.items.length}',
                    tone: section.tone,
                    bordered: false,
                  ),
                ],
              ),
            ),
            for (final item in section.items)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: _TodoItemRow(
                  key: ValueKey('todo_row_${item.key}'),
                  item: item,
                  isSelected: activeProjectId == item.projectId &&
                      activeSheetId == item.sheetId &&
                      widget.controller.selectedNodeId == item.nodeId,
                  onTap: () => _handleFocusItem(item),
                  onToggleChecked: activeProjectId == item.projectId &&
                          (item.kind == _TodoEntryKind.taskNode ||
                              (item.kind == _TodoEntryKind.checklistItem &&
                                  item.itemId != null))
                      ? () => _handleToggleChecked(item)
                      : null,
                ),
              ),
            const SizedBox(height: 6),
          ],
      ],
    );
  }

  Widget _buildExpandedPanelContent(
    BuildContext context, {
    required AetherColorPalette colors,
    required ColorScheme scheme,
    required MindMapProject activeProject,
    required List<_ProjectTodoEntry> filtered,
    required int doneCount,
    required int totalCount,
    required double ratio,
  }) {
    final isAgenda = _scope == _TodoScope.allProjectsAgenda;
    final groupedAgenda = isAgenda
        ? _groupAgendaEntries(_agendaEntries)
        : const <_AgendaBucket, List<_ProjectTodoEntry>>{};
    final agendaTotal = isAgenda
        ? groupedAgenda.values.fold<int>(0, (sum, list) => sum + list.length)
        : 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 顶部标题 + 进度统计 + 收起
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
          child: Row(
            children: [
              AetherIcon(
                isAgenda ? AetherIcons.calendarToday : AetherIcons.taskAlt,
                size: 15,
                color: scheme.primary,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  isAgenda ? '全部日程' : '项目待办',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              AetherBadge(
                label: isAgenda ? '$agendaTotal' : '$doneCount/$totalCount',
                tone: AetherTone.neutral,
                bordered: false,
              ),
              const Spacer(),
              if (isAgenda && _agendaLoading)
                const Padding(
                  padding: EdgeInsets.only(right: 4),
                  child: AetherBusyIndicator(size: 14),
                ),
              ExMindTooltip(
                message: '收起待办侧栏 (Ctrl+Shift+T)',
                child: AetherIconButton(
                  key: const ValueKey('close_todo_floating_btn'),
                  icon: AetherIcons.close,
                  semanticLabel: '收起待办侧栏',
                  size: AetherControlSize.small,
                  onPressed: widget.onToggleExpanded,
                ),
              ),
            ],
          ),
        ),
        if (!isAgenda)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: AetherProgressBar(
              value: ratio,
              color: scheme.primary,
              trackColor: scheme.onSurface.withValues(alpha: 0.08),
              height: 3,
              showStopIndicator: false,
            ),
          ),
        // 范围切换：当前项目 / 全部日程
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: AetherSegmentedControl<_TodoScope>(
            key: const ValueKey('todo_scope_switcher'),
            size: AetherControlSize.small,
            value: _scope,
            onChanged: (next) {
              setState(() => _scope = next);
              if (next == _TodoScope.allProjectsAgenda) {
                final sig = _computeAgendaSignature(activeProject);
                if (_loadedAgendaSignature != sig) {
                  unawaited(_refreshAgendaEntries(sig));
                }
              }
            },
            segments: const [
              AetherSegment<_TodoScope>(
                value: _TodoScope.currentProject,
                label: '当前项目',
              ),
              AetherSegment<_TodoScope>(
                value: _TodoScope.allProjectsAgenda,
                label: '全部日程',
              ),
            ],
          ),
        ),
        // 搜索 + 筛选条
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: AetherTextField(
            key: const ValueKey('todo_floating_search_field'),
            controller: _searchCtrl,
            size: AetherControlSize.small,
            hintText: isAgenda ? '搜索日程、项目或分支...' : '搜索待办或所属分支...',
            leadingIcon: AetherIcons.search,
            textInputAction: TextInputAction.search,
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
        if (!isAgenda)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                AetherTag(
                  label: '全部',
                  checked: _filter == _TodoFilter.all,
                  onChanged: (_) => setState(() => _filter = _TodoFilter.all),
                  showCheckmark: false,
                  size: AetherControlSize.small,
                ),
                AetherTag(
                  label: '未完成',
                  checked: _filter == _TodoFilter.undone,
                  onChanged: (_) =>
                      setState(() => _filter = _TodoFilter.undone),
                  showCheckmark: false,
                  size: AetherControlSize.small,
                ),
                AetherTag(
                  label: '已完成',
                  checked: _filter == _TodoFilter.done,
                  onChanged: (_) => setState(() => _filter = _TodoFilter.done),
                  showCheckmark: false,
                  size: AetherControlSize.small,
                ),
                AetherTag(
                  label: '截止日',
                  checked: _filter == _TodoFilter.withDue,
                  onChanged: (_) =>
                      setState(() => _filter = _TodoFilter.withDue),
                  showCheckmark: false,
                  size: AetherControlSize.small,
                ),
                AetherTag(
                  label: '含 AI',
                  checked: _includeHarness,
                  onChanged: (_) =>
                      setState(() => _includeHarness = !_includeHarness),
                  showCheckmark: false,
                  size: AetherControlSize.small,
                ),
              ],
            ),
          )
        else
          const SizedBox(height: 8),
        const AetherDivider(),
        // 待办 / 日程列表
        Expanded(
          child: isAgenda
              ? _buildAgendaList(
                  context,
                  colors: colors,
                  scheme: scheme,
                  grouped: groupedAgenda,
                )
              : filtered.isEmpty
                  ? Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(20),
                        child: AetherEmptyState(
                          illustration: AetherIcon(
                            AetherIcons.taskAlt,
                            size: 30,
                            color: scheme.onSurfaceVariant
                                .withValues(alpha: 0.55),
                          ),
                          title: totalCount == 0 ? '当前项目暂无待办' : '没有符合条件的待办',
                          description: totalCount == 0
                              ? '在下方输入框回车，即可快速创建可勾选的任务节点。'
                              : '尝试切换筛选状态或清空搜索关键词。',
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 2),
                      itemBuilder: (ctx, idx) {
                        final item = filtered[idx];
                        final isSelected =
                            activeProject.activeSheetId == item.sheetId &&
                                widget.controller.selectedNodeId == item.nodeId;
                        final canToggle = item.kind == _TodoEntryKind.taskNode ||
                            (item.kind == _TodoEntryKind.checklistItem &&
                                item.itemId != null);
                        return _TodoItemRow(
                          key: ValueKey('todo_row_${item.key}'),
                          item: item,
                          isSelected: isSelected,
                          onTap: () => _handleFocusItem(item),
                          onToggleChecked: canToggle
                              ? () => _handleToggleChecked(item)
                              : null,
                        );
                      },
                    ),
        ),
        if (!isAgenda) ...[
          const AetherDivider(),
          // 底部快速新增待办
          Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                Expanded(
                  child: AetherTextField(
                    key: const ValueKey('todo_floating_quick_add'),
                    controller: _quickAddCtrl,
                    size: AetherControlSize.small,
                    hintText: '快速添加待办，回车提交...',
                    textInputAction: TextInputAction.done,
                    scrollPadding: const EdgeInsets.only(bottom: 96),
                    onSubmitted: (_) => _handleQuickAdd(),
                  ),
                ),
                const SizedBox(width: 6),
                AetherIconButton(
                  icon: AetherIcons.add,
                  semanticLabel: '添加待办',
                  size: AetherControlSize.small,
                  onPressed: _handleQuickAdd,
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final project = widget.controller.activeProject;
    if (project == null) return const SizedBox.shrink();

    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final isDark = scheme.brightness == Brightness.dark;
    final line = AetherTheme.layoutOf(context).hairline;
    final lab = AetherSurfaceLab.maybeOf(context);

    final allEntries = _collectTodos(project);
    final doneCount = _cachedDoneCount;
    final totalCount = allEntries.length;
    final ratio = totalCount == 0 ? 0.0 : doneCount / totalCount;

    final needPill = !widget.expanded || _morphCtrl.value < _pillFadeEnd;
    final (pillWidth, pillHeight) = needPill
        ? _measurePillSize(context, doneCount, totalCount)
        : (_cachedPillWidth, _cachedPillHeight);
    final collapsedRadius = pillHeight > _collapsedHeight
        ? pillHeight / 2.0
        : _collapsedRadius;
    final pillFill = isDark
        ? colors.surfaceContainerHigh
        : colors.surfaceContainerLowest;
    final panelFill = isDark
        ? colors.surfaceContainerLow
        : colors.surfaceContainerLowest;

    final Widget? pillContent = needPill
        ? _TodoPillContent(
            key: const ValueKey('project_todo_floating_pill'),
            doneCount: doneCount,
            totalCount: totalCount,
            minHeight: pillHeight,
            borderRadius: BorderRadius.circular(collapsedRadius),
            onPressed: widget.onToggleExpanded,
          )
        : null;

    final needPanel = widget.expanded || _morphCtrl.value > 0.0;
    if (needPanel && _scope == _TodoScope.allProjectsAgenda) {
      final sig = _computeAgendaSignature(project);
      if (_loadedAgendaSignature != sig && _scheduledAgendaSignature != sig) {
        _scheduledAgendaSignature = sig;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              _scope == _TodoScope.allProjectsAgenda &&
              _loadedAgendaSignature != sig) {
            unawaited(_refreshAgendaEntries(sig));
          }
        });
      }
    }

    Widget? panelContent;
    if (needPanel) {
      final q = _query.trim().toLowerCase();
      final filtered = allEntries.where((e) {
        final matchesFilter = switch (_filter) {
          _TodoFilter.all => true,
          _TodoFilter.undone => !e.isDone,
          _TodoFilter.done => e.isDone,
          _TodoFilter.withDue => (e.dueDate?.trim().isNotEmpty ?? false),
        };
        if (!matchesFilter) return false;
        if (q.isEmpty) return true;
        return e.title.toLowerCase().contains(q) ||
            e.contextLabel.toLowerCase().contains(q);
      }).toList();

      panelContent = _buildExpandedPanelContent(
        context,
        colors: colors,
        scheme: scheme,
        activeProject: project,
        filtered: filtered,
        doneCount: doneCount,
        totalCount: totalCount,
        ratio: ratio,
      );
    }

    if (widget.isMobileSheet) {
      return SizedBox.expand(
        key: const ValueKey('project_todo_floating_panel'),
        child: panelContent ?? const SizedBox.shrink(),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final screenW = MediaQuery.sizeOf(context).width;
        var availW = math.max(220.0, screenW - 32.0);
        if (widget.maxExpandedWidth != null &&
            widget.maxExpandedWidth!.isFinite) {
          availW = math.min(availW, widget.maxExpandedWidth!);
        }
        if (constraints.hasBoundedWidth && constraints.maxWidth.isFinite) {
          availW = math.min(availW, constraints.maxWidth);
        }
        final effectivePillWidth = math.min(pillWidth, availW);
        final expandedWidth = availW.clamp(220.0, _expandedWidth).toDouble();
        final expandedHeight = _resolveExpandedHeight(context, constraints);
        final panelLayoutHeight = math.max(
          expandedHeight,
          _minPanelLayoutHeight,
        );

        return Align(
          alignment: Alignment.topLeft,
          widthFactor: 1.0,
          heightFactor: 1.0,
          child: AnimatedBuilder(
            animation: _morphCtrl,
            builder: (context, _) {
              final t = _morphCtrl.value.clamp(0.0, 1.0);
              final currentWidth = ui.lerpDouble(
                effectivePillWidth,
                expandedWidth,
                t,
              )!;
              final currentHeight = ui.lerpDouble(
                pillHeight,
                expandedHeight,
                t,
              )!;
              final currentRadius = BorderRadius.circular(
                ui.lerpDouble(collapsedRadius, _expandedRadius, t)!,
              );
              final currentElevation = ui.lerpDouble(1.0, 2.0, t)!.round();
              final currentSurfaceHeight = ui.lerpDouble(1.0, 1.5, t)!;
              final currentFill = Color.lerp(pillFill, panelFill, t)!;

              final pillOpacity = (1.0 - (t / _pillFadeEnd)).clamp(0.0, 1.0);
              final panelOpacity =
                  ((t - _panelFadeStart) / (1.0 - _panelFadeStart))
                      .clamp(0.0, 1.0);
              final showPill = pillContent != null && t < _pillFadeEnd;
              final showPanel =
                  panelContent != null && (t > 0.0 || widget.expanded);

              return SizedBox(
                key: const ValueKey('project_todo_floating_surface'),
                width: currentWidth,
                height: currentHeight,
                child: AetherSurfaceBox(
                  lab: lab,
                  borderRadius: currentRadius,
                  fill: currentFill,
                  borderColor: colors.outlineVariant,
                  borderWidth: line,
                  elevation: currentElevation,
                  height: currentSurfaceHeight,
                  child: ClipRRect(
                    borderRadius: currentRadius,
                    child: Material(
                      type: MaterialType.transparency,
                      child: Stack(
                        children: [
                          if (showPill)
                            Positioned(
                              left: 0,
                              top: 0,
                              width: effectivePillWidth,
                              height: pillHeight,
                              child: IgnorePointer(
                                ignoring: widget.expanded || t > _pillFadeEnd,
                                child: Opacity(
                                  opacity: pillOpacity,
                                  child: pillContent,
                                ),
                              ),
                            ),
                          if (showPanel)
                            Positioned.fill(
                              key: const ValueKey(
                                'project_todo_floating_panel',
                              ),
                              child: IgnorePointer(
                                ignoring:
                                    !widget.expanded || panelOpacity < 0.05,
                                child: Opacity(
                                  opacity: panelOpacity,
                                  child: Transform.translate(
                                    offset: Offset(
                                      0,
                                      (1.0 - panelOpacity) * 6.0,
                                    ),
                                    child: OverflowBox(
                                      alignment: Alignment.topLeft,
                                      minWidth: expandedWidth,
                                      maxWidth: expandedWidth,
                                      minHeight: panelLayoutHeight,
                                      maxHeight: panelLayoutHeight,
                                      child: SizedBox(
                                        width: expandedWidth,
                                        height: panelLayoutHeight,
                                        child: panelContent,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _TodoPillContent extends StatefulWidget {
  const _TodoPillContent({
    super.key,
    required this.doneCount,
    required this.totalCount,
    required this.minHeight,
    required this.borderRadius,
    required this.onPressed,
  });

  final int doneCount;
  final int totalCount;
  final double minHeight;
  final BorderRadius borderRadius;
  final VoidCallback onPressed;

  @override
  State<_TodoPillContent> createState() => _TodoPillContentState();
}

class _TodoPillContentState extends State<_TodoPillContent> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;

    return ExMindTooltip(
      message: '展开项目待办悬浮侧栏 (Ctrl+Shift+T)',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          child: AetherStateLayer(
            hovered: _hovered,
            pressed: _pressed,
            borderRadius: widget.borderRadius,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: widget.minHeight),
              child: Center(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final textScaler = MediaQuery.textScalerOf(context);
                    final textDirection = Directionality.of(context);
                    final baseStyle = DefaultTextStyle.of(context).style;
                    final labelStyle = baseStyle.merge(
                      TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.onSurface,
                      ),
                    );
                    final badgeText = '${widget.doneCount}/${widget.totalCount}';
                    final badgeInk = AetherTone.neutral.resolve(colors);
                    final badgeStyle = AetherTheme.typographyOf(context)
                        .style(
                          AetherTypeRole.labelSmall,
                          emphasized: true,
                          tabularNumbers: true,
                        )
                        .copyWith(color: badgeInk.onBase);
                    final labelPainter = TextPainter(
                      text: TextSpan(text: '待办', style: labelStyle),
                      maxLines: 1,
                      textDirection: textDirection,
                      textScaler: textScaler,
                    )..layout();
                    final badgePainter = TextPainter(
                      text: TextSpan(text: badgeText, style: badgeStyle),
                      maxLines: 1,
                      textDirection: textDirection,
                      textScaler: textScaler,
                    )..layout();
                    final availContentW = constraints.hasBoundedWidth
                        ? math.max(0.0, constraints.maxWidth - 50.0)
                        : double.infinity;
                    final minLabelWidth = constraints.hasBoundedWidth
                        ? math.min(
                            labelPainter.width,
                            math.max(24.0, availContentW * 0.5),
                          )
                        : labelPainter.width;
                    final maxBadgeWidth = constraints.hasBoundedWidth
                        ? math.max(16.0, availContentW - minLabelWidth)
                        : double.infinity;
                    final badgeNaturalWidth = math.max(
                      16.0,
                      badgePainter.width + 8.0,
                    );
                    final useCompactBadge =
                        badgeNaturalWidth > maxBadgeWidth ||
                        badgePainter.height > 16.0;
                    final badgeWidget = useCompactBadge
                        ? AetherSurfaceBox(
                            lab: AetherSurfaceLab.maybeOf(context),
                            borderRadius: BorderRadius.circular(8),
                            fill: badgeInk.base,
                            borderWidth: 0,
                            height: .5,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 1,
                              ),
                              child: Text(
                                badgeText,
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: badgeStyle,
                              ),
                            ),
                          )
                        : AetherBadge(
                            label: badgeText,
                            tone: AetherTone.neutral,
                            bordered: false,
                          );
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          AetherIcon(
                            AetherIcons.taskAlt,
                            size: 14,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              '待办',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: colors.onSurface,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: maxBadgeWidth,
                            ),
                            child: badgeWidget,
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TodoItemRow extends StatefulWidget {
  const _TodoItemRow({
    super.key,
    required this.item,
    required this.isSelected,
    required this.onTap,
    required this.onToggleChecked,
  });

  final _ProjectTodoEntry item;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback? onToggleChecked;

  @override
  State<_TodoItemRow> createState() => _TodoItemRowState();
}

class _TodoItemRowState extends State<_TodoItemRow> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final item = widget.item;
    final radius = BorderRadius.circular(8);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        child: AetherStateLayer(
          hovered: _hovered,
          pressed: _pressed,
          selected: widget.isSelected,
          color: widget.isSelected ? scheme.primary : null,
          borderRadius: radius,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 22,
                  height: 22,
                  child: Center(
                    child: AetherCheckBox(
                      key: ValueKey('todo_check_${item.key}'),
                      value: item.isDone,
                      size: AetherControlSize.small,
                      onChanged: widget.onToggleChecked == null
                          ? null
                          : (_) => widget.onToggleChecked!(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.32,
                            fontWeight: FontWeight.w500,
                            color: item.isDone
                                ? scheme.onSurfaceVariant
                                    .withValues(alpha: 0.65)
                                : colors.onSurface,
                            decoration: item.isDone
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            if (item.badge != null) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 1,
                                ),
                                margin: const EdgeInsets.only(right: 5),
                                decoration: BoxDecoration(
                                  color:
                                      scheme.onSurface.withValues(alpha: 0.07),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  item.badge!,
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w600,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                            Expanded(
                              child: Text(
                                item.contextLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: scheme.onSurfaceVariant
                                      .withValues(alpha: 0.8),
                                ),
                              ),
                            ),
                            if (item.dueDate != null &&
                                item.dueDate!.isNotEmpty)
                              Text(
                                item.dueDate!,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: scheme.primary,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
