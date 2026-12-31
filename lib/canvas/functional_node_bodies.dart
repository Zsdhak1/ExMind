import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/mind_node.dart';
import '../theme/contrast_colors.dart';
import '../ui/exmind_tooltip.dart';
import 'markdown_node_content.dart';
import 'rich_node_body.dart';

/// 决策/标注卡的语义色与中文标签映射（遵循去 AI 味低饱和语义规范）。
({String label, Color color, AetherIconName icon}) describeCalloutTone(
  String? tone,
  bool isDark,
) {
  return switch (tone) {
    'risk' => (
        label: '风险',
        color: isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
        icon: AetherIcons.warning,
      ),
    'blocked' => (
        label: '阻塞',
        color: isDark ? const Color(0xFFF87171) : const Color(0xFFBE123C),
        icon: AetherIcons.block,
      ),
    'idea' => (
        label: '灵感',
        color: isDark ? const Color(0xFF34D399) : const Color(0xFF047857),
        icon: AetherIcons.lightbulb,
      ),
    _ => (
        label: '决策',
        color: isDark ? const Color(0xFF60A5FA) : const Color(0xFF1D4ED8),
        icon: AetherIcons.checkCircle,
      ),
  };
}

/// 1. 微型清单节点主体（单节点内直接勾选待办，自动计入父节点进度与项目 Todo 聚合，支持一键收起收纳）。
class ChecklistNodeBody extends StatelessWidget {
  const ChecklistNodeBody({
    super.key,
    required this.node,
    required this.accentColor,
    required this.textColor,
    required this.isInverted,
    this.surfaceColor,
    required this.onToggleContentCollapsed,
    required this.onToggleItem,
    required this.onEditContent,
  });

