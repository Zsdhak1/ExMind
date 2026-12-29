import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../aether_ui.dart';
import '../../surface_lab.dart';
import '../core/motion_effects.dart';

part 'popup.dart';
part 'menu.dart';
part 'expanding_menu.dart';
part 'combo.dart';
part 'surfaces.dart';

/// Place once under the route's Overlay, above all anchors.
class AetherOverlayHost extends StatefulWidget {
  const AetherOverlayHost({
    super.key,
    required this.child,
    this.toastAlignTop = false,
    this.toastAlignRight = true,
    this.toastAlignCenter = false,
    this.toastAdaptToMobile = false,
    this.toastExtraMargin,
  });
  final Widget child;
  final bool toastAlignTop,
      toastAlignRight,
      toastAlignCenter,
      toastAdaptToMobile;
  final EdgeInsetsGeometry? toastExtraMargin;
  static bool hasHost(BuildContext context) =>
      context.findAncestorStateOfType<_Host>() != null;
  @override
  State<AetherOverlayHost> createState() => _Host();
}

class _Host extends State<AetherOverlayHost> {
  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(escape);
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(escape);
    super.dispose();
  }

  KeyEventResult escape(KeyEvent event) {
    if ((ModalRoute.of(context)?.isCurrent ?? true) &&
        event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      final top = active;
      if (top != null) {
        if (top.widget.dismissible) {
          top._dismissByUser();
        }
        return KeyEventResult.handled;
      }
      final passiveTips = [
        for (final e in entries)
          if (e.widget.passive && !e.isToast) e,
      ];
      if (passiveTips.isNotEmpty) {
        for (final tip in passiveTips) {
          tip.close();
        }
        return KeyEventResult.ignored;
      }
    }
    return KeyEventResult.ignored;
  }

  final entries = <_Anchor>[];
  void insert(_Anchor entry) {
    entries.remove(entry);
    // Portal.show raises an existing portal without remounting its subtree.
    final higher = entries
        .where((e) => e.widget.layer.z > entry.widget.layer.z)
        .toList();
    entries.insert(entries.length - higher.length, entry);
    entry.portal.show();
    for (final e in higher) {
      e.portal.show();
    }
  }

  _Anchor? get active =>
      entries.reversed.where((e) => !e.widget.passive).firstOrNull;
  @override
  Widget build(BuildContext context) => AetherToastManager(
    alignTop: widget.toastAlignTop,
    alignRight: widget.toastAlignRight,
    alignCenter: widget.toastAlignCenter,
    adaptToMobile: widget.toastAdaptToMobile,
    extraMargin: widget.toastExtraMargin,
    child: widget.child,
  );
}

class AetherOverlayController {
  _Anchor? _owner;
  AetherSpringController get progress => _owner!.width;
  bool get isOpen => _owner?.isOpen ?? false;
  void open() => _owner?.open();

  /// Show at the attached trigger.
  void popupFrom() => open();

  /// Global coordinates, for a context menu.
  void openAt(Offset position) => _owner?.open(position);
  void close() => _owner?.close();
  void toggle() => isOpen ? close() : open();
  void shake() => _owner?.triggerShake();
}

typedef AetherOverlayBuilder = Widget Function(
  BuildContext context,
  Rect anchor,
  Size viewport,
  AetherOverlayController controller,
);

