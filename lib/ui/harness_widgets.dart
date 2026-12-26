import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/mind_node.dart';
import '../services/harness_bridge_service.dart';
import '../state/mind_map_controller.dart';
import 'exmind_tooltip.dart';
import 'inspector_shared.dart';

class CodexThreadLink extends StatelessWidget {
  const CodexThreadLink({
    super.key,
    required this.binding,
    required this.onPressed,
  });

  final HarnessBinding binding;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final title = binding.displaySessionLabel;
    return ExMindTooltip(
      message: '在 Codex 中打开「$title」\n${binding.sessionId}',
      child: AetherButton(
        label: title,
        trailingIcon: AetherIcons.openInNew,
        size: AetherControlSize.small,
        variant: AetherButtonVariant.text,
        onPressed: onPressed,
      ),
    );
  }
}

/// 执行本机终端恢复命令前的二次确认弹窗。
/// 非终端命令（URI 深链、Antigravity 窗口唤起、目录打开等）直接返回 `true`。
Future<bool> confirmHarnessTerminalCommand(
  BuildContext context,
  HarnessBinding binding,
) async {
  final cmd = HarnessBridgeService.resolveTerminalCommandForConfirm(binding);
  if (cmd == null) return true;

  final workspace = (binding.workspacePath ?? '').trim();
  final result = await showAetherDialog<bool>(
    context: context,
    width: 460,
    adaptToBottomSheet: true,
    header: const Text('确认执行终端恢复命令'),
    builder: (dialogContext) {
      final theme = Theme.of(dialogContext);
      final scheme = theme.colorScheme;
      return Column(
        key: const ValueKey('confirm_harness_cmd_dialog'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          const AetherInlineAlert(
            tone: AetherFeedbackTone.warning,
            message: '点击后将在本机终端执行以下外部会话恢复命令，请确认命令安全可信：',
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.5),
              ),
            ),
            child: SelectableText(
              cmd,
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: 'monospace',
                height: 1.45,
              ),
            ),
          ),
          if (workspace.isNotEmpty)
            Text(
              '工作目录：$workspace',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
        ],
      );
    },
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
            key: const ValueKey('confirm_harness_cmd_btn'),
            label: '确认执行',
            variant: AetherButtonVariant.filled,
            size: AetherControlSize.small,
            onPressed: () => Navigator.of(dialogContext).pop(true),
          ),
        ],
      ),
    ),
  );
  return result == true;
}

/// 详情页中的外部 AI Harness 联动区（克制展示：最多展开到当前任务 TodoList，不堆积冗长日志）。
class NodeHarnessSection extends StatelessWidget {
  const NodeHarnessSection({
    super.key,
    required this.controller,
    required this.node,
    required this.onOpenMcpSettings,
  });

  final MindMapController controller;
  final MindNode node;
  final VoidCallback onOpenMcpSettings;

