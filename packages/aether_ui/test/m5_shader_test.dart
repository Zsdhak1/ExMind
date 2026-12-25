import 'dart:ui' as ui;

import 'package:aether_ui/aether_ui.dart';
import 'package:aether_ui/src/rendering/runtime_shader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final cases = <String, Widget Function(bool)>{
    'elevation_shadow': (f) =>
        AetherElevationShadow(elevation: 4, forceFallback: f),
    'expressive_shape': (f) =>
        AetherExpressiveShape(size: 64, forceFallback: f),
    'linear_progress': (f) =>
        AetherProgressBar(value: .65, wavy: true, forceFallback: f),
    'circular_progress': (f) =>
        AetherBusyIndicator(size: 64, morphing: false, forceFallback: f),
    'dashed_border': (f) => AetherDropZone(dragOver: true, forceFallback: f),
  };
  for (final entry in cases.entries) {
    testWidgets('M5 ${entry.key} program and forced Canvas pixels', (
      tester,
    ) async {
      await tester.runAsync(
        () => RuntimeShader.preload('aether_${entry.key}', prefix: ''),
      );
      final counts = <int>[];
      for (final (force, global) in [
        (false, false),
        (true, false),
        (false, true),
        (false, false),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            home: AetherTheme(
              data: AetherThemeData(reduceMotion: true),
              child: Material(
                child: Center(
                  child: SizedBox(
                    width: 240,
                    height: 160,
                    child: AetherShaderScope(
                      forceFallback: global,
                      child: Center(child: entry.value(force)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final painter = tester
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .map((w) => w.painter)
            .whereType<CustomPainter>()
            .singleWhere(
              (p) =>
                  p is AetherShadowFallbackPainter ||
                  p is AetherShapePainter ||
                  p is AetherLinearProgressPainter ||
                  p is AetherCircularProgressPainter ||
                  p is AetherDashedBorderPainter,
            );
        final usesShader = switch (painter) {
          AetherShadowShaderPainter() => true,
          AetherShapePainter(:final shader) ||
          AetherLinearProgressPainter(:final shader) ||
          AetherCircularProgressPainter(:final shader) ||
          AetherDashedBorderPainter(:final shader) => shader != null,
          _ => false,
        };
        expect(usesShader, !(force || global));
        final size = switch (entry.key) {
          'linear_progress' => const Size(200, 12),
          'dashed_border' => const Size(240, 140),
          _ => const Size.square(64),
        };
        await tester.runAsync(() async {
          final recorder = ui.PictureRecorder();
          painter.paint(Canvas(recorder)..translate(32, 32), size);
          final picture = recorder.endRecording();
          final image = await picture.toImage(
            size.width.toInt() + 64,
            size.height.toInt() + 64,
          );
          final bytes = (await image.toByteData())!.buffer.asUint8List();
          image.dispose();
          picture.dispose();
          final alpha = [for (int i = 3; i < bytes.length; i += 4) bytes[i]];
          expect(alpha.first, 0);
          expect(alpha.where((a) => a > 0 && a < 255).length, greaterThan(10));
          counts.add(alpha.where((a) => a > 40).length);
          expect(counts.last, greaterThan(50));
        });
      }
      expect(counts.first / counts[1], inInclusiveRange(.75, 1.25));
      expect(counts[1], counts[2]);
      expect(counts.first, counts.last);
    });
  }

  test(
    'RuntimeShader.preload evicts failed futures and keys by prefix',
    () async {
      await expectLater(
        RuntimeShader.preload('aether_elevation_shadow', prefix: 'bad/'),
        throwsA(isA<Object>()),
      );
      await RuntimeShader.preload('aether_elevation_shadow', prefix: '');
    },
  );
}