/// The builder receives the anchor and viewport in the route overlay's space.
class AetherOverlayAnchor extends StatefulWidget {
  const AetherOverlayAnchor({
    super.key,
    this.child,
    this.childBuilder,
    required this.layer,
    required this.builder,
    this.controller,
    this.dismissOnOutsideClick = true,
    this.dismissible = true,
    this.onDismissBlocked,
    this.onCancel,
    this.scrimFactor,
    this.modal = false,
    this.passive = false,
    this.onChanged,
    this.kind,
    this.transitionDurations,
    this.transitionCurves,
    this.closeTimeout,
    this.morphEnabled = true,
    this.shakeStyle,
    this.springTimeScale = 1,
    this.motion,
    this.enabled = true,
  }) : assert((child == null) != (childBuilder == null));
  final Widget? child;
  final Widget Function(
    BuildContext context,
    AetherOverlayController controller,
  )?
  childBuilder;
  final AetherOverlayLayer layer;
  final AetherOverlayBuilder builder;
  final AetherOverlayController? controller;
  final bool dismissOnOutsideClick, dismissible, modal, passive, enabled;
  final bool morphEnabled;
  final VoidCallback? onDismissBlocked, onCancel;
  final ValueListenable<double>? scrimFactor;
  final ValueChanged<bool>? onChanged;
  final AetherPopupKind? kind;
  final ({Duration enter, Duration exit})? transitionDurations;
  final ({Curve enter, Curve exit})? transitionCurves;
  final Duration? closeTimeout;
  final AetherShakeStyle? shakeStyle;
  final AetherSpringPair? motion;

  /// Stretch spring time for inspection, keeping the original damping ratio.
  final double springTimeScale;
  @override
  State<AetherOverlayAnchor> createState() => _Anchor();
}

