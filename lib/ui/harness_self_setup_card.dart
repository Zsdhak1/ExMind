import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/harness_prompt_builder.dart';
import '../state/mind_map_controller.dart';

/// 本地 AI Harness 零配置自接入提示词卡片（供设置页与首次上手引导共享）。
class HarnessSelfSetupCard extends StatefulWidget {
  const HarnessSelfSetupCard({
    super.key,
    required this.controller,
    required this.keyPrefix,
    this.cardKey,
    this.title = '零配置接入：复制提示词让本地 Harness 自行接入',
    this.description = '选择本地 AI 工具，复制提示词发给它即可自动写入 MCP 配置并完成自检。',
    this.showClientDescription = false,
    this.collapsiblePreview = true,
    this.previewMaxHeight = 220,
    this.previewBordered = false,
    this.padding = const EdgeInsets.all(12),
    this.spacing = 8,
    this.tagSize = AetherControlSize.small,
    this.copyLabelBuilder,
    this.trailingAction,
  });

  final MindMapController controller;
  final String keyPrefix;
  final Key? cardKey;
  final String title;
  final String? description;
  final bool showClientDescription;
  final bool collapsiblePreview;
  final double previewMaxHeight;
  final bool previewBordered;
  final EdgeInsetsGeometry padding;
  final double spacing;
  final AetherControlSize tagSize;
  final String Function(bool copied)? copyLabelBuilder;
  final Widget? trailingAction;

  @override
  State<HarnessSelfSetupCard> createState() => _HarnessSelfSetupCardState();
}

class _HarnessSelfSetupCardState extends State<HarnessSelfSetupCard> {
  static const List<String> _monoFontFallback = <String>[
    'JetBrains Mono',
    'Cascadia Mono',
    'Geist Mono',
    'Consolas',
    'Roboto Mono',
    'monospace',
  ];

  HarnessClientKind _selectedClient = HarnessClientKind.universal;
  bool _showPreview = false;
  bool _copied = false;

  Future<void> _copyPrompt(BuildContext toastCtx, String prompt) async {
    await Clipboard.setData(ClipboardData(text: prompt));
    if (!mounted) return;
    setState(() => _copied = true);
    if (!toastCtx.mounted) return;
    try {
      AetherToastManager.of(toastCtx).show(
        '已复制 ${_selectedClient.label} 自接入提示词，粘贴给本地 Agent 即可自动配置',
        tone: AetherFeedbackTone.success,
      );
    } catch (_) {
      // 允许组件在未包裹 AetherOverlayHost 的独立单测中安全降级。
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final isDark = scheme.brightness == Brightness.dark;
    final mcpPort = ctrl.mcpActivePort > 0
        ? ctrl.mcpActivePort
        : ctrl.mcpConfiguredPort;
    final prompt = HarnessPromptBuilder.buildSelfSetupPrompt(
      client: _selectedClient,
      mcpEndpointUrl: ctrl.mcpEndpointUrl,
      hookBaseUrl: ctrl.hookBaseUrl,
      mcpPort: mcpPort,
      activeProjectName: ctrl.activeProject?.name,
      authToken: ctrl.mcpAuthToken,
      runtimeDescriptorPath: ctrl.mcpRuntimeDescriptorPath,
    );
    final insetBg = isDark
        ? colors.surfaceContainerHigh
        : colors.surfaceContainerLow;
    final hairline = scheme.onSurface.withValues(alpha: isDark ? 0.06 : 0.07);
    final copyLabel = widget.copyLabelBuilder != null
        ? widget.copyLabelBuilder!(_copied)
        : (_copied ? '已复制自接入提示词' : '一键复制自接入提示词');
    final previewVisible = !widget.collapsiblePreview || _showPreview;

    return Builder(
      builder: (toastCtx) => AetherCard(
        variant: AetherCardVariant.outlined,
        padding: widget.padding,
        magneticHover: false,
        elevateOnHover: false,
        child: Column(
          key: widget.cardKey,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: widget.spacing,
          children: [
            if (widget.title.isNotEmpty)
              Row(
                children: [
                  if (widget.collapsiblePreview) ...[
                    AetherIcon(
                      AetherIcons.bolt,
                      size: 15,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: 6),
                  ],
                  Expanded(
                    child: Text(
                      widget.title,
                      style: TextStyle(
                        fontSize: widget.collapsiblePreview ? 13 : 12.5,
                        fontWeight: FontWeight.w600,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            if (widget.description != null && widget.description!.isNotEmpty)
              Text(
                widget.description!,
                style: TextStyle(
                  fontSize: 11.5,
                  color: colors.onSurfaceVariant,
                ),
              ),
            Wrap(
              spacing: widget.tagSize == AetherControlSize.small ? 6 : 8,
              runSpacing: widget.tagSize == AetherControlSize.small ? 6 : 8,
              children: [
                for (final kind in HarnessClientKind.values)
                  AetherTag(
                    key: ValueKey('${widget.keyPrefix}_harness_client_${kind.name}'),
                    label: kind.shortLabel,
                    size: widget.tagSize,
                    checked: _selectedClient == kind,
                    onPressed: () => setState(() {
                      _selectedClient = kind;
                      _copied = false;
                    }),
                  ),
              ],
            ),
            if (widget.showClientDescription)
              Text(
                '${_selectedClient.description}（目标：${_selectedClient.configTargetHint}）',
                style: TextStyle(
                  fontSize: 12,
                  color: colors.onSurfaceVariant,
                ),
              ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                AetherButton(
                  key: ValueKey('${widget.keyPrefix}_copy_harness_prompt_btn'),
                  label: copyLabel,
                  leadingIcon:
                      _copied ? AetherIcons.check : AetherIcons.contentCopy,
                  variant: AetherButtonVariant.filled,
                  size: AetherControlSize.small,
                  onPressed: () => unawaited(_copyPrompt(toastCtx, prompt)),
                ),
                if (widget.collapsiblePreview)
                  AetherButton(
                    key: ValueKey('${widget.keyPrefix}_toggle_harness_prompt_btn'),
                    label: _showPreview ? '收起提示词预览' : '预览提示词',
                    leadingIcon: _showPreview
                        ? AetherIcons.expandLess
                        : AetherIcons.expandMore,
                    variant: AetherButtonVariant.outlined,
                    tone: AetherTone.neutral,
                    size: AetherControlSize.small,
                    onPressed: () =>
                        setState(() => _showPreview = !_showPreview),
                  ),
                if (widget.trailingAction != null) widget.trailingAction!,
              ],
            ),
            if (previewVisible)
              Container(
                key: ValueKey('${widget.keyPrefix}_harness_prompt_preview'),
                width: double.infinity,
                constraints: BoxConstraints(maxHeight: widget.previewMaxHeight),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: insetBg,
                  borderRadius: BorderRadius.circular(8),
                  border: widget.previewBordered
                      ? Border.all(color: hairline)
                      : null,
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    prompt,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.5,
                      fontFamily: _monoFontFallback.first,
                      fontFamilyFallback: _monoFontFallback,
                      color: colors.onSurface,
                      fontFeatures: const [FontFeature.tabularFigures()],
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
