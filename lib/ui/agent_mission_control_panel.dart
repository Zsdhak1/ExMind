import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/markdown_node_content.dart';
import '../models/mind_node.dart';
import '../services/harness_bridge_service.dart';
import '../state/mind_map_controller.dart';
import 'exmind_tooltip.dart';
import 'harness_widgets.dart';

/// 跨项目 Agent 任务控制中心（Agent Mission Control）抽屉内容。
///
/// 由 `controller.findBindingsPayload` 与 `controller.bridgeRevision` 实时驱动，
/// 汇总所有项目的外部 AI 会话状态、Todo 进度、待审阅徽标，并提供跨项目节点定位、
/// 二次确认终端恢复与快速任务派发。
class AgentMissionControlPanel extends StatefulWidget {
  const AgentMissionControlPanel({
    super.key,
    required this.controller,
    required this.onJumpToTarget,
    required this.onOpenNodeDetails,
    required this.onOpenMcpSettings,
  });

  final MindMapController controller;
  final FutureOr<void> Function(
    String projectId,
    String sheetId,
    String nodeId,
  ) onJumpToTarget;
  final ValueChanged<String> onOpenNodeDetails;
  final VoidCallback onOpenMcpSettings;

  @override
  State<AgentMissionControlPanel> createState() =>
      _AgentMissionControlPanelState();
}

class _MissionBindingEntry {
  const _MissionBindingEntry({
    required this.projectId,
    required this.projectTitle,
    required this.sheetId,
    required this.sheetTitle,
    required this.nodeId,
    required this.nodeTitle,
    required this.isActiveProject,
    required this.isActiveSheet,
    required this.binding,
    required this.todosTotal,
    required this.todosDone,
  });

  final String projectId;
  final String projectTitle;
  final String sheetId;
  final String sheetTitle;
  final String nodeId;
  final String nodeTitle;
  final bool isActiveProject;
  final bool isActiveSheet;
  final HarnessBinding binding;
  final int todosTotal;
  final int todosDone;

  String get targetKey => '$projectId::$sheetId::$nodeId';
}

class _AgentMissionControlPanelState extends State<AgentMissionControlPanel> {
  final TextEditingController _searchController = TextEditingController();
  List<_MissionBindingEntry> _entries = const <_MissionBindingEntry>[];
  bool _loading = true;
  int _lastObservedRevision = -1;
  int _refreshToken = 0;
  String _scopeFilter = 'all'; // all | active
  String _statusFilter = 'all'; // all | running | waiting | done | error
  String _query = '';

  @override
  void initState() {
    super.initState();
    _lastObservedRevision = widget.controller.bridgeRevision;
    widget.controller.addListener(_handleControllerChanged);
    unawaited(_refreshBindings());
  }

  @override
  void didUpdateWidget(covariant AgentMissionControlPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_handleControllerChanged);
      widget.controller.addListener(_handleControllerChanged);
      _lastObservedRevision = widget.controller.bridgeRevision;
      unawaited(_refreshBindings());
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleControllerChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _handleControllerChanged() {
    final rev = widget.controller.bridgeRevision;
    if (rev != _lastObservedRevision) {
      _lastObservedRevision = rev;
      unawaited(_refreshBindings());
    } else if (mounted) {
      setState(() {});
    }
  }

