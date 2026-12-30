import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/mind_map_project.dart';
import '../models/mind_node.dart';
import '../services/share_relay_service.dart';

/// 弹出「生成在线分享链接」弹窗：选择有效期、自动脱敏上传、复制链接与随时撤销。
Future<void> showShareProjectDialog(
  BuildContext context, {
  required MindMapProject project,
  ShareRelayService? service,
  Future<Uint8List?> Function(MindNode node)? resolveOnlineFileBytes,
  ValueChanged<CreatedShareResult>? onShareCreated,
  ValueChanged<String>? onShareRevoked,
  int existingShareCount = 0,
  VoidCallback? onOpenShareLinksManager,
}) {
  return showAetherDialog<void>(
    context: context,
    width: 460,
    adaptToBottomSheet: true,
    header: const Row(
      children: [
        AetherIcon(AetherIcons.link, size: 18),
        SizedBox(width: 8),
        Expanded(
          child: Text(
            '生成在线分享链接',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    ),
    builder: (_) => _ShareProjectDialogBody(
      project: project,
      service: service ?? ShareRelayService(),
      resolveOnlineFileBytes: resolveOnlineFileBytes,
      onShareCreated: onShareCreated,
      onShareRevoked: onShareRevoked,
      existingShareCount: existingShareCount,
      onOpenShareLinksManager: onOpenShareLinksManager,
    ),
  );
}

/// 弹出「打开分享链接」弹窗：支持粘贴完整 URL 或分享 ID，拉取成功后返回只读预览快照。
Future<FetchedShareResult?> showOpenSharedLinkDialog(
  BuildContext context, {
  ShareRelayService? service,
}) {
  return showAetherDialog<FetchedShareResult>(
    context: context,
    width: 440,
    adaptToBottomSheet: true,
    header: const Row(
      children: [
        AetherIcon(AetherIcons.openInNew, size: 18),
        SizedBox(width: 8),
        Expanded(
          child: Text(
            '打开分享链接',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    ),
    builder: (_) => _OpenSharedLinkDialogBody(
      service: service ?? ShareRelayService(),
    ),
  );
}

String _formatExpiry(DateTime value) {
  final local = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}';
}

class _ShareProjectDialogBody extends StatefulWidget {
  const _ShareProjectDialogBody({
    required this.project,
    required this.service,
    this.resolveOnlineFileBytes,
    this.onShareCreated,
    this.onShareRevoked,
    this.existingShareCount = 0,
    this.onOpenShareLinksManager,
  });

  final MindMapProject project;
  final ShareRelayService service;
  final Future<Uint8List?> Function(MindNode node)? resolveOnlineFileBytes;
  final ValueChanged<CreatedShareResult>? onShareCreated;
  final ValueChanged<String>? onShareRevoked;
  final int existingShareCount;
  final VoidCallback? onOpenShareLinksManager;

  @override
  State<_ShareProjectDialogBody> createState() =>
      _ShareProjectDialogBodyState();
}

class _ShareProjectDialogBodyState extends State<_ShareProjectDialogBody> {
  final TextEditingController _urlController = TextEditingController();
  Timer? _copiedTimer;

  int _ttlHours = 72;
  int _sessionCreatedDelta = 0;
  bool _creating = false;
  bool _revoking = false;
  bool _copied = false;
  bool _revoked = false;
  String? _uploadProgressText;
  CreatedShareResult? _created;
  String? _error;

  int _countOnlineViewableFiles() {
    var count = 0;
    for (final sheet in widget.project.resolvedSheets) {
      for (final node in sheet.nodes.values) {
        if (node.kind == NodeKind.file &&
            node.payload?.onlineViewable == true) {
          count++;
        }
      }
    }
    return count;
  }

  @override
  void dispose() {
    _copiedTimer?.cancel();
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _createShare() async {
    if (_creating) return;
    setState(() {
      _creating = true;
      _error = null;
      _revoked = false;
      _uploadProgressText = null;
    });
    try {
      final onlineCount = _countOnlineViewableFiles();
      final result = (onlineCount > 0 && widget.resolveOnlineFileBytes != null)
          ? await widget.service.createShareWithOnlineFiles(
              widget.project,
              resolveFileBytes: widget.resolveOnlineFileBytes!,
              ttlHours: _ttlHours,
              onFileProgress: (done, total, fileName) {
                if (!mounted) return;
                setState(() {
                  _uploadProgressText = '正在上传在线文件 $done/$total：$fileName';
                });
              },
            )
          : await widget.service.createShare(
              widget.project,
              ttlHours: _ttlHours,
            );
      if (!mounted) return;
      widget.onShareCreated?.call(result);
      _urlController.text = result.shareUrl;
      setState(() {
        _creating = false;
        _uploadProgressText = null;
        _created = result;
        _sessionCreatedDelta++;
        _copied = false;
      });
    } on ShareRelayException catch (e) {
      if (!mounted) return;
      setState(() {
        _creating = false;
        _uploadProgressText = null;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _creating = false;
        _uploadProgressText = null;
        _error = '生成分享链接失败，请稍后重试';
      });
    }
  }

  Future<void> _copyUrl() async {
    final url = _created?.shareUrl;
    if (url == null || url.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    _copiedTimer?.cancel();
    setState(() => _copied = true);
    _copiedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() => _copied = false);
      }
    });
  }

  Future<void> _revokeShare() async {
    final created = _created;
    if (created == null || _revoking) return;
    setState(() {
      _revoking = true;
      _error = null;
    });
    try {
      await widget.service.revokeShare(
        shareId: created.shareId,
        deleteToken: created.deleteToken,
      );
      for (final file in created.uploadedFiles) {
        try {
          await widget.service.revokeShareFile(
            fileId: file.fileId,
            deleteToken: file.deleteToken,
          );
        } catch (_) {}
      }
      if (!mounted) return;
      widget.onShareRevoked?.call(created.shareId);
      _copiedTimer?.cancel();
      _urlController.clear();
      setState(() {
        _revoking = false;
        _created = null;
        _sessionCreatedDelta =
            _sessionCreatedDelta > 0 ? _sessionCreatedDelta - 1 : 0;
        _copied = false;
        _revoked = true;
      });
    } on ShareRelayException catch (e) {
      if (!mounted) return;
      setState(() {
        _revoking = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _revoking = false;
        _error = '撤销分享失败，请稍后重试';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final created = _created;
    final busy = _creating || _revoking;

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          Row(
            children: [
              Expanded(
                flex: 2,
                child: Text(
                  widget.project.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  '${widget.project.nodes.length} 个节点',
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
          const AetherInlineAlert(
            tone: AetherFeedbackTone.info,
            compact: true,
            message: '自动脱敏本机磁盘路径与本地目录，保留导图结构、备注与缩略图；到期后服务器自动删除。',
          ),
          if (_countOnlineViewableFiles() > 0 && created == null)
            AetherInlineAlert(
              tone: AetherFeedbackTone.info,
              compact: true,
              message:
                  '包含 ${_countOnlineViewableFiles()} 个已标记可在线查看的文件节点，创建分享时将一并临时上传（随分享同步过期与撤销）。',
            ),
          if (_uploadProgressText != null)
            Text(
              _uploadProgressText!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: colors.onSurfaceVariant,
              ),
            ),
          if (created == null) ...[
            if (_revoked)
              const AetherInlineAlert(
                tone: AetherFeedbackTone.success,
                compact: true,
                message: '已撤销之前的分享链接，外部已无法继续访问。',
              ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                Text(
                  '链接有效期',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                AetherSegmentedControl<int>(
                  size: AetherControlSize.small,
                  value: _ttlHours,
                  onChanged:
                      busy ? null : (v) => setState(() => _ttlHours = v),
                  segments: const [
                    AetherSegment<int>(value: 24, label: '24 小时'),
                    AetherSegment<int>(value: 72, label: '3 天'),
                    AetherSegment<int>(value: 168, label: '7 天'),
                  ],
                ),
              ],
            ),
            if (_error != null)
              AetherInlineAlert(
                tone: AetherFeedbackTone.danger,
                compact: true,
                message: _error!,
              ),
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                AetherButton(
                  label: '取消',
                  variant: AetherButtonVariant.text,
                  tone: AetherTone.neutral,
                  size: AetherControlSize.small,
                  onPressed: busy ? null : () => Navigator.of(context).pop(),
                ),
                AetherButton(
                  key: const ValueKey('share_create_btn'),
                  label: _creating ? '正在生成...' : '生成分享链接',
                  leadingIcon: AetherIcons.link,
                  variant: AetherButtonVariant.filled,
                  size: AetherControlSize.small,
                  loading: _creating,
                  onPressed: busy ? null : _createShare,
                ),
              ],
            ),
          ] else ...[
            AetherInlineAlert(
              tone: AetherFeedbackTone.success,
              compact: true,
              message: created.uploadedFiles.isNotEmpty
                  ? '链接已生成（已随分享上传 ${created.uploadedFiles.length} 个在线文件），有效期至 ${_formatExpiry(created.expiresAt)}'
                  : '链接已生成，有效期至 ${_formatExpiry(created.expiresAt)}',
            ),
            if (created.skippedOnlineFileNames.isNotEmpty)
              AetherInlineAlert(
                tone: AetherFeedbackTone.warning,
                compact: true,
                message:
                    '以下文件未能随分享上传（可能缺失或超过 15 MB）：${created.skippedOnlineFileNames.join('、')}',
              ),
            AetherTextField(
              key: const ValueKey('share_url_field'),
              controller: _urlController,
              label: '临时分享链接',
              readOnly: true,
              monospace: true,
              size: AetherControlSize.small,
              textInputAction: TextInputAction.done,
              clearOnEscape: false,
            ),
            if (_error != null)
              AetherInlineAlert(
                tone: AetherFeedbackTone.danger,
                compact: true,
                message: _error!,
              ),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                AetherButton(
                  key: const ValueKey('share_revoke_btn'),
                  label: _revoking ? '正在撤销...' : '撤销分享',
                  leadingIcon: AetherIcons.delete,
                  variant: AetherButtonVariant.text,
                  tone: AetherTone.danger,
                  size: AetherControlSize.small,
                  loading: _revoking,
                  onPressed: busy ? null : _revokeShare,
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    AetherButton(
                      label: '完成',
                      variant: AetherButtonVariant.text,
                      tone: AetherTone.neutral,
                      size: AetherControlSize.small,
                      onPressed:
                          busy ? null : () => Navigator.of(context).pop(),
                    ),
                    AetherButton(
                      key: const ValueKey('share_copy_btn'),
                      label: _copied ? '已复制' : '复制链接',
                      leadingIcon:
                          _copied ? AetherIcons.check : AetherIcons.contentCopy,
                      variant: AetherButtonVariant.filled,
                      size: AetherControlSize.small,
                      onPressed: busy ? null : _copyUrl,
                    ),
                  ],
                ),
              ],
            ),
          ],
          if (widget.onOpenShareLinksManager != null) ...[
            const AetherDivider(thickness: 0.6),
            Align(
              alignment: Alignment.centerLeft,
              child: Builder(
                builder: (ctx) {
                  final total =
                      widget.existingShareCount + _sessionCreatedDelta;
                  return AetherButton(
                    key: const ValueKey('share_open_manager_btn'),
                    label: total > 0 ? '管理已生成链接 ($total)' : '管理已生成链接',
                    leadingIcon: AetherIcons.history,
                    variant: AetherButtonVariant.text,
                    tone: AetherTone.neutral,
                    size: AetherControlSize.small,
                    onPressed: busy
                        ? null
                        : () {
                            Navigator.of(ctx).pop();
                            widget.onOpenShareLinksManager!();
                          },
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _OpenSharedLinkDialogBody extends StatefulWidget {
  const _OpenSharedLinkDialogBody({required this.service});

  final ShareRelayService service;

  @override
  State<_OpenSharedLinkDialogBody> createState() =>
      _OpenSharedLinkDialogBodyState();
}

class _OpenSharedLinkDialogBodyState extends State<_OpenSharedLinkDialogBody> {
  final TextEditingController _inputController = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_loading) return;
    final raw = _inputController.text.trim();
    if (ShareRelayService.parseShareIdFromInput(raw) == null) {
      setState(() {
        _error = '请输入有效的分享链接或分享 ID';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.service.fetchShare(raw);
      if (!mounted) return;
      Navigator.of(context).pop(result);
    } on ShareRelayException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '打开分享链接失败，请稍后重试';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          Text(
            '粘贴 ExMind 临时分享链接或分享 ID，打开后可只读预览或另存为本地导图，不会覆盖已有项目。',
            style: TextStyle(
              fontSize: 12.5,
              height: 1.45,
              color: colors.onSurfaceVariant,
            ),
          ),
          AetherTextField(
            key: const ValueKey('open_share_input'),
            controller: _inputController,
            autofocus: true,
            label: '分享链接或 ID',
            hintText: 'https://exmind.hljup.cn/?share=...',
            size: AetherControlSize.small,
            textInputAction: TextInputAction.done,
            enabled: !_loading,
            clearOnEscape: false,
            onSubmitted: (_) => unawaited(_submit()),
          ),
          if (_error != null)
            AetherInlineAlert(
              tone: AetherFeedbackTone.danger,
              compact: true,
              message: _error!,
            ),
          Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              AetherButton(
                label: '取消',
                variant: AetherButtonVariant.text,
                tone: AetherTone.neutral,
                size: AetherControlSize.small,
                onPressed: _loading ? null : () => Navigator.of(context).pop(),
              ),
              AetherButton(
                key: const ValueKey('open_share_submit_btn'),
                label: _loading ? '正在打开...' : '打开分享',
                variant: AetherButtonVariant.filled,
                size: AetherControlSize.small,
                loading: _loading,
                onPressed: _loading ? null : _submit,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
