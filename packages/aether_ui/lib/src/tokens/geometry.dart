import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

enum AetherDensity { compact, standard, touch }

final class AetherMetrics extends ThemeExtension<AetherMetrics> {
  const AetherMetrics._(
    this.density,
    this.controlHeight,
    this.smallControlHeight,
    this.touchTargetMin,
    this.rowHeight,
    this.menuItemHeight,
    this.menuPaddingH,
    this.toolbarHeight,
    this.railCollapsedWidth,
    this.railExpandedWidth,
    this.formPaddingH,
    this.iconSizeButton,
    this.iconSizeNav,
  );
  factory AetherMetrics(AetherDensity density) => switch (density) {
    AetherDensity.compact => const AetherMetrics._(
      AetherDensity.compact,
      28,
      24,
      28,
      28,
      26,
      10,
      40,
      52,
      208,
      8,
      16,
      18,
    ),
    AetherDensity.standard => const AetherMetrics._(
      AetherDensity.standard,
      34,
      28,
      34,
      36,
      32,
      12,
      48,
      60,
      240,
      12,
      18,
      20,
    ),
    AetherDensity.touch => const AetherMetrics._(
      AetherDensity.touch,
      44,
      36,
      44,
      48,
      42,
      16,
      56,
      72,
      264,
      16,
      20,
      24,
    ),
  };
  final AetherDensity density;
  final double controlHeight;
  final double smallControlHeight;
  final double touchTargetMin;
  final double rowHeight;
  final double menuItemHeight;
  final double menuPaddingH;
  final double toolbarHeight;
  final double railCollapsedWidth;
  final double railExpandedWidth;
  final double formPaddingH;
  final double iconSizeButton;
  final double iconSizeNav;
  double get largeControlHeight => controlHeight + 6;
  @override
  AetherMetrics copyWith({AetherDensity? density}) =>
      AetherMetrics(density ?? this.density);
  @override
  AetherMetrics lerp(AetherMetrics? other, double t) =>
      t < .5 ? this : other ?? this;
}

final class AetherShapeTokens extends ThemeExtension<AetherShapeTokens> {
  const AetherShapeTokens();
  double get none => 0;
  double get xs => 4;
  double get sm => 8;
  double get md => 12;
  double get lg => 16;
  double get lgIncreased => 20;
  double get xl => 28;
  double get full => 9999;
  double get focusRingWidth => 2;
  double get focusRingGap => 2;
  @override
  AetherShapeTokens copyWith() => this;
  @override
  AetherShapeTokens lerp(AetherShapeTokens? other, double t) => this;
}

abstract final class AetherSpacing {
  static const double s2 = 2,
      s4 = 4,
      s6 = 6,
      s8 = 8,
      s12 = 12,
      s16 = 16,
      s20 = 20,
      s24 = 24,
      s32 = 32;
  static const scale = [s2, s4, s6, s8, s12, s16, s20, s24, s32];
}

enum AetherWindowSizeClass { compact, medium, expanded, large, extraLarge }

@immutable
final class AetherLayoutMetrics {
  const AetherLayoutMetrics({
    required this.width,
    this.dpr = 1,
    this.safeAreaBottom = 0,
    this.keyboardHeight = 0,
  }) : assert(width >= 0),
       assert(dpr > 0);
  final double width, dpr, safeAreaBottom, keyboardHeight;
  double get hairline => math.max(1, dpr.round()) / dpr;
  double get physicalHairline => 1 / dpr;
  double align(double position) => (position * dpr).round() / dpr;
  double get bottomInset => math.max(safeAreaBottom, keyboardHeight);
  AetherWindowSizeClass get sizeClass => switch (width) {
    < 600 => AetherWindowSizeClass.compact,
    < 840 => AetherWindowSizeClass.medium,
    < 1200 => AetherWindowSizeClass.expanded,
    < 1600 => AetherWindowSizeClass.large,
    _ => AetherWindowSizeClass.extraLarge,
  };
  int get columns => const [4, 8, 12, 12, 12][sizeClass.index];
  int get contentColumns => const [1, 2, 2, 3, 4][sizeClass.index];
  double get pageMargin => width < 600 ? 16 : 24;
  double get gutter => width < 600
      ? 8
      : width < 1200
      ? 16
      : 24;
  double get maxContentWidth => const <double>[
    double.infinity,
    double.infinity,
    960,
    1080,
    1160,
  ][sizeClass.index];
  @override
  bool operator ==(Object other) =>
      other is AetherLayoutMetrics &&
      (width, dpr, safeAreaBottom, keyboardHeight) ==
          (other.width, other.dpr, other.safeAreaBottom, other.keyboardHeight);
  @override
  int get hashCode => Object.hash(width, dpr, safeAreaBottom, keyboardHeight);
}
