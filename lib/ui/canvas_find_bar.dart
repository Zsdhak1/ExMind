import 'package:aether_ui/aether_ui.dart';
import 'package:aether_ui/surface_lab.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/mind_node.dart';
import '../state/mind_map_controller.dart';
import 'exmind_tooltip.dart';

/// 画布右上角轻量查找、筛选与替换悬浮条（Ctrl+F 呼出，Esc 关闭，不遮挡中心导图）。
class CanvasFindBar extends StatefulWidget {
  const CanvasFindBar({
    super.key,
    required this.controller,
    required this.onJumpToNode,
    required this.onClose,
    required this.onReplacedToast,
    this.maxWidth,
  });

  final MindMapController controller;
  final ValueChanged<String> onJumpToNode;
  final VoidCallback onClose;
  final ValueChanged<String> onReplacedToast;
  final double? maxWidth;

  @override
  State<CanvasFindBar> createState() => _CanvasFindBarState();
}

class _CanvasFindBarState extends State<CanvasFindBar> {
  final TextEditingController _queryCtrl = TextEditingController();
  final TextEditingController _replaceCtrl = TextEditingController();
  final FocusNode _queryFocus = FocusNode();

  bool _showReplace = false;
  List<String> _matches = const <String>[];
  int _activeIndex = -1;