class _Anchor extends State<AetherOverlayAnchor>
    with SingleTickerProviderStateMixin {
  AnimationController? timed;
  Timer? _closeTimer;
  AetherShakeController? _keyShake;
  final portal = OverlayPortalController();
  final local = AetherOverlayController();
  AetherOverlayController get control => widget.controller ?? local;
  final scope = FocusScopeNode(
    traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop,
  );
  final width = AetherSpringController(), height = AetherSpringController();
  final shake = AetherSpringController(spec: _spec(950, .24));
  double get shakeOffset => _keyShake?.value ?? shake.value;
  Listenable get shakeListenable => _keyShake ?? shake;
  bool get isClosing => closing;
  void triggerShake() {
    if (_keyShake != null) {
      _keyShake!.trigger();
    } else {
      shake.kick(360);
    }
  }

  FocusNode? previous;
  Offset? point;
  _Host? host;
  bool closing = false;
  // Menus relinquish input when dismissal starts. Modal overlays still own
  // their barrier and focus until their exit transition has completed.
  bool get isDropdown =>
      !widget.modal &&
      !widget.passive &&
      widget.dismissOnOutsideClick &&
      (widget.kind == AetherPopupKind.menu ||
          widget.kind == AetherPopupKind.expandingMenu ||
          widget.kind == AetherPopupKind.comboBox);
  bool get isOpen => portal.isShowing && !(closing && isDropdown);
  // Toast slots own their enter and exit transitions and never take focus.
  bool get isToast =>
      widget.layer == AetherOverlayLayer.toast && widget.passive;
  @override
  void initState() {
    super.initState();
    if (widget.shakeStyle != null) {
      _keyShake = AetherShakeController(style: widget.shakeStyle!);
    }
    bind();
    width.addListener(finish);
    height.addListener(finish);
  }

  void bind() {
    assert(control._owner == null, 'Use a separate controller per anchor');
    control._owner = this;
  }

  @override
  void didUpdateWidget(AetherOverlayAnchor old) {
    super.didUpdateWidget(old);
    if (widget.controller != old.controller) {
      (old.controller ?? local)._owner = null;
      bind();
    }
    if (widget.shakeStyle != old.shakeStyle) {
      _keyShake?.dispose();
      _keyShake = widget.shakeStyle == null
          ? null
          : AetherShakeController(style: widget.shakeStyle!);
      _keyShake?.reduceMotion = width.reduceMotion;
    }
    if (!widget.enabled && portal.isShowing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !widget.enabled) close();
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextHost = context.findAncestorStateOfType<_Host>();
    if (nextHost != host) {
      host?.entries.remove(this);
      host = nextHost;
    }
    final reduce = AetherTheme.motionOf(context).reduceMotion;
    for (final s in [width, height, shake]) {
      s.reduceMotion = reduce;
    }
    _keyShake?.reduceMotion = reduce;
  }

  void drive(bool enter) {
    final durations = widget.transitionDurations;
    timed?.stop();
    if (!widget.morphEnabled && durations == null) {
      final v = enter ? 1.0 : 0.0;
      width.snapTo(v);
      height.snapTo(v);
      return;
    }
    if (durations != null && !width.reduceMotion) {
      final duration = enter ? durations.enter : durations.exit;
      if (duration <= Duration.zero) {
        final v = enter ? 1.0 : 0.0;
        width.snapTo(v);
        height.snapTo(v);
        return;
      }
      final clock = timed ??= AnimationController(vsync: this)
        ..addListener(() {
          final value = timed!.value;
          width.snapTo(value);
          height.snapTo(value);
        });
      clock.value = width.value.clamp(0, 1);
      final curve = enter
          ? (widget.transitionCurves?.enter ?? Curves.easeOutCubic)
          : (widget.transitionCurves?.exit ?? Curves.easeInCubic);
      unawaited(
        clock.animateTo(enter ? 1 : 0, duration: duration, curve: curve),
      );
      return;
    }
    final kind = widget.kind;
    final spec = enter ? widget.motion?.enter : widget.motion?.exit;
    final pair = spec == null ? kind?.springs(enter) : (spec, spec);
    AetherSpringSpec scaled(AetherSpringSpec s) {
      final scale = widget.springTimeScale.clamp(.25, 5.0);
      return scale == 1
          ? s
          : _spec(s.stiffness / (scale * scale), s.dampingRatio);
    }

    width.updateSpec(scaled(pair?.$1 ?? AetherMotionTokens.dialogEnter));
    height.updateSpec(scaled(pair?.$2 ?? AetherMotionTokens.dialogEnter));
    width.animateTo(enter ? 1 : 0);
    height.animateTo(enter ? 1 : 0);
  }

  void open([Offset? position]) {
    if (!widget.enabled || (portal.isShowing && !closing)) return;
    _closeTimer?.cancel();
    _closeTimer = null;
    if (closing) setState(() => closing = false);
    final overlay =
        Overlay.maybeOf(context)?.context.findRenderObject() as RenderBox?;
    point = position == null || overlay == null
        ? null
        : overlay.globalToLocal(position);
    final currentFocus = FocusManager.instance.primaryFocus;
    if (currentFocus == null ||
        (currentFocus != scope && currentFocus.enclosingScope != scope)) {
      previous = currentFocus;
    }
    final overlayHost = host;
    if (overlayHost != null) {
      overlayHost.insert(this);
    } else {
      portal.show();
    }
    if (isToast) return;
    drive(true);
    widget.onChanged?.call(true);
    if (!widget.passive &&
        (overlayHost == null || overlayHost.active == this)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            portal.isShowing &&
            (overlayHost == null || overlayHost.active == this) &&
            !closing &&
            !scope.hasFocus) {
          scope.requestFocus();
          if (widget.modal && scope.focusedChild == null) {
            scope.nextFocus();
          }
        }
      });
    }
  }

  void _dismissByUser() {
    if (!portal.isShowing || closing || !widget.dismissible) return;
    close();
    widget.onCancel?.call();
  }

  void close() {
    if (!portal.isShowing || closing) return;
    _closeTimer?.cancel();
    _closeTimer = null;
    if (isToast) {
      host?.entries.remove(this);
      portal.hide();
      return;
    }
    setState(() => closing = true);
    drive(false);
    final timeout = widget.closeTimeout;
    if (timeout != null &&
        timeout > Duration.zero &&
        widget.morphEnabled &&
        !width.reduceMotion) {
      _closeTimer = Timer(timeout, _finalizeClose);
    }
    finish();
    if (isDropdown) releaseInput();
  }

  void _finalizeClose() {
    if (!mounted || !closing) return;
    _closeTimer?.cancel();
    _closeTimer = null;
    timed?.stop();
    width.snapTo(0);
    height.snapTo(0);
    closing = false;
    portal.hide();
    if (!isDropdown) releaseInput();
  }

  void releaseInput() {
    final overlayHost = host;
    final restore = overlayHost == null
        ? !widget.passive
        : overlayHost.active == this;
    overlayHost?.entries.remove(this);
    if (restore) {
      final node = previous;
      previous = null;
      if (node != null && node.context != null && node.canRequestFocus) {
        node.requestFocus();
      } else {
        overlayHost?.active?.scope.requestFocus();
      }
    } else {
      previous = null;
    }
    widget.onChanged?.call(false);
  }

  void finish() {
    if (!closing ||
        width.target != 0 ||
        height.target != 0 ||
        width.isAnimating ||
        height.isAnimating) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !closing || width.isAnimating || height.isAnimating) {
        return;
      }
      _finalizeClose();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    _closeTimer?.cancel();
    final restoreOnDispose = portal.isShowing && !widget.passive && !isDropdown;
    final overlayHost = host;
    final wasActive = overlayHost == null || overlayHost.active == this;
    overlayHost?.entries.remove(this);
    if (restoreOnDispose && wasActive) {
      final node = previous;
      previous = null;
      if (node != null && node.context != null && node.canRequestFocus) {
        node.requestFocus();
      } else {
        overlayHost?.active?.scope.requestFocus();
      }
    } else {
      previous = null;
    }
    control._owner = null;
    timed?.dispose();
    scope.dispose();
    width.dispose();
    height.dispose();
    shake.dispose();
    _keyShake?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OverlayPortal.overlayChildLayoutBuilder(
    controller: portal,
    child: widget.childBuilder?.call(context, control) ?? widget.child!,
    overlayChildBuilder: (context, info) {
      final rect = point == null
          ? MatrixUtils.transformRect(
              info.childPaintTransform,
              Offset.zero & info.childSize,
            )
          : point! & Size.zero;
      final content = widget.builder(context, rect, info.overlaySize, control);
      if (widget.passive) {
        return isToast ? content : IgnorePointer(child: content);
      }
      final input = AetherTheme.inputOf(context);
      final theme = AetherTheme.of(context);
      final scrim = theme.colors.scrim;
      final baseScrim = theme.brightness == Brightness.dark ? 0.46 : 0.32;
      final canDismissOutside =
          widget.dismissible && widget.dismissOnOutsideClick;
      final scrimListenable = widget.scrimFactor == null
          ? width
          : Listenable.merge([width, widget.scrimFactor!]);
      // Clip the barrier and sliding panels together at the overlay bounds.
      Widget overlayBody = ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (isDropdown) ...[
              // Observe outside downs without taking the gesture away from
              // the destination. The trigger itself only dismisses this menu.
              Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: (_) => _dismissByUser(),
              ),
              if (!rect.isEmpty)
                Positioned.fromRect(
                  rect: rect,
                  child: Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: (_) => _dismissByUser(),
                  ),
                ),
            ] else if (widget.modal || canDismissOutside) ...[
              ListenableBuilder(
                listenable: scrimListenable,
                builder: (_, _) => ModalBarrier(
                  color: widget.modal
                      ? scrim.withValues(
                          alpha:
                              baseScrim *
                              width.value.clamp(0.0, 1.0) *
                              (widget.scrimFactor?.value ?? 1.0).clamp(
                                0.0,
                                1.0,
                              ),
                        )
                      : null,
                  dismissible: canDismissOutside,
                  onDismiss: _dismissByUser,
                ),
              ),
              if (widget.modal &&
                  !canDismissOutside &&
                  widget.onDismissBlocked != null)
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: widget.onDismissBlocked,
                  ),
                ),
            ],
            Listener(
              onPointerDown: input.handlePointer,
              onPointerHover: input.handlePointer,
              onPointerMove: input.handlePointer,
              onPointerSignal: input.handlePointer,
              child: AbsorbPointer(
                absorbing: closing && !isDropdown,
                child: Material(
                  type: MaterialType.transparency,
                  child: content,
                ),
              ),
            ),
          ],
        ),
      );
      if (widget.modal && host == null) {
        overlayBody = CallbackShortcuts(
          bindings: <ShortcutActivator, VoidCallback>{
            const SingleActivator(LogicalKeyboardKey.escape): () {
              if (widget.dismissible) {
                _dismissByUser();
              } else {
                widget.onDismissBlocked?.call();
              }
            },
          },
          child: overlayBody,
        );
      }
      Widget overlay = FocusScope(node: scope, child: overlayBody);
      if (widget.modal) {
        overlay = BlockSemantics(
          child: Semantics(
            scopesRoute: true,
            explicitChildNodes: true,
            namesRoute: true,
            child: overlay,
          ),
        );
      }
      if (!isDropdown) return overlay;
      return IgnorePointer(
        ignoring: closing,
        child: ExcludeFocus(
          excluding: closing,
          child: ExcludeSemantics(excluding: closing, child: overlay),
        ),
      );
    },
  );
}