  final MindNode node;
  final Color accentColor;
  final Color textColor;
  final bool isInverted;
  final Color? surfaceColor;
  final VoidCallback onToggleContentCollapsed;
  final ValueChanged<String> onToggleItem;
  final VoidCallback onEditContent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final items = node.payload?.checklistItems ?? const <NodeChecklistItem>[];
    final doneCount = items.where((e) => e.isDone).length;
    final fg = isInverted ? textColor : scheme.onSurface;
    final mutedFg = isInverted
        ? (surfaceColor != null
            ? ExMindContrast.resolveMutedInk(
                textColor,
                surfaceColor!,
                alpha: 0.78,
              )
            : textColor.withValues(alpha: 0.78))
        : (surfaceColor != null
            ? ExMindContrast.onBackdrop(
                scheme.onSurfaceVariant,
                surfaceColor!,
              )
            : scheme.onSurfaceVariant);
    final checkAccent = isInverted
        ? textColor
        : (surfaceColor != null
            ? ExMindContrast.ensureGraphicalContrast(accentColor, surfaceColor!)
            : accentColor);
    final checkMarkColor = ExMindContrast.onNodeFill(checkAccent);
    final doneItemFg = surfaceColor != null
        ? ExMindContrast.resolveMutedInk(fg, surfaceColor!, alpha: 0.72)
        : mutedFg.withValues(alpha: 0.72);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 24,
          child: Row(
            children: [
              AetherIcon(
                iconForNodeKind(NodeKind.checklist),
                size: 13.5,
                color: checkAccent,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  node.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
              ),
              Text(
                '$doneCount/${items.length}',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: mutedFg,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 4),
              _SmallActionIcon(
                tooltip: '编辑清单项',
                icon: AetherIcons.edit,
                color: mutedFg,
                onTap: onEditContent,
              ),
              _SmallActionIcon(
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
        if (items.isEmpty)
          GestureDetector(
            onTap: onEditContent,
            child: Text(
              '点击右上角编辑添加清单项',
              style: TextStyle(fontSize: 11.5, color: mutedFg),
            ),
          )
        else
          Expanded(
            child: ListView.separated(
              padding: EdgeInsets.zero,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: items.length > 6 ? 6 : items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 4),
              itemBuilder: (_, idx) {
                final item = items[idx];
                return InkWell(
                  key: ValueKey('chk_${node.id}_${item.id}'),
                  onTap: () => onToggleItem(item.id),
                  borderRadius: BorderRadius.circular(5),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 1.5),
                    child: Row(
                      children: [
                        Container(
                          width: 14,
                          height: 14,
                          decoration: BoxDecoration(
                            color: item.isDone ? checkAccent : Colors.transparent,
                            borderRadius: BorderRadius.circular(3.5),
                            border: Border.all(
                              color: item.isDone
                                  ? checkAccent
                                  : mutedFg.withValues(alpha: 0.65),
                              width: 1.3,
                            ),
                          ),
                          child: item.isDone
                              ? AetherIcon(
                                  AetherIcons.check,
                                  size: 10,
                                  color: checkMarkColor,
                                )
                              : null,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            item.text,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: item.isDone ? doneItemFg : fg,
                              decoration: item.isDone
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        if (items.length > 6)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              '还有 ${items.length - 6} 项（点击编辑查看全部）',
              style: TextStyle(
                fontSize: 10.5,
                color: mutedFg,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
      ],
    );
  }
}

/// 2. 代码 / 命令片段节点主体（语言标识 + 等宽代码展示 + 一键复制 + 一键收起收纳）。
class CodeNodeBody extends StatelessWidget {
  const CodeNodeBody({
    super.key,
    required this.node,
    required this.accentColor,
    required this.textColor,
    required this.isInverted,
    required this.onToggleContentCollapsed,
    required this.onEditContent,
    required this.onCopiedToast,
  });

  final MindNode node;
  final Color accentColor;
  final Color textColor;
  final bool isInverted;
  final VoidCallback onToggleContentCollapsed;
  final VoidCallback onEditContent;
  final VoidCallback onCopiedToast;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final payload = node.payload;
    final lang = (payload?.codeLanguage?.trim().isNotEmpty ?? false)
        ? payload!.codeLanguage!.trim()
        : 'text';
    final code = payload?.codeContent ?? '';

    final fg = isInverted ? textColor : scheme.onSurface;
    final mutedFg =
        isInverted ? textColor.withValues(alpha: 0.78) : scheme.onSurfaceVariant;
    final codeBg = isDark
        ? Colors.black.withValues(alpha: 0.30)
        : scheme.onSurface.withValues(alpha: 0.05);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 24,
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                decoration: BoxDecoration(
                  color: (isInverted ? textColor : accentColor)
                      .withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  lang.toUpperCase(),
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: isInverted ? textColor : accentColor,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  node.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
              ),
              _SmallActionIcon(
                key: ValueKey('copy_code_${node.id}'),
                tooltip: '复制代码片段',
                icon: AetherIcons.contentCopy,
                color: mutedFg,
                onTap: () {
                  Clipboard.setData(ClipboardData(text: code));
                  onCopiedToast();
                },
              ),
              _SmallActionIcon(
                tooltip: '编辑代码',
                icon: AetherIcons.edit,
                color: mutedFg,
                onTap: onEditContent,
              ),
              _SmallActionIcon(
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
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: codeBg,
              borderRadius: BorderRadius.circular(7),
            ),
            child: Text(
              code.trim().isEmpty ? '// 点击右上角编辑输入代码或命令' : code,
              maxLines: 8,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                height: 1.42,
                fontFamily: 'Consolas',
                fontFamilyFallback: const ['JetBrains Mono', 'monospace'],
                color: code.trim().isEmpty ? mutedFg : fg,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 3. 网页书签节点主体（域名微标 + 标题 + 摘要 + 直开浏览器 + 一键收起收纳）。
class LinkNodeBody extends StatelessWidget {
  const LinkNodeBody({
    super.key,
    required this.node,
    required this.accentColor,
    required this.textColor,
    required this.isInverted,
    required this.onToggleContentCollapsed,
    required this.onOpenLink,
    required this.onEditContent,
  });

  final MindNode node;
  final Color accentColor;
  final Color textColor;
  final bool isInverted;
  final VoidCallback onToggleContentCollapsed;
  final VoidCallback onOpenLink;
  final VoidCallback onEditContent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final payload = node.payload;
    final url = payload?.linkUrl?.trim() ?? '';
    final domain = (payload?.linkDomain?.trim().isNotEmpty ?? false)
        ? payload!.linkDomain!.trim()
        : (Uri.tryParse(url)?.host ?? '网页链接');
    final desc = payload?.linkDescription?.trim() ?? '';

    final fg = isInverted ? textColor : scheme.onSurface;
    final mutedFg =
        isInverted ? textColor.withValues(alpha: 0.78) : scheme.onSurfaceVariant;
    final linkColor = isInverted ? textColor : accentColor;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 22,
          child: Row(
            children: [
              AetherIcon(AetherIcons.link, size: 13.5, color: linkColor),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  domain.isEmpty ? '网页书签' : domain,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: linkColor,
                  ),
                ),
              ),
              _SmallActionIcon(
                tooltip: '在浏览器打开',
                icon: AetherIcons.openInNew,
                color: linkColor,
                onTap: onOpenLink,
              ),
              _SmallActionIcon(
                tooltip: '编辑书签',
                icon: AetherIcons.edit,
                color: mutedFg,
                onTap: onEditContent,
              ),
              _SmallActionIcon(
                key: ValueKey('toggle_content_collapse_${node.id}'),
                tooltip: '收起收纳 (Alt+E)',
                icon: AetherIcons.expandLess,
                color: mutedFg,
                onTap: onToggleContentCollapsed,
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Text(
          node.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: fg,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          desc.isNotEmpty ? desc : (url.isNotEmpty ? url : '点击编辑填写网址'),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11,
            height: 1.35,
            color: mutedFg,
          ),
        ),
      ],
    );
  }
}

/// 4. 关键指标节点主体（大号等宽数值 + 单位 + 目标进度条 + 一键收起收纳）。
class MetricNodeBody extends StatelessWidget {
  const MetricNodeBody({
    super.key,
    required this.node,
    required this.accentColor,
    required this.textColor,
    required this.isInverted,
    required this.onToggleContentCollapsed,
    required this.onEditContent,
  });

  final MindNode node;
  final Color accentColor;
  final Color textColor;
  final bool isInverted;
  final VoidCallback onToggleContentCollapsed;
  final VoidCallback onEditContent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final payload = node.payload;
    final val = payload?.metricValue?.trim() ?? '0';
    final target = payload?.metricTarget?.trim() ?? '';
    final unit = payload?.metricUnit?.trim() ?? '';
    final progress = payload?.metricProgress?.clamp(0.0, 1.0);

    final fg = isInverted ? textColor : scheme.onSurface;
    final mutedFg =
        isInverted ? textColor.withValues(alpha: 0.78) : scheme.onSurfaceVariant;
    final barAccent = isInverted ? textColor : accentColor;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox(
          height: 22,
          child: Row(
            children: [
              AetherIcon(AetherIcons.monitoring, size: 13.5, color: barAccent),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  node.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: mutedFg,
                  ),
                ),
              ),
              _SmallActionIcon(
                tooltip: '编辑指标',
                icon: AetherIcons.edit,
                color: mutedFg,
                onTap: onEditContent,
              ),
              _SmallActionIcon(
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
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Flexible(
              child: Text(
                val,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                  color: fg,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            if (unit.isNotEmpty) ...[
              const SizedBox(width: 4),
              Text(
                unit,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: mutedFg,
                ),
              ),
            ],
            if (target.isNotEmpty) ...[
              const SizedBox(width: 8),
              Text(
                '/ 目标 $target',
                style: TextStyle(
                  fontSize: 11,
                  color: mutedFg,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ],
        ),
        if (progress != null) ...[
          const SizedBox(height: 8),
          AetherProgressBar(
            value: progress,
            color: barAccent,
            trackColor:
                (isInverted ? textColor : scheme.onSurface).withValues(alpha: 0.10),
            height: 4,
            showStopIndicator: false,
          ),
        ],
      ],
    );
  }
}

/// 5. 决策 / 风险 / 阻塞 / 灵感 标注卡主体（低饱和语义色标 + 正文摘要 + 一键收起收纳）。
class CalloutNodeBody extends StatelessWidget {
  const CalloutNodeBody({
    super.key,
    required this.node,
    required this.textColor,
    required this.isInverted,
    this.surfaceColor,
    this.isDarkFill,
    required this.onToggleContentCollapsed,
    required this.onEditContent,
  });

  final MindNode node;
  final Color textColor;
  final bool isInverted;
  final Color? surfaceColor;
  final bool? isDarkFill;
  final VoidCallback onToggleContentCollapsed;
  final VoidCallback onEditContent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final toneInfo = describeCalloutTone(node.payload?.calloutTone, isDark);
    final fg = isInverted ? textColor : scheme.onSurface;
    final mutedFg = isInverted
        ? (surfaceColor != null
            ? ExMindContrast.resolveMutedInk(
                textColor,
                surfaceColor!,
                alpha: 0.78,
              )
            : textColor.withValues(alpha: 0.78))
        : (surfaceColor != null
            ? ExMindContrast.onBackdrop(
                scheme.onSurfaceVariant,
                surfaceColor!,
              )
            : scheme.onSurfaceVariant);
    final badgeFg = isInverted ? textColor : toneInfo.color;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 24,
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: badgeFg.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AetherIcon(toneInfo.icon, size: 11.5, color: badgeFg),
                    const SizedBox(width: 3),
                    Text(
                      toneInfo.label,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: badgeFg,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  node.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
              ),
              _SmallActionIcon(
                tooltip: '编辑标注',
                icon: AetherIcons.edit,
                color: mutedFg,
                onTap: onEditContent,
              ),
              _SmallActionIcon(
                key: ValueKey('toggle_content_collapse_${node.id}'),
                tooltip: '收起收纳 (Alt+E)',
                icon: AetherIcons.expandLess,
                color: mutedFg,
                onTap: onToggleContentCollapsed,
              ),
            ],
          ),
        ),
        const SizedBox(height: 5),
        if (node.note.trim().isNotEmpty)
          Expanded(
            child: ClipRect(
              child: SingleChildScrollView(
                physics: const NeverScrollableScrollPhysics(),
                child: MarkdownNodeContent(
                  source: node.note.trim(),
                  baseStyle: TextStyle(
                    fontSize: 11.5,
                    height: 1.4,
                    color: mutedFg,
                  ),
                  accentColor: badgeFg,
                  isInverted: isInverted,
                  surfaceColor: surfaceColor,
                  isDarkFill: isDarkFill,
                ),
              ),
            ),
          )
        else
          Text(
            '点击右上角编辑填写决策依据或风险说明',
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.4,
              color: mutedFg.withValues(alpha: 0.7),
            ),
          ),
      ],
    );
  }
}

class _SmallActionIcon extends StatelessWidget {
  const _SmallActionIcon({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String tooltip;
  final AetherIconName icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ExMindTooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(5),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: AetherIcon(icon, size: 13.5, color: color),
        ),
      ),
    );
  }
}
