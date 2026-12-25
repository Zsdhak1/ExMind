import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'modality.dart';

/// Counts enabled requests even on silent desktop platforms.
class AetherHaptics {
  AetherHaptics({this.enabled = true, this.onTrigger, this._platform});
  static final shared = AetherHaptics();
  final TargetPlatform? _platform;
  final ValueChanged<AetherHapticStyle>? onTrigger;
  bool enabled;
  int _count = 0;
  int get count => _count;

  Future<void> trigger(AetherHapticStyle style) async {
    if (!enabled) return;
    _count++;
    onTrigger?.call(style);
    final platform = _platform ?? defaultTargetPlatform;
    if (kIsWeb ||
        (platform != TargetPlatform.android &&
            platform != TargetPlatform.iOS)) {
      return;
    }
    await switch (style) {
      AetherHapticStyle.light => HapticFeedback.lightImpact(),
      AetherHapticStyle.selection => HapticFeedback.selectionClick(),
      AetherHapticStyle.impact => HapticFeedback.mediumImpact(),
      AetherHapticStyle.success => HapticFeedback.successNotification(),
      AetherHapticStyle.warning => HapticFeedback.warningNotification(),
      AetherHapticStyle.error => HapticFeedback.errorNotification(),
    };
  }
}
