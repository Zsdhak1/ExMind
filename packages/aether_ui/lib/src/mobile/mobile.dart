import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../aether_ui.dart';
import '../../surface_lab.dart';

part 'sheets.dart';
part 'pages.dart';
part 'lists.dart';
part 'carousel.dart';
part 'zoom.dart';

AetherSpringController _spring([double value = 0]) =>
    AetherSpringController(value: value, spec: AetherSpringSpec.sheetSmooth);
void _tick([AetherHapticStyle style = AetherHapticStyle.selection]) =>
    unawaited(AetherHaptics.shared.trigger(style));

/// Deliver only the unconsumed part of a downward scroll. Ignore ballistic
/// overscroll and horizontal descendants, which must keep their own arena.
class _TopPull extends StatelessWidget {
  const _TopPull({
    required this.child,
    required this.pull,
    required this.end,
    required this.cancel,
  });
  final Widget child;
  final ValueChanged<double> pull;
  final VoidCallback end, cancel;
  @override
  Widget build(BuildContext context) => Listener(
    onPointerUp: (_) => end(),
    onPointerCancel: (_) => cancel(),
    child: NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.depth != 0 || n.metrics.axisDirection != AxisDirection.down) {
          return false;
        }
        if (n is OverscrollNotification &&
            n.dragDetails != null &&
            n.overscroll < 0) {
          pull(-n.overscroll);
        }
        if (n is ScrollUpdateNotification && n.dragDetails != null) {
          final delta = n.scrollDelta ?? 0;
          final extent = n.metrics.pixels - n.metrics.minScrollExtent;
          if (extent < 0 && delta < 0) pull(math.min(-extent, -delta));
          if (delta > 0) pull(-delta);
        }
        return false;
      },
      child: child,
    ),
  );
}
