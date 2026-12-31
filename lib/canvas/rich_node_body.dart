import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/mind_ink_stroke.dart';
import '../models/mind_node.dart';
import 'stylus_state.dart';
import 'ink_layer_painter.dart';
import '../ui/exmind_glyphs.dart';
import '../services/media_preview_service.dart';
import '../services/thumbnail_service.dart';
import '../theme/contrast_colors.dart';
import '../ui/exmind_tooltip.dart';
import '../ui/internal_link_navigator.dart';
import 'local_image_provider.dart';
import 'markdown_node_content.dart';

final Expando<bool> _handledImageLoadErrors = Expando<bool>();

void _invalidateLocalFileOnImageError(String? localPath, Object error) {
  if (localPath == null || localPath.trim().isEmpty) return;
  try {
    if (_handledImageLoadErrors[error] == true) return;
    _handledImageLoadErrors[error] = true;
  } catch (_) {
    // 非引用类型错误对象无法作为 Expando 键，退化为直接异步失效一次。
  }
  Future<void>.microtask(() => invalidateLocalFileExists(localPath));
}

bool _isMarkdownFile(String fileName, String? mimeType) {
  if (mimeType?.toLowerCase() == 'text/markdown') return true;
  final lower = fileName.trim().toLowerCase();
  return lower.endsWith('.md') || lower.endsWith('.markdown');
}

/// 各类富内容节点对应的语义图标。
AetherIconName iconForNodeKind(NodeKind kind) {
  return switch (kind) {
    NodeKind.topic => AetherIcons.article,
    NodeKind.image => AetherIcons.image,
    NodeKind.file => AetherIcons.attachFile,
    NodeKind.checklist => AetherIcons.taskAlt,
    NodeKind.code => AetherIcons.code,
    NodeKind.link => AetherIcons.link,
    NodeKind.metric => AetherIcons.monitoring,
    NodeKind.callout => AetherIcons.info,
  };
}

/// 富内容节点「收起收纳态」单行紧凑展示：
/// 收起时不触发图片解码与 PDF/PPTX 渲染，极致节省画布空间与内存开销。
class RichNodeCollapsedRow extends StatelessWidget {
  const RichNodeCollapsedRow({
    super.key,
    required this.node,
    required this.accentColor,
    required this.textColor,
    required this.isInverted,
    required this.onToggleContentCollapsed,
  });

  final MindNode node;
  final Color accentColor;
  final Color textColor;
  final bool isInverted;
  final VoidCallback onToggleContentCollapsed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final badgeSurface = isDark ? const Color(0xFF1A2230) : scheme.surface;
    final payload = node.payload;
    String chipLabel;
    ({Color fg, Color bg, Color effectiveBg})? chipTone;
    if (node.kind == NodeKind.file) {
      final fileName = payload?.fileRef?.name ?? node.title;
      final badge = describeFileType(fileName, payload?.fileRef?.mimeType);
      chipLabel = badge.shortLabel;
      chipTone = ExMindContrast.fileTypeBadge(badge, surface: badgeSurface);
    } else if (node.kind == NodeKind.image) {
      chipLabel = '图片';
      chipTone = ExMindContrast.tintedPill(
        accent: accentColor,
        surface: badgeSurface,
      );
    } else {
      chipLabel = node.kind.label;
      chipTone = ExMindContrast.tintedPill(
        accent: accentColor,
        surface: badgeSurface,
      );
    }

    final fg = isInverted ? textColor : scheme.onSurface;
    final mutedFg =
        isInverted ? textColor.withValues(alpha: 0.78) : scheme.onSurfaceVariant;

