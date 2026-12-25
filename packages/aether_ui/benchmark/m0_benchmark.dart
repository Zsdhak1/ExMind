import 'dart:convert';
import 'dart:io';

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// CPU-only. Run independently so test suite concurrency does not skew timings.
void main() {
  test('M0 kernel baseline', () {
    final engine = AetherPaletteEngine();
    final sim = AetherSpringSimulation(AetherSpringSpec.microSnappy, 0, 1);
    var checksum = 0.0;
    final results = <String, Object>{
      'os': Platform.operatingSystem,
      'dart': Platform.version.split(' ').first,
    };
    void measure(String name, int count, double Function(int) operation) {
      final times = <double>[];
      for (var repeat = 0; repeat < 6; repeat++) {
        final clock = Stopwatch()..start();
        for (var i = 0; i < count; i++) {
          checksum += operation(i);
        }
        clock.stop();
        if (repeat > 0) {
          times.add(clock.elapsedTicks * 1e6 / (clock.frequency * count));
        }
      }
      times.sort();
      results[name] = {
        'count': count,
        'median_us': times[2],
        'min_us': times.first,
        'max_us': times.last,
      };
    }

    measure(
      'palette_miss',
      180,
      (i) => engine
          .generate(
            seedColor: Color(0xff000000 + i * 92789),
            variant: DynamicSchemeVariant.values[i % 9],
          )
          .primary
          .r,
    );
    engine.generate();
    measure('palette_hit', 100000, (i) => engine.generate().primary.r);
    measure('spring_sample', 500000, (i) {
      final state = sim.sample((i % 500) / 1000);
      return state.position + state.velocity;
    });
    expect(checksum, isPositive);
    expect(engine.cacheSize, engine.capacity);
    debugPrint(jsonEncode(results));
  });
}
