import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/markdown_node_content.dart';
import '../models/mind_node.dart';
import '../services/attachment_service.dart';
import '../state/mind_map_controller.dart';
import '../theme/node_palette.dart';
import 'exmind_dialog.dart';
import 'exmind_tooltip.dart';
import 'harness_widgets.dart';
import 'inspector_shared.dart';

/// 详情标签页：任务开关、截止日期、AI Harness、附件、Markdown 正文与备注编辑/预览。
class InspectorDetailsTab extends StatefulWidget {
  const InspectorDetailsTab({
    super.key,
    required this.controller,
    required this.node,
    required this.onOpenMcpSettings,
  });

  final MindMapController controller;
  final MindNode node;
  final VoidCallback onOpenMcpSettings;

  @override
  State<InspectorDetailsTab> createState() => _InspectorDetailsTabState();
}

class _InspectorDetailsTabState extends State<InspectorDetailsTab> {
  late TextEditingController _titleController;
  late TextEditingController _noteController;
  final FocusNode _titleFocus = FocusNode();
  final FocusNode _noteFocus = FocusNode();
  final AttachmentService _attachmentService = createAttachmentService();
  bool _previewNote = false;
  bool _pickingFile = false;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.node.title);
    _noteController = TextEditingController(text: widget.node.note);
    _titleFocus.addListener(() {
      if (!_titleFocus.hasFocus) _commitTitle();
    });
    _noteFocus.addListener(() {
      if (!_noteFocus.hasFocus) _commitNote();
    });
  }

  @override
  void didUpdateWidget(covariant InspectorDetailsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.node.id != widget.node.id) {
      // 切换节点前先捕获旧节点未保存的正文/备注，避免丢稿
      _schedulePendingCommit(
        controller: oldWidget.controller,
        prevNode: oldWidget.node,
        pendingTitle: _titleController.text,
        pendingNote: _noteController.text,
      );
      _titleController.text = widget.node.title;
      _noteController.text = widget.node.note;
      _previewNote = false;
    } else {
      if (!_titleFocus.hasFocus && _titleController.text != widget.node.title) {
        _titleController.text = widget.node.title;
      }
      if (!_noteFocus.hasFocus && _noteController.text != widget.node.note) {
        _noteController.text = widget.node.note;
      }
    }
  }

  void _commitTitle() {
    if (_titleController.text.trim() != widget.node.title.trim()) {
      widget.controller.renameNode(widget.node.id, _titleController.text);
    }
  }

  void _commitNote() {
    if (_noteController.text != widget.node.note) {
      widget.controller.updateNodeDetails(
        nodeId: widget.node.id,
        note: _noteController.text,
        dueDate: widget.node.dueDate,
      );
    }
  }

  void _schedulePendingCommit({
    required MindMapController controller,
    required MindNode prevNode,
    required String pendingTitle,
    required String pendingNote,
  }) {
    final titleChanged = pendingTitle.trim().isNotEmpty &&
        pendingTitle.trim() != prevNode.title.trim();
    final noteChanged = pendingNote != prevNode.note;
    if (!titleChanged && !noteChanged) return;

    Future<void>.microtask(() {
      try {
        final current = controller.activeProject?.nodes[prevNode.id];
        if (current == null) return;
        if (titleChanged && pendingTitle.trim() != current.title.trim()) {
          controller.renameNode(prevNode.id, pendingTitle);
        }
        if (noteChanged && pendingNote != current.note) {
          controller.updateNodeDetails(
            nodeId: prevNode.id,
            note: pendingNote,
            dueDate: current.dueDate,
          );
        }
      } catch (_) {
        // 忽略控制器已释放的情况（如退出应用时）
      }
    });
  }

  void _insertMarkdownSnippet(String before, String after, String placeholder) {
    final value = _titleController.value;
    final sel = value.selection;
    final start = sel.isValid ? sel.start : value.text.length;
    final end = sel.isValid ? sel.end : value.text.length;
    final selectedText = value.text.substring(start, end);
    final middle = selectedText.isEmpty ? placeholder : selectedText;
    final nextText = value.text.replaceRange(start, end, '$before$middle$after');
    _titleController.value = TextEditingValue(
      text: nextText,
      selection: TextSelection(
        baseOffset: start + before.length,
        extentOffset: start + before.length + middle.length,
      ),
    );
    widget.controller.renameNode(widget.node.id, nextText);
  }

  Future<void> _pickDate() async {
    final current = widget.node.dueDate;
    final initial =
        (current == null ? null : DateTime.tryParse(current)) ?? DateTime.now();
    var selected = DateTime(initial.year, initial.month, initial.day);
    final picked = await showExMindDialog<DateTime>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => ExMindDialog(
          titleText: '选择截止日期',
          width: 340,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '点击下方日期控件展开日历选择截止日期：',
                style: TextStyle(
                  fontSize: 12,
                  color: AetherTheme.colorsOf(ctx).onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              Center(
                child: AetherDateTimePicker(
                  value: selected,
                  mode: AetherDateTimeMode.date,
                  minYear: 2020,
                  maxYear: 2035,
                  onChanged: (next) => setDialogState(() => selected = next),
                ),
              ),
            ],
          ),
          actions: [
            AetherButton(
              label: '取消',
              variant: AetherButtonVariant.text,
              tone: AetherTone.neutral,
              size: AetherControlSize.small,
              onPressed: () => Navigator.of(dialogCtx).pop(),
            ),
            AetherButton(
              label: '确定',
              variant: AetherButtonVariant.filled,
              size: AetherControlSize.small,
              onPressed: () => Navigator.of(dialogCtx).pop(selected),
            ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    final formatted =
        '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
    widget.controller.updateNodeDetails(
      nodeId: widget.node.id,
      note: _noteController.text,
      dueDate: formatted,
    );
  }

  Future<void> _pickLocalFiles() async {
    if (_pickingFile) return;
    if (!_attachmentService.supportsLocalFiles) {
      AetherToastManager.of(context).show(
        '网页端无法读取本地磁盘路径，可点击右侧按钮添加在线链接',
        tone: AetherFeedbackTone.info,
      );
      return;
    }
    setState(() => _pickingFile = true);
    try {
      final picked = await _attachmentService.pickLocalFiles();
      if (!mounted || picked.isEmpty) return;
      for (final file in picked) {
        widget.controller.addNodeAttachment(
          widget.node.id,
          name: file.name,
          localPath: file.path,
          mimeType: file.mimeType,
        );
      }
      AetherToastManager.of(context).show(
        '已挂载 ${picked.length} 个本地文件',
        tone: AetherFeedbackTone.success,
      );
    } finally {
      if (mounted) setState(() => _pickingFile = false);
    }
  }

  Future<void> _promptAddManualAttachment() async {
    final result = await showExMindDialog<({String name, String target})>(
      context: context,
      builder: (_) => const _AddAttachmentDialog(),
    );
    if (result == null || !mounted) return;
    final target = result.target.trim();
    if (target.isEmpty) return;
    final isUrl =
        target.startsWith('http://') || target.startsWith('https://');
    final displayName = result.name.trim().isNotEmpty
        ? result.name.trim()
        : _inferDisplayName(target, isUrl: isUrl);
    widget.controller.addNodeAttachment(
      widget.node.id,
      name: displayName,
      localPath: isUrl ? null : target,
      webFallbackUrl: isUrl ? target : null,
      mimeType: isUrl ? 'text/uri-list' : inferMimeFromName(displayName),
    );
    AetherToastManager.of(context).show(
      '已添加附件「$displayName」',
      tone: AetherFeedbackTone.success,
    );
  }

  String _inferDisplayName(String target, {required bool isUrl}) {
    if (isUrl) {
      final uri = Uri.tryParse(target);
      if (uri != null && uri.pathSegments.isNotEmpty) {
        final last = uri.pathSegments.lastWhere(
          (s) => s.isNotEmpty,
          orElse: () => uri.host,
        );
        return last;
      }
      return uri?.host ?? target;
    }
    final normalized = target.replaceAll('\\', '/');
    final idx = normalized.lastIndexOf('/');
    if (idx < 0 || idx == normalized.length - 1) return target;
    return normalized.substring(idx + 1);
  }

  Future<void> _openAttachment(AttachmentRef ref) async {
    final res = await _attachmentService.openAttachment(ref);
    if (!mounted) return;
    if (res.message != null) {
      AetherToastManager.of(context).show(
        res.message!,
        tone: res.ok ? AetherFeedbackTone.info : AetherFeedbackTone.warning,
      );
    }
  }

  Future<void> _revealAttachment(String localPath) async {
    final res = await _attachmentService.revealInFolder(localPath);
    if (!mounted) return;
    if (!res.ok && res.message != null) {
      AetherToastManager.of(context).show(
        res.message!,
        tone: AetherFeedbackTone.warning,
      );
    }
  }

  AetherIconName _iconForAttachment(AttachmentRef ref) {
    if (ref.localPath == null && ref.webFallbackUrl != null) {
      return AetherIcons.link;
    }
    final mime = ref.mimeType ?? inferMimeFromName(ref.name);
    if (mime == 'text/code') return AetherIcons.code;
    if (mime == 'text/markdown' || mime == 'text/plain') {
      return AetherIcons.article;
    }
    return AetherIcons.attachFile;
  }

  @override
  void dispose() {
    _schedulePendingCommit(
      controller: widget.controller,
      prevNode: widget.node,
      pendingTitle: _titleController.text,
      pendingNote: _noteController.text,
    );
    _titleFocus.dispose();
    _noteFocus.dispose();
    _titleController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final node = widget.node;
    final progress = widget.controller.computeTaskProgress(node.id);
    final project = widget.controller.activeProject;
    final accent = project == null
        ? scheme.primary
        : NodePalette.resolveBranchColor(project, node.id, scheme.primary);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        const InspectorSectionLabel('任务与交付物'),
        const SizedBox(height: 6),
        InspectorAetherSwitchRow(
          label: '可勾选任务',
          fontSize: 13,
          value: node.isTask,
          onChanged: (_) => widget.controller.toggleTask(node.id),
        ),
        if (node.isTask)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: AetherCheckBox(
              value: node.isDone,
              label: '已完成',
              size: AetherControlSize.small,
              onChanged: (_) => widget.controller.toggleDone(node.id),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              AetherIcon(
                AetherIcons.star,
                size: 15,
                color: node.isDeliverable
                    ? scheme.primary
                    : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              const Expanded(
                child: Text('核心交付物', style: TextStyle(fontSize: 13)),
              ),
              AetherSwitch(
                key: const ValueKey('deliverable_switch'),
                value: node.isDeliverable,
                onChanged: (_) => widget.controller.toggleDeliverable(node.id),
                size: AetherControlSize.small,
              ),
            ],
          ),
        ),
        if (progress.hasTasks)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              '子任务进度：${progress.done} / ${progress.total}',
              style: TextStyle(
                fontSize: 12,
                color: scheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        Row(
          children: [
            const Text('截止日期', style: TextStyle(fontSize: 12.5)),
            const Spacer(),
            AetherButton(
              label: node.dueDate ?? '设置日期',
              leadingIcon: AetherIcons.calendarToday,
              variant: AetherButtonVariant.outlined,
              tone: AetherTone.neutral,
              size: AetherControlSize.small,
              onPressed: _pickDate,
            ),
            if (node.dueDate != null)
              ExMindTooltip(
                message: '清除日期',
                child: AetherIconButton(
                  icon: AetherIcons.close,
                  semanticLabel: '清除日期',
                  size: AetherControlSize.small,
                  onPressed: () => widget.controller.updateNodeDetails(
                    nodeId: node.id,
                    note: _noteController.text,
                    dueDate: null,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),

        InspectorCustomPropsSection(
          title: '自定义属性',
          props: node.customProps,
          presetKeys: const <String>['指标', '负责人', '优先级', '版本'],
          emptyHint: '可添加量化指标、技术栈或优先级等键值属性，生成 STAR 总结时会自动引用',
          onUpsert: (k, v, {previousKey}) =>
              widget.controller.setNodeCustomProp(
                node.id,
                k,
                v,
                previousKey: previousKey,
              ),
          onRemove: (k) => widget.controller.removeNodeCustomProp(node.id, k),
        ),
        const SizedBox(height: 16),

        NodeHarnessSection(
          controller: widget.controller,
          node: node,
          onOpenMcpSettings: widget.onOpenMcpSettings,
        ),
        const SizedBox(height: 16),

        Row(
          children: [
            InspectorSectionLabel(
              node.attachments.isEmpty
                  ? '文件附件'
                  : '文件附件 (${node.attachments.length})',
            ),
            const Spacer(),
            ExMindTooltip(
              message: '添加在线链接或手动粘贴路径',
              child: AetherIconButton(
                icon: AetherIcons.link,
                semanticLabel: '添加链接或路径',
                size: AetherControlSize.small,
                onPressed: _promptAddManualAttachment,
              ),
            ),
            const SizedBox(width: 4),
            AetherButton(
              label: '添加文件',
              leadingIcon: AetherIcons.attachFile,
              variant: AetherButtonVariant.outlined,
              tone: AetherTone.neutral,
              size: AetherControlSize.small,
              loading: _pickingFile,
              onPressed: _pickLocalFiles,
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (node.attachments.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.36),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              _attachmentService.supportsLocalFiles
                  ? '可挂载本机文档、代码或资料，点击用默认程序打开'
                  : '网页端支持挂载在线参考链接（本机文件需在桌面端打开）',
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          )
        else
          Column(
            spacing: 8,
            children: [
              for (final att in node.attachments)
                InkWell(
                  onTap: () => _openAttachment(att),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest
                          .withValues(alpha: 0.38),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        AetherIcon(
                          _iconForAttachment(att),
                          size: 16,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                att.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (att.localPath != null ||
                                  att.webFallbackUrl != null)
                                Text(
                                  att.localPath ?? att.webFallbackUrl!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (_attachmentService.supportsLocalFiles &&
                            att.localPath != null)
                          ExMindTooltip(
                            message: '在文件夹中定位',
                            child: AetherIconButton(
                              icon: AetherIcons.folderOpen,
                              semanticLabel: '在文件夹中定位',
                              size: AetherControlSize.small,
                              onPressed: () =>
                                  _revealAttachment(att.localPath!),
                            ),
                          ),
                        ExMindTooltip(
                          message: '移除附件',
                          child: AetherIconButton(
                            icon: AetherIcons.close,
                            semanticLabel: '移除附件',
                            size: AetherControlSize.small,
                            onPressed: () => widget.controller
                                .removeNodeAttachment(node.id, att.id),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        const SizedBox(height: 16),

        const InspectorSectionLabel('节点正文 (Markdown)'),
        const SizedBox(height: 6),
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            _MdChip('粗体', () => _insertMarkdownSnippet('**', '**', '文字')),
            _MdChip('斜体', () => _insertMarkdownSnippet('*', '*', '文字')),
            _MdChip('下划线', () => _insertMarkdownSnippet('<u>', '</u>', '文字')),
            _MdChip('代码', () => _insertMarkdownSnippet('`', '`', 'code')),
            _MdChip('高亮', () => _insertMarkdownSnippet('==', '==', '重点')),
            _MdChip('标题', () => _insertMarkdownSnippet('# ', '', '标题')),
            _MdChip('列表', () => _insertMarkdownSnippet('\n- ', '', '要点')),
            _MdChip('待办', () => _insertMarkdownSnippet('\n- [ ] ', '', '子项')),
            _MdChip('引用', () => _insertMarkdownSnippet('\n> ', '', '引用')),
          ],
        ),
        const SizedBox(height: 8),
        AetherTextField(
          controller: _titleController,
          focusNode: _titleFocus,
          minLines: 2,
          maxLines: 6,
          size: AetherControlSize.small,
          hintText: '直接写 Markdown（如 **加粗**、`代码`、- 列表）',
          onChanged: (value) {
            if (value.trim().isNotEmpty) {
              widget.controller.renameNode(node.id, value);
            }
          },
        ),
        const SizedBox(height: 6),
        Text(
          '双击卡片可就地编辑：Enter 保存 · Shift+Enter 换行',
          style: TextStyle(
            fontSize: 10.5,
            color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
          ),
        ),
        const SizedBox(height: 18),

        Row(
          children: [
            const InspectorSectionLabel('上下文备注'),
            const Spacer(),
            SizedBox(
              width: 124,
              child: AetherSegmentedControl<bool>(
                size: AetherControlSize.small,
                value: _previewNote,
                segments: const [
                  AetherSegment<bool>(value: false, label: '编辑'),
                  AetherSegment<bool>(value: true, label: '预览'),
                ],
                onChanged: (preview) {
                  if (preview) _commitNote();
                  setState(() => _previewNote = preview);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_previewNote)
          Container(
            width: double.infinity,
            constraints: const BoxConstraints(minHeight: 110),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.6),
              ),
            ),
            child: _noteController.text.trim().isEmpty
                ? Text(
                    '暂无备注内容',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  )
                : MarkdownNodeContent(
                    source: _noteController.text,
                    baseStyle: TextStyle(
                      fontSize: 12.5,
                      color: scheme.onSurface,
                    ),
                    accentColor: accent,
                  ),
          )
        else
          AetherTextField(
            controller: _noteController,
            focusNode: _noteFocus,
            minLines: 5,
            maxLines: 10,
            size: AetherControlSize.small,
            hintText: '写下想法、要点或给 AI 的上下文...',
            onChanged: (_) => _commitNote(),
          ),
      ],
    );
  }
}

class _AddAttachmentDialog extends StatefulWidget {
  const _AddAttachmentDialog();

  @override
  State<_AddAttachmentDialog> createState() => _AddAttachmentDialogState();
}

class _AddAttachmentDialogState extends State<_AddAttachmentDialog> {
  final TextEditingController _targetCtrl = TextEditingController();
  final TextEditingController _nameCtrl = TextEditingController();

  @override
  void dispose() {
    _targetCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.of(context).pop(
      (name: _nameCtrl.text, target: _targetCtrl.text),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ExMindDialog(
      titleText: '添加链接或文件路径',
      width: 400,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AetherTextField(
            controller: _targetCtrl,
            hintText: '粘贴 https://... 链接或本机路径 C:\\...',
            size: AetherControlSize.small,
          ),
          const SizedBox(height: 10),
          AetherTextField(
            controller: _nameCtrl,
            hintText: '显示名称（留空则自动提取）',
            size: AetherControlSize.small,
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: [
        AetherButton(
          label: '取消',
          variant: AetherButtonVariant.text,
          tone: AetherTone.neutral,
          size: AetherControlSize.small,
          onPressed: () => Navigator.of(context).pop(),
        ),
        AetherButton(
          label: '添加',
          size: AetherControlSize.small,
          onPressed: _submit,
        ),
      ],
    );
  }
}

class _MdChip extends StatelessWidget {
  const _MdChip(this.label, this.onTap);

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: scheme.onSurface,
          ),
        ),
      ),
    );
  }
}