    return Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
          decoration: BoxDecoration(
            color: isInverted
                ? textColor.withValues(alpha: 0.14)
                : chipTone.bg,
            borderRadius: BorderRadius.circular(5),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AetherIcon(
                iconForNodeKind(node.kind),
                size: 12,
                color: isInverted ? textColor : chipTone.fg,
              ),
              const SizedBox(width: 3),
              Text(
                chipLabel,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: isInverted ? textColor : chipTone.fg,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            node.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: fg,
              decoration: node.isDone ? TextDecoration.lineThrough : null,
            ),
          ),
        ),
        const SizedBox(width: 4),
        ExMindTooltip(
          message: '展开节点内容 (Alt+E)',
          child: InkWell(
            key: ValueKey('toggle_content_collapse_${node.id}'),
            onTap: onToggleContentCollapsed,
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: AetherIcon(
                AetherIcons.expandMore,
                size: 15,
                color: mutedFg,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 独立图片节点内容区（异步限分辨率解码 + 加载骨架 + 丢失自愈 + 居中灯箱 + 一键收起收纳）。
class ImageNodeBody extends StatelessWidget {
  const ImageNodeBody({
    super.key,
    required this.node,
    required this.accentColor,
    required this.textColor,
    required this.isInverted,
    required this.onToggleContentCollapsed,
    required this.onOpenLightbox,
    this.onTapPreview,
    required this.onRelocateMedia,
  });

  final MindNode node;
  final Color accentColor;
  final Color textColor;
  final bool isInverted;
  final VoidCallback onToggleContentCollapsed;
  final VoidCallback onOpenLightbox;
  final VoidCallback? onTapPreview;
  final VoidCallback onRelocateMedia;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final payload = node.payload;
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    final displayW = (payload?.displayWidth ?? 248.0).clamp(140.0, 880.0);
    // 将解码缓存宽度按粗档位量化（640 / 1280 / 1920），避免缩放时每像素变更 cacheWidth 引发反复重载与闪烁
    final rawTargetPx = displayW * dpr;
    final int cacheW = rawTargetPx <= 560
        ? 640
        : (rawTargetPx <= 1120 ? 1280 : 1920);

    final localPath = payload?.effectiveImageLocalPath;
    final webUrl = payload?.imageWebUrl?.trim();
    final hasWebUrl = webUrl != null && webUrl.isNotEmpty;
    final cachedThumb = ThumbnailService.instance.resolveFromPayloadSync(payload);

    final fg = isInverted ? textColor : scheme.onSurface;
    final mutedFg =
        isInverted ? textColor.withValues(alpha: 0.78) : scheme.onSurfaceVariant;
    final stageBg = isDark
        ? Colors.black.withValues(alpha: 0.24)
        : scheme.onSurface.withValues(alpha: 0.04);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 26,
          child: Row(
            children: [
              AetherIcon(
                AetherIcons.image,
                size: 13.5,
                color: isInverted ? textColor : accentColor,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  node.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: fg,
                    decoration: node.isDone ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
              _MiniNodeActionBtn(
                tooltip: '放大查看',
                icon: AetherIcons.fullscreen,
                color: mutedFg,
                onTap: onOpenLightbox,
              ),
              _MiniNodeActionBtn(
                key: ValueKey('toggle_content_collapse_${node.id}'),
                tooltip: '收起收纳 (Alt+E)',
                icon: AetherIcons.expandLess,
                color: mutedFg,
                onTap: onToggleContentCollapsed,
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Container(
              color: stageBg,
              child: ValueListenableBuilder<bool?>(
                valueListenable: watchLocalFileExists(localPath),
                builder: (context, localExists, _) {
                  final isProbingLocal =
                      localPath != null &&
                      localPath.trim().isNotEmpty &&
                      localExists == null;
                  if (isProbingLocal) {
                    if (cachedThumb != null) {
                      return Image(
                        image: cachedThumb.memoryImage,
                        fit: BoxFit.contain,
                        gaplessPlayback: true,
                        filterQuality: FilterQuality.medium,
                      );
                    }
                    return Center(
                      child: AetherIcon(
                        AetherIcons.image,
                        size: 20,
                        color: mutedFg.withValues(alpha: 0.45),
                      ),
                    );
                  }

                  final hasLocal = localPath != null && localExists == true;
                  final isShowingThumbOnly =
                      !hasLocal && !hasWebUrl && cachedThumb != null;
                  final ImageProvider<Object>? provider = hasLocal
                      ? createLocalFileImageProvider(
                          localPath,
                          cacheWidth: cacheW,
                        )
                      : (hasWebUrl
                            ? ResizeImage(
                                NetworkImage(webUrl),
                                width: cacheW,
                                allowUpscaling: false,
                              )
                            : cachedThumb?.memoryImage);

                  if (provider == null) {
                    return _MissingMediaBox(
                      label: localPath == null
                          ? '未绑定图片路径'
                          : (MediaPreviewService.instance.supportsLocalMedia
                                ? '图片已移动或不存在'
                                : '暂无云端缩略图（点右侧重选或桌面端同步）'),
                      fg: mutedFg,
                      accentColor: accentColor,
                      onRelocate: onRelocateMedia,
                    );
                  }

                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onTapPreview,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Image(
                          image: provider,
                          fit: BoxFit.contain,
                          gaplessPlayback: true,
                          filterQuality: FilterQuality.medium,
                          frameBuilder: (ctx, child, frame, wasSync) {
                            if (wasSync || frame != null) return child;
                            if (cachedThumb != null && !isShowingThumbOnly) {
                              return Image(
                                image: cachedThumb.memoryImage,
                                fit: BoxFit.contain,
                                gaplessPlayback: true,
                                filterQuality: FilterQuality.medium,
                              );
                            }
                            return Center(
                              child: AetherIcon(
                                AetherIcons.image,
                                size: 20,
                                color: mutedFg.withValues(alpha: 0.45),
                              ),
                            );
                          },
                          errorBuilder: (_, error, _) {
                            if (hasLocal) {
                              _invalidateLocalFileOnImageError(
                                localPath,
                                error,
                              );
                            }
                            if (cachedThumb != null && !isShowingThumbOnly) {
                              return Image(
                                image: cachedThumb.memoryImage,
                                fit: BoxFit.contain,
                                gaplessPlayback: true,
                                filterQuality: FilterQuality.medium,
                              );
                            }
                            return _MissingMediaBox(
                              label: '图片加载失败',
                              fg: mutedFg,
                              accentColor: accentColor,
                              onRelocate: onRelocateMedia,
                            );
                          },
                        ),
                        if (isShowingThumbOnly)
                          Positioned(
                            right: 6,
                            bottom: 6,
                            child: _ThumbnailBadgePill(isDark: isDark),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 独立文件节点内容区：支持「文件类型 + 文件名卡片」与「文件内容直接预览」两种形态自由切换，且支持一键收起收纳。
class FileNodeBody extends StatelessWidget {
  const FileNodeBody({
    super.key,
    required this.node,
    required this.accentColor,
    required this.textColor,
    required this.isInverted,
    required this.onToggleContentCollapsed,
    required this.onToggleDisplayMode,
    this.onOpenPdfPip,
    this.stylusController,
    this.pdfPageStrokes = const <MindInkStroke>[],
    this.onAddPdfStroke,
    this.onErasePdfStrokes,
    required this.onChangePage,
    required this.onOpenFile,
    required this.onOpenLightbox,
    this.onTapPreview,
    required this.onRelocateMedia,
    this.onResolveOnlineFileBytes,
    this.allowOfficeAutomation = true,
  });

  final VoidCallback? onOpenPdfPip;
  final StylusController? stylusController;
  final List<MindInkStroke> pdfPageStrokes;
  final ValueChanged<MindInkStroke>? onAddPdfStroke;
  final ValueChanged<List<String>>? onErasePdfStrokes;
  final MindNode node;
  final Color accentColor;
  final Color textColor;
  final bool isInverted;
  final VoidCallback onToggleContentCollapsed;
  final ValueChanged<FileNodeDisplayMode> onToggleDisplayMode;
  final void Function(int page, {int? pageCount, double? aspectRatio})
      onChangePage;
  final VoidCallback onOpenFile;
  final VoidCallback onOpenLightbox;
  final VoidCallback? onTapPreview;
  final VoidCallback onRelocateMedia;
  final Future<Uint8List?> Function(MindNode node)? onResolveOnlineFileBytes;
  final bool allowOfficeAutomation;

  @override
  Widget build(BuildContext context) {
    final payload = node.payload;
    final mode = payload?.fileDisplayMode ?? FileNodeDisplayMode.badgeCard;
    if (mode == FileNodeDisplayMode.badgeCard) {
      return _FileBadgeCardView(
        node: node,
        accentColor: accentColor,
        textColor: textColor,
        isInverted: isInverted,
        onToggleContentCollapsed: onToggleContentCollapsed,
        onSwitchToPreview: () =>
            onToggleDisplayMode(FileNodeDisplayMode.inlinePreview),
        onOpenFile: onOpenFile,
        onRelocateMedia: onRelocateMedia,
      );
    }
    return _FileInlinePreviewView(
      onOpenPdfPip: onOpenPdfPip,
      stylusController: stylusController,
      pdfPageStrokes: pdfPageStrokes,
      onAddPdfStroke: onAddPdfStroke,
      onErasePdfStrokes: onErasePdfStrokes,
      node: node,
      accentColor: accentColor,
      textColor: textColor,
      isInverted: isInverted,
      onToggleContentCollapsed: onToggleContentCollapsed,
      onSwitchToBadge: () =>
          onToggleDisplayMode(FileNodeDisplayMode.badgeCard),
      onChangePage: onChangePage,
      onOpenFile: onOpenFile,
      onOpenLightbox: onOpenLightbox,
      onTapPreview: onTapPreview,
      onRelocateMedia: onRelocateMedia,
      onResolveOnlineFileBytes: onResolveOnlineFileBytes,
      allowOfficeAutomation: allowOfficeAutomation,
    );
  }
}

class _FileBadgeCardView extends StatelessWidget {
  const _FileBadgeCardView({
    required this.node,
    required this.accentColor,
    required this.textColor,
    required this.isInverted,
    required this.onToggleContentCollapsed,
    required this.onSwitchToPreview,
    required this.onOpenFile,
    required this.onRelocateMedia,
  });

  final MindNode node;
  final Color accentColor;
  final Color textColor;
  final bool isInverted;
  final VoidCallback onToggleContentCollapsed;
  final VoidCallback onSwitchToPreview;
  final VoidCallback onOpenFile;
  final VoidCallback onRelocateMedia;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final badgeSurface = isDark ? const Color(0xFF1A2230) : scheme.surface;
    final payload = node.payload;
    final fileRef = payload?.fileRef;
    final fileName = fileRef?.name ?? node.title;
    final badge = describeFileType(fileName, fileRef?.mimeType);
    final badgeTone =
        ExMindContrast.fileTypeBadge(badge, surface: badgeSurface);
    final sizeText = formatFileSizeBytes(payload?.fileSizeBytes);
    final localPath = fileRef?.localPath?.trim();
    final hasOnlineSource =
        payload?.onlineViewable == true && payload?.hasOnlineSource == true;
    final shouldWatchLocal =
        !hasOnlineSource &&
        localPath != null &&
        localPath.isNotEmpty &&
        MediaPreviewService.instance.supportsLocalMedia;

    final fg = isInverted ? textColor : scheme.onSurface;
    final mutedFg =
        isInverted ? textColor.withValues(alpha: 0.78) : scheme.onSurfaceVariant;

    Widget buildCard(bool isMissingLocal) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isInverted
                  ? textColor.withValues(alpha: 0.14)
                  : badgeTone.bg,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              badge.shortLabel,
              maxLines: 1,
              style: TextStyle(
                fontSize: badge.shortLabel.length > 3 ? 9.5 : 11,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
                color: isInverted ? textColor : badgeTone.fg,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  node.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: fg,
                    decoration: node.isDone ? TextDecoration.lineThrough : null,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        isMissingLocal
                            ? '文件已移动'
                            : [
                                badge.shortLabel,
                                if (sizeText.isNotEmpty) sizeText,
                                if (payload?.pageCount != null)
                                  '${payload!.pageCount} 页',
                              ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: isMissingLocal ? scheme.error : mutedFg,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    if (payload?.onlineViewable == true) ...[
                      const SizedBox(width: 5),
                      ExMindTooltip(
                        message: hasOnlineSource
                            ? '已允许在线查看并同步'
                            : '已标记可在线查看（待上传）',
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4.5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: (isInverted
                                    ? textColor
                                    : (hasOnlineSource
                                        ? accentColor
                                        : scheme.onSurfaceVariant))
                                .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            hasOnlineSource ? '在线' : '待传',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w600,
                              color: isInverted
                                  ? textColor
                                  : (hasOnlineSource
                                      ? accentColor
                                      : scheme.onSurfaceVariant),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          if (isMissingLocal)
            _MiniNodeActionBtn(
              tooltip: '重新定位文件',
              icon: AetherIcons.folderOpen,
              color: scheme.error,
              onTap: onRelocateMedia,
            )
          else ...[
            _MiniNodeActionBtn(
              key: ValueKey('toggle_file_mode_${node.id}'),
              tooltip: '切换为内容预览 (Alt+P)',
              icon: AetherIcons.visibility,
              color: isInverted ? textColor : accentColor,
              onTap: onSwitchToPreview,
            ),
            _MiniNodeActionBtn(
              tooltip: '用系统程序打开',
              icon: AetherIcons.openInNew,
              color: mutedFg,
              onTap: onOpenFile,
            ),
          ],
          _MiniNodeActionBtn(
            key: ValueKey('toggle_content_collapse_${node.id}'),
            tooltip: '收起收纳 (Alt+E)',
            icon: AetherIcons.expandLess,
            color: mutedFg,
            onTap: onToggleContentCollapsed,
          ),
        ],
      );
    }

    if (!shouldWatchLocal) {
      return buildCard(false);
    }
    return ValueListenableBuilder<bool?>(
      valueListenable: watchLocalFileExists(localPath),
      builder: (context, localExists, _) => buildCard(localExists == false),
    );
  }
}

class _FileInlinePreviewView extends StatefulWidget {
  const _FileInlinePreviewView({
    required this.node,
    required this.accentColor,
    required this.textColor,
    required this.isInverted,
    required this.onToggleContentCollapsed,
    required this.onSwitchToBadge,
    this.onOpenPdfPip,
    this.stylusController,
    this.pdfPageStrokes = const <MindInkStroke>[],
    this.onAddPdfStroke,
    this.onErasePdfStrokes,
    required this.onChangePage,
    required this.onOpenFile,
    required this.onOpenLightbox,
    this.onTapPreview,
    required this.onRelocateMedia,
    this.onResolveOnlineFileBytes,
    this.allowOfficeAutomation = true,
  });

  final VoidCallback? onOpenPdfPip;
  final StylusController? stylusController;
  final List<MindInkStroke> pdfPageStrokes;
  final ValueChanged<MindInkStroke>? onAddPdfStroke;
  final ValueChanged<List<String>>? onErasePdfStrokes;
  final MindNode node;
  final Color accentColor;
  final Color textColor;
  final bool isInverted;
  final VoidCallback onToggleContentCollapsed;
  final VoidCallback onSwitchToBadge;
  final void Function(int page, {int? pageCount, double? aspectRatio})
      onChangePage;
  final VoidCallback onOpenFile;
  final VoidCallback onOpenLightbox;
  final VoidCallback? onTapPreview;
  final VoidCallback onRelocateMedia;
  final Future<Uint8List?> Function(MindNode node)? onResolveOnlineFileBytes;
  final bool allowOfficeAutomation;

  @override
  State<_FileInlinePreviewView> createState() => _FileInlinePreviewViewState();
}

class _FileInlinePreviewViewState extends State<_FileInlinePreviewView> {
  FilePreviewResult? _result;
  bool _loading = true;
  String? _loadedKey;

  @override
  void initState() {
    super.initState();
    _loadIfNeeded();
  }

  @override
  void didUpdateWidget(covariant _FileInlinePreviewView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _loadIfNeeded();
  }

  String _onlineCacheKey(NodePayload? p, AttachmentRef? ref) {
    return [
      p?.remoteContentHash ?? '',
      p?.remoteFileSha ?? '',
      p?.remoteFileId ?? '',
      p?.onlineDownloadUrl ?? '',
      p?.onlineViewUrl ?? '',
      p?.remoteRepoPath ?? '',
      ref?.name ?? widget.node.title,
    ].join('|');
  }

  String _requestKey() {
    final p = widget.node.payload;
    final ref = p?.fileRef;
    final w = ((p?.displayWidth ?? 280.0) * 1.6).round().clamp(320, 720);
    final thumbSig = p?.thumbnailSourceKey ?? (p?.hasThumbnail == true ? '1' : '');
    final onlineSig = p?.onlineViewable == true
        ? '${p?.remoteContentHash ?? ''}|${p?.remoteFileSha ?? ''}|${p?.onlineViewUrl ?? ''}|${p?.remoteRepoPath ?? ''}'
        : '';
    return '${ref?.localPath ?? ''}|${ref?.name ?? widget.node.title}|${p?.previewPage ?? 1}|$w|$thumbSig|$onlineSig';
  }

  FilePreviewResult _thumbnailResultFrom(
    CachedThumbnail thumb,
    NodePayload? payload,
  ) {
    return FilePreviewResult(
      status: FilePreviewStatus.readyImage,
      imageBytes: thumb.bytes,
      pageIndex: 1,
      pageCount: payload?.pageCount ?? 1,
      aspectRatio: thumb.aspectRatio,
      modeLabel: '缩略图预览',
    );
  }

  void _notifyMetaUpdate(FilePreviewResult resolved, NodePayload? p) {
    if (resolved.pageCount > 0 &&
        (p?.pageCount != resolved.pageCount ||
            (resolved.aspectRatio != null && p?.previewAspectRatio == null))) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        widget.onChangePage(
          resolved.pageIndex,
          pageCount: resolved.pageCount,
          aspectRatio: resolved.aspectRatio,
        );
      });
    }
  }

  void _loadIfNeeded() {
    final key = _requestKey();
    if (_loadedKey == key) return;
    _loadedKey = key;
    final p = widget.node.payload;
    final ref = p?.fileRef;
    final targetW = ((p?.displayWidth ?? 280.0) * 1.6).round().clamp(320, 720);
    final page = p?.previewPage ?? 1;

    final syncHit = MediaPreviewService.instance.getCachedPreviewSync(
      localPath: ref?.localPath,
      page: page,
      targetWidth: targetW,
    );
    if (syncHit != null) {
      _result = syncHit;
      _loading = false;
      return;
    }

    final localPath = ref?.localPath?.trim();
    final canCheckLocal = MediaPreviewService.instance.supportsLocalMedia &&
        localPath != null &&
        localPath.isNotEmpty;
    final canFetchOnline = p?.onlineViewable == true &&
        p?.hasOnlineSource == true &&
        widget.onResolveOnlineFileBytes != null;

    setState(() => _loading = true);

    unawaited(() async {
      final localAvailable =
          canCheckLocal && await localFileExistsAsync(localPath);
      if (!mounted || _loadedKey != key) return;

      if (!localAvailable && canFetchOnline) {
        final onlineKey = _onlineCacheKey(p, ref);
        final bytesSyncHit =
            MediaPreviewService.instance.getCachedBytesPreviewSync(
          cacheKey: onlineKey,
          page: page,
          targetWidth: targetW,
        );
        if (bytesSyncHit != null) {
          setState(() {
            _result = bytesSyncHit;
            _loading = false;
          });
          return;
        }
        FilePreviewResult? resolved;
        try {
          final bytes = await widget.onResolveOnlineFileBytes!(widget.node);
          if (bytes != null && bytes.isNotEmpty) {
            resolved =
                await MediaPreviewService.instance.loadFilePreviewFromBytes(
              cacheKey: onlineKey,
              bytes: bytes,
              fileName: ref?.name ?? widget.node.title,
              mimeType: ref?.mimeType,
              page: page,
              targetWidth: targetW,
            );
          }
        } catch (_) {
          resolved = null;
        }
        if (!mounted || _loadedKey != key) return;
        if (resolved == null ||
            resolved.status == FilePreviewStatus.unsupported ||
            resolved.status == FilePreviewStatus.missing) {
          final cachedThumb =
              ThumbnailService.instance.resolveFromPayloadSync(p);
          if (cachedThumb != null) {
            resolved = _thumbnailResultFrom(cachedThumb, p);
          }
        }
        resolved ??= const FilePreviewResult(
          status: FilePreviewStatus.unsupported,
          message: '暂无法拉取在线预览，请点击右上角在浏览器中打开',
        );
        setState(() {
          _result = resolved;
          _loading = false;
        });
        _notifyMetaUpdate(resolved, p);
        return;
      }

      if (!localAvailable) {
        final cachedThumb = ThumbnailService.instance.resolveFromPayloadSync(p);
        if (cachedThumb != null) {
          setState(() {
            _result = _thumbnailResultFrom(cachedThumb, p);
            _loading = false;
          });
          return;
        }
      }

      final res = await MediaPreviewService.instance.loadFilePreview(
        localPath: ref?.localPath,
        fileName: ref?.name ?? widget.node.title,
        mimeType: ref?.mimeType,
        page: page,
        targetWidth: targetW,
        allowOfficeAutomation: widget.allowOfficeAutomation,
      );
      if (!mounted || _loadedKey != key) return;
      var resolved = res;
      if (res.status == FilePreviewStatus.unsupported ||
          res.status == FilePreviewStatus.missing) {
        final cachedThumb = ThumbnailService.instance.resolveFromPayloadSync(p);
        if (cachedThumb != null) {
          resolved = _thumbnailResultFrom(cachedThumb, p);
        }
      }
      setState(() {
        _result = resolved;
        _loading = false;
      });
      _notifyMetaUpdate(resolved, p);
    }());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final payload = widget.node.payload;
    final ref = payload?.fileRef;
    final fileName = ref?.name ?? widget.node.title;
    final badge = describeFileType(fileName, ref?.mimeType);
    final badgeSurface = isDark ? const Color(0xFF1A2230) : scheme.surface;
    final badgeTone =
        ExMindContrast.fileTypeBadge(badge, surface: badgeSurface);

    final fg = widget.isInverted ? widget.textColor : scheme.onSurface;
    final mutedFg = widget.isInverted
        ? widget.textColor.withValues(alpha: 0.78)
        : scheme.onSurfaceVariant;
    final stageBg = isDark
        ? Colors.black.withValues(alpha: 0.24)
        : scheme.onSurface.withValues(alpha: 0.04);

    final currentPage = _result?.pageIndex ?? payload?.previewPage ?? 1;
    final totalPages = _result?.pageCount ?? payload?.pageCount ?? 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 顶部栏：文件类型微标 + 文件名 + 形态切换 / 放大 / 收起
        SizedBox(
          height: 28,
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(
                  color: widget.isInverted
                      ? widget.textColor.withValues(alpha: 0.14)
                      : badgeTone.bg,
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  badge.shortLabel,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: widget.isInverted ? widget.textColor : badgeTone.fg,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  widget.node.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: fg,
                    decoration:
                        widget.node.isDone ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
              if (payload?.onlineViewable == true) ...[
                const SizedBox(width: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4.5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: (widget.isInverted
                            ? widget.textColor
                            : widget.accentColor)
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    payload?.hasOnlineSource == true ? '在线' : '待传',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w600,
                      color: widget.isInverted
                          ? widget.textColor
                          : widget.accentColor,
                    ),
                  ),
                ),
              ],
              _MiniNodeActionBtn(
                key: ValueKey('toggle_file_mode_${widget.node.id}'),
                tooltip: '切换为文件卡片 (Alt+P)',
                icon: AetherIcons.visibilityOff,
                color: mutedFg,
                onTap: widget.onSwitchToBadge,
              ),
              if (badge.category == 'pdf' && widget.onOpenPdfPip != null)
                ExMindTooltip(
                  message: '悬浮小窗',
                  child: InkWell(
                    key: ValueKey('open_pdf_pip_${widget.node.id}'),
                    onTap: widget.onOpenPdfPip,
                    borderRadius: BorderRadius.circular(5),
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: ExMindGlyphIcon(ExMindGlyph.pdfPipWindow,
                          size: 15, color: mutedFg),
                    ),
                  ),
                ),
              _MiniNodeActionBtn(
                tooltip: '放大查看',
                icon: AetherIcons.fullscreen,
                color: mutedFg,
                onTap: widget.onOpenLightbox,
              ),
              _MiniNodeActionBtn(
                key: ValueKey('toggle_content_collapse_${widget.node.id}'),
                tooltip: '收起收纳 (Alt+E)',
                icon: AetherIcons.expandLess,
                color: mutedFg,
                onTap: widget.onToggleContentCollapsed,
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        // 预览内容区
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Container(
              color: stageBg,
              child: _buildPreviewContent(
                currentPage: currentPage,
                totalPages: totalPages,
                isDark: isDark,
                context: context,
                badge: badge,
                mutedFg: mutedFg,
                fg: fg,
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        // 底部状态与翻页条
        SizedBox(
          height: 22,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _loading
                      ? (badge.category == 'ppt' ? '转换幻灯片中...' : '加载预览中...')
                      : (_result?.modeLabel ?? badge.shortLabel),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: mutedFg,
                  ),
                ),
              ),
              if (totalPages > 1) ...[
                _MiniNodeActionBtn(
                  tooltip: '上一页',
                  icon: AetherIcons.chevronLeft,
                  color: currentPage > 1
                      ? fg
                      : mutedFg.withValues(alpha: 0.35),
                  onTap: currentPage > 1
                      ? () => widget.onChangePage(currentPage - 1)
                      : null,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Text(
                    '$currentPage/$totalPages',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: fg,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                _MiniNodeActionBtn(
                  tooltip: '下一页',
                  icon: AetherIcons.chevronRight,
                  color: currentPage < totalPages
                      ? fg
                      : mutedFg.withValues(alpha: 0.35),
                  onTap: currentPage < totalPages
                      ? () => widget.onChangePage(currentPage + 1)
                      : null,
                ),
              ],
              _MiniNodeActionBtn(
                tooltip: '用系统程序打开',
                icon: AetherIcons.openInNew,
                color: mutedFg,
                onTap: widget.onOpenFile,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPreviewContent({
    required int currentPage,
    required int totalPages,
    required bool isDark,
    required BuildContext context,
    required FileTypeBadgeInfo badge,
    required Color mutedFg,
    required Color fg,
  }) {
    if (_loading && _result == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AetherBusyIndicator(
              size: 20,
              color: widget.accentColor.withValues(alpha: 0.85),
            ),
            const SizedBox(height: 8),
            Text(
              badge.category == 'ppt' ? '正在生成幻灯片预览...' : '正在渲染预览...',
              style: TextStyle(fontSize: 11, color: mutedFg),
            ),
          ],
        ),
      );
    }

    final res = _result;
    if (res == null) {
      return const SizedBox.shrink();
    }

    switch (res.status) {
      case FilePreviewStatus.readyImage:
        final bytes = res.imageBytes;
        if (bytes == null || bytes.isEmpty) {
          return Center(
            child: Text('无预览图像', style: TextStyle(fontSize: 11, color: mutedFg)),
          );
        }
        final interactivePdf = badge.category == 'pdf' &&
            (totalPages > 1 || widget.onAddPdfStroke != null ||
                widget.pdfPageStrokes.isNotEmpty);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: interactivePdf ? null : widget.onTapPreview,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.memory(
                bytes,
                fit: BoxFit.contain,
                gaplessPlayback: true,
                filterQuality: FilterQuality.medium,
              ),
              if (interactivePdf)
                PdfPageInkOverlay(
                  nodeId: widget.node.id,
                  pageIndex: currentPage,
                  strokes: widget.pdfPageStrokes,
                  imageBytes: bytes,
                  imageNaturalSize: null,
                  stylusController: widget.stylusController,
                  isDark: isDark,
                  onFlipPage: totalPages > 1
                      ? (delta) => widget.onChangePage(
                            (currentPage + delta).clamp(1, totalPages),
                          )
                      : null,
                  onAddStroke: widget.onAddPdfStroke,
                  onEraseStrokes: widget.onErasePdfStrokes,
                  onTapFallback: widget.onTapPreview,
                ),
              if (_loading)
                Positioned(
                  right: 6,
                  top: 6,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: const AetherBusyIndicator(
                      size: 14,
                      color: Colors.white,
                    ),
                  ),
                ),
            ],
          ),
        );
      case FilePreviewStatus.readySlideOutline:
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTapPreview,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (res.imageBytes != null && res.imageBytes!.isNotEmpty) ...[
                  Expanded(
                    flex: 3,
                    child: Center(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: Image.memory(
                          res.imageBytes!,
                          fit: BoxFit.contain,
                          gaplessPlayback: true,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                ],
                Text(
                  res.slideTitle ?? '第 ${res.pageIndex} 页',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
                if (res.slideBullets.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Expanded(
                    flex: 2,
                    child: ListView(
                      physics: const NeverScrollableScrollPhysics(),
                      children: [
                        for (final b in res.slideBullets.take(5))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 2),
                            child: Text(
                              '· $b',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 10.5, color: mutedFg),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      case FilePreviewStatus.readyText:
        final ref = widget.node.payload?.fileRef;
        final fileName = ref?.name ?? widget.node.title;
        if (_isMarkdownFile(fileName, ref?.mimeType)) {
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTapPreview,
            child: SingleChildScrollView(
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.all(10),
              child: MarkdownNodeContent(
                source: res.textContent ?? '',
                baseStyle: TextStyle(
                  fontSize: 11.0,
                  height: 1.4,
                  color: fg.withValues(alpha: 0.92),
                ),
                accentColor: widget.accentColor,
                isInverted: widget.isInverted,
              ),
            ),
          );
        }
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTapPreview,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Text(
              res.textContent ?? '',
              overflow: TextOverflow.fade,
              style: TextStyle(
                fontSize: 10.5,
                height: 1.4,
                fontFamily: 'Consolas',
                fontFamilyFallback: const ['JetBrains Mono', 'monospace'],
                color: fg.withValues(alpha: 0.9),
              ),
            ),
          ),
        );
      case FilePreviewStatus.missing:
        return _MissingMediaBox(
          label: '文件已移动或丢失',
          fg: mutedFg,
          accentColor: widget.accentColor,
          onRelocate: widget.onRelocateMedia,
        );
      case FilePreviewStatus.unsupported:
      case FilePreviewStatus.error:
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  res.message ?? '暂不支持此格式直览',
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: mutedFg),
                ),
                const SizedBox(height: 8),
                InkWell(
                  onTap: widget.onOpenFile,
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: widget.accentColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '系统程序打开',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: widget.accentColor,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
    }
  }
}

class _ThumbnailBadgePill extends StatelessWidget {
  const _ThumbnailBadgePill({
    required this.isDark,
    this.label = '缩略图',
  });

  final bool isDark;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final bg = isDark
        ? Colors.black.withValues(alpha: 0.56)
        : colors.surface.withValues(alpha: 0.84);
    final fg = isDark
        ? Colors.white.withValues(alpha: 0.88)
        : colors.onSurfaceVariant;
    final border = colors.scheme.onSurface.withValues(
      alpha: isDark ? 0.14 : 0.08,
    );
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: border, width: 0.75),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w600,
            color: fg,
            height: 1.2,
          ),
        ),
      ),
    );
  }
}

class _MissingMediaBox extends StatelessWidget {
  const _MissingMediaBox({
    required this.label,
    required this.fg,
    required this.accentColor,
    required this.onRelocate,
  });

  final String label;
  final Color fg;
  final Color accentColor;
  final VoidCallback onRelocate;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: AetherInlineAlert(
          tone: AetherFeedbackTone.warning,
          message: label,
          action: AetherButton(
            label: '重新定位',
            variant: AetherButtonVariant.tonal,
            tone: AetherTone.warning,
            size: AetherControlSize.small,
            pill: false,
            onPressed: onRelocate,
          ),
        ),
      ),
    );
  }
}

