import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';

import '../canvas/markdown_node_content.dart';
import '../models/ai_config.dart';
import '../models/mind_map_project.dart';
import '../models/mind_node.dart';
import '../models/node_chat.dart';
import '../services/ai_document_reader_service.dart';
import '../services/attachment_service.dart';
import '../services/online_file_service.dart';
import '../state/mind_map_controller.dart';
import 'app_update_dialog.dart';
import 'exmind_tooltip.dart';
import 'inspector_shared.dart';

/// 右侧检查器第四页：节点级多模态 AI 助手（跨服务商模型切换 + 思考强度 + 透明上下文来源 +
/// 流式 Markdown 气泡 + 思维链折叠 + 节点引用定位 + 结构化导图提案预览与应用）。
class NodeAiChatTab extends StatefulWidget {
  const NodeAiChatTab({
    super.key,
    required this.controller,
    required this.node,
    required this.onOpenAiSettings,
    this.onFocusNode,
  });

  final MindMapController controller;
  final MindNode node;
  final VoidCallback onOpenAiSettings;
  final ValueChanged<String>? onFocusNode;

  @override
  State<NodeAiChatTab> createState() => _NodeAiChatTabState();
}

class _NodeAiChatTabState extends State<NodeAiChatTab> {
  final TextEditingController _inputController = TextEditingController();
  final FocusNode _inputFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();

  AiContextBundle? _contextBundle;
  int _bundleRequestToken = 0;
  String _lastContextFingerprint = '';
  bool _extractingDocumentBranch = false;
  bool _requestStructuredProposal = false;
  String? _editingMessageId;

  static const List<String> _defaultQuickPrompts = <String>[
    '帮我拆解具体执行步骤',
    '分析这个节点的风险和遗漏点',
    '给出 3 条最优先落地的行动建议',
  ];

  static const List<String> _fileQuickPrompts = <String>[
    '总结这份文档的核心要点',
    '从文档提炼思维导图分支',
    '提取文档中的待办行动项',
  ];

  static const List<String> _imageQuickPrompts = <String>[
    '提取图片中的文字与核心信息',
    '把这张图的结构整理为导图分支',
    '分析图中的关键问题与改进建议',
  ];

  static const List<String> _codeQuickPrompts = <String>[
    '解释这段代码的核心逻辑',
    '审查潜在 Bug 与边界风险',
    '给出重构与性能优化建议',
  ];

  static const List<String> _branchQuickPrompts = <String>[
    '帮我归类整理当前子分支',
    '分析这个节点的风险和遗漏点',
    '提炼一份精简节点备注',
    '帮我拆解具体执行步骤',
  ];

  late Listenable _chatListenable;

  @override
  void initState() {
    super.initState();
    _chatListenable = Listenable.merge(<Listenable>[
      widget.controller,
      widget.controller.aiStreamingDraftsRevision,
    ]);
    widget.controller.addListener(_onControllerChanged);
    _contextBundle = widget.controller.cachedAiContextBundle(widget.node.id);
    unawaited(widget.controller.ensureNodeChatLoaded(widget.node.id));
    _refreshContextBundle(force: true);
  }

  @override
  void didUpdateWidget(covariant NodeAiChatTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
      _chatListenable = Listenable.merge(<Listenable>[
        widget.controller,
        widget.controller.aiStreamingDraftsRevision,
      ]);
    }
    if (oldWidget.node.id != widget.node.id ||
        oldWidget.controller != widget.controller) {
      _editingMessageId = null;
      _contextBundle = widget.controller.cachedAiContextBundle(widget.node.id);
      unawaited(widget.controller.ensureNodeChatLoaded(widget.node.id));
      _refreshContextBundle(force: true);
    } else if (oldWidget.node != widget.node) {
      _refreshContextBundle();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _inputController.dispose();
    _inputFocusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    _refreshContextBundle();
  }

  String _computeContextFingerprint() {
    final ctrl = widget.controller;
    final project = ctrl.activeProject;
    final excluded = ctrl.aiExcludedSourceIds.toList()..sort();
    final activeNode = project?.nodes[widget.node.id] ?? widget.node;
    return [
      project?.id ?? '',
      project?.updatedAt.microsecondsSinceEpoch ?? 0,
      activeNode.id,
      activeNode.updatedAt.microsecondsSinceEpoch,
      activeNode.kind.index,
      activeNode.attachments.length,
      ctrl.aiContextScope.index,
      ctrl.aiFetchWebLinks ? 1 : 0,
      excluded.join(','),
    ].join('|');
  }

  void _refreshContextBundle({bool force = false}) {
    final fp = _computeContextFingerprint();
    if (!force && fp == _lastContextFingerprint) return;
    _lastContextFingerprint = fp;
    final token = ++_bundleRequestToken;
    final targetNodeId = widget.node.id;
    unawaited(
      widget.controller
          .buildAiContextBundle(targetNodeId)
          .then((bundle) {
        if (!mounted ||
            token != _bundleRequestToken ||
            widget.node.id != targetNodeId) {
          return;
        }
        setState(() {
          _contextBundle = bundle;
        });
      }).catchError((_) {
        // 忽略偶发异步读取异常，避免打断面板交互
      }),
    );
  }

