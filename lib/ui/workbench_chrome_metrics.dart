import 'package:material_ui/material_ui.dart';

/// Computes a text-scale-aware height for floating chrome bars.
///
/// At 1.0x text scale this returns [baseHeight] unchanged. Growth is clamped
/// at [maxScaleFactor] (2.0x) so chrome bars remain legible at elevated OS font
/// scales without consuming the entire viewport on short screens.
double scaledChromeBarHeight(
  BuildContext context, {
  required double baseHeight,
  double textLineBase = 20.0,
  double maxScaleFactor = 2.0,
}) {
  final textScaler = MediaQuery.textScalerOf(context);
  final rawScale = textScaler.scale(14.0) / 14.0;
  final clampedScale = rawScale.clamp(1.0, maxScaleFactor).toDouble();
  if (clampedScale <= 1.0) return baseHeight;
  return (baseHeight + textLineBase * (clampedScale - 1.0)).ceilToDouble();
}

/// Scaled height for the desktop/tablet top floating bar slot.
double desktopTopBarHeight(BuildContext context, {required bool isTouch}) =>
    scaledChromeBarHeight(
      context,
      baseHeight: isTouch ? 52.0 : 44.0,
      textLineBase: 20.0,
    );

/// Scaled height for the immersive-mode exit pill.
double immersiveExitPillHeight(BuildContext context, {required bool isTouch}) =>
    scaledChromeBarHeight(
      context,
      baseHeight: isTouch ? 40.0 : 32.0,
      textLineBase: 20.0,
    );

/// Scaled height for [MobileWorkbenchTopBar].
double mobileTopBarHeight(BuildContext context) => scaledChromeBarHeight(
  context,
  baseHeight: 48.0,
  textLineBase: 20.0,
);

/// Scaled height for [MobileWorkbenchBottomBar] thumb bars.
double mobileBottomBarHeight(BuildContext context) => scaledChromeBarHeight(
  context,
  baseHeight: 54.0,
  textLineBase: 18.0,
);

/// Scaled height for [StylusFloatingToolbar].
double stylusToolbarHeight(BuildContext context) => scaledChromeBarHeight(
  context,
  baseHeight: 48.0,
  textLineBase: 18.0,
);