  @override
  void initState() {
    super.initState();
    _queryCtrl.addListener(_recomputeMatches);
    widget.controller.addListener(_onControllerChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _queryFocus.requestFocus();
        if (widget.controller.hasActiveSpotlightFilter) {
          _recomputeMatches(jumpToActive: false);
        }
      }
    });
  }

  @override
  void didUpdateWidget(covariant CanvasFindBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
  }

  void _onControllerChanged() {
    if (!mounted) return;
    _recomputeMatches(jumpToActive: false, notifySearchHighlights: false);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    // 仅清除临时文本搜索高亮；聚光灯标签/优先级/状态筛选保留在控制器中，关闭查找条后持续生效。
    widget.controller.clearSearchHighlights();
    _queryCtrl.dispose();
    _replaceCtrl.dispose();
    _queryFocus.dispose();
    super.dispose();
  }

  bool get _hasTextQuery => _queryCtrl.text.trim().isNotEmpty;

  bool get _hasActiveCriteria =>
      _hasTextQuery || widget.controller.hasActiveSpotlightFilter;

  void _recomputeMatches({
    bool jumpToActive = true,
    bool notifySearchHighlights = true,
  }) {
    final ctrl = widget.controller;
    if (!_hasActiveCriteria) {
      if (_matches.isNotEmpty || _activeIndex != -1) {
        setState(() {
          _matches = const <String>[];
          _activeIndex = -1;
        });
      }
      if (notifySearchHighlights) {
        ctrl.clearSearchHighlights();
      }
      return;
    }

    final found = ctrl.findMatchingNodeIds(
      _queryCtrl.text,
      filter: ctrl.spotlightFilter,
      tags: ctrl.spotlightTags,
      priorities: ctrl.spotlightPriorities,
    );
    var nextIdx = _activeIndex;
    if (found.isEmpty) {
      nextIdx = -1;
    } else if (nextIdx < 0 || nextIdx >= found.length) {
      nextIdx = 0;
    }
    setState(() {
      _matches = found;
      _activeIndex = nextIdx;
    });
    final activeId = nextIdx >= 0 ? found[nextIdx] : null;
    if (notifySearchHighlights) {
      if (_hasTextQuery) {
        ctrl.setSearchHighlights(
          found.toSet(),
          activeId: activeId,
        );
      } else {
        ctrl.clearSearchHighlights();
      }
    }
    if (jumpToActive && activeId != null) {
      widget.onJumpToNode(activeId);
    }
  }

  void _stepMatch(int delta) {
    if (_matches.isEmpty) return;
    final nextIdx = (_activeIndex + delta) % _matches.length;
    final normalized = nextIdx < 0 ? nextIdx + _matches.length : nextIdx;
    setState(() => _activeIndex = normalized);
    final activeId = _matches[normalized];
    if (_hasTextQuery) {
      widget.controller.setSearchHighlights(
        _matches.toSet(),
        activeId: activeId,
      );
    }
    widget.onJumpToNode(activeId);
  }

  void _replaceCurrent() {
    final q = _queryCtrl.text;
    if (q.isEmpty || _activeIndex < 0 || _activeIndex >= _matches.length) {
      return;
    }
    final targetId = _matches[_activeIndex];
    if (widget.controller.replaceInNodeTitle(targetId, q, _replaceCtrl.text)) {
      widget.onReplacedToast('已替换当前节点文字');
      _recomputeMatches(jumpToActive: true);
    }
  }

  void _replaceAll() {
    final q = _queryCtrl.text;
    if (q.isEmpty) return;
    final count = widget.controller.replaceAllInTitles(
      q,
      _replaceCtrl.text,
      filter: widget.controller.spotlightFilter,
    );
    if (count > 0) {
      widget.onReplacedToast('已批量替换 $count 个节点（Ctrl+Z 可一步撤销）');
      _recomputeMatches(jumpToActive: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final isDark = scheme.brightness == Brightness.dark;
    final lab = AetherSurfaceLab.maybeOf(context);
    final line = AetherTheme.layoutOf(context).hairline;
    final surfaceFill =
        isDark ? colors.surfaceContainerHigh : colors.surfaceContainerLowest;
    final screenCap = (MediaQuery.sizeOf(context).width - 24.0)
        .clamp(220.0, 344.0);
    final barWidth = widget.maxWidth == null
        ? screenCap
        : widget.maxWidth!.clamp(220.0, 344.0);

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): widget.onClose,
      },
      child: AetherSurfaceBox(
        key: const ValueKey('canvas_find_bar'),
        lab: lab,
        borderRadius: BorderRadius.circular(12),
        fill: surfaceFill,
        borderColor: colors.outlineVariant,
        borderWidth: line,
        elevation: 2,
        height: 1.5,
        child: Material(
          type: MaterialType.transparency,
          child: SizedBox(
            width: barWidth,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 第一行：搜索输入 + 计数 + 上/下一个 + 替换展开 + 关闭
                  Row(
                    children: [
                      AetherIcon(
                        AetherIcons.search,
                        size: 15,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Focus(
                          onKeyEvent: (_, event) {
                            if (event is KeyDownEvent) {
                              if (event.logicalKey ==
                                  LogicalKeyboardKey.escape) {
                                widget.onClose();
                                return KeyEventResult.handled;
                              }
                              if (event.logicalKey ==
                                      LogicalKeyboardKey.enter ||
                                  event.logicalKey ==
                                      LogicalKeyboardKey.numpadEnter) {
                                final shift =
                                    HardwareKeyboard.instance.isShiftPressed;
                                _stepMatch(shift ? -1 : 1);
                                return KeyEventResult.handled;
                              }
                            }
                            return KeyEventResult.ignored;
                          },
                          child: TextField(
                            key: const ValueKey('canvas_find_input'),
                            controller: _queryCtrl,
                            focusNode: _queryFocus,
                            style: TextStyle(
                              fontSize: 13,
                              color: colors.onSurface,
                            ),
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: '查找节点标题或备注...',
                              hintStyle: TextStyle(
                                fontSize: 12.5,
                                color: scheme.onSurfaceVariant
                                    .withValues(alpha: 0.72),
                              ),
                              border: InputBorder.none,
                              contentPadding:
                                  const EdgeInsets.symmetric(vertical: 4),
                            ),
                          ),
                        ),
                      ),
                      if (_hasActiveCriteria)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Text(
                            key: const ValueKey('canvas_find_counter'),
                            _matches.isEmpty
                                ? '0/0'
                                : '${_activeIndex + 1}/${_matches.length}',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: _matches.isEmpty
                                  ? scheme.error
                                  : scheme.onSurfaceVariant,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ExMindTooltip(
                        message: '上一个 (Shift+Enter)',
                        child: AetherIconButton(
                          key: const ValueKey('canvas_find_prev_btn'),
                          icon: AetherIcons.expandLess,
                          semanticLabel: '上一个',
                          size: AetherControlSize.small,
                          flat: true,
                          onPressed:
                              _matches.isEmpty ? null : () => _stepMatch(-1),
                        ),
                      ),
                      ExMindTooltip(
                        message: '下一个 (Enter)',
                        child: AetherIconButton(
                          key: const ValueKey('canvas_find_next_btn'),
                          icon: AetherIcons.expandMore,
                          semanticLabel: '下一个',
                          size: AetherControlSize.small,
                          flat: true,
                          onPressed:
                              _matches.isEmpty ? null : () => _stepMatch(1),
                        ),
                      ),
                      ExMindTooltip(
                        message: _showReplace ? '收起替换' : '展开替换',
                        child: AetherIconButton(
                          key: const ValueKey('canvas_toggle_replace_btn'),
                          icon: AetherIcons.findReplace,
                          semanticLabel: _showReplace ? '收起替换' : '展开替换',
                          size: AetherControlSize.small,
                          flat: true,
                          selected: _showReplace,
                          tone: _showReplace
                              ? AetherTone.primary
                              : AetherTone.neutral,
                          onPressed: () =>
                              setState(() => _showReplace = !_showReplace),
                        ),
                      ),
                      ExMindTooltip(
                        message: '关闭 (Esc)',
                        child: AetherIconButton(
                          key: const ValueKey('canvas_find_close_btn'),
                          icon: AetherIcons.close,
                          semanticLabel: '关闭查找条',
                          size: AetherControlSize.small,
                          flat: true,
                          onPressed: widget.onClose,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  // 第二行：类型与状态快筛芯片
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      spacing: 5,
                      children: [
                        for (final entry in const <(CanvasNodeFilter, String)>[
                          (CanvasNodeFilter.all, '全部'),
                          (CanvasNodeFilter.undoneTasks, '未完成'),
                          (CanvasNodeFilter.deliverables, '交付物'),
                          (CanvasNodeFilter.media, '图片/文件'),
                          (CanvasNodeFilter.floating, '自由节点'),
                        ])
                          AetherTag(
                            key: ValueKey('canvas_filter_${entry.$1.name}'),
                            label: entry.$2,
                            checked:
                                widget.controller.spotlightFilter == entry.$1,
                            showCheckmark: false,
                            size: AetherControlSize.small,
                            onChanged: (_) {
                              widget.controller.setSpotlightFilter(entry.$1);
                              _recomputeMatches(jumpToActive: true);
                            },
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  // 第三行：优先级聚光芯片 + 淡化/隔离模式切换 + 清除聚光
                  Row(
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            spacing: 5,
                            children: [
                              for (final p in NodePriority.values)
                                AetherTag(
                                  key: ValueKey('canvas_priority_${p.name}'),
                                  label: p.shortLabel,
                                  checked: widget.controller.spotlightPriorities
                                      .contains(p),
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
                                  onChanged: (_) {
                                    widget.controller.toggleSpotlightPriority(p);
                                    _recomputeMatches(jumpToActive: true);
                                  },
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      SizedBox(
                        width: 100,
                        child: AetherSegmentedControl<SpotlightDisplayMode>(
                          key: const ValueKey('canvas_spotlight_mode_segmented'),
                          size: AetherControlSize.small,
                          value: widget.controller.spotlightDisplayMode,
                          segments: const [
                            AetherSegment<SpotlightDisplayMode>(
                              value: SpotlightDisplayMode.dim,
                              label: '淡化',
                            ),
                            AetherSegment<SpotlightDisplayMode>(
                              value: SpotlightDisplayMode.isolate,
                              label: '隔离',
                            ),
                          ],
                          onChanged: widget.controller.setSpotlightDisplayMode,
                        ),
                      ),
                      if (widget.controller.hasActiveSpotlightFilter) ...[
                        const SizedBox(width: 2),
                        ExMindTooltip(
                          message: '清除聚光筛选',
                          child: AetherIconButton(
                            key: const ValueKey('canvas_spotlight_clear_btn'),
                            icon: AetherIcons.close,
                            semanticLabel: '清除聚光筛选',
                            size: AetherControlSize.small,
                            flat: true,
                            onPressed: () {
                              widget.controller.clearSpotlightFilters();
                              _recomputeMatches(jumpToActive: false);
                            },
                          ),
                        ),
                      ],
                    ],
                  ),
                  // 可选标签行：当前画布存在标签或已激活标签筛选时展示
                  () {
                    final allTags = <String>{
                      ...widget.controller.collectActiveSheetTags(),
                      ...widget.controller.spotlightTags,
                    }.toList()
                      ..sort();
                    if (allTags.isEmpty) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          spacing: 5,
                          children: [
                            for (final tag in allTags)
                              AetherTag(
                                key: ValueKey('canvas_tag_filter_$tag'),
                                label: '#$tag',
                                checked: widget.controller.spotlightTags
                                    .contains(tag),
                                showCheckmark: false,
                                pill: true,
                                size: AetherControlSize.small,
                                onChanged: (_) {
                                  widget.controller.toggleSpotlightTag(tag);
                                  _recomputeMatches(jumpToActive: true);
                                },
                              ),
                          ],
                        ),
                      ),
                    );
                  }(),
                  // 第三行（可选展开）：替换输入 + 单个替换 / 全部替换
                  if (_showReplace) ...[
                    const SizedBox(height: 6),
                    const AetherDivider(),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: AetherTextField(
                            key: const ValueKey('canvas_replace_input'),
                            controller: _replaceCtrl,
                            size: AetherControlSize.small,
                            hintText: '替换为...',
                            clearOnEscape: false,
                          ),
                        ),
                        const SizedBox(width: 6),
                        AetherButton(
                          key: const ValueKey('canvas_replace_one_btn'),
                          label: '替换',
                          variant: AetherButtonVariant.text,
                          tone: AetherTone.neutral,
                          size: AetherControlSize.small,
                          onPressed: _matches.isEmpty || _queryCtrl.text.isEmpty
                              ? null
                              : _replaceCurrent,
                        ),
                        const SizedBox(width: 4),
                        AetherButton(
                          key: const ValueKey('canvas_replace_all_btn'),
                          label: '全部',
                          variant: AetherButtonVariant.tonal,
                          size: AetherControlSize.small,
                          onPressed: _matches.isEmpty || _queryCtrl.text.isEmpty
                              ? null
                              : _replaceAll,
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 关闭查找条后仍在画布右上角常驻的聚光灯状态胶囊（支持切换淡化/隔离、重开筛选或一键清除）。
class CanvasSpotlightBanner extends StatelessWidget {
  const CanvasSpotlightBanner({
    super.key,
    required this.controller,
    required this.onOpenFindBar,
  });

  final MindMapController controller;
  final VoidCallback onOpenFindBar;

  String _describeFilters() {
    final parts = <String>[];
    switch (controller.spotlightFilter) {
      case CanvasNodeFilter.all:
        break;
      case CanvasNodeFilter.undoneTasks:
        parts.add('未完成');
      case CanvasNodeFilter.deliverables:
        parts.add('交付物');
      case CanvasNodeFilter.media:
        parts.add('图片/文件');
      case CanvasNodeFilter.floating:
        parts.add('自由节点');
    }
    for (final p in controller.spotlightPriorities) {
      parts.add(p.shortLabel);
    }
    for (final t in controller.spotlightTags) {
      parts.add('#$t');
    }
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final scheme = colors.scheme;
    final isDark = scheme.brightness == Brightness.dark;
    final lab = AetherSurfaceLab.maybeOf(context);
    final line = AetherTheme.layoutOf(context).hairline;
    final matchCount = controller.computeSpotlightMatchedNodeIds().length;
    final isIsolate =
        controller.spotlightDisplayMode == SpotlightDisplayMode.isolate;

    return AetherSurfaceBox(
      key: const ValueKey('canvas_spotlight_banner'),
      lab: lab,
      borderRadius: BorderRadius.circular(99),
      fill: isDark ? colors.surfaceContainerHigh : colors.surfaceContainerLowest,
      borderColor: colors.primary.withValues(alpha: 0.42),
      borderWidth: line,
      elevation: 2,
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 6, 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AetherIcon(
                AetherIcons.filterList,
                size: 14,
                color: colors.primary,
              ),
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 180),
                child: Text(
                  '${_describeFilters()} ($matchCount)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              AetherTag(
                key: const ValueKey('canvas_spotlight_banner_mode_btn'),
                label: isIsolate ? '隔离' : '淡化',
                checked: isIsolate,
                showCheckmark: false,
                pill: true,
                size: AetherControlSize.small,
                onChanged: (_) => controller.setSpotlightDisplayMode(
                  isIsolate
                      ? SpotlightDisplayMode.dim
                      : SpotlightDisplayMode.isolate,
                ),
              ),
              const SizedBox(width: 2),
              ExMindTooltip(
                message: '展开筛选条',
                child: AetherIconButton(
                  key: const ValueKey('canvas_spotlight_reopen_btn'),
                  icon: AetherIcons.tune,
                  semanticLabel: '展开筛选条',
                  size: AetherControlSize.small,
                  flat: true,
                  onPressed: onOpenFindBar,
                ),
              ),
              ExMindTooltip(
                message: '清除聚光筛选',
                child: AetherIconButton(
                  key: const ValueKey('canvas_spotlight_banner_clear_btn'),
                  icon: AetherIcons.close,
                  semanticLabel: '清除聚光筛选',
                  size: AetherControlSize.small,
                  flat: true,
                  onPressed: controller.clearSpotlightFilters,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 专注当前分支（Drill Down）顶部居中面包屑导航条（基于 AUI `AetherFloatingBar` + `AetherBreadcrumbBar`）。
class DrillDownBreadcrumbBar extends StatelessWidget {
  const DrillDownBreadcrumbBar({
    super.key,
    required this.breadcrumb,
    required this.onSelectAncestor,
    required this.onExit,
  });

  final List<MindNode> breadcrumb;
  final ValueChanged<String> onSelectAncestor;
  final VoidCallback onExit;

  double _measureBreadcrumbsWidth(
    BuildContext context,
    List<String> labels,
  ) {
    final style = Theme.of(context).textTheme.labelLarge!;
    final dir = Directionality.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    var total = 0.0;
    for (var i = 0; i < labels.length; i++) {
      final tp = TextPainter(
        text: TextSpan(text: labels[i], style: style),
        textDirection: dir,
        textScaler: textScaler,
        maxLines: 1,
      )..layout();
      total += tp.width + 20;
      tp.dispose();
      if (i > 0) total += 20;
    }
    return total.ceilToDouble();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final metrics = AetherTheme.metricsOf(context);
    final labels = [
      for (final node in breadcrumb)
        node.title.replaceAll('\n', ' ').trim().isEmpty
            ? '未命名'
            : node.title.replaceAll('\n', ' ').trim(),
    ];
    final screenW = MediaQuery.sizeOf(context).width;
    final baseBarHeight = metrics.controlHeight + 6;
    final labelStyle = Theme.of(context).textTheme.labelLarge;
    final scaledLineHeight =
        MediaQuery.textScalerOf(context).scale(labelStyle?.fontSize ?? 14.0) *
        (labelStyle?.height ?? 1.4);
    final barHeight = scaledLineHeight + 12.0 > baseBarHeight
        ? (scaledLineHeight + 12.0).ceilToDouble()
        : baseBarHeight;

    return LayoutBuilder(
      builder: (context, constraints) {
        final availW =
            constraints.hasBoundedWidth && constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : screenW;
        final compact = availW < 480.0;
        final maxAllowed =
            (availW * (compact ? 0.44 : 0.45)).clamp(110.0, 480.0);
        final breadcrumbWidth =
            _measureBreadcrumbsWidth(context, labels).clamp(64.0, maxAllowed);

        return ConstrainedBox(
          constraints: BoxConstraints(maxWidth: availW),
          child: AetherFloatingBar(
            key: const ValueKey('drill_down_banner'),
            pill: true,
            height: barHeight,
            elevation: 2,
            spacing: 6,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            children: [
              AetherIcon(
                AetherIcons.fullscreen,
                size: 14,
                color: colors.primary,
              ),
              Flexible(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: breadcrumbWidth),
                  child: AetherBreadcrumbBar(
                    items: labels,
                    onChanged: (idx) {
                      if (idx >= 0 && idx < breadcrumb.length - 1) {
                        onSelectAncestor(breadcrumb[idx].id);
                      }
                    },
                  ),
                ),
              ),
              Flexible(
                child: AetherButton(
                  key: const ValueKey('exit_drill_down_btn'),
                  label: compact ? '返回全图' : '返回全图 (Esc)',
                  variant: AetherButtonVariant.tonal,
                  tone: AetherTone.neutral,
                  size: AetherControlSize.small,
                  onPressed: onExit,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