  void _showToast(
    String message, {
    AetherFeedbackTone tone = AetherFeedbackTone.info,
  }) {
    if (!mounted) return;
    if (context.findAncestorWidgetOfExactType<AetherToastManager>() == null) {
      return;
    }
    AetherToastManager.of(context).show(message, tone: tone);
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

  List<String> _quickPromptsFor(MindNode node) {
    if (node.kind == NodeKind.image) {
      return _imageQuickPrompts;
    }
    if (node.kind == NodeKind.file || node.attachments.isNotEmpty) {
      return _fileQuickPrompts;
    }
    if (node.kind == NodeKind.code) {
      return _codeQuickPrompts;
    }
    if (node.childrenIds.length >= 3) {
      return _branchQuickPrompts;
    }
    return _defaultQuickPrompts;
  }

  Future<void> _handleDecompose() async {
    final ctrl = widget.controller;
    if (!ctrl.isAiConfigured) {
      _showToast('请先在设置页配置 AI 接口密钥', tone: AetherFeedbackTone.warning);
      widget.onOpenAiSettings();
      return;
    }
    try {
      final added = await ctrl.decomposeNodeWithAi(widget.node.id);
      if (!mounted) return;
      _showToast(
        added > 0 ? '已拆解并添加 $added 个可执行子任务（Ctrl+Z 可撤销）' : '未生成新的子任务',
        tone: added > 0 ? AetherFeedbackTone.success : AetherFeedbackTone.info,
      );
    } catch (error) {
      if (!mounted) return;
      _showToast(error.toString(), tone: AetherFeedbackTone.danger);
    }
  }

  Future<void> _handleExtractDocumentBranch() async {
    final ctrl = widget.controller;
    if (!ctrl.isAiConfigured) {
      _showToast('请先在设置页配置 AI 接口密钥', tone: AetherFeedbackTone.warning);
      widget.onOpenAiSettings();
      return;
    }
    setState(() => _extractingDocumentBranch = true);
    try {
      final added = await ctrl.extractBranchFromNodeDocument(widget.node.id);
      if (!mounted) return;
      _showToast(
        added > 0
            ? '已提炼并添加 $added 个导图分支（可在画布审阅或 Ctrl+Z 撤销）'
            : '未能从当前文档/图片中提炼出新的分支',
        tone: added > 0 ? AetherFeedbackTone.success : AetherFeedbackTone.info,
      );
    } catch (error) {
      if (!mounted) return;
      _showToast(error.toString(), tone: AetherFeedbackTone.danger);
    } finally {
      if (mounted) {
        setState(() => _extractingDocumentBranch = false);
      }
    }
  }

  Future<void> _handleSend([String? presetPrompt]) async {
    final ctrl = widget.controller;
    if (!ctrl.isAiConfigured) {
      _showToast('请先在设置页配置 AI 接口密钥', tone: AetherFeedbackTone.warning);
      widget.onOpenAiSettings();
      return;
    }

    final text = (presetPrompt ?? _inputController.text).trim();
    if (text.isEmpty || ctrl.isNodeChatSending(widget.node.id)) return;
    final editingId = presetPrompt == null ? _editingMessageId : null;
    if (presetPrompt == null) {
      _inputController.clear();
      if (_editingMessageId != null) {
        setState(() => _editingMessageId = null);
      }
    }
    _scrollToBottom();

    try {
      if (editingId != null) {
        await ctrl.editAndResendNodeChatMessage(
          widget.node.id,
          editingId,
          text,
          requestStructuredProposal: _requestStructuredProposal,
        );
      } else {
        await ctrl.sendNodeChatMessage(
          widget.node.id,
          text,
          requestStructuredProposal: _requestStructuredProposal,
        );
      }
      if (mounted) _scrollToBottom();
    } catch (error) {
      if (!mounted) return;
      final errorText = error.toString();
      if (presetPrompt == null && _inputController.text.isEmpty) {
        _inputController.text = text;
        if (editingId != null) {
          setState(() => _editingMessageId = editingId);
        }
      }
      final isStopped = errorText.contains('已停止生成');
      _showToast(
        errorText,
        tone: isStopped ? AetherFeedbackTone.info : AetherFeedbackTone.danger,
      );
    }
  }

  Future<void> _handleRegenerateLast() async {
    final ctrl = widget.controller;
    if (!ctrl.isAiConfigured) {
      _showToast('请先在设置页配置 AI 接口密钥', tone: AetherFeedbackTone.warning);
      widget.onOpenAiSettings();
      return;
    }
    if (ctrl.isNodeChatSending(widget.node.id)) return;
    _scrollToBottom();
    try {
      await ctrl.regenerateLastNodeChatReply(
        widget.node.id,
        requestStructuredProposal: _requestStructuredProposal,
      );
      if (mounted) _scrollToBottom();
    } catch (error) {
      if (!mounted) return;
      final errorText = error.toString();
      _showToast(
        errorText,
        tone: errorText.contains('已停止生成')
            ? AetherFeedbackTone.info
            : AetherFeedbackTone.danger,
      );
    }
  }

  void _handleBeginEditMessage(ChatMessage msg) {
    setState(() => _editingMessageId = msg.id);
    _inputController
      ..text = msg.content
      ..selection = TextSelection.collapsed(offset: msg.content.length);
    _inputFocusNode.requestFocus();
  }

  void _handleCancelEditMessage() {
    setState(() => _editingMessageId = null);
    _inputController.clear();
  }

  Future<void> _handleCopyText(String text, {String label = '已复制到剪贴板'}) async {
    await Clipboard.setData(ClipboardData(text: text));
    _showToast(label, tone: AetherFeedbackTone.success);
  }

  void _handleConvertReply(String content, {required bool asTasks}) {
    final added = widget.controller.convertAiReplyToChildNodes(
      widget.node.id,
      content,
      asTasks: asTasks,
    );
    _showToast(
      added > 0
          ? '已转为 $added 个${asTasks ? '待办子任务' : '子节点'}（Ctrl+Z 可撤销）'
          : '未能从该回复中提取有效条目',
      tone: added > 0 ? AetherFeedbackTone.success : AetherFeedbackTone.warning,
    );
  }

  void _handleApplyProposal(String messageId) {
    final result = widget.controller.applyAiActionProposalWithResult(
      widget.node.id,
      messageId,
    );
    if (result.isSuccess) {
      _showToast(
        '已应用提案变更到画布（支持审阅或 Ctrl+Z 撤销）',
        tone: AetherFeedbackTone.success,
      );
    } else if (result.failureReason != null &&
        result.failureReason!.trim().isNotEmpty) {
      _showToast(
        result.failureReason!,
        tone: AetherFeedbackTone.warning,
      );
    } else {
      _showToast(
        '该提案已应用或没有可执行变更',
        tone: AetherFeedbackTone.info,
      );
    }
  }

  void _handleFocusNode(String nodeId) {
    if (widget.onFocusNode != null) {
      widget.onFocusNode!(nodeId);
    } else {
      widget.controller.selectNode(nodeId);
    }
  }

  List<AetherMenuEntry> _buildModelMenuItems(AiConfig config) {
    final ctrl = widget.controller;
    final activeProviderId = config.activeProvider.id;
    final activeModelId = config.activeModel.id;
    final allRefs = config.allModels;

    final grouped = <String, ({String name, List<AiModelRef> refs})>{};
    for (final ref in allRefs) {
      final bucket = grouped.putIfAbsent(
        ref.providerId,
        () => (
          name: ref.providerName.trim().isEmpty
              ? ref.providerId
              : ref.providerName.trim(),
          refs: <AiModelRef>[],
        ),
      );
      bucket.refs.add(ref);
    }

    final entries = <AetherMenuEntry>[];
    for (final group in grouped.values) {
      entries.add(AetherMenuSectionHeader(group.name));
      for (final ref in group.refs) {
        final model = ref.model;
        final hints = <String>[
          if (model.supportsVision) '视觉',
          if (model.supportsReasoning) '推理',
        ];
        final selected =
            ref.providerId == activeProviderId && model.id == activeModelId;
        entries.add(
          AetherMenuItem(
            model.effectiveLabel,
            icon: model.supportsVision
                ? AetherIcons.visibility
                : (model.supportsReasoning
                    ? AetherIcons.lightbulb
                    : AetherIcons.smartToy),
            shortcut: hints.isEmpty ? null : ' ${hints.join(' · ')}',
            checked: selected,
            onPressed: () => ctrl.selectAiModel(ref.providerId, model.id),
          ),
        );
      }
    }
    if (entries.isNotEmpty) {
      entries.add(const AetherMenuSeparator());
    }
    entries.add(
      AetherMenuItem(
        '管理供应商与模型...',
        icon: AetherIcons.settings,
        onPressed: widget.onOpenAiSettings,
      ),
    );
    return entries;
  }

  List<AetherMenuEntry> _buildReasoningMenuItems(AiConfig config) {
    final ctrl = widget.controller;
    return <AetherMenuEntry>[
      const AetherMenuSectionHeader('思考 / 推理强度'),
      for (final effort in AiReasoningEffort.values)
        AetherMenuItem(
          effort.label,
          icon: effort == AiReasoningEffort.off
              ? AetherIcons.block
              : AetherIcons.lightbulb,
          checked: config.reasoningEffort == effort,
          onPressed: () => ctrl.setAiReasoningEffort(effort),
        ),
    ];
  }

  String _tooltipForSource(AiExtractedSource source, {required bool excluded}) {
    final parts = <String>[];
    if (excluded) {
      parts.add('已取消引用（点击重新纳入上下文）');
    } else if (source.pageCount != null) {
      parts.add('已读取 ${source.readPages ?? source.pageCount}/${source.pageCount} 页');
    } else if (source.kind == 'image' && source.hasUsableContent) {
      parts.add('图片已就绪（点击可排除）');
    } else if (source.charCount > 0) {
      parts.add('已提取 ${source.charCount} 字（点击可排除）');
    }
    if (source.note != null && source.note!.trim().isNotEmpty) {
      parts.add(source.note!.trim());
    }
    return parts.isEmpty ? '点击切换是否纳入 AI 上下文' : parts.join('\n');
  }

  AetherIconName _iconForSource(AiExtractedSource source) {
    return switch (source.kind) {
      'image' => AetherIcons.image,
      'link' => AetherIcons.link,
      _ => AetherIcons.description,
    };
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _chatListenable,
      builder: (context, _) {
        final ctrl = widget.controller;
        final colors = AetherTheme.colorsOf(context);
        final scheme = colors.scheme;
        final isDark = scheme.brightness == Brightness.dark;
        final activeNode =
            ctrl.activeProject?.nodes[widget.node.id] ?? widget.node;
        final config = ctrl.aiConfig;
        final messages = ctrl.nodeChatMessages(activeNode.id);
        final streamingDraft = ctrl.nodeChatStreamingDraft(activeNode.id);
        final isDecomposing = ctrl.isAiDecomposingNode(activeNode.id);
        final isSending = ctrl.isNodeChatSending(activeNode.id);
        final plainTitle = extractPlainFirstLine(activeNode.title);
        final hasDocumentOrImage = activeNode.kind == NodeKind.file ||
            activeNode.kind == NodeKind.image ||
            activeNode.attachments.isNotEmpty;
        final quickPrompts = _quickPromptsFor(activeNode);
        final bundle =
            _contextBundle ?? ctrl.cachedAiContextBundle(activeNode.id);
        final hasLinkSource = activeNode.kind == NodeKind.link ||
            (bundle?.sources.any((s) => s.kind == 'link') ?? false);
        final lastAssistantIdx =
            messages.lastIndexWhere((m) => m.role == 'assistant');

        final topControlPanel = Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: colors.onSurface.withValues(alpha: isDark ? 0.06 : 0.07),
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              // Row 1: 节点标题 + 清空对话
              Row(
                children: [
                  AetherIcon(
                    AetherIcons.smartToy,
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
                    ExMindTooltip(
                      message: '清空当前节点对话',
                      child: AetherIconButton(
                        icon: AetherIcons.clearAll,
                        semanticLabel: '清空当前节点对话',
                        size: AetherControlSize.small,
                        onPressed: isSending
                            ? null
                            : () {
                                if (_editingMessageId != null) {
                                  setState(() => _editingMessageId = null);
                                }
                                ctrl.clearNodeChat(activeNode.id);
                              },
                      ),
                    ),
                ],
              ),
              // Row 2: 跨服务商统一下拉选模型 + 思考强度档位
              Row(
                children: [
                  Expanded(
                    child: AetherMenu(
                      width: 264,
                      adaptToMobileSheet: true,
                      items: _buildModelMenuItems(config),
                      trigger: (context, open) => ExMindTooltip(
                        message:
                            '${config.activeProvider.name} · ${config.activeModelDisplayName}',
                        child: _CompactPickerPill(
                          key: const ValueKey('ai_panel_model_picker'),
                          label: config.activeModelDisplayName,
                          leadingIcon: config.activeSupportsVision
                              ? AetherIcons.visibility
                              : null,
                          leadingIconColor: colors.primary,
                          expandLabel: true,
                          onTap: open,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 136),
                    child: AetherMenu(
                      width: 156,
                      adaptToMobileSheet: true,
                      items: _buildReasoningMenuItems(config),
                      trigger: (context, open) => ExMindTooltip(
                        message: '调整模型思考 / 推理强度',
                        child: _CompactPickerPill(
                          key: const ValueKey('ai_panel_reasoning_picker'),
                          label: '思考: ${config.reasoningEffort.label}',
                          highlighted:
                              config.reasoningEffort != AiReasoningEffort.off,
                          onTap: open,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              // Row 3: 上下文范围切换 + 主快捷动作
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: AetherSegmentedControl<AiContextScope>(
                  key: const ValueKey('ai_panel_context_scope'),
                  size: AetherControlSize.small,
                  dynamicLift: true,
                  expand: false,
                  value: ctrl.aiContextScope,
                  onChanged: ctrl.setAiContextScope,
                  segments: const [
                    AetherSegment<AiContextScope>(
                      value: AiContextScope.nodeOnly,
                      label: '当前节点',
                    ),
                    AetherSegment<AiContextScope>(
                      value: AiContextScope.branchSubtree,
                      label: '当前分支',
                    ),
                    AetherSegment<AiContextScope>(
                      value: AiContextScope.wholeMap,
                      label: '整张导图',
                    ),
                    AetherSegment<AiContextScope>(
                      value: AiContextScope.allSheets,
                      label: '全部画布',
                    ),
                  ],
                ),
              ),
              if (!hasDocumentOrImage)
                AetherButton(
                  label: isDecomposing ? '正在拆解任务...' : '一键拆解为子任务',
                  leadingIcon: AetherIcons.accountTree,
                  variant: AetherButtonVariant.tonal,
                  size: AetherControlSize.small,
                  onPressed: isDecomposing ? null : _handleDecompose,
                )
              else
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    AetherButton(
                      label: isDecomposing && !_extractingDocumentBranch
                          ? '正在拆解任务...'
                          : '一键拆解为子任务',
                      leadingIcon: AetherIcons.accountTree,
                      variant: AetherButtonVariant.tonal,
                      size: AetherControlSize.small,
                      onPressed: isDecomposing ? null : _handleDecompose,
                    ),
                    AetherButton(
                      key: const ValueKey('ai_extract_document_branch_btn'),
                      label: _extractingDocumentBranch
                          ? '正在提炼分支...'
                          : '读取并提炼分支',
                      leadingIcon: AetherIcons.autoAwesome,
                      variant: AetherButtonVariant.tonal,
                      tone: AetherTone.neutral,
                      size: AetherControlSize.small,
                      onPressed:
                          isDecomposing ? null : _handleExtractDocumentBranch,
                    ),
                  ],
                ),
              // Row 4: 透明可勾选上下文来源条
              if (bundle != null) ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '上下文: ${bundle.includedNodeCount} 节点 · 约 ${(bundle.estimatedChars / 1000).toStringAsFixed(1)}k 字',
                      style: TextStyle(
                        fontSize: 11,
                        color: colors.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (hasLinkSource)
                      AetherTag(
                        key: const ValueKey('ai_fetch_web_links_toggle'),
                        label: '抓取网页',
                        leadingIcon: AetherIcons.link,
                        size: AetherControlSize.small,
                        checked: ctrl.aiFetchWebLinks,
                        onChanged: ctrl.setAiFetchWebLinks,
                      ),
                  ],
                ),
                if (bundle.sources.isNotEmpty)
                  Wrap(
                    spacing: 5,
                    runSpacing: 5,
                    children: [
                      for (final source in bundle.sources) ...[
                        Builder(
                          builder: (context) {
                            final isExcluded = ctrl.aiExcludedSourceIds
                                .contains(source.id);
                            final hasIssue = !isExcluded &&
                                (source.status == AiReadSourceStatus.error ||
                                    source.status ==
                                        AiReadSourceStatus.missing ||
                                    source.status ==
                                        AiReadSourceStatus.unavailableOnWeb ||
                                    source.status ==
                                        AiReadSourceStatus.unsupported);
                            return ExMindTooltip(
                              message: _tooltipForSource(
                                source,
                                excluded: isExcluded,
                              ),
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 224),
                                child: AetherTag(
                                  key: ValueKey(
                                    'ai_context_source_${source.id}',
                                  ),
                                  label: source.label,
                                  leadingIcon: _iconForSource(source),
                                  size: AetherControlSize.small,
                                  checked: !isExcluded,
                                  tone: hasIssue
                                      ? AetherTone.warning
                                      : AetherTone.neutral,
                                  onChanged: (_) =>
                                      ctrl.toggleAiSourceExcluded(source.id),
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                if (bundle.images.isNotEmpty && !config.activeSupportsVision)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color:
                          colors.surfaceContainerHigh.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 1.5),
                          child: AetherIcon(
                            AetherIcons.visibilityOff,
                            size: 12,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            '当前模型未启用视觉识图，可在上方切换视觉模型直接读图',
                            style: TextStyle(
                              fontSize: 11,
                              height: 1.35,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              if (!ctrl.isAiConfigured)
                InspectorSurfaceCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isDark
                              ? const Color(0xFFD99A4E)
                              : const Color(0xFFB4691E),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '尚未配置 AI 密钥',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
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
        );

        return LayoutBuilder(
          builder: (context, panelConstraints) {
            final tightVertical = panelConstraints.maxHeight.isFinite &&
                panelConstraints.maxHeight < 420;
            final headerWidget = tightVertical
                ? ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight:
                          math.max(96.0, panelConstraints.maxHeight * 0.42),
                    ),
                    child: SingleChildScrollView(child: topControlPanel),
                  )
                : topControlPanel;

            return Column(
              children: [
                // 顶部紧凑控制区（适配 252px–400px 侧栏与软键盘弹起零溢出）
                headerWidget,
            // 对话消息区
            Expanded(
              child: messages.isEmpty && !isSending
                  ? ListView(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                      children: [
                        Text(
                          '围绕「${plainTitle.isEmpty ? '当前节点' : plainTitle}」向 AI 提问，会自动结合所选范围、备注与已勾选附件。',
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
                            for (final prompt in quickPrompts)
                              AetherTag(
                                label: prompt,
                                tone: AetherTone.neutral,
                                outlined: false,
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
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      itemCount: messages.length + (isSending ? 1 : 0),
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        if (index >= messages.length) {
                          if (streamingDraft != null) {
                            return _StreamingAssistantBubble(
                              draft: streamingDraft,
                            );
                          }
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
                                  AetherBusyIndicator(
                                    size: 14,
                                    color: scheme.primary,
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
                        final isLastAssistant = index == lastAssistantIdx;
                        return _ChatBubble(
                          key: ValueKey('ai_chat_msg_${msg.id}'),
                          message: msg,
                          project: ctrl.activeProject,
                          isBusy: isSending,
                          isEditing: msg.id == _editingMessageId,
                          canRegenerate: isLastAssistant && !isSending,
                          onConvertNodes: () =>
                              _handleConvertReply(msg.content, asTasks: false),
                          onConvertTasks: () =>
                              _handleConvertReply(msg.content, asTasks: true),
                          onCopy: () => _handleCopyText(msg.content),
                          onRegenerate:
                              isLastAssistant ? _handleRegenerateLast : null,
                          onEditAndResend: msg.role == 'user' && !isSending
                              ? () => _handleBeginEditMessage(msg)
                              : null,
                          onDelete: isSending
                              ? null
                              : () {
                                  if (_editingMessageId == msg.id) {
                                    setState(() => _editingMessageId = null);
                                  }
                                  unawaited(
                                    ctrl.deleteNodeChatMessage(
                                      activeNode.id,
                                      msg.id,
                                    ),
                                  );
                                },
                          onFocusNode: _handleFocusNode,
                          onApplyProposal: () => _handleApplyProposal(msg.id),
                        );
                      },
                    ),
            ),
            // 底部输入与发送/停止区
            Container(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color: colors.onSurface
                        .withValues(alpha: isDark ? 0.06 : 0.07),
                  ),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  if (_editingMessageId != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? colors.surfaceContainer
                            : colors.surface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: colors.onSurface
                              .withValues(alpha: isDark ? 0.06 : 0.07),
                        ),
                      ),
                      child: Row(
                        children: [
                          AetherIcon(
                            AetherIcons.edit,
                            size: 12,
                            color: colors.primary,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '正在编辑并重发消息',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: colors.onSurface,
                              ),
                            ),
                          ),
                          ExMindTooltip(
                            message: '取消编辑',
                            child: AetherIconButton(
                              icon: AetherIcons.close,
                              semanticLabel: '取消编辑消息',
                              size: AetherControlSize.small,
                              onPressed: _handleCancelEditMessage,
                            ),
                          ),
                        ],
                      ),
                    ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      AetherTag(
                        key: const ValueKey('ai_request_proposal_toggle'),
                        label: '生成导图修改提案',
                        leadingIcon: AetherIcons.autoAwesome,
                        size: AetherControlSize.small,
                        checked: _requestStructuredProposal,
                        enabled: !isSending,
                        onChanged: (checked) => setState(
                          () => _requestStructuredProposal = checked,
                        ),
                      ),
                    ],
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: AetherTextField(
                          controller: _inputController,
                          focusNode: _inputFocusNode,
                          hintText: _editingMessageId != null
                              ? '修改消息并重新发送...'
                              : '围绕该节点提问或讨论...',
                          size: AetherControlSize.small,
                          minLines: 1,
                          maxLines: 4,
                          textInputAction: TextInputAction.send,
                          scrollPadding: const EdgeInsets.only(bottom: 96),
                          onSubmitted: (_) => _handleSend(),
                        ),
                      ),
                      const SizedBox(width: 6),
                      if (isSending)
                        ExMindTooltip(
                          message: '停止生成',
                          child: AetherIconButton(
                            key: const ValueKey('ai_stop_generation_btn'),
                            icon: AetherIcons.stop,
                            semanticLabel: '停止生成',
                            variant: AetherIconButtonVariant.filled,
                            tone: AetherTone.danger,
                            size: AetherControlSize.small,
                            onPressed: () =>
                                ctrl.stopNodeChatGeneration(activeNode.id),
                          ),
                        )
                      else
                        ExMindTooltip(
                          message: _editingMessageId != null ? '重新发送' : '发送消息',
                          child: AetherIconButton(
                            icon: AetherIcons.send,
                            semanticLabel: '发送 AI 对话消息',
                            variant: AetherIconButtonVariant.filled,
                            size: AetherControlSize.small,
                            onPressed: () => _handleSend(),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
          },
        );
      },
    );
  }
}

/// 紧凑型下拉选择器胶囊（专为 252px 窄侧栏优化，零水平溢出）。
class _CompactPickerPill extends StatefulWidget {
  const _CompactPickerPill({
    super.key,
    required this.label,
    required this.onTap,
    this.leadingIcon,
    this.leadingIconColor,
    this.highlighted = false,
    this.expandLabel = false,
  });

  final String label;
  final VoidCallback onTap;
  final AetherIconName? leadingIcon;
  final Color? leadingIconColor;
  final bool highlighted;
  final bool expandLabel;

  @override
  State<_CompactPickerPill> createState() => _CompactPickerPillState();
}

class _CompactPickerPillState extends State<_CompactPickerPill> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final isTouch =
        AetherTheme.metricsOf(context).density == AetherDensity.touch;
    final isDark = colors.scheme.brightness == Brightness.dark;
    final bg = widget.highlighted
        ? colors.primaryContainer.withValues(alpha: isDark ? 0.42 : 0.68)
        : (isDark ? colors.surfaceContainer : colors.surface);
    final border = widget.highlighted
        ? colors.primary.withValues(alpha: 0.28)
        : colors.onSurface.withValues(alpha: isDark ? 0.08 : 0.09);
    final fg =
        widget.highlighted ? colors.onPrimaryContainer : colors.onSurface;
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
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: AetherStateLayer(
          hovered: _hovered,
          pressed: _pressed,
          color: fg,
          borderRadius: radius,
          child: Container(
            height: isTouch ? 36 : 28,
            padding: EdgeInsets.only(
              left: isTouch ? 10 : 8,
              right: isTouch ? 7 : 5,
            ),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: radius,
              border: Border.all(color: border, width: 0.8),
            ),
            child: Row(
              mainAxisSize:
                  widget.expandLabel ? MainAxisSize.max : MainAxisSize.min,
              children: [
                if (widget.leadingIcon != null) ...[
                  AetherIcon(
                    widget.leadingIcon!,
                    size: isTouch ? 14 : 12,
                    color: widget.leadingIconColor ?? fg,
                  ),
                  const SizedBox(width: 4),
                ],
                if (widget.expandLabel)
                  Expanded(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: isTouch ? 12.5 : 11.5,
                        fontWeight: FontWeight.w500,
                        color: fg,
                      ),
                    ),
                  )
                else
                  Flexible(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: isTouch ? 12.5 : 11.5,
                        fontWeight: widget.highlighted
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: fg,
                      ),
                    ),
                  ),
                const SizedBox(width: 2),
                AetherIcon(
                  AetherIcons.expandMore,
                  size: isTouch ? 16 : 14,
                  color: widget.highlighted
                      ? colors.onPrimaryContainer
                      : colors.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 实时流式响应气泡（展示可折叠思考过程与实时 Markdown 正文）。
class _StreamingAssistantBubble extends StatefulWidget {
  const _StreamingAssistantBubble({required this.draft});

  final AiStreamingDraft draft;

  @override
  State<_StreamingAssistantBubble> createState() =>
      _StreamingAssistantBubbleState();
}

class _StreamingAssistantBubbleState extends State<_StreamingAssistantBubble> {
  bool _reasoningExpanded = true;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final draft = widget.draft;
    final hasReasoning = draft.reasoning.trim().isNotEmpty;
    final hasContent = draft.content.trim().isNotEmpty;

    return InspectorSurfaceCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Row(
            children: [
              AetherBusyIndicator(size: 12, color: colors.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  draft.modelName.trim().isNotEmpty
                      ? draft.modelName.trim()
                      : 'AI 正在生成...',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              if (draft.contextLabels.isNotEmpty)
                Text(
                  '已引用 ${draft.contextLabels.length} 项',
                  style: TextStyle(
                    fontSize: 10.5,
                    color: colors.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
          if (hasReasoning)
            _CollapsibleReasoningBlock(
              key: const ValueKey('ai_streaming_reasoning'),
              reasoning: draft.reasoning,
              expanded: _reasoningExpanded,
              streaming: true,
              onToggle: () =>
                  setState(() => _reasoningExpanded = !_reasoningExpanded),
            ),
          if (hasContent)
            MarkdownNodeContent(
              source: draft.content,
              baseStyle: TextStyle(
                fontSize: 12.5,
                height: 1.48,
                color: colors.onSurface,
              ),
              accentColor: colors.primary,
              selectable: true,
              onTapLink: (url) =>
                  unawaited(openMarkdownExternalLink(context, url)),
            )
          else
            Text(
              hasReasoning ? '正在整理最终回复...' : 'AI 正在思考...',
              style: TextStyle(
                fontSize: 12,
                color: colors.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}

/// 可折叠思考过程块（流式态默认展开，落盘后默认收起）。
class _CollapsibleReasoningBlock extends StatelessWidget {
  const _CollapsibleReasoningBlock({
    super.key,
    required this.reasoning,
    required this.expanded,
    required this.onToggle,
    this.streaming = false,
  });

  final String reasoning;
  final bool expanded;
  final VoidCallback onToggle;
  final bool streaming;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final isDark = colors.scheme.brightness == Brightness.dark;
    final trimmed = reasoning.trim();

    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh.withValues(alpha: 0.68),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: colors.onSurface.withValues(alpha: isDark ? 0.06 : 0.07),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onToggle,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Row(
                  children: [
                    AetherIcon(
                      AetherIcons.lightbulb,
                      size: 12,
                      color: colors.primary,
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        streaming
                            ? '思考过程 (${trimmed.length} 字)...'
                            : '思考过程 (${trimmed.length} 字)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: colors.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    AetherIcon(
                      expanded
                          ? AetherIcons.expandLess
                          : AetherIcons.expandMore,
                      size: 14,
                      color: colors.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: MarkdownNodeContent(
                source: trimmed,
                baseStyle: TextStyle(
                  fontSize: 11.5,
                  height: 1.45,
                  color: colors.onSurfaceVariant,
                ),
                accentColor: colors.primary,
                selectable: true,
                onTapLink: (url) =>
                    unawaited(openMarkdownExternalLink(context, url)),
              ),
            ),
        ],
      ),
    );
  }
}

class _ChatBubble extends StatefulWidget {
  const _ChatBubble({
    super.key,
    required this.message,
    required this.project,
    required this.isBusy,
    required this.isEditing,
    required this.canRegenerate,
    required this.onConvertNodes,
    required this.onConvertTasks,
    required this.onCopy,
    required this.onFocusNode,
    required this.onApplyProposal,
    this.onRegenerate,
    this.onEditAndResend,
    this.onDelete,
  });

  final ChatMessage message;
  final MindMapProject? project;
  final bool isBusy;
  final bool isEditing;
  final bool canRegenerate;
  final VoidCallback onConvertNodes;
  final VoidCallback onConvertTasks;
  final VoidCallback onCopy;
  final ValueChanged<String> onFocusNode;
  final VoidCallback onApplyProposal;
  final VoidCallback? onRegenerate;
  final VoidCallback? onEditAndResend;
  final VoidCallback? onDelete;

  @override
  State<_ChatBubble> createState() => _ChatBubbleState();
}

class _ChatBubbleState extends State<_ChatBubble> {
  static final RegExp _citationPattern = RegExp(r'\[\[([^\[\]\n]+)\]\]');
  bool _reasoningExpanded = false;

  List<({String id, String title})> _extractNodeCitations() {
    final project = widget.project;
    if (project == null) return const <({String id, String title})>[];
    final matches = _citationPattern.allMatches(widget.message.content);
    if (matches.isEmpty) return const <({String id, String title})>[];

    final byExact = <String, MindNode>{};
    final byLower = <String, MindNode>{};
    for (final node in project.nodes.values) {
      final plain = extractPlainFirstLine(node.title).trim();
      final raw = node.title.trim();
      if (plain.isNotEmpty) {
        byExact.putIfAbsent(plain, () => node);
        byLower.putIfAbsent(plain.toLowerCase(), () => node);
      }
      if (raw.isNotEmpty) {
        byExact.putIfAbsent(raw, () => node);
        byLower.putIfAbsent(raw.toLowerCase(), () => node);
      }
    }

    final seenIds = <String>{};
    final results = <({String id, String title})>[];
    for (final match in matches) {
      final key = (match.group(1) ?? '').trim();
      if (key.isEmpty) continue;
      final node = byExact[key] ?? byLower[key.toLowerCase()];
      if (node == null || !seenIds.add(node.id)) continue;
      final label = extractPlainFirstLine(node.title).trim();
      results.add((id: node.id, title: label.isNotEmpty ? label : key));
    }
    return results;
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final message = widget.message;
    final isUser = message.role == 'user';
    final isDark = colors.scheme.brightness == Brightness.dark;

    if (isUser) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final maxBubbleW = math.max(
            140.0,
            constraints.maxWidth.isFinite
                ? constraints.maxWidth * 0.90
                : 230.0,
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: 4,
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: Container(
                  constraints: BoxConstraints(maxWidth: maxBubbleW),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: colors.primary.withValues(
                      alpha: isDark ? 0.22 : 0.12,
                    ),
                    borderRadius: BorderRadius.circular(12),
                    border: widget.isEditing
                        ? Border.all(color: colors.primary, width: 1.2)
                        : null,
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
              ),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 2,
                runSpacing: 2,
                children: [
                  ExMindTooltip(
                    message: '复制消息',
                    child: AetherIconButton(
                      icon: AetherIcons.contentCopy,
                      semanticLabel: '复制消息',
                      size: AetherControlSize.small,
                      onPressed: widget.onCopy,
                    ),
                  ),
                  ExMindTooltip(
                    message: '编辑并重发',
                    child: AetherIconButton(
                      icon: AetherIcons.edit,
                      semanticLabel: '编辑并重发消息',
                      size: AetherControlSize.small,
                      onPressed: widget.onEditAndResend,
                    ),
                  ),
                  ExMindTooltip(
                    message: '删除消息',
                    child: AetherIconButton(
                      icon: AetherIcons.delete,
                      semanticLabel: '删除消息',
                      size: AetherControlSize.small,
                      onPressed: widget.onDelete,
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      );
    }

    final hasModelName =
        message.modelName != null && message.modelName!.trim().isNotEmpty;
    final hasContextLabels = message.attachedContextLabels.isNotEmpty;
    final hasReasoning =
        message.reasoning != null && message.reasoning!.trim().isNotEmpty;
    final citations = _extractNodeCitations();
    final proposal = message.actionProposal;
    final hasProposal = proposal != null && proposal.hasActions;

    return InspectorSurfaceCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          if (hasModelName || hasContextLabels)
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (hasModelName)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AetherIcon(
                        AetherIcons.smartToy,
                        size: 11,
                        color: colors.primary,
                      ),
                      const SizedBox(width: 4),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 165),
                        child: Text(
                          message.modelName!.trim(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w500,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                if (hasContextLabels)
                  ExMindTooltip(
                    message: message.attachedContextLabels.join('\n'),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AetherIcon(
                          AetherIcons.attachFile,
                          size: 11,
                          color: colors.onSurfaceVariant,
                        ),
                        const SizedBox(width: 2),
                        Text(
                          '已引用 ${message.attachedContextLabels.length} 项',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: colors.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          if (hasReasoning)
            _CollapsibleReasoningBlock(
              key: ValueKey('ai_msg_reasoning_${message.id}'),
              reasoning: message.reasoning!,
              expanded: _reasoningExpanded,
              onToggle: () =>
                  setState(() => _reasoningExpanded = !_reasoningExpanded),
            ),
          MarkdownNodeContent(
            source: message.content,
            baseStyle: TextStyle(
              fontSize: 12.5,
              height: 1.48,
              color: colors.onSurface,
            ),
            accentColor: colors.primary,
            selectable: true,
            onTapLink: (url) =>
                unawaited(openMarkdownExternalLink(context, url)),
          ),
          if (citations.isNotEmpty)
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [
                for (final cite in citations)
                  AetherTag(
                    key: ValueKey('ai_citation_${message.id}_${cite.id}'),
                    label: '定位: ${cite.title}',
                    leadingIcon: AetherIcons.myLocation,
                    size: AetherControlSize.small,
                    tone: AetherTone.primary,
                    outlined: false,
                    onPressed: () => widget.onFocusNode(cite.id),
                  ),
              ],
            ),
          if (hasProposal)
            _ActionProposalCard(
              key: ValueKey('ai_proposal_card_${message.id}'),
              messageId: message.id,
              proposal: proposal,
              onApply: widget.onApplyProposal,
            ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              AetherTag(
                label: '转为子节点',
                leadingIcon: AetherIcons.subdirectoryArrowRight,
                size: AetherControlSize.small,
                tone: AetherTone.neutral,
                outlined: false,
                onPressed: widget.onConvertNodes,
              ),
              AetherTag(
                label: '转为待办任务',
                leadingIcon: AetherIcons.taskAlt,
                size: AetherControlSize.small,
                tone: AetherTone.neutral,
                outlined: false,
                onPressed: widget.onConvertTasks,
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 2,
              runSpacing: 2,
              children: [
                ExMindTooltip(
                  message: '复制回复',
                  child: AetherIconButton(
                    icon: AetherIcons.contentCopy,
                    semanticLabel: '复制 AI 回复',
                    size: AetherControlSize.small,
                    onPressed: widget.onCopy,
                  ),
                ),
                if (widget.canRegenerate && widget.onRegenerate != null)
                  ExMindTooltip(
                    message: '重新生成',
                    child: AetherIconButton(
                      icon: AetherIcons.refresh,
                      semanticLabel: '重新生成回复',
                      size: AetherControlSize.small,
                      onPressed: widget.onRegenerate,
                    ),
                  ),
                ExMindTooltip(
                  message: '删除消息',
                  child: AetherIconButton(
                    icon: AetherIcons.delete,
                    semanticLabel: '删除 AI 回复',
                    size: AetherControlSize.small,
                    onPressed: widget.onDelete,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 结构化导图改动提案预览卡（支持一键应用到画布并自动进入待审阅状态）。
class _ActionProposalCard extends StatelessWidget {
  const _ActionProposalCard({
    super.key,
    required this.messageId,
    required this.proposal,
    required this.onApply,
  });

  final String messageId;
  final AiActionProposal proposal;
  final VoidCallback onApply;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final isDark = colors.scheme.brightness == Brightness.dark;
    final summaryText = proposal.summary.trim().isNotEmpty
        ? proposal.summary.trim()
        : '导图结构变更提案';

    return Container(
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh.withValues(
          alpha: isDark ? 0.65 : 0.78,
        ),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: proposal.applied
              ? colors.onSurface.withValues(alpha: isDark ? 0.06 : 0.07)
              : colors.primary.withValues(alpha: 0.28),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1.5),
                child: AetherIcon(
                  AetherIcons.autoAwesome,
                  size: 13,
                  color: colors.primary,
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  summaryText,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface,
                  ),
                ),
              ),
            ],
          ),
          if (proposal.updateTitle != null &&
              proposal.updateTitle!.trim().isNotEmpty)
            Text(
              '• 更新标题：${proposal.updateTitle!.trim()}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: colors.onSurfaceVariant,
              ),
            ),
          if (proposal.addChildren.isNotEmpty) ...[
            Text(
              '• 新增 ${proposal.addChildren.length} 个子节点：',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: colors.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            for (final child in proposal.addChildren.take(4))
              Padding(
                padding: const EdgeInsets.only(left: 10),
                child: Text(
                  '${child.isTask ? '[ ] ' : '- '}${child.title}${child.children.isNotEmpty ? ' (+${child.children.length})' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: colors.onSurface,
                  ),
                ),
              ),
            if (proposal.addChildren.length > 4)
              Padding(
                padding: const EdgeInsets.only(left: 10),
                child: Text(
                  '… 另有 ${proposal.addChildren.length - 4} 项',
                  style: TextStyle(
                    fontSize: 10.5,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
          ],
          if (proposal.appendNote != null &&
              proposal.appendNote!.trim().isNotEmpty)
            Text(
              '• 追加备注：${stripMarkdownToPlainText(proposal.appendNote!)}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: colors.onSurfaceVariant,
              ),
            ),
          if (proposal.upsertProps.isNotEmpty)
            Text(
              '• 更新属性：${proposal.upsertProps.entries.map((e) => '${e.key}=${e.value}').join('、')}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: colors.onSurfaceVariant,
              ),
            ),
          if (proposal.moveNodes.isNotEmpty)
            Text(
              '• 重排/移动 ${proposal.moveNodes.length} 个已有节点',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: colors.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          if (proposal.addRelationships.isNotEmpty)
            Text(
              '• 添加 ${proposal.addRelationships.length} 条跨分支联系线',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: colors.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          if (proposal.addBoundary.isNotEmpty)
            Text(
              '• 添加 ${proposal.addBoundary.length} 个外框分组（${proposal.addBoundary.map((b) => b.title).take(2).join('、')}）',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: colors.onSurfaceVariant,
              ),
            ),
          if (proposal.addSummary.isNotEmpty)
            Text(
              '• 添加 ${proposal.addSummary.length} 个同级概要（${proposal.addSummary.map((s) => s.title).take(2).join('、')}）',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: colors.onSurfaceVariant,
              ),
            ),
          Align(
            alignment: Alignment.centerRight,
            child: proposal.applied
                ? AetherTag(
                    key: ValueKey('ai_apply_proposal_$messageId'),
                    label: '已应用',
                    leadingIcon: AetherIcons.checkCircle,
                    size: AetherControlSize.small,
                    tone: AetherTone.success,
                    enabled: false,
                  )
                : AetherButton(
                    key: ValueKey('ai_apply_proposal_$messageId'),
                    label: '应用到画布',
                    leadingIcon: AetherIcons.check,
                    variant: AetherButtonVariant.filled,
                    size: AetherControlSize.small,
                    onPressed: onApply,
                  ),
          ),
        ],
      ),
    );
  }
}

/// 弹出「AI 一句话生成项目导图」模态框（基于官方 `showAetherDialog`）。
Future<String?> showAiGenerateProjectDialog(
  BuildContext context, {
  required MindMapController controller,
  required VoidCallback onOpenAiSettings,
}) {
  return showAetherDialog<String>(
    context: context,
    width: 480,
    adaptToBottomSheet: true,
    header: Builder(
      builder: (dialogContext) {
        final colors = AetherTheme.colorsOf(dialogContext);
        return Row(
          children: [
            AetherIcon(
              AetherIcons.autoAwesome,
              size: 18,
              color: colors.primary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'AI 一句话生成项目导图',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(dialogContext).textTheme.titleMedium?.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurface,
                    ),
              ),
            ),
          ],
        );
      },
    ),
    builder: (_) => AiGenerateProjectDialog(
      key: const ValueKey('ai_generate_project_dialog'),
      controller: controller,
      onOpenAiSettings: onOpenAiSettings,
    ),
  );
}

/// AI 生成项目导图弹窗内容体（支持文本提示词、本地文档/图片导入与公开网页链接导入）。
class AiGenerateProjectDialog extends StatefulWidget {
  const AiGenerateProjectDialog({
    super.key,
    required this.controller,
    required this.onOpenAiSettings,
    this.pickFiles,
    this.documentReader,
  });

  final MindMapController controller;
  final VoidCallback onOpenAiSettings;
  final Future<List<PickedLocalFile>> Function()? pickFiles;
  final AiDocumentReaderService? documentReader;

  @override
  State<AiGenerateProjectDialog> createState() =>
      _AiGenerateProjectDialogState();
}

class _AiGenerateProjectDialogState extends State<AiGenerateProjectDialog> {
  final AetherTextFieldController _promptController =
      AetherTextFieldController();
  final AetherTextFieldController _urlController =
      AetherTextFieldController();
  bool _generating = false;
  bool _showUrlInput = false;
  String? _errorText;
  String? _selectedFileName;
  String? _selectedLocalPath;
  Uint8List? _selectedFileBytes;

  static const List<String> _examples = <String>[
    '三个月独立开发个人效率软件并上线',
    '筹备机器人竞赛从硬件选型到联调验收',
    '规划一次 5 天川西自驾旅行攻略与清单',
  ];

  @override
  void dispose() {
    _promptController.dispose();
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _pickDocumentOrImage() async {
    if (_generating) return;
    try {
      final picker =
          widget.pickFiles ?? AttachmentService.instance.pickLocalFiles;
      final pickedList = await picker();
      if (!mounted || pickedList.isEmpty) return;
      final picked = pickedList.first;
      final reader =
          widget.documentReader ?? AiDocumentReaderService.instance;
      if (reader.supportsLocalDiskFiles && picked.path.trim().isNotEmpty) {
        setState(() {
          _selectedFileName = picked.name;
          _selectedLocalPath = picked.path.trim();
          _selectedFileBytes = null;
          _errorText = null;
        });
        return;
      }

      final memKey = picked.webMemoryKey?.trim();
      final bytes = (memKey != null && memKey.isNotEmpty)
          ? OnlineFileService.instance.getPickedWebFileBytes(memKey)
          : null;
      if (bytes == null || bytes.isEmpty) {
        setState(() {
          _selectedFileName = null;
          _selectedLocalPath = null;
          _selectedFileBytes = null;
          _errorText = '当前平台无法直接读取该文件（可能超过 20MB 大小限制或路径不可用）';
        });
        return;
      }
      setState(() {
        _selectedFileName = picked.name;
        _selectedLocalPath = null;
        _selectedFileBytes = bytes;
        _errorText = null;
      });
    } catch (error) {
      if (mounted) {
        setState(() => _errorText = '选择文件失败：$error');
      }
    }
  }

  void _clearSelectedFile() {
    if (_generating) return;
    setState(() {
      _selectedFileName = null;
      _selectedLocalPath = null;
      _selectedFileBytes = null;
      _errorText = null;
    });
  }

  Future<void> _submit() async {
    final prompt = _promptController.text.trim();
    final webUrl = _urlController.text.trim();
    final hasFile = (_selectedLocalPath != null &&
            _selectedLocalPath!.trim().isNotEmpty) ||
        (_selectedFileBytes != null && _selectedFileBytes!.isNotEmpty);
    final hasSource = hasFile || webUrl.isNotEmpty;

    if (prompt.isEmpty && !hasSource) {
      setState(() => _errorText = '请先输入项目描述、选择本地文档/图片或粘贴网页链接');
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
      final project = hasSource
          ? await widget.controller.generateProjectFromDocumentOrUrl(
              prompt: prompt,
              localFilePath: _selectedLocalPath,
              fileName: _selectedFileName,
              fileBytes: _selectedFileBytes,
              webUrl: webUrl.isEmpty ? null : webUrl,
              documentReader: widget.documentReader,
            )
          : await widget.controller.generateProjectFromAi(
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

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Text(
          '输入目标描述，或导入本地 PDF / Office 文档 / 图片 / 公开网页链接，AI 会自动生成 3 层导图框架与可执行任务清单，并存为独立新项目。',
          style: TextStyle(
            fontSize: 12.5,
            height: 1.5,
            color: colors.onSurfaceVariant,
          ),
        ),
        AbsorbPointer(
          absorbing: _generating,
          child: Opacity(
            opacity: _generating ? 0.6 : 1.0,
            child: AetherTextArea(
              controller: _promptController,
              hintText: '例如：准备年底毕业设计，包含调研、系统实现、实验对比与论文答辩（导入文档或链接时可作为补充要求）',
              autoGrow: true,
              autofocus: true,
              minLines: 3,
              maxLines: 6,
              showCounter: false,
              textInputAction: TextInputAction.newline,
              scrollPadding: const EdgeInsets.only(bottom: 96),
              onChanged: (_) {
                if (_errorText != null) {
                  setState(() => _errorText = null);
                }
              },
            ),
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            AetherButton(
              key: const ValueKey('ai_project_pick_file_btn'),
              label: _selectedFileName == null ? '导入文档 / 图片' : '更换文件',
              leadingIcon: AetherIcons.fileOpen,
              variant: AetherButtonVariant.tonal,
              size: AetherControlSize.small,
              onPressed: _generating ? null : _pickDocumentOrImage,
            ),
            AetherButton(
              key: const ValueKey('ai_project_toggle_url_btn'),
              label: _showUrlInput ? '收起网页链接' : '从网页链接导入',
              leadingIcon: AetherIcons.link,
              variant: _showUrlInput
                  ? AetherButtonVariant.outlined
                  : AetherButtonVariant.tonal,
              size: AetherControlSize.small,
              onPressed: _generating
                  ? null
                  : () {
                      setState(() {
                        _showUrlInput = !_showUrlInput;
                        if (!_showUrlInput) {
                          _urlController.text = '';
                        }
                        _errorText = null;
                      });
                    },
            ),
            if (_selectedFileName != null)
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 4,
                children: [
                  AetherTag(
                    key: const ValueKey('ai_project_selected_file_tag'),
                    label: _selectedFileName!,
                    size: AetherControlSize.small,
                    tone: AetherTone.primary,
                  ),
                  AetherIconButton(
                    key: const ValueKey('ai_project_clear_file_btn'),
                    icon: AetherIcons.close,
                    size: AetherControlSize.small,
                    semanticLabel: '移除已选文件',
                    tooltip: '移除已选文件',
                    onPressed: _generating ? null : _clearSelectedFile,
                  ),
                ],
              ),
          ],
        ),
        if (_showUrlInput)
          AbsorbPointer(
            absorbing: _generating,
            child: Opacity(
              opacity: _generating ? 0.6 : 1.0,
              child: AetherTextField(
                key: const ValueKey('ai_project_url_input'),
                controller: _urlController,
                size: AetherControlSize.small,
                hintText: '粘贴公开网页链接（https://...）',
                leadingIcon: AetherIcons.link,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.done,
                scrollPadding: const EdgeInsets.only(bottom: 96),
                onChanged: (_) {
                  if (_errorText != null) {
                    setState(() => _errorText = null);
                  }
                },
              ),
            ),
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
          AetherInlineAlert(
            tone: AetherFeedbackTone.warning,
            message: '当前未配置 AI 接口密钥，需先在设置中填写后才能生成。',
            action: AetherButton(
              label: '去配置 AI',
              variant: AetherButtonVariant.text,
              size: AetherControlSize.small,
              onPressed: _generating
                  ? null
                  : () {
                      Navigator.of(context).pop();
                      widget.onOpenAiSettings();
                    },
            ),
          ),
        if (_errorText != null)
          AetherInlineAlert(
            tone: AetherFeedbackTone.danger,
            message: _errorText!,
          ),
        const SizedBox(height: 4),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 8,
          children: [
            AetherButton(
              label: '取消',
              variant: AetherButtonVariant.text,
              tone: AetherTone.neutral,
              size: AetherControlSize.small,
              onPressed: _generating ? null : () => Navigator.of(context).pop(),
            ),
            AetherButton(
              label: _generating ? '正在生成导图...' : '生成导图',
              leadingIcon: AetherIcons.autoAwesome,
              variant: AetherButtonVariant.filled,
              size: AetherControlSize.small,
              loading: _generating,
              onPressed: _generating ? null : _submit,
            ),
          ],
        ),
      ],
    );
  }
}
