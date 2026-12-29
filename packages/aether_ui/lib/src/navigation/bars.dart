part of 'navigation.dart';

enum AetherTopAppBarVariant { small, centerAligned, medium, large }

class AetherTopAppBar extends StatelessWidget {
  const AetherTopAppBar({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.actions = const [],
    this.variant = AetherTopAppBarVariant.small,
    this.scrolledUnder = false,
    this.collapseProgress = 0,
    this.scrollController,
    this.includeTopSafeArea = false,
  });
  final String title;
  final String? subtitle;
  final Widget? leading;
  final List<Widget> actions;
  final AetherTopAppBarVariant variant;
  final bool scrolledUnder, includeTopSafeArea;
  final double collapseProgress;
  final ScrollController? scrollController;

  Widget _buildBar(BuildContext context, double progress) {
    final c = AetherTheme.colorsOf(context);
    final t = Theme.of(context).textTheme;
    final reduced = AetherTheme.motionOf(context).reduceMotion;
    final topInset = includeTopSafeArea
        ? MediaQuery.paddingOf(context).top
        : 0.0;
    final base = math.max(
      52.0,
      AetherTheme.metricsOf(context).controlHeight + 18,
    );
    final centered = variant == AetherTopAppBarVariant.centerAligned;
    final extra = switch (variant) {
      AetherTopAppBarVariant.medium => subtitle == null ? 46.0 : 60.0,
      AetherTopAppBarVariant.large => subtitle == null ? 62.0 : 74.0,
      _ => 0.0,
    };
    final p = progress.clamp(0.0, 1.0);
    final expand = extra == 0 ? 0.0 : 1.0 - p;
    final scrolled = scrolledUnder || p > 0.02;
    final inlineOpacity = extra > 0 ? ((p - 0.55) / 0.45).clamp(0.0, 1.0) : 1.0;
    final bandHeight = extra * expand;
    final bandOpacity = (1.0 - p * 1.45).clamp(0.0, 1.0);
    final totalHeight = topInset + base + bandHeight;

    final inlineHeadline = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: centered ? Alignment.center : Alignment.centerLeft,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: centered
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          Text(title, style: t.titleLarge?.copyWith(color: c.onSurface)),
          if (subtitle != null)
            Text(
              subtitle!,
              style: t.labelSmall?.copyWith(color: c.onSurfaceVariant),
            ),
        ],
      ),
    );

    final expandedHeadline = Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        variant == AetherTopAppBarVariant.large ? 14 : 10,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style:
                (variant == AetherTopAppBarVariant.large
                        ? t.headlineMedium
                        : t.headlineSmall)
                    ?.copyWith(color: c.onSurface),
          ),
          if (subtitle != null)
            Text(
              subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.bodySmall?.copyWith(color: c.onSurfaceVariant),
            ),
        ],
      ),
    );

    return AetherAnimatedColor(
      color: scrolled ? c.surfaceContainer : c.surface,
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,
      reduceMotion: reduced,
      builder: (_, bgColor, child) =>
          Container(color: bgColor, height: totalHeight, child: child),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            left: 12,
            right: 12,
            top: topInset,
            height: base,
            child: CustomMultiChildLayout(
              delegate: _TitleLayout(base, centered),
              children: [
                if (leading != null) LayoutId(id: 0, child: leading!),
                if (actions.isNotEmpty)
                  LayoutId(
                    id: 1,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 6,
                        children: actions,
                      ),
                    ),
                  ),
                if (inlineOpacity > 0.005)
                  LayoutId(
                    id: 2,
                    child: Opacity(
                      opacity: inlineOpacity,
                      child: inlineHeadline,
                    ),
                  ),
              ],
            ),
          ),
          if (extra > 0 && bandHeight > 2 && bandOpacity > 0.005)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: bandHeight,
              child: ClipRect(
                child: Opacity(
                  opacity: bandOpacity,
                  child: OverflowBox(
                    minHeight: 0,
                    maxHeight: double.infinity,
                    alignment: Alignment.bottomLeft,
                    child: expandedHeadline,
                  ),
                ),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: scrolled ? 1.0 : 0.0,
                duration: reduced
                    ? Duration.zero
                    : const Duration(milliseconds: 140),
                curve: Curves.easeOutCubic,
                child: const AetherDivider(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = scrollController;
    if (controller == null) return _buildBar(context, collapseProgress);
    final extra = switch (variant) {
      AetherTopAppBarVariant.medium => subtitle == null ? 46.0 : 60.0,
      AetherTopAppBarVariant.large => subtitle == null ? 62.0 : 74.0,
      _ => 0.0,
    };
    final divisor = math.max(36.0, extra > 0 ? extra : 48.0);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final offset = controller.hasClients ? controller.offset : 0.0;
        return _buildBar(context, (offset / divisor).clamp(0.0, 1.0));
      },
    );
  }
}

