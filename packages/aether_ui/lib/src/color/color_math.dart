import 'dart:math' as math;
import 'dart:ui';

import 'package:material_color_utilities/material_color_utilities.dart';

abstract final class AetherColorMath {
  static const black = Color(0xff000000), white = Color(0xffffffff);

  static Color composite(Color foreground, Color background) =>
      Color.alphaBlend(foreground, background);

  /// WCAG relative luminance in sRGB. Supply the final opaque backdrop.
  static double contrastRatio(Color foreground, Color background) {
    final a =
        (foreground.a == 1 ? foreground : composite(foreground, background))
            .computeLuminance();
    final b = background.computeLuminance();
    return (math.max(a, b) + .05) / (math.min(a, b) + .05);
  }

  static double maximumContrast(Color background) => math.max(
    contrastRatio(white, background),
    contrastRatio(black, background),
  );

  /// Returns the best endpoint when no foreground can meet [minimum].
  static Color ensureContrast(
    Color foreground,
    Color background,
    double minimum,
  ) {
    if (contrastRatio(foreground, background) >= minimum) return foreground;
    final hct = Hct.fromInt(foreground.toARGB32());
    final lighter =
        contrastRatio(white, background) >= contrastRatio(black, background);
    var best = lighter ? white : black;
    var low = lighter ? hct.tone : 0.0;
    var high = lighter ? 100.0 : hct.tone;
    for (var i = 0; i < 14; i++) {
      final tone = (low + high) / 2;
      final candidate = Color(Hct.from(hct.hue, hct.chroma, tone).toInt());
      final passes = contrastRatio(candidate, background) >= minimum + .02;
      if (passes) best = candidate;
      if (passes == lighter) {
        high = tone;
      } else {
        low = tone;
      }
    }
    return best;
  }
}
