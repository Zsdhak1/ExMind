import 'dart:convert';

import 'package:aether_ui/surface_lab.dart';

enum SurfaceSetting {
  pull('随动幅度', 1),
  detent('吸附强度', 1),
  rebound('回弹强度', 1),
  rise('抬升高度', 32, step: .5),
  thickness('实体厚度', 3, step: .05),
  gap('静止间距', 6, step: .25),
  parallax('光影随动幅度', 1),
  direction('光源方向', 1, min: -1),
  intensity('光照强度', 1),
  edge('边缘高光', 1),
  recess('内凹深度', 6, step: .25),
  opacity('阴影浓度', 1),
  distance('阴影距离', 8, step: .25),
  blur('阴影柔和度', 16, step: .5),
  lift('动态投影增量', 4, step: .05);

  const SurfaceSetting(this.label, this.max, {this.min = 0, this.step = .01});
  final String label;
  final double min, max, step;
  bool get percent => max == 1;
  int get divisions => ((max - min) / step).round();
}

typedef _Values = Map<SurfaceSetting, double>;

_Values _profile(AetherSurfacePreset preset) {
  final profile = AetherSurfaceLab.profileOf(preset);
  final d = profile.depth!;
  final l = profile.lighting;
  return {
    SurfaceSetting.pull: d.pull,
    SurfaceSetting.detent: d.detent,
    SurfaceSetting.rebound: d.rebound,
    SurfaceSetting.rise: d.rise,
    SurfaceSetting.thickness: d.thickness,
    SurfaceSetting.gap: d.gap,
    SurfaceSetting.parallax: l.parallax,
    SurfaceSetting.direction: l.direction,
    SurfaceSetting.intensity: l.intensity,
    SurfaceSetting.edge: l.edge,
    SurfaceSetting.recess: l.recess,
    SurfaceSetting.opacity: l.opacity,
    SurfaceSetting.distance: l.distance,
    SurfaceSetting.blur: l.blur,
    SurfaceSetting.lift: l.lift,
  };
}

/// Switching to a preset keeps the last custom values available.
class SurfaceTuning {
  static const key = 'exmind.appearance.surfaceTuning.v1';
  static final _profiles = {
    for (final p in AetherSurfacePreset.values) p: _profile(p),
  };
  static final defaults = SurfaceTuning._(
    AetherSurfacePreset.subtle,
    null,
    false,
  );
  SurfaceTuning._(this.preset, this._custom, this.shadowOnly);
  final AetherSurfacePreset? preset;
  final _Values? _custom;
  final bool shadowOnly;
  _Values get _values => _profiles[preset] ?? _custom!;
  double operator [](SurfaceSetting setting) => _values[setting]!;

  SurfaceTuning select(AetherSurfacePreset? value) => SurfaceTuning._(
    value,
    _custom ?? (value == null ? _values : null),
    shadowOnly,
  );
  SurfaceTuning withShadowOnly(bool value) =>
      SurfaceTuning._(preset, _custom, value);
  SurfaceTuning change(SurfaceSetting setting, double value) => SurfaceTuning._(
    null,
    {..._values, setting: _bounded(setting, value)},
    shadowOnly,
  );

  static double _bounded(SurfaceSetting setting, double value) => value.isFinite
      ? value.clamp(setting.min, setting.max)
      : defaults[setting];

  String encode() => jsonEncode({
    'preset': preset?.name ?? 'custom',
    'shadowOnly': shadowOnly,
    if (_custom != null)
      'custom': {for (final e in _custom.entries) e.key.name: e.value},
  });

  static SurfaceTuning decode(Object? raw) {
    if (raw is! String) return defaults;
    try {
      final data = jsonDecode(raw);
      if (data is! Map) return defaults;
      final saved = data['custom'];
      final custom = saved is Map
          ? {
              for (final s in SurfaceSetting.values)
                s: saved[s.name] is num
                    ? _bounded(s, (saved[s.name] as num).toDouble())
                    : defaults[s],
            }
          : null;
      final preset = data['preset'] == 'custom' && custom != null
          ? null
          : AetherSurfacePreset.values.firstWhere(
              (p) => p.name == data['preset'],
              orElse: () => AetherSurfacePreset.subtle,
            );
      return SurfaceTuning._(preset, custom, data['shadowOnly'] == true);
    } on FormatException {
      return defaults;
    }
  }

  // AUI uses its depth object for both the solid and tactile feedback.
  bool usesDepth(bool tactile) => tactile || !shadowOnly;
  late final depth = AetherDepth(
    thickness: this[SurfaceSetting.thickness],
    gap: this[SurfaceSetting.gap],
    rise: this[SurfaceSetting.rise],
    pull: this[SurfaceSetting.pull],
    detent: this[SurfaceSetting.detent],
    rebound: this[SurfaceSetting.rebound],
  );
  late final AetherLighting lighting = (
    direction: this[SurfaceSetting.direction],
    intensity: this[SurfaceSetting.intensity],
    edge: this[SurfaceSetting.edge],
    recess: this[SurfaceSetting.recess],
    opacity: this[SurfaceSetting.opacity],
    distance: this[SurfaceSetting.distance],
    blur: this[SurfaceSetting.blur],
    lift: this[SurfaceSetting.lift],
    parallax: this[SurfaceSetting.parallax],
  );
}
