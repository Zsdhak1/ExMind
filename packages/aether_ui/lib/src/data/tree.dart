import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../aether_ui.dart';
import '../core/motion_effects.dart';
import '../interaction/cell_hover.dart';

class AetherTreeNode<T> {
  AetherTreeNode({
    required this.id,
    required this.value,
    Iterable<AetherTreeNode<T>> children = const [],
    this.loadChildren,
  }) : _children = List.of(children);
  final Object id;
  final T value;
  final Iterable<AetherTreeNode<T>> Function()? loadChildren;
  final List<AetherTreeNode<T>> _children;
  bool _loaded = false;
  bool get hasChildren =>
      _children.isNotEmpty || (!_loaded && loadChildren != null);
  List<AetherTreeNode<T>> get children => UnmodifiableListView(_children);
}

typedef AetherTreeRow<T> = ({
  AetherTreeNode<T> node,
  int depth,
  Object? parent,
});

class AetherTreeModel<T> extends ChangeNotifier {
  AetherTreeModel(Iterable<AetherTreeNode<T>> roots) : _roots = List.of(roots) {
    _register(_roots, null);
    _refresh();
  }
  final List<AetherTreeNode<T>> _roots;
  final _nodes = <Object, AetherTreeNode<T>>{};
  final _parents = <Object, Object?>{};
  final _open = <Object>{};
  final _visible = <AetherTreeRow<T>>[];
  late final List<AetherTreeRow<T>> visible = UnmodifiableListView(_visible);
  AetherTreeNode<T>? find(Object id) => _nodes[id];
  bool isExpanded(Object id) => _open.contains(id);
  void _register(List<AetherTreeNode<T>> nodes, Object? parent) {
    final added = <Object, AetherTreeNode<T>>{}, parents = <Object, Object?>{};
    final queue = [for (final n in nodes) (n, parent)];
    while (queue.isNotEmpty) {
      final (n, p) = queue.removeLast();
      if (added.containsKey(n.id) || _nodes.containsKey(n.id)) {
        throw ArgumentError('Duplicate tree ID ${n.id}');
      }
      added[n.id] = n;
      parents[n.id] = p;
      for (final child in n._children) {
        queue.add((child, n.id));
      }
    }
    _nodes.addAll(added);
    _parents.addAll(parents);
  }

  void _refresh() {
    _visible.clear();
    final stack = <AetherTreeRow<T>>[
      for (final n in _roots.reversed) (node: n, depth: 0, parent: null),
    ];
    while (stack.isNotEmpty) {
      final row = stack.removeLast();
      _visible.add(row);
      if (isExpanded(row.node.id)) {
        for (final n in row.node._children.reversed) {
          stack.add((node: n, depth: row.depth + 1, parent: row.node.id));
        }
      }
    }
    notifyListeners();
  }

  void expand(Object id) {
    final n = find(id);
    if (n == null || isExpanded(id)) return;
    if (!n._loaded && n.loadChildren != null) {
      final children = n.loadChildren!().toList();
      _register(children, id);
      n._children.addAll(children);
      n._loaded = true;
    }
    if (n.hasChildren) _open.add(id);
    _refresh();
  }

  void collapse(Object id) {
    if (_open.remove(id)) _refresh();
  }

  void toggle(Object id) => isExpanded(id) ? collapse(id) : expand(id);
  void add(AetherTreeNode<T> node, {Object? parent}) {
    if (parent != null && !_nodes.containsKey(parent)) {
      throw ArgumentError.value(parent);
    }
    _register([node], parent);
    (_nodes[parent]?._children ?? _roots).add(node);
    _refresh();
  }

  void remove(Object id) {
    final n = find(id);
    if (n == null) return;
    final p = _parents[id];
    (_nodes[p]?._children ?? _roots).remove(n);
    if (p != null && !_nodes[p]!.hasChildren) _open.remove(p);
    final stack = [n];
    while (stack.isNotEmpty) {
      final child = stack.removeLast();
      stack.addAll(child._children);
      _open.remove(child.id);
      _parents.remove(child.id);
      _nodes.remove(child.id);
    }
    _refresh();
  }
}