class _MiniNodeActionBtn extends StatelessWidget {
  const _MiniNodeActionBtn({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String tooltip;
  final AetherIconName icon;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return ExMindTooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(5),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: AetherIcon(icon, size: 14, color: color),
        ),
      ),
    );
  }
}

/// 画布居中高清媒体 / 文档灯箱（复用不切出画布的居中悬浮层，支持高清缩放、PDF/PPTX 翻页与 Esc 退出）。
class MediaLightboxSheet extends StatefulWidget {
  const MediaLightboxSheet({
    super.key,
    required this.node,
    required this.onClose,
    required this.onOpenExternal,
    required this.onChangePage,
    this.onResolveOnlineFileBytes,
    this.allowOfficeAutomation = true,
    this.onTapLink,
    this.isLinkResolved,
  });

  final MindNode node;
  final VoidCallback onClose;
  final VoidCallback onOpenExternal;
  final void Function(int page, {int? pageCount, double? aspectRatio})
      onChangePage;
  final Future<Uint8List?> Function(MindNode node)? onResolveOnlineFileBytes;
  final bool allowOfficeAutomation;
  final ValueChanged<String>? onTapLink;
  final bool Function(String url)? isLinkResolved;

  @override
  State<MediaLightboxSheet> createState() => _MediaLightboxSheetState();
}