class _TitleLayout extends MultiChildLayoutDelegate {
  _TitleLayout(this.base, this.centered);
  final double base;
  final bool centered;
  @override
  void performLayout(Size size) {
    final h = math.min(base, size.height);
    double side(int id, double limit) {
      if (!hasChild(id)) return 0;
      final child = layoutChild(
        id,
        BoxConstraints(maxHeight: h, maxWidth: limit),
      );
      positionChild(
        id,
        Offset(id == 0 ? 0 : size.width - child.width, (h - child.height) / 2),
      );
      return child.width + 8;
    }

    final leading = side(0, size.width * .25);
    final trailing = side(1, size.width * (centered ? .38 : .5));
    final reserved = centered ? math.max(leading, trailing) : leading;
    final left = reserved;
    final right = centered ? reserved : trailing;
    if (!hasChild(2)) return;
    final title = layoutChild(
      2,
      BoxConstraints(
        maxWidth: math.max(0, size.width - left - right),
        maxHeight: h,
      ),
    );
    positionChild(
      2,
      Offset(
        centered ? (size.width - title.width) / 2 : left,
        (h - title.height) / 2,
      ),
    );
  }

  @override
  bool shouldRelayout(_TitleLayout old) =>
      old.base != base || old.centered != centered;
}

Widget _overflow(List<AetherMenuEntry> entries) => AetherMenu(
  items: entries,
  trigger: (_, open) => AetherIconButton(
    icon: AetherIcons.moreHoriz,
    semanticLabel: 'More',
    onPressed: open,
  ),
);

class AetherBreadcrumbBar extends StatefulWidget {
  const AetherBreadcrumbBar({
    super.key,
    required this.items,
    required this.onChanged,
    this.separator = const AetherIcon(AetherIcons.chevronRight, size: 16),
    this.enabled = true,
  });
  final List<String> items;
  final ValueChanged<int> onChanged;
  final Widget separator;
  final bool enabled;

  @override
  State<AetherBreadcrumbBar> createState() => _BreadcrumbBarState();
}

