part of 'navigation.dart';

@immutable
class AetherNavigationItem {
  const AetherNavigationItem(
    this.label,
    this.icon, {
    this.badge,
    this.section,
    this.tooltip,
    this.shortcut,
    this.enabled = true,
  });
  final String label;
  final AetherIconName icon;
  final Widget? badge;
  final String? section, tooltip, shortcut;
  final bool enabled;

  Widget glyph(
    BuildContext context,
    bool selected, {
    bool hovered = false,
    bool itemEnabled = true,
    Color? selectedColor,
  }) {
    final c = AetherTheme.colorsOf(context);
    final color = !itemEnabled
        ? c.outline
        : selected
        ? (selectedColor ?? c.onSecondaryContainer)
        : (hovered ? c.onSurface : c.onSurfaceVariant);
    final iconWidget = AetherIcon(
      icon,
      filled: selected,
      size: AetherTheme.metricsOf(context).iconSizeNav,
      color: color,
      semanticLabel: label,
    );
    return badge == null
        ? iconWidget
        : AetherBadge.anchor(child: iconWidget, badge: badge!);
  }
}

class AetherNavigationRail extends StatefulWidget {
  const AetherNavigationRail({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onChanged,
    this.expanded = false,
    this.header,
    this.footer,
    this.title,
    this.subtitle,
    this.brandIcon,
    this.collapsible = false,
    this.onExpandedChanged,
    this.tone = AetherTone.primary,
    this.showActiveAccent = true,
    this.showTooltipsWhenCollapsed = true,
    this.dragToSwitch = true,
    this.enabled = true,
  });
  final List<AetherNavigationItem> items;
  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final ValueChanged<bool>? onExpandedChanged;
  final bool expanded,
      collapsible,
      showActiveAccent,
      showTooltipsWhenCollapsed,
      dragToSwitch,
      enabled;
  final Widget? header, footer;
  final String? title, subtitle;
  final AetherIconName? brandIcon;
  final AetherTone tone;
  @override
  State<AetherNavigationRail> createState() => _Rail();
}

