import 'dart:async';
import 'dart:math' as math;

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter_test/flutter_test.dart';

AetherSpringSpec spec(double ratio) =>
    AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: 100,
      dampingRatio: ratio,
    );
void main() {
  test('SwiftUI presets and clamps', () {
    for (final (spring, duration, bounce) in [
      (AetherMotionTokens.microSnappy, .22, .12),
      (AetherMotionTokens.popoverSnappy, .26, .15),
      (AetherMotionTokens.sheetSmooth, .32, 0.0),
      (AetherMotionTokens.dialogEnter, .24, .1),
    ]) {
      expect(
        spring.stiffness,
        closeTo(math.pow(2 * math.pi / duration, 2), 1e-9),
      );
      expect(spring.dampingRatio, 1 - bounce);
    }
    expect(
      AetherSpringSpec.withDurationAndBounce(
        duration: -1,
        bounce: -2,
      ).dampingRatio,
      closeTo(20, 1e-10),
    );
    expect(
      AetherSpringSpec.withDurationAndBounce(
        duration: 0,
        bounce: 2,
      ).dampingRatio,
      0,
    );
    expect(spec(-1).dampingRatio, 0);
    expect(() => spec(double.nan), throwsArgumentError);
  });
  for (final z in [0.0, .55, .9999995, 1.0, 1.0000005, 1.75]) {
    test('exact position, derivative and equation z=$z', () {
      final sim = AetherSpringSimulation(spec(z), -2, 3, 4);
      expect(sim.x(0), -2);
      expect(sim.dx(0), 4);
      expect(sim.tolerance.distance, 1e-4);
      expect(sim.tolerance.velocity, 1e-3);
      for (final t in [.001, .016, .033, .1, .3, .5, 1.0]) {
        const h = 1e-6;
        final v = (sim.x(t + h) - sim.x(t - h)) / (2 * h);
        final a = (sim.dx(t + h) - sim.dx(t - h)) / (2 * h);
        expect(sim.dx(t), closeTo(v, 1e-6));
        final damping = (z - 1).abs() < 1e-6 ? 1.0 : z;
        expect(a + 20 * damping * v + 100 * (sim.x(t) - 3), closeTo(0, 1e-5));
        if (damping == 1) {
          expect(
            sim.x(t),
            closeTo(3 + (-5 - 46 * t) * math.exp(-10 * t), 1e-10),
          );
        }
      }
      expect(sim.isDone(10), z != 0);
    });
  }
  for (final z in [.45, 1.0, 1.8]) {
    for (final hz in [60, 90, 120, 144, 165, 240, 0]) {
      testWidgets('actual ticker ${hz == 0 ? "stutter" : hz} Hz z=$z', (
        tester,
      ) async {
        final scheduler = AetherMotionScheduler();
        final c =
            AetherSpringController(
                scheduler: scheduler,
                spec: spec(z),
                value: -2,
              )
              ..animateTo(3)
              ..kick(4);
        final reference = AetherSpringSimulation(spec(z), -2, 3, 4);
        var now = 0, frame = 0;
        const gaps = [8000, 177000, 4167, 55000, 31000, 2900];
        for (final checkpoint in [50000, 100000, 220000, 320000, 550000]) {
          while (now < checkpoint) {
            final step = hz == 0
                ? gaps[frame % gaps.length]
                : (1000000 / hz).round();
            final end = math.min(checkpoint, now + step);
            await tester.pump(Duration(microseconds: end - now));
            now = end;
            frame++;
            expect((c.value - reference.x(now / 1e6)).abs(), lessThan(1e-4));
            expect(
              (c.velocity - reference.dx(now / 1e6)).abs(),
              lessThan(1e-3),
            );
          }
        }
        await tester.pump(const Duration(seconds: 6));
        expect(c.value, 3);
        expect(scheduler.activeCount, 0);
        expect(scheduler.isTicking, isFalse);
        c.dispose();
        scheduler.dispose();
      });
    }
  }
  testWidgets(
    'between frames retarget and change dynamics with exact handoff',
    (tester) async {
      final scheduler = AetherMotionScheduler();
      final c = AetherSpringController(scheduler: scheduler, spec: spec(.55))
        ..animateTo(1);
      await tester.pump(const Duration(milliseconds: 50));

      late AetherSpringSimulation next;
      late double x, v, afterSpec;
      final old = AetherSpringSimulation(spec(.55), 0, 1);
      Timer(const Duration(milliseconds: 5), () {
        c.animateTo(-1);
        x = c.value;
        v = c.velocity;
        final velocity = c.velocity;
        c.updateSpec(spec(1.3));
        afterSpec = c.velocity;
        next = AetherSpringSimulation(spec(1.3), c.value, -1, velocity);
      });
      await tester.pump(const Duration(milliseconds: 30));
      expect(x, old.x(.055));
      expect(v, old.dx(.055));
      expect(afterSpec, v);
      expect(c.value, next.x(.025));
      expect(c.velocity, next.dx(.025));
      c.pause();
      expect(scheduler.isTicking, isFalse);
      final paused = c.value;
      await tester.pump(const Duration(seconds: 2));
      expect(c.value, paused);
      c.resume();
      await tester.pump(const Duration(milliseconds: 25));
      expect(c.value, closeTo(next.x(.05), 1e-10));
      c.dispose();
      scheduler.dispose();
    },
  );
  testWidgets(
    'shared reduce motion settles active and paused without a frame',
    (tester) async {
      final s = AetherMotionScheduler();
      final a = AetherSpringController(scheduler: s)..animateTo(2);
      final b = AetherSpringController(scheduler: s)..animateTo(-4);
      expect(s.activeCount, 2);
      await tester.pump(const Duration(milliseconds: 40));
      b.pause();
      expect(s.activeCount, 1);
      s.reduceMotion = true;
      expect((a.value, b.value, a.velocity, b.velocity), (2, -4, 0, 0));
      a.animateTo(5);
      expect(a.value, 5);
      expect(s.activeCount, 0);
      expect(s.isTicking, isFalse);
      s.reduceMotion = false;
      a.kick(8);
      expect(a.velocity, 8);
      expect(a.target, 5);
      a.reduceMotion = true;
      expect(a.velocity, 0);
      expect(s.isTicking, isFalse);
      a.dispose();
      b.dispose();
      s.dispose();
    },
  );
  testWidgets('listeners can remove another active spring', (tester) async {
    final s = AetherMotionScheduler();
    final a = AetherSpringController(scheduler: s)..animateTo(2);
    final b = AetherSpringController(scheduler: s)..animateTo(4);
    a.addListener(b.dispose);
    await tester.pump(const Duration(milliseconds: 16));
    expect(s.activeCount, 1);
    a.dispose();
    expect(s.isTicking, isFalse);
    s.dispose();
  });
}
