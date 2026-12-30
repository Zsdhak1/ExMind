import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/share_link_record.dart';
import '../services/online_file_service.dart';
import '../services/share_relay_service.dart';
import '../state/mind_map_controller.dart';

enum _ShareLinkFilter {
  all,
  active,
  inactive,
}

const List<FontFeature> _tabular = <FontFeature>[FontFeature.tabularFigures()];

/// 弹出「已生成分享链接」管理弹窗（桌面端居中对话框，移动端自适应底部面板）。
Future<void> showShareLinksManagerDialog(
  BuildContext context, {
  required MindMapController controller,
  String? initialProjectId,
  ShareRelayService? relayService,
  Future<void> Function(ShareLinkRecord record)? onPreviewMindMapShare,
}) {
  return showAetherDialog<void>(
    context: context,
    width: 580,
    adaptToBottomSheet: true,
    header: ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final activeCount = controller.activeShareLinkCount;
        return Row(
          children: [
            const AetherIcon(AetherIcons.link, size: 18),
            const SizedBox(width: 8),
            const Flexible(
              child: Text(
                '已生成分享链接',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (activeCount > 0) ...[
              const SizedBox(width: 8),
              AetherTag(
                label: '$activeCount 有效',
                dot: true,
                tone: AetherTone.success,
                size: AetherControlSize.small,
              ),
            ],
          ],
        );
      },
    ),
    builder: (_) => _ShareLinksManagerBody(
      controller: controller,
      initialProjectId: initialProjectId,
      relayService: relayService,
      onPreviewMindMapShare: onPreviewMindMapShare,
    ),
  );
}

String _formatDateTimeShort(DateTime value) {
  final local = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}';
}

String _formatBytes(int bytes) {
  if (bytes <= 0) return '—';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(bytes < 10 * 1024 ? 1 : 0)} KB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

class _ShareLinksManagerBody extends StatefulWidget {
  const _ShareLinksManagerBody({
    required this.controller,
    this.initialProjectId,
    this.relayService,
    this.onPreviewMindMapShare,
  });

  final MindMapController controller;
  final String? initialProjectId;
  final ShareRelayService? relayService;
  final Future<void> Function(ShareLinkRecord record)? onPreviewMindMapShare;

  @override
  State<_ShareLinksManagerBody> createState() => _ShareLinksManagerBodyState();
}

class _ShareLinksManagerBodyState extends State<_ShareLinksManagerBody> {
  _ShareLinkFilter _filter = _ShareLinkFilter.all;
  late bool _scopeCurrentProjectOnly = widget.initialProjectId != null;
  bool _refreshing = false;
  final Set<String> _busyKeys = <String>{};
  String? _copiedKey;
  Timer? _copiedTimer;
  String? _feedbackText;
  AetherFeedbackTone _feedbackTone = AetherFeedbackTone.info;

  @override
  void dispose() {
    _copiedTimer?.cancel();
    super.dispose();
  }

  String _recordKey(ShareLinkRecord record) =>
      '${record.kind.name}:${record.id}';

  String? get _scopedProjectId =>
      _scopeCurrentProjectOnly ? widget.initialProjectId : null;

  List<ShareLinkRecord> _scopedRecords() {
    final all = widget.controller.shareLinkRecords;
    final pid = _scopedProjectId;
    if (pid == null) return all;
    return all.where((r) => r.projectId == pid).toList(growable: false);
  }

  List<ShareLinkRecord> _filteredRecords(
    List<ShareLinkRecord> scoped,
    DateTime now,
  ) {
    return switch (_filter) {
      _ShareLinkFilter.all => scoped,
      _ShareLinkFilter.active =>
        scoped.where((r) => r.isActiveAt(now)).toList(growable: false),
      _ShareLinkFilter.inactive =>
        scoped.where((r) => !r.isActiveAt(now)).toList(growable: false),
    };
  }

  void _setFeedback(String message, AetherFeedbackTone tone) {
    if (!mounted) return;
    setState(() {
      _feedbackText = message;
      _feedbackTone = tone;
    });
  }

