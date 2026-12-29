import 'dart:math' as math;

import 'package:material_color_utilities/material_color_utilities.dart';
import 'package:material_ui/material_ui.dart';

import 'color_math.dart';
import 'palette.dart';

typedef _Key = (int, Brightness, DynamicSchemeVariant, double);

final class AetherPaletteEngine {
  AetherPaletteEngine({this.capacity = 64}) {
    if (capacity < 1) throw RangeError.range(capacity, 1, null, 'capacity');
  }
  static final shared = AetherPaletteEngine();
  final int capacity;
  final _cache = <_Key, AetherColorPalette>{};
  int get cacheSize => _cache.length;
  void clear() => _cache.clear();

  AetherColorPalette generate({
    Color seedColor = const Color(0xff2563eb),
    Brightness brightness = Brightness.dark,
    DynamicSchemeVariant variant = DynamicSchemeVariant.tonalSpot,
    double contrastLevel = 0,
  }) {
    final key = (
      seedColor.toARGB32() | 0xff000000,
      brightness,
      variant,
      contrastLevel.clamp(0.0, 1.0),
    );
    final palette = _cache.remove(key) ?? _build(key);
    _cache[key] = palette;
    if (_cache.length > capacity) _cache.remove(_cache.keys.first);
    return palette;
  }

