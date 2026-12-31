import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../canvas/functional_node_bodies.dart';
import '../canvas/markdown_node_content.dart';
import '../canvas/rich_node_body.dart';
import '../models/mind_node.dart';
import '../models/node_template.dart';
import '../services/media_preview_service.dart';
import '../theme/contrast_colors.dart';

/// 节点/模板画廊缩略画布舞台：带轻微点阵底纹与安全缩放包装，禁止内部手势与语义干扰外层卡片。
class NodePreviewMiniStage extends StatelessWidget {
  const NodePreviewMiniStage({
    super.key,
    required this.child,
    this.height = 108,
  });

  final Widget child;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final isDark = scheme.brightness == Brightness.dark;
    final stageBg = isDark ? colors.surface : colors.surfaceContainerLow;
    final dotColor = scheme.onSurface.withValues(alpha: isDark ? 0.085 : 0.075);

    return Container(
      height: height,
      width: double.infinity,
      decoration: BoxDecoration(
        color: stageBg,
        borderRadius: BorderRadius.circular(8),
      ),
      clipBehavior: Clip.antiAlias,
      child: CustomPaint(
        painter: _MiniDotGridPainter(dotColor: dotColor),
        child: ExcludeSemantics(
          child: IgnorePointer(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.contain,
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniDotGridPainter extends CustomPainter {
  const _MiniDotGridPainter({required this.dotColor});

  final Color dotColor;

  @override
  void paint(Canvas canvas, Size size) {
    const spacing = 14.0;
    final paint = Paint()..color = dotColor;
    for (var y = spacing / 2; y < size.height; y += spacing) {
      for (var x = spacing / 2; x < size.width; x += spacing) {
        canvas.drawCircle(Offset(x, y), 0.9, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MiniDotGridPainter oldDelegate) =>
      oldDelegate.dotColor != dotColor;
}

/// 单节点真实形态微缩卡片预览（仅做纯 UI 渲染，不触发磁盘/PDF/网络 I/O）。
class MiniNodeCardPreview extends StatelessWidget {
  const MiniNodeCardPreview({
    super.key,
    required this.node,
    required this.accentColor,
  });

  final MindNode node;
  final Color accentColor;

  static void _noop() {}
  static void _noopStr(String _) {}

  double _virtualHeightFor(NodeKind kind) => switch (kind) {
        NodeKind.topic => 72,
        NodeKind.checklist => 136,
        NodeKind.code => 128,
        NodeKind.link => 106,
        NodeKind.metric => 106,
        NodeKind.callout => 116,
        NodeKind.file => 76,
        NodeKind.image => 128,
      };

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final isDark = scheme.brightness == Brightness.dark;
    final isCallout = node.kind == NodeKind.callout;
    final calloutTone = isCallout
        ? describeCalloutTone(node.payload?.calloutTone, isDark)
        : null;
    final borderAccent = calloutTone?.color ?? accentColor;
    final cardBg = isDark
        ? colors.surfaceContainerHigh
        : colors.surface;
    final tintedBg = Color.alphaBlend(
      borderAccent.withValues(alpha: isDark ? 0.08 : 0.045),
      cardBg,
    );

    final body = switch (node.kind) {
      NodeKind.topic => _buildTopicBody(scheme, borderAccent),
      NodeKind.checklist => ChecklistNodeBody(
          node: node,
          accentColor: accentColor,
          textColor: scheme.onSurface,
          isInverted: false,
          onToggleContentCollapsed: _noop,
          onToggleItem: _noopStr,
          onEditContent: _noop,
        ),
      NodeKind.code => CodeNodeBody(
          node: node,
          accentColor: accentColor,
          textColor: scheme.onSurface,
          isInverted: false,
          onToggleContentCollapsed: _noop,
          onEditContent: _noop,
          onCopiedToast: _noop,
        ),
      NodeKind.link => LinkNodeBody(
          node: node,
          accentColor: accentColor,
          textColor: scheme.onSurface,
          isInverted: false,
          onToggleContentCollapsed: _noop,
          onOpenLink: _noop,
          onEditContent: _noop,
        ),
      NodeKind.metric => MetricNodeBody(
          node: node,
          accentColor: accentColor,
          textColor: scheme.onSurface,
          isInverted: false,
          onToggleContentCollapsed: _noop,
          onEditContent: _noop,
        ),
      NodeKind.callout => CalloutNodeBody(
          node: node,
          textColor: scheme.onSurface,
          isInverted: false,
          onToggleContentCollapsed: _noop,
          onEditContent: _noop,
        ),
      NodeKind.file => _buildFilePlaceholderBody(scheme, isDark, tintedBg),
      NodeKind.image => _buildImagePlaceholderBody(scheme, isDark),
    };

    return Container(
      width: 244,
      height: _virtualHeightFor(node.kind),
      decoration: BoxDecoration(
        color: tintedBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: borderAccent.withValues(alpha: isDark ? 0.55 : 0.45),
          width: 1.2,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          if (isCallout)
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: 3,
              child: ColoredBox(color: borderAccent),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(isCallout ? 12 : 10, 9, 10, 9),
            child: body,
          ),
        ],
      ),
    );
  }

  Widget _buildTopicBody(ColorScheme scheme, Color accent) {
    final plain = extractPlainFirstLine(node.title);
    final displayTitle = plain.isEmpty ? '新主题' : node.title.trim();
    return Center(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (node.isTask) ...[
            Container(
              width: 15,
              height: 15,
              decoration: BoxDecoration(
                color: node.isDone ? accent : Colors.transparent,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: node.isDone
                      ? accent
                      : scheme.onSurfaceVariant.withValues(alpha: 0.7),
                  width: 1.4,
                ),
              ),
              child: node.isDone
                  ? const AetherIcon(
                      AetherIcons.check,
                      size: 10.5,
                      color: Colors.white,
                    )
                  : null,
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: ClipRect(
              child: MarkdownNodeContent(
                source: displayTitle,
                baseStyle: TextStyle(
                  fontSize: 13.5,
                  height: 1.32,
                  fontWeight: FontWeight.w500,
                  color: scheme.onSurface,
                  decoration: node.isDone ? TextDecoration.lineThrough : null,
                ),
                accentColor: accent,
              ),
            ),
          ),
          if (node.isDeliverable) ...[
            const SizedBox(width: 6),
            AetherIcon(
              AetherIcons.star,
              size: 14,
              color: const Color(0xFFF59E0B),
            ),
          ],
          if (node.hasNote) ...[
            const SizedBox(width: 5),
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: scheme.onSurface.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(5),
              ),
              child: AetherIcon(
                AetherIcons.stickyNote2,
                size: 12,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFilePlaceholderBody(
    ColorScheme scheme,
    bool isDark,
    Color cardSurface,
  ) {
    final ref = node.payload?.fileRef;
    final fileName = (ref?.name.trim().isNotEmpty ?? false)
        ? ref!.name.trim()
        : extractPlainFirstLine(node.title);
    final badge = describeFileType(fileName, ref?.mimeType);
    final badgeColor = Color(badge.colorValue);
    final badgeTone = ExMindContrast.fileTypeBadge(
      badge,
      surface: cardSurface,
      fillAlpha: isDark ? 0.22 : 0.14,
    );
    final hasFile = ref != null &&
        ((ref.localPath?.trim().isNotEmpty ?? false) ||
            (ref.webFallbackUrl?.trim().isNotEmpty ?? false));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          children: [
            Container(
              width: 36,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: badgeTone.bg,
                borderRadius: BorderRadius.circular(7),
                border: Border.all(
                  color: badgeColor.withValues(alpha: 0.35),
                ),
              ),
              child: Text(
                badge.shortLabel,
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  color: badgeTone.fg,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    fileName.isEmpty ? '文件节点' : fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    hasFile ? badge.shortLabel : '待关联文件',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildImagePlaceholderBody(ColorScheme scheme, bool isDark) {
    final caption = extractPlainFirstLine(node.title);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Container(
            decoration: BoxDecoration(
              color: Color.alphaBlend(
                accentColor.withValues(alpha: isDark ? 0.14 : 0.08),
                scheme.onSurface.withValues(alpha: isDark ? 0.05 : 0.03),
              ),
              borderRadius: BorderRadius.circular(7),
            ),
            child: Center(
              child: AetherIcon(
                AetherIcons.image,
                size: 28,
                color: accentColor.withValues(alpha: 0.8),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            AetherIcon(
              AetherIcons.image,
              size: 12,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                caption.isEmpty ? '图片节点' : caption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: scheme.onSurface,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// 根据模板节点草图渲染微缩预览（单节点渲染真实卡片，子树渲染迷你导图）。
class MiniNodeSpecPreview extends StatelessWidget {
  const MiniNodeSpecPreview({
    super.key,
    required this.spec,
    required this.accentColor,
  });

  final NodeTemplateNodeSpec spec;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    if (spec.children.isNotEmpty) {
      return MiniSubtreePreview(
        rootSpec: spec,
        accentColor: accentColor,
      );
    }
    return MiniNodeCardPreview(
      node: MindNode(
        id: 'tpl_preview',
        title: spec.title,
        kind: spec.kind,
        payload: spec.payload,
        isTask: spec.isTask,
        isDeliverable: spec.isDeliverable,
        note: spec.note,
        style: spec.style,
      ),
      accentColor: accentColor,
    );
  }
}

/// 子树模板的左→右迷你思维导图示意图（最多展示 3 个直接子节点与孙级/溢出徽章）。
class MiniSubtreePreview extends StatelessWidget {
  const MiniSubtreePreview({
    super.key,
    required this.rootSpec,
    required this.accentColor,
  });

  final NodeTemplateNodeSpec rootSpec;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final isDark = scheme.brightness == Brightness.dark;
    final children = rootSpec.children;
    final visible = children.take(3).toList();
    final overflowCount = children.length - visible.length;
    final slotCount = visible.length + (overflowCount > 0 ? 1 : 0);

    return SizedBox(
      width: 292,
      height: 132,
      child: CustomPaint(
        painter: _MiniBranchPainter(
          branchCount: slotCount,
          color: accentColor.withValues(alpha: isDark ? 0.58 : 0.50),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // 根节点胶囊
            Container(
              width: 124,
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 7),
              decoration: BoxDecoration(
                color: Color.alphaBlend(
                  accentColor.withValues(alpha: isDark ? 0.16 : 0.10),
                  isDark ? colors.surfaceContainerHigh : colors.surface,
                ),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: accentColor.withValues(alpha: isDark ? 0.72 : 0.65),
                  width: 1.3,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (rootSpec.isTask) ...[
                    AetherIcon(
                      AetherIcons.checkBoxOutlineBlank,
                      size: 11,
                      color: accentColor,
                    ),
                    const SizedBox(width: 4),
                  ],
                  Expanded(
                    child: Text(
                      extractPlainFirstLine(rootSpec.title),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        height: 1.25,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  if (rootSpec.isDeliverable) ...[
                    const SizedBox(width: 3),
                    const AetherIcon(
                      AetherIcons.star,
                      size: 10.5,
                      color: Color(0xFFF59E0B),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 24),
            // 右侧子节点列表
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final child in visible)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? colors.surfaceContainerHigh
                            : colors.surface,
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(
                          color: scheme.onSurface.withValues(
                            alpha: isDark ? 0.14 : 0.12,
                          ),
                        ),
                      ),
                      child: Row(
                        children: [
                          AetherIcon(
                            iconForNodeKind(child.kind),
                            size: 11.5,
                            color: child.kind == NodeKind.callout
                                ? describeCalloutTone(
                                    child.payload?.calloutTone,
                                    isDark,
                                  ).color
                                : accentColor,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              extractPlainFirstLine(child.title),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w500,
                                color: scheme.onSurface,
                              ),
                            ),
                          ),
                          if (child.children.isNotEmpty) ...[
                            const SizedBox(width: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: accentColor.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                '+${child.children.length}',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                  color: accentColor,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  if (overflowCount > 0)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: scheme.onSurface.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          '+$overflowCount',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurfaceVariant,
                            fontFeatures: const [
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniBranchPainter extends CustomPainter {
  const _MiniBranchPainter({
    required this.branchCount,
    required this.color,
  });

  final int branchCount;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (branchCount <= 0) return;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    const startX = 124.0;
    const endX = 148.0;
    final startY = size.height / 2;
    for (var i = 0; i < branchCount; i++) {
      final endY = size.height * (i + 1) / (branchCount + 1);
      final path = Path()
        ..moveTo(startX, startY)
        ..cubicTo(
          startX + 14,
          startY,
          endX - 14,
          endY,
          endX,
          endY,
        );
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _MiniBranchPainter oldDelegate) =>
      oldDelegate.branchCount != branchCount || oldDelegate.color != color;
}

/// 预览画廊统一卡片单元：上方微缩舞台，下方标题与可选徽章/简介/操作。
class NodeGalleryTile extends StatelessWidget {
  const NodeGalleryTile({
    super.key,
    required this.preview,
    required this.title,
    this.subtitle,
    this.badge,
    this.trailing,
    this.selected = false,
    this.previewHeight = 104,
    this.onTap,
  });

  final Widget preview;
  final String title;
  final String? subtitle;
  final Widget? badge;
  final Widget? trailing;
  final bool selected;
  final double previewHeight;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final isDark = scheme.brightness == Brightness.dark;
    final bg = selected
        ? Color.alphaBlend(
            scheme.primary.withValues(alpha: isDark ? 0.14 : 0.08),
            colors.surfaceContainerLow,
          )
        : (isDark ? colors.surfaceContainerLow : colors.surface);
    final border = selected
        ? scheme.primary
        : scheme.onSurface.withValues(alpha: isDark ? 0.08 : 0.07);

    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: border,
          width: selected ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NodePreviewMiniStage(
                height: previewHeight,
                child: preview,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                        color: selected ? scheme.primary : scheme.onSurface,
                      ),
                    ),
                  ),
                  if (badge != null) ...[
                    const SizedBox(width: 6),
                    badge!,
                  ],
                  if (trailing != null) ...[
                    const SizedBox(width: 2),
                    trailing!,
                  ],
                ],
              ),
              if (subtitle != null && subtitle!.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