  Future<void> _copyLink(ShareLinkRecord record) async {
    await Clipboard.setData(ClipboardData(text: record.url));
    if (!mounted) return;
    final key = _recordKey(record);
    _copiedTimer?.cancel();
    setState(() => _copiedKey = key);
    _setFeedback('已复制链接到剪贴板', AetherFeedbackTone.success);
    _copiedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted && _copiedKey == key) {
        setState(() => _copiedKey = null);
      }
    });
  }

  Future<void> _openOrPreview(ShareLinkRecord record) async {
    if (record.kind == ShareLinkKind.mindMap &&
        widget.onPreviewMindMapShare != null) {
      Navigator.of(context).pop();
      await widget.onPreviewMindMapShare!(record);
      return;
    }
    final opened = await OnlineFileService.instance.openOnlineFileInBrowser(
      onlineUrl: record.url,
      fileName: record.title,
    );
    if (!mounted || opened) return;
    _setFeedback('无法打开浏览器链接，请复制后手动访问', AetherFeedbackTone.warning);
  }

  Future<void> _confirmAndRevoke(ShareLinkRecord record) async {
    final key = _recordKey(record);
    if (_busyKeys.contains(key)) return;
    final linkedCount = record.uploadedFiles.length;
    final confirmed = await showAetherDialog<bool>(
      context: context,
      width: 380,
      adaptToBottomSheet: true,
      header: const Row(
        children: [
          AetherIcon(AetherIcons.delete, size: 18),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              '撤销分享链接',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      builder: (dialogCtx) {
        final colors = AetherTheme.colorsOf(dialogCtx);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Text(
              linkedCount > 0
                  ? '撤销「${record.title}」后，外部将无法继续访问该链接，并会同步尝试清理 $linkedCount 个关联的临时在线文件。'
                  : '撤销「${record.title}」后，外部将无法继续访问该链接。此操作不可恢复。',
              style: TextStyle(
                fontSize: 13,
                height: 1.5,
                color: colors.onSurfaceVariant,
              ),
            ),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                AetherButton(
                  key: const ValueKey('share_revoke_confirm_cancel'),
                  label: '取消',
                  variant: AetherButtonVariant.text,
                  tone: AetherTone.neutral,
                  size: AetherControlSize.small,
                  onPressed: () => Navigator.of(dialogCtx).pop(false),
                ),
                AetherButton(
                  key: const ValueKey('share_revoke_confirm_ok'),
                  label: '确认撤销',
                  leadingIcon: AetherIcons.delete,
                  variant: AetherButtonVariant.filled,
                  tone: AetherTone.danger,
                  size: AetherControlSize.small,
                  onPressed: () => Navigator.of(dialogCtx).pop(true),
                ),
              ],
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _busyKeys.add(key);
      _feedbackText = null;
    });
    final res = await widget.controller.revokeShareLinkRecord(
      record,
      relayService: widget.relayService,
    );
    if (!mounted) return;
    setState(() => _busyKeys.remove(key));
    _setFeedback(
      res.message,
      res.alreadyGone
          ? AetherFeedbackTone.warning
          : (res.ok
              ? (res.failedFileCount > 0
                  ? AetherFeedbackTone.warning
                  : AetherFeedbackTone.success)
              : AetherFeedbackTone.danger),
    );
  }

  Future<void> _refreshStatuses() async {
    if (_refreshing) return;
    setState(() {
      _refreshing = true;
      _feedbackText = null;
    });
    final summary = await widget.controller.refreshShareLinkStatuses(
      projectId: _scopedProjectId,
      relayService: widget.relayService,
    );
    if (!mounted) return;
    setState(() => _refreshing = false);
    final total = summary.active + summary.gone + summary.failed;
    if (total == 0) {
      _setFeedback('当前没有需要检测的有效链接', AetherFeedbackTone.info);
      return;
    }
    final parts = <String>[
      '检测完成：${summary.active} 个有效',
      if (summary.gone > 0) '${summary.gone} 个已失效',
      if (summary.failed > 0) '${summary.failed} 个检测失败',
    ];
    _setFeedback(
      parts.join('，'),
      summary.failed > 0
          ? AetherFeedbackTone.warning
          : (summary.gone > 0
              ? AetherFeedbackTone.info
              : AetherFeedbackTone.success),
    );
  }

  void _clearInactive() {
    final removed = widget.controller.clearInactiveShareLinkRecords(
      projectId: _scopedProjectId,
    );
    if (removed > 0) {
      _setFeedback('已清理 $removed 条失效记录', AetherFeedbackTone.success);
    } else {
      _setFeedback('当前没有可清理的失效记录', AetherFeedbackTone.info);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final maxListHeight =
        (MediaQuery.sizeOf(context).height * 0.65).clamp(260.0, 520.0);

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final now = DateTime.now();
        final scoped = _scopedRecords();
        final inactiveCount = scoped.where((r) => !r.isActiveAt(now)).length;
        final items = _filteredRecords(scoped, now);

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    AetherSegmentedControl<_ShareLinkFilter>(
                      key: const ValueKey('share_links_filter_segment'),
                      size: AetherControlSize.small,
                      value: _filter,
                      onChanged: (v) => setState(() => _filter = v),
                      segments: const [
                        AetherSegment<_ShareLinkFilter>(
                          value: _ShareLinkFilter.all,
                          label: '全部',
                        ),
                        AetherSegment<_ShareLinkFilter>(
                          value: _ShareLinkFilter.active,
                          label: '有效中',
                        ),
                        AetherSegment<_ShareLinkFilter>(
                          value: _ShareLinkFilter.inactive,
                          label: '已失效',
                        ),
                      ],
                    ),
                    if (widget.initialProjectId != null)
                      AetherButton(
                        key: const ValueKey('share_links_scope_toggle'),
                        label: _scopeCurrentProjectOnly ? '仅当前项目' : '全部项目',
                        leadingIcon: AetherIcons.folder,
                        variant: _scopeCurrentProjectOnly
                            ? AetherButtonVariant.tonal
                            : AetherButtonVariant.text,
                        tone: AetherTone.neutral,
                        size: AetherControlSize.small,
                        onPressed: () => setState(
                          () => _scopeCurrentProjectOnly =
                              !_scopeCurrentProjectOnly,
                        ),
                      ),
                  ],
                ),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    AetherButton(
                      key: const ValueKey('share_links_refresh_btn'),
                      label: _refreshing ? '检测中...' : '刷新状态',
                      leadingIcon: AetherIcons.refresh,
                      variant: AetherButtonVariant.text,
                      tone: AetherTone.neutral,
                      size: AetherControlSize.small,
                      loading: _refreshing,
                      onPressed: _refreshing ? null : _refreshStatuses,
                    ),
                    AetherButton(
                      key: const ValueKey('share_links_clear_inactive_btn'),
                      label: '清理已失效',
                      variant: AetherButtonVariant.text,
                      tone: inactiveCount > 0
                          ? AetherTone.danger
                          : AetherTone.neutral,
                      size: AetherControlSize.small,
                      onPressed: inactiveCount > 0 ? _clearInactive : null,
                    ),
                  ],
                ),
              ],
            ),
            if (_feedbackText != null)
              AetherInlineAlert(
                key: const ValueKey('share_links_feedback_alert'),
                tone: _feedbackTone,
                compact: true,
                message: _feedbackText!,
              ),
            if (items.isEmpty)
              AetherEmptyState(
                illustration: AetherIcon(
                  AetherIcons.link,
                  size: 28,
                  color: colors.onSurfaceVariant,
                ),
                title: scoped.isEmpty ? '暂无已生成的分享链接' : '当前筛选下没有记录',
                description: scoped.isEmpty
                    ? '生成导图分享或文件直链后，会自动汇总在这里便于复制与撤销'
                    : '切换上方筛选条件或范围可查看其他记录',
              )
            else
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxListHeight),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final record = items[index];
                    final key = _recordKey(record);
                    return _ShareLinkRecordCard(
                      key: ValueKey('share_link_card_${record.id}'),
                      record: record,
                      now: now,
                      showProjectName: _scopedProjectId == null &&
                          record.projectName != null &&
                          record.projectName!.trim().isNotEmpty &&
                          record.projectName!.trim() != record.title.trim(),
                      isBusy: _busyKeys.contains(key),
                      isCopied: _copiedKey == key,
                      onCopy: () => unawaited(_copyLink(record)),
                      onOpen: () => unawaited(_openOrPreview(record)),
                      onRevoke: () => unawaited(_confirmAndRevoke(record)),
                      onRemove: () => widget.controller.removeShareLinkRecord(
                        record.id,
                        kind: record.kind,
                      ),
                    );
                  },
                ),
              ),
            Row(
              children: [
                AetherIcon(
                  AetherIcons.info,
                  size: 13,
                  color: colors.onSurfaceVariant.withValues(alpha: 0.78),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '仅本机保存撤销凭证，不会写入导图文件或同步至云端。',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: colors.onSurfaceVariant.withValues(alpha: 0.85),
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _ShareLinkRecordCard extends StatelessWidget {
  const _ShareLinkRecordCard({
    super.key,
    required this.record,
    required this.now,
    required this.showProjectName,
    required this.isBusy,
    required this.isCopied,
    required this.onCopy,
    required this.onOpen,
    required this.onRevoke,
    required this.onRemove,
  });

  final ShareLinkRecord record;
  final DateTime now;
  final bool showProjectName;
  final bool isBusy;
  final bool isCopied;
  final VoidCallback onCopy;
  final VoidCallback onOpen;
  final VoidCallback onRevoke;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final isActive = record.isActiveAt(now);
    final isMindMap = record.kind == ShareLinkKind.mindMap;
    final badgeAccent = isActive
        ? (isMindMap ? colors.primary : colors.success)
        : colors.onSurfaceVariant.withValues(alpha: 0.7);
    final statusLabel = isActive
        ? '有效中'
        : (record.isRevoked
            ? '已撤销'
            : (record.serverGone ? '已失效' : '已过期'));
    final canRevoke = isActive &&
        record.deleteToken != null &&
        record.deleteToken!.trim().isNotEmpty;

    final totalSeconds = record.expiresAt.difference(record.createdAt).inSeconds;
    final remSeconds = record.expiresAt.difference(now).inSeconds;
    final lifeRatio =
        totalSeconds > 0 ? (remSeconds / totalSeconds).clamp(0.02, 1.0) : 0.0;

    return Opacity(
      opacity: isActive ? 1.0 : 0.78,
      child: AetherCard(
        variant: AetherCardVariant.filled,
        compact: true,
        magneticHover: false,
        elevateOnHover: false,
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: badgeAccent.withValues(alpha: isActive ? 0.13 : 0.08),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: AetherIcon(
                    isMindMap
                        ? AetherIcons.accountTree
                        : AetherIcons.description,
                    size: 16,
                    color: badgeAccent,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              record.title,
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
                          AetherTag(
                            label: isMindMap ? '导图' : '文件',
                            outlined: true,
                            size: AetherControlSize.small,
                          ),
                        ],
                      ),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (showProjectName)
                            AetherTag(
                              label: record.projectName!,
                              leadingIcon: AetherIcons.folder,
                              outlined: true,
                              size: AetherControlSize.small,
                            ),
                          if (record.sizeBytes > 0)
                            AetherKbd(_formatBytes(record.sizeBytes), small: true),
                          if (record.uploadedFiles.isNotEmpty)
                            AetherTag(
                              label: '${record.uploadedFiles.length} 个在线文件',
                              leadingIcon: AetherIcons.description,
                              tone: AetherTone.primary,
                              size: AetherControlSize.small,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                AetherTag(
                  label: statusLabel,
                  dot: isActive,
                  tone: isActive ? AetherTone.success : AetherTone.neutral,
                  size: AetherControlSize.small,
                ),
              ],
            ),
            if (isActive && totalSeconds > 0)
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: AetherProgressBar(
                      value: lifeRatio,
                      height: 4,
                      showStopIndicator: false,
                      tone: lifeRatio < 0.2
                          ? AetherTone.warning
                          : AetherTone.success,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      record.formatRemaining(now),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontFeatures: _tabular,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: colors.surfaceContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  AetherIcon(
                    AetherIcons.link,
                    size: 13,
                    color: colors.onSurfaceVariant.withValues(alpha: 0.78),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      record.url,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontFamilyFallback: const [
                          'Consolas',
                          'Cascadia Mono',
                          'MiSans',
                        ],
                        fontSize: 11.5,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(
                  '创建 ${_formatDateTimeShort(record.createdAt)} · 到期 ${_formatDateTimeShort(record.expiresAt)}',
                  style: TextStyle(
                    fontSize: 11,
                    fontFeatures: _tabular,
                    color: colors.onSurfaceVariant.withValues(alpha: 0.85),
                  ),
                ),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    AetherButton(
                      key: ValueKey('share_link_copy_${record.id}'),
                      label: isCopied ? '已复制' : '复制',
                      leadingIcon:
                          isCopied ? AetherIcons.check : AetherIcons.contentCopy,
                      variant: isActive
                          ? AetherButtonVariant.tonal
                          : AetherButtonVariant.text,
                      tone: isCopied ? AetherTone.success : AetherTone.neutral,
                      size: AetherControlSize.small,
                      onPressed: isBusy ? null : onCopy,
                    ),
                    if (isActive)
                      AetherButton(
                        key: ValueKey('share_link_open_${record.id}'),
                        label: isMindMap ? '预览' : '打开',
                        leadingIcon: AetherIcons.openInNew,
                        variant: AetherButtonVariant.text,
                        tone: AetherTone.primary,
                        size: AetherControlSize.small,
                        onPressed: isBusy ? null : onOpen,
                      ),
                    if (canRevoke)
                      AetherButton(
                        key: ValueKey('share_link_revoke_${record.id}'),
                        label: isBusy ? '撤销中' : '撤销',
                        leadingIcon: AetherIcons.delete,
                        variant: AetherButtonVariant.text,
                        tone: AetherTone.danger,
                        size: AetherControlSize.small,
                        loading: isBusy,
                        onPressed: isBusy ? null : onRevoke,
                      ),
                    if (!isActive)
                      AetherButton(
                        key: ValueKey('share_link_remove_${record.id}'),
                        label: '移除',
                        leadingIcon: AetherIcons.close,
                        variant: AetherButtonVariant.text,
                        tone: AetherTone.neutral,
                        size: AetherControlSize.small,
                        onPressed: isBusy ? null : onRemove,
                      ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
