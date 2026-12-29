import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:material_ui/material_ui.dart';

import '../core/focus_ring.dart';
import '../core/motion_effects.dart';
import '../motion/controller.dart';
import '../overlays/overlays.dart';
import '../theme/theme.dart';
import '../tokens/geometry.dart';
import '../tokens/motion.dart';

enum AetherWindowResizeEdge {
  left,
  right,
  top,
  bottom,
  topLeft,
  topRight,
  bottomLeft,
  bottomRight,
}

typedef AetherHitRegionsCallback = void Function(
  double titleBarHeight,
  Rect maximizeButtonRect,
  List<Rect> interactiveRects,
  double dpr,
);

/// Bind a backend through the title bar callbacks and its state listenable.
class AetherWindow extends StatelessWidget {
  const AetherWindow({
    super.key,
    required this.body,
    this.titleBar = const AetherTitleBar(),
    this.backend,
    this.titleBarBuilder,
    this.backdrop = false,
    this.frameless = true,
    this.maximized = false,
    this.showResizeHandles,
    this.onStartResize,
  });
  final Widget body;
  final AetherTitleBar titleBar;
  final Listenable? backend;
  final AetherTitleBar Function(BuildContext)? titleBarBuilder;
  final bool backdrop, frameless, maximized;
  final bool? showResizeHandles;
  final ValueChanged<AetherWindowResizeEdge>? onStartResize;

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final reduceTransparency = AetherTheme.accessibilityOf(context)
        .reduceTransparency;
    final surfaceColor = (!backdrop || reduceTransparency)
        ? c.surface
        : c.surface.withValues(alpha: 0.82);
    final touchActive =
        AetherTheme.modalityOf(context).hoverSuppressed ||
        AetherTheme.metricsOf(context).density == AetherDensity.touch;
    final compact =
        AetherTheme.layoutOf(context).sizeClass ==
        AetherWindowSizeClass.compact;
    final isNonWindowsDesktop =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.macOS ||
            defaultTargetPlatform == TargetPlatform.linux ||
            defaultTargetPlatform == TargetPlatform.fuchsia);
    // Avoid competing with Windows native Win32 WM_NCHITTEST / Aero Snap.
    final handlesEnabled =
        frameless &&
        !maximized &&
        !touchActive &&
        !compact &&
        (showResizeHandles ?? (isNonWindowsDesktop && onStartResize != null));
    final content = AetherOverlayHost(
      child: Column(
        children: [
          if (backend == null)
            titleBarBuilder?.call(context) ?? titleBar
          else
            ListenableBuilder(
              listenable: backend!,
              builder: (context, _) =>
                  titleBarBuilder?.call(context) ?? titleBar,
            ),
          Expanded(child: body),
        ],
      ),
    );
    return Material(
      color: surfaceColor,
      child: handlesEnabled
          ? Stack(
              fit: StackFit.expand,
              children: [
                content,
                _WindowResizeOverlay(onStartResize: onStartResize),
              ],
            )
          : content,
    );
  }
}

class _WindowResizeOverlay extends StatelessWidget {
  const _WindowResizeOverlay({this.onStartResize});
  final ValueChanged<AetherWindowResizeEdge>? onStartResize;

  static const double _edge = 5.0;
  static const double _corner = 10.0;
  static const double _topRight = 5.0;
  static const double _topEdge = 3.0;

