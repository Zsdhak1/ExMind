import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../theme/theme.dart';

/// Observes layout, clipping, scroll positions and layer visibility without
/// requesting frames of its own. Provides a repaint boundary for its child.
class AetherViewportActivity extends StatefulWidget {
  const AetherViewportActivity({
    super.key,
    required this.child,
    required this.onChanged,
    this.margin = 64,
    this.pauseAnimationsWhenHidden,
  }) : assert(margin >= 0);
  final Widget child;
  final ValueChanged<bool> onChanged;
  final double margin;
  final bool? pauseAnimationsWhenHidden;

  @override
  State<AetherViewportActivity> createState() => _ActivityState();
}

class _ActivityState extends State<AetherViewportActivity>
    with WidgetsBindingObserver {
  final _positions = <ScrollPosition>{};
  bool _queued = false, _enabled = false, _pause = true;
  bool? _last;
  AppLifecycleState? _life = WidgetsBinding.instance.lifecycleState;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _life = state;
    if (state != AppLifecycleState.resumed) {
      _emit(false);
    } else {
      _schedule();
    }
  }

  void _emit(bool value) {
    if (value == _last) return;
    _last = value;
    widget.onChanged(value);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _unsubscribe();
    // Include orthogonal and nested scrollables, even when a retained layer
    // skips painting the observed box.
    BuildContext? cursor = context;
    while (cursor != null) {
      final scrollable = Scrollable.maybeOf(cursor);
      if (scrollable == null || !_positions.add(scrollable.position)) break;
      scrollable.position.addListener(_schedule);
      cursor = scrollable.context;
    }
  }

  void _unsubscribe() {
    for (final p in _positions) {
      p.removeListener(_schedule);
    }
    _positions.clear();
  }

  void _schedule() {
    if (_queued || !mounted) return;
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queued = false;
      if (!mounted) return;
      _emit(
        _enabled &&
            (_life == null || _life == AppLifecycleState.resumed) &&
            (!_pause || _visible()),
      );
    });
  }

  bool _visible() {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize || box.size.isEmpty) {
      return false;
    }
    final bounds = Offset.zero & box.size;
    final transform = Matrix4.identity();
    final step = Matrix4.identity();
    RenderObject child = box;
    while (child.parent != null) {
      final parent = child.parent!;
      if (!parent.paintsChild(child)) return false;
      if (parent is RenderView) {
        // RenderView applies the DPR. Check the logical viewport first.
        return (Offset.zero & parent.size)
            .inflate(widget.margin)
            .overlaps(MatrixUtils.transformRect(transform, bounds));
      }
      step.setIdentity();
      parent.applyPaintTransform(child, step);
      transform.setFrom(step..multiply(transform));
      final clip = parent is RenderAbstractViewport
          ? parent.paintBounds
          : parent.describeApproximatePaintClip(child);
      if (clip != null &&
          !clip
              .inflate(widget.margin)
              .overlaps(MatrixUtils.transformRect(transform, bounds))) {
        return false;
      }
      child = parent;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    _enabled = TickerMode.valuesOf(context).enabled;
    _pause =
        widget.pauseAnimationsWhenHidden ??
        AetherTheme.motionOf(context).pauseAnimationsWhenHidden;
    _schedule();
    return _Probe(schedule: _schedule, child: widget.child);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _unsubscribe();
    super.dispose();
  }
}

class _Probe extends SingleChildRenderObjectWidget {
  const _Probe({required this.schedule, required super.child});
  final VoidCallback schedule;
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _ActivityBox(schedule);
}

class _ActivityBox extends RenderRepaintBoundary {
  _ActivityBox(this.schedule);
  final VoidCallback schedule;
  VoidCallback? _remove;
  Offset? _offset;
  bool _attachedToScene = false;

  @override
  void performLayout() {
    super.performLayout();
    schedule();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    // A retained layer can disappear and reappear without a layout or paint.
    // Keep the hot path constant-time when only the contents animate.
    _remove ??= context.addCompositionCallback((layer) {
      final position = (layer as OffsetLayer).offset;
      if (_attachedToScene != layer.attached || _offset != position) {
        _attachedToScene = layer.attached;
        _offset = position;
        schedule();
      }
    });
    super.paint(context, offset);
  }

  @override
  void detach() {
    _remove?.call();
    _remove = null;
    super.detach();
  }
}
