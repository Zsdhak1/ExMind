import 'dart:math' as math;

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_color_utilities/material_color_utilities.dart';
import 'package:material_ui/material_ui.dart';

const seeds = [
  0x2563eb,
  0x000000,
  0xffffff,
  0xffff00,
  0x808080,
  0x0f766e,
  0x7c3aed,
  0xdc2626,
  0xd97706,
  0x059669,
  0xec4899,
  0x06b6d4,
  0xf97316,
  0x84cc16,
  0x6366f1,
  0x14b8a6,
  0xf43f5e,
  0x1e293b,
  0xf8fafc,
  0x3b82f6,
  0xa855f7,
];
const pairs = [
  ('onSurface', 'surface'),
  ('onSurfaceVariant', 'surface'),
  ('inverseOnSurface', 'inverseSurface'),
  ('primary', 'surface'),
  ('onPrimary', 'primary'),
  ('onPrimaryContainer', 'primaryContainer'),
  ('onSecondary', 'secondary'),
  ('onSecondaryContainer', 'secondaryContainer'),
  ('onTertiary', 'tertiary'),
  ('onTertiaryContainer', 'tertiaryContainer'),
  ('info', 'surface'),
  ('onInfo', 'info'),
  ('onInfoContainer', 'infoContainer'),
  ('success', 'surface'),
  ('onSuccess', 'success'),
  ('onSuccessContainer', 'successContainer'),
  ('warning', 'surface'),
  ('onWarning', 'warning'),
  ('onWarningContainer', 'warningContainer'),
  ('danger', 'surface'),
  ('onDanger', 'danger'),
  ('onDangerContainer', 'dangerContainer'),
];

void main() {
  final engine = AetherPaletteEngine();
  final counts = <String, int>{};
  var total = 0, unresolved = 0;
  tearDownAll(() {
    debugPrint(
      'Matrix: $total palettes, ${total * pairs.length} pairs, fixed-background failures $counts, unresolved $unresolved',
    );
  });
  for (final rgb in seeds) {
    final seed = Color(rgb | 0xff000000);
    for (final mode in Brightness.values) {
      final dark = mode == Brightness.dark;
      for (final c in [0.0, .5, 1.0]) {
        for (final variant in DynamicSchemeVariant.values) {
          test('${rgb.toRadixString(16)} ${mode.name} $c ${variant.name}', () {
            final p = engine.generate(
              seedColor: seed,
              brightness: mode,
              contrastLevel: c,
              variant: variant,
            );
            final roles = p.roles;
            total++;
            expect(roles.length, 49);
            expect(
              [p.error, p.onError, p.errorContainer, p.onErrorContainer],
              [p.danger, p.onDanger, p.dangerContainer, p.onDangerContainer],
            );
            final surface = [
              p.surfaceContainerLowest,
              p.surfaceContainerLow,
              p.surfaceContainer,
              p.surfaceContainerHigh,
              p.surfaceContainerHighest,
            ];
            final tones = dark ? [4, 11, 15, 20, 26] : [100, 96, 94, 92, 90];
            for (var i = 0; i < 5; i++) {
              expect(
                Hct.fromInt(surface[i].toARGB32()).tone,
                closeTo(tones[i], .3),
              );
            }
            for (final d in p.diagnostics) {
              counts.update(d.pair, (v) => v + 1, ifAbsent: () => 1);
              expect(d.maximum, lessThan(d.target));
              expect(d.achieved, greaterThanOrEqualTo(d.target));
            }
            final min = 4.5 + 2.5 * c;
            for (final (fg, bg) in pairs) {
              final a = roles[fg]!.computeLuminance(),
                  b = roles[bg]!.computeLuminance();
              final ratio = (math.max(a, b) + .05) / (math.min(a, b) + .05);
              final target = fg == 'onSurface' ? 7 + 3 * c : min;
              if (ratio < target) unresolved++;
              expect(ratio, greaterThanOrEqualTo(target), reason: '$fg/$bg');
            }
            final m = ColorScheme.fromSeed(
              seedColor: seed,
              brightness: mode,
              dynamicSchemeVariant: variant,
              contrastLevel: c,
            );
            expect(p.surface, m.surface);
            expect(p.outline, m.outline);
            expect(
              p.danger,
              AetherColorMath.ensureContrast(m.error, m.surface, min),
            );
            for (final (name, original, corrected) in [
              ('primary', m.primaryContainer, p.primaryContainer),
              ('secondary', m.secondaryContainer, p.secondaryContainer),
              ('tertiary', m.tertiaryContainer, p.tertiaryContainer),
              ('danger', m.errorContainer, p.dangerContainer),
            ]) {
              final maxRatio = AetherColorMath.maximumContrast(original);
              if (maxRatio >= min) {
                expect(corrected, original);
              } else {
                final endpoint =
                    AetherColorMath.contrastRatio(Colors.black, original) >
                        AetherColorMath.contrastRatio(Colors.white, original)
                    ? Colors.black
                    : Colors.white;
                expect(
                  corrected,
                  AetherColorMath.ensureContrast(original, endpoint, min),
                );
                final diagnostic = p.diagnostics.singleWhere(
                  (d) => d.pair.endsWith('/${name}Container'),
                );
                expect(diagnostic.maximum, maxRatio);
              }
            }
            expect(
              p.onDangerContainer,
              AetherColorMath.ensureContrast(
                m.onErrorContainer,
                p.dangerContainer,
                min,
              ),
            );
            for (final (source, group) in [
              (0xff0284c7, p.semantic.info),
              (0xff2e7d32, p.semantic.success),
              (0xffd97706, p.semantic.warning),
            ]) {
              final raw = Hct.fromInt(source);
              final origin = variant == DynamicSchemeVariant.monochrome
                  ? Hct.from(raw.hue, raw.chroma * .6, raw.tone)
                  : Hct.fromInt(Blend.harmonize(source, seed.toARGB32()));
              Color tone(double n) =>
                  Color(Hct.from(origin.hue, origin.chroma, n).toInt());
              final base = AetherColorMath.ensureContrast(
                tone(dark ? 80 : 40),
                p.surface,
                min,
              );
              expect(group.base, base);
              expect(
                group.onBase,
                AetherColorMath.ensureContrast(
                  tone(dark ? 20 : 100),
                  base,
                  min,
                ),
              );
              expect(group.container, tone(dark ? 30 - 8 * c : 90 + 4 * c));
              expect(
                group.onContainer,
                AetherColorMath.ensureContrast(
                  tone(dark ? 90 + 6 * c : 10 - 6 * c),
                  group.container,
                  min,
                ),
              );
            }
          });
        }
      }
    }
  }
  test('sRGB and alpha composition', () {
    expect(AetherColorMath.contrastRatio(Colors.black, Colors.white), 21);
    expect(AetherColorMath.contrastRatio(Colors.transparent, Colors.black), 1);
    expect(
      AetherColorMath.contrastRatio(const Color(0x80000000), Colors.white),
      closeTo(4.0041, .001),
    );
    expect(
      AetherColorMath.ensureContrast(Colors.grey, const Color(0xff777777), 7),
      Colors.black,
    );
  });
  test('bounded LRU promotes hits and clamps contrast', () {
    final lru = AetherPaletteEngine(capacity: 2);
    final a = lru.generate(), b = lru.generate(contrastLevel: .5);
    expect(lru.generate(contrastLevel: -1), same(a));
    lru.generate(contrastLevel: 2);
    expect(lru.cacheSize, 2);
    expect(lru.generate(), same(a));
    expect(lru.generate(contrastLevel: .5), isNot(same(b)));
  });
}
