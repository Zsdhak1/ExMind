part of 'overlays.dart';

enum AetherPopoverEdge { auto, top, bottom, left, right }

enum AetherPopupKind {
  menu,
  expandingMenu,
  comboBox,
  commandPalette,
  popover;

  (AetherSpringSpec, AetherSpringSpec) springs(bool open) =>
      switch ((this, open)) {
        (menu, true) => (_spec(640, .77), _spec(320, .71)),
        (expandingMenu, true) => (_spec(960, .86), _spec(340, .76)),
        (expandingMenu, false) => (_spec(820, .94), _spec(1300, .95)),
        (commandPalette, true) => (_spec(640, .74), _spec(360, .68)),
        (commandPalette, false) => (_spec(760, .94), _spec(1200, .94)),
        (menu, false) => (_spec(760, .94), _spec(1250, .94)),
        (comboBox, true) => (_spec(680, .72), _spec(340, .64)),
        (comboBox, false) => (_spec(780, .92), _spec(1200, .94)),
        (popover, true) => (_spec(640, .74), _spec(320, .68)),
        (popover, false) => (_spec(760, .92), _spec(1220, .94)),
      };
}

class _PopoverArrowState {
  _PopoverArrowState({
    required this.edge,
    required this.arrowOffset,
    required this.anchorNorm,
  });
  AetherPopoverEdge edge;
  double arrowOffset;
  Offset anchorNorm;
  int version = 0;
}

class _PopoverArrowScope extends InheritedWidget {
  const _PopoverArrowScope({required this.state, required super.child});
  final _PopoverArrowState state;
  static _PopoverArrowState? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_PopoverArrowScope>()?.state;
  @override
  bool updateShouldNotify(_PopoverArrowScope old) => state != old.state;
}

