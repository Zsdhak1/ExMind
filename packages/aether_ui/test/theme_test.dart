import 'package:aether_ui/aether_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget capture(void Function(AetherThemeData) read) => Builder(
  builder: (context) {
    read(AetherTheme.of(context));
    return const SizedBox.shrink();
  },
);

void main() {
  test('Material bridge survives layout and input-only changes', () {
    final data = AetherThemeData();
    final theme = data.toThemeData();
    expect(
      data
          .copyWith(
            layout: const AetherLayoutMetrics(width: 1280),
            modality: AetherInputModality.pen,
          )
          .toThemeData(),
      same(theme),
    );
    expect(data.copyWith(reduceMotion: true).toThemeData(), isNot(same(theme)));
    expect(
      data.copyWith(density: AetherDensity.compact).toThemeData(),
      isNot(same(theme)),
    );
  });
  testWidgets('nested overrides, object reuse and reset', (tester) async {
    final root = AetherThemeData(variant: DynamicSchemeVariant.fidelity);
    late AetherThemeData effectiveRoot, outer, inner, leaf;
    Widget tree(bool override) => AetherTheme(
      data: root,
      child: Builder(
        builder: (context) {
          effectiveRoot = AetherTheme.of(context);
          return AetherThemeScope(
            density: override ? AetherDensity.compact : null,
            child: Builder(
              builder: (context) {
                outer = AetherTheme.of(context);
                return AetherThemeScope(
                  colorMode: override ? AetherColorMode.light : null,
                  accentSeed: override ? Colors.red : null,
                  contrastLevel: override ? 0.5 : null,
                  child: Builder(
                    builder: (context) {
                      inner = AetherTheme.of(context);
                      return AetherThemeScope(
                        child: capture((data) => leaf = data),
                      );
                    },
                  ),
                );
              },
            ),
          );
        },
      ),
    );
    await tester.pumpWidget(tree(true));
    expect(outer.colors, same(root.colors));
    expect(outer.density, AetherDensity.compact);
    expect(inner.metrics, same(outer.metrics));
    expect(inner.typography, same(root.typography));
    expect(inner.motion, same(root.motion));
    expect(inner.variant, root.variant);
    expect(inner.brightness, Brightness.light);
    expect(inner.seedColor, Colors.red);
    expect(inner.contrastLevel, .5);
    expect(inner.colors, isNot(same(root.colors)));
    expect(leaf, same(inner));
    await tester.pumpWidget(tree(false));
    expect(leaf, same(effectiveRoot));
    expect(leaf.colors, same(root.colors));
    expect(leaf.metrics, same(root.metrics));
  });

  testWidgets('metrics update does not rebuild colors subscriber', (
    tester,
  ) async {
    var colors = 0, metrics = 0;
    final child = Row(
      textDirection: TextDirection.ltr,
      children: [
        Builder(
          builder: (context) {
            AetherTheme.colorsOf(context);
            colors++;
            return const SizedBox.shrink();
          },
        ),
        Builder(
          builder: (context) {
            AetherTheme.metricsOf(context);
            metrics++;
            return const SizedBox.shrink();
          },
        ),
      ],
    );
    Widget tree(AetherThemeData data) => AetherTheme(
      data: data,
      child: AetherThemeScope(child: child),
    );
    final data = AetherThemeData();
    await tester.pumpWidget(tree(data));
    await tester.pumpWidget(tree(data.copyWith(density: AetherDensity.touch)));
    expect((colors, metrics), (1, 2));
    await tester.pumpWidget(
      tree(
        data.copyWith(density: AetherDensity.touch, seedColor: Colors.green),
      ),
    );
    expect((colors, metrics), (2, 2));
    await tester.pumpWidget(
      tree(
        data.copyWith(
          density: AetherDensity.touch,
          seedColor: Colors.green,
          modality: AetherInputModality.touch,
        ),
      ),
    );
    expect((colors, metrics), (2, 2));
  });

  testWidgets('explicit system follows platform inside fixed parent', (
    tester,
  ) async {
    late AetherThemeData resolved;
    final child = AetherTheme(
      data: AetherThemeData(),
      child: AetherThemeScope(
        colorMode: AetherColorMode.system,
        child: capture((data) => resolved = data),
      ),
    );
    for (final mode in [Brightness.light, Brightness.dark]) {
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(
            platformBrightness: mode,
            size: const Size(900, 600),
            devicePixelRatio: 1.5,
            disableAnimations: true,
          ),
          child: child,
        ),
      );
      expect(resolved.brightness, mode);
      expect(resolved.motion.reduceMotion, isTrue);
      expect(resolved.layout.sizeClass, AetherWindowSizeClass.expanded);
      expect(resolved.layout.hairline, closeTo(4 / 3, .001));
    }
  });

  testWidgets('Material boundary has effective extensions and typography', (
    tester,
  ) async {
    await tester.pumpWidget(
      AetherTheme(
        data: AetherThemeData(),
        child: AetherThemeScope(
          accentSeed: Colors.red,
          density: AetherDensity.touch,
          child: Builder(
            builder: (context) {
              final m = Theme.of(context), a = AetherTheme.of(context);
              expect(m.useMaterial3, isTrue);
              expect(m.colorScheme, a.colors.scheme);
              expect(m.textTheme.labelLarge!.fontSize, 13.5);
              expect(m.extension<AetherMetrics>(), same(a.metrics));
              expect(
                m.extension<AetherSemanticColors>(),
                same(a.colors.semantic),
              );
              expect(m.extension<AetherMotionTokens>(), same(a.motion));
              expect(m.extension<AetherElevationTokens>(), same(a.elevation));
              expect(m.extension<AetherShapeTokens>(), same(a.shapes));
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
  });

  testWidgets(
    'AetherTheme.maybeOf returns null outside theme and data inside',
    (tester) async {
      AetherThemeData? outside;
      AetherThemeData? inside;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Builder(
            builder: (ctx) {
              outside = AetherTheme.maybeOf(ctx);
              return AetherTheme(
                data: AetherThemeData(brightness: Brightness.light),
                child: Builder(
                  builder: (inner) {
                    inside = AetherTheme.maybeOf(inner);
                    return const SizedBox.shrink();
                  },
                ),
              );
            },
          ),
        ),
      );
      expect(outside, isNull);
      expect(inside?.brightness, Brightness.light);
    },
  );

  testWidgets('HUD preset and scoped performance overrides', (tester) async {
    final hud = AetherThemeData.hud();
    expect(hud.brightness, Brightness.dark);
    expect(hud.density, AetherDensity.compact);
    expect(hud.motion.reduceMotion, isTrue);
    expect(hud.accessibility.reduceTransparency, isTrue);
    expect(hud.performance, AetherPerformanceProfile.lowOverhead);
    expect(hud.performance.isLowOverhead, isTrue);
    expect(hud.performance.forceShaderFallback, isTrue);
    expect(hud.performance.dynamicLiftEnabled, isFalse);
    expect(hud.performance.decorativeMotionEnabled, isFalse);

    final std = AetherThemeData();
    expect(
      std
          .copyWith(performance: AetherPerformanceProfile.lowOverhead)
          .toThemeData(),
      same(std.toThemeData()),
    );

    var colorsBuilds = 0, perfBuilds = 0;
    late AetherPerformanceProfile scopedPerf;
    late bool scopedReduceMotion, scopedReduceTransparency;
    final subscribers = Row(
      textDirection: TextDirection.ltr,
      children: [
        Builder(
          builder: (ctx) {
            AetherTheme.colorsOf(ctx);
            colorsBuilds++;
            return const SizedBox.shrink();
          },
        ),
        Builder(
          builder: (ctx) {
            AetherTheme.performanceOf(ctx);
            perfBuilds++;
            return const SizedBox.shrink();
          },
        ),
      ],
    );
    Widget buildTree(
      AetherPerformanceProfile rootPerf, {
      bool override = false,
    }) => AetherTheme(
      data: AetherThemeData(performance: rootPerf),
      child: Row(
        textDirection: TextDirection.ltr,
        children: [
          subscribers,
          AetherThemeScope(
            performance: override ? AetherPerformanceProfile.lowOverhead : null,
            reduceMotion: override ? true : null,
            reduceTransparency: override ? true : null,
            child: Builder(
              builder: (ctx) {
                scopedPerf = AetherTheme.performanceOf(ctx);
                scopedReduceMotion = AetherTheme.motionOf(ctx).reduceMotion;
                scopedReduceTransparency = AetherTheme.accessibilityOf(ctx)
                    .reduceTransparency;
                return const SizedBox.shrink();
              },
            ),
          ),
        ],
      ),
    );

    await tester.pumpWidget(buildTree(AetherPerformanceProfile.standard));
    expect((colorsBuilds, perfBuilds), (1, 1));
    expect(scopedPerf, AetherPerformanceProfile.standard);
    expect(scopedReduceMotion, isFalse);
    expect(scopedReduceTransparency, isFalse);

    await tester.pumpWidget(buildTree(AetherPerformanceProfile.lowOverhead));
    expect((colorsBuilds, perfBuilds), (1, 2));
    expect(scopedPerf, AetherPerformanceProfile.lowOverhead);

    await tester.pumpWidget(
      buildTree(AetherPerformanceProfile.standard, override: true),
    );
    expect(scopedPerf, AetherPerformanceProfile.lowOverhead);
    expect(scopedReduceMotion, isTrue);
    expect(scopedReduceTransparency, isTrue);

    await tester.pumpWidget(buildTree(AetherPerformanceProfile.standard));
    expect(scopedPerf, AetherPerformanceProfile.standard);
    expect(scopedReduceMotion, isFalse);
    expect(scopedReduceTransparency, isFalse);
  });
}
