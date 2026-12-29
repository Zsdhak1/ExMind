part of 'overlays.dart';

sealed class AetherMenuEntry {
  const AetherMenuEntry();
}

class AetherMenuSectionHeader extends AetherMenuEntry {
  const AetherMenuSectionHeader(this.label);
  final String label;
}

class AetherMenuSeparator extends AetherMenuEntry {
  const AetherMenuSeparator();
}

class AetherMenuItem extends AetherMenuEntry {
  const AetherMenuItem(
    this.label, {
    this.icon,
    this.iconWidget,
    this.shortcut,
    this.enabled = true,
    this.destructive = false,
    this.checked,
    this.onPressed,
    this.submenu = const [],
    this.keepOpen = false,
  });
  final String label;
  final String? shortcut;
  final AetherIconName? icon;
  final Widget? iconWidget;
  final bool enabled, destructive, keepOpen;
  final bool? checked;
  final VoidCallback? onPressed;
  final List<AetherMenuEntry> submenu;
}

typedef AetherTriggerBuilder = Widget Function(
  BuildContext context,
  VoidCallback open,
);

class AetherMenu extends StatelessWidget {
  const AetherMenu({
    super.key,
    required this.items,
    required this.trigger,
    this.width = 224,
    this.onChanged,
    this.controller,
    this.morphEnabled = true,
    this.adaptToMobileSheet = false,
  });
  final List<AetherMenuEntry> items;
  final AetherTriggerBuilder trigger;
  final AetherOverlayController? controller;
  final double width;
  final ValueChanged<bool>? onChanged;
  final bool morphEnabled, adaptToMobileSheet;
  @override
  Widget build(BuildContext context) => AetherOverlayAnchor(
    layer: AetherOverlayLayer.menu,
    controller: controller,
    onChanged: onChanged,
    kind: AetherPopupKind.menu,
    morphEnabled: morphEnabled,
    closeTimeout: morphEnabled
        ? const Duration(milliseconds: 185)
        : Duration.zero,
    builder: (context, rect, size, c) {
      final useMobileSheet =
          adaptToMobileSheet &&
          (AetherTheme.layoutOf(context).sizeClass ==
                  AetherWindowSizeClass.compact ||
              AetherTheme.modalityOf(context).hoverSuppressed);
      return _menu(
        context,
        rect,
        size,
        c,
        items,
        width,
        c.close,
        morphEnabled: morphEnabled,
        mobileSheet: useMobileSheet,
      );
    },
    childBuilder: (context, handle) => GestureDetector(
      onSecondaryTapDown: (e) => handle.openAt(e.globalPosition),
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.f10, shift: true):
              handle.open,
          const SingleActivator(LogicalKeyboardKey.contextMenu): handle.open,
        },
        child: trigger(context, handle.open),
      ),
    ),
  );
}

Widget _menu(
  BuildContext context,
  Rect rect,
  Size size,
  AetherOverlayController c,
  List<AetherMenuEntry> items,
  double width,
  VoidCallback closeAll, {
  bool side = false,
  bool preferAbove = false,
  bool morphEnabled = true,
  bool mobileSheet = false,
}) {
  final m = AetherTheme.metricsOf(context);
  return _place(
    context,
    rect,
    size,
    c,
    _Rows(
      items,
      c,
      closeAll,
      side: side,
      morphEnabled: morphEnabled,
      mobileSheet: mobileSheet,
    ),
    width: width,
    preferAbove: preferAbove,
    height: math.min(
      440,
      12 + items.fold<double>(0, (h, e) => h + _stride(e, m)),
    ),
    side: side,
    morphEnabled: morphEnabled,
    adaptiveStart: !side && !mobileSheet,
    overlap: side ? 4 : 0,
    mobileSheet: mobileSheet,
  );
}

double _stride(AetherMenuEntry item, AetherMetrics metrics) => switch (item) {
  AetherMenuSeparator() => 11,
  AetherMenuSectionHeader() => 28,
  _ => metrics.menuItemHeight + 2,
};

