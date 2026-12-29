import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../aether_ui.dart';
import '../core/motion_effects.dart';
import '../interaction/cell_hover.dart';

enum AetherSortDirection { none, ascending, descending }

enum AetherSelectionMode { single, multi, checkbox }

class AetherSortFilterModel<T> extends ChangeNotifier {
  AetherSortFilterModel({
    required this._rows,
    required this.rowId,
    this.searchText,
  }) {
    _index();
  }
  final Object Function(T) rowId;
  final String Function(T)? searchText;
  List<T> _rows;
  List<int>? _view;
  int _sourceRevision = 0;
  Set<Object>? _idCache;
  final _sort =
      <String, ({Comparator<T> compare, AetherSortDirection direction})>{};
  String _query = '';
  bool Function(T)? _predicate;
  int get length => _view?.length ?? _rows.length;
  int sourceIndex(int i) => _view?[i] ?? i;
  T operator [](int i) => _rows[sourceIndex(i)];
  Object idAt(int i) => rowId(this[i]);
  bool _containsSourceId(Object id) =>
      (_idCache ??= {for (final r in _rows) rowId(r)}).contains(id);
  AetherSortDirection direction(String column) =>
      _sort[column]?.direction ?? AetherSortDirection.none;

  /// Supply unique immutable IDs. Replace the source through this setter.
  set rows(List<T> value) {
    _rows = value;
    _sourceRevision++;
    _idCache = null;
    _index();
  }

  set query(String value) {
    _query = value.trim().toLowerCase();
    _index();
  }

  set predicate(bool Function(T)? value) {
    _predicate = value;
    _index();
  }

  void sort(
    String column,
    Comparator<T> compare,
    AetherSortDirection direction, {
    bool additive = false,
  }) {
    if (!additive) _sort.clear();
    if (direction == AetherSortDirection.none) {
      _sort.remove(column);
    } else {
      _sort[column] = (compare: compare, direction: direction);
    }
    _index();
  }

  void _index() {
    if (_query.isEmpty && _predicate == null && _sort.isEmpty) {
      _view = null;
    } else {
      final indices = <int>[
        for (var i = 0; i < _rows.length; i++)
          if ((_predicate?.call(_rows[i]) ?? true) &&
              (_query.isEmpty ||
                  (searchText?.call(_rows[i]) ?? _rows[i].toString())
                      .toLowerCase()
                      .contains(_query)))
            i,
      ];
      if (_sort.isNotEmpty) {
        indices.sort((a, b) {
          for (final key in _sort.values) {
            final c = key.compare(_rows[a], _rows[b]);
            if (c != 0) {
              return key.direction == AetherSortDirection.ascending ? c : -c;
            }
          }
          return a.compareTo(b);
        });
      }
      _view = indices;
    }
    notifyListeners();
  }
}

class AetherDataColumn<T> {
  const AetherDataColumn({
    required this.id,
    required this.label,
    required this.cell,
    this.compare,
    this.width = 160,
    this.numeric = false,
  }) : assert(width >= 72);
  final String id, label;
  final Widget Function(T) cell;
  final Comparator<T>? compare;
  final double width;
  final bool numeric;
}

class AetherDataTable<T> extends StatefulWidget {
  const AetherDataTable({
    super.key,
    required this.model,
    required this.columns,
    this.selectionMode = AetherSelectionMode.single,
    this.onSelectionChanged,
    this.rowHeight = 40,
    this.onReorder,
    this.onResize,
    this.loading = false,
    this.showSelectedIndicator = true,
    this.focusNode,
  });
  final AetherSortFilterModel<T> model;
  final List<AetherDataColumn<T>> columns;
  final AetherSelectionMode selectionMode;
  final ValueChanged<Set<Object>>? onSelectionChanged;
  final ValueChanged<List<String>>? onReorder;
  final void Function(String, double)? onResize;
  final double rowHeight;
  final bool loading, showSelectedIndicator;
  final FocusNode? focusNode;
  @override
  State<AetherDataTable<T>> createState() => _Table<T>();
}

