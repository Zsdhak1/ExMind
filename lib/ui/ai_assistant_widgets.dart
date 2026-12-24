import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/markdown_node_content.dart';
import '../models/mind_node.dart';
import '../models/node_chat.dart';
import '../state/mind_map_controller.dart';

/// 右侧检查器第四页：节点级 AI 助手（上下文对话 + 一键拆解子任务 + AI 回复一键转子节点）。
class NodeAiChatTab extends StatefulWidget {
  const NodeAiChatTab({
    super.key,
    required this.controller,
    required this.node,
    required this.onOpenAiSettings,
  });

  final MindMapController controller;
  final MindNode node;
  final VoidCallback onOpenAiSettings;

  @override
  State<NodeAiChatTab> createState() => _NodeAiChatTabState();
}

class _NodeAiChatTabState extends State<NodeAiChatTab> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  static const List<String> _quickPrompts = <String>[
    '帮我拆解具体执行步骤',
    '分析这个节点的风险和遗漏点',
    '给出 3 条最优先落地的行动建议',
  ];

  @override
  void initState() {
    super.initState();
    unawaited(widget.controller.ensureNodeChatLoaded(widget.node.id));
  }

  @override
  void didUpdateWidget(covariant NodeAiChatTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.node.id != widget.node.id) {
      unawaited(widget.controller.ensureNodeChatLoaded(widget.node.id));
    }
  }

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    });
  }

  Future<void> _handleDecompose() async {
    final ctrl = widget.controller;
    if (!ctrl.isAiConfigured) {
      AetherToastManager.of(context).show(
        '请先在设置页配置 AI 接口密钥',
        tone: AetherFeedbackTone.warning,
      );
      widget.onOpenAiSettings();
      return;
    }
    try {
      final added = await ctrl.decomposeNodeWithAi(widget.node.id);
      if (!mounted) return;
      AetherToastManager.of(context).show(
        added > 0 ? '已拆解并添加 $added 个可执行子任务（Ctrl+Z 可撤销）' : '未生成新的子任务',
        tone: added > 0 ? AetherFeedbackTone.success : AetherFeedbackTone.info,
      );
    } catch (error) {
      if (!mounted) return;
      AetherToastManager.of(context).show(
        error.toString(),
        tone: AetherFeedbackTone.danger,
      );
    }
  }

  Future<void> _handleSend([String? presetPrompt]) async {
    final ctrl = widget.controller;
    if (!ctrl.isAiConfigured) {
      AetherToastManager.of(context).show(
        '请先在设置页配置 AI 接口密钥',
        tone: AetherFeedbackTone.warning,
      );
      widget.onOpenAiSettings();
      return;
    }

    final text = (presetPrompt ?? _inputController.text).trim();
    if (text.isEmpty || ctrl.isNodeChatSending(widget.node.id)) return;
    if (presetPrompt == null) {
      _inputController.clear();
    }
    _scrollToBottom();

    try {
      await ctrl.sendNodeChatMessage(widget.node.id, text);
      if (mounted) _scrollToBottom();
    } catch (error) {
      if (!mounted) return;
      if (presetPrompt == null && _inputController.text.isEmpty) {
        _inputController.text = text;
      }
      AetherToastManager.of(context).show(
        error.toString(),
        tone: AetherFeedbackTone.danger,
      );
    }
  }

  void _handleConvertReply(String content, {required bool asTasks}) {
    final added = widget.controller.convertAiReplyToChildNodes(
      widget.node.id,
      content,
      asTasks: asTasks,
    );
    if (!mounted) return;
    AetherToastManager.of(context).show(
      added > 0
          ? '已转为 $added 个${asTasks ? '待办子任务' : '子节点'}（Ctrl+Z 可撤销）'
          : '未能从该回复中提取有效条目',
      tone: added > 0 ? AetherFeedbackTone.success : AetherFeedbackTone.warning,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final messages = ctrl.nodeChatMessages(widget.node.id);
    final isDecomposing = ctrl.isAiDecomposingNode(widget.node.id);
    final isSending = ctrl.isNodeChatSending(widget.node.id);
    final plainTitle = extractPlainFirstLine(widget.node.title);

    return Column(
      children: [
        // 顶部节点上下文条 + 一键拆解子任务
        Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: colors.outlineVariant.withValues(alpha: 0.55),
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Row(
                children: [
                  AetherIcon(
                    AetherIcons.autoAwesome,
                    size: 14,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      plainTitle.isEmpty ? '当前节点' : plainTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  if (messages.isNotEmpty)
                    Tooltip(
                      message: '清空当前节点对话',
                      child: AetherIconButton(
                        icon: AetherIcons.clearAll,
                        semanticLabel: '清空当前节点对话',
                        size: AetherControlSize.small,
                        onPressed: isSending
                            ? null
                            : () => ctrl.clearNodeChat(widget.node.id),
                      ),
                    ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: AetherButton(
                      label: isDecomposing ? '正在拆解任务...' : '一键拆解为子任务',
                      leadingIcon: AetherIcons.accountTree,
                      variant: AetherButtonVariant.tonal,
                      size: AetherControlSize.small,
                      onPressed: isDecomposing ? null : _handleDecompose,
                    ),
                  ),
                ],
              ),
              if (!ctrl.isAiConfigured)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: colors.outlineVariant.withValues(alpha: 0.6),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '尚未配置 AI 密钥，填好后即可对话与拆解',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      AetherButton(
                        label: '去配置',
                        variant: AetherButtonVariant.text,
                        size: AetherControlSize.small,
                        onPressed: widget.onOpenAiSettings,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        // 对话消息区
        Expanded(
          child: messages.isEmpty
              ? ListView(
                  padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
                  children: [
                    Text(
                      '围绕「${plainTitle.isEmpty ? '当前节点' : plainTitle}」向 AI 提问，会自动带上父级路径、备注与附件信息。',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.5,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '快捷提问',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final prompt in _quickPrompts)
                          AetherTag(
                            label: prompt,
                            outlined: true,
                            onPressed: isSending
                                ? null
                                : () => _handleSend(prompt),
                          ),
                      ],
                    ),
                  ],
                )
              : ListView.separated(
                  controller: _scrollController,
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                  itemCount: messages.length + (isSending ? 1 : 0),
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    if (index >= messages.length) {
                      return Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: colors.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 12,
                                height: 12,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.8,
                                  color: scheme.primary,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'AI 正在思考...',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    final msg = messages[index];
                    return _ChatBubble(
                      message: msg,
                      onConvertNodes: () =>
                          _handleConvertReply(msg.content, asTasks: false),
                      onConvertTasks: () =>
                          _handleConvertReply(msg.content, asTasks: true),
                    );
                  },
                ),
        ),
        // 底部输入框
        Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(
                color: colors.outlineVariant.withValues(alpha: 0.55),
              ),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: AetherTextField(
                  controller: _inputController,
                  hintText: '围绕该节点提问或讨论...',
                  size: AetherControlSize.small,
                  minLines: 1,
                  maxLines: 4,
                  onSubmitted: (_) => _handleSend(),
                ),
              ),
              const SizedBox(width: 6),
              Tooltip(
                message: '发送消息',
                child: AetherIconButton(
                  icon: AetherIcons.arrowUpward,
                  semanticLabel: '发送 AI 对话消息',
                  variant: AetherIconButtonVariant.filled,
                  size: AetherControlSize.small,
                  onPressed: isSending ? null : () => _handleSend(),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ChatBubble extends StatelessWidget {
  const _ChatBubble({
    required this.message,
    required this.onConvertNodes,
    required this.onConvertTasks,
  });

  final ChatMessage message;
  final VoidCallback onConvertNodes;
  final VoidCallback onConvertTasks;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final isUser = message.role == 'user';
    final isDark = colors.scheme.brightness == Brightness.dark;

    if (isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 230),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          decoration: BoxDecoration(
            color: colors.primary.withValues(alpha: isDark ? 0.24 : 0.14),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: colors.primary.withValues(alpha: isDark ? 0.35 : 0.24),
            ),
          ),
          child: SelectableText(
            message.content,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.45,
              color: colors.onSurface,
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(11, 9, 11, 8),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          SelectableText(
            message.content,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.5,
              color: colors.onSurface,
            ),
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              AetherTag(
                label: '转为子节点',
                leadingIcon: AetherIcons.subdirectoryArrowRight,
                size: AetherControlSize.small,
                outlined: true,
                onPressed: onConvertNodes,
              ),
              AetherTag(
                label: '转为待办任务',
                leadingIcon: AetherIcons.taskAlt,
                size: AetherControlSize.small,
                outlined: true,
                onPressed: onConvertTasks,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 一句话 AI 生成项目导图弹窗（独立 StatefulWidget 避免退出动画期间提前销毁控制器）。
class AiGenerateProjectDialog extends StatefulWidget {
  const AiGenerateProjectDialog({
    super.key,
    required this.controller,
    required this.onOpenAiSettings,
  });

  final MindMapController controller;
  final VoidCallback onOpenAiSettings;

  @override
  State<AiGenerateProjectDialog> createState() =>
      _AiGenerateProjectDialogState();
}

class _AiGenerateProjectDialogState extends State<AiGenerateProjectDialog> {
  final TextEditingController _promptController = TextEditingController();
  bool _generating = false;
  String? _errorText;

  static const List<String> _examples = <String>[
    '三个月独立开发个人效率软件并上线',
    '筹备机器人竞赛从硬件选型到联调验收',
    '规划一次 5 天川西自驾旅行攻略与清单',
  ];

  @override
  void dispose() {
    _promptController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final prompt = _promptController.text.trim();
    if (prompt.isEmpty) {
      setState(() => _errorText = '请先输入一句话描述你想规划的项目或主题');
      return;
    }
    if (!widget.controller.isAiConfigured) {
      setState(() => _errorText = '尚未配置 AI 接口密钥，请先点击下方“去配置 AI”');
      return;
    }

    setState(() {
      _generating = true;
      _errorText = null;
    });
    try {
      final project = await widget.controller.generateProjectFromAi(
        prompt: prompt,
      );
      if (mounted) {
        Navigator.of(context).pop(project.name);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _generating = false;
          _errorText = error.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final configured = widget.controller.isAiConfigured;

    return AlertDialog(
      title: Row(
        children: [
          AetherIcon(
            AetherIcons.autoAwesome,
            size: 18,
            color: colors.primary,
          ),
          const SizedBox(width: 8),
          const Text('AI 一句话生成项目导图'),
        ],
      ),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Text(
              '用一句话说出你的目标、场景或时间线，AI 会自动生成 3 层导图框架与可执行任务清单，并存为独立新项目。',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: colors.onSurfaceVariant,
              ),
            ),
            AetherTextField(
              controller: _promptController,
              hintText: '例如：准备年底毕业设计，包含调研、系统实现、实验对比与论文答辩',
              minLines: 2,
              maxLines: 4,
              enabled: !_generating,
              onSubmitted: (_) => _submit(),
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final example in _examples)
                  AetherTag(
                    label: example,
                    size: AetherControlSize.small,
                    outlined: true,
                    onPressed: _generating
                        ? null
                        : () {
                            _promptController.text = example;
                            setState(() => _errorText = null);
                          },
                  ),
              ],
            ),
            if (!configured)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '当前未配置 AI 接口密钥，需先在设置中填写后才能生成。',
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _generating
                          ? null
                          : () {
                              Navigator.of(context).pop();
                              widget.onOpenAiSettings();
                            },
                      child: const Text('去配置 AI'),
                    ),
                  ],
                ),
              ),
            if (_errorText != null)
              Text(
                _errorText!,
                style: TextStyle(
                  fontSize: 12,
                  color: colors.semantic.danger.base,
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _generating ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton.icon(
          onPressed: _generating ? null : _submit,
          icon: _generating
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const AetherIcon(AetherIcons.autoAwesome, size: 15),
          label: Text(_generating ? '正在生成导图...' : '生成导图'),
        ),
      ],
    );
  }
}