class _MediaLightboxSheetState extends State<MediaLightboxSheet> {
  final FocusNode _focusNode = FocusNode();
  FilePreviewResult? _fileResult;
  bool _loading = false;
  late int _page;
  int _fileLoadRequestId = 0;

  @override
  void initState() {
    super.initState();
    _page = widget.node.payload?.previewPage ?? 1;
    if (widget.node.kind == NodeKind.file) {
      _loadFilePage(_page);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _loadFilePage(int page) {
    final reqId = ++_fileLoadRequestId;
    final payload = widget.node.payload;
    final ref = payload?.fileRef;
    final localPath = ref?.localPath?.trim();
    final canCheckLocal = MediaPreviewService.instance.supportsLocalMedia &&
        localPath != null &&
        localPath.isNotEmpty;
    final canFetchOnline = payload?.onlineViewable == true &&
        payload?.hasOnlineSource == true &&
        widget.onResolveOnlineFileBytes != null;

    setState(() {
      _page = page;
      _loading = true;
    });

    unawaited(() async {
      final localAvailable =
          canCheckLocal && await localFileExistsAsync(localPath);
      if (!mounted || _fileLoadRequestId != reqId || _page != page) return;

      if (!localAvailable && canFetchOnline) {
        final onlineKey = [
          payload?.remoteContentHash ?? '',
          payload?.remoteFileSha ?? '',
          payload?.remoteFileId ?? '',
          payload?.onlineDownloadUrl ?? '',
          payload?.onlineViewUrl ?? '',
          payload?.remoteRepoPath ?? '',
          ref?.name ?? widget.node.title,
        ].join('|');
        FilePreviewResult? resolved;
        try {
          final bytes = await widget.onResolveOnlineFileBytes!(widget.node);
          if (bytes != null && bytes.isNotEmpty) {
            resolved =
                await MediaPreviewService.instance.loadFilePreviewFromBytes(
              cacheKey: onlineKey,
              bytes: bytes,
              fileName: ref?.name ?? widget.node.title,
              mimeType: ref?.mimeType,
              page: page,
              targetWidth: 1280,
            );
          }
        } catch (_) {
          resolved = null;
        }
        if (!mounted || _fileLoadRequestId != reqId || _page != page) return;
        if (resolved == null ||
            resolved.status == FilePreviewStatus.unsupported ||
            resolved.status == FilePreviewStatus.missing) {
          final cachedThumb =
              ThumbnailService.instance.resolveFromPayloadSync(payload);
          if (cachedThumb != null) {
            resolved = FilePreviewResult(
              status: FilePreviewStatus.readyImage,
              imageBytes: cachedThumb.bytes,
              pageIndex: 1,
              pageCount: payload?.pageCount ?? 1,
              aspectRatio: cachedThumb.aspectRatio,
              modeLabel: '缩略图预览',
            );
          }
        }
        resolved ??= const FilePreviewResult(
          status: FilePreviewStatus.unsupported,
          message: '暂无法拉取在线预览，请点击右上角在浏览器中打开或下载',
        );
        setState(() {
          _fileResult = resolved;
          _loading = false;
        });
        widget.onChangePage(
          resolved.pageIndex,
          pageCount: resolved.pageCount,
          aspectRatio: resolved.aspectRatio,
        );
        return;
      }

      if (!localAvailable) {
        final cachedThumb =
            ThumbnailService.instance.resolveFromPayloadSync(payload);
        if (cachedThumb != null) {
          setState(() {
            _page = 1;
            _fileResult = FilePreviewResult(
              status: FilePreviewStatus.readyImage,
              imageBytes: cachedThumb.bytes,
              pageIndex: 1,
              pageCount: payload?.pageCount ?? 1,
              aspectRatio: cachedThumb.aspectRatio,
              modeLabel: '缩略图预览',
            );
            _loading = false;
          });
          return;
        }
      }

      final res = await MediaPreviewService.instance.loadFilePreview(
        localPath: ref?.localPath,
        fileName: ref?.name ?? widget.node.title,
        mimeType: ref?.mimeType,
        page: page,
        targetWidth: 1280,
        allowOfficeAutomation: widget.allowOfficeAutomation,
      );
      if (!mounted || _fileLoadRequestId != reqId || _page != page) return;
      var resolved = res;
      if (res.status == FilePreviewStatus.unsupported ||
          res.status == FilePreviewStatus.missing) {
        final cachedThumb =
            ThumbnailService.instance.resolveFromPayloadSync(payload);
        if (cachedThumb != null) {
          resolved = FilePreviewResult(
            status: FilePreviewStatus.readyImage,
            imageBytes: cachedThumb.bytes,
            pageIndex: 1,
            pageCount: payload?.pageCount ?? 1,
            aspectRatio: cachedThumb.aspectRatio,
            modeLabel: '缩略图预览',
          );
        }
      }
      setState(() {
        _fileResult = resolved;
        _loading = false;
      });
      widget.onChangePage(
        resolved.pageIndex,
        pageCount: resolved.pageCount,
        aspectRatio: resolved.aspectRatio,
      );
    }());
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final isDark = scheme.brightness == Brightness.dark;
    final hairline = scheme.onSurface.withValues(alpha: isDark ? 0.06 : 0.07);
    final payload = widget.node.payload;
    final totalPages = _fileResult?.pageCount ?? payload?.pageCount ?? 1;

    return Focus(
      focusNode: _focusNode,
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          widget.onClose();
          return KeyEventResult.handled;
        }
        if (widget.node.kind == NodeKind.file && totalPages > 1) {
          if (event.logicalKey == LogicalKeyboardKey.arrowLeft && _page > 1) {
            _loadFilePage(_page - 1);
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.arrowRight &&
              _page < totalPages) {
            _loadFilePage(_page + 1);
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: Material(
        color: colors.surface,
        child: Column(
          children: [
            Container(
              height: 52,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                border: Border(bottom: BorderSide(color: hairline)),
              ),
              child: Row(
                children: [
                  AetherIcon(
                    iconForNodeKind(widget.node.kind),
                    size: 16,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.node.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  if (widget.node.kind == NodeKind.file && totalPages > 1) ...[
                    AetherIconButton(
                      icon: AetherIcons.chevronLeft,
                      semanticLabel: '上一页',
                      size: AetherControlSize.small,
                      onPressed:
                          _page > 1 ? () => _loadFilePage(_page - 1) : null,
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        '$_page / $totalPages',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colors.onSurface,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    AetherIconButton(
                      icon: AetherIcons.chevronRight,
                      semanticLabel: '下一页',
                      size: AetherControlSize.small,
                      onPressed: _page < totalPages
                          ? () => _loadFilePage(_page + 1)
                          : null,
                    ),
                    const SizedBox(width: 8),
                  ],
                  ValueListenableBuilder<bool?>(
                    valueListenable: watchLocalFileExists(
                      widget.node.payload?.fileRef?.localPath,
                    ),
                    builder: (context, localExists, _) {
                      final hasLocalFile =
                          MediaPreviewService.instance.supportsLocalMedia &&
                          widget.node.payload?.fileRef?.localPath
                                  ?.trim()
                                  .isNotEmpty ==
                              true &&
                          localExists == true;
                      final preferBrowserOpen =
                          widget.node.payload?.onlineViewable == true &&
                          widget.node.payload?.hasOnlineSource == true &&
                          !hasLocalFile;
                      return AetherButton(
                        label: preferBrowserOpen ? '浏览器打开' : '系统打开',
                        leadingIcon: AetherIcons.openInNew,
                        variant: AetherButtonVariant.text,
                        tone: AetherTone.neutral,
                        size: AetherControlSize.small,
                        onPressed: widget.onOpenExternal,
                      );
                    },
                  ),
                  const SizedBox(width: 4),
                  AetherIconButton(
                    key: const ValueKey('close_media_lightbox_btn'),
                    icon: AetherIcons.close,
                    semanticLabel: '关闭预览',
                    size: AetherControlSize.small,
                    onPressed: widget.onClose,
                  ),
                ],
              ),
            ),
            Expanded(
              child: Container(
                color: isDark ? const Color(0xFF0F1012) : const Color(0xFFF3F4F6),
                child: widget.node.kind == NodeKind.image
                    ? _buildImageViewer(payload)
                    : _buildFileViewer(colors),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildImageViewer(NodePayload? payload) {
    final localPath = payload?.effectiveImageLocalPath;
    final webUrl = payload?.imageWebUrl?.trim();
    final hasWebUrl = webUrl != null && webUrl.isNotEmpty;
    final cachedThumb = ThumbnailService.instance.resolveFromPayloadSync(payload);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ValueListenableBuilder<bool?>(
      valueListenable: watchLocalFileExists(localPath),
      builder: (context, localExists, _) {
        final isProbingLocal =
            localPath != null &&
            localPath.trim().isNotEmpty &&
            localExists == null;
        if (isProbingLocal) {
          if (cachedThumb != null) {
            return Center(
              child: Image(
                image: cachedThumb.memoryImage,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.high,
              ),
            );
          }
          return const Center(child: AetherBusyIndicator(size: 26));
        }

        final hasLocal = localPath != null && localExists == true;
        final isThumbOnly = !hasLocal && !hasWebUrl && cachedThumb != null;

        final ImageProvider<Object>? provider = hasLocal
            ? createLocalFileImageProvider(localPath)
            : (hasWebUrl ? NetworkImage(webUrl) : cachedThumb?.memoryImage);
        if (provider == null) {
          return const Center(child: Text('未找到可显示的图片文件'));
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            InteractiveViewer(
              minScale: 0.4,
              maxScale: 5.0,
              child: Center(
                child: Image(
                  image: provider,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.high,
                  errorBuilder: (_, error, _) {
                    if (hasLocal) {
                      _invalidateLocalFileOnImageError(localPath, error);
                    }
                    if (cachedThumb != null && !isThumbOnly) {
                      return Image(
                        image: cachedThumb.memoryImage,
                        fit: BoxFit.contain,
                        filterQuality: FilterQuality.high,
                      );
                    }
                    return const Center(child: Text('未找到可显示的图片文件'));
                  },
                ),
              ),
            ),
            if (isThumbOnly)
              Positioned(
                right: 16,
                bottom: 16,
                child: _ThumbnailBadgePill(isDark: isDark, label: '缩略图预览'),
              ),
          ],
        );
      },
    );
  }

  Widget _buildFileViewer(AetherColorPalette colors) {
    if (_loading && _fileResult == null) {
      return const Center(child: AetherBusyIndicator(size: 26));
    }
    final res = _fileResult;
    if (res == null) return const SizedBox.shrink();
    if (res.status == FilePreviewStatus.readyImage && res.imageBytes != null) {
      return InteractiveViewer(
        minScale: 0.5,
        maxScale: 4.5,
        child: Center(
          child: Image.memory(
            res.imageBytes!,
            fit: BoxFit.contain,
            gaplessPlayback: true,
            filterQuality: FilterQuality.high,
          ),
        ),
      );
    }
    if (res.status == FilePreviewStatus.readyText) {
      final ref = widget.node.payload?.fileRef;
      final fileName = ref?.name ?? widget.node.title;
      if (_isMarkdownFile(fileName, ref?.mimeType)) {
        return SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: MarkdownNodeContent(
                source: res.textContent ?? '',
                baseStyle: TextStyle(
                  fontSize: 13.5,
                  height: 1.58,
                  color: colors.onSurface,
                ),
                accentColor: colors.primary,
                selectable: true,
                isLinkResolved: widget.isLinkResolved,
                onTapLink: (url) {
                  if (widget.onTapLink != null) {
                    widget.onTapLink!(url);
                  } else {
                    unawaited(handleMarkdownLinkTap(context, url: url));
                  }
                },
              ),
            ),
          ),
        );
      }
      return SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: SelectableText(
          res.textContent ?? '',
          style: TextStyle(
            fontSize: 13,
            height: 1.55,
            fontFamily: 'Consolas',
            fontFamilyFallback: const ['JetBrains Mono', 'monospace'],
            color: colors.onSurface,
          ),
        ),
      );
    }
    if (res.status == FilePreviewStatus.readySlideOutline) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (res.imageBytes != null) ...[
                  Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.memory(res.imageBytes!, fit: BoxFit.contain),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                Text(
                  res.slideTitle ?? '第 ${res.pageIndex} 页',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface,
                  ),
                ),
                const SizedBox(height: 12),
                for (final b in res.slideBullets)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      '• $b',
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.5,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }
    return Center(
      child: Text(
        res.message ?? '该格式暂不支持内嵌预览，请点击右上角「系统打开」',
        style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
      ),
    );
  }
}
