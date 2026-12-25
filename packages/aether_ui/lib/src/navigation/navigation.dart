import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../aether_ui.dart';
import '../../surface_lab.dart';
import '../core/motion_effects.dart';

part 'strip.dart';
part 'destinations.dart';
part 'bars.dart';
part 'workspace.dart';
part 'commands.dart';

double _measure(BuildContext context, String text, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width.ceilToDouble();
  painter.dispose();
  return width;
}

/// Only actual item boxes register mouse hits. Gaps and trailing space
/// remove the pointer without supplying any replacement coordinates.
class _HoverSurface extends StatefulWidget {
  const _HoverSurface(
    this.rects,
    this.children, {
    this.background,
    this.controller,
    this.selected = -1,
    this.radius = 10,
    this.hoverRects,
    this.enabledIndices,
    this.enabled = true,
    this.onHoveredChanged,
    this.lightAlpha,
    this.darkAlpha,
    this.pressLightAlpha,
    this.pressDarkAlpha,
    this.enterScale = 1.0,
    this.pressScale = 1.0,
    this.velocityStretchX = 0.0,
    this.velocityStretchY = 0.0,
    this.velocityDivisor = 220.0,
    this.scaleEnterDuration = const Duration(milliseconds: 160),
    this.scalePressDuration = const Duration(milliseconds: 40),
    this.opacityEnterDuration,
    this.opacityPressDuration,
  });
  final List<Rect> rects;
  final List<Rect>? hoverRects;
  final List<bool>? enabledIndices;
  final List<Widget> children;
  final Widget? background;
  final int selected;
  final double radius;
  final bool enabled;
  final ValueChanged<int>? onHoveredChanged;
  final AetherHoverIndicatorController? controller;
  final double? lightAlpha, darkAlpha, pressLightAlpha, pressDarkAlpha;
  final double enterScale, pressScale, velocityStretchX, velocityStretchY;
  final double velocityDivisor;
  final Duration scaleEnterDuration, scalePressDuration;
  final Duration? opacityEnterDuration, opacityPressDuration;
  @override
  State<_HoverSurface> createState() => _HoverSurfaceState();
}

class _HoverSurfaceState extends State<_HoverSurface> {
  final local = AetherHoverIndicatorController();
  int _lastHovered = -1;
  AetherHoverIndicatorController get hover => widget.controller ?? local;

  void _setHovered(int i) {
    if (_lastHovered != i) {
      _lastHovered = i;
      widget.onHoveredChanged?.call(i);
    }
  }

  void update(PointerEvent e) {
    if (!widget.enabled ||
        e.kind == PointerDeviceKind.touch ||
        hover.hoverSuppressed) {
      return;
    }
    final i = widget.rects.indexWhere((r) => r.contains(e.localPosition));
    hover.pointerEnter();
    final enabledItem =
        i >= 0 &&
        (widget.enabledIndices == null ||
            (i < widget.enabledIndices!.length && widget.enabledIndices![i]));
    if (!enabledItem) {
      _setHovered(-1);
      hover.emptySpace();
      return;
    }
    _setHovered(i);
    if (i == widget.selected) {
      hover.emptySpace();
      return;
    }
    final pillRect = widget.hoverRects != null && i < widget.hoverRects!.length
        ? widget.hoverRects![i]
        : widget.rects[i];
    hover.hover(i, pillRect);
  }

  @override
  void dispose() {
    local.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: update,
    onHover: update,
    onExit: (_) {
      _setHovered(-1);
      hover.pointerExit();
    },
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: AetherHoverIndicatorLayer(
            controller: hover,
            borderRadius: BorderRadius.circular(widget.radius),
            lightAlpha: widget.lightAlpha,
            darkAlpha: widget.darkAlpha,
            pressLightAlpha: widget.pressLightAlpha,
            pressDarkAlpha: widget.pressDarkAlpha,
            enterScale: widget.enterScale,
            pressScale: widget.pressScale,
            velocityStretchX: widget.velocityStretchX,
            velocityStretchY: widget.velocityStretchY,
            velocityDivisor: widget.velocityDivisor,
            scaleEnterDuration: widget.scaleEnterDuration,
            scalePressDuration: widget.scalePressDuration,
            opacityEnterDuration: widget.opacityEnterDuration,
            opacityPressDuration: widget.opacityPressDuration,
          ),
        ),
        ?widget.background,
        for (final (i, r) in widget.rects.indexed)
          Positioned.fromRect(rect: r, child: widget.children[i]),
      ],
    ),
  );
}
