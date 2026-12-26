import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/markdown_node_content.dart';
import '../models/mind_node.dart';
import '../services/app_release_update_service.dart';
import '../services/attachment_service.dart';
import 'exmind_brand_mark.dart';

/// 统一在 Markdown 预览中打开外部链接（复用平台附件服务，无 Toast 宿主时安全降级）。
Future<void> openMarkdownExternalLink(BuildContext context, String url) async {
  final trimmed = url.trim();
  if (trimmed.isEmpty) return;
  final res = await AttachmentService.instance.openAttachment(
    AttachmentRef(
      id: 'md_link',
      name: trimmed,
      webFallbackUrl: trimmed,
    ),
  );
  if (!res.ok && res.message != null && context.mounted) {
    try {
      AetherToastManager.of(context).show(
        res.message!,
        tone: AetherFeedbackTone.warning,
      );
    } catch (_) {
      // 允许无 AetherOverlayHost 的单测环境安全忽略提示
    }
  }
}

/// 弹出「发现 ExMind 新版本」更新弹窗（支持换行防溢出与完整 Markdown 更新日志渲染）。
Future<void> showAppReleaseUpdateDialog(
  BuildContext context, {
  required AppReleaseUpdateService updater,
  Future<void> Function()? beforeInstall,
}) {
  return showAetherDialog<void>(
    context: context,
    width: 520,
    adaptToBottomSheet: true,
    header: const Row(
      children: [
        ExMindBrandMark(size: 22),
        SizedBox(width: 8),
        Expanded(
          child: Text(
            '发现 ExMind 新版本',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    ),
    builder: (dialogCtx) => AppReleaseUpdateDialogBody(
      updater: updater,
      beforeInstall: beforeInstall,
      onClose: () => Navigator.of(dialogCtx).pop(),
    ),
  );
}

/// 「发现 ExMind 新版本」弹窗内容体（独立可复用组件，便于单测与截图校验）。
class AppReleaseUpdateDialogBody extends StatelessWidget {
  const AppReleaseUpdateDialogBody({
    super.key,
    required this.updater,
    this.beforeInstall,
    required this.onClose,
  });

  final AppReleaseUpdateService updater;
  final Future<void> Function()? beforeInstall;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: updater,
      builder: (ctx, _) {
        final colors = AetherTheme.colorsOf(ctx);
        final release = updater.availableRelease;
        final asset = release?.matchedAsset;
        final pct = (updater.downloadProgress * 100).round();
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Wrap(
              key: const ValueKey('update_dialog_version_wrap'),
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                AetherTag(
                  label: updater.currentVersion.displayLabel,
                  tone: AetherTone.neutral,
                  size: AetherControlSize.small,
                ),
                Text(
                  '→',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                AetherTag(
                  label: release?.displayLabel ?? '最新版',
                  tone: release?.isPrerelease == true
                      ? AetherTone.warning
                      : AetherTone.primary,
                  size: AetherControlSize.small,
                  outlined: false,
                ),
                if (release?.isPrerelease == true)
                  const AetherTag(
                    label: '测试版 Beta',
                    tone: AetherTone.warning,
                    size: AetherControlSize.small,
                  ),
                if (asset != null && asset.sizeBytes > 0)
                  AetherTag(
                    label: AppReleaseUpdateService.formatBytes(asset.sizeBytes),
                    tone: AetherTone.neutral,
                    outlined: true,
                    size: AetherControlSize.small,
                  ),
              ],
            ),
            if (release?.isPrerelease == true)
              const AetherInlineAlert(
                compact: true,
                tone: AetherFeedbackTone.warning,
                message:
                    '此更新来自测试版（Beta）通道，可能包含尚在验证的不稳定改动；后续切回正式版通道后不支持自动降级，需等待不低于当前版本的正式版发布。',
              ),
            if (release != null && release.notes.isNotEmpty)
              Container(
                key: const ValueKey('update_dialog_release_notes'),
                width: double.infinity,
                constraints: const BoxConstraints(maxHeight: 260),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: colors.scheme.outlineVariant.withValues(alpha: 0.45),
                  ),
                ),
                child: SingleChildScrollView(
                  child: MarkdownNodeContent(
                    source: release.notes,
                    baseStyle: TextStyle(
                      fontSize: 12.5,
                      height: 1.5,
                      color: colors.onSurface,
                    ),
                    accentColor: colors.primary,
                    selectable: true,
                    onTapLink: (url) =>
                        unawaited(openMarkdownExternalLink(ctx, url)),
                  ),
                ),
              ),
            if (asset != null)
              Text(
                '适配安装包：${asset.name}',
                style: TextStyle(
                  fontSize: 11.5,
                  color: colors.onSurfaceVariant,
                ),
              ),
            if (updater.isDownloading) ...[
              AetherProgressBar(
                value: updater.totalBytes > 0 ? updater.downloadProgress : null,
              ),
              Text(
                updater.phase == AppUpdatePhase.verifying
                    ? (updater.statusMessage ?? '正在校验安装包完整性...')
                    : '已下载 ${AppReleaseUpdateService.formatBytes(updater.downloadedBytes)}'
                        '${updater.totalBytes > 0 ? ' / ${AppReleaseUpdateService.formatBytes(updater.totalBytes)} ($pct%)' : ''}',
                style: TextStyle(
                  fontSize: 12,
                  color: colors.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ] else if (updater.lastError != null)
              Text(
                updater.lastError!,
                style: TextStyle(fontSize: 12, color: colors.error),
              )
            else if (updater.statusMessage != null)
              Text(
                updater.statusMessage!,
                style: TextStyle(
                  fontSize: 12,
                  color: colors.onSurfaceVariant,
                ),
              ),
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  AetherButton(
                    label: 'GitHub 发布页',
                    variant: AetherButtonVariant.text,
                    tone: AetherTone.neutral,
                    size: AetherControlSize.small,
                    onPressed: () => unawaited(updater.openReleasePage()),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (updater.isDownloading)
                        AetherButton(
                          label: '取消下载',
                          variant: AetherButtonVariant.outlined,
                          tone: AetherTone.neutral,
                          size: AetherControlSize.small,
                          onPressed: updater.cancelDownload,
                        )
                      else ...[
                        AetherButton(
                          label: '稍后再说',
                          variant: AetherButtonVariant.tonal,
                          tone: AetherTone.neutral,
                          size: AetherControlSize.small,
                          onPressed: onClose,
                        ),
                        if (asset != null)
                          AetherButton(
                            label: updater.isInstalling
                                ? '正在应用...'
                                : (updater.isReadyToInstall
                                    ? (updater.isWindows ? '立即重启安装' : '立即安装 APK')
                                    : (updater.isWindows
                                        ? '下载并自动更新'
                                        : '下载并安装')),
                            leadingIcon: AetherIcons.download,
                            variant: AetherButtonVariant.filled,
                            size: AetherControlSize.small,
                            onPressed: updater.isInstalling
                                ? null
                                : () async {
                                    final res =
                                        await updater.downloadAndInstall(
                                      beforeInstall: beforeInstall,
                                    );
                                    if (!ctx.mounted) return;
                                    if (!res.started) {
                                      try {
                                        AetherToastManager.of(ctx).show(
                                          res.message,
                                          tone: AetherFeedbackTone.warning,
                                        );
                                      } catch (_) {
                                        // 允许无 AetherOverlayHost 的单测环境安全忽略提示
                                      }
                                    }
                                  },
                          ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