class _Rows extends StatefulWidget {
  const _Rows(
    this.items,
    this.controller,
    this.closeAll, {
    this.combo = false,
    this.side = false,
    this.morphEnabled = true,
    this.mobileSheet = false,
    this.header,
    this.initial = -1,
    this.filter = '',
  });
  final List<AetherMenuEntry> items;
  final AetherOverlayController controller;
  final VoidCallback closeAll;
  final bool combo, side, morphEnabled, mobileSheet;
  final int initial;
  final String filter;
  final Widget? header;
  @override
  State<_Rows> createState() => _RowsState();
}

class _RowsState extends State<_Rows> {
  late final indicator = AetherHoverIndicatorController(
    geometrySpec: _spec(1600, .85),
    leaveDelay: widget.combo ? const Duration(milliseconds: 32) : Duration.zero,
  );
  final scroll = ScrollController();
  final sub = <int, AetherOverlayController>{};
  final _stack = <({String title, List<AetherMenuEntry> items})>[];
  List<AetherMenuEntry> get _currentItems =>
      _stack.isEmpty ? widget.items : _stack.last.items;
  Timer? _submenuTimer;
  int _pendingSubmenu = -1;
  int _hoveredRowIndex = -1;
  bool get _keyboardHighlightActive => indicator.keyboardHighlightActive;
  late int cursor = widget.initial;
  final rects = <Rect>[];

  @override
  void didUpdateWidget(_Rows old) {
    super.didUpdateWidget(old);
    if (old.filter != widget.filter) {
      _cancelSubmenuTimer();
      _stack.clear();
      cursor = widget.initial;
      _hoveredRowIndex = -1;
      indicator
        ..clearKeyboardHighlight()
        ..pointerExit();
      if (scroll.hasClients) scroll.jumpTo(0);
    }
  }

