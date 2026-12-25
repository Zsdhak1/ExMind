import 'dart:math' as math;

import 'package:flutter/foundation.dart';

@immutable
final class AetherSpringSpec {
  const AetherSpringSpec._(this.stiffness, this.dampingRatio);
  factory AetherSpringSpec.withStiffnessAndDampingRatio({
    required double stiffness,
    required double dampingRatio,
  }) {
    if (!stiffness.isFinite || !dampingRatio.isFinite) {
      throw ArgumentError('Spring parameters must be finite');
    }
    return AetherSpringSpec._(
      math.max(1e-6, stiffness),
      math.max(0, dampingRatio),
    );
  }

  /// Duration in seconds.
  factory AetherSpringSpec.withDurationAndBounce({
    required double duration,
    required double bounce,
  }) {
    if (!duration.isFinite || !bounce.isFinite) {
      throw ArgumentError('Spring parameters must be finite');
    }
    final omega = 2 * math.pi / math.max(.001, duration);
    final b = bounce.clamp(-.95, 1.0);
    return AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: omega * omega,
      dampingRatio: b >= 0 ? 1 - b : 1 / (1 + b),
    );
  }
  final double stiffness, dampingRatio;
  static final microSnappy = AetherSpringSpec.withDurationAndBounce(
    duration: 0.22,
    bounce: 0.12,
  );
  static final popoverSnappy = AetherSpringSpec.withDurationAndBounce(
    duration: 0.26,
    bounce: 0.15,
  );
  static final sheetSmooth = AetherSpringSpec.withDurationAndBounce(
    duration: 0.32,
    bounce: 0,
  );
  static final dialogEnter = AetherSpringSpec.withDurationAndBounce(
    duration: 0.24,
    bounce: 0.1,
  );
}