/// Full-size content participates in layout once. Only the underlying surface
/// changes dimensions. The clip and uniform transform follow the same origin.
class AetherMorphingPopup extends StatelessWidget {
  const AetherMorphingPopup({
    super.key,
    required this.controller,
    required this.origin,
    required this.child,
    this.triggerHeight = 34,
    this.morphEnabled = true,
    this.startSize,
    this.startRadius,
    this.anchorNorm,
    this.resolvedEdge,
    this.showArrow = false,
    this.arrowOffset = 0,
    this.elevation = 2,
  });
  final AetherOverlayController controller;
  final Alignment origin;
  final Widget child;
  final double triggerHeight;
  final bool morphEnabled, showArrow;
  final Size? startSize;
  final double? startRadius;
  final Offset? anchorNorm;
  final AetherPopoverEdge? resolvedEdge;
  final double arrowOffset;
  final int elevation;
  double get widthProgress =>
      morphEnabled ? controller._owner!.width.value : 1.0;
  double get heightProgress =>
      morphEnabled ? controller._owner!.height.value : 1.0;
  @override
  Widget build(BuildContext context) {
    final entry = controller._owner!;
    final kind = entry.widget.kind!;
    final arrowState = _PopoverArrowScope.maybeOf(context);
    final lab = AetherSurfaceLab.maybeOf(context);
    final colors = AetherTheme.colorsOf(context),
        shapes = AetherTheme.shapesOf(context);
    return ListenableBuilder(
      listenable: Listenable.merge([entry.width, entry.height]),
      child: RepaintBoundary(child: child),
      builder: (_, body) {
        final w = widthProgress,
            h = heightProgress,
            wClamped = w.clamp(0.0, 1.0),
            hClamped = h.clamp(0.0, 1.0),
            menu = kind == AetherPopupKind.menu,
            combo = kind == AetherPopupKind.comboBox,
            palette = kind == AetherPopupKind.commandPalette,
            popover = kind == AetherPopupKind.popover;
        final edge = arrowState?.edge ?? resolvedEdge;
        final norm = arrowState?.anchorNorm ?? anchorNorm;
        final radius = palette
            ? BorderRadius.circular(shapes.lg)
            : BorderRadius.circular(
                math.max(
                  4.0,
                  (startRadius ?? shapes.sm) +
                      (shapes.md - (startRadius ?? shapes.sm)) *
                          math.min(wClamped, hClamped),
                ),
              );
        final clip = _Reveal(
          kind,
          w,
          h,
          origin,
          radius,
          triggerHeight,
          startSize: startSize,
          anchorNorm: norm,
          resolvedEdge: edge,
          arrowState: arrowState,
        );
        final surfaceOpacity = morphEnabled
            ? (math.max(w, h) / .24).clamp(0.0, 1.0)
            : 1.0;
        final contentOpacity = morphEnabled
            ? ((w * .55 + h * .45 - .10) / (combo || palette ? .40 : .42))
                  .clamp(0.0, 1.0)
            : 1.0;
        final arrowOpacity = morphEnabled
            ? ((math.min(wClamped, hClamped) - .30) / .40).clamp(0.0, 1.0)
            : 1.0;
        final contentScale = morphEnabled
            ? 1 -
                  (menu
                          ? .06
                          : palette
                          ? .04
                          : .05) *
                      (1 - h.clamp(0.0, 1.02))
            : 1.0;
        final Offset drift = !morphEnabled || palette
            ? Offset.zero
            : popover && edge != null
            ? switch (edge) {
                AetherPopoverEdge.right => Offset(-(1 - wClamped) * 6.0, 0),
                AetherPopoverEdge.left => Offset((1 - wClamped) * 6.0, 0),
                AetherPopoverEdge.bottom => Offset(0, -(1 - hClamped) * 6.0),
                AetherPopoverEdge.top => Offset(0, (1 - hClamped) * 6.0),
                AetherPopoverEdge.auto => Offset.zero,
              }
            : Offset(0, origin.y * (menu ? 8 : 6) * (1 - hClamped));
        final Alignment scaleOrigin = popover && edge != null && norm != null
            ? Alignment(
                edge == AetherPopoverEdge.left
                    ? 1
                    : edge == AetherPopoverEdge.right
                    ? -1
                    : norm.dx * 2 - 1,
                edge == AetherPopoverEdge.top
                    ? 1
                    : edge == AetherPopoverEdge.bottom
                    ? -1
                    : norm.dy * 2 - 1,
              )
            : origin;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: LayoutBuilder(
                  builder: (_, constraints) {
                    final rect = clip.bounds(constraints.biggest);
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        if (showArrow && edge != null)
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _PopoverArrowPainter(
                                rect: rect,
                                edge: edge,
                                arrowOffset: arrowOffset,
                                arrowState: arrowState,
                                fill: colors.surfaceContainerHigh,
                                borderColor: colors.outlineVariant,
                                opacity: surfaceOpacity * arrowOpacity,
                              ),
                            ),
                          ),
                        Positioned.fromRect(
                          rect: rect,
                          child: Opacity(
                            opacity: surfaceOpacity,
                            child: AetherSurfaceBox(
                              lab: lab,
                              origin: rect.topLeft,
                              borderRadius: radius,
                              fill: colors.surfaceContainerHigh,
                              borderColor: colors.outlineVariant,
                              borderWidth: 1,
                              elevation: elevation,
                              height: 1.6,
                              travel: h - 1,
                            ),
                          ),
                        ),
                        if (showArrow && edge != null)
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _PopoverSeamPainter(
                                rect: rect,
                                edge: edge,
                                arrowOffset: arrowOffset,
                                arrowState: arrowState,
                                fill: colors.surfaceContainerHigh,
                                opacity: surfaceOpacity * arrowOpacity,
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
            ClipRRect(
              clipper: clip,
              child: Listener(
                behavior: HitTestBehavior.opaque,
                child: Opacity(
                  opacity: contentOpacity,
                  child: Transform.translate(
                    offset: drift,
                    child: Transform.scale(
                      alignment: scaleOrigin,
                      scale: contentScale,
                      child: body,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _PopoverArrowPainter extends CustomPainter {
  const _PopoverArrowPainter({
    required this.rect,
    required this.edge,
    required this.arrowOffset,
    required this.fill,
    required this.borderColor,
    required this.opacity,
    this.arrowState,
  });

  final Rect rect;
  final AetherPopoverEdge edge;
  final double arrowOffset, opacity;
  final Color fill, borderColor;
  final _PopoverArrowState? arrowState;

  @override
  void paint(Canvas canvas, Size size) {
    final effEdge = arrowState?.edge ?? edge;
    final effOff = arrowState?.arrowOffset ?? arrowOffset;
    if (opacity <= 0.002 ||
        effEdge == AetherPopoverEdge.auto ||
        rect.width < 24 ||
        rect.height < 24) {
      return;
    }
    final (double x, double y) = switch (effEdge) {
      AetherPopoverEdge.right => (
        rect.left - 4.0,
        (rect.top + rect.height * 0.5 + effOff - 5.0).roundToDouble(),
      ),
      AetherPopoverEdge.left => (
        rect.right - 6.0,
        (rect.top + rect.height * 0.5 + effOff - 5.0).roundToDouble(),
      ),
      AetherPopoverEdge.bottom => (
        (rect.left + rect.width * 0.5 + effOff - 5.0).roundToDouble(),
        rect.top - 4.0,
      ),
      AetherPopoverEdge.top => (
        (rect.left + rect.width * 0.5 + effOff - 5.0).roundToDouble(),
        rect.bottom - 6.0,
      ),
      AetherPopoverEdge.auto => (0.0, 0.0),
    };
    canvas.save();
    canvas.translate(x + 5.0, y + 5.0);
    canvas.rotate(math.pi / 4);
    final rrect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-5, -5, 10, 10),
      const Radius.circular(2),
    );
    canvas.drawRRect(
      rrect,
      Paint()..color = fill.withValues(alpha: fill.a * opacity),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = borderColor.withValues(alpha: borderColor.a * opacity)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PopoverArrowPainter old) =>
      rect != old.rect ||
      edge != old.edge ||
      arrowOffset != old.arrowOffset ||
      fill != old.fill ||
      borderColor != old.borderColor ||
      opacity != old.opacity ||
      arrowState?.version != old.arrowState?.version;
}

class _PopoverSeamPainter extends CustomPainter {
  const _PopoverSeamPainter({
    required this.rect,
    required this.edge,
    required this.arrowOffset,
    required this.fill,
    required this.opacity,
    this.arrowState,
  });

  final Rect rect;
  final AetherPopoverEdge edge;
  final double arrowOffset, opacity;
  final Color fill;
  final _PopoverArrowState? arrowState;

  @override
  void paint(Canvas canvas, Size size) {
    final effEdge = arrowState?.edge ?? edge;
    final effOff = arrowState?.arrowOffset ?? arrowOffset;
    if (opacity <= 0.002 ||
        effEdge == AetherPopoverEdge.auto ||
        rect.width < 24 ||
        rect.height < 24) {
      return;
    }
    final horizontal =
        effEdge == AetherPopoverEdge.left || effEdge == AetherPopoverEdge.right;
    final double sx, sy, sw, sh;
    if (horizontal) {
      final ay = (rect.top + rect.height * 0.5 + effOff - 5.0).roundToDouble();
      sx = effEdge == AetherPopoverEdge.right ? rect.left : rect.right - 2.5;
      sy = ay - 1.0;
      sw = 2.5;
      sh = 12.0;
    } else {
      final ax = (rect.left + rect.width * 0.5 + effOff - 5.0).roundToDouble();
      sx = ax - 1.0;
      sy = effEdge == AetherPopoverEdge.bottom ? rect.top : rect.bottom - 2.5;
      sw = 12.0;
      sh = 2.5;
    }
    canvas.drawRect(
      Rect.fromLTWH(sx, sy, sw, sh),
      Paint()..color = fill.withValues(alpha: fill.a * opacity),
    );
  }

  @override
  bool shouldRepaint(_PopoverSeamPainter old) =>
      rect != old.rect ||
      edge != old.edge ||
      arrowOffset != old.arrowOffset ||
      fill != old.fill ||
      opacity != old.opacity ||
      arrowState?.version != old.arrowState?.version;
}

class _Reveal extends CustomClipper<RRect> {
  _Reveal(
    this.kind,
    this.w,
    this.h,
    this.origin,
    this.radius,
    this.trigger, {
    this.startSize,
    this.anchorNorm,
    this.resolvedEdge,
    this.arrowState,
  }) : _arrowVersion = arrowState?.version ?? 0;
  final AetherPopupKind kind;
  final double w, h, trigger;
  final Alignment origin;
  final BorderRadius radius;
  final Size? startSize;
  final Offset? anchorNorm;
  final AetherPopoverEdge? resolvedEdge;
  final _PopoverArrowState? arrowState;
  final int _arrowVersion;
  Rect bounds(Size size) {
    final Size start = startSize != null
        ? Size(
            math.min(size.width, startSize!.width),
            math.min(size.height, startSize!.height),
          )
        : switch (kind) {
            AetherPopupKind.commandPalette => Size(
              math.max(180, size.width * .84),
              (size.height * .36).clamp(52, 96),
            ),
            AetherPopupKind.menu || AetherPopupKind.expandingMenu => Size(
              (size.width * .24).clamp(24, 56),
              (size.height * .16).clamp(22, 28),
            ),
            AetherPopupKind.comboBox => Size(
              math.max(48, size.width * .72),
              math.max(24, math.min(trigger, size.height * .24)),
            ),
            AetherPopupKind.popover => Size(
              (size.width * .28).clamp(24, 56),
              (size.height * .22).clamp(22, 32),
            ),
          };
    final mw = math.max(16.0, start.width + (size.width - start.width) * w);
    final mh = math.max(16.0, start.height + (size.height - start.height) * h);
    final edge = arrowState?.edge ?? resolvedEdge;
    final norm = arrowState?.anchorNorm ?? anchorNorm;
    if (kind == AetherPopupKind.popover &&
        edge != null &&
        edge != AetherPopoverEdge.auto &&
        norm != null) {
      final mx = switch (edge) {
        AetherPopoverEdge.right => 0.0,
        AetherPopoverEdge.left => size.width - mw,
        _ => (size.width - mw) * norm.dx,
      };
      final my = switch (edge) {
        AetherPopoverEdge.bottom => 0.0,
        AetherPopoverEdge.top => size.height - mh,
        _ => (size.height - mh) * norm.dy,
      };
      return Rect.fromLTWH(mx, my, mw, mh);
    }
    return origin.inscribe(Size(mw, mh), Offset.zero & size);
  }

  @override
  RRect getClip(Size size) => radius.toRRect(bounds(size));
  @override
  bool shouldReclip(_Reveal old) =>
      w != old.w ||
      h != old.h ||
      origin != old.origin ||
      radius != old.radius ||
      kind != old.kind ||
      trigger != old.trigger ||
      startSize != old.startSize ||
      anchorNorm != old.anchorNorm ||
      resolvedEdge != old.resolvedEdge ||
      _arrowVersion != old._arrowVersion ||
      (arrowState?.version ?? 0) != _arrowVersion;
}

Widget _place(
  BuildContext context,
  Rect anchor,
  Size viewport,
  AetherOverlayController controller,
  Widget child, {
  required double width,
  double height = 320,
  bool preferAbove = false,
  bool side = false,
  bool morphEnabled = true,
  bool adaptiveStart = false,
  double overlap = 0,
  bool mobileSheet = false,
}) {
  final safe = MediaQuery.paddingOf(context);
  final shapes = AetherTheme.shapesOf(context);
  final left = safe.left + 8,
      right = viewport.width - safe.right - 8,
      top = safe.top + 8,
      bottom =
          viewport.height -
          MediaQuery.viewInsetsOf(context).bottom -
          safe.bottom -
          8;
  if (mobileSheet) {
    final maxW = math.max(0.0, right - left);
    final sheetW = math.min(
      maxW,
      math.max(width, math.min(math.max(240.0, viewport.width - 24), 420.0)),
    );
    final x = ((viewport.width - sheetW) * 0.5)
        .clamp(left, math.max(left, right - sheetW))
        .toDouble();
    final keyboardBottom = MediaQuery.viewInsetsOf(context).bottom;
    final bottomEdge = viewport.height - keyboardBottom - 4;
    return Stack(
      children: [
        Positioned(
          left: x,
          width: sheetW,
          bottom: keyboardBottom + 4,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: math.max(
                0.0,
                math.min(height + safe.bottom + 24, bottomEdge - top),
              ),
            ),
            child: AetherMorphingPopup(
              controller: controller,
              origin: Alignment.bottomCenter,
              triggerHeight: anchor.height,
              morphEnabled: morphEnabled,
              startSize: Size(sheetW, 28),
              startRadius: shapes.lg,
              child: child,
            ),
          ),
        ),
      ],
    );
  }
  width = math.min(width, math.max(0, right - left));
  final before = anchor.top - 8 - top, after = bottom - anchor.bottom - 8;
  final above = side
      ? anchor.top + height > bottom && anchor.bottom - height >= top
      : preferAbove
      ? before >= height || before >= after
      : after < height && before > after;
  final flip = side
      ? anchor.right - overlap + width > right
      : anchor.left + width > right;
  final x = side
      ? (flip ? anchor.left - width + overlap : anchor.right - overlap)
      : flip
      ? anchor.right - width
      : anchor.left;
  final y = side
      ? (above ? anchor.bottom : anchor.top)
      : above
      ? anchor.top - 8
      : anchor.bottom + 8;
  final edge = y.clamp(top, math.max(top, bottom)).toDouble();
  final origin = Alignment(
    controller._owner!.widget.kind == AetherPopupKind.comboBox
        ? 0
        : flip
        ? 1
        : -1,
    above ? 1 : -1,
  );
  final Size? startSize = adaptiveStart && !anchor.isEmpty
      ? Size(
          math.max(24.0, math.min(width * 0.32, math.min(anchor.width, 68.0))),
          math.max(
            22.0,
            math.min(height * 0.18, math.min(anchor.height, 30.0)),
          ),
        )
      : null;
  final double? startRadius = adaptiveStart && !anchor.isEmpty
      ? math.min(anchor.height * 0.5, shapes.md)
      : null;
  return Stack(
    children: [
      Positioned(
        left: x.clamp(left, math.max(left, right - width)),
        width: width,
        top: above ? null : edge,
        bottom: above ? viewport.height - edge : null,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: math.max(
              0,
              math.min(height, above ? edge - top : bottom - edge),
            ),
          ),
          child: AetherMorphingPopup(
            controller: controller,
            origin: origin,
            triggerHeight: anchor.height,
            morphEnabled: morphEnabled,
            startSize: startSize,
            startRadius: startRadius,
            child: child,
          ),
        ),
      ),
    ],
  );
}

Widget _placePopover(
  BuildContext context,
  Rect anchor,
  Size viewport,
  AetherOverlayController controller,
  Widget child, {
  required double width,
  double height = 320,
  AetherPopoverEdge preferredEdge = AetherPopoverEdge.auto,
  bool showArrow = true,
  double offset = 8,
  bool morphEnabled = true,
  int elevation = 2,
}) {
  final safe = MediaQuery.paddingOf(context);
  final shapes = AetherTheme.shapesOf(context);
  final margin = 8.0;
  final left = safe.left + margin,
      right = viewport.width - safe.right - margin,
      top = safe.top + margin,
      bottom =
          viewport.height -
          MediaQuery.viewInsetsOf(context).bottom -
          safe.bottom -
          margin;
  final popW = math.min(width, math.max(0.0, right - left));
  final edgePad = shapes.lg + 8;

  final spaceTop = anchor.top - top;
  final spaceBottom = bottom - anchor.bottom;
  final spaceLeft = anchor.left - left;
  final spaceRight = right - anchor.right;
  final needH = height + offset;
  final needW = popW + offset;

  var resolved = preferredEdge;
  if (resolved == AetherPopoverEdge.bottom) {
    if (spaceBottom < needH && spaceTop > spaceBottom) {
      resolved = AetherPopoverEdge.top;
    }
  } else if (resolved == AetherPopoverEdge.top) {
    if (spaceTop < needH && spaceBottom > spaceTop) {
      resolved = AetherPopoverEdge.bottom;
    }
  } else if (resolved == AetherPopoverEdge.right) {
    if (spaceRight < needW && spaceLeft > spaceRight) {
      resolved = AetherPopoverEdge.left;
    }
  } else if (resolved == AetherPopoverEdge.left) {
    if (spaceLeft < needW && spaceRight > spaceLeft) {
      resolved = AetherPopoverEdge.right;
    }
  } else {
    if (spaceBottom >= needH) {
      resolved = AetherPopoverEdge.bottom;
    } else if (spaceTop >= needH) {
      resolved = AetherPopoverEdge.top;
    } else if (spaceRight >= needW) {
      resolved = AetherPopoverEdge.right;
    } else if (spaceLeft >= needW) {
      resolved = AetherPopoverEdge.left;
    } else {
      final verticalBest = math.max(spaceBottom, spaceTop);
      final horizontalBest = math.max(spaceRight, spaceLeft);
      if (verticalBest >= horizontalBest) {
        resolved = spaceBottom >= spaceTop
            ? AetherPopoverEdge.bottom
            : AetherPopoverEdge.top;
      } else {
        resolved = spaceRight >= spaceLeft
            ? AetherPopoverEdge.right
            : AetherPopoverEdge.left;
      }
    }
  }

  final horizontal =
      resolved == AetherPopoverEdge.left || resolved == AetherPopoverEdge.right;
  final maxX = math.max(left, right - popW);
  final rawX = (anchor.center.dx - popW * 0.5)
      .clamp(left, maxX)
      .roundToDouble();
  final maxArrowX = math.max(0.0, popW * 0.5 - edgePad);
  final initialArrowOffset = horizontal
      ? 0.0
      : (anchor.center.dx - (rawX + popW * 0.5))
            .clamp(-maxArrowX, maxArrowX)
            .toDouble();
  final initialNorm = horizontal
      ? const Offset(0.5, 0.5)
      : Offset(
          popW > 0
              ? ((popW * 0.5 + initialArrowOffset) / popW).clamp(0.0, 1.0)
              : 0.5,
          resolved == AetherPopoverEdge.top ? 1.0 : 0.0,
        );
  final arrowState = _PopoverArrowState(
    edge: resolved,
    arrowOffset: initialArrowOffset,
    anchorNorm: initialNorm,
  );
  final origin = switch (resolved) {
    AetherPopoverEdge.left => Alignment.centerRight,
    AetherPopoverEdge.right => Alignment.centerLeft,
    AetherPopoverEdge.top => Alignment(initialNorm.dx * 2 - 1, 1),
    _ => Alignment(initialNorm.dx * 2 - 1, -1),
  };

  return CustomSingleChildLayout(
    delegate: _PopoverPositionDelegate(
      anchor: anchor,
      left: left,
      right: right,
      top: top,
      bottom: bottom,
      popW: popW,
      maxHeight: height,
      edge: resolved,
      offset: offset,
      edgePad: edgePad,
      arrowState: arrowState,
    ),
    child: _PopoverArrowScope(
      state: arrowState,
      child: AetherMorphingPopup(
        controller: controller,
        origin: origin,
        triggerHeight: anchor.height,
        morphEnabled: morphEnabled,
        resolvedEdge: resolved,
        anchorNorm: initialNorm,
        showArrow: showArrow,
        arrowOffset: initialArrowOffset,
        elevation: elevation,
        child: child,
      ),
    ),
  );
}

class _PopoverPositionDelegate extends SingleChildLayoutDelegate {
  const _PopoverPositionDelegate({
    required this.anchor,
    required this.left,
    required this.right,
    required this.top,
    required this.bottom,
    required this.popW,
    required this.maxHeight,
    required this.edge,
    required this.offset,
    required this.edgePad,
    required this.arrowState,
  });

  final Rect anchor;
  final double left, right, top, bottom, popW, maxHeight, offset, edgePad;
  final AetherPopoverEdge edge;
  final _PopoverArrowState arrowState;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final availH = switch (edge) {
      AetherPopoverEdge.bottom => math.max(
        0.0,
        bottom - anchor.bottom - offset,
      ),
      AetherPopoverEdge.top => math.max(0.0, anchor.top - offset - top),
      _ => math.max(0.0, bottom - top),
    };
    return BoxConstraints.tightFor(width: popW)
        .copyWith(maxHeight: math.min(maxHeight, availH));
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final maxX = math.max(left, right - childSize.width);
    final maxY = math.max(top, bottom - childSize.height);
    final double rawX, rawY;
    switch (edge) {
      case AetherPopoverEdge.top:
        rawX = anchor.center.dx - childSize.width * 0.5;
        rawY = anchor.top - childSize.height - offset;
      case AetherPopoverEdge.right:
        rawX = anchor.right + offset;
        rawY = anchor.center.dy - childSize.height * 0.5;
      case AetherPopoverEdge.left:
        rawX = anchor.left - childSize.width - offset;
        rawY = anchor.center.dy - childSize.height * 0.5;
      case AetherPopoverEdge.bottom:
      case AetherPopoverEdge.auto:
        rawX = anchor.center.dx - childSize.width * 0.5;
        rawY = anchor.bottom + offset;
    }
    final cx = rawX.clamp(left, maxX).roundToDouble();
    final cy = rawY.clamp(top, maxY).roundToDouble();
    if (edge == AetherPopoverEdge.top || edge == AetherPopoverEdge.bottom) {
      final maxOff = math.max(0.0, childSize.width * 0.5 - edgePad);
      final off = (anchor.center.dx - (cx + childSize.width * 0.5))
          .clamp(-maxOff, maxOff)
          .toDouble();
      final normX = childSize.width > 0
          ? ((childSize.width * 0.5 + off) / childSize.width).clamp(0.0, 1.0)
          : 0.5;
      arrowState
        ..edge = edge
        ..arrowOffset = off
        ..anchorNorm = Offset(normX, edge == AetherPopoverEdge.top ? 1.0 : 0.0)
        ..version = arrowState.version + 1;
    } else {
      final maxOff = math.max(0.0, childSize.height * 0.5 - edgePad);
      final off = (anchor.center.dy - (cy + childSize.height * 0.5))
          .clamp(-maxOff, maxOff)
          .toDouble();
      final normY = childSize.height > 0
          ? ((childSize.height * 0.5 + off) / childSize.height).clamp(0.0, 1.0)
          : 0.5;
      arrowState
        ..edge = edge
        ..arrowOffset = off
        ..anchorNorm = Offset(edge == AetherPopoverEdge.left ? 1.0 : 0.0, normY)
        ..version = arrowState.version + 1;
    }
    return Offset(cx, cy);
  }

  @override
  bool shouldRelayout(_PopoverPositionDelegate old) =>
      anchor != old.anchor ||
      left != old.left ||
      right != old.right ||
      top != old.top ||
      bottom != old.bottom ||
      popW != old.popW ||
      maxHeight != old.maxHeight ||
      edge != old.edge ||
      offset != old.offset ||
      edgePad != old.edgePad;
}

class _TooltipCaretState {
  AetherTooltipPlacement edge = AetherTooltipPlacement.top;
  double offset = 0;
  int version = 0;
}

class _TooltipPositionDelegate extends SingleChildLayoutDelegate {
  const _TooltipPositionDelegate({
    required this.anchor,
    required this.safe,
    required this.maxWidth,
    required this.placement,
    required this.textDirection,
    this.travel = 0,
    this.caretState,
  });

  final Rect anchor;
  final EdgeInsets safe;
  final double maxWidth;
  final AetherTooltipPlacement placement;
  final TextDirection textDirection;
  final double travel;
  final _TooltipCaretState? caretState;

  static const double _gap = 8;
  static const double _margin = 8;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final availW = math.max(
      0.0,
      constraints.maxWidth - safe.left - safe.right - _margin * 2,
    );
    final availH = math.max(
      0.0,
      constraints.maxHeight - safe.top - safe.bottom - _margin * 2,
    );
    return BoxConstraints(
      maxWidth: math.min(maxWidth, availW),
      maxHeight: availH,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final left = safe.left + _margin;
    final right = size.width - safe.right - _margin;
    final top = safe.top + _margin;
    final bottom = size.height - safe.bottom - _margin;
    final maxLeft = math.max(left, right - childSize.width);
    final maxTop = math.max(top, bottom - childSize.height);

    if (placement == AetherTooltipPlacement.start ||
        placement == AetherTooltipPlacement.end) {
      final preferLeft =
          (placement == AetherTooltipPlacement.start) ==
          (textDirection == TextDirection.ltr);
      final spaceLeft = anchor.left - _gap - left;
      final spaceRight = right - anchor.right - _gap;
      final onLeft = preferLeft
          ? (spaceLeft >= childSize.width || spaceLeft >= spaceRight)
          : (spaceRight < childSize.width && spaceLeft > spaceRight);
      final rawX = onLeft
          ? anchor.left - _gap - childSize.width
          : anchor.right + _gap;
      final rawY = anchor.center.dy - childSize.height / 2;
      final cx = rawX.clamp(left, maxLeft).toDouble();
      final cy = rawY.clamp(top, maxTop).toDouble();
      final maxOff = math.max(0.0, childSize.height * 0.5 - 10.0);
      if (caretState != null) {
        caretState!
          ..edge = onLeft
              ? AetherTooltipPlacement.start
              : AetherTooltipPlacement.end
          ..offset = (anchor.center.dy - (cy + childSize.height * 0.5)).clamp(
            -maxOff,
            maxOff,
          )
          ..version = caretState!.version + 1;
      }
      return Offset(cx + (onLeft ? travel : -travel), cy);
    }

    final before = anchor.top - _gap - top;
    final after = bottom - anchor.bottom - _gap;
    final preferAbove = placement == AetherTooltipPlacement.top;
    final above = preferAbove
        ? (before >= childSize.height || before >= after)
        : (after < childSize.height && before > after);
    final rawX = anchor.center.dx - childSize.width / 2;
    final rawY = above
        ? anchor.top - _gap - childSize.height
        : anchor.bottom + _gap;
    final cx = rawX.clamp(left, maxLeft).toDouble();
    final cy = rawY.clamp(top, maxTop).toDouble();
    final maxOff = math.max(0.0, childSize.width * 0.5 - 10.0);
    if (caretState != null) {
      caretState!
        ..edge = above
            ? AetherTooltipPlacement.top
            : AetherTooltipPlacement.bottom
        ..offset = (anchor.center.dx - (cx + childSize.width * 0.5)).clamp(
          -maxOff,
          maxOff,
        )
        ..version = caretState!.version + 1;
    }
    return Offset(cx, cy + (above ? travel : -travel));
  }

  @override
  bool shouldRelayout(_TooltipPositionDelegate old) =>
      anchor != old.anchor ||
      safe != old.safe ||
      maxWidth != old.maxWidth ||
      placement != old.placement ||
      textDirection != old.textDirection ||
      travel != old.travel;
}