class AetherTreeViewDelegate extends StatefulWidget {
  const AetherTreeViewDelegate({
    super.key,
    required this.depth,
    required this.expanded,
    required this.child,
    this.onToggle,
    this.selected = false,
    this.onTap,
    this.onDoubleTap,
    this.enabled = true,
    this._showHoverState = true,
  });
  final int depth;
  final bool expanded, selected, enabled, _showHoverState;
  final VoidCallback? onToggle, onTap, onDoubleTap;
  final Widget child;
  @override
  State<AetherTreeViewDelegate> createState() => _AetherTreeViewDelegateState();
}

class _AetherTreeViewDelegateState extends State<AetherTreeViewDelegate> {
  late final _chevron = AetherSpringController(
    value: widget.expanded ? 90.0 : 0.0,
    spec: AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: 620.0,
      dampingRatio: 0.68,
    ),
  );
  final _stateOpacity = AetherTimedScalar(0.0);
  AetherTimedColor? _pillColor;
  bool _hovered = false, _pressed = false, _primed = false;
  DateTime? _lastTap;

  void _syncVisuals(Color pillTarget) {
    _pillColor ??= AetherTimedColor(pillTarget);
    _pillColor!.animateTo(
      pillTarget,
      duration: const Duration(milliseconds: 110),
      curve: Curves.easeOutCubic,
    );
    final stateTarget = widget.enabled && _pressed
        ? 0.12
        : (widget.enabled &&
              ((widget._showHoverState && _hovered) || widget.selected))
        ? 0.08
        : 0.0;
    if (!_primed) {
      _primed = true;
      _stateOpacity.snapTo(stateTarget);
    } else {
      _stateOpacity.animateTo(
        stateTarget,
        duration: Duration(milliseconds: _pressed ? 60 : 120),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = AetherTheme.motionOf(context).reduceMotion;
    final c = AetherTheme.colorsOf(context);
    _chevron.reduceMotion = reduce;
    _stateOpacity.reduceMotion = reduce;
    _pillColor?.reduceMotion = reduce;
    _syncVisuals(widget.selected ? c.primaryContainer : Colors.transparent);
  }

  @override
  void didUpdateWidget(AetherTreeViewDelegate old) {
    super.didUpdateWidget(old);
    if (old.expanded != widget.expanded) {
      _chevron.animateTo(widget.expanded ? 90.0 : 0.0);
    }
  }

  @override
  void dispose() {
    _chevron.dispose();
    _stateOpacity.dispose();
    _pillColor?.dispose();
    super.dispose();
  }

  void _handleTap() {
    if (!widget.enabled) return;
    widget.onTap?.call();
    final now = DateTime.now();
    if (_lastTap != null &&
        now.difference(_lastTap!) <= const Duration(milliseconds: 300)) {
      _lastTap = null;
      (widget.onDoubleTap ?? widget.onToggle)?.call();
    } else {
      _lastTap = now;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final shapes = AetherTheme.shapesOf(context);
    final reduce = AetherTheme.motionOf(context).reduceMotion;
    _pillColor?.reduceMotion = reduce;
    _syncVisuals(widget.selected ? c.primaryContainer : Colors.transparent);
    final pillRadius = BorderRadius.circular(shapes.sm);
    final stateColor = widget.selected ? c.onPrimaryContainer : c.onSurface;
    return Semantics(
      selected: widget.selected,
      expanded: widget.onToggle == null ? null : widget.expanded,
      child: MouseRegion(
        cursor: widget.enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: widget.enabled
              ? (_) => setState(() => _pressed = true)
              : null,
          onTapUp: widget.enabled
              ? (_) => setState(() => _pressed = false)
              : null,
          onTapCancel: widget.enabled
              ? () => setState(() => _pressed = false)
              : null,
          onTap: _handleTap,
          child: LayoutBuilder(
            builder: (context, box) => Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1,
                    ),
                    child: CustomPaint(
                      painter: _TreePillPainter(
                        pillColor: _pillColor!,
                        stateOpacity: _stateOpacity,
                        stateColor: stateColor,
                        radius: pillRadius,
                      ),
                    ),
                  ),
                ),
                if (widget.selected && widget.enabled)
                  Positioned(
                    left: 7,
                    top: (box.maxHeight * 0.22).roundToDouble(),
                    width: 3,
                    height: math.max(
                      10,
                      (box.maxHeight * 0.56).roundToDouble(),
                    ),
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: c.primary,
                          borderRadius: BorderRadius.circular(1.5),
                        ),
                      ),
                    ),
                  ),
                Row(
                  children: [
                    for (
                      var i = 0;
                      i < widget.depth && i < (box.maxWidth - 72) ~/ 18;
                      i++
                    )
                      VerticalDivider(
                        width: 18,
                        thickness: 1,
                        color: c.outlineVariant,
                      ),
                    SizedBox(
                      width: 32,
                      child: widget.onToggle == null
                          ? null
                          : GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: widget.enabled ? widget.onToggle : null,
                              child: Center(
                                child: ListenableBuilder(
                                  listenable: _chevron,
                                  builder: (_, child) => Transform.rotate(
                                    angle: _chevron.value * math.pi / 180.0,
                                    child: child,
                                  ),
                                  child: AetherIcon(
                                    AetherIcons.chevronRight,
                                    color: widget.enabled
                                        ? (widget.selected
                                              ? c.onPrimaryContainer
                                              : c.onSurfaceVariant)
                                        : c.outline,
                                  ),
                                ),
                              ),
                            ),
                    ),
                    AetherIcon(
                      widget.onToggle == null
                          ? AetherIcons.description
                          : widget.expanded
                          ? AetherIcons.folderOpen
                          : AetherIcons.folder,
                      color: widget.enabled
                          ? (widget.selected ? c.onPrimaryContainer : c.primary)
                          : c.outline,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DefaultTextStyle.merge(
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: widget.enabled
                              ? (widget.selected
                                    ? c.onPrimaryContainer
                                    : c.onSurface)
                              : c.outline,
                        ),
                        child: widget.child,
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TreePillPainter extends CustomPainter {
  _TreePillPainter({
    required this.pillColor,
    required this.stateOpacity,
    required this.stateColor,
    required this.radius,
  }) : super(repaint: Listenable.merge([pillColor, stateOpacity]));
  final AetherTimedColor pillColor;
  final AetherTimedScalar stateOpacity;
  final Color stateColor;
  final BorderRadius radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rr = radius.toRRect(Offset.zero & size);
    final bg = pillColor.value;
    if (bg.a > 0.002) {
      canvas.drawRRect(rr, Paint()..color = bg);
    }
    final sa = stateOpacity.value.clamp(0.0, 0.16);
    if (sa > 0.0005 && stateColor.a > 0) {
      canvas.drawRRect(
        rr,
        Paint()..color = stateColor.withValues(alpha: stateColor.a * sa),
      );
    }
  }

  @override
  bool shouldRepaint(_TreePillPainter old) =>
      old.pillColor != pillColor ||
      old.stateOpacity != stateOpacity ||
      old.stateColor != stateColor ||
      old.radius != radius;
}

class AetherTreeView<T> extends StatefulWidget {
  const AetherTreeView({
    super.key,
    required this.model,
    required this.label,
    this.multiSelect = false,
    this.onSelectionChanged,
    this.rowHeight = 36,
    this.enabled = true,
  });
  final AetherTreeModel<T> model;
  final Widget Function(T) label;
  final bool multiSelect, enabled;
  final ValueChanged<Set<Object>>? onSelectionChanged;
  final double rowHeight;
  @override
  State<AetherTreeView<T>> createState() => _Tree<T>();
}

class _Tree<T> extends State<AetherTreeView<T>> {
  final focus = FocusNode(), scroll = ScrollController(), selected = <Object>{};
  final _focusExpand = AetherSpringController(
    spec: AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: 560.0,
      dampingRatio: 0.52,
    ),
  );
  AetherTimedColor? _borderColor;
  bool _focused = false, _hovered = false;
  Object? current;

  @override
  void initState() {
    super.initState();
    widget.model.addListener(_onModelChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = AetherTheme.motionOf(context).reduceMotion;
    _focusExpand.reduceMotion = reduce;
    _borderColor?.reduceMotion = reduce;
  }

  void _syncFocusVisuals(bool focused) {
    final active = widget.enabled && focused;
    _focusExpand.updateSpec(
      AetherSpringSpec.withStiffnessAndDampingRatio(
        stiffness: active ? 520.0 : 560.0,
        dampingRatio: active ? 0.42 : 0.52,
      ),
    );
    if (active && !_focused && !_focusExpand.reduceMotion) {
      _focusExpand.kick(math.max(0.0, 12.0 - _focusExpand.velocity));
    }
    _focused = focused;
    _focusExpand.animateTo(active ? 1.0 : 0.0);
  }

  void _onModelChanged() {
    if (current != null && widget.model.find(current!) == null) {
      current = null;
    }
    if (selected.isEmpty) return;
    final before = selected.length;
    selected.removeWhere((id) => widget.model.find(id) == null);
    if (selected.length != before) {
      widget.onSelectionChanged?.call(Set.unmodifiable(selected));
    }
  }

  @override
  void didUpdateWidget(AetherTreeView<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.model != widget.model) {
      oldWidget.model.removeListener(_onModelChanged);
      widget.model.addListener(_onModelChanged);
      selected.clear();
      current = null;
    }
    if (oldWidget.enabled != widget.enabled) {
      _syncFocusVisuals(_focused);
    }
  }

  @override
  void dispose() {
    widget.model.removeListener(_onModelChanged);
    _focusExpand.dispose();
    _borderColor?.dispose();
    focus.dispose();
    scroll.dispose();
    super.dispose();
  }

  void select(Object id, {bool toggle = true}) {
    if (!widget.enabled) return;
    focus.requestFocus();
    setState(() {
      current = id;
      if (!widget.multiSelect) selected.clear();
      if (!selected.add(id) && widget.multiSelect && toggle) {
        selected.remove(id);
      }
    });
    widget.onSelectionChanged?.call(Set.unmodifiable(selected));
  }

  KeyEventResult key(FocusNode node, KeyEvent event) {
    if (!widget.enabled) return KeyEventResult.ignored;
    final model = widget.model, rows = model.visible, k = event.logicalKey;
    if (event is KeyUpEvent || rows.isEmpty) return KeyEventResult.ignored;
    var i = rows.indexWhere((r) => r.node.id == current);
    final row = rows[i < 0 ? 0 : i], id = row.node.id;
    if (k == LogicalKeyboardKey.arrowDown) {
      i++;
    } else if (k == LogicalKeyboardKey.arrowUp) {
      i--;
    } else if (k == LogicalKeyboardKey.arrowRight) {
      if (!model.isExpanded(id)) {
        model.expand(id);
      } else {
        i++;
      }
    } else if (k == LogicalKeyboardKey.arrowLeft) {
      if (model.isExpanded(id)) {
        model.collapse(id);
      } else if (row.parent != null) {
        i = rows.indexWhere((r) => r.node.id == row.parent);
      }
    } else {
      return KeyEventResult.ignored;
    }
    i = i.clamp(0, rows.length - 1);
    select(rows[i].node.id, toggle: false);
    if (scroll.hasClients) {
      final top = i * widget.rowHeight;
      final min = top + widget.rowHeight - scroll.position.viewportDimension;
      if (top < scroll.offset || min > scroll.offset) {
        scroll.jumpTo(top < scroll.offset ? top : min);
      }
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final theme = AetherTheme.of(context);
    final c = theme.colors;
    final shapes = theme.shapes;
    final dark = theme.brightness == Brightness.dark;
    final hairline = AetherTheme.layoutOf(context).hairline;
    final borderTarget = !widget.enabled
        ? c.outlineVariant
        : _focused
        ? c.primary
        : _hovered
        ? c.outline
        : c.outlineVariant;
    _borderColor ??= AetherTimedColor(borderTarget);
    _borderColor!.reduceMotion = theme.motion.reduceMotion;
    _borderColor!.animateTo(
      borderTarget,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOutCubic,
    );
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Focus(
        focusNode: focus,
        onFocusChange: (v) {
          _syncFocusVisuals(v);
          setState(() {});
        },
        onKeyEvent: key,
        child: AetherFocusRing(
          focused: _focused,
          borderRadius: BorderRadius.circular(shapes.md),
          child: CustomPaint(
            painter: _TreeFocusBgPainter(
              expand: _focusExpand,
              borderColor: _borderColor!,
              bgColor: dark ? c.surfaceContainerLow : c.surfaceContainerLowest,
              haloColor: c.primary.withValues(alpha: dark ? 0.26 : 0.18),
              baseRadius: shapes.md,
              borderWidth: (_focused || theme.contrastLevel >= 0.8)
                  ? hairline
                  : 0,
            ),
            child: Padding(
              padding: EdgeInsets.all(hairline),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(shapes.md),
                child: ListenableBuilder(
                  listenable: widget.model,
                  builder: (context, _) {
                    final model = widget.model, rows = model.visible;
                    return CellHover(
                      count: rows.length,
                      stride: widget.rowHeight,
                      scroll: scroll,
                      enabled: (_) => widget.enabled,
                      child: ListView.builder(
                        controller: scroll,
                        itemExtent: widget.rowHeight,
                        itemCount: rows.length,
                        itemBuilder: (context, i) {
                          final row = rows[i], n = row.node;
                          return AetherTreeViewDelegate(
                            key: ValueKey(n.id),
                            depth: row.depth,
                            expanded: model.isExpanded(n.id),
                            selected: selected.contains(n.id),
                            enabled: widget.enabled,
                            showHoverState: false,
                            onTap: () => select(n.id),
                            onToggle: n.hasChildren
                                ? () {
                                    if (!widget.enabled) return;
                                    focus.requestFocus();
                                    current = n.id;
                                    model.toggle(n.id);
                                  }
                                : null,
                            child: widget.label(n.value),
                          );
                        },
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
  }
}

class _TreeFocusBgPainter extends CustomPainter {
  _TreeFocusBgPainter({
    required this.expand,
    required this.borderColor,
    required this.bgColor,
    required this.haloColor,
    required this.baseRadius,
    required this.borderWidth,
  }) : super(repaint: Listenable.merge([expand, borderColor]));
  final AetherSpringController expand;
  final AetherTimedColor borderColor;
  final Color bgColor, haloColor;
  final double baseRadius, borderWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final s = expand.value;
    final exp = s * 2.0;
    final bgRect = Rect.fromLTWH(
      -exp,
      -exp,
      math.max(0.0, size.width + exp * 2.0),
      math.max(0.0, size.height + exp * 2.0),
    );
    final bgR = baseRadius + math.max(0.0, exp) * 0.5;
    final haloSpread = math.max(0.0, s);
    final haloOpacity = math.min(1.0, haloSpread);
    if (haloOpacity > 0.005) {
      final haloRect = bgRect.inflate(3.0 * haloSpread);
      final haloR = bgR + 3.0 * haloSpread;
      canvas.drawRRect(
        RRect.fromRectAndRadius(haloRect, Radius.circular(haloR)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..color = haloColor.withValues(alpha: haloColor.a * haloOpacity),
      );
    }
    final rr = RRect.fromRectAndRadius(bgRect, Radius.circular(bgR));
    canvas.drawRRect(rr, Paint()..color = bgColor);
    if (borderWidth > 0) {
      canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = borderWidth
          ..color = borderColor.value,
      );
    }
  }

  @override
  bool shouldRepaint(_TreeFocusBgPainter old) =>
      old.expand != expand ||
      old.borderColor != borderColor ||
      old.bgColor != bgColor ||
      old.haloColor != haloColor ||
      old.baseRadius != baseRadius ||
      old.borderWidth != borderWidth;
}
