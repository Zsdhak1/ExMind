import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/markdown_node_content.dart';
import '../canvas/node_card.dart' show resolveTagPillColor;
import '../models/internal_node_link.dart';
import '../models/mind_node.dart';
import '../services/attachment_service.dart';
import '../services/global_search_service.dart';
import '../services/media_preview_service.dart';
import '../services/online_file_service.dart';
import '../state/mind_map_controller.dart';
import '../theme/contrast_colors.dart';
import '../theme/node_palette.dart';
import 'exmind_tooltip.dart';
import 'harness_widgets.dart';
import 'inspector_shared.dart';
import 'internal_link_navigator.dart';
import 'word_paste_helper.dart';

/// 详情标签页：任务开关、截止日期、AI Harness、附件、Markdown 正文与备注编辑/预览。
class InspectorDetailsTab extends StatefulWidget {
  const InspectorDetailsTab({
    super.key,
    required this.controller,
    required this.node,
    required this.onOpenMcpSettings,
    this.focusNoteRequestToken = 0,
    this.onNavigateToNodeTarget,
  });

  final MindMapController controller;
  final MindNode node;
  final VoidCallback onOpenMcpSettings;
  final int focusNoteRequestToken;
  final NavigateToNodeTargetCallback? onNavigateToNodeTarget;

  @override
  State<InspectorDetailsTab> createState() => _InspectorDetailsTabState();
}

class _InspectorDetailsTabState extends State<InspectorDetailsTab> {
  late TextEditingController _titleController;
  late AetherTextFieldController _noteController;
  final TextEditingController _tagInputCtrl = TextEditingController();
  final FocusNode _titleFocus = FocusNode();
  final FocusScopeNode _noteFocusScope =
      FocusScopeNode(debugLabel: 'inspector_note_scope');
  final GlobalKey _noteSectionKey = GlobalKey();
  int _lastHandledFocusNoteToken = 0;
  bool _noteHasFocus = false;
  final AttachmentService _attachmentService = createAttachmentService();
  late bool _previewNote;
  late bool _lastControllerPreviewNote;
  bool _pickingFile = false;
  List<NodeBacklinkItem> _backlinks = const <NodeBacklinkItem>[];
  bool _loadingBacklinks = false;
  int _backlinkLoadSeq = 0;
  String? _lastBacklinkKey;

  @override
  void initState() {
    super.initState();
    _lastControllerPreviewNote = widget.controller.inspectorNotePreview;
    _previewNote = _lastControllerPreviewNote;
    _titleController = TextEditingController(text: widget.node.title);
    _noteController = AetherTextFieldController(text: widget.node.note);
    _titleFocus.addListener(() {
      if (!_titleFocus.hasFocus) _commitTitle();
    });
    widget.controller.addListener(_onControllerChangedForBacklinks);
    _maybeFocusNoteField();
    _scheduleBacklinksRefresh(force: true);
  }

