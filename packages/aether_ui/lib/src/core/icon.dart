import 'package:flutter/widgets.dart';

import '../foundation/icons.dart';
import '../theme/theme.dart';

class AetherIcon extends StatelessWidget {
  const AetherIcon(
    this.name, {
    super.key,
    this.filled = false,
    this.size = 20,
    this.color,
    this.semanticLabel,
  }) : glyph = null,
       painter = null;
  const AetherIcon.glyph(
    IconData this.glyph, {
    super.key,
    this.size = 20,
    this.color,
    this.semanticLabel,
  }) : name = null,
       filled = false,
       painter = null;
  const AetherIcon.painter(
    CustomPainter this.painter, {
    super.key,
    this.size = 20,
    this.semanticLabel,
  }) : name = null,
       filled = false,
       glyph = null,
       color = null;
  final AetherIconName? name;
  final IconData? glyph;
  final CustomPainter? painter;
  final bool filled;
  final double size;
  final Color? color;
  final String? semanticLabel;
  @override
  Widget build(BuildContext context) {
    if (painter != null) {
      return Semantics(
        label: semanticLabel,
        image: semanticLabel != null,
        child: CustomPaint(size: Size.square(size), painter: painter),
      );
    }
    return Icon(
      glyph ?? (filled ? name!.filled : name!.outline),
      size: size,
      color: color ?? AetherTheme.colorsOf(context).onSurface,
      semanticLabel: semanticLabel,
    );
  }
}
