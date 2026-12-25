part of 'controls.dart';

class AetherListItem extends StatefulWidget {
  const AetherListItem({
    super.key,
    required this.title,
    this.overline,
    this.subtitle,
    this.leading,
    this.leadingIcon,
    this.leadingIconFilled = false,
    this.leadingBadge = false,
    this.trailing,
    this.trailingIcon,
    this.trailingText,
    this.badgeCount = 0,
    this.badgeTone = AetherTone.danger,
    this.onPressed,
    this.selected = false,
    this.showSelectedIndicator = false,
    this.showDivider = false,
    this.tone = AetherTone.neutral,
    this.enabled = true,
    this.sharedHover = false,
    this.stateInset = EdgeInsets.zero,
  });
  final String title;
  final String? overline, subtitle, trailingText;
  final Widget? leading, trailing;
  final AetherIconName? leadingIcon, trailingIcon;
  final bool leadingIconFilled,
      leadingBadge,
      selected,
      showSelectedIndicator,
      showDivider,
      enabled,
      sharedHover;
  final int badgeCount;
  final AetherTone badgeTone, tone;
  final VoidCallback? onPressed;
  final EdgeInsets stateInset;

  @override
  State<AetherListItem> createState() => _ListItemState();
}

class _ListItemState extends State<AetherListItem>
    with _Springs<AetherListItem> {
  late final _press = spring(1.0);
  late final _indicator = spring(
    widget.showSelectedIndicator && widget.selected ? 1.0 : 0.0,
  );
  final _chevronX = AetherTimedScalar(0.0);
  final _stateOpacity = AetherTimedScalar(0.0);
  final _selectedBg = AetherTimedColor(Colors.transparent);
  final _badgeBg = AetherTimedColor(Colors.transparent);
  bool _primed = false;

  static final _pressPair = (
    enter: AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: 680,
      dampingRatio: 0.62,
    ),
    exit: AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: 680,
      dampingRatio: 0.62,
    ),
  );
  static final _indicatorPair = (
    enter: AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: 580,
      dampingRatio: 0.56,
    ),
    exit: AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: 580,
      dampingRatio: 0.56,
    ),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _chevronX.reduceMotion = reduced;
    _stateOpacity.reduceMotion = reduced;
    _selectedBg.reduceMotion = reduced;
    _badgeBg.reduceMotion = reduced;
  }

  @override
  void dispose() {
    _chevronX.dispose();
    _stateOpacity.dispose();
    _selectedBg.dispose();
    _badgeBg.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final m = AetherTheme.metricsOf(context);
    final shapes = AetherTheme.shapesOf(context);
    final r = BorderRadius.circular(shapes.sm);
    final effectiveEnabled = widget.enabled && widget.onPressed != null;
    final toneGroup = widget.tone == AetherTone.neutral
        ? AetherColorGroup(
            c.primary,
            c.onPrimary,
            c.primaryContainer,
            c.onPrimaryContainer,
          )
        : widget.tone.resolve(c);
    final toneAccent = toneGroup.base;
    final selectedBgTarget = widget.selected
        ? toneGroup.container
        : Colors.transparent;
    final badgeBgTarget = !widget.enabled
        ? c.surfaceContainerHighest
        : widget.selected
        ? toneGroup.onContainer.withValues(alpha: 0.14)
        : widget.tone != AetherTone.neutral
        ? toneGroup.container
        : c.surfaceContainerHighest;
    final badgeFg = !widget.enabled
        ? c.outline
        : widget.selected
        ? toneGroup.onContainer
        : widget.tone != AetherTone.neutral
        ? toneGroup.onContainer
        : c.onSurfaceVariant;
    final titleColor = !widget.enabled
        ? c.outline
        : widget.selected
        ? toneGroup.onContainer
        : widget.tone == AetherTone.danger
        ? c.danger
        : widget.tone == AetherTone.primary
        ? c.primary
        : c.onSurface;
    final iconColor = !widget.enabled
        ? c.outline
        : widget.selected
        ? toneGroup.onContainer
        : widget.tone != AetherTone.neutral
        ? toneAccent
        : c.onSurfaceVariant;
    final secondaryFg = !widget.enabled
        ? c.outline
        : widget.selected
        ? toneGroup.onContainer
        : c.onSurfaceVariant;
    final stateColor = widget.selected
        ? toneGroup.onContainer
        : widget.tone == AetherTone.neutral
        ? c.onSurface
        : toneAccent;
    final isChevron =
        widget.trailingIcon == AetherIcons.chevronRight ||
        (widget.trailing is AetherIcon &&
            (widget.trailing! as AetherIcon).name == AetherIcons.chevronRight);
    final hasSubOrOver =
        widget.subtitle != null || widget.overline != null;
    final badgeDim = hasSubOrOver ? 34.0 : 28.0;

    return Semantics(
      selected: widget.selected,
      button: effectiveEnabled,
      enabled: widget.enabled,
      child: _Action(
        activate: effectiveEnabled ? widget.onPressed : null,
        builder: (hover, pressed, focused) {
          final showState = !widget.sharedHover && effectiveEnabled;
          final stateTarget = !showState
              ? 0.0
              : (pressed
                    ? 0.12
                    : (hover || widget.selected ? 0.08 : 0.0));
          final chevTarget = (effectiveEnabled && hover && isChevron)
              ? 2.5
              : 0.0;
          _press.drive(
            _pressPair,
            effectiveEnabled && pressed,
            effectiveEnabled && pressed ? 0.988 : 1.0,
          );
          _indicator.drive(
            _indicatorPair,
            widget.showSelectedIndicator && widget.selected,
          );
          if (!_primed) {
            _primed = true;
            _selectedBg.snapTo(selectedBgTarget);
            _badgeBg.snapTo(badgeBgTarget);
            _stateOpacity.snapTo(stateTarget);
            _chevronX.snapTo(chevTarget);
          } else {
            _selectedBg.animateTo(
              selectedBgTarget,
              duration: const Duration(milliseconds: 140),
            );
            _badgeBg.animateTo(
              badgeBgTarget,
              duration: const Duration(milliseconds: 140),
            );
            _stateOpacity.animateTo(
              stateTarget,
              duration: Duration(milliseconds: pressed ? 60 : 120),
            );
            _chevronX.animateTo(
              chevTarget,
              duration: const Duration(milliseconds: 140),
            );
          }

          final trailingWidget = widget.trailing != null
              ? (isChevron
                    ? ListenableBuilder(
                        listenable: _chevronX,
                        child: widget.trailing,
                        builder: (_, child) => Transform.translate(
                          offset: Offset(_chevronX.value, 0),
                          child: child,
                        ),
                      )
                    : widget.trailing)
              : widget.trailingIcon != null
              ? ListenableBuilder(
                  listenable: _chevronX,
                  builder: (_, child) => Transform.translate(
                    offset: Offset(_chevronX.value, 0),
                    child: child,
                  ),
                  child: AetherIcon(
                    widget.trailingIcon,
                    size: 16,
                    color: secondaryFg,
                  ),
                )
              : null;

          return Stack(
            children: [
              Positioned.fill(
                child: Padding(
                  padding: widget.stateInset,
                  child: ListenableBuilder(
                    listenable: Listenable.merge([
                      _press,
                      _selectedBg,
                      _stateOpacity,
                      _indicator,
                    ]),
                    builder: (_, _) => Transform.scale(
                      scale: _press.value,
                      child: AetherFocusRing(
                        focused: focused,
                        color: widget.tone == AetherTone.danger
                            ? c.danger
                            : toneAccent,
                        borderRadius: r,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: _selectedBg.value,
                            borderRadius: r,
                          ),
                          child: Stack(
                            children: [
                              if (_stateOpacity.value > 0.002)
                                Positioned.fill(
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: stateColor.withValues(
                                        alpha:
                                            stateColor.a * _stateOpacity.value,
                                      ),
                                      borderRadius: r,
                                    ),
                                  ),
                                ),
                              if (widget.showSelectedIndicator &&
                                  _indicator.value > 0.02)
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: Padding(
                                    padding: const EdgeInsets.only(left: 3),
                                    child: Opacity(
                                      opacity: _indicator.value.clamp(0.0, 1.0),
                                      child: Transform.scale(
                                        scale: _indicator.value,
                                        child: Container(
                                          width: 3,
                                          height: 18,
                                          decoration: BoxDecoration(
                                            color: toneAccent,
                                            borderRadius: BorderRadius.circular(
                                              1.5,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              ListenableBuilder(
                listenable: _press,
                builder: (_, child) =>
                    Transform.scale(scale: _press.value, child: child),
                child: Container(
                  constraints: BoxConstraints(minHeight: m.controlHeight + 8),
                  padding: EdgeInsets.symmetric(
                    horizontal: m.formPaddingH,
                    vertical: 9,
                  ),
                  child: Row(
                    spacing: 10,
                    children: [
                      ?widget.leading,
                      if (widget.leadingIcon != null)
                        widget.leadingBadge
                            ? ListenableBuilder(
                                listenable: _badgeBg,
                                builder: (_, child) => Container(
                                  width: badgeDim,
                                  height: badgeDim,
                                  decoration: BoxDecoration(
                                    color: _badgeBg.value,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  alignment: Alignment.center,
                                  child: child,
                                ),
                                child: AetherIcon(
                                  widget.leadingIcon,
                                  filled: widget.leadingIconFilled,
                                  size: 18,
                                  color: badgeFg,
                                ),
                              )
                            : AetherIcon(
                                widget.leadingIcon,
                                filled: widget.leadingIconFilled,
                                size: m.iconSizeButton,
                                color: iconColor,
                              ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (widget.overline != null)
                              AetherText(
                                widget.overline!,
                                role: AetherTypeRole.labelSmall,
                                color:
                                    widget.tone != AetherTone.neutral &&
                                        !widget.selected &&
                                        widget.enabled
                                    ? toneAccent
                                    : secondaryFg,
                              ),
                            AetherText(
                              widget.title,
                              emphasized: widget.selected,
                              color: titleColor,
                            ),
                            if (widget.subtitle != null)
                              AetherText(
                                widget.subtitle!,
                                role: AetherTypeRole.bodySmall,
                                color: secondaryFg,
                              ),
                          ],
                        ),
                      ),
                      if (widget.trailingText != null)
                        AetherText(
                          widget.trailingText!,
                          role: AetherTypeRole.labelMedium,
                          color: secondaryFg,
                        ),
                      if (widget.badgeCount > 0)
                        AetherBadge(
                          count: widget.badgeCount,
                          tone: widget.badgeTone,
                          bordered: false,
                        ),
                      ?trailingWidget,
                    ],
                  ),
                ),
              ),
              if (widget.showDivider && !widget.selected)
                const Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: AetherDivider(insetStart: 12, insetEnd: 12),
                ),
            ],
          );
        },
      ),
    );
  }
}

class AetherSettingRow extends StatelessWidget {
  const AetherSettingRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.iconFilled = false,
    this.trailing,
    this.onPressed,
    this.enabled = true,
    this.tone = AetherTone.neutral,
  });
  final String title;
  final String? subtitle;
  final AetherIconName? icon;
  final bool iconFilled, enabled;
  final AetherTone tone;
  final Widget? trailing;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) {
    final inGroup = context.findAncestorStateOfType<_GroupState>() != null;
    final showChevron = enabled && onPressed != null && trailing == null;
    return AetherListItem(
      title: title,
      subtitle: subtitle,
      leading: icon == null ? null : AetherIcon(icon, filled: iconFilled),
      trailing: trailing,
      trailingIcon: showChevron ? AetherIcons.chevronRight : null,
      onPressed: onPressed,
      enabled: enabled,
      tone: tone,
      sharedHover: inGroup,
      stateInset: inGroup
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
    );
  }
}

class AetherSettingGroup extends StatefulWidget {
  const AetherSettingGroup({super.key, required this.children});
  final List<AetherSettingRow> children;
  @override
  State<AetherSettingGroup> createState() => _GroupState();
}

class _GroupState extends State<AetherSettingGroup> {
  final indicator = AetherHoverIndicatorController(
    geometrySpec: AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: 680,
      dampingRatio: 0.72,
    ),
    opacitySpec: AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: 1400,
      dampingRatio: 0.90,
    ),
  );
  final stack = GlobalKey();
  @override
  void dispose() {
    indicator.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    indicator.hoverSuppressed = AetherTheme.modalityOf(context).hoverSuppressed;
    final shapes = AetherTheme.shapesOf(context);
    Widget row(int i) => Builder(
      builder: (ctx) {
        void enter(PointerEvent e) {
          if (!widget.children[i].enabled) {
            indicator.pointerEnter();
            indicator.emptySpace();
            return;
          }
          final box = ctx.findRenderObject()! as RenderBox;
          final raw =
              box.localToGlobal(
                Offset.zero,
                ancestor: stack.currentContext!.findRenderObject(),
              ) &
              box.size;
          final inset = Rect.fromLTRB(
            raw.left,
            raw.top + 2,
            raw.right,
            math.max(raw.top + 2, raw.bottom - 2),
          );
          indicator.pointerEnter();
          indicator.hover(i, inset);
        }

        return MouseRegion(
          onEnter: enter,
          onHover: enter,
          child: widget.children[i],
        );
      },
    );
    return AetherCard(
      padding: const EdgeInsets.all(4),
      child: MouseRegion(
        onExit: (_) => indicator.pointerExit(),
        child: Stack(
          key: stack,
          children: [
            Positioned.fill(
              child: AetherHoverIndicatorLayer(
                controller: indicator,
                borderRadius: BorderRadius.circular(shapes.sm),
                lightAlpha: 11 / 255,
                darkAlpha: 20 / 255,
              ),
            ),
            Column(
              children: [
                for (int i = 0; i < widget.children.length; i++) ...[
                  if (i > 0) const AetherDivider(insetStart: 12, insetEnd: 12),
                  row(i),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class AetherExpander extends StatefulWidget {
  const AetherExpander({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.icon,
    this.headerTrailing,
    this.paddingSize = 12,
    this.enabled = true,
    this.initiallyExpanded = false,
    this.expanded,
    this.onChanged,
  });
  final String title;
  final String? subtitle;
  final AetherIconName? icon;
  final Widget? headerTrailing;
  final double paddingSize;
  final Widget child;
  final bool initiallyExpanded, enabled;
  final bool? expanded;
  final ValueChanged<bool>? onChanged;
  @override
  State<AetherExpander> createState() => _ExpanderState();
}

class _ExpanderState extends State<AetherExpander>
    with _Springs<AetherExpander> {
  static final _chevronPair = (
    enter: AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: 560,
      dampingRatio: 0.60,
    ),
    exit: AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: 560,
      dampingRatio: 0.60,
    ),
  );
  late bool local = widget.initiallyExpanded;
  bool get open => widget.expanded ?? local;
  late final height = spring(open ? 1 : 0);
  late final chevron = spring(open ? 0.0 : -math.pi / 2);
  final _borderColor = AetherTimedColor(Colors.transparent);
  final _headerBg = AetherTimedColor(Colors.transparent);
  final _iconColor = AetherTimedColor(Colors.transparent);
  bool _hovered = false;
  bool _primed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _borderColor.reduceMotion = reduced;
    _headerBg.reduceMotion = reduced;
    _iconColor.reduceMotion = reduced;
  }

  @override
  void dispose() {
    _borderColor.dispose();
    _headerBg.dispose();
    _iconColor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final shapes = AetherTheme.shapesOf(context);
    final m = AetherTheme.metricsOf(context);
    final dark = c.scheme.brightness == Brightness.dark;
    final highContrast = AetherTheme.of(context).contrastLevel >= 0.8;
    final cardRadius = shapes.md;
    final cardBg = dark ? c.surfaceContainerHigh : c.surfaceContainerLowest;
    final borderTarget = widget.enabled
        ? (_hovered ? c.outline : c.outlineVariant)
        : c.outlineVariant;
    final headerBgTarget = open
        ? (dark ? c.surfaceContainer : c.surfaceContainerLow)
        : Colors.transparent;
    final iconTarget = widget.enabled
        ? (open ? c.primary : c.onSurfaceVariant)
        : c.outline;
    if (!_primed) {
      _primed = true;
      _borderColor.snapTo(borderTarget);
      _headerBg.snapTo(headerBgTarget);
      _iconColor.snapTo(iconTarget);
    } else {
      _borderColor.animateTo(
        borderTarget,
        duration: const Duration(milliseconds: 120),
      );
      _headerBg.animateTo(
        headerBgTarget,
        duration: const Duration(milliseconds: 140),
      );
      _iconColor.animateTo(
        iconTarget,
        duration: const Duration(milliseconds: 140),
      );
    }
    height.drive(AetherMotionTokens.expanderHeight, open);
    chevron.drive(_chevronPair, open, open ? 0.0 : -math.pi / 2);

    return ListenableBuilder(
      listenable: _borderColor,
      builder: (_, child) => DecoratedBox(
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(cardRadius),
          border: highContrast
              ? Border.all(
                  color: _borderColor.value,
                  width: AetherTheme.layoutOf(context).hairline,
                )
              : null,
        ),
        child: child,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Action(
            activate: widget.enabled
                ? () {
                    final next = !open;
                    setState(() => local = next);
                    widget.onChanged?.call(next);
                  }
                : null,
            builder: (hover, pressed, focused) {
              if (_hovered != hover) {
                _hovered = hover;
                _borderColor.animateTo(
                  widget.enabled
                      ? (_hovered ? c.outline : c.outlineVariant)
                      : c.outlineVariant,
                  duration: const Duration(milliseconds: 120),
                );
              }
              return ListenableBuilder(
                listenable: Listenable.merge([height, _headerBg, _iconColor]),
                builder: (_, _) {
                  final openFrac = height.value.clamp(0.0, 1.0);
                  final bottomR = openFrac < 0.05 ? cardRadius : 0.0;
                  final headerRadius = BorderRadius.vertical(
                    top: Radius.circular(cardRadius),
                    bottom: Radius.circular(bottomR),
                  );
                  return AetherFocusRing(
                    focused: focused,
                    borderRadius: BorderRadius.circular(cardRadius),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: _headerBg.value,
                        borderRadius: headerRadius,
                      ),
                      child: AetherStateLayer(
                        hovered: widget.enabled && hover,
                        pressed: widget.enabled && pressed,
                        borderRadius: headerRadius,
                        child: Container(
                          constraints: BoxConstraints(
                            minHeight: m.controlHeight + 6,
                          ),
                          padding: EdgeInsets.symmetric(
                            horizontal: widget.paddingSize,
                            vertical: 7,
                          ),
                          child: Row(
                            spacing: 10,
                            children: [
                              ListenableBuilder(
                                listenable: chevron,
                                builder: (_, child) => Transform.rotate(
                                  angle: chevron.value,
                                  child: child,
                                ),
                                child: AetherIcon(
                                  AetherIcons.expandMore,
                                  size: 18,
                                  color: widget.enabled
                                      ? c.onSurfaceVariant
                                      : c.outline,
                                ),
                              ),
                              if (widget.icon != null)
                                AetherIcon(
                                  widget.icon,
                                  size: m.iconSizeButton,
                                  color: _iconColor.value,
                                ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    AetherText(
                                      widget.title,
                                      role: AetherTypeRole.titleSmall,
                                      color: widget.enabled
                                          ? c.onSurface
                                          : c.onSurfaceVariant,
                                    ),
                                    if (widget.subtitle != null)
                                      AetherText(
                                        widget.subtitle!,
                                        role: AetherTypeRole.bodySmall,
                                        color: c.onSurfaceVariant,
                                      ),
                                  ],
                                ),
                              ),
                              ?widget.headerTrailing,
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
          ListenableBuilder(
            listenable: height,
            child: Padding(
              padding: EdgeInsets.all(widget.paddingSize),
              child: widget.child,
            ),
            builder: (_, child) {
              final openFrac = height.value.clamp(0.0, 1.0);
              if (height.value <= 0 && !open) return const SizedBox.shrink();
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Opacity(
                    opacity: (openFrac * 2.0).clamp(0.0, 1.0),
                    child: const AetherDivider(),
                  ),
                  ClipRect(
                    child: Align(
                      alignment: Alignment.topCenter,
                      heightFactor: math.max(0, height.value),
                      child: Opacity(
                        opacity: (openFrac * 1.35).clamp(0.0, 1.0),
                        child: ExcludeFocus(excluding: !open, child: child!),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class AetherAccordion extends StatefulWidget {
  const AetherAccordion({
    super.key,
    required this.children,
    this.multiple = false,
  });
  final List<AetherExpander> children;
  final bool multiple;
  @override
  State<AetherAccordion> createState() => _AccordionState();
}

class _AccordionState extends State<AetherAccordion> {
  final open = <int>{};
  @override
  void initState() {
    super.initState();
    for (final (i, item) in widget.children.indexed) {
      if (item.initiallyExpanded && (widget.multiple || open.isEmpty)) {
        open.add(i);
      }
    }
  }

  @override
  void didUpdateWidget(AetherAccordion old) {
    super.didUpdateWidget(old);
    open.removeWhere((i) => i >= widget.children.length);
    if (!widget.multiple && open.length > 1) open.retainAll([open.first]);
  }

  @override
  Widget build(BuildContext context) => Column(
    spacing: 4,
    children: [
      for (final (i, item) in widget.children.indexed)
        AetherExpander(
          key: item.key,
          title: item.title,
          subtitle: item.subtitle,
          icon: item.icon,
          headerTrailing: item.headerTrailing,
          paddingSize: item.paddingSize,
          enabled: item.enabled,
          expanded: open.contains(i),
          onChanged: (v) {
            setState(() {
              if (!widget.multiple) open.clear();
              if (v) {
                open.add(i);
              } else {
                open.remove(i);
              }
            });
            item.onChanged?.call(v);
          },
          child: item.child,
        ),
    ],
  );
}

enum AetherScrollBarPolicy { asNeeded, alwaysOn, alwaysOff }

class AetherScrollView extends StatefulWidget {
  const AetherScrollView({
    super.key,
    required this.child,
    this.controller,
    this.horizontalController,
    this.alwaysVisible = false,
    this.showTrackOnHover = true,
    this.scrollBarTone = AetherTone.primary,
    this.showEdgeFades = false,
    this.edgeFadeColor,
    this.verticalPolicy = AetherScrollBarPolicy.asNeeded,
    this.horizontalPolicy = AetherScrollBarPolicy.asNeeded,
  });
  final Widget child;
  final ScrollController? controller, horizontalController;
  final bool alwaysVisible, showTrackOnHover, showEdgeFades;
  final AetherTone scrollBarTone;
  final Color? edgeFadeColor;
  final AetherScrollBarPolicy verticalPolicy, horizontalPolicy;
  @override
  State<AetherScrollView> createState() => _ViewState();
}

class _ViewState extends State<AetherScrollView> {
  final localV = ScrollController();
  final localH = ScrollController();
  final _vActive = ValueNotifier<bool>(false);
  final _hActive = ValueNotifier<bool>(false);
  bool _vScrollable = false;
  bool _hScrollable = false;

  ScrollController get _vCtrl => widget.controller ?? localV;
  ScrollController get _hCtrl => widget.horizontalController ?? localH;

  void _updateScrollable() {
    if (!mounted) return;
    final vs = _vCtrl.hasClients && _vCtrl.position.maxScrollExtent > 0.5;
    final hs = _hCtrl.hasClients && _hCtrl.position.maxScrollExtent > 0.5;
    if (vs != _vScrollable || hs != _hScrollable) {
      setState(() {
        _vScrollable = vs;
        _hScrollable = hs;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateScrollable());
  }

  @override
  void dispose() {
    localV.dispose();
    localH.dispose();
    _vActive.dispose();
    _hActive.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final dark = c.scheme.brightness == Brightness.dark;
    final fadeColor =
        widget.edgeFadeColor ??
        (dark ? c.surfaceContainerLow : c.surfaceContainerLowest);
    final enableH =
        widget.horizontalController != null ||
        widget.horizontalPolicy == AetherScrollBarPolicy.alwaysOn;
    final bothScrollable =
        enableH &&
        _vScrollable &&
        _hScrollable &&
        widget.verticalPolicy != AetherScrollBarPolicy.alwaysOff &&
        widget.horizontalPolicy != AetherScrollBarPolicy.alwaysOff;

    Widget content = SingleChildScrollView(
      controller: _vCtrl,
      child: widget.child,
    );
    if (enableH) {
      content = AetherScrollBar(
        controller: _hCtrl,
        axis: Axis.horizontal,
        alwaysVisible: widget.alwaysVisible,
        showTrackOnHover: widget.showTrackOnHover,
        tone: widget.scrollBarTone,
        policy: widget.horizontalPolicy,
        crossAxisActive: _vActive,
        cornerInset: bothScrollable ? 12.0 : 0.0,
        onActiveChanged: (v) => _hActive.value = v,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          controller: _hCtrl,
          child: content,
        ),
      );
    }

    final scrolled = NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _updateScrollable());
        return false;
      },
      child: AetherScrollBar(
        controller: _vCtrl,
        axis: Axis.vertical,
        alwaysVisible: widget.alwaysVisible,
        showTrackOnHover: widget.showTrackOnHover,
        tone: widget.scrollBarTone,
        policy: widget.verticalPolicy,
        crossAxisActive: enableH ? _hActive : null,
        cornerInset: bothScrollable ? 12.0 : 0.0,
        onActiveChanged: (v) => _vActive.value = v,
        child: content,
      ),
    );

    if (!widget.showEdgeFades) return scrolled;
    return Stack(
      children: [
        scrolled,
        Positioned.fill(
          child: IgnorePointer(
            child: ListenableBuilder(
              listenable: _vCtrl,
              builder: (_, _) {
                double topA = 0.0, botA = 0.0;
                if (_vCtrl.hasClients) {
                  final pos = _vCtrl.position;
                  final max = pos.maxScrollExtent;
                  if (max > 0.5) {
                    final total = max + pos.viewportDimension;
                    final ramp = math.max(1.0, total * 0.04);
                    topA = (pos.pixels / ramp).clamp(0.0, 1.0);
                    botA = ((max - pos.pixels) / ramp).clamp(0.0, 1.0);
                  }
                }
                return Stack(
                  children: [
                    if (topA > 0.01)
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: 22,
                        child: Opacity(
                          opacity: topA,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  fadeColor,
                                  fadeColor.withValues(alpha: 0),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (botA > 0.01)
                      Positioned(
                        bottom: 0,
                        left: 0,
                        right: 0,
                        height: 22,
                        child: Opacity(
                          opacity: botA,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  fadeColor.withValues(alpha: 0),
                                  fadeColor,
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class AetherScrollBar extends StatefulWidget {
  const AetherScrollBar({
    super.key,
    required this.controller,
    required this.child,
    this.axis = Axis.vertical,
    this.alwaysVisible = false,
    this.showTrackOnHover = true,
    this.tone = AetherTone.primary,
    this.policy = AetherScrollBarPolicy.asNeeded,
    this.crossAxisActive,
    this.cornerInset = 0.0,
    this.onActiveChanged,
  });
  final ScrollController controller;
  final Widget child;
  final Axis axis;
  final bool alwaysVisible, showTrackOnHover;
  final AetherTone tone;
  final AetherScrollBarPolicy policy;
  final ValueListenable<bool>? crossAxisActive;
  final double cornerInset;
  final ValueChanged<bool>? onActiveChanged;
  @override
  State<AetherScrollBar> createState() => _ScrollState();
}

class _ScrollState extends State<AetherScrollBar> {
  final _trackOpacity = AetherTimedScalar(0.0);
  final _thumbThickness = AetherTimedScalar(5.0);
  final _thumbOpacity = AetherTimedScalar(0.0);
  final _thumbColor = AetherTimedColor(Colors.transparent);
  Timer? _hideTimer;
  bool _scrollActive = false;
  bool _hovered = false;
  bool _pressed = false;
  bool _primed = false;
  bool _dark = true;
  bool _reduced = false;
  double _dragStartOffset = 0;
  double _dragStartPointer = 0;

  bool get _isVertical => widget.axis == Axis.vertical;
  bool get _crossActive => widget.crossAxisActive?.value ?? false;

  bool get _scrollable {
    if (!widget.controller.hasClients) return false;
    return widget.controller.position.maxScrollExtent > 0.5;
  }

  void _setScrollActive(bool v) {
    if (_scrollActive == v) return;
    _scrollActive = v;
    widget.onActiveChanged?.call(v || _hovered || _pressed);
  }

  void _reveal() {
    _hideTimer?.cancel();
    _setScrollActive(true);
    _sync(context);
    if (!_hovered && !_pressed) {
      _hideTimer = Timer(const Duration(milliseconds: 750), () {
        if (!mounted) return;
        _setScrollActive(false);
        _sync(context);
      });
    }
  }

  void _onCrossChanged() {
    if (!mounted) return;
    _sync(context);
  }

  void _sync(BuildContext context, {bool snap = false}) {
    if (!mounted) return;
    final c = AetherTheme.colorsOf(context);
    final accent = widget.tone == AetherTone.neutral
        ? c.onSurface
        : widget.tone.resolve(c).base;
    final scrollable = _scrollable;
    final shouldShow =
        scrollable &&
        widget.policy != AetherScrollBarPolicy.alwaysOff &&
        (widget.alwaysVisible ||
            widget.policy == AetherScrollBarPolicy.alwaysOn ||
            _scrollActive ||
            _crossActive ||
            _hovered ||
            _pressed);
    final trackTarget =
        (widget.showTrackOnHover && scrollable && (_hovered || _pressed))
        ? (_dark ? 0.10 : 0.07)
        : 0.0;
    final thickTarget = _pressed ? 8.0 : (_hovered ? 7.0 : 5.0);
    final thumbOpTarget = shouldShow
        ? (_pressed ? 0.92 : (_hovered ? 0.72 : 0.46))
        : 0.0;
    final thumbColTarget = _pressed
        ? accent
        : (_hovered ? c.onSurfaceVariant : c.outline);

    if (snap || !_primed) {
      _primed = true;
      _trackOpacity.snapTo(trackTarget);
      _thumbThickness.snapTo(thickTarget);
      _thumbOpacity.snapTo(thumbOpTarget);
      _thumbColor.snapTo(thumbColTarget);
      return;
    }
    _trackOpacity.animateTo(
      trackTarget,
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOutCubic,
    );
    _thumbThickness.animateTo(
      thickTarget,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOutCubic,
    );
    _thumbOpacity.animateTo(
      thumbOpTarget,
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
    );
    _thumbColor.animateTo(
      thumbColTarget,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void initState() {
    super.initState();
    widget.crossAxisActive?.addListener(_onCrossChanged);
    widget.controller.addListener(_onControllerTick);
  }

  void _onControllerTick() {
    if (mounted) _sync(context);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dark = AetherTheme.colorsOf(context).scheme.brightness == Brightness.dark;
    _reduced = AetherTheme.motionOf(context).reduceMotion;
    _trackOpacity.reduceMotion = _reduced;
    _thumbThickness.reduceMotion = _reduced;
    _thumbOpacity.reduceMotion = _reduced;
    _thumbColor.reduceMotion = _reduced;
    _sync(context, snap: !_primed);
  }

  @override
  void didUpdateWidget(AetherScrollBar old) {
    super.didUpdateWidget(old);
    if (old.crossAxisActive != widget.crossAxisActive) {
      old.crossAxisActive?.removeListener(_onCrossChanged);
      widget.crossAxisActive?.addListener(_onCrossChanged);
    }
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onControllerTick);
      widget.controller.addListener(_onControllerTick);
    }
    _sync(context);
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    widget.crossAxisActive?.removeListener(_onCrossChanged);
    widget.controller.removeListener(_onControllerTick);
    _trackOpacity.dispose();
    _thumbThickness.dispose();
    _thumbOpacity.dispose();
    _thumbColor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final hideBar = widget.policy == AetherScrollBarPolicy.alwaysOff;
    final merged = Listenable.merge([
      widget.controller,
      _trackOpacity,
      _thumbThickness,
      _thumbOpacity,
      _thumbColor,
    ]);

    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.metrics.axis == widget.axis && n.depth == 0) _reveal();
        return false;
      },
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          ScrollConfiguration(
            behavior: ScrollConfiguration.of(
              context,
            ).copyWith(scrollbars: false),
            child: widget.child,
          ),
          if (!hideBar)
            Positioned(
              left: _isVertical ? (isRtl ? 0 : null) : 0,
              right: _isVertical
                  ? (isRtl ? null : 0)
                  : widget.cornerInset,
              top: _isVertical ? 0 : null,
              bottom: _isVertical ? widget.cornerInset : 0,
              width: _isVertical ? 12 : null,
              height: _isVertical ? null : 12,
              child: LayoutBuilder(
                builder: (context, box) {
                  final trackSpan = math.max(
                    0.0,
                    (_isVertical ? box.maxHeight : box.maxWidth) - 4.0,
                  );
                  return MouseRegion(
                    cursor: _scrollable
                        ? SystemMouseCursors.click
                        : MouseCursor.defer,
                    onEnter: (_) {
                      _hovered = true;
                      widget.onActiveChanged?.call(true);
                      _reveal();
                    },
                    onExit: (_) {
                      _hovered = false;
                      if (!_pressed) {
                        widget.onActiveChanged?.call(_scrollActive);
                        _reveal();
                      }
                    },
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTapDown: (d) {
                        if (!_scrollable) return;
                        final pos = widget.controller.position;
                        final max = pos.maxScrollExtent;
                        final total = max + pos.viewportDimension;
                        final frac = (pos.viewportDimension / total).clamp(
                          0.12,
                          1.0,
                        );
                        final thumbLen = trackSpan * frac;
                        final avail = math.max(1.0, trackSpan - thumbLen);
                        final local =
                            (_isVertical
                                ? d.localPosition.dy
                                : d.localPosition.dx) -
                            2.0;
                        final target = ((local - thumbLen / 2) / avail).clamp(
                          0.0,
                          1.0,
                        );
                        widget.controller.jumpTo(target * max);
                      },
                      onVerticalDragStart: _isVertical
                          ? (d) {
                              if (!_scrollable) return;
                              _pressed = true;
                              _dragStartOffset = widget.controller.offset;
                              _dragStartPointer = d.localPosition.dy;
                              _sync(context);
                            }
                          : null,
                      onVerticalDragUpdate: _isVertical
                          ? (d) {
                              if (!_scrollable) return;
                              final pos = widget.controller.position;
                              final max = pos.maxScrollExtent;
                              final total = max + pos.viewportDimension;
                              final frac = (pos.viewportDimension / total)
                                  .clamp(0.12, 1.0);
                              final avail = math.max(
                                1.0,
                                trackSpan - trackSpan * frac,
                              );
                              final delta =
                                  (d.localPosition.dy - _dragStartPointer) /
                                  avail *
                                  max;
                              widget.controller.jumpTo(
                                (_dragStartOffset + delta).clamp(0.0, max),
                              );
                            }
                          : null,
                      onVerticalDragEnd: _isVertical
                          ? (_) {
                              _pressed = false;
                              _reveal();
                            }
                          : null,
                      onVerticalDragCancel: _isVertical
                          ? () {
                              _pressed = false;
                              _reveal();
                            }
                          : null,
                      onHorizontalDragStart: !_isVertical
                          ? (d) {
                              if (!_scrollable) return;
                              _pressed = true;
                              _dragStartOffset = widget.controller.offset;
                              _dragStartPointer = d.localPosition.dx;
                              _sync(context);
                            }
                          : null,
                      onHorizontalDragUpdate: !_isVertical
                          ? (d) {
                              if (!_scrollable) return;
                              final pos = widget.controller.position;
                              final max = pos.maxScrollExtent;
                              final total = max + pos.viewportDimension;
                              final frac = (pos.viewportDimension / total)
                                  .clamp(0.12, 1.0);
                              final avail = math.max(
                                1.0,
                                trackSpan - trackSpan * frac,
                              );
                              final delta =
                                  (d.localPosition.dx - _dragStartPointer) /
                                  avail *
                                  max;
                              widget.controller.jumpTo(
                                (_dragStartOffset + delta).clamp(0.0, max),
                              );
                            }
                          : null,
                      onHorizontalDragEnd: !_isVertical
                          ? (_) {
                              _pressed = false;
                              _reveal();
                            }
                          : null,
                      onHorizontalDragCancel: !_isVertical
                          ? () {
                              _pressed = false;
                              _reveal();
                            }
                          : null,
                      child: ListenableBuilder(
                        listenable: merged,
                        builder: (_, _) {
                          final scrollable = _scrollable;
                          double thumbPos = 0.0, thumbLen = 0.0;
                          if (scrollable && trackSpan > 0) {
                            final pos = widget.controller.position;
                            final max = pos.maxScrollExtent;
                            final total = max + pos.viewportDimension;
                            final frac = (pos.viewportDimension / total).clamp(
                              0.12,
                              1.0,
                            );
                            thumbLen = trackSpan * frac;
                            final avail = math.max(0.0, trackSpan - thumbLen);
                            thumbPos = avail * (pos.pixels / max).clamp(0.0, 1.0);
                          }
                          final thick = _thumbThickness.value;
                          return CustomPaint(
                            size: Size.infinite,
                            painter: _ScrollBarPainter(
                              vertical: _isVertical,
                              rtl: isRtl,
                              trackOpacity: _trackOpacity.value,
                              trackColor: c.onSurface,
                              thumbOpacity: _thumbOpacity.value,
                              thumbColor: _thumbColor.value,
                              thumbPos: thumbPos + 2.0,
                              thumbLen: thumbLen,
                              thumbThickness: thick,
                              scrollable: scrollable,
                            ),
                          );
                        },
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _ScrollBarPainter extends CustomPainter {
  _ScrollBarPainter({
    required this.vertical,
    required this.rtl,
    required this.trackOpacity,
    required this.trackColor,
    required this.thumbOpacity,
    required this.thumbColor,
    required this.thumbPos,
    required this.thumbLen,
    required this.thumbThickness,
    required this.scrollable,
  });
  final bool vertical, rtl, scrollable;
  final double trackOpacity, thumbOpacity, thumbPos, thumbLen, thumbThickness;
  final Color trackColor, thumbColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (trackOpacity > 0.002) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          const Radius.circular(4),
        ),
        Paint()
          ..color = trackColor.withValues(alpha: trackColor.a * trackOpacity),
      );
    }
    if (!scrollable || thumbOpacity <= 0.002 || thumbLen <= 0.5) return;
    final Rect thumbRect;
    if (vertical) {
      final x = rtl ? 2.0 : (size.width - 2.0 - thumbThickness);
      thumbRect = Rect.fromLTWH(x, thumbPos, thumbThickness, thumbLen);
    } else {
      final y = size.height - 2.0 - thumbThickness;
      thumbRect = Rect.fromLTWH(thumbPos, y, thumbLen, thumbThickness);
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        thumbRect,
        Radius.circular(thumbThickness * 0.5),
      ),
      Paint()
        ..color = thumbColor.withValues(alpha: thumbColor.a * thumbOpacity),
    );
  }

  @override
  bool shouldRepaint(_ScrollBarPainter old) =>
      old.vertical != vertical ||
      old.rtl != rtl ||
      old.trackOpacity != trackOpacity ||
      old.trackColor != trackColor ||
      old.thumbOpacity != thumbOpacity ||
      old.thumbColor != thumbColor ||
      old.thumbPos != thumbPos ||
      old.thumbLen != thumbLen ||
      old.thumbThickness != thumbThickness ||
      old.scrollable != scrollable;
}
