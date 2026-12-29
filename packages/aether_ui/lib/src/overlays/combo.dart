part of 'overlays.dart';

/// Controlled selection. Pass selectedValues and onSelectionChanged for chips.
class AetherComboBox<T> extends StatefulWidget {
  const AetherComboBox({
    super.key,
    required this.items,
    this.value,
    this.onChanged,
    this.selectedValues,
    this.onSelectionChanged,
    this.labelFor,
    this.placeholder = 'Select',
    this.searchable = false,
    this.clearable = false,
    this.pill = false,
    this.invalid = false,
    this.enabled = true,
    this.morphEnabled = true,
    this.adaptToMobileSheet = false,
    this.searchHintText = 'Filter…',
    this.leadingIcon,
    this.size = AetherControlSize.standard,
    this.controller,
    this.popupMaxHeight = 260,
  });
  final List<T> items;
  final T? value;
  final ValueChanged<T?>? onChanged;
  final List<T>? selectedValues;
  final ValueChanged<List<T>>? onSelectionChanged;
  final String Function(T)? labelFor;
  final String placeholder, searchHintText;
  final bool searchable,
      clearable,
      pill,
      invalid,
      enabled,
      morphEnabled,
      adaptToMobileSheet;
  final AetherIconName? leadingIcon;
  final AetherControlSize size;
  final AetherOverlayController? controller;
  final double popupMaxHeight;
  @override
  State<AetherComboBox<T>> createState() => _ComboState<T>();
}

class _ComboState<T> extends State<AetherComboBox<T>> {
  final local = AetherOverlayController();
  AetherOverlayController get control => widget.controller ?? local;
  final focus = FocusNode(), searchFocus = FocusNode();
  final chevron = AetherSpringController(spec: _spec(560, .56));
  final focusExpand = AetherSpringController(
    spec: AetherMotionTokens.inputFocus.enter,
  );
  late final clearSpring = AetherSpringController(
    value: _hasClear ? 1.0 : 0.0,
    spec: _spec(900, .56),
  );
  bool focused = false, open = false, hovered = false, pressed = false;
  bool _wasActive = false;
  String query = '';

  bool get _hasClear {
    final selected =
        widget.selectedValues ?? [if (widget.value != null) widget.value as T];
    return widget.enabled && widget.clearable && selected.isNotEmpty;
  }

  String label(T item) => widget.labelFor?.call(item) ?? item.toString();
  bool get multi => widget.selectedValues != null;

  void select(T item) {
    if (!multi) {
      widget.onChanged?.call(item);
      return;
    }
    final list = [...widget.selectedValues!];
    if (!list.remove(item)) list.add(item);
    widget.onSelectionChanged?.call(list);
  }

  void _syncFocusExpand(bool active, bool reduceMotion) {
    if (active == _wasActive) return;
    _wasActive = active;
    focusExpand.reduceMotion = reduceMotion;
    focusExpand.updateSpec(
      active
          ? AetherMotionTokens.inputFocus.enter
          : AetherMotionTokens.inputFocus.exit,
    );
    focusExpand.animateTo(active ? 1.0 : 0.0);
    if (active && !reduceMotion && focusExpand.velocity < 12.0) {
      focusExpand.kick(12.0 - focusExpand.velocity);
    }
  }

  void _syncSprings({bool? nextFocused, bool? nextOpen}) {
    final f = nextFocused ?? focused;
    final o = nextOpen ?? open;
    final reduce = focusExpand.reduceMotion;
    final active = widget.enabled && (f || o);
    _syncFocusExpand(active, reduce);
    chevron.animateTo(o ? 1.0 : 0.0);
    clearSpring.animateTo(_hasClear ? 1.0 : 0.0);
  }