  Future<void> _copyNodeId(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: node.id));
    if (!context.mounted) return;
    AetherToastManager.of(context).show(
      '已复制节点 ID：${node.id}',
      tone: AetherFeedbackTone.info,
    );
  }

  Future<void> _openBindDialog(BuildContext context) async {
    final saved = await showAetherDialog<bool>(
      context: context,
      width: 460,
      adaptToBottomSheet: true,
      header: const Text('关联外部 AI Harness 会话'),
      builder: (_) => HarnessBindDialog(controller: controller, node: node),
    );
    if (saved == true && context.mounted) {
      AetherToastManager.of(context).show(
        '已更新外部 AI Harness 会话绑定',
        tone: AetherFeedbackTone.success,
      );
    }
  }

  Future<void> _jumpBack(BuildContext context) async {
    final binding = node.harness;
    if (binding != null && controller.supportsHarnessJumpBack) {
      if (!await confirmHarnessTerminalCommand(context, binding)) return;
      if (!context.mounted) return;
    }
    final result = await controller.jumpBackToNodeHarness(node.id);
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

  Future<void> _openWorkspace(BuildContext context) async {
    final result = await controller.openNodeHarnessWorkspace(node.id);
    if (!context.mounted) return;
    AetherToastManager.of(context).show(
      result.message,
      tone: result.success
          ? AetherFeedbackTone.success
          : AetherFeedbackTone.warning,
    );
  }

  ({Color fg, Color bg}) _statusPalette(
    String status,
    AetherColorPalette colors,
    bool isDark,
  ) {
    return switch (status) {
      'running' || 'done' => (
          fg: isDark ? const Color(0xFF34D399) : const Color(0xFF047857),
          bg: (isDark ? const Color(0xFF10B981) : const Color(0xFF059669))
              .withValues(alpha: isDark ? 0.12 : 0.08),
        ),
      'waiting' => (
          fg: isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
          bg: (isDark ? const Color(0xFFF59E0B) : const Color(0xFFD97706))
              .withValues(alpha: isDark ? 0.12 : 0.08),
        ),
      'error' => (
          fg: isDark ? const Color(0xFFFB7185) : const Color(0xFFBE123C),
          bg: (isDark ? const Color(0xFFF43F5E) : const Color(0xFFE11D48))
              .withValues(alpha: isDark ? 0.12 : 0.08),
        ),
      _ => (
          fg: colors.onSurfaceVariant,
          bg: colors.onSurface.withValues(alpha: 0.06),
        ),
    };
  }

  String _statusText(String status) {
    return switch (status) {
      'running' => '执行中',
      'waiting' => '等待确认',
      'done' => '已完成',
      'error' => '异常中断',
      _ => '已关联',
    };
  }

  String _formatUpdatedAt(DateTime dt) {
    final local = dt.toLocal();
    final mm = local.month.toString().padLeft(2, '0');
    final dd = local.day.toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final mi = local.minute.toString().padLeft(2, '0');
    return '$mm-$dd $hh:$mi';
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final binding = node.harness;
    final statusTone = binding == null
        ? null
        : _statusPalette(binding.status, colors, isDark);
    final mcpReady = controller.supportsLocalMcpServer &&
        controller.mcpServerState == HarnessServerState.running;
    final mcpDotColor = controller.supportsLocalMcpServer
        ? (mcpReady
            ? (isDark ? const Color(0xFF34D399) : const Color(0xFF047857))
            : (isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309)))
        : colors.onSurfaceVariant.withValues(alpha: 0.65);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InspectorSectionHeader(
          title: '外部 AI Harness',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExMindTooltip(
                message: '复制节点 ID（用于会话绑定）',
                child: AetherIconButton(
                  icon: AetherIcons.contentCopy,
                  semanticLabel: '复制节点 ID',
                  size: AetherControlSize.small,
                  onPressed: () => unawaited(_copyNodeId(context)),
                ),
              ),
              ExMindTooltip(
                message: '本地 MCP 服务设置',
                child: AetherIconButton(
                  icon: AetherIcons.settings,
                  semanticLabel: '本地 MCP 与 Hook 服务设置',
                  size: AetherControlSize.small,
                  onPressed: onOpenMcpSettings,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (binding == null)
          InspectorSurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: mcpDotColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        controller.supportsLocalMcpServer
                            ? (mcpReady
                                ? '本地 MCP 已就绪 · :${controller.mcpActivePort}'
                                : '本地 MCP 未启动')
                            : '网页端仅展示同步快照',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    AetherButton(
                      label: '关联会话',
                      leadingIcon: AetherIcons.hub,
                      variant: AetherButtonVariant.tonal,
                      size: AetherControlSize.small,
                      onPressed: () => unawaited(_openBindDialog(context)),
                    ),
                    AetherButton(
                      label: '复制节点 ID',
                      leadingIcon: AetherIcons.contentCopy,
                      variant: AetherButtonVariant.text,
                      tone: AetherTone.neutral,
                      size: AetherControlSize.small,
                      onPressed: () => unawaited(_copyNodeId(context)),
                    ),
                  ],
                ),
              ],
            ),
          )
        else
          InspectorSurfaceCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                // 头部：状态圆点 + 来源名 + 低饱和状态标签 + 更新时间
                Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: statusTone!.fg,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        binding.harnessName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: statusTone.bg,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        _statusText(binding.status),
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: statusTone.fg,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _formatUpdatedAt(binding.updatedAt),
                      style: TextStyle(
                        fontSize: 10.5,
                        color: colors.onSurfaceVariant.withValues(alpha: 0.78),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                // 对话标题 + 等宽会话 ID
                if (controller.supportsHarnessJumpBack &&
                    HarnessBridgeService.codexThreadUri(binding) != null)
                  CodexThreadLink(
                    binding: binding,
                    onPressed: () => unawaited(_jumpBack(context)),
                  )
                else if ((binding.sessionTitle ?? '').trim().isNotEmpty)
                  Text(
                    binding.sessionTitle!.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: colors.onSurface,
                    ),
                  ),
                if (binding.sessionId.isNotEmpty)
                  Text(
                    'ID ${binding.sessionId}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontFamily: 'Consolas',
                      fontFamilyFallback: const [
                        'JetBrains Mono',
                        'Courier New',
                        'MiSans',
                        'monospace',
                      ],
                      color: colors.onSurfaceVariant.withValues(alpha: 0.72),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                if ((binding.summary ?? '').trim().isNotEmpty)
                  Text(
                    binding.summary!.trim(),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.45,
                      color: colors.onSurface.withValues(alpha: 0.88),
                    ),
                  ),
                // 克制展示：最多展开到当前任务执行 TodoList
                if (binding.todos.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 6,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '执行清单 (TodoList)',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${binding.doneTodoCount}/${binding.totalTodoCount}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: statusTone.fg,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: SizedBox(
                            height: 3,
                            width: double.infinity,
                            child: Stack(
                              children: [
                                ColoredBox(
                                  color: colors.onSurface
                                      .withValues(alpha: isDark ? 0.08 : 0.07),
                                  child: const SizedBox.expand(),
                                ),
                                FractionallySizedBox(
                                  widthFactor: binding.totalTodoCount <= 0
                                      ? 0.0
                                      : (binding.doneTodoCount /
                                              binding.totalTodoCount)
                                          .clamp(0.0, 1.0),
                                  child: ColoredBox(
                                    color: statusTone.fg,
                                    child: const SizedBox.expand(),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        for (final todo in binding.todos)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(top: 1.5),
                                child: AetherIcon(
                                  todo.isDone || todo.status == 'done'
                                      ? AetherIcons.checkCircle
                                      : (todo.status == 'in_progress'
                                          ? AetherIcons.playArrow
                                          : AetherIcons.radioButtonUnchecked),
                                  size: 13,
                                  color: todo.isDone || todo.status == 'done'
                                      ? (isDark
                                          ? const Color(0xFF34D399)
                                          : const Color(0xFF047857))
                                      : (todo.status == 'in_progress'
                                          ? colors.primary
                                          : colors.onSurfaceVariant
                                              .withValues(alpha: 0.72)),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  todo.title,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    height: 1.4,
                                    decoration:
                                        todo.isDone || todo.status == 'done'
                                            ? TextDecoration.lineThrough
                                            : null,
                                    color: todo.isDone || todo.status == 'done'
                                        ? colors.onSurfaceVariant
                                        : colors.onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                // 反向跳转现场 + 编辑 + 解绑
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    AetherButton(
                      label: controller.supportsHarnessJumpBack
                          ? '跳转原对话'
                          : '只读快照',
                      leadingIcon: AetherIcons.openInNew,
                      variant: AetherButtonVariant.tonal,
                      size: AetherControlSize.small,
                      onPressed: () => unawaited(_jumpBack(context)),
                    ),
                    if (controller.supportsHarnessJumpBack &&
                        (binding.workspacePath ?? '').trim().isNotEmpty)
                      ExMindTooltip(
                        message: '打开原工作区文件夹',
                        child: AetherIconButton(
                          icon: AetherIcons.folderOpen,
                          semanticLabel: '打开原工作区文件夹',
                          size: AetherControlSize.small,
                          onPressed: () => unawaited(_openWorkspace(context)),
                        ),
                      ),
                    AetherButton(
                      label: '编辑',
                      leadingIcon: AetherIcons.edit,
                      variant: AetherButtonVariant.text,
                      tone: AetherTone.neutral,
                      size: AetherControlSize.small,
                      onPressed: () => unawaited(_openBindDialog(context)),
                    ),
                    AetherButton(
                      label: '解绑',
                      leadingIcon: AetherIcons.close,
                      variant: AetherButtonVariant.text,
                      tone: AetherTone.danger,
                      size: AetherControlSize.small,
                      onPressed: () {
                        controller.unbindHarness(node.id);
                        AetherToastManager.of(context).show(
                          '已解除该节点的 Harness 关联（Ctrl+Z 可撤销）',
                          tone: AetherFeedbackTone.info,
                        );
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// 手动绑定/编辑外部 AI Harness 会话弹窗。
class HarnessBindDialog extends StatefulWidget {
  const HarnessBindDialog({
    super.key,
    required this.controller,
    required this.node,
  });

  final MindMapController controller;
  final MindNode node;

  @override
  State<HarnessBindDialog> createState() => _HarnessBindDialogState();
}

class _HarnessBindDialogState extends State<HarnessBindDialog> {
  static const List<String> _presetHarnesses = <String>[
    'Antigravity',
    'Codex CLI',
    'DeepSeek Harness',
  ];

  late final TextEditingController _nameCtrl;
  late final TextEditingController _titleCtrl;
  late final TextEditingController _sessionCtrl;
  late final TextEditingController _workspaceCtrl;
  late final TextEditingController _resumeCtrl;
  late final TextEditingController _summaryCtrl;
  late String _status;

  @override
  void initState() {
    super.initState();
    final existing = widget.node.harness;
    _nameCtrl = TextEditingController(
      text: existing?.harnessName ?? 'Antigravity',
    );
    _titleCtrl = TextEditingController(
      text: existing?.sessionTitle ?? '',
    );
    _sessionCtrl = TextEditingController(
      text: existing?.sessionId ?? '',
    );
    _workspaceCtrl = TextEditingController(
      text: existing?.workspacePath ?? '',
    );
    _resumeCtrl = TextEditingController(
      text: existing?.resumeCommand ?? '',
    );
    _summaryCtrl = TextEditingController(
      text: existing?.summary ?? '',
    );
    _status = existing?.status ?? 'running';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _titleCtrl.dispose();
    _sessionCtrl.dispose();
    _workspaceCtrl.dispose();
    _resumeCtrl.dispose();
    _summaryCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    widget.controller.bindHarnessSession(
      nodeId: widget.node.id,
      harnessName: _nameCtrl.text,
      sessionId: _sessionCtrl.text,
      sessionTitle:
          _titleCtrl.text.trim().isEmpty ? null : _titleCtrl.text.trim(),
      status: _status,
      workspacePath:
          _workspaceCtrl.text.trim().isEmpty ? null : _workspaceCtrl.text.trim(),
      resumeCommand:
          _resumeCtrl.text.trim().isEmpty ? null : _resumeCtrl.text.trim(),
      summary:
          _summaryCtrl.text.trim().isEmpty ? null : _summaryCtrl.text.trim(),
      recordUndo: true,
    );
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const ValueKey('harness_bind_dialog'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final preset in _presetHarnesses)
              AetherTag(
                label: preset,
                checked: _nameCtrl.text.trim() == preset,
                onPressed: () {
                  setState(() {
                    _nameCtrl.text = preset;
                    if (preset == 'Codex CLI' &&
                        _resumeCtrl.text.trim().isEmpty &&
                        _sessionCtrl.text.trim().isNotEmpty) {
                      _resumeCtrl.text =
                          'codex resume ${_sessionCtrl.text.trim()}';
                    }
                  });
                },
              ),
          ],
        ),
        AetherTextField(
          controller: _nameCtrl,
          hintText: 'Harness 名称（如 Antigravity / Codex CLI）',
          size: AetherControlSize.small,
          textInputAction: TextInputAction.next,
          onChanged: (_) => setState(() {}),
        ),
        AetherTextField(
          controller: _titleCtrl,
          hintText: '本地对话标题（如：ExMind 项目开发）',
          size: AetherControlSize.small,
          textInputAction: TextInputAction.next,
        ),
        AetherTextField(
          controller: _sessionCtrl,
          hintText: '会话 ID（留空将自动生成）',
          size: AetherControlSize.small,
          textInputAction: TextInputAction.next,
        ),
        AetherSegmentedControl<String>(
          size: AetherControlSize.small,
          value: _status,
          onChanged: (v) => setState(() => _status = v),
          segments: const [
            AetherSegment(value: 'running', label: '执行中'),
            AetherSegment(value: 'waiting', label: '待确认'),
            AetherSegment(value: 'done', label: '已完成'),
            AetherSegment(value: 'error', label: '异常'),
          ],
        ),
        AetherTextField(
          controller: _workspaceCtrl,
          hintText: '工作区目录（可选，如 G:\\Projects\\MyRepo）',
          size: AetherControlSize.small,
          textInputAction: TextInputAction.next,
        ),
        AetherTextField(
          controller: _resumeCtrl,
          hintText: '恢复命令或链接（Codex 桌面对话只需填写会话 ID）',
          size: AetherControlSize.small,
          textInputAction: TextInputAction.next,
        ),
        AetherTextField(
          controller: _summaryCtrl,
          hintText: '一句话当前进展摘要（可选）',
          size: AetherControlSize.small,
          textInputAction: TextInputAction.done,
          minLines: 1,
          maxLines: 2,
        ),
        const AetherInlineAlert(
          tone: AetherFeedbackTone.info,
          message:
              '正常使用无需手动填写，外部 AI 通过本地 MCP 工具 bind_harness_session 会自动绑定并刷新 TodoList。',
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          spacing: 8,
          children: [
            AetherButton(
              label: '取消',
              variant: AetherButtonVariant.text,
              tone: AetherTone.neutral,
              size: AetherControlSize.small,
              onPressed: () => Navigator.of(context).pop(false),
            ),
            AetherButton(
              label: '保存绑定',
              variant: AetherButtonVariant.filled,
              size: AetherControlSize.small,
              onPressed: _submit,
            ),
          ],
        ),
      ],
    );
  }
}
