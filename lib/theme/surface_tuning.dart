import 'dart:convert';

import 'package:aether_ui/surface_lab.dart';

/// 统一的表面光影风格档位：纯平直接关闭立体光影，其余档位映射官方预设。
enum SurfaceStyle {
  flat('纯平', null),
  subtle('轻柔', AetherSurfacePreset.subtle),
  standard('标准', AetherSurfacePreset.standard),
  expressive('灵动', AetherSurfacePreset.expressive);

  const SurfaceStyle(this.label, this.preset);

  final String label;
  final AetherSurfacePreset? preset;

  bool get lightingEnabled => preset != null;
}

/// 精简后的表面光影配置：仅解析官方 [AetherSurfacePreset] 档位并兼容旧版偏好迁移。
class SurfaceTuning {
  const SurfaceTuning._(this.style);

  static const key = 'exmind.appearance.surfaceStyle.v3';
  static const legacyV2Key = 'exmind.appearance.surfaceStyle.v2';
  static const legacyKey = 'exmind.appearance.surfaceTuning.v1';

  static const flat = SurfaceTuning._(SurfaceStyle.flat);
  static const subtle = SurfaceTuning._(SurfaceStyle.subtle);
  static const standard = SurfaceTuning._(SurfaceStyle.standard);
  static const expressive = SurfaceTuning._(SurfaceStyle.expressive);

  static const defaults = expressive;

  final SurfaceStyle style;

  AetherSurfacePreset? get preset => style.preset;
  bool get lightingEnabled => style.lightingEnabled;

  AetherSurfaceProfile? get profile =>
      preset == null ? null : AetherSurfaceLab.profileOf(preset!);

  static SurfaceTuning ofStyle(SurfaceStyle style) => switch (style) {
        SurfaceStyle.flat => flat,
        SurfaceStyle.subtle => subtle,
        SurfaceStyle.standard => standard,
        SurfaceStyle.expressive => expressive,
      };

  static SurfaceTuning fromPreset(AetherSurfacePreset preset) =>
      switch (preset) {
        AetherSurfacePreset.subtle => subtle,
        AetherSurfacePreset.standard => standard,
        AetherSurfacePreset.expressive => expressive,
      };

  String encode() => style.name;

  static SurfaceTuning? tryDecodeStyle(Object? raw) {
    if (raw is! String) return null;
    for (final s in SurfaceStyle.values) {
      if (s.name == raw) return ofStyle(s);
    }
    return null;
  }

  /// 解析旧版 `exmind.appearance.surfaceTuning.v1` JSON 或风格名。
  static SurfaceTuning decodeLegacy(Object? raw) {
    if (raw is! String) return defaults;
    final direct = tryDecodeStyle(raw);
    if (direct != null) return direct;
    try {
      final data = jsonDecode(raw);
      if (data is! Map) return defaults;
      final presetName = data['preset'];
      for (final p in AetherSurfacePreset.values) {
        if (p.name == presetName) return fromPreset(p);
      }
      return defaults;
    } on FormatException {
      return defaults;
    }
  }

  /// 从旧版 `surfaceLighting`、`surfaceFinish` 与 `surfaceTuning.v1` 平滑迁移到统一风格。
  static SurfaceTuning migrate({
    Object? savedStyle,
    bool? legacyLightingEnabled,
    int? legacyFinishIndex,
    Object? legacyTuningRaw,
  }) {
    final current = tryDecodeStyle(savedStyle);
    if (current != null) return current;

    if (legacyLightingEnabled == false) return flat;
    if (legacyFinishIndex != null &&
        legacyFinishIndex >= 0 &&
        legacyFinishIndex < AetherFinish.values.length &&
        AetherFinish.values[legacyFinishIndex] == AetherFinish.flat) {
      return flat;
    }
    return decodeLegacy(legacyTuningRaw);
  }

  @override
  bool operator ==(Object other) =>
      other is SurfaceTuning && other.style == style;

  @override
  int get hashCode => style.hashCode;
}
