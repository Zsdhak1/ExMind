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

class _IndexedField {
  const _IndexedField._(this.raw, this.lower, this.boundaries);

  static final Uint8List _emptyBoundaries = Uint8List(0);

  factory _IndexedField.from(String text) {
    if (text.isEmpty) {
      return _IndexedField._(text, '', _emptyBoundaries);
    }
    final lower = text.toLowerCase();
    final len = lower.length;
    if (len == 0) {
      return _IndexedField._(text, lower, _emptyBoundaries);
    }
    final boundaries = Uint8List(len);
    boundaries[0] = 1;
    final origLen = text.length;
    for (var pos = 1; pos < len; pos++) {
      if (pos >= origLen) break;
      final prev = text.codeUnitAt(pos - 1);
      final curr = text.codeUnitAt(pos);
      final bool isBoundary;
      if (prev < 128 && curr < 128) {
        isBoundary =
            _isAsciiBoundary(prev) ||
            (prev >= 0x61 && prev <= 0x7A && curr >= 0x41 && curr <= 0x5A);
      } else {
        final prevChar = text[pos - 1];
        isBoundary =
            AetherCommandModel._boundary.hasMatch(prevChar) ||
            (prevChar.toUpperCase() != prevChar &&
                text[pos].toLowerCase() != text[pos]);
      }
      if (isBoundary) boundaries[pos] = 1;
    }
    return _IndexedField._(text, lower, boundaries);
  }

  static bool _isAsciiBoundary(int c) =>
      c == 0x20 ||
      (c >= 0x09 && c <= 0x0D) ||
      c == 0x2F ||
      c == 0x5C ||
      c == 0x5F ||
      c == 0x2E ||
      c == 0x3A ||
      c == 0x2D;

  final String raw;
  final String lower;
  final Uint8List boundaries;
}

class _IndexedCommandItem {
  const _IndexedCommandItem({
    required this.title,
    required this.keywords,
    required this.subtitle,
    required this.groupIndex,
  });

  final _IndexedField title;
  final _IndexedField keywords;
  final _IndexedField subtitle;
  final int groupIndex;
}

/// Stable group order, then field relevance and usage within each group.
class AetherCommandModel {
  AetherCommandModel(Iterable<AetherCommandItem> commands)
    : items = List.unmodifiable(commands);

  final List<AetherCommandItem> items;
  List<_IndexedField>? _groups;
  List<_IndexedCommandItem>? _indexed;
  final _usage = <AetherCommandItem, ({int count, int sequence})>{};
  int _sequence = 0;
  static final _boundary = RegExp(r'[\s/\\_.:\-]');

  /// Whether the pre-normalized search index has been lazily initialized.
  @visibleForTesting
  bool get debugHasSearchIndex => _indexed != null;

  void _ensureIndex() {
    if (_indexed != null) return;
    final groupIndexByName = <String, int>{};
    final groups = <_IndexedField>[];
    final indexed = <_IndexedCommandItem>[];
    for (final item in items) {
      final groupIndex = groupIndexByName.putIfAbsent(item.group, () {
        final idx = groups.length;
        groups.add(_IndexedField.from(item.group));
        return idx;
      });
      indexed.add(
        _IndexedCommandItem(
          title: _IndexedField.from(item.title),
          keywords: _IndexedField.from(item.keywords),
          subtitle: _IndexedField.from(item.subtitle),
          groupIndex: groupIndex,
        ),
      );
    }
    _groups = groups;
    _indexed = indexed;
  }

  static double _score(String q, List<int> qUnits, _IndexedField field) {
    final lower = field.lower;
    final len = lower.length;
    final qLen = qUnits.length;
    if (len < qLen) return 0;
    final boundaries = field.boundaries;
    int first = -1, last = -2;
    double score = 0;
    for (var i = 0; i < qLen; i++) {
      final target = qUnits[i];
      var pos = last < 0 ? 0 : last + 1;
      while (pos < len && lower.codeUnitAt(pos) != target) {
        pos++;
      }
      if (pos >= len) return 0;
      if (i == 0) first = pos;
      if (pos == last + 1) score += 15;
      if (boundaries[pos] != 0) score += 20;
      score += 5;
      last = pos;
    }
    if (len == qLen) {
      score += 200;
    } else if (first == 0 && last == qLen - 1) {
      score += 120;
    } else if (last - first + 1 == qLen || lower.contains(q)) {
      score += 60;
    }
    return math.max(
      1,
      score + math.max(0, 20 - first) - .5 * (last - first + 1 - qLen),
    );
  }

