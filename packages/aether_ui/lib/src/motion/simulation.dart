import 'dart:math' as math;

import 'package:flutter/physics.dart';

import 'spring_spec.dart';

typedef AetherSpringSample = ({double position, double velocity});

/// Unit mass. Each sample depends only on absolute seconds since segment start.
final class AetherSpringSimulation extends Simulation {
  AetherSpringSimulation(
    this.spec,
    this.start,
    this.target, [
    this.initialVelocity = 0,
  ]) : super(tolerance: const Tolerance(distance: 1e-4, velocity: 1e-3)) {
    if (!start.isFinite || !target.isFinite || !initialVelocity.isFinite) {
      throw ArgumentError('Non-finite initial state');
    }
  }
  final AetherSpringSpec spec;
  final double start, target, initialVelocity;
  late final double _omega = math.sqrt(spec.stiffness);
  late final double _decay = spec.dampingRatio * _omega;
  late final double _frequency =
      _omega * math.sqrt((1 - spec.dampingRatio * spec.dampingRatio).abs());

  AetherSpringSample sample(double seconds) {
    if (seconds <= 0) return (position: start, velocity: initialVelocity);
    final y = start - target, v = initialVelocity, z = spec.dampingRatio;
    if ((z - 1).abs() < 1e-6) {
      final b = v + _omega * y;
      final e = math.exp(-_omega * seconds);
      return (
        position: target + e * (y + b * seconds),
        velocity: e * (v - _omega * b * seconds),
      );
    }
    if (z < 1) {
      final w = _frequency, b = (v + _decay * y) / w;
      final e = math.exp(-_decay * seconds),
          c = math.cos(w * seconds),
          s = math.sin(w * seconds);
      return (
        position: target + e * (y * c + b * s),
        velocity: e * (v * c - (y * w + _decay * b) * s),
      );
    }
    // Rationalize the slow root to avoid cancellation for large damping.
    final fast = -_decay - _frequency, slow = spec.stiffness / fast;
    final b = (v - slow * y) / (fast - slow);
    final u = (y - b) * math.exp(slow * seconds),
        w = b * math.exp(fast * seconds);
    return (position: target + u + w, velocity: slow * u + fast * w);
  }

  @override
  double x(double time) => sample(time).position;
  @override
  double dx(double time) => sample(time).velocity;
  bool settled(AetherSpringSample state) =>
      (state.position - target).abs() < tolerance.distance &&
      state.velocity.abs() < tolerance.velocity;
  @override
  bool isDone(double time) => settled(sample(time));
}