  Widget _zone(AetherWindowResizeEdge edge, MouseCursor cursor) => MouseRegion(
    cursor: cursor,
    opaque: false,
    child: Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) {
        if (e.buttons == kPrimaryButton) onStartResize?.call(edge);
      },
    ),
  );

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      Positioned(
        left: 0,
        top: _corner,
        bottom: _corner,
        width: _edge,
        child: _zone(
          AetherWindowResizeEdge.left,
          SystemMouseCursors.resizeLeftRight,
        ),
      ),
      Positioned(
        right: 0,
        top: _topRight,
        bottom: _corner,
        width: _edge,
        child: _zone(
          AetherWindowResizeEdge.right,
          SystemMouseCursors.resizeLeftRight,
        ),
      ),
      Positioned(
        left: _corner,
        right: _topRight,
        top: 0,
        height: _topEdge,
        child: _zone(
          AetherWindowResizeEdge.top,
          SystemMouseCursors.resizeUpDown,
        ),
      ),
      Positioned(
        left: _corner,
        right: _corner,
        bottom: 0,
        height: _edge,
        child: _zone(
          AetherWindowResizeEdge.bottom,
          SystemMouseCursors.resizeUpDown,
        ),
      ),
      Positioned(
        left: 0,
        top: 0,
        width: _corner,
        height: _corner,
        child: _zone(
          AetherWindowResizeEdge.topLeft,
          SystemMouseCursors.resizeUpLeftDownRight,
        ),
      ),
      Positioned(
        right: 0,
        top: 0,
        width: _topRight,
        height: _topRight,
        child: _zone(
          AetherWindowResizeEdge.topRight,
          SystemMouseCursors.resizeUpRightDownLeft,
        ),
      ),
      Positioned(
        left: 0,
        bottom: 0,
        width: _corner,
        height: _corner,
        child: _zone(
          AetherWindowResizeEdge.bottomLeft,
          SystemMouseCursors.resizeUpRightDownLeft,
        ),
      ),
      Positioned(
        right: 0,
        bottom: 0,
        width: _corner,
        height: _corner,
        child: _zone(
          AetherWindowResizeEdge.bottomRight,
          SystemMouseCursors.resizeUpLeftDownRight,
        ),
      ),
    ],
  );
}

class AetherTitleBar extends StatefulWidget {
  const AetherTitleBar({
    super.key,
    this.leading,
    this.center,
    this.trailing,
    this.height = 38,
    this.active = true,
    this.maximized = false,
    this.maximizeHovered = false,
    this.maximizePressed = false,
    this.leadingInteractive = true,
    this.onMinimize,
    this.onToggleMaximize,
    this.onClose,
    this.onStartDrag,
    this.onHitRegionsChanged,
  });
  final Widget? leading, center, trailing;
  final double height;
  final bool active, maximized, maximizeHovered, maximizePressed;
  final bool leadingInteractive;
  final VoidCallback? onMinimize, onToggleMaximize, onClose, onStartDrag;
  final AetherHitRegionsCallback? onHitRegionsChanged;
  @override
  State<AetherTitleBar> createState() => _TitleBarState();
}