class _BreadcrumbBarState extends State<AetherBreadcrumbBar> {
  int _hoveredIndex = -1;

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    if (items.isEmpty) return const SizedBox.shrink();
    final c = AetherTheme.colorsOf(context);
    final style = Theme.of(context).textTheme.labelLarge!;
    final m = AetherTheme.metricsOf(context);
    final h = m.controlHeight + 4;
    final widths = [
      for (final item in items) _measure(context, item, style) + 20,
    ];
    return SizedBox(
      height: h,
      child: LayoutBuilder(
        builder: (context, constraints) {
          const gap = 20.0;
          var first = 0;
          double total =
              widths.reduce((a, b) => a + b) + gap * (items.length - 1);
          if (total > constraints.maxWidth && items.length > 1) {
            total += m.controlHeight + gap;
            while (total > constraints.maxWidth && first < items.length - 1) {
              total -= widths[first++] + gap;
            }
          }
          final rects = <Rect>[];
          final children = <Widget>[];
          final enabledFlags = <bool>[];
          double x = 0;
          if (first > 0) {
            x = math.min(constraints.maxWidth, m.controlHeight);
            rects.add(Rect.fromLTWH(0, 0, x, h));
            enabledFlags.add(widget.enabled);
            children.add(
              _overflow([
                for (var i = 0; i < first; i++)
                  AetherMenuItem(
                    items[i],
                    onPressed: () => widget.onChanged(i),
                  ),
              ]),
            );
            x += gap;
          }
          for (
            var i = first;
            i < items.length && x < constraints.maxWidth;
            i++
          ) {
            final isLast = i == items.length - 1;
            final segIndex = rects.length;
            final interactive = widget.enabled && !isLast;
            final w = math.min(widths[i], constraints.maxWidth - x);
            rects.add(Rect.fromLTWH(x, 0, w, h));
            enabledFlags.add(interactive);
            final isHovered = interactive && _hoveredIndex == segIndex;
            final textColor = !widget.enabled
                ? c.outline
                : (isLast || isHovered ? c.onSurface : c.onSurfaceVariant);
            children.add(
              _BreadcrumbSegment(
                label: items[i],
                interactive: interactive,
                style: style.copyWith(
                  fontWeight: isLast ? FontWeight.w600 : FontWeight.w400,
                  color: textColor,
                ),
                onPressed: interactive ? () => widget.onChanged(i) : null,
              ),
            );
            x += w + gap;
          }
          return Stack(
            fit: StackFit.expand,
            children: [
              _HoverSurface(
                rects,
                children,
                enabled: widget.enabled,
                enabledIndices: enabledFlags,
                selected: children.length - 1,
                lightAlpha: 0.06,
                darkAlpha: 0.09,
                onHoveredChanged: (idx) {
                  if (_hoveredIndex != idx) setState(() => _hoveredIndex = idx);
                },
              ),
              for (final r in rects.skip(1))
                Positioned(
                  left: r.left - gap,
                  width: gap,
                  height: h,
                  child: IgnorePointer(child: Center(child: widget.separator)),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _BreadcrumbSegment extends StatefulWidget {
  const _BreadcrumbSegment({
    required this.label,
    required this.interactive,
    required this.style,
    this.onPressed,
  });
  final String label;
  final bool interactive;
  final TextStyle style;
  final VoidCallback? onPressed;

  @override
  State<_BreadcrumbSegment> createState() => _BreadcrumbSegmentState();
}

class _BreadcrumbSegmentState extends State<_BreadcrumbSegment> {
  final _scale = AetherTimedScalar(1.0);
  bool _wasPressed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scale.reduceMotion = AetherTheme.motionOf(context).reduceMotion;
  }

  @override
  void dispose() {
    _scale.dispose();
    super.dispose();
  }

  void _setPressed(bool down) {
    if (!widget.interactive) return;
    _scale.animateTo(
      down ? 0.96 : 1.0,
      duration: const Duration(milliseconds: 90),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final shapes = AetherTheme.shapesOf(context);
    final labelContent = Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: ListenableBuilder(
          listenable: _scale,
          builder: (_, child) =>
              Transform.scale(scale: _scale.value, child: child),
          child: Text(
            widget.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: widget.style,
          ),
        ),
      ),
    );
    if (!widget.interactive) {
      return Semantics(
        label: widget.label,
        selected: true,
        child: labelContent,
      );
    }
    return AetherInteractive(
      onActivate: widget.onPressed,
      semanticButton: true,
      semanticLabel: widget.label,
      focusRingBorderRadius: BorderRadius.circular(shapes.sm),
      builder: (_, pressed, _) {
        if (_wasPressed != pressed) {
          _wasPressed = pressed;
          _setPressed(pressed);
        }
        return labelContent;
      },
    );
  }
}

/// Floating capsule / island surface container for canvas toolbars.
/// Shares height, radius, elevation shadow, hairline border and optional
/// [AetherSurfaceLab] lighting with native AetherUI controls.
class AetherFloatingBar extends StatelessWidget {
  const AetherFloatingBar({
    super.key,
    required this.children,
    this.pill = true,
    this.elevation = 2,
    this.height,
    this.padding,
    this.spacing = 4,
    this.surfaceColor,
    this.showBorder = true,
  }) : assert(height == null || height > 0);
  final List<Widget> children;
  final bool pill, showBorder;
  final int elevation;
  final double? height;
  final EdgeInsetsGeometry? padding;
  final double spacing;
  final Color? surfaceColor;

  static double defaultHeight(AetherDensity density) => switch (density) {
    AetherDensity.compact => 34.0,
    AetherDensity.standard => 38.0,
    AetherDensity.touch => 48.0,
  };

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final m = AetherTheme.metricsOf(context);
    final shapes = AetherTheme.shapesOf(context);
    final line = AetherTheme.layoutOf(context).hairline;
    final dark = c.scheme.brightness == Brightness.dark;
    final h = height ?? defaultHeight(m.density);
    final radius = pill
        ? BorderRadius.circular(h / 2)
        : BorderRadius.circular(shapes.md);
    final fill =
        surfaceColor ??
        (dark ? c.surfaceContainerHigh : c.surfaceContainerLowest);
    final lab = AetherSurfaceLab.maybeOf(context);
    final content = SizedBox(
      height: h,
      child: Padding(
        padding: padding ?? EdgeInsets.symmetric(horizontal: pill ? 6 : 5),
        child: AetherToolbarButtonScope(
          flat: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            spacing: spacing,
            children: children,
          ),
        ),
      ),
    );
    return AetherSurfaceBox(
      lab: lab,
      borderRadius: radius,
      fill: fill,
      borderColor: showBorder ? c.outlineVariant : null,
      borderWidth: showBorder ? line : 0,
      elevation: elevation,
      height: 1.5,
      child: content,
    );
  }
}

class AetherToolBar extends StatelessWidget {
  const AetherToolBar({
    super.key,
    required this.actions,
    this.floating = false,
    this.pill = true,
    this.framed = true,
    this.leadingItems = const [],
    this.trailingItems = const [],
  });
  final List<AetherMenuItem> actions;
  final bool floating, pill, framed;
  final List<Widget> leadingItems, trailingItems;

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final m = AetherTheme.metricsOf(context);
    final shapes = AetherTheme.shapesOf(context);
    final dark = c.scheme.brightness == Brightness.dark;
    final buttonSize = floating
        ? AetherControlSize.small
        : AetherControlSize.standard;
    final style = AetherTheme.typographyOf(
      context,
    ).style(floating ? AetherTypeRole.labelMedium : AetherTypeRole.labelLarge);
    final widths = [
      for (final a in actions)
        _measure(context, a.label, style) +
            2 * (floating ? 8.0 : m.formPaddingH + 2) +
            (a.icon == null && a.iconWidget == null && a.checked != true
                ? 0
                : buttonSize.icon(m) + 6) +
            2,
    ];
    Widget buildRow(double maxWidth, double overflowReserve) {
      var count = actions.length;
      double used = widths.fold(0.0, (v, w) => v + w);
      if (used > maxWidth) {
        while (count > 0 && used + overflowReserve > maxWidth) {
          used -= widths[--count];
        }
      }
      return Row(
        mainAxisSize: floating ? MainAxisSize.min : MainAxisSize.max,
        children: [
          ...leadingItems,
          for (var i = 0; i < count; i++)
            SizedBox(
              width: widths[i],
              child: AetherButton(
                label: actions[i].label,
                leadingIcon:
                    actions[i].icon ??
                    (actions[i].checked == true ? AetherIcons.check : null),
                iconWidget: actions[i].iconWidget,
                size: buttonSize,
                onPressed: actions[i].enabled ? actions[i].onPressed : null,
                variant: actions[i].checked == true
                    ? AetherButtonVariant.tonal
                    : AetherButtonVariant.text,
                tone: actions[i].destructive
                    ? AetherTone.danger
                    : AetherTone.neutral,
              ),
            ),
          if (count < actions.length)
            Flexible(child: _overflow(actions.sublist(count))),
          ...trailingItems,
        ],
      );
    }

    if (floating) {
      final pad = pill ? 6.0 : 5.0;
      return LayoutBuilder(
        builder: (_, constraints) {
          final innerMax = math.max(0.0, constraints.maxWidth - pad * 2);
          final row = buildRow(innerMax, buttonSize.height(m));
          return AetherFloatingBar(
            pill: pill,
            padding: EdgeInsets.symmetric(horizontal: pad),
            spacing: 0,
            children: [Flexible(child: row)],
          );
        },
      );
    }
    final content = SizedBox(
      height: m.toolbarHeight,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: framed ? 5 : 0),
        child: LayoutBuilder(
          builder: (_, constraints) =>
              buildRow(constraints.maxWidth, m.controlHeight),
        ),
      ),
    );
    if (!framed) return content;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: dark ? c.surfaceContainerHigh : c.surfaceContainer,
        borderRadius: BorderRadius.circular(shapes.md),
        border: AetherTheme.of(context).contrastLevel >= 0.8
            ? Border.all(
                color: c.outlineVariant,
                width: AetherTheme.layoutOf(context).hairline,
              )
            : null,
      ),
      child: content,
    );
  }
}