class _Rail extends State<AetherNavigationRail> {
  late final progress = AetherTimedScalar(widget.expanded ? 1 : 0);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    progress.reduceMotion = AetherTheme.motionOf(context).reduceMotion;
  }

  @override
  void didUpdateWidget(AetherNavigationRail old) {
    super.didUpdateWidget(old);
    if (old.expanded != widget.expanded) {
      progress.animateTo(
        widget.expanded ? 1 : 0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void dispose() {
    progress.dispose();
    super.dispose();
  }

  Widget _buildDefaultHeader(
    BuildContext context,
    double width,
    double collapsedW,
    double labelOpacity,
    AetherColorPalette c,
    AetherShapeTokens shapes,
  ) {
    final accent = _navAccent(c, widget.tone);
    final innerW = math.max(24.0, collapsedW - 20.0);
    final headerW = math.max(24.0, width - 20.0);
    final p = progress.value.clamp(0.0, 1.0);
    final toggleSize = 28.0;
    final toggleX =
        ((innerW - toggleSize) * 0.5) * (1.0 - p) + (headerW - toggleSize) * p;
    final showBrand =
        widget.brandIcon != null && (!widget.collapsible || p > 0.08);
    final showTitle =
        ((widget.title?.isNotEmpty ?? false) ||
            (widget.subtitle?.isNotEmpty ?? false)) &&
        (!widget.collapsible || p > 0.12);
    final toggleLeftLimit = widget.collapsible ? toggleX : headerW;
    final titleX = innerW + 2;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
      child: SizedBox(
        height: 36,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            if (showBrand)
              Positioned(
                left: ((innerW - 28) * 0.5).roundToDouble(),
                top: 4,
                child: Opacity(
                  opacity: widget.collapsible ? labelOpacity : 1.0,
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(shapes.sm),
                    ),
                    alignment: Alignment.center,
                    child: AetherIcon(
                      widget.brandIcon,
                      size: 16,
                      color: widget.tone == AetherTone.neutral
                          ? c.surface
                          : c.onPrimary,
                    ),
                  ),
                ),
              ),
            if (showTitle)
              Positioned(
                left: titleX,
                top: 0,
                bottom: 0,
                width: math.max(0.0, toggleLeftLimit - titleX - 6),
                child: Opacity(
                  opacity: widget.collapsible ? labelOpacity : 1.0,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (widget.title?.isNotEmpty ?? false)
                        Text(
                          widget.title!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      if (widget.subtitle?.isNotEmpty ?? false)
                        Text(
                          widget.subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(color: c.onSurfaceVariant),
                        ),
                    ],
                  ),
                ),
              ),
            if (widget.collapsible)
              Positioned(
                left: toggleX.roundToDouble(),
                top: 4,
                child: AetherTooltip(
                  message: widget.expanded ? 'Collapse rail' : 'Expand rail',
                  placement: AetherTooltipPlacement.end,
                  child: AetherIconButton(
                    icon: AetherIcons.viewSidebar,
                    semanticLabel: widget.expanded
                        ? 'Collapse rail'
                        : 'Expand rail',
                    size: AetherControlSize.small,
                    variant: AetherIconButtonVariant.standard,
                    onPressed: () =>
                        widget.onExpandedChanged?.call(!widget.expanded),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = AetherTheme.metricsOf(context);
    final c = AetherTheme.colorsOf(context);
    final shapes = AetherTheme.shapesOf(context);
    final h = m.controlHeight + 14;
    final hasDefaultHeader =
        widget.header == null &&
        (widget.collapsible ||
            widget.brandIcon != null ||
            (widget.title?.isNotEmpty ?? false) ||
            (widget.subtitle?.isNotEmpty ?? false));
    final selectedFg = _navOnContainer(c, widget.tone);
    final sectionHeights = <double>[];
    final itemRectsBase = <({double top, double sectionH})>[];
    double y = 0;
    for (var i = 0; i < widget.items.length; i++) {
      final hasSection = widget.items[i].section?.isNotEmpty ?? false;
      final sh = hasSection ? (i > 0 ? 24.0 : 20.0) : 0.0;
      sectionHeights.add(sh);
      y += sh;
      itemRectsBase.add((top: y, sectionH: sh));
      y += h;
    }
    final totalHeight = y;

    return ListenableBuilder(
      listenable: progress,
      builder: (_, _) {
        final p = progress.value.clamp(0.0, 1.0);
        final labelOpacity = ((p - .22) / .62).clamp(0.0, 1.0);
        final width =
            m.railCollapsedWidth +
            (m.railExpandedWidth - m.railCollapsedWidth) * p;
        return Container(
          width: width,
          color: c.surfaceContainerLow,
          child: Stack(
            children: [
              Column(
                children: [
                  if (widget.header != null)
                    widget.header!
                  else if (hasDefaultHeader)
                    _buildDefaultHeader(
                      context,
                      width,
                      m.railCollapsedWidth,
                      labelOpacity,
                      c,
                      shapes,
                    ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final overflowing =
                            totalHeight > constraints.maxHeight + 1;
                        return SingleChildScrollView(
                          primary: false,
                          child: SizedBox(
                            width: width,
                            height: totalHeight,
                            child: Stack(
                              children: [
                                for (var i = 0; i < widget.items.length; i++)
                                  if (sectionHeights[i] > 0)
                                    Positioned(
                                      left: 0,
                                      right: 0,
                                      top:
                                          itemRectsBase[i].top -
                                          sectionHeights[i],
                                      height: sectionHeights[i],
                                      child: Stack(
                                        children: [
                                          if (labelOpacity > 0.02)
                                            Positioned(
                                              left: math.max(
                                                8.0,
                                                ((math.max(
                                                              24.0,
                                                              m.railCollapsedWidth -
                                                                  20.0,
                                                            ) -
                                                            20.0) *
                                                        0.5)
                                                    .roundToDouble(),
                                              ),
                                              right: 8,
                                              bottom: 4,
                                              child: Opacity(
                                                opacity: labelOpacity * 0.85,
                                                child: Text(
                                                  widget.items[i].section!,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .labelSmall
                                                      ?.copyWith(
                                                        letterSpacing: 0.6,
                                                        color:
                                                            c.onSurfaceVariant,
                                                      ),
                                                ),
                                              ),
                                            ),
                                          if (1.0 - labelOpacity > 0.02)
                                            Center(
                                              child: Opacity(
                                                opacity: 1.0 - labelOpacity,
                                                child: SizedBox(
                                                  width: math.min(
                                                    20,
                                                    width - 12,
                                                  ),
                                                  child: const AetherDivider(),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                Positioned.fill(
                                  child: _Strip(
                                    _Kind.rail,
                                    [
                                      for (
                                        var i = 0;
                                        i < widget.items.length;
                                        i++
                                      )
                                        Rect.fromLTWH(
                                          0,
                                          itemRectsBase[i].top,
                                          width,
                                          h,
                                        ),
                                    ],
                                    widget.selectedIndex,
                                    widget.onChanged,
                                    (i, selected, hovered, _) {
                                      final item = widget.items[i];
                                      final itemEnabled =
                                          widget.enabled && item.enabled;
                                      final row = Row(
                                        children: [
                                          SizedBox(
                                            width: math.min(
                                              width,
                                              m.railCollapsedWidth,
                                            ),
                                            child: Center(
                                              child: item.glyph(
                                                context,
                                                selected,
                                                hovered: hovered,
                                                itemEnabled: itemEnabled,
                                                selectedColor: selectedFg,
                                              ),
                                            ),
                                          ),
                                          if (p > .22)
                                            Expanded(
                                              child: Opacity(
                                                opacity: labelOpacity,
                                                child: Text(
                                                  item.label,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .labelLarge
                                                      ?.copyWith(
                                                        fontWeight: selected
                                                            ? FontWeight.w600
                                                            : FontWeight.w500,
                                                        color: !itemEnabled
                                                            ? c.outline
                                                            : selected
                                                            ? selectedFg
                                                            : c.onSurface,
                                                      ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      );
                                      final tipText =
                                          item.tooltip ?? item.label;
                                      if (widget.showTooltipsWhenCollapsed &&
                                          !widget.expanded &&
                                          p < 0.1 &&
                                          tipText.isNotEmpty) {
                                        return AetherTooltip(
                                          message: tipText,
                                          shortcut: item.shortcut,
                                          placement: AetherTooltipPlacement.end,
                                          child: row,
                                        );
                                      }
                                      return row;
                                    },
                                    enabled: widget.enabled,
                                    itemEnabled: [
                                      for (final it in widget.items) it.enabled,
                                    ],
                                    tone: widget.tone,
                                    showActiveAccent: widget.showActiveAccent,
                                    dragToSwitch: widget.dragToSwitch,
                                    isOverflowing: overflowing,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  ?widget.footer,
                ],
              ),
              const Positioned(
                top: 0,
                bottom: 0,
                right: 0,
                child: AetherDivider(axis: Axis.vertical),
              ),
            ],
          ),
        );
      },
    );
  }
}

enum AetherNavigationBarVariant { docked, floating }

class AetherNavigationBar extends StatelessWidget {
  const AetherNavigationBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onChanged,
    this.variant = AetherNavigationBarVariant.docked,
    this.tone = AetherTone.primary,
    this.hapticEnabled = true,
    this.dragToSwitch = true,
    this.onReselected,
    this.enabled = true,
  });
  final List<AetherNavigationItem> items;
  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final ValueChanged<int>? onReselected;
  final AetherNavigationBarVariant variant;
  final AetherTone tone;
  final bool hapticEnabled, dragToSwitch, enabled;

  @override
  Widget build(BuildContext context) {
    final floating = variant == AetherNavigationBarVariant.floating;
    final c = AetherTheme.colorsOf(context);
    final color = floating ? c.surfaceContainerHigh : c.surfaceContainer;
    final reduceTransparency = AetherTheme.accessibilityOf(context)
        .reduceTransparency;
    final dark = c.scheme.brightness == Brightness.dark;
    final fill = floating && !reduceTransparency
        ? color.withValues(alpha: dark ? 0.94 : 0.96)
        : color;
    final lab = floating ? AetherSurfaceLab.maybeOf(context) : null;
    final barRadius = BorderRadius.circular(floating ? 36 : 0);
    final selectedFg = _navOnContainer(c, tone, dockedPrimary: !floating);
    final strip = LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth / math.max(1, items.length);
        return _Strip(
          floating ? _Kind.floating : _Kind.docked,
          [
            for (var i = 0; i < items.length; i++)
              Rect.fromLTWH(i * w, 0, w, 72),
          ],
          selectedIndex,
          onChanged,
          (i, selected, hovered, _) {
            final itemEnabled = enabled && items[i].enabled;
            return Column(
              children: [
                const SizedBox(height: 10),
                SizedBox(
                  height: 32,
                  child: Center(
                    child: items[i].glyph(
                      context,
                      selected,
                      hovered: hovered,
                      itemEnabled: itemEnabled,
                      selectedColor: selectedFg,
                    ),
                  ),
                ),
                Flexible(
                  child: Text(
                    items[i].label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: !itemEnabled
                          ? c.outline
                          : selected
                          ? (floating ? selectedFg : c.onSurface)
                          : c.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            );
          },
          enabled: enabled,
          itemEnabled: [for (final it in items) it.enabled],
          tone: tone,
          hapticEnabled: hapticEnabled,
          dragToSwitch: dragToSwitch,
          onReselected: onReselected,
          floatingRadius: floating ? 36 : null,
        );
      },
    );
    return ColoredBox(
      color: floating ? const Color(0x00000000) : color,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          floating ? 12 : 0,
          0,
          floating ? 12 : 0,
          MediaQuery.paddingOf(context).bottom + (floating ? 12 : 0),
        ),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: floating
                  ? math.max(96, items.length * 96.0)
                  : double.infinity,
            ),
            child: SizedBox(
              height: 72,
              child: AetherSurfaceBox(
                lab: lab,
                borderRadius: barRadius,
                fill: fill,
                elevation: floating ? 2 : 0,
                height: 1.5,
                child: floating
                    ? strip
                    : Stack(
                        children: [
                          strip,
                          const Positioned(
                            left: 0,
                            right: 0,
                            top: 0,
                            child: AetherDivider(),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AetherTabButton extends StatefulWidget {
  const AetherTabButton(
    this.label, {
    super.key,
    this.icon,
    this.iconFilled = false,
    this.onClose,
    this.onPressed,
    this.onDoubleTap,
    this.maxWidth,
    this.size,
    this.modified = false,
    this.closable,
    this.badgeCount = 0,
    this.badgeDot = false,
    this.badgeTone = AetherTone.primary,
    this.tone = AetherTone.primary,
    this.selected,
    this.enabled = true,
  }) : assert(maxWidth == null || maxWidth > 0);
  final String label;
  final AetherIconName? icon;
  final bool iconFilled, modified, badgeDot, enabled;
  final bool? closable, selected;
  final int badgeCount;
  final AetherTone badgeTone, tone;
  final VoidCallback? onClose, onPressed, onDoubleTap;
  final double? maxWidth;
  final AetherControlSize? size;

  double _width(
    BuildContext context, {
    AetherControlSize? size,
    double? fallbackMaxWidth,
  }) {
    final resolvedSize = size ?? this.size ?? AetherControlSize.standard;
    final compact = resolvedSize == AetherControlSize.small;
    final m = AetherTheme.metricsOf(context);
    final style = compact
        ? Theme.of(context).textTheme.labelMedium!
        : Theme.of(context).textTheme.labelLarge!;
    final pad = compact
        ? 16.0
        : resolvedSize == AetherControlSize.large
        ? 28.0
        : 24.0;
    final iconExtent = icon == null ? 0.0 : (compact ? 19.0 : 24.0);
    final hasCloseArea = (closable ?? onClose != null) || modified;
    final closeExtent = !hasCloseArea
        ? 0.0
        : (compact ? m.smallControlHeight + 2.0 : 40.0);
    final badgeExtent = badgeCount > 0 ? 22.0 : (badgeDot ? 12.0 : 0.0);
    final raw =
        pad +
        _measure(context, label, style) +
        iconExtent +
        closeExtent +
        badgeExtent;
    final limit = maxWidth ?? fallbackMaxWidth;
    return limit == null ? raw : math.min(raw, limit);
  }

  @override
  State<AetherTabButton> createState() => _TabButtonState();
}

class _TabButtonState extends State<AetherTabButton> {
  final _pressSpring = AetherSpringController(
    value: 1.0,
    spec: AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: 700,
      dampingRatio: 0.64,
    ),
  );
  final _opacity = AetherTimedScalar(1.0);
  final _fgColor = AetherTimedColor(const Color(0xFFFFFFFF));
  final _stateOpacity = AetherTimedScalar(0.0);
  bool _primed = false;
  bool _localHover = false;
  bool _localPressed = false;
  bool _localFocused = false;
  bool _closeHover = false;

  void _syncVisuals({
    required bool inBar,
    required bool selected,
    required bool hovered,
    required bool pressed,
    required bool enabled,
    required Color targetFg,
  }) {
    final pressTarget = enabled
        ? (pressed ? (selected ? 1.045 : 0.955) : 1.0)
        : 1.0;
    final opacityTarget = (!selected && pressed && enabled) ? 0.80 : 1.0;
    final stateTarget = !inBar && enabled
        ? (pressed && !selected ? 0.12 : (hovered ? 0.08 : 0.0))
        : 0.0;
    if (!_primed) {
      _primed = true;
      _pressSpring.snapTo(pressTarget);
      _opacity.snapTo(opacityTarget);
      _fgColor.snapTo(targetFg);
      _stateOpacity.snapTo(stateTarget);
      return;
    }
    _pressSpring.animateTo(pressTarget);
    _opacity.animateTo(
      opacityTarget,
      duration: Duration(milliseconds: pressed ? 45 : 120),
      curve: Curves.easeOutCubic,
    );
    _fgColor.animateTo(
      targetFg,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOutCubic,
    );
    _stateOpacity.animateTo(
      stateTarget,
      duration: Duration(milliseconds: pressed ? 60 : 120),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = AetherTheme.motionOf(context).reduceMotion;
    _pressSpring.reduceMotion = reduced;
    _opacity.reduceMotion = reduced;
    _fgColor.reduceMotion = reduced;
    _stateOpacity.reduceMotion = reduced;
  }

  @override
  void dispose() {
    _pressSpring.dispose();
    _opacity.dispose();
    _fgColor.dispose();
    _stateOpacity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bar = context.findAncestorWidgetOfExactType<AetherTabBar>();
    final slot = _TabSlotScope.maybeOf(context);
    final c = AetherTheme.colorsOf(context);
    final shapes = AetherTheme.shapesOf(context);
    final resolvedSize = widget.size ?? bar?.size ?? AetherControlSize.standard;
    final compact = resolvedSize == AetherControlSize.small;
    final style = compact
        ? Theme.of(context).textTheme.labelMedium
        : Theme.of(context).textTheme.labelLarge;
    final width = widget._width(
      context,
      size: resolvedSize,
      fallbackMaxWidth: bar?.maxTabWidth,
    );
    final inBar = bar != null;
    final effectiveTone = slot?.tone ?? widget.tone;
    final effectiveEnabled = widget.enabled && (slot?.enabled ?? true);
    final isSelected = slot?.selected ?? widget.selected ?? false;
    final isHovered = slot?.hovered ?? _localHover;
    final isPressed = slot?.pressed ?? _localPressed;
    final accent = _navAccent(c, effectiveTone);
    final focusColor = _navFocusColor(c, effectiveTone);
    final targetFg = !effectiveEnabled
        ? c.outline
        : isSelected
        ? accent
        : isHovered
        ? c.onSurface
        : c.onSurfaceVariant;
    _syncVisuals(
      inBar: inBar,
      selected: isSelected,
      hovered: isHovered,
      pressed: isPressed,
      enabled: effectiveEnabled,
      targetFg: targetFg,
    );

    final isClosable = widget.closable ?? widget.onClose != null;
    final showCloseIcon =
        isClosable && (!widget.modified || isHovered || _closeHover);
    final showModifiedDot = widget.modified && !showCloseIcon;
    final stateBase = isSelected ? accent : c.onSurface;

    final inner = ListenableBuilder(
      listenable: Listenable.merge([_pressSpring, _opacity, _fgColor]),
      builder: (_, _) => Opacity(
        opacity: _opacity.value.clamp(0.0, 1.0),
        child: Transform.scale(
          scale: _pressSpring.value,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (widget.icon != null) ...[
                AetherIcon(
                  widget.icon,
                  size: compact ? 15 : 18,
                  filled: widget.iconFilled || isSelected,
                  color: _fgColor.value,
                ),
                SizedBox(width: compact ? 4 : 6),
              ],
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style?.copyWith(
                    color: _fgColor.value,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
              if (widget.badgeCount > 0 || widget.badgeDot) ...[
                const SizedBox(width: 4),
                AetherBadge(
                  count: widget.badgeCount,
                  dot: widget.badgeDot && widget.badgeCount <= 0,
                  tone: widget.badgeTone,
                  bordered: false,
                ),
              ],
              if (isClosable || widget.modified) ...[
                SizedBox(width: compact ? 2 : 4),
                MouseRegion(
                  onEnter: (_) => setState(() => _closeHover = true),
                  onExit: (_) => setState(() => _closeHover = false),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      if (isClosable)
                        Opacity(
                          opacity: showCloseIcon ? 1.0 : 0.0,
                          child: IgnorePointer(
                            ignoring: !showCloseIcon,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: (_closeHover && effectiveEnabled)
                                    ? c.danger.withValues(alpha: 0.14)
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(shapes.xs),
                              ),
                              child: AetherIconButton(
                                icon: AetherIcons.close,
                                semanticLabel: 'Close ${widget.label}',
                                size: AetherControlSize.small,
                                tone: _closeHover
                                    ? AetherTone.danger
                                    : AetherTone.neutral,
                                onPressed: effectiveEnabled
                                    ? widget.onClose
                                    : null,
                              ),
                            ),
                          ),
                        ),
                      if (showModifiedDot)
                        IgnorePointer(
                          child: Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: accent,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    final sized = SizedBox(
      width: width,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: compact ? 7 : 10),
        child: inner,
      ),
    );

    if (inBar) {
      return GestureDetector(
        onTertiaryTapUp:
            !effectiveEnabled || !isClosable || widget.onClose == null
            ? null
            : (_) => widget.onClose!(),
        behavior: HitTestBehavior.opaque,
        child: sized,
      );
    }

    return Focus(
      canRequestFocus: effectiveEnabled,
      onFocusChange: (v) => setState(() => _localFocused = v),
      child: MouseRegion(
        cursor: effectiveEnabled ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) => setState(() => _localHover = true),
        onExit: (_) => setState(() {
          _localHover = false;
          _localPressed = false;
        }),
        child: Listener(
          onPointerDown: effectiveEnabled
              ? (_) => setState(() => _localPressed = true)
              : null,
          onPointerUp: (_) => setState(() => _localPressed = false),
          onPointerCancel: (_) => setState(() => _localPressed = false),
          child: GestureDetector(
            onTap: effectiveEnabled ? widget.onPressed : null,
            onDoubleTap: effectiveEnabled ? widget.onDoubleTap : null,
            onTertiaryTapUp:
                !effectiveEnabled || !isClosable || widget.onClose == null
                ? null
                : (_) => widget.onClose!(),
            behavior: HitTestBehavior.opaque,
            child: AetherFocusRing(
              focused: _localFocused,
              color: focusColor,
              borderRadius: BorderRadius.circular(shapes.sm),
              gap: 1,
              child: ListenableBuilder(
                listenable: _stateOpacity,
                child: sized,
                builder: (_, child) => DecoratedBox(
                  decoration: BoxDecoration(
                    color: stateBase.withValues(alpha: _stateOpacity.value),
                    borderRadius: BorderRadius.circular(shapes.sm),
                  ),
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

class AetherTabBar extends StatefulWidget {
  const AetherTabBar({
    super.key,
    required this.tabs,
    required this.selectedIndex,
    required this.onChanged,
    this.size = AetherControlSize.standard,
    this.maxTabWidth,
    this.pillStyle = true,
    this.showBottomDivider = true,
    this.insetIndicator = true,
    this.dragToSwitch = true,
    this.tone = AetherTone.primary,
    this.trailing,
  }) : assert(maxTabWidth == null || maxTabWidth > 0);
  final List<AetherTabButton> tabs;
  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final AetherControlSize size;
  final double? maxTabWidth;
  final bool pillStyle, showBottomDivider, insetIndicator, dragToSwitch;
  final AetherTone tone;
  final Widget? trailing;

  @override
  State<AetherTabBar> createState() => _TabBarState();
}

class _TabBarState extends State<AetherTabBar> {
  final _scroll = ScrollController();
  bool _canScrollLeft = false;
  bool _canScrollRight = false;
  bool _overflowing = false;

  void _syncScrollState() {
    if (!mounted || !_scroll.hasClients) return;
    final pos = _scroll.position;
    final max = pos.maxScrollExtent;
    final overflowing = max > 1;
    final left = overflowing && pos.pixels > 2;
    final right = overflowing && pos.pixels < max - 2;
    if (overflowing != _overflowing ||
        left != _canScrollLeft ||
        right != _canScrollRight) {
      setState(() {
        _overflowing = overflowing;
        _canScrollLeft = left;
        _canScrollRight = right;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_syncScrollState);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncScrollState());
  }

  @override
  void didUpdateWidget(AetherTabBar old) {
    super.didUpdateWidget(old);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncScrollState());
  }

  @override
  void dispose() {
    _scroll
      ..removeListener(_syncScrollState)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final m = AetherTheme.metricsOf(context);
    final shapes = AetherTheme.shapesOf(context);
    final dark = c.scheme.brightness == Brightness.dark;
    final h = switch (widget.size) {
      AetherControlSize.small => m.smallControlHeight + 4.0,
      AetherControlSize.standard => m.controlHeight + 12.0,
      AetherControlSize.large => m.largeControlHeight + 12.0,
    };
    final rects = <Rect>[];
    double x = 0;
    for (final tab in widget.tabs) {
      final width = tab._width(
        context,
        size: widget.size,
        fallbackMaxWidth: widget.maxTabWidth,
      );
      rects.add(Rect.fromLTWH(x, 0, width, h));
      x += width;
    }
    final hasDoubleTap = widget.tabs.any((t) => t.onDoubleTap != null);
    final fadeEdgeColor = widget.pillStyle ? c.surfaceContainer : c.surface;
    final scrollStack = Stack(
      fit: StackFit.passthrough,
      children: [
        Listener(
          onPointerSignal: (event) {
            if (event is PointerScrollEvent &&
                _scroll.hasClients &&
                _scroll.position.maxScrollExtent > 0) {
              final delta = event.scrollDelta.dy != 0
                  ? event.scrollDelta.dy
                  : event.scrollDelta.dx;
              final next = (_scroll.offset + delta * 0.5).clamp(
                0.0,
                _scroll.position.maxScrollExtent,
              );
              if (next != _scroll.offset) _scroll.jumpTo(next);
            }
          },
          child: NotificationListener<ScrollMetricsNotification>(
            onNotification: (_) {
              WidgetsBinding.instance.addPostFrameCallback(
                (_) => _syncScrollState(),
              );
              return false;
            },
            child: SingleChildScrollView(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              primary: false,
              child: SizedBox(
                width: x,
                height: h,
                child: _Strip(
                  _Kind.tabs,
                  rects,
                  widget.selectedIndex,
                  (i) {
                    widget.onChanged(i);
                    widget.tabs[i].onPressed?.call();
                  },
                  (i, _, _, _) => widget.tabs[i],
                  compact: widget.size == AetherControlSize.small,
                  pillStyle: widget.pillStyle,
                  insetIndicator: widget.insetIndicator,
                  dragToSwitch: widget.dragToSwitch,
                  isOverflowing: _overflowing,
                  tone: widget.tone,
                  itemEnabled: [for (final t in widget.tabs) t.enabled],
                  onDoubleTap: hasDoubleTap
                      ? (i) => widget.tabs[i].onDoubleTap?.call()
                      : null,
                ),
              ),
            ),
          ),
        ),
        if (_canScrollLeft)
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 16,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [fadeEdgeColor, fadeEdgeColor.withValues(alpha: 0)],
                  ),
                ),
              ),
            ),
          ),
        if (_canScrollRight)
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            width: 16,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [fadeEdgeColor.withValues(alpha: 0), fadeEdgeColor],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
    final rowContent = widget.trailing == null
        ? scrollStack
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: scrollStack),
              Padding(
                padding: const EdgeInsets.only(left: 8, right: 4),
                child: widget.trailing!,
              ),
            ],
          );
    return SizedBox(
      height: h,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          if (widget.pillStyle)
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: dark ? c.surfaceContainerLow : c.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(shapes.md),
                  border: AetherTheme.of(context).contrastLevel >= 0.8
                      ? Border.all(
                          color: c.outlineVariant,
                          width: AetherTheme.layoutOf(context).hairline,
                        )
                      : null,
                ),
              ),
            )
          else if (widget.showBottomDivider)
            const Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: AetherDivider(),
            ),
          rowContent,
        ],
      ),
    );
  }
}
