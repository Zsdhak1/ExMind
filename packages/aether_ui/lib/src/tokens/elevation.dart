import 'package:material_ui/material_ui.dart';

final class AetherElevationTokens
    extends ThemeExtension<AetherElevationTokens> {
  const AetherElevationTokens(this.brightness);
  final Brightness brightness;
  static const _levels =
      <(double, double, double, double, double, double, double)>[
        (0, 0, 0, 0, 0, 0, 0),
        (8, 2, .24, .09, 3, .12, .05),
        (14, 4, .30, .13, 5, .14, .06),
        (22, 7, .38, .17, 7, .16, .07),
        (36, 14, .48, .24, 10, .20, .09),
      ];
  List<BoxShadow> shadows(
    int level, {
    Color color = const Color(0xff000000),
    double spread = 0,
    Offset offset = Offset.zero,
    double? keyBlur,
    double? ambientBlur,
  }) {
    final clamped = level.clamp(0, _levels.length - 1);
    if (clamped == 0) return const [];
    final (blur, y, keyDark, keyLight, ambient, ambientDark, ambientLight) =
        _levels[clamped];
    final dark = brightness == Brightness.dark;
    return [
      BoxShadow(
        color: color.withValues(alpha: color.a * (dark ? keyDark : keyLight)),
        blurRadius: keyBlur ?? blur,
        offset: offset + Offset(0, y),
        spreadRadius: spread,
      ),
      BoxShadow(
        color: color.withValues(
          alpha: color.a * (dark ? ambientDark : ambientLight),
        ),
        blurRadius: ambientBlur ?? ambient,
        offset: offset + const Offset(0, 1),
        spreadRadius: spread,
      ),
    ];
  }

  @override
  AetherElevationTokens copyWith({Brightness? brightness}) =>
      AetherElevationTokens(brightness ?? this.brightness);
  @override
  AetherElevationTokens lerp(AetherElevationTokens? other, double t) =>
      t < .5 ? this : other ?? this;
}
