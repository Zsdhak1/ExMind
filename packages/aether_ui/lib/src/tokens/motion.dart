import 'package:material_ui/material_ui.dart';

import '../motion/spring_spec.dart';

typedef AetherSpringPair = ({AetherSpringSpec enter, AetherSpringSpec exit});

AetherSpringSpec _spec(double k, double z) =>
    AetherSpringSpec.withStiffnessAndDampingRatio(
      stiffness: k,
      dampingRatio: z,
    );
AetherSpringPair _pair(
  double k,
  double z, [
  double? releaseK,
  double? releaseZ,
]) => (enter: _spec(k, z), exit: _spec(releaseK ?? k, releaseZ ?? z));

final class AetherMotionTokens extends ThemeExtension<AetherMotionTokens> {
  const AetherMotionTokens({
    this.reduceMotion = false,
    this.pauseAnimationsWhenHidden = true,
  });
  final bool reduceMotion, pauseAnimationsWhenHidden;
  static final microSnappy = AetherSpringSpec.microSnappy;
  static final popoverSnappy = AetherSpringSpec.popoverSnappy;
  static final sheetSmooth = AetherSpringSpec.sheetSmooth;
  static final dialogEnter = AetherSpringSpec.dialogEnter;

  /// Freeze the last valid geometry on exit and fade only the opacity.
  static final hoverGeometry = _spec(680, .72);
  static final buttonPress = _pair(11000, 1, 950, .62);
  static final buttonHover = _pair(1100, .72, 950, .62);
  static final buttonRadius = _pair(11000, 1, 950, .66);
  static final iconButtonPress = _pair(11000, 1, 950, .60);
  static final magnetic = _pair(420, .78, 520, .64);
  static final iconMagnetic = _pair(440, .76, 540, .62);
  static final iconRadius = _pair(11000, 1, 950, .64);
  static final cardMagnetic = _pair(280, .80);
  static final cardHover = _pair(650, .72, 780, .64);
  static final badgeAppear = _pair(950, .56, 1800, 1);
  static final badgeBump = _pair(850, .54);
  static final tagPress = _pair(1600, .85, 900, .62);
  static final tagCheck = _pair(900, .68);
  static final cardPress = _pair(9500, 1, 780, .64);
  static final inputFocus = _pair(520, .42, 560, .52);
  static final hoverOpacity = _pair(1400, .90);
  static final grabLift = _pair(1600, .66, 950, .64);
  static final segmentedFollow = _pair(1800, .92, 780, .70);
  static final tabFollow = _pair(1800, .92, 780, .70);
  static final railFollow = _pair(1800, .92, 720, .74);
  static final navigationBarFollow = _pair(1800, .92, 680, .74);
  static final switchThumb = _pair(1800, .90, 780, .66);
  static final sliderContinuous = _pair(2400, .94, 820, .72);
  static final sliderDiscrete = _pair(1100, .72, 820, .72);
  static final sliderBloom = _pair(1500, .62, 900, .60);
  static final sliderBubble = _pair(920, .64, 1200, .85);
  static final checkboxBox = _pair(1800, .72, 900, .56);
  static final checkboxCheck = _pair(950, .56, 1400, .85);
  static final radioDot = _pair(950, .54, 1400, .86);
  static final expressiveMorph = _pair(420, .62);
  static final expressiveAmplitude = _pair(680, .68);
  static final expressiveIconPop = _pair(780, .56);
  static final expanderHeight = _pair(460, .78);
  static final toast = _pair(520, .72, 920, .98);
  static final toastReorder = _pair(520, .78);
  static final splitChevron = _pair(620, .68);
  static final fabExpand = _pair(620, .78);
  static final fabMenu = _pair(580, .72, 880, .90);
  static final valueKick = _spec(680, .46);
  static final progress = _pair(420, .94);
  static final titleBarPress = _pair(9000, 1, 950, .62);
  @override
  AetherMotionTokens copyWith({
    bool? reduceMotion,
    bool? pauseAnimationsWhenHidden,
  }) => AetherMotionTokens(
    reduceMotion: reduceMotion ?? this.reduceMotion,
    pauseAnimationsWhenHidden:
        pauseAnimationsWhenHidden ?? this.pauseAnimationsWhenHidden,
  );
  @override
  AetherMotionTokens lerp(AetherMotionTokens? other, double t) =>
      t < .5 ? this : other ?? this;
}