  @override
  void didUpdateWidget(covariant InspectorDetailsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final controllerPreview = widget.controller.inspectorNotePreview;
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
      _lastControllerPreviewNote = controllerPreview;
      _previewNote = controllerPreview;
      _noteHasFocus = false;
    } else {
      if (!_titleFocus.hasFocus && _titleController.text != widget.node.title) {
        _titleController.text = widget.node.title;
      }
      if (!_noteHasFocus && _noteController.text != widget.node.note) {
        _noteController.text = widget.node.note;
      }
      if (controllerPreview != _lastControllerPreviewNote) {
        _lastControllerPreviewNote = controllerPreview;
        _previewNote = controllerPreview;
      }
    }
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChangedForBacklinks);
      widget.controller.addListener(_onControllerChangedForBacklinks);
    }
    if (widget.focusNoteRequestToken != oldWidget.focusNoteRequestToken) {
      _maybeFocusNoteField();
    }
    _scheduleBacklinksRefresh();
  }

  void _onControllerChangedForBacklinks() {
    if (!mounted) return;
    _scheduleBacklinksRefresh();
  }

  void _scheduleBacklinksRefresh({bool force = false}) {
    final project = widget.controller.activeProject;
    if (project == null) {
      if (_backlinks.isNotEmpty || _loadingBacklinks) {
        setState(() {
          _backlinks = const <NodeBacklinkItem>[];
          _loadingBacklinks = false;
          _lastBacklinkKey = null;
        });
      }
      return;
    }
    final rev = widget.controller.projectRevisionOf(project.id);
    final key =
        '${project.id}::${project.activeSheetId}::${widget.node.id}::$rev::${project.updatedAt.microsecondsSinceEpoch}';
    if (!force && key == _lastBacklinkKey) return;
    _lastBacklinkKey = key;
    final seq = ++_backlinkLoadSeq;
    _loadingBacklinks = true;
    unawaited(
      GlobalSearchService.findBacklinks(
        controller: widget.controller,
        projectId: project.id,
        sheetId: project.activeSheetId,
        nodeId: widget.node.id,
        isCancelled: () => !mounted || seq != _backlinkLoadSeq,
      ).then((items) {
        if (!mounted || seq != _backlinkLoadSeq) return;
        setState(() {
          _backlinks = items;
          _loadingBacklinks = false;
        });
      }),
    );
  }

  void _submitTagInput() {
    final raw = _tagInputCtrl.text.trim();
    if (raw.isEmpty) return;
    for (final part in raw.split(RegExp(r'[,，\s]+'))) {
      final clean = part.trim().replaceFirst(RegExp(r'^#+'), '');
      if (clean.isNotEmpty) {
        widget.controller.addNodeTag(widget.node.id, clean);
      }
    }
    _tagInputCtrl.clear();
  }

  Future<void> _copyInternalNodeLink() async {
    final project = widget.controller.activeProject;
    if (project == null) return;
    final uri = buildInternalNodeUri(
      projectId: project.id,
      sheetId: project.activeSheetId,
      nodeId: widget.node.id,
    );
    await Clipboard.setData(ClipboardData(text: uri));
    if (!mounted) return;
    try {
      AetherToastManager.of(context).show(
        '已复制节点内部链接',
        tone: AetherFeedbackTone.success,
      );
    } catch (_) {
      // 允许无 overlay host 的测试环境静默忽略
    }
  }

  void _maybeFocusNoteField() {
    if (widget.focusNoteRequestToken <= 0 ||
        widget.focusNoteRequestToken == _lastHandledFocusNoteToken) {
      return;
    }
    _lastHandledFocusNoteToken = widget.focusNoteRequestToken;
    _previewNote = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final sectionCtx = _noteSectionKey.currentContext;
      if (sectionCtx != null) {
        Scrollable.ensureVisible(
          sectionCtx,
          alignment: 0.35,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
        );
      }
      _noteFocusScope.requestFocus();
      for (final descendant in _noteFocusScope.descendants) {
        if (descendant.canRequestFocus) {
          descendant.requestFocus();
          return;
        }
      }
      _noteFocusScope.nextFocus();
    });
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

  void _updateDueDate(DateTime? picked) {
    final formatted = picked == null
        ? null
        : '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
    widget.controller.updateNodeDetails(
      nodeId: widget.node.id,
      note: _noteController.text,
      dueDate: formatted,
    );
  }

  Future<void> _pickDueDate() async {
    final initial = widget.node.dueDate == null
        ? null
        : DateTime.tryParse(widget.node.dueDate!);
    final picked = await showAetherDatePicker(
      context: context,
      initialValue: initial,
      mode: AetherDateTimeMode.date,
      title: '选择截止日期',
      confirmText: '确定',
      cancelText: '取消',
      dateTabLabel: '日期',
      timeTabLabel: '时间',
      minYear: 2020,
      maxYear: 2035,
      adaptToBottomSheet: true,
    );
    if (picked != null && mounted) {
      _updateDueDate(picked);
    }
  }

  Widget _buildOnlineFileSection(
    BuildContext context,
    AetherColorPalette colors,
    MindNode node,
  ) {
    final payload = node.payload ?? NodePayload();
    final ref = payload.fileRef;
    final fileName = ref?.name ?? node.title;
    final badge = describeFileType(fileName, ref?.mimeType);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final badgeStyle = ExMindContrast.fileTypeBadge(
      badge,
      surface: isDark ? colors.surfaceContainer : colors.surface,
    );
    final sizeText = formatFileSizeBytes(payload.fileSizeBytes);
    final uploading = widget.controller.isUploadingOnlineFile(node.id);
    final onlineViewable = payload.onlineViewable;
    final onlineUrl = payload.effectiveOnlineViewUrl;
    final hasGitHub = widget.controller.githubSyncConfig.enabled &&
        widget.controller.githubSyncConfig.isConfigured;
    final syncedGitHub = payload.remoteRepoPath?.trim().isNotEmpty == true;
    final hasRelayUrl = payload.remoteFileId?.trim().isNotEmpty == true;

    final statusLabel = uploading
        ? '上传中...'
        : (hasRelayUrl
            ? '已生成直链'
            : (syncedGitHub
                ? '已同步 GitHub'
                : (onlineViewable ? '等待上传' : '仅本地')));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const InspectorSectionHeader(title: '文件与在线查看'),
        const SizedBox(height: 8),
        InspectorSurfaceCard(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: badgeStyle.bg,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        badge.shortLabel,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: badgeStyle.fg,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        sizeText.isEmpty ? fileName : '$fileName · $sizeText',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      statusLabel,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: (hasRelayUrl || syncedGitHub)
                            ? colors.primary
                            : colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const AetherDivider(insetStart: 12, insetEnd: 12),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  children: [
                    AetherIcon(
                      AetherIcons.cloudUpload,
                      size: 15,
                      color: onlineViewable
                          ? colors.primary
                          : colors.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '允许在线查看',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            hasGitHub
                                ? '开启后自动上传至 GitHub 同步仓库，分享时按需生成直链'
                                : '开启后可生成临时在线直链，或随分享链接上传',
                            style: TextStyle(
                              fontSize: 11,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    AetherSwitch(
                      key: const ValueKey('file_online_viewable_switch'),
                      value: onlineViewable,
                      onChanged: uploading
                          ? null
                          : (next) async {
                              final res = await widget.controller
                                  .setFileNodeOnlineViewable(node.id, next);
                              if (!context.mounted) return;
                              AetherToastManager.of(context).show(
                                res.message,
                                tone: res.ok
                                    ? AetherFeedbackTone.success
                                    : AetherFeedbackTone.warning,
                              );
                            },
                      size: AetherControlSize.small,
                    ),
                  ],
                ),
              ),
              if (onlineViewable) ...[
                const AetherDivider(insetStart: 12, insetEnd: 12),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (onlineUrl != null && onlineUrl.isNotEmpty) ...[
                        AetherButton(
                          key: const ValueKey('file_open_online_btn'),
                          label: '浏览器打开',
                          leadingIcon: AetherIcons.openInNew,
                          variant: AetherButtonVariant.tonal,
                          size: AetherControlSize.small,
                          onPressed: () async {
                            final ok = await OnlineFileService.instance
                                .openOnlineFileInBrowser(
                              onlineUrl: onlineUrl,
                              fileName: fileName,
                              mimeType: ref?.mimeType,
                            );
                            if (!context.mounted || ok) return;
                            AetherToastManager.of(context).show(
                              '无法在浏览器中打开该链接',
                              tone: AetherFeedbackTone.warning,
                            );
                          },
                        ),
                        AetherButton(
                          key: const ValueKey('file_copy_online_url_btn'),
                          label: '复制在线链接',
                          leadingIcon: AetherIcons.contentCopy,
                          variant: AetherButtonVariant.text,
                          tone: AetherTone.neutral,
                          size: AetherControlSize.small,
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: onlineUrl),
                            );
                            if (!context.mounted) return;
                            AetherToastManager.of(context).show(
                              '已复制在线查看链接',
                              tone: AetherFeedbackTone.success,
                            );
                          },
                        ),
                      ],
                      if (hasGitHub)
                        AetherButton(
                          key: const ValueKey('file_sync_github_btn'),
                          label: syncedGitHub ? '重新同步' : '同步到 GitHub',
                          leadingIcon: AetherIcons.cloudUpload,
                          variant: AetherButtonVariant.text,
                          tone: AetherTone.neutral,
                          size: AetherControlSize.small,
                          loading: uploading,
                          onPressed: uploading
                              ? null
                              : () async {
                                  final res = await widget.controller
                                      .uploadFileNodeToGitHub(node.id);
                                  if (!context.mounted) return;
                                  AetherToastManager.of(context).show(
                                    res.message,
                                    tone: res.ok
                                        ? AetherFeedbackTone.success
                                        : AetherFeedbackTone.warning,
                                  );
                                },
                        ),
                      AetherButton(
                        key: const ValueKey('file_upload_relay_btn'),
                        label: hasRelayUrl ? '刷新临时直链' : '生成临时直链',
                        leadingIcon: AetherIcons.link,
                        variant: AetherButtonVariant.text,
                        tone: AetherTone.neutral,
                        size: AetherControlSize.small,
                        loading: uploading,
                        onPressed: uploading
                            ? null
                            : () async {
                                final res = await widget.controller
                                    .uploadFileNodeToRelay(node.id);
                                if (!context.mounted) return;
                                AetherToastManager.of(context).show(
                                  res.message,
                                  tone: res.ok
                                      ? AetherFeedbackTone.success
                                      : AetherFeedbackTone.warning,
                                );
                              },
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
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
    final result = await showAetherDialog<({String name, String target})>(
      context: context,
      width: 400,
      adaptToBottomSheet: true,
      header: const Text('添加链接或文件路径'),
      builder: (_) => const _AddAttachmentDialog(
        key: ValueKey('add_attachment_dialog'),
      ),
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
    widget.controller.removeListener(_onControllerChangedForBacklinks);
    _backlinkLoadSeq++;
    _titleFocus.dispose();
    _noteFocusScope.dispose();
    _titleController.dispose();
    _noteController.dispose();
    _tagInputCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final node = widget.node;
    final progress = widget.controller.computeTaskProgress(node.id);
    final project = widget.controller.activeProject;
    final accent = project == null
        ? colors.primary
        : NodePalette.resolveBranchColor(project, node.id, colors.primary);

    final isTouch =
        AetherTheme.metricsOf(context).density == AetherDensity.touch;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        const InspectorSectionHeader(title: '任务与交付物'),
        const SizedBox(height: 8),
        InspectorSurfaceCard(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  children: [
                    AetherIcon(
                      AetherIcons.taskAlt,
                      size: 15,
                      color: node.isTask
                          ? colors.primary
                          : colors.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        '可勾选任务',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    AetherSwitch(
                      value: node.isTask,
                      onChanged: (_) => widget.controller.toggleTask(node.id),
                      size: AetherControlSize.small,
                    ),
                  ],
                ),
              ),
              if (node.isTask)
                Padding(
                  padding: const EdgeInsets.fromLTRB(35, 2, 12, 10),
                  child: Row(
                    children: [
                      AetherCheckBox(
                        value: node.isDone,
                        label: '已完成',
                        size: AetherControlSize.small,
                        onChanged: (_) => widget.controller.toggleDone(node.id),
                      ),
                    ],
                  ),
                ),
              if (progress.hasTasks)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Text(
                            '子任务进度',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '${progress.done} / ${progress.total}',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: colors.onSurface,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      InspectorMiniProgressBar(
                        value: progress.total <= 0
                            ? 0.0
                            : progress.done / progress.total,
                        color: colors.primary,
                      ),
                    ],
                  ),
                ),
              const AetherDivider(insetStart: 12, insetEnd: 12),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  children: [
                    AetherIcon(
                      AetherIcons.workspacePremium,
                      size: 15,
                      color: node.isDeliverable
                          ? colors.primary
                          : colors.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        '核心交付物',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    AetherSwitch(
                      key: const ValueKey('deliverable_switch'),
                      value: node.isDeliverable,
                      onChanged: (_) =>
                          widget.controller.toggleDeliverable(node.id),
                      size: AetherControlSize.small,
                    ),
                  ],
                ),
              ),
              const AetherDivider(insetStart: 12, insetEnd: 12),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
                child: Row(
                  children: [
                    AetherIcon(
                      AetherIcons.calendarToday,
                      size: 15,
                      color: node.dueDate != null
                          ? colors.primary
                          : colors.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        '截止日期',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    AetherButton(
                      key: const ValueKey('due_date_picker_btn'),
                      label: node.dueDate ?? '未设置',
                      variant: node.dueDate != null
                          ? AetherButtonVariant.tonal
                          : AetherButtonVariant.text,
                      tone: node.dueDate != null
                          ? AetherTone.primary
                          : AetherTone.neutral,
                      size: AetherControlSize.small,
                      onPressed: _pickDueDate,
                    ),
                    if (node.dueDate != null) ...[
                      const SizedBox(width: 2),
                      ExMindTooltip(
                        message: '清除截止日期',
                        child: AetherIconButton(
                          icon: AetherIcons.close,
                          semanticLabel: '清除截止日期',
                          size: AetherControlSize.small,
                          onPressed: () => _updateDueDate(null),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        if (node.kind == NodeKind.file) ...[
          _buildOnlineFileSection(context, colors, node),
          const SizedBox(height: 16),
        ],

        InspectorCustomPropsSection(
          title: '自定义属性',
          props: node.customProps,
          presetKeys: const <String>['指标', '负责人', '优先级', '版本'],
          emptyHint: '添加量化指标、负责人或版本等键值属性',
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

        InspectorSectionHeader(
          title: node.attachments.isEmpty
              ? '文件附件'
              : '文件附件 (${node.attachments.length})',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExMindTooltip(
                message: '添加在线链接或手动粘贴路径',
                child: AetherIconButton(
                  icon: AetherIcons.link,
                  semanticLabel: '添加链接或路径',
                  size: AetherControlSize.small,
                  onPressed: _promptAddManualAttachment,
                ),
              ),
              const SizedBox(width: 2),
              AetherButton(
                label: '添加文件',
                leadingIcon: AetherIcons.attachFile,
                variant: AetherButtonVariant.text,
                tone: AetherTone.neutral,
                size: AetherControlSize.small,
                loading: _pickingFile,
                onPressed: _pickLocalFiles,
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        InspectorSurfaceCard(
          padding: EdgeInsets.zero,
          child: node.attachments.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      AetherIcon(
                        AetherIcons.attachFile,
                        size: 14,
                        color: colors.onSurfaceVariant.withValues(alpha: 0.65),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _attachmentService.supportsLocalFiles
                              ? '挂载本机文档、代码或在线链接'
                              : '添加在线参考链接',
                          style: TextStyle(
                            fontSize: 11.5,
                            color:
                                colors.onSurfaceVariant.withValues(alpha: 0.78),
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              : Column(
                  children: [
                    for (var i = 0; i < node.attachments.length; i++) ...[
                      if (i > 0)
                        const AetherDivider(insetStart: 12, insetEnd: 12),
                      AetherListItem(
                        title: node.attachments[i].name,
                        subtitle: node.attachments[i].localPath ??
                            node.attachments[i].webFallbackUrl,
                        leading: AetherIcon(
                          _iconForAttachment(node.attachments[i]),
                          size: 15,
                          color: colors.onSurfaceVariant,
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_attachmentService.supportsLocalFiles &&
                                node.attachments[i].localPath != null)
                              ExMindTooltip(
                                message: '在文件夹中定位',
                                child: AetherIconButton(
                                  icon: AetherIcons.folderOpen,
                                  semanticLabel: '在文件夹中定位',
                                  size: AetherControlSize.small,
                                  onPressed: () => _revealAttachment(
                                    node.attachments[i].localPath!,
                                  ),
                                ),
                              ),
                            ExMindTooltip(
                              message: '移除附件',
                              child: AetherIconButton(
                                icon: AetherIcons.close,
                                semanticLabel: '移除附件',
                                size: AetherControlSize.small,
                                onPressed: () => widget.controller
                                    .removeNodeAttachment(
                                  node.id,
                                  node.attachments[i].id,
                                ),
                              ),
                            ),
                          ],
                        ),
                        onPressed: () => _openAttachment(node.attachments[i]),
                      ),
                    ],
                  ],
                ),
        ),
        const SizedBox(height: 16),

        const InspectorSectionHeader(
          title: '节点正文',
          trailing: _MonoBadge('Markdown'),
        ),
        const SizedBox(height: 8),
        InspectorSurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: AetherToolbarButtonScope(
                  flat: true,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _MdToolbarButton(
                          tooltip: '粗体',
                          icon: AetherIcons.formatBold,
                          onPressed: () =>
                              _insertMarkdownSnippet('**', '**', '文字'),
                        ),
                        _MdToolbarButton(
                          tooltip: '斜体',
                          icon: AetherIcons.formatItalic,
                          onPressed: () =>
                              _insertMarkdownSnippet('*', '*', '文字'),
                        ),
                        _MdToolbarButton(
                          tooltip: '下划线',
                          icon: AetherIcons.formatUnderlined,
                          onPressed: () =>
                              _insertMarkdownSnippet('<u>', '</u>', '文字'),
                        ),
                        _MdToolbarButton(
                          tooltip: '行内代码',
                          icon: AetherIcons.code,
                          onPressed: () =>
                              _insertMarkdownSnippet('`', '`', 'code'),
                        ),
                        _MdToolbarButton(
                          tooltip: '高亮',
                          icon: AetherIcons.formatPaint,
                          onPressed: () =>
                              _insertMarkdownSnippet('==', '==', '重点'),
                        ),
                        _MdToolbarButton(
                          tooltip: '行内公式（\$...\$）',
                          iconWidget: Text(
                            '∑',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: colors.onSurfaceVariant,
                              height: 1.0,
                            ),
                          ),
                          onPressed: () =>
                              _insertMarkdownSnippet(r'$', r'$', 'E = mc^2'),
                        ),
                        Container(
                          width: 1,
                          height: 14,
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          color: colors.onSurface.withValues(alpha: 0.1),
                        ),
                        _MdToolbarButton(
                          tooltip: '标题',
                          icon: AetherIcons.formatSize,
                          onPressed: () =>
                              _insertMarkdownSnippet('# ', '', '标题'),
                        ),
                        _MdToolbarButton(
                          tooltip: '列表',
                          icon: AetherIcons.viewList,
                          onPressed: () =>
                              _insertMarkdownSnippet('\n- ', '', '要点'),
                        ),
                        _MdToolbarButton(
                          tooltip: '待办',
                          icon: AetherIcons.checkBox,
                          onPressed: () =>
                              _insertMarkdownSnippet('\n- [ ] ', '', '子项'),
                        ),
                        _MdToolbarButton(
                          tooltip: '引用',
                          iconWidget: SizedBox(
                            width: 14,
                            height: 14,
                            child: CustomPaint(
                              painter: _QuoteGlyphPainter(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                          onPressed: () =>
                              _insertMarkdownSnippet('\n> ', '', '引用'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              WordSmartPasteShortcut(
                controller: _titleController,
                onAfterChange: () {
                  if (_titleController.text.trim().isNotEmpty) {
                    widget.controller.renameNode(node.id, _titleController.text);
                  }
                },
                child: AetherTextField(
                  controller: _titleController,
                  focusNode: _titleFocus,
                  minLines: 2,
                  maxLines: 6,
                  size: AetherControlSize.small,
                  keyboardType: TextInputType.multiline,
                  textInputAction: TextInputAction.newline,
                  scrollPadding: const EdgeInsets.only(bottom: 96),
                  hintText: '输入节点内容，支持 **加粗**、`代码`、\$公式\$、列表',
                  onChanged: (value) {
                    if (value.trim().isNotEmpty) {
                      widget.controller.renameNode(node.id, value);
                    }
                  },
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '双击画布卡片可就地编辑 · Ctrl+Enter 换行',
                style: TextStyle(
                  fontSize: 11,
                  color: colors.onSurfaceVariant.withValues(alpha: 0.72),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        InspectorSectionHeader(
          title: '上下文备注',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExMindTooltip(
                message: '复制节点内部链接 (exmind://node/...)',
                child: AetherIconButton(
                  key: const ValueKey('inspector_copy_node_link_btn'),
                  icon: AetherIcons.link,
                  semanticLabel: '复制节点内部链接',
                  size: AetherControlSize.small,
                  flat: true,
                  onPressed: _copyInternalNodeLink,
                ),
              ),
              if (!_previewNote) ...[
                const SizedBox(width: 2),
                ExMindTooltip(
                  message: '粘贴 Word / 公式并转为 Markdown（支持 Ctrl+V）',
                  child: AetherIconButton(
                    key: const ValueKey('inspector_note_word_paste_btn'),
                    icon: AetherIcons.contentPaste,
                    semanticLabel: '粘贴 Word 或富文本为 Markdown',
                    size: AetherControlSize.small,
                    onPressed: () {
                      unawaited(
                        pasteWordAwareIntoController(
                          _noteController,
                          onAfterChange: _commitNote,
                          toastContext: context,
                        ),
                      );
                    },
                  ),
                ),
              ],
              const SizedBox(width: 4),
              SizedBox(
                width: isTouch ? 124 : 112,
                child: AetherSegmentedControl<bool>(
                  key: const ValueKey('inspector_note_mode_segmented'),
                  size: AetherControlSize.small,
                  value: _previewNote,
                  segments: const [
                    AetherSegment<bool>(value: false, label: '编辑'),
                    AetherSegment<bool>(value: true, label: '预览'),
                  ],
                  onChanged: (preview) {
                    if (preview) {
                      _commitNote();
                      _noteHasFocus = false;
                    }
                    widget.controller.setInspectorNotePreview(preview);
                    setState(() {
                      _lastControllerPreviewNote = preview;
                      _previewNote = preview;
                    });
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (_previewNote)
          InspectorSurfaceCard(
            key: const ValueKey('inspector_note_preview_box'),
            minHeight: 112,
            child: _noteController.text.trim().isEmpty
                ? Text(
                    '暂无备注',
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.onSurfaceVariant.withValues(alpha: 0.75),
                    ),
                  )
                : MarkdownNodeContent(
                    source: _noteController.text,
                    baseStyle: TextStyle(
                      fontSize: 12.5,
                      height: 1.55,
                      color: colors.onSurface,
                    ),
                    accentColor: accent,
                    selectable: true,
                    isLinkResolved: (url) =>
                        GlobalSearchService.resolveInternalLinkSync(
                          controller: widget.controller,
                          url: url,
                        ) !=
                        null,
                    onTapLink: (url) => unawaited(
                      handleMarkdownLinkTap(
                        context,
                        url: url,
                        controller: widget.controller,
                        onNavigateToNodeTarget: widget.onNavigateToNodeTarget,
                      ),
                    ),
                  ),
          )
        else
          KeyedSubtree(
            key: _noteSectionKey,
            child: FocusScope(
              node: _noteFocusScope,
              child: Focus(
                canRequestFocus: false,
                skipTraversal: true,
                onFocusChange: (hasFocus) {
                  _noteHasFocus = hasFocus;
                  if (!hasFocus) _commitNote();
                },
                child: WordSmartPasteShortcut(
                  controller: _noteController,
                  onAfterChange: _commitNote,
                  child: AetherTextArea(
                    controller: _noteController,
                    autoGrow: true,
                    minLines: 4,
                    maxLines: 10,
                    showCounter: false,
                    textInputAction: TextInputAction.newline,
                    scrollPadding: const EdgeInsets.only(bottom: 96),
                    hintText: '写下想法、背景，用 [[节点标题]] 引用节点或粘贴 Word 公式...',
                    onChanged: (_) => _commitNote(),
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(height: 16),
        _buildTagsAndPrioritySection(context, colors, node),
        const SizedBox(height: 16),
        _buildBacklinksSection(context, colors),
      ],
    );
  }

  Widget _buildTagsAndPrioritySection(
    BuildContext context,
    AetherColorPalette colors,
    MindNode node,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetTags = widget.controller.collectActiveSheetTags();
    final existingLower = node.tags.map((t) => t.toLowerCase()).toSet();
    final suggestions = sheetTags
        .where((t) => !existingLower.contains(t.toLowerCase()))
        .take(6)
        .toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const InspectorSectionHeader(title: '标签与优先级'),
        const SizedBox(height: 8),
        InspectorSurfaceCard(
          key: const ValueKey('inspector_tags_priority_section'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '优先级',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  AetherTag(
                    key: const ValueKey('inspector_priority_none'),
                    label: '无',
                    checked: node.priority == null,
                    showCheckmark: false,
                    pill: true,
                    size: AetherControlSize.small,
                    onChanged: (_) =>
                        widget.controller.setNodePriority(node.id, null),
                  ),
                  for (final p in NodePriority.values)
                    AetherTag(
                      key: ValueKey('inspector_priority_${p.name}'),
                      label: '${p.shortLabel} ${p.label}',
                      checked: node.priority == p,
                      showCheckmark: false,
                      pill: true,
                      dot: true,
                      tone: switch (p) {
                        NodePriority.urgent => AetherTone.danger,
                        NodePriority.high => AetherTone.warning,
                        NodePriority.medium => AetherTone.primary,
                        NodePriority.low => AetherTone.secondary,
                      },
                      size: AetherControlSize.small,
                      onChanged: (_) => widget.controller.setNodePriority(
                        node.id,
                        node.priority == p ? null : p,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                '标签',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 6),
              if (node.tags.isNotEmpty) ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final tag in node.tags)
                      () {
                        final pillColor = resolveTagPillColor(tag);
                        return Container(
                          key: ValueKey('inspector_tag_chip_$tag'),
                          padding: const EdgeInsets.fromLTRB(8, 3, 4, 3),
                          decoration: BoxDecoration(
                            color: pillColor.withValues(
                              alpha: isDark ? 0.22 : 0.12,
                            ),
                            borderRadius: BorderRadius.circular(99),
                            border: Border.all(
                              color: pillColor.withValues(
                                alpha: isDark ? 0.42 : 0.28,
                              ),
                              width: 0.8,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '#$tag',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: isDark
                                      ? Color.lerp(pillColor, Colors.white, 0.35)
                                      : pillColor,
                                ),
                              ),
                              const SizedBox(width: 2),
                              InkWell(
                                key: ValueKey('inspector_tag_remove_$tag'),
                                borderRadius: BorderRadius.circular(99),
                                onTap: () => widget.controller
                                    .removeNodeTag(node.id, tag),
                                child: Padding(
                                  padding: const EdgeInsets.all(2),
                                  child: AetherIcon(
                                    AetherIcons.close,
                                    size: 11.5,
                                    color: isDark
                                        ? Color.lerp(
                                            pillColor,
                                            Colors.white,
                                            0.35,
                                          )
                                        : pillColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }(),
                  ],
                ),
                const SizedBox(height: 8),
              ],
              Row(
                children: [
                  Expanded(
                    child: AetherTextField(
                      key: const ValueKey('inspector_tag_input'),
                      controller: _tagInputCtrl,
                      size: AetherControlSize.small,
                      hintText: '输入标签名后回车添加...',
                      onSubmitted: (_) => _submitTagInput(),
                    ),
                  ),
                  const SizedBox(width: 6),
                  AetherButton(
                    key: const ValueKey('inspector_tag_add_btn'),
                    label: '添加',
                    variant: AetherButtonVariant.tonal,
                    size: AetherControlSize.small,
                    onPressed: _submitTagInput,
                  ),
                ],
              ),
              if (suggestions.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 5,
                  runSpacing: 5,
                  children: [
                    for (final tag in suggestions)
                      AetherTag(
                        key: ValueKey('inspector_tag_suggest_$tag'),
                        label: '+ $tag',
                        pill: true,
                        outlined: true,
                        size: AetherControlSize.small,
                        onPressed: () =>
                            widget.controller.addNodeTag(node.id, tag),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBacklinksSection(
    BuildContext context,
    AetherColorPalette colors,
  ) {
    final activeProjectId = widget.controller.activeProject?.id;
    return Column(
      key: const ValueKey('inspector_backlinks_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InspectorSectionHeader(
          title: _backlinks.isEmpty
              ? '反向链接'
              : '反向链接 (${_backlinks.length})',
        ),
        const SizedBox(height: 8),
        InspectorSurfaceCard(
          padding: EdgeInsets.zero,
          child: _loadingBacklinks && _backlinks.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 14,
                  ),
                  child: Row(
                    children: [
                      const AetherBusyIndicator(size: 14),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '正在检索引用当前节点的反向链接...',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              : _backlinks.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 14,
                      ),
                      child: Text(
                        '暂无其他节点链接到此处。可在其他节点备注中输入 [[${extractPlainFirstLine(widget.node.title)}]] 或粘贴节点链接建立双向关联。',
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.45,
                          color:
                              colors.onSurfaceVariant.withValues(alpha: 0.78),
                        ),
                      ),
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < _backlinks.length; i++) ...[
                          if (i > 0) const AetherDivider(),
                          () {
                            final item = _backlinks[i];
                            final location =
                                item.sourceProjectId == activeProjectId
                                    ? item.sourceSheetTitle
                                    : '${item.sourceProjectName} · ${item.sourceSheetTitle}';
                            return InkWell(
                              key: ValueKey(
                                'inspector_backlink_item_${item.sourceNodeId}',
                              ),
                              onTap: () {
                                final target = item.toNavigationTarget();
                                if (widget.onNavigateToNodeTarget != null) {
                                  unawaited(
                                    widget.onNavigateToNodeTarget!(target),
                                  );
                                } else {
                                  unawaited(
                                    handleMarkdownLinkTap(
                                      context,
                                      url: buildInternalNodeUri(
                                        projectId: target.projectId,
                                        sheetId: target.sheetId,
                                        nodeId: target.nodeId,
                                      ),
                                      controller: widget.controller,
                                    ),
                                  );
                                }
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 9,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        AetherIcon(
                                          AetherIcons.link,
                                          size: 13,
                                          color: colors.primary,
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            extractPlainFirstLine(
                                              item.sourceNodeTitle,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w600,
                                              color: colors.onSurface,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          location,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            color: colors.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (item.snippet.isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      Text(
                                        item.snippet,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          height: 1.4,
                                          color: colors.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          }(),
                        ],
                      ],
                    ),
        ),
      ],
    );
  }
}

class _AddAttachmentDialog extends StatefulWidget {
  const _AddAttachmentDialog({super.key});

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
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        AetherTextField(
          controller: _targetCtrl,
          autofocus: true,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.next,
          scrollPadding: const EdgeInsets.only(bottom: 96),
          hintText: '粘贴 https://... 链接或本机路径 C:\\...',
          size: AetherControlSize.small,
        ),
        AetherTextField(
          controller: _nameCtrl,
          textInputAction: TextInputAction.done,
          scrollPadding: const EdgeInsets.only(bottom: 96),
          hintText: '显示名称（留空则自动提取）',
          size: AetherControlSize.small,
          onSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: 6),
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
              onPressed: () => Navigator.of(context).pop(),
            ),
            AetherButton(
              label: '添加',
              size: AetherControlSize.small,
              onPressed: _submit,
            ),
          ],
        ),
      ],
    );
  }
}

class _MonoBadge extends StatelessWidget {
  const _MonoBadge(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: colors.onSurface.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.2,
          color: colors.onSurfaceVariant.withValues(alpha: 0.85),
        ),
      ),
    );
  }
}

class _MdToolbarButton extends StatelessWidget {
  const _MdToolbarButton({
    required this.tooltip,
    this.icon,
    this.iconWidget,
    required this.onPressed,
  }) : assert(icon != null || iconWidget != null);

  final String tooltip;
  final AetherIconName? icon;
  final Widget? iconWidget;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return ExMindTooltip(
      message: tooltip,
      child: AetherIconButton(
        icon: icon,
        iconWidget: iconWidget,
        semanticLabel: tooltip,
        size: AetherControlSize.small,
        canRequestFocus: false,
        onPressed: onPressed,
      ),
    );
  }
}

class _QuoteGlyphPainter extends CustomPainter {
  const _QuoteGlyphPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(size.width * 0.16, size.height * 0.2),
      Offset(size.width * 0.16, size.height * 0.8),
      paint,
    );
    canvas.drawLine(
      Offset(size.width * 0.44, size.height * 0.34),
      Offset(size.width * 0.86, size.height * 0.34),
      paint,
    );
    canvas.drawLine(
      Offset(size.width * 0.44, size.height * 0.64),
      Offset(size.width * 0.74, size.height * 0.64),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _QuoteGlyphPainter oldDelegate) =>
      oldDelegate.color != color;
}