  AetherColorPalette _build(_Key key) {
    final (seed, brightness, variant, c) = key;
    final dark = brightness == Brightness.dark;
    final source = Hct.fromInt(seed);
    final DynamicScheme s = switch (variant) {
      DynamicSchemeVariant.tonalSpot => SchemeTonalSpot(
        sourceColorHct: source,
        isDark: dark,
        contrastLevel: c,
      ),
      DynamicSchemeVariant.neutral => SchemeNeutral(
        sourceColorHct: source,
        isDark: dark,
        contrastLevel: c,
      ),
      DynamicSchemeVariant.content => SchemeContent(
        sourceColorHct: source,
        isDark: dark,
        contrastLevel: c,
      ),
      DynamicSchemeVariant.expressive => SchemeExpressive(
        sourceColorHct: source,
        isDark: dark,
        contrastLevel: c,
      ),
      DynamicSchemeVariant.fidelity => SchemeFidelity(
        sourceColorHct: source,
        isDark: dark,
        contrastLevel: c,
      ),
      DynamicSchemeVariant.vibrant => SchemeVibrant(
        sourceColorHct: source,
        isDark: dark,
        contrastLevel: c,
      ),
      DynamicSchemeVariant.monochrome => SchemeMonochrome(
        sourceColorHct: source,
        isDark: dark,
        contrastLevel: c,
      ),
      DynamicSchemeVariant.rainbow => SchemeRainbow(
        sourceColorHct: source,
        isDark: dark,
        contrastLevel: c,
      ),
      DynamicSchemeVariant.fruitSalad => SchemeFruitSalad(
        sourceColorHct: source,
        isDark: dark,
        contrastLevel: c,
      ),
    };
    final diagnostics = <AetherContrastDiagnostic>[];
    final surface = Color(s.surface);
    final minimum = 4.5 + 2.5 * c;
    Color adjust(Color fg, Color bg) =>
        AetherColorMath.ensureContrast(fg, bg, minimum);

    // Only move a background if even pure black and white are insufficient.
    (Color, Color) pair(String name, Color fg, Color bg) {
      final maximum = AetherColorMath.maximumContrast(bg);
      if (maximum >= minimum) return (adjust(fg, bg), bg);
      final endpoint = adjust(fg, bg);
      final moved = adjust(bg, endpoint);
      final result = adjust(fg, moved);
      diagnostics.add((
        pair: name,
        maximum: maximum,
        target: minimum,
        achieved: AetherColorMath.contrastRatio(result, moved),
      ));
      return (result, moved);
    }

    AetherColorGroup group(
      String name,
      Color base,
      Color onBase,
      Color container,
      Color onContainer, {
      bool onSurface = false,
    }) {
      final role = name[0].toLowerCase() + name.substring(1);
      final (label, fill) = pair(
        'on$name/$role',
        onBase,
        onSurface ? adjust(base, surface) : base,
      );
      final (text, panel) = pair(
        'on${name}Container/${role}Container',
        onContainer,
        container,
      );
      return AetherColorGroup(fill, label, panel, text);
    }

    AetherColorGroup semantic(String name, int argb) {
      final mono = variant == DynamicSchemeVariant.monochrome;
      final hct = Hct.fromInt(mono ? argb : Blend.harmonize(argb, seed));
      if (mono) hct.chroma *= .6;
      final tones = TonalPalette.fromHct(hct);
      Color tone(double value) => Color(tones.getHct(value).toInt());
      return group(
        name,
        tone(dark ? 80 : 40),
        tone(dark ? 20 : 100),
        tone(dark ? math.max(18, 30 - 8 * c) : math.min(95, 90 + 4 * c)),
        tone(dark ? math.min(98, 90 + 6 * c) : math.max(4, 10 - 6 * c)),
        onSurface: true,
      );
    }

    final primary = group(
      'Primary',
      Color(s.primary),
      Color(s.onPrimary),
      Color(s.primaryContainer),
      Color(s.onPrimaryContainer),
      onSurface: true,
    );
    final secondary = group(
      'Secondary',
      Color(s.secondary),
      Color(s.onSecondary),
      Color(s.secondaryContainer),
      Color(s.onSecondaryContainer),
    );
    final tertiary = group(
      'Tertiary',
      Color(s.tertiary),
      Color(s.onTertiary),
      Color(s.tertiaryContainer),
      Color(s.onTertiaryContainer),
    );
    final error = group(
      'Danger',
      Color(s.error),
      Color(s.onError),
      Color(s.errorContainer),
      Color(s.onErrorContainer),
      onSurface: true,
    );
    Color neutral(int low, int high) =>
        Color(s.neutralPalette.get(dark ? low : high));
    final surfaceContainerHigh = neutral(20, 92);
    final outline = adjust(Color(s.outline), surfaceContainerHigh);
    final outlineVariant = AetherColorMath.ensureContrast(
      Color(s.outlineVariant),
      surfaceContainerHigh,
      3.0 + 1.5 * c,
    );
    final scheme = ColorScheme(
      brightness: brightness,
      surface: surface,
      surfaceDim: Color(s.surfaceDim),
      surfaceBright: Color(s.surfaceBright),
      outline: outline,
      outlineVariant: outlineVariant,
      scrim: Color(s.scrim),
      shadow: Color(s.shadow),
      inverseSurface: Color(s.inverseSurface),
      inversePrimary: Color(s.inversePrimary),
      surfaceContainerLowest: neutral(4, 100),
      surfaceContainerLow: neutral(11, 96),
      surfaceContainer: neutral(15, 94),
      surfaceContainerHigh: surfaceContainerHigh,
      surfaceContainerHighest: neutral(26, 90),
      onSurface: AetherColorMath.ensureContrast(
        Color(s.onSurface),
        surface,
        7 + 3 * c,
      ),
      onSurfaceVariant: adjust(Color(s.onSurfaceVariant), surface),
      onInverseSurface: adjust(
        Color(s.inverseOnSurface),
        Color(s.inverseSurface),
      ),
      surfaceTint: primary.base,
      primary: primary.base,
      onPrimary: primary.onBase,
      primaryContainer: primary.container,
      onPrimaryContainer: primary.onContainer,
      secondary: secondary.base,
      onSecondary: secondary.onBase,
      secondaryContainer: secondary.container,
      onSecondaryContainer: secondary.onContainer,
      tertiary: tertiary.base,
      onTertiary: tertiary.onBase,
      tertiaryContainer: tertiary.container,
      onTertiaryContainer: tertiary.onContainer,
      error: error.base,
      onError: error.onBase,
      errorContainer: error.container,
      onErrorContainer: error.onContainer,
      primaryFixed: Color(s.primaryFixed),
      primaryFixedDim: Color(s.primaryFixedDim),
      onPrimaryFixed: Color(s.onPrimaryFixed),
      onPrimaryFixedVariant: Color(s.onPrimaryFixedVariant),
      secondaryFixed: Color(s.secondaryFixed),
      secondaryFixedDim: Color(s.secondaryFixedDim),
      onSecondaryFixed: Color(s.onSecondaryFixed),
      onSecondaryFixedVariant: Color(s.onSecondaryFixedVariant),
      tertiaryFixed: Color(s.tertiaryFixed),
      tertiaryFixedDim: Color(s.tertiaryFixedDim),
      onTertiaryFixed: Color(s.onTertiaryFixed),
      onTertiaryFixedVariant: Color(s.onTertiaryFixedVariant),
    );
    return AetherColorPalette(
      scheme: scheme,
      semantic: AetherSemanticColors(
        info: semantic('Info', 0xff0284c7),
        success: semantic('Success', 0xff2e7d32),
        warning: semantic('Warning', 0xffd97706),
        danger: error,
      ),
      diagnostics: diagnostics,
    );
  }
}