  Map<String, List<AetherCommandItem>> search([String query = '']) {
    if (items.isEmpty) return <String, List<AetherCommandItem>>{};
    final q = query.trim().toLowerCase();
    if (q.isEmpty && _indexed == null) {
      final groups = <String, List<(int, double)>>{};
      for (var i = 0; i < items.length; i++) {
        final item = items[i];
        final usage = _usage[item];
        final total = usage == null
            ? 0.0
            : (usage.count * 25 + math.min(50, usage.sequence * 2)).toDouble();
        (groups[item.group] ??= <(int, double)>[]).add((i, total));
      }
      final results = <String, List<AetherCommandItem>>{};
      for (final group in groups.entries) {
        final entries = group.value;
        entries.sort(
          (a, b) => a.$2 == b.$2 ? a.$1.compareTo(b.$1) : b.$2.compareTo(a.$2),
        );
        results[group.key] = [for (final entry in entries) items[entry.$1]];
      }
      return results;
    }

    _ensureIndex();
    final groups = _groups!;
    final indexedItems = _indexed!;
    final groupCount = groups.length;
    if (groupCount == 0) return <String, List<AetherCommandItem>>{};
    final buckets = List<List<(int, double)>?>.filled(groupCount, null);

    if (q.isEmpty) {
      for (var i = 0; i < items.length; i++) {
        final item = items[i];
        final g = indexedItems[i].groupIndex;
        final usage = _usage[item];
        final total = usage == null
            ? 0.0
            : (usage.count * 25 + math.min(50, usage.sequence * 2)).toDouble();
        (buckets[g] ??= <(int, double)>[]).add((i, total));
      }
    } else {
      final qUnits = q.codeUnits;
      final groupScores = List<double>.filled(groupCount, 0.0);
      for (var g = 0; g < groupCount; g++) {
        final gf = groups[g];
        if (gf.lower.isNotEmpty) {
          groupScores[g] = .35 * _score(q, qUnits, gf);
        }
      }
      for (var i = 0; i < items.length; i++) {
        final indexed = indexedItems[i];
        double score = groupScores[indexed.groupIndex];
        if (indexed.title.lower.isNotEmpty) {
          final s = _score(q, qUnits, indexed.title);
          if (s > score) score = s;
        }
        if (indexed.keywords.lower.isNotEmpty) {
          final s = .75 * _score(q, qUnits, indexed.keywords);
          if (s > score) score = s;
        }
        if (indexed.subtitle.lower.isNotEmpty) {
          final s = .5 * _score(q, qUnits, indexed.subtitle);
          if (s > score) score = s;
        }
        if (score == 0) continue;
        final usage = _usage[items[i]];
        final total =
            score +
            (usage == null
                ? 0
                : usage.count * 25 + math.min(50, usage.sequence * 2));
        (buckets[indexed.groupIndex] ??= <(int, double)>[]).add((i, total));
      }
    }

    final results = <String, List<AetherCommandItem>>{};
    for (var g = 0; g < groupCount; g++) {
      final entries = buckets[g];
      if (entries == null || entries.isEmpty) continue;
      entries.sort(
        (a, b) => a.$2 == b.$2 ? a.$1.compareTo(b.$1) : b.$2.compareTo(a.$2),
      );
      results[groups[g].raw] = [for (final entry in entries) items[entry.$1]];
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
              offset: Offset(0, ctrl.progress.target == 0 ? 0.0 : _slide.value),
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

typedef _GroupHeaderLayout = ({String label, double top, double height});

class _ResultsState extends State<_Results> {
  static const double _headerHeight = 28.0;
  static const double _overscanExtent = 200.0;

  final input = FocusNode(),
      scroll = ScrollController(),
      hover = AetherHoverIndicatorController();
  String query = '';
  int index = 0;
  List<AetherCommandItem> rows = [];
  List<Rect> rects = [];

  AetherCommandModel? _cachedModel;
  String? _cachedQuery;
  int _cachedSequence = -1;
  Map<String, List<AetherCommandItem>>? _cachedGroups;

  bool _layoutDirty = true;
  double _cachedWidth = -1;
  double _cachedRowHeight = -1;
  double _totalHeight = 0;
  List<_GroupHeaderLayout> _headers = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) input.requestFocus();
    });
    FocusManager.instance.addEarlyKeyEventHandler(navigate);
  }

  @override
  void didUpdateWidget(covariant _Results oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.model, widget.model)) {
      hover.pointerExit();
    }
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(navigate);
    hover.dispose();
    scroll.dispose();
    input.dispose();
    super.dispose();
  }

  void _ensureSearchCache() {
    final model = widget.model;
    if (_cachedGroups != null &&
        identical(_cachedModel, model) &&
        _cachedQuery == query &&
        _cachedSequence == model._sequence) {
      return;
    }
    _cachedModel = model;
    _cachedQuery = query;
    _cachedSequence = model._sequence;
    _cachedGroups = model.search(query);
    _layoutDirty = true;
  }

  void _ensureLayoutCache(double maxWidth, double rowHeight) {
    if (!_layoutDirty &&
        _cachedWidth == maxWidth &&
        _cachedRowHeight == rowHeight) {
      return;
    }
    _layoutDirty = false;
    _cachedWidth = maxWidth;
    _cachedRowHeight = rowHeight;

    final groups = _cachedGroups!;
    final nextHeaders = <_GroupHeaderLayout>[];
    final nextRows = <AetherCommandItem>[];
    final nextRects = <Rect>[];
    double y = 0;
    for (final group in groups.entries) {
      if (group.key.isNotEmpty) {
        nextHeaders.add((label: group.key, top: y, height: _headerHeight));
        y += _headerHeight;
      }
      for (final item in group.value) {
        nextRows.add(item);
        nextRects.add(Rect.fromLTWH(0, y, maxWidth, rowHeight));
        y += rowHeight;
      }
    }
    _headers = nextHeaders;
    rows = nextRows;
    rects = nextRects;
    _totalHeight = y;
  }

  static int _hitTestRow(List<Rect> rects, Offset position) {
    if (rects.isEmpty) return -1;
    final y = position.dy;
    int lo = 0;
    int hi = rects.length - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final r = rects[mid];
      if (y < r.top) {
        hi = mid - 1;
      } else if (y >= r.bottom) {
        lo = mid + 1;
      } else {
        return r.contains(position) ? mid : -1;
      }
    }
    return -1;
  }

  static int _firstVisibleHeader(
    List<_GroupHeaderLayout> headers,
    double minY,
  ) {
    int lo = 0;
    int hi = headers.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      final h = headers[mid];
      if (h.top + h.height <= minY) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  static int _endVisibleHeader(
    List<_GroupHeaderLayout> headers,
    double maxY,
    int start,
  ) {
    int lo = start;
    int hi = headers.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (headers[mid].top < maxY) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  static int _firstVisibleRow(List<Rect> rects, double minY) {
    int lo = 0;
    int hi = rects.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (rects[mid].bottom <= minY) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  static int _endVisibleRow(List<Rect> rects, double maxY, int start) {
    int lo = start;
    int hi = rects.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (rects[mid].top < maxY) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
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
    final i = _hitTestRow(rects, e.localPosition);
    hover.pointerEnter();
    if (i < 0 || i == index) {
      hover.emptySpace();
      return;
    }
    hover.hover(i, rects[i], radius: radius);
  }

  @override
  Widget build(BuildContext context) {
    _ensureSearchCache();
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
                _ensureLayoutCache(box.maxWidth, h);
                if (rows.isEmpty) {
                  return const Center(child: Text('No matching commands'));
                }
                index = index.clamp(0, rows.length - 1);
                return SingleChildScrollView(
                  controller: scroll,
                  child: SizedBox(
                    height: _totalHeight,
                    width: box.maxWidth,
                    child: MouseRegion(
                      onEnter: (e) => _updateHover(e, pillRadius),
                      onHover: (e) => _updateHover(e, pillRadius),
                      onExit: (_) => hover.pointerExit(),
                      child: ListenableBuilder(
                        listenable: scroll,
                        builder: (_, _) {
                          final viewportHeight =
                              scroll.hasClients &&
                                  scroll.position.hasViewportDimension
                              ? scroll.position.viewportDimension
                              : box.maxHeight;
                          final maxScrollOffset = math.max(
                            0.0,
                            _totalHeight - viewportHeight,
                          );
                          final scrollOffset =
                              (scroll.hasClients ? scroll.offset : 0.0).clamp(
                                0.0,
                                maxScrollOffset,
                              );
                          final minY = scrollOffset - _overscanExtent;
                          final maxY =
                              scrollOffset + viewportHeight + _overscanExtent;
                          final headerStart = _firstVisibleHeader(
                            _headers,
                            minY,
                          );
                          final headerEnd = _endVisibleHeader(
                            _headers,
                            maxY,
                            headerStart,
                          );
                          final rowStart = _firstVisibleRow(rects, minY);
                          final rowEnd = _endVisibleRow(rects, maxY, rowStart);
                          return Stack(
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
                              for (var i = headerStart; i < headerEnd; i++)
                                Positioned(
                                  key: ValueKey(('h', i)),
                                  left: 12,
                                  top: _headers[i].top,
                                  height: _headers[i].height,
                                  right: 8,
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      _headers[i].label,
                                      style: t.labelMedium?.copyWith(
                                        color: c.primary,
                                      ),
                                    ),
                                  ),
                                ),
                              for (var i = rowStart; i < rowEnd; i++)
                                Positioned.fromRect(
                                  key: ValueKey(i),
                                  rect: rects[i],
                                  child: _CommandRow(
                                    item: rows[i],
                                    selected: index == i,
                                    radius: pillRadius,
                                    onTap: () {
                                      index = i;
                                      execute(i);
                                    },
                                  ),
                                ),
                            ],
                          );
                        },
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