class _Table<T> extends State<AetherDataTable<T>> {
  final vertical = ScrollController(), horizontal = ScrollController();
  final _localFocus = FocusNode();
  FocusNode get _focus => widget.focusNode ?? _localFocus;
  final widths = <String, double>{}, selected = <Object>{};
  late final order = widget.columns.map((c) => c.id).toList();
  int _lastSourceRevision = 0;
  bool _scrolledDown = false, _focused = false;
  String? _draggingColId;
  Object? _currentRowId;

  @override
  void initState() {
    super.initState();
    _lastSourceRevision = widget.model._sourceRevision;
    widget.model.addListener(_onModelChanged);
    vertical.addListener(_onScrollChanged);
  }

  void _onScrollChanged() {
    if (!vertical.hasClients) return;
    final next = vertical.offset > 2;
    if (next != _scrolledDown) setState(() => _scrolledDown = next);
  }

  void _onModelChanged() {
    final rev = widget.model._sourceRevision;
    if (rev == _lastSourceRevision) return;
    _lastSourceRevision = rev;
    if (_currentRowId != null &&
        !widget.model._containsSourceId(_currentRowId!)) {
      _currentRowId = null;
    }
    if (selected.isEmpty) return;
    final before = selected.length;
    selected.removeWhere((id) => !widget.model._containsSourceId(id));
    if (selected.length != before) {
      widget.onSelectionChanged?.call(Set.unmodifiable(selected));
    }
  }

  @override
  void didUpdateWidget(AetherDataTable<T> old) {
    super.didUpdateWidget(old);
    final ids = widget.columns.map((c) => c.id).toSet();
    order.removeWhere((id) => !ids.contains(id));
    order.addAll(ids.difference(order.toSet()));
    if (old.model != widget.model) {
      old.model.removeListener(_onModelChanged);
      widget.model.addListener(_onModelChanged);
      _lastSourceRevision = widget.model._sourceRevision;
    }
    if (old.model != widget.model ||
        old.selectionMode != widget.selectionMode) {
      selected.clear();
      _currentRowId = null;
    }
  }

  @override
  void dispose() {
    widget.model.removeListener(_onModelChanged);
    vertical.removeListener(_onScrollChanged);
    vertical.dispose();
    horizontal.dispose();
    _localFocus.dispose();
    super.dispose();
  }

  void select(Object id) {
    _focus.requestFocus();
    setState(() {
      _currentRowId = id;
      if (widget.selectionMode == AetherSelectionMode.single) selected.clear();
      if (!selected.add(id)) selected.remove(id);
    });
    widget.onSelectionChanged?.call(Set.unmodifiable(selected));
  }

  void _toggleSelectAll() {
    _focus.requestFocus();
    final count = widget.model.length;
    if (count <= 0) return;
    final visibleIds = <Object>[
      for (var i = 0; i < count; i++) widget.model.idAt(i),
    ];
    final allSelected = visibleIds.every(selected.contains);
    setState(() {
      if (allSelected) {
        selected.removeAll(visibleIds);
      } else {
        selected.addAll(visibleIds);
      }
    });
    widget.onSelectionChanged?.call(Set.unmodifiable(selected));
  }

