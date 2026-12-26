import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const size = Size(96, 72);
const ink = Color(0xff4e90ea);
const corners = BorderRadius.only(
  topLeft: Radius.circular(24),
  bottomRight: Radius.circular(14),
);

Future<Uint8List> raster(CustomPainter painter) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..translate(20, 20);
  painter.paint(canvas, size);
  final picture = recorder.endRecording();
  final image = await picture.toImage(136, 112);
  final bytes = await image.toByteData();
  image.dispose();
  picture.dispose();
  return bytes!.buffer.asUint8List();
}

int alpha(Uint8List bytes, int x, int y) =>
    bytes[4 * ((20 + y) * 136 + x + 20) + 3];

Widget tree(Widget child, {bool reduce = false, bool pause = true}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: AetherTheme(
        data: AetherThemeData(
          reduceMotion: reduce,
          pauseAnimationsWhenHidden: pause,
        ),
        child: Center(child: child),
      ),
    );

void main() {
  testWidgets('gesture hit testing follows the rotated clover contour', (
    tester,
  ) async {
    var hits = 0;
    Future<void> show(double angle) => tester.pumpWidget(
      tree(
        GestureDetector(
          onTap: () => hits++,
          child: AetherExpressiveShape(
            shape: AetherShapeType.clover,
            size: 100,
            rotation: angle,
          ),
        ),
      ),
    );
    await show(0);
    final center = tester.getCenter(find.byType(AetherExpressiveShape));
    await tester.tapAt(center + const Offset(40, 0));
    expect(hits, 0);
    await show(45);
    await tester.tapAt(center + const Offset(40, 0));
    expect(hits, 1);
  });
  testWidgets('retained shape stops under Offstage and transparent ancestors', (
    tester,
  ) async {
    final key = GlobalKey<AetherExpressiveShapeState>();
    final shape = AetherExpressiveShape(key: key, spinning: true);
    Future<void> show({bool hidden = false, double opacity = 1}) =>
        tester.pumpWidget(
          tree(
            Offstage(
              offstage: hidden,
              child: Opacity(opacity: opacity, child: shape),
            ),
          ),
        );
    await show();
    expect(key.currentState!.isTicking, isTrue);
    await show(hidden: true);
    expect(key.currentState!.isTicking, isFalse);
    await show();
    expect(key.currentState!.isTicking, isTrue);
    await show(opacity: 0);
    expect(key.currentState!.isTicking, isFalse);
    await show();
    expect(key.currentState!.isTicking, isTrue);
  });

  testWidgets(
    'automatic software fallback, zero elevation and asymmetric overrides',
    (tester) async {
      for (var i = 0; i <= 4; i++) {
        await tester.pumpWidget(
          tree(
            SizedBox.fromSize(
              size: size,
              child: AetherElevationShadow(
                elevation: i,
                borderRadius: corners,
                spread: 4,
                blur: 6,
                offset: const Offset(3, 7),
                forceFallback: i.isOdd,
              ),
            ),
          ),
        );
        final painter = tester
            .widget<CustomPaint>(find.byType(CustomPaint))
            .painter;
        if (i == 0) {
          expect(painter, isNull);
          continue;
        }
        expect(painter.runtimeType, AetherShadowFallbackPainter);
        final p = painter! as AetherShadowFallbackPainter;
        expect(p.radius, corners);
        expect(p.keyShadow.spreadRadius, 4);
        expect(p.keyShadow.blurRadius, 6);
        expect(p.keyShadow.offset, const Offset(3, 7));
        expect(p.ambientShadow.offset, const Offset(0, 1));
        expect(p.ambientShadow.spreadRadius, 0);
      }
    },
  );

  testWidgets(
    'compiled dual shadow and Gaussian fallback produce matching falloff',
    (tester) async {
      await tester.runAsync(() async {
        final shader = (await ui.FragmentProgram.fromAsset(
          'shaders/aether_elevation_shadow.frag',
        )).fragmentShader();
        try {
          for (final brightness in Brightness.values) {
            for (var i = 1; i <= 4; i++) {
              final s = AetherElevationTokens(brightness).shadows(i);
              final cpu = await raster(
                AetherShadowFallbackPainter(s.first, s.last, corners),
              );
              final effect = await raster(
                AetherShadowShaderPainter(shader, s.first, s.last, corners),
              );
              for (final bytes in [cpu, effect]) {
                expect(alpha(bytes, 48, 36), greaterThan(22));
                expect(alpha(bytes, 48, 75), greaterThan(alpha(bytes, 48, -4)));
                expect(alpha(bytes, 0, 0), lessThan(alpha(bytes, 94, 1)));
              }
              for (final y in [20, 36, 70, 75]) {
                expect(alpha(effect, 48, y), closeTo(alpha(cpu, 48, y), 7));
              }
            }
          }
        } finally {
          shader.dispose();
        }
      });
    },
  );

  test('eight reference equations, amplitude, overshoot and rotated elliptical containment', () {
    expect(AetherShapeType.values.length, 8);
    for (var i = 0; i < 144; i++) {
      final a = i * math.pi / 72;
      final ref = [
        .94,
        .92 /
            math.pow(
              math.pow(math.cos(a).abs(), 4.2) +
                  math.pow(math.sin(a).abs(), 4.2),
              1 / 4.2,
            ),
        .87 + .11 * math.cos(4 * (a - math.pi / 4)),
        .91 + .085 * math.cos(7 * a),
        .915 + .075 * math.cos(9 * a),
        .93 + .06 * math.cos(12 * a),
        .80 + .19 * math.cos(4 * (a - math.pi / 4)),
        .86 + .13 * math.cos(8 * a),
      ];
      for (final type in AetherShapeType.values) {
        final g = AetherShapeGeometry(
          type.contour,
          amplitude: 1.15,
          rotation: 37,
        );
        final r = .90 + (ref[type.index] - .90) * 1.15;
        expect(g.radiusAt(a), closeTo(r, 1e-10));
        Offset point(double d) => Offset(
          48 + 48 * d * math.cos(a + 37 * math.pi / 180),
          36 + 36 * d * math.sin(a + 37 * math.pi / 180),
        );
        expect(g.containsPoint(point(r - .0001), size), isTrue);
        expect(g.containsPoint(point(r + .0001), size), isFalse);
        expect(g.containsPoint(Offset.zero, Size.zero), isFalse);
      }
    }
    expect(
      AetherShapeType.circle.contour
          .blend(AetherShapeType.clover.contour, 1.5)
          .radiusAt(0),
      closeTo(.94 + (.61 - .94) * 1.18, 1e-10),
    );
  });

  testWidgets(
    'all shape shaders and paths match analytical interiors, including stroke, glow and rotation',
    (tester) async {
      await tester.runAsync(() async {
        final shader = (await ui.FragmentProgram.fromAsset(
          'shaders/aether_expressive_shape.frag',
        )).fragmentShader();
        try {
          for (final type in AetherShapeType.values) {
            final geometry = AetherShapeGeometry(type.contour, rotation: 17);
            for (final effect in [null, shader]) {
              final bytes = await raster(
                AetherShapePainter(
                  geometry: () => geometry,
                  fill: ink,
                  shader: effect,
                ),
              );
              for (var i = 0; i < 32; i++) {
                final a = i * math.pi / 16;
                final r = geometry.radiusAt(a - geometry.radians);
                int sample(double d) => alpha(
                  bytes,
                  (48 + 48 * d * math.cos(a)).floor(),
                  (36 + 36 * d * math.sin(a)).floor(),
                );
                expect(sample(r - .07), greaterThan(220), reason: type.name);
                expect(sample(r + .07), lessThan(35), reason: type.name);
              }
              final styled = await raster(
                AetherShapePainter(
                  geometry: () => geometry,
                  fill: ink,
                  shader: effect,
                  stroke: const Color(0xffffffff),
                  strokeWidth: 2,
                  glow: ink,
                  glowRadius: 18,
                  highlight: 1,
                ),
              );
              expect(alpha(styled, 48, 36), 255);
              expect(styled, isNot(equals(bytes)));
            }
          }
        } finally {
          shader.dispose();
        }
      });
    },
  );

  testWidgets(
    'rapid morph snapshots every intermediate blend without threshold jumps',
    (tester) async {
      final key = GlobalKey<AetherExpressiveShapeState>();
      Future<void> show(AetherShapeType type, {bool reduce = false}) =>
          tester.pumpWidget(
            tree(
              AetherExpressiveShape(key: key, shape: type, forceFallback: true),
              reduce: reduce,
            ),
          );
      await show(AetherShapeType.circle);
      final state = key.currentState!;
      await show(AetherShapeType.clover);
      for (final type in AetherShapeType.values) {
        await tester.pump(Duration(milliseconds: type.index.isEven ? 36 : 83));
        expect(state.morphProgress, inExclusiveRange(0, 1));
        final before = state.geometry;
        await show(type);
        for (var i = 0; i < 144; i++) {
          expect(
            state.geometry.radiusAt(i * .043),
            closeTo(before.radiusAt(i * .043), 1e-12),
          );
        }
      }
      await tester.pump(const Duration(milliseconds: 182));
      expect(state.morphProgress, inExclusiveRange(1, 1.18));
      await show(AetherShapeType.cookie12, reduce: true);
      expect(state.geometry.contour, AetherShapeType.cookie12.contour);
      expect(state.containsPoint(const Offset(48, 36), size), isTrue);
      expect(AetherMotionScheduler.shared.activeCount, 0);
    },
  );

  testWidgets(
    '64 dp prewarm, scroll pause, smooth resume, TickerMode and lifecycle',
    (tester) async {
      final key = GlobalKey<AetherExpressiveShapeState>();
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      Future<void> show({
        bool enabled = true,
        bool pause = true,
        bool reduce = false,
      }) => tester.pumpWidget(
        tree(
          TickerMode(
            enabled: enabled,
            child: SizedBox(
              width: 200,
              height: 120,
              child: SingleChildScrollView(
                controller: scroll,
                child: Column(
                  children: [
                    const SizedBox(height: 200),
                    AetherExpressiveShape(
                      key: key,
                      spinning: true,
                      pulse: true,
                    ),
                    const SizedBox(height: 500),
                  ],
                ),
              ),
            ),
          ),
          pause: pause,
          reduce: reduce,
        ),
      );
      await show();
      final state = key.currentState!;
      expect(state.isTicking, isFalse);
      scroll.jumpTo(17);
      await tester.pump();
      expect(state.isTicking, isTrue);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(state.geometry.rotation, greaterThan(0));
      scroll.jumpTo(400);
      await tester.pump();
      expect(state.isTicking, isFalse);
      final angle = state.geometry.rotation;
      await tester.pump(const Duration(seconds: 5));
      expect(state.geometry.rotation, angle);
      scroll.jumpTo(180);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(state.geometry.rotation - angle, lessThan(1));
      await show(enabled: false);
      expect(state.isTicking, isFalse);
      await show();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      expect(state.isTicking, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(state.isTicking, isTrue);
      scroll.jumpTo(400);
      await show(pause: false);
      expect(state.isTicking, isTrue);
      await show(pause: false, reduce: true);
      expect(state.isTicking, isFalse);
    },
  );

  testWidgets(
    'lowOverhead HUD theme disables shaders, spinning, dynamic lift, and magnetic hover',
    (tester) async {
      final shapeKey = GlobalKey<AetherExpressiveShapeState>();
      final mag = AetherMagneticController();
      addTearDown(mag.dispose);
      var seg = 0;

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: AetherTheme(
            data: AetherThemeData.hud(),
            child: Column(
              children: [
                const SizedBox(
                  width: 80,
                  height: 40,
                  child: AetherElevationShadow(elevation: 2),
                ),
                AetherExpressiveShape(key: shapeKey, spinning: true),
                StatefulBuilder(
                  builder: (_, setState) => AetherSegmentedControl<int>(
                    segments: const [
                      AetherSegment(value: 0, label: 'A'),
                      AetherSegment(value: 1, label: 'B'),
                    ],
                    value: seg,
                    onChanged: (v) => setState(() => seg = v),
                  ),
                ),
                AetherThemeScope(
                  reduceMotion: false,
                  performance: AetherPerformanceProfile.lowOverhead,
                  child: AetherMagneticRegion(
                    controller: mag,
                    child: const SizedBox(width: 100, height: 40),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      final shadowPainter = tester
          .widget<CustomPaint>(
            find.descendant(
              of: find.byType(AetherElevationShadow),
              matching: find.byType(CustomPaint),
            ),
          )
          .painter;
      expect(shadowPainter.runtimeType, AetherShadowFallbackPainter);
      expect(shapeKey.currentState!.isTicking, isFalse);

      final segmented = tester.widget<AetherSegmentedControl<int>>(
        find.byType(AetherSegmentedControl<int>),
      );
      expect(segmented.dynamicLift, isNull);

      final magRect = tester.getRect(find.byType(AetherMagneticRegion));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: magRect.topLeft);
      await mouse.moveTo(magRect.bottomRight - const Offset(4, 4));
      await tester.pump(const Duration(milliseconds: 200));
      expect(mag.offset, Offset.zero);
      await mouse.removePointer();
    },
  );
}
