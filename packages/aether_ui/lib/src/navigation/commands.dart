part of 'navigation.dart';

@immutable
class AetherCommandItem {
  const AetherCommandItem(
    this.title, {
    required this.onPressed,
    this.group = '',
    this.subtitle = '',
    this.keywords = '',
    this.icon,
    this.shortcut,
  });
  final String title, group, subtitle, keywords;
  final AetherIconName? icon;
  final String? shortcut;
  final VoidCallback onPressed;
}

/// Stable group order, then field relevance and usage within each group.
class AetherCommandModel {
  AetherCommandModel(Iterable<AetherCommandItem> commands)
    : items = List.unmodifiable(commands);
  final List<AetherCommandItem> items;
  final _usage = <AetherCommandItem, ({int count, int sequence})>{};
  int _sequence = 0;
  static final _boundary = RegExp(r'[\s/\\_.:\-]');
  static double _score(String q, String text) {
    final lower = text.toLowerCase();
    int first = -1, last = -2;
    double score = 0;
    for (var i = 0; i < q.length; i++) {
      final pos = lower.indexOf(q[i], last < 0 ? 0 : last + 1);
      if (pos < 0) return 0;
      if (i == 0) first = pos;
      if (pos == last + 1) score += 15;
      if (pos == 0 ||
          _boundary.hasMatch(text[pos - 1]) ||
          (text[pos - 1].toUpperCase() != text[pos - 1] &&
              text[pos].toLowerCase() != text[pos])) {
        score += 20;
      }
      score += 5;
      last = pos;
    }
    score += lower == q
        ? 200
        : lower.startsWith(q)
        ? 120
        : lower.contains(q)
        ? 60
        : 0;
    return math.max(
      1,
      score + math.max(0, 20 - first) - .5 * (last - first + 1 - q.length),
    );
  }

  Map<String, List<AetherCommandItem>> search([String query = '']) {
    final q = query.trim().toLowerCase();
    final groups = <String, List<(int, double)>>{};
    for (final (i, item) in items.indexed) {
      final entries = groups.putIfAbsent(item.group, () => []);
      final score = q.isEmpty
          ? 0.0
          : [
              _score(q, item.title),
              .75 * _score(q, item.keywords),
              .5 * _score(q, item.subtitle),
              .35 * _score(q, item.group),
            ].reduce(math.max);
      if (q.isNotEmpty && score == 0) continue;
      final usage = _usage[item];
      entries.add((
        i,
        score +
            (usage == null
                ? 0
                : usage.count * 25 + math.min(50, usage.sequence * 2)),
      ));
    }
    final results = <String, List<AetherCommandItem>>{};
    for (final group in groups.entries) {
      if (group.value.isEmpty) continue;
      group.value.sort(
        (a, b) => a.$2 == b.$2 ? a.$1.compareTo(b.$1) : b.$2.compareTo(a.$2),
      );
      results[group.key] = [for (final entry in group.value) items[entry.$1]];
    }
    return results;
  }

  void execute(AetherCommandItem item) {
    _usage[item] = (
      count: (_usage[item]?.count ?? 0) + 1,
      sequence: ++_sequence,
    );
    item.onPressed();
  }
}

class AetherCommandPalette extends StatefulWidget {
  const AetherCommandPalette({
    super.key,
    required this.model,
    required this.child,
    this.controller,
    this.enableShortcut = true,
  });
  final AetherCommandModel model;

  final Widget child;
  final bool enableShortcut;
  final AetherOverlayController? controller;
  @override
  State<AetherCommandPalette> createState() => _PaletteState();
}

class _PaletteState extends State<AetherCommandPalette> {
  final local = AetherOverlayController();
  AetherOverlayController get control => widget.controller ?? local;
  final _slide = AetherSpringController(
    spec: AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: 420,
      dampingRatio: 0.76,
    ),
  );
  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(shortcut);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _slide.reduceMotion = AetherTheme.motionOf(context).reduceMotion;
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(shortcut);
    _slide.dispose();
    super.dispose();
  }

  KeyEventResult shortcut(KeyEvent event) {
    final keys = HardwareKeyboard.instance;
    if (widget.enableShortcut &&
        event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.keyK &&
        (keys.isControlPressed || keys.isMetaPressed) &&
        (ModalRoute.of(context)?.isCurrent ?? true)) {
      control.open();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) => AetherOverlayAnchor(
    layer: AetherOverlayLayer.commandPalette,
    kind: AetherPopupKind.commandPalette,
    modal: true,
    closeTimeout: const Duration(milliseconds: 165),
    controller: control,
    onChanged: (open) {
      if (open && !AetherTheme.motionOf(context).reduceMotion) {
        _slide
          ..snapTo(-12.0)
          ..animateTo(0.0);
      } else {
        _slide.snapTo(0.0);
      }
    },
    builder: (context, _, size, ctrl) {
      final inset = MediaQuery.viewInsetsOf(context).bottom;
      final panel = SizedBox(
        width: 600,
        height: 424,
        child: AetherMorphingPopup(
          controller: ctrl,
          origin: Alignment.topCenter,
          elevation: 3,
          child: _Results(widget.model, ctrl),
        ),
      );
      return Padding(
        padding: EdgeInsets.fromLTRB(
          12,
          MediaQuery.paddingOf(context).top + 12,
          12,
          inset + 12,
        ),
        child: Align(
          alignment: const Alignment(0, -.55),
          child: ListenableBuilder(
            listenable: Listenable.merge([_slide, ctrl.progress]),
            child: panel,
            builder: (_, child) => Transform.translate(
              offset: Offset(
                0,
                ctrl.progress.target == 0 ? 0.0 : _slide.value,
              ),
              child: child,
            ),
          ),
        ),
      );
    },
    child: widget.child,
  );
}