  @override
  void didUpdateWidget(AetherComboBox<T> old) {
    super.didUpdateWidget(old);
    if (!widget.enabled && old.enabled) {
      hovered = false;
      pressed = false;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncSprings();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = AetherTheme.motionOf(context).reduceMotion;
    chevron.reduceMotion = reduce;
    focusExpand.reduceMotion = reduce;
    clearSpring.reduceMotion = reduce;
  }

  @override
  void dispose() {
    focus.dispose();
    searchFocus.dispose();
    chevron.dispose();
    focusExpand.dispose();
    clearSpring.dispose();
    super.dispose();
  }

  Widget popup(
    BuildContext context,
    Rect rect,
    Size size,
    AetherOverlayController c,
  ) {
    final filtered = widget.items
        .where((v) => label(v).toLowerCase().contains(query))
        .toList();
    final metrics = AetherTheme.metricsOf(context);
    final useMobileSheet =
        widget.adaptToMobileSheet &&
        (AetherTheme.layoutOf(context).sizeClass ==
                AetherWindowSizeClass.compact ||
            AetherTheme.modalityOf(context).hoverSuppressed);
    final selected = filtered.indexWhere((v) => v == widget.value);
    final maxH = useMobileSheet
        ? math.max(widget.popupMaxHeight, 360.0)
        : widget.popupMaxHeight;
    return _place(
      context,
      rect,
      size,
      c,
      _Rows(
        [
          for (final v in filtered)
            AetherMenuItem(
              label(v),
              checked:
                  widget.selectedValues?.contains(v) ?? (widget.value == v),
              keepOpen: multi,
              onPressed: () => select(v),
            ),
        ],
        c,
        c.close,
        combo: true,
        morphEnabled: widget.morphEnabled,
        mobileSheet: useMobileSheet,
        initial: selected,
        filter: query,
        header: widget.searchable
            ? Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: AetherTextField(
                  focusNode: searchFocus,
                  hintText: widget.searchHintText,
                  leadingIcon: AetherIcons.search,
                  textInputAction: TextInputAction.search,
                  clearOnEscape: false,
                  onChanged: (s) => setState(() => query = s.toLowerCase()),
                ),
              )
            : null,
      ),
      width: rect.width,
      morphEnabled: widget.morphEnabled,
      mobileSheet: useMobileSheet,
      height: math.min(
        maxH,
        10 +
            (widget.searchable ? metrics.controlHeight + 4 : 0) +
            math.max(48, filtered.length * (metrics.menuItemHeight + 2)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = widget,
        theme = AetherTheme.of(context),
        m = theme.metrics,
        c = theme.colors;
    final dark = theme.brightness == Brightness.dark;
    final reduce = theme.motion.reduceMotion;
    final h = w.size.height(m), icon = w.size.icon(m);
    final selected = w.selectedValues ?? [if (w.value != null) w.value as T];
    final clear = w.enabled && w.clearable && selected.isNotEmpty;
    final active = w.enabled && (focused || open);
    final accent = w.invalid ? c.danger : c.primary;

    final targetFill = !w.enabled
        ? c.surfaceContainer
        : dark
        ? c.surfaceContainerLow
        : c.surfaceContainerLowest;
    final targetBorder = w.invalid
        ? c.danger
        : !w.enabled
        ? c.outlineVariant
        : active
        ? c.primary
        : c.outline;
    final targetLeadingColor = !w.enabled
        ? c.outline
        : w.invalid
        ? c.danger
        : active
        ? c.primary
        : c.onSurfaceVariant;
    final chevronColor = w.invalid
        ? c.danger
        : w.enabled
        ? c.onSurfaceVariant
        : c.outline;

    return AetherOverlayAnchor(
      layer: AetherOverlayLayer.menu,
      kind: AetherPopupKind.comboBox,
      controller: control,
      enabled: w.enabled,
      morphEnabled: w.morphEnabled,
      shakeStyle: AetherShakeStyle.standard,
      closeTimeout: w.morphEnabled
          ? const Duration(milliseconds: 175)
          : Duration.zero,
      builder: popup,
      onChanged: (value) {
        if (value && w.searchable) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && open) searchFocus.requestFocus();
          });
        }
        setState(() {
          open = value;
          query = '';
        });
        _syncSprings(nextOpen: value);
      },
      child: Builder(
        builder: (context) {
          final owner = control._owner!;
          return ListenableBuilder(
            listenable: owner.shakeListenable,
            builder: (_, body) => Transform.translate(
              offset: Offset(owner.shakeOffset, 0),
              child: body,
            ),
            child: Focus(
              focusNode: focus,
              canRequestFocus: w.enabled,
              onFocusChange: (v) {
                setState(() => focused = v);
                _syncSprings(nextFocused: v);
              },
              onKeyEvent: (_, e) {
                if (e is KeyDownEvent &&
                    [
                      LogicalKeyboardKey.arrowDown,
                      LogicalKeyboardKey.arrowUp,
                      LogicalKeyboardKey.space,
                      LogicalKeyboardKey.enter,
                    ].contains(e.logicalKey)) {
                  control.open();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: Semantics(
                button: true,
                expanded: open,
                enabled: w.enabled,
                child: MouseRegion(
                  cursor: w.enabled
                      ? SystemMouseCursors.click
                      : SystemMouseCursors.basic,
                  onEnter: w.enabled
                      ? (_) => setState(() => hovered = true)
                      : null,
                  onExit: (_) {
                    if (hovered) setState(() => hovered = false);
                  },
                  child: Listener(
                    onPointerDown: w.enabled
                        ? (_) => setState(() => pressed = true)
                        : null,
                    onPointerUp: (_) {
                      if (pressed) setState(() => pressed = false);
                    },
                    onPointerCancel: (_) {
                      if (pressed) setState(() => pressed = false);
                    },
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: w.enabled
                          ? () {
                              focus.requestFocus();
                              control.open();
                            }
                          : null,
                      child: Builder(
                        builder: (ctx) {
                          final lab = w.enabled
                              ? AetherSurfaceLab.maybeOf(ctx)
                              : null;
                          final rowContent = SizedBox(
                            height: h,
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: m.formPaddingH,
                              ),
                              child: Row(
                                spacing: 6,
                                children: [
                                  if (w.leadingIcon != null)
                                    AetherAnimatedColor(
                                      color: targetLeadingColor,
                                      duration: const Duration(
                                        milliseconds: 120,
                                      ),
                                      curve: Curves.easeOutCubic,
                                      reduceMotion: reduce,
                                      builder: (_, color, _) => AetherIcon(
                                        w.leadingIcon!,
                                        size: icon,
                                        color: color,
                                      ),
                                    ),
                                  Expanded(
                                    child: multi && selected.isNotEmpty
                                        ? _Chips(
                                            selected.map(label).toList(),
                                            enabled: w.enabled,
                                            onRemove: (i) =>
                                                select(selected[i]),
                                          )
                                        : Text(
                                            selected.isEmpty
                                                ? w.placeholder
                                                : label(selected.first),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.typography
                                                .style(w.size.body)
                                                .copyWith(
                                                  color:
                                                      selected.isEmpty ||
                                                          !w.enabled
                                                      ? c.outline
                                                      : c.onSurface,
                                                ),
                                          ),
                                  ),
                                  ListenableBuilder(
                                    listenable: clearSpring,
                                    builder: (_, child) {
                                      final v = clearSpring.value;
                                      if (!clear && v <= 0.02) {
                                        return const SizedBox.shrink();
                                      }
                                      return IgnorePointer(
                                        ignoring: !clear,
                                        child: Opacity(
                                          opacity: v.clamp(0.0, 1.0),
                                          child: Transform.scale(
                                            scale: math.max(0.0, v),
                                            child: child,
                                          ),
                                        ),
                                      );
                                    },
                                    child: AetherIconButton(
                                      icon: AetherIcons.close,
                                      semanticLabel: 'Clear selection',
                                      size: AetherControlSize.small,
                                      onPressed: clear
                                          ? () {
                                              if (multi) {
                                                w.onSelectionChanged?.call(
                                                  <T>[],
                                                );
                                              } else {
                                                w.onChanged?.call(null);
                                              }
                                            }
                                          : null,
                                    ),
                                  ),
                                  ListenableBuilder(
                                    listenable: chevron,
                                    builder: (_, child) => Transform.rotate(
                                      angle: math.pi * chevron.value,
                                      child: child,
                                    ),
                                    child: AetherIcon(
                                      AetherIcons.expandMore,
                                      size: icon,
                                      color: chevronColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                          return AetherFocusRing(
                            focused: focused,
                            borderRadius: BorderRadius.circular(
                              w.pill ? h * 0.5 : theme.shapes.sm,
                            ),
                            child: AetherAnimatedColor(
                              color: targetFill,
                              duration: const Duration(milliseconds: 120),
                              curve: Curves.easeOutCubic,
                              reduceMotion: reduce,
                              builder: (_, fill, _) => AetherAnimatedColor(
                                color: targetBorder,
                                duration: const Duration(milliseconds: 120),
                                curve: Curves.easeOutCubic,
                                reduceMotion: reduce,
                                builder: (_, borderColor, _) => Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    Positioned.fill(
                                      child: IgnorePointer(
                                        child: ListenableBuilder(
                                          listenable: focusExpand,
                                          builder: (_, _) {
                                            final raw = focusExpand.value;
                                            final expand = raw * 2.0;
                                            final haloSpread = math.max(
                                              0.0,
                                              raw,
                                            );
                                            final haloOpacity = haloSpread
                                                .clamp(0.0, 1.0);
                                            final bgR = w.pill
                                                ? (h + expand * 2.0) * 0.5
                                                : theme.shapes.sm +
                                                      math.max(0.0, expand) *
                                                          0.5;
                                            final radius =
                                                BorderRadius.circular(bgR);
                                            return Stack(
                                              clipBehavior: Clip.none,
                                              children: [
                                                if (haloOpacity > 0.005)
                                                  Positioned(
                                                    left:
                                                        -expand -
                                                        3.0 * haloSpread,
                                                    right:
                                                        -expand -
                                                        3.0 * haloSpread,
                                                    top:
                                                        -expand -
                                                        3.0 * haloSpread,
                                                    bottom:
                                                        -expand -
                                                        3.0 * haloSpread,
                                                    child: Opacity(
                                                      opacity: haloOpacity,
                                                      child: DecoratedBox(
                                                        decoration: BoxDecoration(
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                bgR +
                                                                    3.0 *
                                                                        haloSpread,
                                                              ),
                                                          border: Border.all(
                                                            width: 4,
                                                            color: accent
                                                                .withValues(
                                                                  alpha: dark
                                                                      ? 0.26
                                                                      : 0.18,
                                                                ),
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                Positioned(
                                                  left: -expand,
                                                  right: -expand,
                                                  top: -expand,
                                                  bottom: -expand,
                                                  child: AetherSurfaceBox(
                                                    lab: lab,
                                                    borderRadius: radius,
                                                    fill: fill,
                                                    borderColor: borderColor,
                                                    borderWidth:
                                                        theme.layout.hairline,
                                                    inset: true,
                                                    castShadow: false,
                                                    child: _TimedStateLayer(
                                                      hovered:
                                                          w.enabled &&
                                                          hovered &&
                                                          !open,
                                                      pressed:
                                                          w.enabled && pressed,
                                                      color: c.onSurface,
                                                      borderRadius: radius,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            );
                                          },
                                        ),
                                      ),
                                    ),
                                    rowContent,
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Chips extends StatelessWidget {
  const _Chips(this.labels, {this.enabled = true, this.onRemove});
  final List<String> labels;
  final bool enabled;
  final ValueChanged<int>? onRemove;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final style = AetherTheme.typographyOf(context)
          .style(AetherTypeRole.labelSmall);
      final closable = enabled && onRemove != null;
      double measure(String text, {bool withClose = false}) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        final width = painter.width.ceilToDouble() + (withClose ? 34 : 16);
        painter.dispose();
        return width;
      }

      final widths = <double>[];
      var available = box.maxWidth;
      for (final label in labels) {
        final n = labels.length - widths.length - 1;
        final width = math.min(120.0, measure(label, withClose: closable));
        final reserve = n == 0 ? 0 : measure('+$n') + 4;
        if (width + reserve > available) break;
        widths.add(width);
        available -= width + 4;
      }
      final more = labels.length - widths.length;
      Widget tag(String text, {VoidCallback? onClose, AetherTone? tone}) =>
          AetherTag(
            label: text,
            size: AetherControlSize.small,
            tone: tone ?? AetherTone.primary,
            enabled: enabled,
            onClose: onClose,
          );
      return ClipRect(
        child: Row(
          spacing: 4,
          children: [
            for (var i = 0; i < widths.length; i++)
              SizedBox(
                width: widths[i],
                child: tag(
                  labels[i],
                  onClose: closable ? () => onRemove!(i) : null,
                ),
              ),
            if (more > 0)
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: tag('+$more', tone: AetherTone.neutral),
                ),
              ),
          ],
        ),
      );
    },
  );
}