  void _popSubmenu() {
    if (_stack.isEmpty) return;
    _stack.removeLast();
    cursor = -1;
    _hoveredRowIndex = -1;
    indicator
      ..clearKeyboardHighlight()
      ..pointerExit();
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() {});
  }

  void _cancelSubmenuTimer() {
    _submenuTimer?.cancel();
    _submenuTimer = null;
    _pendingSubmenu = -1;
  }

  @override
  void dispose() {
    _cancelSubmenuTimer();
    scroll.dispose();
    indicator.dispose();
    super.dispose();
  }

  AetherMenuItem? item(int i) =>
      i >= 0 &&
          i < _currentItems.length &&
          _currentItems[i] is AetherMenuItem &&
          (_currentItems[i] as AetherMenuItem).enabled
      ? _currentItems[i] as AetherMenuItem
      : null;

  AetherHoverTone tone(int i) => item(i)!.destructive
      ? AetherHoverTone.destructive
      : AetherHoverTone.standard;

  void hover(int i) {
    if (indicator.hoverSuppressed) return;
    _hoveredRowIndex = i;
    indicator
      ..pointerEnter()
      ..hover(i, rects[i], tone: tone(i));
    if (!widget.combo && !widget.mobileSheet) {
      for (final entry in sub.entries) {
        if (entry.key != i && entry.value.isOpen) {
          entry.value.close();
        }
      }
      final row = item(i);
      if (row != null && row.submenu.isNotEmpty) {
        if (_pendingSubmenu != i && !(sub[i]?.isOpen ?? false)) {
          _cancelSubmenuTimer();
          _pendingSubmenu = i;
          _submenuTimer = Timer(const Duration(milliseconds: 120), () {
            if (!mounted ||
                _hoveredRowIndex != i ||
                widget.controller._owner?.isClosing != false) {
              return;
            }
            sub[i]?.open();
          });
        }
      } else {
        _cancelSubmenuTimer();
      }
    }
  }

  void invokeRow(int i) {
    if (widget.controller._owner?.closing != false) return;
    _cancelSubmenuTimer();
    final row = item(i);
    if (row == null) return;
    if (row.submenu.isNotEmpty) {
      if (widget.mobileSheet) {
        _stack.add((title: row.label, items: row.submenu));
        cursor = -1;
        _hoveredRowIndex = -1;
        indicator
          ..clearKeyboardHighlight()
          ..pointerExit();
        if (scroll.hasClients) scroll.jumpTo(0);
        setState(() {});
      } else {
        sub[i]?.open();
      }
      return;
    }
    if (!row.keepOpen) widget.closeAll();
    row.onPressed?.call();
  }

  KeyEventResult keyEvent(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (widget.mobileSheet && _stack.isNotEmpty) {
        _popSubmenu();
        return KeyEventResult.handled;
      }
      if (widget.side) {
        widget.controller.close();
        return KeyEventResult.handled;
      }
    }
    final down = key == LogicalKeyboardKey.arrowDown;
    if (down || key == LogicalKeyboardKey.arrowUp) {
      final n = _currentItems.length;
      if (n == 0) return KeyEventResult.handled;
      var next = cursor < 0 && !down ? 0 : cursor;
      for (var j = 0; j < n; j++) {
        next = (next + (down ? 1 : -1)) % n;
        if (item(next) == null) continue;
        _hoveredRowIndex = -1;
        cursor = next;
        final r = rects[next];
        indicator.setKeyboardHighlight(next, r, tone: tone(next));
        if (scroll.hasClients) {
          final p = scroll.position;
          if (r.top < p.pixels) {
            scroll.jumpTo(r.top);
          } else if (r.bottom > p.pixels + p.viewportDimension) {
            scroll.jumpTo(r.bottom - p.viewportDimension);
          }
        }
        break;
      }
      return KeyEventResult.handled;
    }
    final index = _keyboardHighlightActive ? cursor : _hoveredRowIndex;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.space && widget.header == null ||
        key == LogicalKeyboardKey.arrowRight &&
            item(index)?.submenu.isNotEmpty == true) {
      invokeRow(index < 0 ? cursor : index);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final m = AetherTheme.metricsOf(context);
    final colors = AetherTheme.colorsOf(context);
    final shapes = AetherTheme.shapesOf(context);
    final items = _currentItems;
    final body = Focus(
      autofocus: true,
      onKeyEvent: keyEvent,
      child: Padding(
        padding: EdgeInsets.all(widget.combo ? 5 : 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.mobileSheet)
              SizedBox(
                height: 16,
                width: double.infinity,
                child: Center(
                  child: Container(
                    width: 34,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.outlineVariant,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
            if (widget.mobileSheet && _stack.isNotEmpty) ...[
              AetherInteractive(
                onActivate: _popSubmenu,
                semanticButton: true,
                semanticLabel: 'Back',
                focusRingBorderRadius: BorderRadius.circular(shapes.sm),
                builder: (hovered, pressed, _) => AetherStateLayer(
                  hovered: hovered,
                  pressed: pressed,
                  color: colors.onSurface,
                  borderRadius: BorderRadius.circular(shapes.sm),
                  child: SizedBox(
                    height: math.max(36, m.menuItemHeight + 4),
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: m.menuPaddingH),
                      child: Row(
                        spacing: 8,
                        children: [
                          AetherIcon(
                            AetherIcons.arrowBack,
                            size: 18,
                            color: colors.onSurface,
                          ),
                          Expanded(
                            child: Text(
                              _stack.last.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleSmall
                                  ?.copyWith(color: colors.onSurface),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const AetherDivider(),
            ],
            ?widget.header,
            Flexible(
              child: SingleChildScrollView(
                controller: scroll,
                child: LayoutBuilder(
                  builder: (_, constraints) {
                    rects.clear();
                    double y = 0;
                    for (final entry in items) {
                      final h = _stride(entry, m);
                      rects.add(
                        Rect.fromLTWH(0, y, constraints.maxWidth, h - 2),
                      );
                      y += h;
                    }
                    return Stack(
                      children: [
                        Positioned.fill(
                          child: AetherHoverIndicatorLayer(
                            controller: indicator,
                            borderRadius: BorderRadius.circular(shapes.sm),
                            alpha: 0.08,
                            dangerAlpha: 0.10,
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (items.isEmpty)
                              const Padding(
                                padding: EdgeInsets.all(12),
                                child: Text('No matches'),
                              ),
                            for (var i = 0; i < items.length; i++)
                              SizedBox(
                                height: rects[i].height + 2,
                                child: Padding(
                                  padding: const EdgeInsets.only(bottom: 2),
                                  child: row(i),
                                ),
                              ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return widget.mobileSheet ? SafeArea(top: false, child: body) : body;
  }

  Widget row(int i) {
    final e = _currentItems[i],
        colors = AetherTheme.colorsOf(context),
        t = Theme.of(context).textTheme;
    if (e is AetherMenuSeparator) {
      return const Center(child: AetherDivider(insetStart: 8, insetEnd: 8));
    }
    if (e is AetherMenuSectionHeader) {
      return Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Text(
            e.label,
            style: t.labelSmall?.copyWith(color: colors.onSurfaceVariant),
          ),
        ),
      );
    }
    final r = e as AetherMenuItem;
    final tile = _MenuRow(
      item: r,
      combo: widget.combo,
      onHover: () => hover(i),
      onHoverEvent: (event) {
        final input = AetherTheme.inputOf(context);
        // Hover dispatch precedes the enclosing input listener on the first
        // mouse event after a touch. Resolve modality before accepting this row.
        input.handlePointer(event);
        indicator.hoverSuppressed = input.hoverSuppressed;
        hover(i);
      },
      onExit: () {
        if (_hoveredRowIndex == i) {
          _hoveredRowIndex = -1;
          if (_pendingSubmenu == i) _cancelSubmenuTimer();
          indicator.pointerExit();
        }
      },
      onTap: () => invokeRow(i),
    );
    if (r.submenu.isEmpty || widget.mobileSheet) return tile;
    final handle = sub.putIfAbsent(i, AetherOverlayController.new);
    return AetherOverlayAnchor(
      layer: AetherOverlayLayer.menu,
      kind: AetherPopupKind.menu,
      morphEnabled: widget.morphEnabled,
      closeTimeout: widget.morphEnabled
          ? const Duration(milliseconds: 185)
          : Duration.zero,
      controller: handle,
      builder: (context, rect, size, c) => _menu(
        context,
        rect,
        size,
        c,
        r.submenu,
        212,
        () {
          c.close();
          widget.closeAll();
        },
        side: true,
        morphEnabled: widget.morphEnabled,
      ),
      child: tile,
    );
  }
}

class _MenuRow extends StatefulWidget {
  const _MenuRow({
    required this.item,
    required this.combo,
    required this.onHover,
    required this.onHoverEvent,
    required this.onExit,
    required this.onTap,
  });

  final AetherMenuItem item;
  final bool combo;
  final VoidCallback onHover, onExit, onTap;
  final ValueChanged<PointerHoverEvent> onHoverEvent;

  @override
  State<_MenuRow> createState() => _MenuRowState();
}

class _MenuRowState extends State<_MenuRow> {
  final _pressScale = AetherTimedScalar(1.0);
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
    if (!widget.combo) {
      _pressScale.reduceMotion = AetherTheme.motionOf(context).reduceMotion;
      _pressScale.animateTo(
        value ? 0.985 : 1.0,
        duration: const Duration(milliseconds: 90),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _pressScale.reduceMotion = AetherTheme.motionOf(context).reduceMotion;
  }

  @override
  void dispose() {
    _pressScale.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.item;
    final colors = AetherTheme.colorsOf(context);
    final shapes = AetherTheme.shapesOf(context);
    final t = Theme.of(context).textTheme;
    final selectedCombo = widget.combo && r.checked == true;
    final fg = !r.enabled
        ? colors.outline
        : r.destructive
        ? colors.danger
        : selectedCombo
        ? colors.onPrimaryContainer
        : colors.onSurface;
    final stateColor = r.destructive
        ? colors.danger
        : selectedCombo
        ? colors.onPrimaryContainer
        : colors.onSurface;
    final radius = BorderRadius.circular(shapes.sm);
    final rowContent = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: widget.combo
            ? 10
            : AetherTheme.metricsOf(context).menuPaddingH,
      ),
      child: Row(
        children: [
          if (!widget.combo)
            SizedBox(
              width: 26,
              child: Align(
                alignment: Alignment.centerLeft,
                child: r.iconWidget != null
                    ? _buildMenuIconWidget(
                        r.iconWidget!,
                        size: 17,
                        color: fg,
                        disabled: !r.enabled,
                      )
                    : r.icon == null
                    ? null
                    : AetherIcon(r.icon!, size: 17, color: fg),
              ),
            ),
          Expanded(
            child: Text(
              r.label,
              overflow: TextOverflow.ellipsis,
              style: (selectedCombo ? t.labelLarge : t.bodyMedium)?.copyWith(
                color: fg,
              ),
            ),
          ),
          if (r.shortcut != null &&
              !AetherTheme.modalityOf(context).hoverSuppressed)
            Text(
              r.shortcut!,
              style: t.labelSmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          if (r.checked != null)
            widget.combo
                ? (r.checked!
                      ? AetherIcon(
                          AetherIcons.check,
                          size: 16,
                          color: colors.onPrimaryContainer,
                        )
                      : const SizedBox.shrink())
                : _Check(
                    r.checked!,
                    r.checked! && r.enabled && !r.destructive
                        ? colors.primary
                        : fg,
                  ),
          if (r.submenu.isNotEmpty)
            AetherIcon(AetherIcons.chevronRight, size: 16, color: fg),
        ],
      ),
    );
    return Semantics(
      button: true,
      enabled: r.enabled,
      checked: r.checked,
      child: MouseRegion(
        cursor: r.enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: r.enabled ? (_) => widget.onHover() : null,
        onHover: r.enabled ? widget.onHoverEvent : null,
        onExit: (_) => widget.onExit(),
        child: Listener(
          onPointerDown: r.enabled ? (_) => _setPressed(true) : null,
          onPointerUp: (_) => _setPressed(false),
          onPointerCancel: (_) => _setPressed(false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: r.enabled ? widget.onTap : null,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: selectedCombo
                    ? colors.primaryContainer
                    : Colors.transparent,
                borderRadius: radius,
              ),
              child: _TimedStateLayer(
                pressed: r.enabled && _pressed,
                color: stateColor,
                borderRadius: radius,
                child: widget.combo
                    ? rowContent
                    : ListenableBuilder(
                        listenable: _pressScale,
                        child: rowContent,
                        builder: (_, child) => Transform.scale(
                          scale: _pressScale.value,
                          child: child,
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Widget _buildMenuIconWidget(
  Widget child, {
  required double size,
  required Color color,
  required bool disabled,
}) {
  final themed = IconTheme.merge(
    data: IconThemeData(size: size, color: color, opacity: 1.0),
    child: SizedBox.square(
      dimension: size,
      child: Center(child: child),
    ),
  );
  return disabled ? Opacity(opacity: 0.38, child: themed) : themed;
}

class _Check extends StatefulWidget {
  const _Check(this.checked, this.color);
  final bool checked;
  final Color color;
  @override
  State<_Check> createState() => _CheckState();
}

class _CheckState extends State<_Check> {
  late final scale = AetherSpringController(
    value: widget.checked ? 1.0 : 0.0,
    spec: _spec(1000, .66),
  );

  @override
  void didUpdateWidget(_Check old) {
    super.didUpdateWidget(old);
    if (old.checked != widget.checked) {
      scale.animateTo(widget.checked ? 1.0 : 0.0);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    scale.reduceMotion = AetherTheme.motionOf(context).reduceMotion;
  }

  @override
  void dispose() {
    scale.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: scale,
      child: AetherIcon(AetherIcons.check, size: 18, color: widget.color),
      builder: (_, child) {
        final v = scale.value;
        return Opacity(
          opacity: v.clamp(0.0, 1.0),
          child: Transform.scale(scale: 0.45 + 0.55 * v, child: child),
        );
      },
    );
  }
}