  void _ensureVisible(int rowIndex) {
    if (!vertical.hasClients) return;
    final top = rowIndex * widget.rowHeight;
    final bottom = top + widget.rowHeight;
    final viewH = vertical.position.viewportDimension;
    if (top < vertical.offset) {
      vertical.jumpTo(top);
    } else if (bottom - viewH > vertical.offset) {
      vertical.jumpTo(
        math.min(vertical.position.maxScrollExtent, bottom - viewH),
      );
    }
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final count = widget.model.length;
    if (count <= 0) return KeyEventResult.ignored;
    final k = event.logicalKey;
    int currentIdx = _currentRowId == null
        ? -1
        : [for (var i = 0; i < count; i++) widget.model.idAt(i)]
              .indexOf(_currentRowId!);
    final pageStep = vertical.hasClients
        ? math.max(
            1,
            (vertical.position.viewportDimension / widget.rowHeight).floor(),
          )
        : 6;
    int? nextIdx;
    if (k == LogicalKeyboardKey.arrowDown) {
      nextIdx = (currentIdx + 1).clamp(0, count - 1);
    } else if (k == LogicalKeyboardKey.arrowUp) {
      nextIdx = (currentIdx <= 0 ? 0 : currentIdx - 1).clamp(0, count - 1);
    } else if (k == LogicalKeyboardKey.home) {
      nextIdx = 0;
    } else if (k == LogicalKeyboardKey.end) {
      nextIdx = count - 1;
    } else if (k == LogicalKeyboardKey.pageDown) {
      nextIdx = ((currentIdx < 0 ? 0 : currentIdx) + pageStep).clamp(
        0,
        count - 1,
      );
    } else if (k == LogicalKeyboardKey.pageUp) {
      nextIdx = ((currentIdx < 0 ? 0 : currentIdx) - pageStep).clamp(
        0,
        count - 1,
      );
    } else if ((k == LogicalKeyboardKey.space ||
            k == LogicalKeyboardKey.enter ||
            k == LogicalKeyboardKey.numpadEnter) &&
        currentIdx >= 0 &&
        currentIdx < count) {
      final id = widget.model.idAt(currentIdx);
      if (widget.selectionMode != AetherSelectionMode.single &&
          k == LogicalKeyboardKey.space) {
        select(id);
      } else if (widget.selectionMode == AetherSelectionMode.single) {
        setState(() {
          selected
            ..clear()
            ..add(id);
        });
        widget.onSelectionChanged?.call(Set.unmodifiable(selected));
      }
      return KeyEventResult.handled;
    } else {
      return KeyEventResult.ignored;
    }
    final nextId = widget.model.idAt(nextIdx);
    setState(() {
      _currentRowId = nextId;
      if (widget.selectionMode == AetherSelectionMode.single) {
        selected
          ..clear()
          ..add(nextId);
      }
    });
    if (widget.selectionMode == AetherSelectionMode.single) {
      widget.onSelectionChanged?.call(Set.unmodifiable(selected));
    }
    _ensureVisible(nextIdx);
    return KeyEventResult.handled;
  }