  Future<void> _refreshBindings() async {
    final token = ++_refreshToken;
    try {
      final payload = await widget.controller.findBindingsPayload(
        const <String, dynamic>{},
      );
      if (!mounted || token != _refreshToken) return;
      final rawList = (payload['bindings'] as List<dynamic>?) ?? const [];
      final parsed = <_MissionBindingEntry>[];
      for (final raw in rawList) {
        if (raw is! Map) continue;
        final m = Map<String, dynamic>.from(raw);
        final harnessRaw = m['harness'];
        if (harnessRaw is! Map) continue;
        final binding = HarnessBinding.fromJson(
          Map<String, dynamic>.from(harnessRaw),
        );
        parsed.add(
          _MissionBindingEntry(
            projectId: (m['projectId'] as String?) ?? '',
            projectTitle: (m['projectTitle'] as String?) ?? '未命名项目',
            sheetId: (m['sheetId'] as String?) ?? '',
            sheetTitle: (m['sheetTitle'] as String?) ?? '主画布',
            nodeId: (m['nodeId'] as String?) ?? '',
            nodeTitle: (m['nodeTitle'] as String?) ?? '',
            isActiveProject: m['isActiveProject'] == true,
            isActiveSheet: m['isActiveSheet'] == true,
            binding: binding,
            todosTotal:
                (m['todosTotal'] as num?)?.toInt() ?? binding.todos.length,
            todosDone: (m['todosDone'] as num?)?.toInt() ??
                binding.todos.where((t) => t.isDone).length,
          ),
        );
      }
      parsed.sort((a, b) {
        final sa = _statusOrder(a.binding.status);
        final sb = _statusOrder(b.binding.status);
        if (sa != sb) return sa.compareTo(sb);
        return b.binding.updatedAt.compareTo(a.binding.updatedAt);
      });
      setState(() {
        _entries = parsed;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || token != _refreshToken) return;
      setState(() => _loading = false);
    }
  }

  int _statusOrder(String status) => switch (status.toLowerCase()) {
        'running' => 0,
        'waiting' => 1,
        'error' => 2,
        'done' => 3,
        _ => 4,
      };

  ({Color fg, Color bg, String label}) _statusMeta(
    String status,
    ColorScheme scheme,
    bool isDark,
  ) {
    return switch (status) {
      'running' => (
          fg: isDark ? const Color(0xFF34D399) : const Color(0xFF047857),
          bg: (isDark ? const Color(0xFF10B981) : const Color(0xFF059669))
              .withValues(alpha: isDark ? 0.14 : 0.10),
          label: '运行中',
        ),
      'waiting' => (
          fg: isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
          bg: (isDark ? const Color(0xFFF59E0B) : const Color(0xFFD97706))
              .withValues(alpha: isDark ? 0.14 : 0.10),
          label: '待确认',
        ),
      'done' => (
          fg: isDark ? const Color(0xFF34D399) : const Color(0xFF047857),
          bg: (isDark ? const Color(0xFF10B981) : const Color(0xFF059669))
              .withValues(alpha: isDark ? 0.12 : 0.08),
          label: '已完成',
        ),
      'error' => (
          fg: scheme.error,
          bg: scheme.error.withValues(alpha: isDark ? 0.16 : 0.10),
          label: '异常',
        ),
      _ => (
          fg: scheme.onSurfaceVariant,
          bg: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
          label: '空闲',
        ),
    };
  }

  Future<void> _resumeBinding(
    BuildContext context,
    _MissionBindingEntry entry,
  ) async {
    final ctrl = widget.controller;
    if (ctrl.supportsHarnessJumpBack) {
      final confirmed = await confirmHarnessTerminalCommand(
        context,
        entry.binding,
      );
      if (!confirmed || !context.mounted) return;
    }
    final result = await ctrl.jumpBackToHarnessBinding(entry.binding);
    if (result.copiedText != null && result.copiedText!.isNotEmpty) {
      await Clipboard.setData(ClipboardData(text: result.copiedText!));
    }
    if (!context.mounted) return;
    AetherToastManager.of(context).show(
      result.message,
      tone: result.success
          ? AetherFeedbackTone.success
          : AetherFeedbackTone.warning,
    );
  }

  Future<void> _openQuickDispatchDialog(
    BuildContext context, {
    _MissionBindingEntry? target,
  }) async {
    final ctrl = widget.controller;
    final activeProject = ctrl.activeProject;
    final targetProjectId = target?.projectId ?? activeProject?.id ?? '';
    final targetSheetId =
        target?.sheetId ?? activeProject?.activeSheetId ?? '';
    final targetNodeId =
        target?.nodeId ?? ctrl.selectedNodeId ?? activeProject?.rootNodeId ?? '';
    if (targetProjectId.isEmpty || targetNodeId.isEmpty) {
      AetherToastManager.of(context).show(
        '请先打开一个项目节点后再派发任务',
        tone: AetherFeedbackTone.warning,
      );
      return;
    }

    final targetTitle = target != null
        ? extractPlainFirstLine(target.nodeTitle)
        : extractPlainFirstLine(
            activeProject?.nodes[targetNodeId]?.title ?? '当前节点',
          );
    final titleCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    var copyPrompt = true;

    final dispatched = await showAetherDialog<bool>(
      context: context,
      width: 460,
      adaptToBottomSheet: true,
      header: const Text('快速派发 Agent 任务'),
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final colors = AetherTheme.colorsOf(dialogContext);
          return Column(
            key: const ValueKey('mission_quick_dispatch_dialog'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Text(
                '目标挂载点：$targetTitle',
                style: TextStyle(
                  fontSize: 12,
                  color: colors.onSurfaceVariant,
                ),
              ),
              AetherTextField(
                key: const ValueKey('mission_dispatch_title_field'),
                controller: titleCtrl,
                hintText: '任务标题（例如：补充单元测试与边界校验）',
                autofocus: true,
              ),
              AetherTextField(
                key: const ValueKey('mission_dispatch_note_field'),
                controller: noteCtrl,
                hintText: '任务说明 / 验收标准（可选）',
                maxLines: 3,
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '派发后复制结构化 MCP 提示词到剪贴板',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  AetherSwitch(
                    value: copyPrompt,
                    onChanged: (v) => setDialogState(() => copyPrompt = v),
                  ),
                ],
              ),
            ],
          );
        },
      ),
      footer: Builder(
        builder: (dialogContext) => Row(
          mainAxisAlignment: MainAxisAlignment.end,
          spacing: 8,
          children: [
            AetherButton(
              label: '取消',
              variant: AetherButtonVariant.text,
              tone: AetherTone.neutral,
              size: AetherControlSize.small,
              onPressed: () => Navigator.of(dialogContext).pop(false),
            ),
            AetherButton(
              key: const ValueKey('mission_dispatch_submit_btn'),
              label: '创建并派发',
              leadingIcon: AetherIcons.send,
              variant: AetherButtonVariant.filled,
              size: AetherControlSize.small,
              onPressed: () {
                if (titleCtrl.text.trim().isEmpty) return;
                Navigator.of(dialogContext).pop(true);
              },
            ),
          ],
        ),
      ),
    );

    final taskTitle = titleCtrl.text.trim();
    final taskNote = noteCtrl.text.trim();
    titleCtrl.dispose();
    noteCtrl.dispose();
    if (dispatched != true || taskTitle.isEmpty) return;

    final result = await ctrl.dispatchMissionTask(
      projectId: targetProjectId,
      sheetId: targetSheetId,
      parentNodeId: targetNodeId,
      title: taskTitle,
      note: taskNote,
    );

    final createdList = (result['created'] as List<dynamic>?) ?? const [];
    final createdId = createdList.isNotEmpty && createdList.first is Map
        ? ((createdList.first as Map)['id'] as String? ?? '')
        : '';

    if (copyPrompt) {
      final prompt = StringBuffer()
        ..writeln('请在 ExMind 本地 MCP 上完成以下任务节点：')
        ..writeln('- projectId: $targetProjectId')
        ..writeln('- sheetId: $targetSheetId')
        ..writeln('- nodeId: ${createdId.isNotEmpty ? createdId : targetNodeId}')
        ..writeln('- 任务标题: $taskTitle');
      if (taskNote.isNotEmpty) {
        prompt.writeln('- 任务说明: $taskNote');
      }
      prompt.writeln(
        '完成后请通过 report_harness_progress 或 update_nodes 回写结果。',
      );
      await Clipboard.setData(ClipboardData(text: prompt.toString()));
    }

    await _refreshBindings();
    if (!context.mounted) return;
    AetherToastManager.of(context).show(
      copyPrompt ? '已创建任务节点并复制 MCP 派发指令' : '已创建任务节点：$taskTitle',
      tone: AetherFeedbackTone.success,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final isDark = scheme.brightness == Brightness.dark;
    final activeProjectId = ctrl.activeProject?.id;
    final mcpRunning = ctrl.mcpServerState == HarnessServerState.running;

    final scopedEntries = _scopeFilter == 'active' && activeProjectId != null
        ? _entries.where((e) => e.projectId == activeProjectId).toList()
        : _entries;

    final runningCount =
        scopedEntries.where((e) => e.binding.status == 'running').length;
    final waitingCount =
        scopedEntries.where((e) => e.binding.status == 'waiting').length;
    final doneCount =
        scopedEntries.where((e) => e.binding.status == 'done').length;

    final q = _query.trim().toLowerCase();
    final filtered = scopedEntries.where((e) {
      if (_statusFilter != 'all' && e.binding.status != _statusFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      return e.projectTitle.toLowerCase().contains(q) ||
          e.sheetTitle.toLowerCase().contains(q) ||
          e.nodeTitle.toLowerCase().contains(q) ||
          e.binding.harnessName.toLowerCase().contains(q) ||
          e.binding.displaySessionLabel.toLowerCase().contains(q) ||
          (e.binding.summary ?? '').toLowerCase().contains(q);
    }).toList();

    final badges = ctrl.pendingMcpReviewBadges;
    final activeMcpReview =
        ctrl.pendingAiReview?.isFromMcp == true ? ctrl.pendingAiReview : null;

    return Column(
      key: const ValueKey('agent_mission_control_panel'),
      children: [
        // 1. 顶部 MCP 状态与全局控制条
        Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest.withValues(alpha: 0.28),
            border: Border(
              bottom: BorderSide(
                color: scheme.outlineVariant.withValues(alpha: 0.45),
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              Row(
                children: [
                  Container(
                    width: 7.5,
                    height: 7.5,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: mcpRunning
                          ? const Color(0xFF10B981)
                          : (ctrl.mcpServerState == HarnessServerState.error
                              ? scheme.error
                              : scheme.outline),
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          mcpRunning
                              ? '本地 MCP · 127.0.0.1:${ctrl.mcpActivePort}'
                              : (ctrl.supportsLocalMcpServer
                                  ? '本地 MCP 服务未运行'
                                  : '网页端只读展示模式'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '运行中 $runningCount · 待确认 $waitingCount · 已完成 $doneCount',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: scheme.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  ExMindTooltip(
                    message: '快速派发任务',
                    child: AetherIconButton(
                      key: const ValueKey('mission_quick_dispatch_btn'),
                      icon: AetherIcons.send,
                      semanticLabel: '快速派发任务',
                      size: AetherControlSize.small,
                      onPressed: () =>
                          unawaited(_openQuickDispatchDialog(context)),
                    ),
                  ),
                  ExMindTooltip(
                    message: '刷新跨项目会话',
                    child: AetherIconButton(
                      key: const ValueKey('mission_refresh_btn'),
                      icon: AetherIcons.refresh,
                      semanticLabel: '刷新跨项目会话',
                      size: AetherControlSize.small,
                      onPressed: () => unawaited(_refreshBindings()),
                    ),
                  ),
                  ExMindTooltip(
                    message: '配置本地 MCP 与接入方式',
                    child: AetherIconButton(
                      icon: AetherIcons.settings,
                      semanticLabel: '配置本地 MCP',
                      size: AetherControlSize.small,
                      onPressed: widget.onOpenMcpSettings,
                    ),
                  ),
                ],
              ),
              // 默认审阅策略快捷开关
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'MCP 变更默认进入审阅',
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  AetherSwitch(
                    key: const ValueKey('mission_stage_review_switch'),
                    value: ctrl.mcpStageEditsForReview,
                    onChanged: ctrl.setMcpStageEditsForReview,
                  ),
                ],
              ),
            ],
          ),
        ),
        // 2. 待审阅通知区（当前画布审阅 + 后台项目待审阅徽标）
        if (activeMcpReview != null || badges.isNotEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [
                if (activeMcpReview != null)
                  AetherCard(
                    key: const ValueKey('mission_active_review_banner'),
                    variant: AetherCardVariant.filled,
                    compact: true,
                    padding: const EdgeInsets.all(8),
                    child: Row(
                      spacing: 8,
                      children: [
                        AetherIcon(
                          AetherIcons.hub,
                          size: 14,
                          color: colors.primary,
                        ),
                        Expanded(
                          child: Text(
                            '当前画布待审阅：${activeMcpReview.summary}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: colors.onSurface,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                for (final badge in badges)
                  AetherCard(
                    key: ValueKey('mission_review_badge_${badge.key}'),
                    variant: AetherCardVariant.outlined,
                    compact: true,
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 6,
                      children: [
                        Row(
                          spacing: 6,
                          children: [
                            AetherBadge(
                              label: '待审阅 ${badge.nodeIds.length}',
                              tone: AetherTone.warning,
                              bordered: false,
                            ),
                            Expanded(
                              child: Text(
                                '${badge.projectName} · ${badge.sheetTitle}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          badge.summary,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          spacing: 6,
                          children: [
                            AetherButton(
                              label: '忽略',
                              variant: AetherButtonVariant.text,
                              tone: AetherTone.neutral,
                              size: AetherControlSize.small,
                              onPressed: () => ctrl.clearMcpPendingReviewBadge(
                                badge.projectId,
                                badge.sheetId,
                              ),
                            ),
                            AetherButton(
                              label: '前往查看',
                              leadingIcon: AetherIcons.openInNew,
                              variant: AetherButtonVariant.tonal,
                              size: AetherControlSize.small,
                              onPressed: () {
                                ctrl.clearMcpPendingReviewBadge(
                                  badge.projectId,
                                  badge.sheetId,
                                );
                                final targetNode = badge.nodeIds.isNotEmpty
                                    ? badge.nodeIds.first
                                    : '';
                                unawaited(
                                  Future.sync(
                                    () => widget.onJumpToTarget(
                                      badge.projectId,
                                      badge.sheetId,
                                      targetNode,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        // 3. 范围、搜索与状态过滤器
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [
              Row(
                spacing: 6,
                children: [
                  AetherTag(
                    key: const ValueKey('mission_scope_all_tag'),
                    label: '全部项目 (${_entries.length})',
                    checked: _scopeFilter == 'all',
                    onChanged: (_) => setState(() => _scopeFilter = 'all'),
                    showCheckmark: false,
                    size: AetherControlSize.small,
                  ),
                  AetherTag(
                    key: const ValueKey('mission_scope_active_tag'),
                    label: '当前项目',
                    checked: _scopeFilter == 'active',
                    onChanged: (_) => setState(() => _scopeFilter = 'active'),
                    showCheckmark: false,
                    size: AetherControlSize.small,
                  ),
                ],
              ),
              AetherTextField(
                key: const ValueKey('mission_search_field'),
                controller: _searchController,
                hintText: '搜索项目、画布、节点或会话…',
                leadingIcon: AetherIcons.search,
                size: AetherControlSize.small,
                onChanged: (v) => setState(() => _query = v),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    AetherTag(
                      label: '全部 (${scopedEntries.length})',
                      checked: _statusFilter == 'all',
                      onChanged: (_) => setState(() => _statusFilter = 'all'),
                      showCheckmark: false,
                      size: AetherControlSize.small,
                    ),
                    const SizedBox(width: 4),
                    AetherTag(
                      label: '运行中',
                      checked: _statusFilter == 'running',
                      onChanged: (_) =>
                          setState(() => _statusFilter = 'running'),
                      showCheckmark: false,
                      size: AetherControlSize.small,
                    ),
                    const SizedBox(width: 4),
                    AetherTag(
                      label: '等待',
                      checked: _statusFilter == 'waiting',
                      onChanged: (_) =>
                          setState(() => _statusFilter = 'waiting'),
                      showCheckmark: false,
                      size: AetherControlSize.small,
                    ),
                    const SizedBox(width: 4),
                    AetherTag(
                      label: '已完成',
                      checked: _statusFilter == 'done',
                      onChanged: (_) => setState(() => _statusFilter = 'done'),
                      showCheckmark: false,
                      size: AetherControlSize.small,
                    ),
                    const SizedBox(width: 4),
                    AetherTag(
                      label: '异常',
                      checked: _statusFilter == 'error',
                      onChanged: (_) => setState(() => _statusFilter = 'error'),
                      showCheckmark: false,
                      size: AetherControlSize.small,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        // 4. 跨项目会话列表
        Expanded(
          child: _loading
              ? const Center(child: AetherBusyIndicator(size: 22))
              : filtered.isEmpty
                  ? Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(20),
                        child: AetherEmptyState(
                          illustration: AetherIcon(
                            AetherIcons.smartToy,
                            size: 30,
                            color:
                                scheme.onSurfaceVariant.withValues(alpha: 0.6),
                          ),
                          title: scopedEntries.isEmpty
                              ? '暂无跨项目外部 AI 会话'
                              : '当前筛选条件下暂无匹配会话',
                          description:
                              '接入 Antigravity / Codex / DeepSeek Harness 后，所有项目的会话进度与 Todo 将实时汇总在此。',
                          primaryAction: scopedEntries.isEmpty
                              ? AetherButton(
                                  label: '查看 MCP 接入配置',
                                  leadingIcon: AetherIcons.settings,
                                  variant: AetherButtonVariant.tonal,
                                  size: AetherControlSize.small,
                                  onPressed: widget.onOpenMcpSettings,
                                )
                              : null,
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(10, 4, 10, 16),
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final entry = filtered[index];
                        final binding = entry.binding;
                        final statusMeta = _statusMeta(
                          binding.status,
                          scheme,
                          isDark,
                        );
                        final title = extractPlainFirstLine(entry.nodeTitle);
                        final hasBadge = ctrl.pendingMcpReviewBadges.any(
                          (b) =>
                              b.projectId == entry.projectId &&
                              b.sheetId == entry.sheetId,
                        );

                        return AetherCard(
                          key: ValueKey(
                            'mission_session_card_${entry.projectId}_${entry.nodeId}',
                          ),
                          variant: AetherCardVariant.outlined,
                          compact: true,
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 6,
                            children: [
                              // 项目/画布 + 状态
                              Row(
                                spacing: 6,
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${entry.projectTitle} · ${entry.sheetTitle}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                  if (hasBadge)
                                    const AetherBadge(
                                      label: '待审阅',
                                      tone: AetherTone.warning,
                                      bordered: false,
                                    ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: statusMeta.bg,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      statusMeta.label,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        color: statusMeta.fg,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              // 节点标题 + Harness 名称
                              InkWell(
                                borderRadius: BorderRadius.circular(6),
                                onTap: () => unawaited(
                                  Future.sync(
                                    () => widget.onJumpToTarget(
                                      entry.projectId,
                                      entry.sheetId,
                                      entry.nodeId,
                                    ),
                                  ),
                                ),
                                child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 2),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    spacing: 2,
                                    children: [
                                      Text(
                                        title.isEmpty ? '未命名节点' : title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: colors.onSurface,
                                        ),
                                      ),
                                      Text(
                                        '${binding.harnessName} · ${binding.displaySessionLabel}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              if ((binding.summary ?? '').trim().isNotEmpty)
                                Text(
                                  binding.summary!.trim(),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              // Todo 进度条
                              if (entry.todosTotal > 0) ...[
                                Row(
                                  spacing: 8,
                                  children: [
                                    Expanded(
                                      child: AetherProgressBar(
                                        value: entry.todosTotal == 0
                                            ? 0
                                            : entry.todosDone /
                                                entry.todosTotal,
                                        color: statusMeta.fg,
                                        trackColor: scheme.outlineVariant
                                            .withValues(alpha: 0.35),
                                        height: 4,
                                        showStopIndicator: false,
                                      ),
                                    ),
                                    Text(
                                      '${entry.todosDone}/${entry.todosTotal}',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        color: scheme.onSurfaceVariant,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                for (final todo in binding.todos.take(2))
                                  Row(
                                    spacing: 5,
                                    children: [
                                      AetherIcon(
                                        todo.isDone
                                            ? AetherIcons.checkCircle
                                            : AetherIcons.radioButtonUnchecked,
                                        size: 12,
                                        color: todo.isDone
                                            ? const Color(0xFF10B981)
                                            : scheme.onSurfaceVariant,
                                      ),
                                      Expanded(
                                        child: Text(
                                          todo.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: todo.isDone
                                                ? scheme.onSurfaceVariant
                                                : colors.onSurface,
                                            decoration: todo.isDone
                                                ? TextDecoration.lineThrough
                                                : null,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                              // 操作行：定位节点 / 恢复会话 / 派发任务
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  AetherButton(
                                    key: ValueKey(
                                      'mission_jump_${entry.projectId}_${entry.nodeId}',
                                    ),
                                    label: '定位节点',
                                    leadingIcon: AetherIcons.myLocation,
                                    variant: AetherButtonVariant.tonal,
                                    size: AetherControlSize.small,
                                    onPressed: () => unawaited(
                                      Future.sync(
                                        () => widget.onJumpToTarget(
                                          entry.projectId,
                                          entry.sheetId,
                                          entry.nodeId,
                                        ),
                                      ),
                                    ),
                                  ),
                                  AetherButton(
                                    key: ValueKey(
                                      'mission_resume_${entry.projectId}_${entry.nodeId}',
                                    ),
                                    label: '恢复会话',
                                    leadingIcon: AetherIcons.terminal,
                                    variant: AetherButtonVariant.outlined,
                                    tone: AetherTone.neutral,
                                    size: AetherControlSize.small,
                                    onPressed: () => unawaited(
                                      _resumeBinding(context, entry),
                                    ),
                                  ),
                                  AetherButton(
                                    key: ValueKey(
                                      'mission_dispatch_${entry.projectId}_${entry.nodeId}',
                                    ),
                                    label: '派发',
                                    leadingIcon: AetherIcons.send,
                                    variant: AetherButtonVariant.text,
                                    size: AetherControlSize.small,
                                    onPressed: () => unawaited(
                                      _openQuickDispatchDialog(
                                        context,
                                        target: entry,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }
}