class _TitleBarState extends State<AetherTitleBar> with WidgetsBindingObserver {
  final _barKey = GlobalKey();
  final slots = List.generate(6, (_) => GlobalKey());
  Offset? origin;
  int? pointer;
  bool reportPending = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didUpdateWidget(AetherTitleBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.leadingInteractive != widget.leadingInteractive ||
        oldWidget.height != widget.height ||
        oldWidget.onHitRegionsChanged != widget.onHitRegionsChanged) {
      scheduleReport();
    }
  }

  @override
  void didChangeMetrics() => scheduleReport();

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void scheduleReport() {
    if (reportPending || widget.onHitRegionsChanged == null) return;
    reportPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      reportPending = false;
      report();
    });
  }

  void report() {
    if (!mounted || widget.onHitRegionsChanged == null) return;
    final dpr = View.of(context).devicePixelRatio;
    final rects = <Rect>[];
    Rect max = Rect.zero;
    final barBox = _barKey.currentContext?.findRenderObject() as RenderBox?;
    final reportedHeight = barBox != null && barBox.hasSize
        ? MatrixUtils.transformRect(
            barBox.getTransformTo(null),
            Offset.zero & barBox.size,
          ).height
        : widget.height;
    for (var i = 0; i < slots.length; i++) {
      if (i == 0 && !widget.leadingInteractive) continue;
      final key = slots[i];
      final box = key.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) continue;
      final rect = MatrixUtils.transformRect(
        box.getTransformTo(null),
        Offset.zero & box.size,
      );
      if (i == 4) max = rect;
      rects.add(rect);
    }
    widget.onHitRegionsChanged!(reportedHeight, max, rects, dpr);
  }

  @override
  Widget build(BuildContext context) {
    final items = [widget.leading, widget.center, widget.trailing];
    return SizedBox(
      key: _barKey,
      height: widget.height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          scheduleReport();
          return Stack(
            fit: StackFit.expand,
            children: [
              Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (e) {
                  if (e.buttons == 1) {
                    origin = e.position;
                    pointer = e.pointer;
                  }
                },
                onPointerMove: (e) {
                  if (e.pointer == pointer &&
                      origin != null &&
                      (e.position - origin!).distance >= 4) {
                    origin = null;
                    widget.onStartDrag?.call();
                  }
                },
                onPointerCancel: (_) => origin = null,
                onPointerUp: (_) => origin = null,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onDoubleTap: widget.onToggleMaximize,
                ),
              ),
              Opacity(
                opacity: widget.active ? 1.0 : 0.65,
                child: Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          for (var i = 0; i < 3; i++)
                            Expanded(
                              child: Align(
                                alignment: [
                                  Alignment.centerLeft,
                                  Alignment.center,
                                  Alignment.centerRight,
                                ][i],
                                child: items[i] == null
                                    ? null
                                    : (i == 0 && !widget.leadingInteractive)
                                    ? IgnorePointer(child: items[i])
                                    : NotificationListener<
                                        SizeChangedLayoutNotification
                                      >(
                                        onNotification: (_) {
                                          scheduleReport();
                                          return false;
                                        },
                                        child: SizeChangedLayoutNotifier(
                                          key: slots[i],
                                          child: Listener(
                                            behavior: HitTestBehavior.opaque,
                                            child: items[i],
                                          ),
                                        ),
                                      ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    // Keep all three buttons reachable even in very narrow previews.
                    SizedBox(
                      width: (constraints.maxWidth).clamp(0, 138).toDouble(),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final (i, label, action) in [
                            (3, 'Minimize', widget.onMinimize),
                            (
                              4,
                              widget.maximized ? 'Restore' : 'Maximize',
                              widget.onToggleMaximize,
                            ),
                            (5, 'Close', widget.onClose),
                          ])
                            Expanded(
                              child: _Caption(
                                key: slots[i],
                                label: label,
                                action: action,
                                externalHover: i == 4 && widget.maximizeHovered,
                                externalPressed:
                                    i == 4 && widget.maximizePressed,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Caption extends StatefulWidget {
  const _Caption({
    super.key,
    required this.label,
    required this.action,
    this.externalHover = false,
    this.externalPressed = false,
  });
  final String label;
  final VoidCallback? action;
  final bool externalHover, externalPressed;
  @override
  State<_Caption> createState() => _CaptionState();
}

class _CaptionState extends State<_Caption> {
  final scale = AetherSpringController(value: 1);
  final bgOpacity = AetherTimedScalar(0);
  bool hover = false, pressed = false, focused = false;
  bool get _isHovered => hover || widget.externalHover;
  bool get _isPressed => pressed || widget.externalPressed;
  bool get _isClose => widget.label == 'Close';

  double _targetBgOpacity() {
    final active = _isHovered || _isPressed || focused;
    if (_isClose) return _isPressed ? 0.85 : (active ? 1.0 : 0.0);
    return _isPressed ? 0.12 : (active ? 0.08 : 0.0);
  }

  void _syncBg() {
    final target = _targetBgOpacity();
    final dur = _isClose
        ? const Duration(milliseconds: 110)
        : Duration(milliseconds: _isPressed ? 60 : 120);
    bgOpacity.animateTo(target, duration: dur, curve: Curves.easeOutCubic);
  }

  @override
  void initState() {
    super.initState();
    if (_isHovered || _isPressed) bgOpacity.snapTo(_targetBgOpacity());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = AetherTheme.motionOf(context).reduceMotion;
    scale.reduceMotion = reduced;
    bgOpacity.reduceMotion = reduced;
  }

  @override
  void didUpdateWidget(_Caption oldWidget) {
    super.didUpdateWidget(oldWidget);
    final wasHovered = hover || oldWidget.externalHover;
    final wasPressed = pressed || oldWidget.externalPressed;
    final nowPressed = _isPressed;
    if (wasPressed != nowPressed) {
      _animateScale(nowPressed);
    }
    if (wasHovered != _isHovered || wasPressed != nowPressed) {
      _syncBg();
    }
  }

  @override
  void dispose() {
    scale.dispose();
    bgOpacity.dispose();
    super.dispose();
  }

  void _animateScale(bool down) {
    final pair = AetherMotionTokens.titleBarPress;
    scale.updateSpec(down ? pair.enter : pair.exit);
    scale.animateTo(down ? 0.88 : 1);
  }

  void press(bool down) {
    if (pressed == down) return;
    final wasPressed = _isPressed;
    setState(() => pressed = down);
    if (wasPressed != _isPressed) {
      _animateScale(_isPressed);
      _syncBg();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AetherTheme.colorsOf(context);
    final active = _isHovered || _isPressed || focused;
    final red = _isClose && active;
    final bgBase = _isClose ? const Color(0xffc42b1c) : c.onSurface;
    final glyphColor = red
        ? Colors.white
        : (active ? c.onSurface : c.onSurfaceVariant);
    return Semantics(
      button: true,
      label: widget.label,
      child: MouseRegion(
        cursor: widget.action != null
            ? SystemMouseCursors.click
            : MouseCursor.defer,
        onEnter: (_) {
          setState(() => hover = true);
          _syncBg();
        },
        onExit: (_) {
          setState(() => hover = false);
          _syncBg();
        },
        child: FocusableActionDetector(
          onShowFocusHighlight: (v) {
            setState(() => focused = v);
            _syncBg();
          },
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                widget.action?.call();
                return null;
              },
            ),
          },
          child: AetherFocusRing(
            focused: focused,
            borderRadius: BorderRadius.zero,
            gap: -2,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.action,
              onTapDown: (_) => press(true),
              onTapCancel: () => press(false),
              onTapUp: (_) => press(false),
              child: ListenableBuilder(
                listenable: bgOpacity,
                builder: (_, child) => ColoredBox(
                  color: bgBase.withValues(alpha: bgOpacity.value),
                  child: child,
                ),
                child: Center(
                  child: ListenableBuilder(
                    listenable: scale,
                    builder: (_, child) =>
                        Transform.scale(scale: scale.value, child: child),
                    child: CustomPaint(
                      size: const Size.square(10),
                      painter: _Glyph(widget.label, glyphColor),
                    ),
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

class _Glyph extends CustomPainter {
  _Glyph(this.label, this.color);
  final String label;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    switch (label) {
      case 'Minimize':
        canvas.drawLine(const Offset(0, 5.5), const Offset(10, 5.5), p);
      case 'Maximize':
        canvas.drawRect(const Rect.fromLTRB(.5, .5, 9.5, 9.5), p);
      case 'Restore':
        canvas.drawRect(const Rect.fromLTRB(.5, 2.5, 7.5, 9.5), p);
        canvas.drawPath(
          Path()
            ..moveTo(2.5, 2.5)
            ..lineTo(2.5, .5)
            ..lineTo(9.5, .5)
            ..lineTo(9.5, 7.5)
            ..lineTo(7.5, 7.5),
          p,
        );
      case 'Close':
        canvas.drawLine(const Offset(.5, .5), const Offset(9.5, 9.5), p);
        canvas.drawLine(const Offset(.5, 9.5), const Offset(9.5, .5), p);
    }
  }

  @override
  bool shouldRepaint(_Glyph old) => old.label != label || old.color != color;
}

bool _rectNear(Rect a, Rect b) =>
    (a.left - b.left).abs() < .25 &&
    (a.top - b.top).abs() < .25 &&
    (a.right - b.right).abs() < .25 &&
    (a.bottom - b.bottom).abs() < .25;

class _InteractiveEntry {
  _InteractiveEntry(this.context, {required this.maximizeButton});
  final BuildContext context;
  bool maximizeButton;
}

/// Declarative window hit-region collector for frameless/immersive desktop
/// layouts (e.g. floating toolbars without a full opaque title bar).
/// Automatically accounts for [Transform.scale], real view DPR, animations
/// via [repaints], and route transitions via [ModalRoute.isCurrent].
class AetherWindowHitScope extends StatefulWidget {
  const AetherWindowHitScope({
    super.key,
    required this.child,
    required this.onHitRegionsChanged,
    this.titleBarHeight = 0,
    this.repaints,
    this.enabled = true,
  }) : assert(titleBarHeight >= 0);

  final Widget child;
  final AetherHitRegionsCallback onHitRegionsChanged;
  final double titleBarHeight;
  final Listenable? repaints;
  final bool enabled;

  static AetherWindowHitScopeState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<AetherWindowHitScopeState>();

  @override
  State<AetherWindowHitScope> createState() => AetherWindowHitScopeState();
}

class AetherWindowHitScopeState extends State<AetherWindowHitScope>
    with WidgetsBindingObserver {
  static final _activeScopes = <AetherWindowHitScopeState>[];
  final _interactive = <_InteractiveEntry>{};
  final _dragAreas = <BuildContext>{};
  bool _pending = false;
  bool _routeCurrent = true;
  bool _hadRegions = false;
  double? _lastHeight;
  Rect? _lastMax;
  List<Rect>? _lastRects;
  double? _lastDpr;

  void _syncStack(bool isActive) {
    if (isActive) {
      if (!_activeScopes.contains(this)) {
        _activeScopes.add(this);
      }
    } else {
      _activeScopes.remove(this);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.repaints?.addListener(markNeedsReport);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncRoute();
  }

  @override
  void didUpdateWidget(AetherWindowHitScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repaints != widget.repaints) {
      oldWidget.repaints?.removeListener(markNeedsReport);
      widget.repaints?.addListener(markNeedsReport);
    }
    if (oldWidget.enabled != widget.enabled ||
        oldWidget.titleBarHeight != widget.titleBarHeight ||
        oldWidget.onHitRegionsChanged != widget.onHitRegionsChanged) {
      _lastRects = null;
      _syncStack(widget.enabled && _routeCurrent);
      markNeedsReport();
    }
  }

  @override
  void didChangeMetrics() => markNeedsReport();

  @override
  void dispose() {
    _activeScopes.remove(this);
    if (_activeScopes.isNotEmpty) {
      final top = _activeScopes.last;
      top._lastRects = null;
      top.markNeedsReport();
    }
    WidgetsBinding.instance.removeObserver(this);
    widget.repaints?.removeListener(markNeedsReport);
    _interactive.clear();
    _dragAreas.clear();
    super.dispose();
  }

  void _syncRoute() {
    final current = ModalRoute.of(context)?.isCurrent ?? true;
    if (current != _routeCurrent) {
      _routeCurrent = current;
      _lastRects = null;
    }
    _syncStack(widget.enabled && current);
    markNeedsReport();
  }

  void _registerInteractive(_InteractiveEntry entry) {
    _interactive.add(entry);
    markNeedsReport();
  }

  void _unregisterInteractive(_InteractiveEntry entry) {
    if (_interactive.remove(entry)) markNeedsReport();
  }

  void _registerDragArea(BuildContext ctx) {
    _dragAreas.add(ctx);
    markNeedsReport();
  }

  void _unregisterDragArea(BuildContext ctx) {
    if (_dragAreas.remove(ctx)) markNeedsReport();
  }

  /// Request a post-frame recomputation of window hit regions.
  void markNeedsReport() {
    if (_pending || !mounted) return;
    _pending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pending = false;
      _report();
    });
  }

  bool _same(double height, Rect max, List<Rect> rects, double dpr) {
    final prev = _lastRects;
    if (prev == null ||
        _lastHeight == null ||
        _lastMax == null ||
        _lastDpr == null) {
      return false;
    }
    if ((_lastHeight! - height).abs() >= .25 ||
        (_lastDpr! - dpr).abs() >= .001 ||
        !_rectNear(_lastMax!, max) ||
        prev.length != rects.length) {
      return false;
    }
    for (var i = 0; i < rects.length; i++) {
      if (!_rectNear(prev[i], rects[i])) return false;
    }
    return true;
  }

  void _emit(double height, Rect max, List<Rect> rects, double dpr) {
    if (_same(height, max, rects, dpr)) return;
    _lastHeight = height;
    _lastMax = max;
    _lastRects = rects;
    _lastDpr = dpr;
    _hadRegions = height > 0 || rects.isNotEmpty || max != Rect.zero;
    widget.onHitRegionsChanged(height, max, rects, dpr);
  }

  void _report() {
    if (!mounted) return;
    final dpr = View.of(context).devicePixelRatio;
    final current = ModalRoute.of(context)?.isCurrent ?? true;
    _routeCurrent = current;
    final active = widget.enabled && current;
    _syncStack(active);
    if (!active) {
      if (_activeScopes.isEmpty && _hadRegions) {
        _emit(0, Rect.zero, const [], dpr);
      } else {
        _hadRegions = false;
        _lastRects = null;
      }
      return;
    }
    if (_activeScopes.isNotEmpty && _activeScopes.last != this) {
      _hadRegions = false;
      _lastRects = null;
      return;
    }
    double scaleY = 1.0;
    final scopeBox = context.findRenderObject() as RenderBox?;
    if (scopeBox != null && scopeBox.hasSize) {
      final transformed = MatrixUtils.transformRect(
        scopeBox.getTransformTo(null),
        Offset.zero & scopeBox.size,
      );
      if (scopeBox.size.height > 0) {
        scaleY = transformed.height / scopeBox.size.height;
      }
    }
    double effectiveHeight = widget.titleBarHeight * scaleY;
    for (final ctx in _dragAreas) {
      if (!ctx.mounted) continue;
      final box = ctx.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) continue;
      final rect = MatrixUtils.transformRect(
        box.getTransformTo(null),
        Offset.zero & box.size,
      );
      effectiveHeight = math.max(effectiveHeight, rect.bottom);
    }
    final rects = <Rect>[];
    Rect maxRect = Rect.zero;
    for (final entry in _interactive) {
      if (!entry.context.mounted) continue;
      final box = entry.context.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) continue;
      final rect = MatrixUtils.transformRect(
        box.getTransformTo(null),
        Offset.zero & box.size,
      );
      if (entry.maximizeButton) maxRect = rect;
      rects.add(rect);
    }
    _emit(effectiveHeight, maxRect, rects, dpr);
  }

  @override
  Widget build(BuildContext context) {
    _syncRoute();
    return widget.child;
  }
}

/// Marks a descendant widget as interactive inside [AetherWindowHitScope] so
/// Win32 caption hit-testing forwards clicks/hovers to Flutter.
class AetherWindowInteractive extends StatefulWidget {
  const AetherWindowInteractive({
    super.key,
    required this.child,
    this.maximizeButton = false,
    this.enabled = true,
    this.repaints,
  });

  const AetherWindowInteractive.maximizeButton({
    super.key,
    required this.child,
    this.enabled = true,
    this.repaints,
  }) : maximizeButton = true;

  final Widget child;
  final bool maximizeButton, enabled;
  final Listenable? repaints;

  @override
  State<AetherWindowInteractive> createState() =>
      _AetherWindowInteractiveState();
}

class _AetherWindowInteractiveState extends State<AetherWindowInteractive> {
  AetherWindowHitScopeState? _scope;
  late final _entry = _InteractiveEntry(
    context,
    maximizeButton: widget.maximizeButton,
  );

  void _notify() => _scope?.markNeedsReport();

  @override
  void initState() {
    super.initState();
    widget.repaints?.addListener(_notify);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = AetherWindowHitScope.maybeOf(context);
    if (next != _scope) {
      _scope?._unregisterInteractive(_entry);
      _scope = next;
    }
    _sync();
  }

  @override
  void didUpdateWidget(AetherWindowInteractive oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repaints != widget.repaints) {
      oldWidget.repaints?.removeListener(_notify);
      widget.repaints?.addListener(_notify);
    }
    _entry.maximizeButton = widget.maximizeButton;
    _sync();
  }

  void _sync() {
    if (widget.enabled) {
      _scope?._registerInteractive(_entry);
    } else {
      _scope?._unregisterInteractive(_entry);
    }
  }

  @override
  void dispose() {
    widget.repaints?.removeListener(_notify);
    _scope?._unregisterInteractive(_entry);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<SizeChangedLayoutNotification>(
        onNotification: (_) {
          _scope?.markNeedsReport();
          return false;
        },
        child: SizeChangedLayoutNotifier(child: widget.child),
      );
}

/// Declares an immersive window drag/double-click-maximize region inside
/// [AetherWindowHitScope]. Interactive descendants placed inside [child]
/// continue to receive pointer events normally.
class AetherWindowDragArea extends StatefulWidget {
  const AetherWindowDragArea({
    super.key,
    required this.child,
    this.onStartDrag,
    this.onToggleMaximize,
    this.enabled = true,
  });

  final Widget child;
  final VoidCallback? onStartDrag, onToggleMaximize;
  final bool enabled;

  @override
  State<AetherWindowDragArea> createState() => _AetherWindowDragAreaState();
}

class _AetherWindowDragAreaState extends State<AetherWindowDragArea> {
  AetherWindowHitScopeState? _scope;
  Offset? _origin;
  int? _pointer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = AetherWindowHitScope.maybeOf(context);
    if (next != _scope) {
      _scope?._unregisterDragArea(context);
      _scope = next;
    }
    _sync();
  }

  @override
  void didUpdateWidget(AetherWindowDragArea oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    if (widget.enabled) {
      _scope?._registerDragArea(context);
    } else {
      _scope?._unregisterDragArea(context);
    }
  }

  @override
  void dispose() {
    _scope?._unregisterDragArea(context);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<SizeChangedLayoutNotification>(
        onNotification: (_) {
          _scope?.markNeedsReport();
          return false;
        },
        child: SizeChangedLayoutNotifier(
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              if (widget.enabled)
                Positioned.fill(
                  child: Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: (e) {
                      if (e.buttons == 1) {
                        _origin = e.position;
                        _pointer = e.pointer;
                      }
                    },
                    onPointerMove: (e) {
                      if (e.pointer == _pointer &&
                          _origin != null &&
                          (e.position - _origin!).distance >= 4) {
                        _origin = null;
                        widget.onStartDrag?.call();
                      }
                    },
                    onPointerCancel: (_) => _origin = null,
                    onPointerUp: (_) => _origin = null,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onDoubleTap: widget.onToggleMaximize,
                    ),
                  ),
                ),
              widget.child,
            ],
          ),
        ),
      );
}
