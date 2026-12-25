import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

double measure(int iterations, void Function(int) run) {
  final times = <double>[];
  for (var batch = 0; batch < 8; batch++) {
    final watch = Stopwatch()..start();
    for (var i = 0; i < iterations; i++) {
      run(i);
    }
    watch.stop();
    if (batch > 0) {
      times.add(watch.elapsedTicks * 1e6 / watch.frequency / iterations);
    }
  }
  times.sort();
  return times[3];
}

void main() {
  testWidgets('M5 Windows baseline: latency, virtualization and idle work', (
    tester,
  ) async {
    final sim = AetherSpringSimulation(AetherMotionTokens.microSnappy, 0, 1);
    double sum = 0;
    final latency = measure(
      500000,
      (i) => sum += sim.sample((i % 500) / 1000).position,
    );
    expect(sum, greaterThan(0));
    // Use a fresh preallocated cache per miss so clearing is outside the timer.
    final cold = List.generate(80, (_) => AetherPaletteEngine());
    int cache = 0;
    final miss = measure(10, (_) => cold[cache++].generate());
    final engine = AetherPaletteEngine();
    final palette = engine.generate();
    AetherColorPalette? last;
    final hit = measure(10000, (_) => last = engine.generate());
    expect(last, same(palette));
    final deltas = <String, double>{};
    for (final hz in [60, 90, 120, 144, 165, 240]) {
      final spring = AetherSpringController(spec: sim.spec)..animateTo(1);
      var now = 0;
      double delta = 0;
      for (final target in [50000, 100000, 160000, 220000, 320000]) {
        while (now < target) {
          final dt = math.min(target - now, (1e6 / hz).round());
          await tester.pump(Duration(microseconds: dt));
          now += dt;
        }
        delta = math.max(delta, (spring.value - sim.x(now / 1e6)).abs());
      }
      spring.dispose();
      expect(delta, lessThan(1e-4));
      deltas['$hz'] = delta;
    }
    final rows = AetherSortFilterModel<int>(
      rows: List.generate(100000, (i) => i),
      rowId: (i) => i,
      searchText: (i) => '$i',
    );
    addTearDown(rows.dispose);
    Widget host(Widget child) => MaterialApp(
      home: AetherTheme(
        data: AetherThemeData(),
        child: AetherOverlayHost(
          child: Material(
            child: Center(
              child: SizedBox(width: 400, height: 260, child: child),
            ),
          ),
        ),
      ),
    );
    int built = 0;
    await tester.pumpWidget(
      host(
        AetherDataTable<int>(
          model: rows,
          columns: [
            AetherDataColumn(
              id: 'id',
              label: 'ID',
              cell: (i) {
                built++;
                return Text('$i');
              },
            ),
          ],
        ),
      ),
    );
    expect(built, inInclusiveRange(5, 24));
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      host(
        SingleChildScrollView(
          controller: scroll,
          child: const Column(
            children: [
              AetherBusyIndicator(morphing: false),
              AetherProgressBar(),
              AetherSkeleton(),
              SizedBox(height: 900),
            ],
          ),
        ),
      ),
    );
    const frame = Duration(milliseconds: 16);
    await tester.pump(frame);
    await tester.pump(frame);
    final before = tester.binding.transientCallbackCount;
    expect(before, greaterThanOrEqualTo(3));
    scroll.jumpTo(650);
    await tester.pump();
    await tester.pump(frame);
    final after = tester.binding.transientCallbackCount;
    expect(after, 0);
    scroll.jumpTo(0);
    await tester.pump();
    await tester.pump(frame);
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    final hover = AetherHoverIndicatorController();
    addTearDown(hover.dispose);
    var builds = 0;
    final previous = debugOnRebuildDirtyWidget;
    addTearDown(() => debugOnRebuildDirtyWidget = previous);
    debugOnRebuildDirtyWidget = (e, builtOnce) {
      if (e.widget is AetherHoverIndicatorLayer) builds++;
    };
    await tester.pumpWidget(
      AetherTheme(
        data: AetherThemeData(),
        child: AetherHoverIndicatorLayer(controller: hover),
      ),
    );
    hover
      ..pointerEnter()
      ..hover(0, const Rect.fromLTWH(10, 10, 100, 40));
    await tester.pumpAndSettle(frame);
    const end = Rect.fromLTWH(10, 60, 180, 40);
    hover.hover(1, end);
    await tester.pump(frame);
    expect(hover.rect, isNot(end));
    await tester.pumpAndSettle(frame);
    expect(hover.rect, end);
    hover.pointerExit();
    await tester.pumpAndSettle(frame);
    expect(hover.opacity, 0);
    expect(builds, 1);
    final report = const JsonEncoder.withIndent('  ').convert({
      'os': Platform.operatingSystem,
      'dart': Platform.version.split(' ').first,
      'mode': 'flutter test / JIT / offscreen',
      'medianBatches': 7,
      'stepsPerBatch': 500000,
      'springMedianUsPerStep': latency,
      'springMedianUsPerBatch': latency * 500000,
      'maxPositionDeltaByHz': deltas,
      'paletteMissUs': miss,
      'paletteHitUs': hit,
      'rows': rows.length,
      'viewportDp': [400, 260],
      'visibleRowBuildCount': built,
      'tickerMetric': 'transientCallbackCount in isolated animation scene',
      'activeTickersBeforePause': before,
      'activeTickersAfterPause': after,
      'buildCount': builds,
    });
    debugPrint(report);
    if (Platform.isWindows && const bool.fromEnvironment('M5_BASELINE')) {
      File('../../docs/m5-windows-baseline.json')
          .writeAsStringSync('$report\n');
    }
  });
}