class _Results extends StatefulWidget {
  const _Results(this.model, this.control);
  final AetherCommandModel model;

  final AetherOverlayController control;
  @override
  State<_Results> createState() => _ResultsState();
}

class _ResultsState extends State<_Results> {
  final input = FocusNode(),
      scroll = ScrollController(),
      hover = AetherHoverIndicatorController();
  String query = '';
  int index = 0;
  List<AetherCommandItem> rows = [];
  List<Rect> rects = [];
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) input.requestFocus();
    });
    FocusManager.instance.addEarlyKeyEventHandler(navigate);
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(navigate);
    hover.dispose();
    scroll.dispose();
    input.dispose();
    super.dispose();
  }

  void execute(int i) {
    if (i < 0 || i >= rows.length || widget.control.progress.target == 0) {
      return;
    }
    widget.control.close();
    widget.model.execute(rows[i]);
  }

  void _selectIndex(int next) {
    final clamped = next.clamp(0, rows.length - 1);
    setState(() => index = clamped);
    if (hover.hoveredIndex == clamped) {
      hover.emptySpace();
    }
    if (scroll.hasClients && clamped < rects.length) {
      final r = rects[clamped], pos = scroll.position;
      if (r.top < pos.pixels) scroll.jumpTo(r.top);
      if (r.bottom > pos.pixels + pos.viewportDimension) {
        scroll.jumpTo(r.bottom - pos.viewportDimension);
      }
    }
  }

  KeyEventResult navigate(KeyEvent e) {
    if (!input.hasFocus || e is KeyUpEvent || rows.isEmpty) {
      return KeyEventResult.ignored;
    }
    final key = e.logicalKey;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      execute(index);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.home) {
      _selectIndex(0);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.end) {
      _selectIndex(rows.length - 1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageUp) {
      _selectIndex(index - 5);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.pageDown) {
      _selectIndex(index + 5);
      return KeyEventResult.handled;
    }
    if (key != LogicalKeyboardKey.arrowDown &&
        key != LogicalKeyboardKey.arrowUp) {
      return KeyEventResult.ignored;
    }
    _selectIndex(
      (index + (key == LogicalKeyboardKey.arrowDown ? 1 : -1)) % rows.length,
    );
    return KeyEventResult.handled;
  }

  void _updateHover(PointerEvent e, BorderRadius radius) {
    if (e.kind == PointerDeviceKind.touch || hover.hoverSuppressed) return;
    final i = rects.indexWhere((r) => r.contains(e.localPosition));
    hover.pointerEnter();
    if (i < 0 || i == index) {
      hover.emptySpace();
      return;
    }
    hover.hover(i, rects[i], radius: radius);
  }

  @override
  Widget build(BuildContext context) {
    final groups = widget.model.search(query);
    final c = AetherTheme.colorsOf(context),
        shapes = AetherTheme.shapesOf(context),
        t = Theme.of(context).textTheme;
    final pillRadius = BorderRadius.circular(shapes.sm);
    final h = math.max(52.0, AetherTheme.metricsOf(context).rowHeight + 12);
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          AetherTextField(
            focusNode: input,
            hintText: 'Search commands',
            leadingIcon: AetherIcons.search,
            clearable: true,
            clearOnEscape: false,
            onSubmitted: (_) => execute(index),
            onChanged: (v) {
              hover.pointerExit();
              if (scroll.hasClients) scroll.jumpTo(0);
              setState(() {
                query = v;
                index = 0;
              });
            },
          ),
          const SizedBox(height: 8),
          Expanded(
            child: LayoutBuilder(
              builder: (_, box) {
                final headers = <Widget>[], children = <Widget>[];
                rows = [];
                rects = [];
                double y = 0;
                for (final group in groups.entries) {
                  if (group.key.isNotEmpty) {
                    headers.add(
                      Positioned(
                        left: 12,
                        top: y,
                        height: 28,
                        right: 8,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            group.key,
                            style: t.labelMedium?.copyWith(color: c.primary),
                          ),
                        ),
                      ),
                    );
                    y += 28;
                  }
                  for (final item in group.value) {
                    final i = rows.length;
                    rows.add(item);
                    rects.add(Rect.fromLTWH(0, y, box.maxWidth, h));
                    y += h;
                    children.add(
                      _CommandRow(
                        item: item,
                        selected: index == i,
                        radius: pillRadius,
                        onTap: () {
                          index = i;
                          execute(i);
                        },
                      ),
                    );
                  }
                }
                if (rows.isEmpty) {
                  return const Center(child: Text('No matching commands'));
                }
                index = index.clamp(0, rows.length - 1);
                return SingleChildScrollView(
                  controller: scroll,
                  child: SizedBox(
                    height: y,
                    width: box.maxWidth,
                    child: MouseRegion(
                      onEnter: (e) => _updateHover(e, pillRadius),
                      onHover: (e) => _updateHover(e, pillRadius),
                      onExit: (_) => hover.pointerExit(),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Positioned.fill(
                            child: AetherHoverIndicatorLayer(
                              controller: hover,
                              borderRadius: pillRadius,
                              lightAlpha: 0.06,
                              darkAlpha: 0.09,
                            ),
                          ),
                          Positioned.fromRect(
                            rect: rects[index],
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: c.primaryContainer,
                                borderRadius: pillRadius,
                              ),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: Padding(
                                  padding: const EdgeInsets.only(left: 3),
                                  child: FractionallySizedBox(
                                    heightFactor: 0.52,
                                    child: Container(
                                      width: 3,
                                      decoration: BoxDecoration(
                                        color: c.primary,
                                        borderRadius: BorderRadius.circular(
                                          1.5,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          ...headers,
                          for (final (i, r) in rects.indexed)
                            Positioned.fromRect(rect: r, child: children[i]),
                        ],
                      ),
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

class _CommandRow extends StatefulWidget {
  const _CommandRow({
    required this.item,
    required this.selected,
    required this.radius,
    required this.onTap,
  });

  final AetherCommandItem item;
  final bool selected;
  final BorderRadius radius;
  final VoidCallback onTap;

  @override
  State<_CommandRow> createState() => _CommandRowState();
}

class _CommandRowState extends State<_CommandRow>
    with SingleTickerProviderStateMixin {
  late final _press = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 60),
    reverseDuration: const Duration(milliseconds: 120),
  );

  void _setPressed(bool value) {
    final reduce = AetherTheme.motionOf(context).reduceMotion;
    if (reduce) {
      _press.value = value ? 1.0 : 0.0;
      return;
    }
    if (value) {
      _press.animateTo(1.0, curve: Curves.easeOutCubic);
    } else {
      _press.animateBack(0.0, curve: Curves.easeOutCubic);
    }
  }

  @override
  void dispose() {
    _press.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final c = AetherTheme.colorsOf(context);
    final t = Theme.of(context).textTheme;
    final fg = widget.selected ? c.onPrimaryContainer : c.onSurface;
    final subFg = widget.selected ? c.onPrimaryContainer : c.onSurfaceVariant;
    final stateColor = widget.selected ? c.onPrimaryContainer : c.onSurface;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: Listener(
        onPointerDown: (_) => _setPressed(true),
        onPointerUp: (_) => _setPressed(false),
        onPointerCancel: (_) => _setPressed(false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Semantics(
            button: true,
            selected: widget.selected,
            child: CustomPaint(
              foregroundPainter: _CommandPressPainter(
                _press,
                stateColor,
                widget.radius,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  spacing: 10,
                  children: [
                    if (item.icon != null)
                      AetherIcon(
                        item.icon,
                        size: 18,
                        color: widget.selected
                            ? c.onPrimaryContainer
                            : c.onSurfaceVariant,
                      ),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Flexible(
                            child: Text(
                              item.title,
                              style: t.bodyMedium?.copyWith(
                                color: fg,
                                fontWeight: widget.selected
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (item.subtitle.isNotEmpty)
                            Flexible(
                              child: Opacity(
                                opacity: widget.selected ? 0.85 : 1.0,
                                child: Text(
                                  item.subtitle,
                                  style: t.bodySmall?.copyWith(color: subFg),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (item.shortcut != null)
                      FittedBox(child: AetherKbd(item.shortcut!, small: true)),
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

class _CommandPressPainter extends CustomPainter {
  _CommandPressPainter(this.progress, this.color, this.radius)
    : super(repaint: progress);
  final Animation<double> progress;
  final Color color;
  final BorderRadius radius;

  @override
  void paint(Canvas canvas, Size size) {
    final p = progress.value;
    if (p <= 0.001) return;
    canvas.drawRRect(
      radius.toRRect(Offset.zero & size),
      Paint()..color = color.withValues(alpha: color.a * 0.12 * p),
    );
  }

  @override
  bool shouldRepaint(_CommandPressPainter old) =>
      old.progress != progress || old.color != color || old.radius != radius;

  @override
  bool? hitTest(Offset position) => false;
}