  double width(AetherDataColumn<T> c) => widths[c.id] ?? c.width;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.model,
    builder: (context, _) {
      final colors = AetherTheme.colorsOf(context);
      final shapes = AetherTheme.shapesOf(context);
      final reduce = AetherTheme.motionOf(context).reduceMotion;
      final dark = colors.scheme.brightness == Brightness.dark;
      final highContrast = AetherTheme.contrastLevelOf(context) >= 0.8;
      final checks = widget.selectionMode == AetherSelectionMode.checkbox;
      final byId = {for (final c in widget.columns) c.id: c};
      final columns = [for (final id in order) byId[id]!];
      final total = columns.fold<double>(
        checks ? 44 : 0,
        (sum, c) => sum + width(c),
      );
      final count = widget.model.length;
      var visibleSelected = 0;
      if (checks && selected.isNotEmpty) {
        for (var i = 0; i < count; i++) {
          if (selected.contains(widget.model.idAt(i))) visibleSelected++;
        }
      }
      final allSelected = checks && count > 0 && visibleSelected == count;
      final someSelected = checks && visibleSelected > 0 && !allSelected;
      final tableRadius = BorderRadius.circular(shapes.md);
      final hairline = AetherTheme.layoutOf(context).hairline;
      return Focus(
        focusNode: _focus,
        onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: _onKeyEvent,
        child: AetherFocusRing(
          focused: _focused,
          borderRadius: tableRadius,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: dark
                  ? colors.surfaceContainerLow
                  : colors.surfaceContainerLowest,
              borderRadius: tableRadius,
              border: highContrast
                  ? Border.all(color: colors.outlineVariant, width: hairline)
                  : null,
            ),
            child: ClipRRect(
              borderRadius: tableRadius,
              child: LayoutBuilder(
                builder: (context, box) => Scrollbar(
                  controller: horizontal,
                  notificationPredicate: (n) =>
                      n.metrics.axis == Axis.horizontal,
                  child: SingleChildScrollView(
                    controller: horizontal,
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: math.max(total, box.maxWidth),
                      child: Column(
                        children: [
                          ColoredBox(
                            color: colors.surfaceContainerHigh,
                            child: Stack(
                              children: [
                                SizedBox(
                                  height: 42,
                                  child: Row(
                                    children: [
                                      if (checks)
                                        _SelectAllCell(
                                          allSelected: allSelected,
                                          someSelected: someSelected,
                                          onTap: _toggleSelectAll,
                                        ),
                                      for (
                                        var ci = 0;
                                        ci < columns.length;
                                        ci++
                                      )
                                        _HeaderCell<T>(
                                          column: columns[ci],
                                          width: width(columns[ci]),
                                          direction: widget.model.direction(
                                            columns[ci].id,
                                          ),
                                          order: order,
                                          isDragging:
                                              _draggingColId == columns[ci].id,
                                          draggingFromId: _draggingColId,
                                          showResize: ci < columns.length - 1,
                                          onSort: columns[ci].compare == null
                                              ? null
                                              : () {
                                                  final c = columns[ci];
                                                  final dir = widget.model
                                                      .direction(c.id);
                                                  widget.model.sort(
                                                    c.id,
                                                    c.compare!,
                                                    AetherSortDirection
                                                        .values[(dir.index +
                                                            1) %
                                                        3],
                                                    additive: HardwareKeyboard
                                                        .instance
                                                        .isShiftPressed,
                                                  );
                                                },
                                          onDragChanged: (id) {
                                            if (_draggingColId != id) {
                                              setState(
                                                () => _draggingColId = id,
                                              );
                                            }
                                          },
                                          onReorderTo: (fromId, toId) {
                                            setState(() {
                                              final i = order.indexOf(toId);
                                              order.remove(fromId);
                                              order.insert(i, fromId);
                                              _draggingColId = null;
                                            });
                                            widget.onReorder?.call(
                                              List.unmodifiable(order),
                                            );
                                          },
                                          onResizeDelta: (dx) {
                                            final c = columns[ci];
                                            setState(
                                              () => widths[c.id] = math.max(
                                                72,
                                                width(c) + dx,
                                              ),
                                            );
                                            widget.onResize?.call(
                                              c.id,
                                              width(c),
                                            );
                                          },
                                          onResizeReset: () {
                                            final c = columns[ci];
                                            setState(() => widths.remove(c.id));
                                            widget.onResize?.call(
                                              c.id,
                                              c.width,
                                            );
                                          },
                                        ),
                                    ],
                                  ),
                                ),
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  bottom: 0,
                                  height: hairline,
                                  child: ColoredBox(
                                    color: colors.outlineVariant,
                                  ),
                                ),
                                if (widget.loading)
                                  const Positioned(
                                    left: 0,
                                    right: 0,
                                    bottom: 0,
                                    height: 2,
                                    child: AetherProgressBar(
                                      showStopIndicator: false,
                                      height: 2,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: Stack(
                              children: [
                                CellHover(
                                  count: count,
                                  stride: widget.rowHeight,
                                  scroll: vertical,
                                  inset: 0,
                                  borderRadius: BorderRadius.zero,
                                  leaveDelay: const Duration(milliseconds: 24),
                                  hideOnSelected: true,
                                  lightAlpha: 0.06,
                                  darkAlpha: 0.08,
                                  selected: (i) =>
                                      i >= 0 &&
                                      i < widget.model.length &&
                                      selected.contains(widget.model.idAt(i)),
                                  child: ListView.builder(
                                    controller: vertical,
                                    itemExtent: widget.rowHeight,
                                    itemCount: count,
                                    itemBuilder: (context, i) {
                                      final item = widget.model[i],
                                          id = widget.model.idAt(i),
                                          active = selected.contains(id);
                                      return _TableRowItem<T>(
                                        key: ValueKey(id),
                                        item: item,
                                        active: active,
                                        checks: checks,
                                        showSelectedIndicator:
                                            widget.showSelectedIndicator,
                                        rowHeight: widget.rowHeight,
                                        columns: columns,
                                        widthOf: width,
                                        onTap: () => select(id),
                                      );
                                    },
                                  ),
                                ),
                                Positioned(
                                  top: 0,
                                  left: 0,
                                  right: 0,
                                  height: 6,
                                  child: IgnorePointer(
                                    child: AnimatedOpacity(
                                      opacity: _scrolledDown && count > 0
                                          ? 1.0
                                          : 0.0,
                                      duration: reduce
                                          ? Duration.zero
                                          : const Duration(milliseconds: 140),
                                      curve: Curves.easeOutCubic,
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            begin: Alignment.topCenter,
                                            end: Alignment.bottomCenter,
                                            colors: [
                                              dark
                                                  ? const Color(0x40000000)
                                                  : const Color(0x18000000),
                                              const Color(0x00000000),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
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
        ),
      );
    },
  );
}

class _TimedRowStateLayer extends StatefulWidget {
  const _TimedRowStateLayer({
    required this.pressed,
    this.hovered = false,
    this.selected = false,
    required this.color,
    this.child,
  });
  final bool pressed, hovered, selected;
  final Color color;
  final Widget? child;
  @override
  State<_TimedRowStateLayer> createState() => _TimedRowStateLayerState();
}

class _TimedRowStateLayerState extends State<_TimedRowStateLayer> {
  final _opacity = AetherTimedScalar(0.0);
  bool _primed = false;

  void _sync() {
    final target = widget.pressed
        ? 0.12
        : (widget.hovered || widget.selected)
        ? 0.08
        : 0.0;
    if (!_primed) {
      _primed = true;
      _opacity.snapTo(target);
      return;
    }
    _opacity.animateTo(
      target,
      duration: Duration(milliseconds: widget.pressed ? 60 : 120),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _opacity.reduceMotion = AetherTheme.motionOf(context).reduceMotion;
    _sync();
  }

  @override
  void didUpdateWidget(_TimedRowStateLayer old) {
    super.didUpdateWidget(old);
    if (old.pressed != widget.pressed ||
        old.hovered != widget.hovered ||
        old.selected != widget.selected) {
      _sync();
    }
  }

  @override
  void dispose() {
    _opacity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: _TimedRowLayerPainter(_opacity, widget.color),
    child: widget.child,
  );
}

class _TimedRowLayerPainter extends CustomPainter {
  _TimedRowLayerPainter(this.opacity, this.color) : super(repaint: opacity);
  final AetherTimedScalar opacity;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final a = opacity.value.clamp(0.0, 0.16);
    if (a <= 0.0005 || color.a <= 0) return;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = color.withValues(alpha: color.a * a),
    );
  }

  @override
  bool shouldRepaint(_TimedRowLayerPainter old) =>
      old.color != color || old.opacity != opacity;
  @override
  bool? hitTest(Offset position) => false;
}

class _SelectAllCell extends StatefulWidget {
  const _SelectAllCell({
    required this.allSelected,
    required this.someSelected,
    required this.onTap,
  });
  final bool allSelected, someSelected;
  final VoidCallback onTap;
  @override
  State<_SelectAllCell> createState() => _SelectAllCellState();
}

class _SelectAllCellState extends State<_SelectAllCell> {
  bool _hovered = false, _pressed = false;
  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final active = widget.allSelected || widget.someSelected;
    return SizedBox(
      width: 44,
      height: double.infinity,
      child: Semantics(
        button: true,
        checked: widget.allSelected
            ? true
            : (widget.someSelected ? null : false),
        label: widget.allSelected ? 'Deselect all' : 'Select all',
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() {
            _hovered = false;
            _pressed = false;
          }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapUp: (_) => setState(() => _pressed = false),
            onTapCancel: () => setState(() => _pressed = false),
            onTap: widget.onTap,
            child: _TimedRowStateLayer(
              hovered: _hovered,
              pressed: _pressed,
              color: colors.onSurface,
              child: Center(
                child: AetherIcon(
                  widget.allSelected
                      ? AetherIcons.checkBox
                      : (widget.someSelected
                            ? AetherIcons.indeterminateCheckBox
                            : AetherIcons.checkBoxOutlineBlank),
                  size: 16,
                  color: active ? colors.primary : colors.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HeaderCell<T> extends StatefulWidget {
  const _HeaderCell({
    required this.column,
    required this.width,
    required this.direction,
    required this.order,
    required this.isDragging,
    required this.draggingFromId,
    required this.showResize,
    required this.onSort,
    required this.onDragChanged,
    required this.onReorderTo,
    required this.onResizeDelta,
    required this.onResizeReset,
  });
  final AetherDataColumn<T> column;
  final double width;
  final AetherSortDirection direction;
  final List<String> order;
  final bool isDragging, showResize;
  final String? draggingFromId;
  final VoidCallback? onSort;
  final ValueChanged<String?> onDragChanged;
  final void Function(String fromId, String toId) onReorderTo;
  final ValueChanged<double> onResizeDelta;
  final VoidCallback onResizeReset;
  @override
  State<_HeaderCell<T>> createState() => _HeaderCellState<T>();
}

class _HeaderCellState<T> extends State<_HeaderCell<T>> {
  bool _hovered = false, _pressed = false;
  @override
  Widget build(BuildContext context) {
    final c = widget.column;
    final colors = AetherTheme.colorsOf(context);
    final reduce = AetherTheme.motionOf(context).reduceMotion;
    final isSorted = widget.direction != AetherSortDirection.none;
    final sortable = widget.onSort != null;
    final fromIdx = widget.draggingFromId == null
        ? -1
        : widget.order.indexOf(widget.draggingFromId!);
    final myIdx = widget.order.indexOf(c.id);
    final dropAfter = fromIdx >= 0 && myIdx > fromIdx;
    return SizedBox(
      width: widget.width,
      height: double.infinity,
      child: Opacity(
        opacity: widget.isDragging ? 0.55 : 1.0,
        child: Row(
          children: [
            Expanded(
              child: DragTarget<String>(
                onWillAcceptWithDetails: (d) =>
                    widget.order.contains(d.data) && d.data != c.id,
                onAcceptWithDetails: (d) => widget.onReorderTo(d.data, c.id),
                builder: (context, active, _) => Stack(
                  fit: StackFit.expand,
                  children: [
                    Draggable<String>(
                      data: c.id,
                      axis: Axis.horizontal,
                      onDragStarted: () => widget.onDragChanged(c.id),
                      onDragEnd: (_) => widget.onDragChanged(null),
                      onDraggableCanceled: (_, _) => widget.onDragChanged(null),
                      feedback: Material(
                        elevation: 3,
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Text(c.label),
                        ),
                      ),
                      child: MouseRegion(
                        cursor: widget.isDragging
                            ? SystemMouseCursors.grabbing
                            : (sortable
                                  ? SystemMouseCursors.click
                                  : SystemMouseCursors.basic),
                        onEnter: (_) => setState(() => _hovered = true),
                        onExit: (_) => setState(() {
                          _hovered = false;
                          _pressed = false;
                        }),
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTapDown: sortable
                              ? (_) => setState(() => _pressed = true)
                              : null,
                          onTapUp: sortable
                              ? (_) => setState(() => _pressed = false)
                              : null,
                          onTapCancel: sortable
                              ? () => setState(() => _pressed = false)
                              : null,
                          onTap: widget.onSort,
                          child: _TimedRowStateLayer(
                            hovered: sortable && _hovered,
                            pressed: sortable && _pressed,
                            color: colors.onSurface,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      c.label,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: isSorted
                                            ? colors.primary
                                            : colors.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                  if (sortable)
                                    AnimatedOpacity(
                                      opacity: isSorted
                                          ? 1.0
                                          : (_hovered ? 0.42 : 0.0),
                                      duration: reduce
                                          ? Duration.zero
                                          : const Duration(milliseconds: 120),
                                      curve: Curves.easeOutCubic,
                                      child: AnimatedRotation(
                                        turns:
                                            isSorted &&
                                                widget.direction ==
                                                    AetherSortDirection
                                                        .descending
                                            ? 0.5
                                            : 0.0,
                                        duration: reduce
                                            ? Duration.zero
                                            : const Duration(milliseconds: 160),
                                        curve: Curves.easeOutCubic,
                                        child: AetherIcon(
                                          AetherIcons.arrowUpward,
                                          size: 14,
                                          color: isSorted
                                              ? colors.primary
                                              : colors.onSurfaceVariant,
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
                    if (active.isNotEmpty)
                      Positioned(
                        top: 4,
                        bottom: 4,
                        left: dropAfter ? null : 0,
                        right: dropAfter ? 0 : null,
                        width: 2,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.primary,
                              borderRadius: BorderRadius.circular(1),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (widget.showResize)
              _ResizeHandle(
                onDelta: widget.onResizeDelta,
                onDoubleTap: widget.onResizeReset,
              ),
          ],
        ),
      ),
    );
  }
}

class _ResizeHandle extends StatefulWidget {
  const _ResizeHandle({required this.onDelta, required this.onDoubleTap});
  final ValueChanged<double> onDelta;
  final VoidCallback onDoubleTap;
  @override
  State<_ResizeHandle> createState() => _ResizeHandleState();
}

class _ResizeHandleState extends State<_ResizeHandle> {
  bool _hovered = false, _pressed = false;
  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final hairline = AetherTheme.layoutOf(context).hairline;
    final active = _hovered || _pressed;
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTap: widget.onDoubleTap,
        onHorizontalDragStart: (_) => setState(() => _pressed = true),
        onHorizontalDragUpdate: (d) => widget.onDelta(d.delta.dx),
        onHorizontalDragEnd: (_) => setState(() => _pressed = false),
        onHorizontalDragCancel: () => setState(() => _pressed = false),
        child: SizedBox(
          width: 10,
          child: Opacity(
            opacity: active ? 1.0 : 0.7,
            child: VerticalDivider(
              width: 10,
              thickness: active ? 2 : hairline,
              indent: active ? 4 : 7,
              endIndent: active ? 4 : 7,
              color: active ? colors.primary : colors.outlineVariant,
            ),
          ),
        ),
      ),
    );
  }
}

class _TableRowItem<T> extends StatefulWidget {
  const _TableRowItem({
    super.key,
    required this.item,
    required this.active,
    required this.checks,
    required this.showSelectedIndicator,
    required this.rowHeight,
    required this.columns,
    required this.widthOf,
    required this.onTap,
  });
  final T item;
  final bool active, checks, showSelectedIndicator;
  final double rowHeight;
  final List<AetherDataColumn<T>> columns;
  final double Function(AetherDataColumn<T>) widthOf;
  final VoidCallback onTap;
  @override
  State<_TableRowItem<T>> createState() => _TableRowItemState<T>();
}

class _TableRowItemState<T> extends State<_TableRowItem<T>> {
  bool _pressed = false;
  @override
  Widget build(BuildContext context) {
    final colors = AetherTheme.colorsOf(context);
    final reduce = AetherTheme.motionOf(context).reduceMotion;
    final active = widget.active;
    return Semantics(
      selected: active,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onTap,
          child: Stack(
            fit: StackFit.expand,
            children: [
              AnimatedOpacity(
                opacity: active ? 1.0 : 0.0,
                duration: reduce
                    ? Duration.zero
                    : const Duration(milliseconds: 110),
                curve: Curves.easeOutCubic,
                child: ColoredBox(color: colors.primaryContainer),
              ),
              _TimedRowStateLayer(
                pressed: _pressed,
                selected: active,
                color: active ? colors.onPrimaryContainer : colors.onSurface,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: colors.outlineVariant,
                        width: .5,
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      if (widget.checks)
                        SizedBox(
                          width: 44,
                          child: AetherCheckBox(
                            size: AetherControlSize.small,
                            value: active,
                            onChanged: (_) => widget.onTap(),
                          ),
                        ),
                      for (final c in widget.columns)
                        SizedBox(
                          width: widget.widthOf(c),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: DefaultTextStyle.merge(
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: c.numeric
                                  ? TextAlign.end
                                  : TextAlign.start,
                              style: c.numeric
                                  ? const TextStyle(
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    )
                                  : null,
                              child: c.cell(widget.item),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (widget.showSelectedIndicator && active)
                Positioned(
                  left: 0,
                  top: (widget.rowHeight * 0.18).roundToDouble(),
                  width: 3,
                  height: math.max(
                    10,
                    (widget.rowHeight * 0.64).roundToDouble(),
                  ),
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.primary,
                        borderRadius: BorderRadius.circular(1.5),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