AetherSpringSpec _spec(double k, double z) =>
    AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: k,
      dampingRatio: z,
    );

/// Exact Qt/QML `StateLayer.qml` opacity timing (60 ms press / 120 ms release,
/// `OutCubic`) without underdamped overshoot.
class _TimedStateLayer extends StatefulWidget {
  const _TimedStateLayer({
    this.hovered = false,
    this.pressed = false,
    required this.color,
    this.borderRadius = BorderRadius.zero,
    this.child,
  });

  final bool hovered, pressed;
  final Color color;
  final BorderRadius borderRadius;
  final Widget? child;

  @override
  State<_TimedStateLayer> createState() => _TimedStateLayerState();
}

class _TimedStateLayerState extends State<_TimedStateLayer> {
  final _opacity = AetherTimedScalar(0.0);
  bool _primed = false;
  bool _hoverSuppressed = false;
  bool _reduceMotion = false;

  void _sync() {
    final target = widget.pressed
        ? 0.12
        : (widget.hovered && !_hoverSuppressed)
        ? 0.08
        : 0.0;
    _opacity.reduceMotion = _reduceMotion;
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
    _hoverSuppressed = AetherTheme.modalityOf(context).hoverSuppressed;
    _reduceMotion = AetherTheme.motionOf(context).reduceMotion;
    _sync();
  }

  @override
  void didUpdateWidget(_TimedStateLayer old) {
    super.didUpdateWidget(old);
    if (old.pressed != widget.pressed || old.hovered != widget.hovered) {
      _sync();
    }
  }

  @override
  void dispose() {
    _opacity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.infinite,
      foregroundPainter: _TimedStateLayerPainter(
        _opacity,
        widget.color,
        widget.borderRadius,
      ),
      child: widget.child,
    );
  }
}

class _TimedStateLayerPainter extends CustomPainter {
  _TimedStateLayerPainter(this.opacity, this.color, this.radius)
    : super(repaint: opacity);
  final AetherTimedScalar opacity;
  final Color color;
  final BorderRadius radius;

  @override
  void paint(Canvas canvas, Size size) {
    final a = opacity.value.clamp(0.0, 0.16);
    if (a <= 0.0005 || color.a <= 0) return;
    canvas.drawRRect(
      radius.toRRect(Offset.zero & size),
      Paint()..color = color.withValues(alpha: color.a * a),
    );
  }

  @override
  bool shouldRepaint(_TimedStateLayerPainter old) =>
      old.opacity != opacity || old.color != color || old.radius != radius;

  @override
  bool? hitTest(Offset position) => false;
}
