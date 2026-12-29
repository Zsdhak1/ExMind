import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../color/palette.dart';
import '../color/palette_engine.dart';
import '../input/modality.dart';
import '../input/modality_controller.dart';
import '../tokens/elevation.dart';
import '../tokens/geometry.dart';
import '../tokens/motion.dart';
import '../tokens/typography.dart';

enum AetherThemeAspect {
  colors,
  metrics,
  typography,
  shapes,
  elevation,
  motion,
  accessibility,
  modality,
  layout,
  performance,
}

enum AetherColorMode { system, light, dark }

enum AetherPerformanceProfile {
  standard,
  lowOverhead;

  bool get isLowOverhead => this == lowOverhead;
  bool get forceShaderFallback => this == lowOverhead;
  bool get dynamicLiftEnabled => this != lowOverhead;
  bool get decorativeMotionEnabled => this != lowOverhead;
}

typedef AetherAccessibility = ({bool reduceMotion, bool reduceTransparency});

@immutable
final class AetherThemeData {
  factory AetherThemeData({
    Color seedColor = const Color(0xff2563eb),
    Brightness brightness = Brightness.dark,
    DynamicSchemeVariant variant = DynamicSchemeVariant.tonalSpot,
    double contrastLevel = 0,
    AetherDensity density = AetherDensity.standard,
    bool reduceMotion = false,
    bool reduceTransparency = false,
    bool pauseAnimationsWhenHidden = true,
    AetherPerformanceProfile performance = AetherPerformanceProfile.standard,
    AetherInputModality modality = AetherInputModality.mouse,
    AetherLayoutMetrics layout = const AetherLayoutMetrics(width: 0),
    AetherTypography? typography,
  }) {
    final contrast = contrastLevel.clamp(0.0, 1.0);
    return AetherThemeData._(
      seedColor,
      variant,
      contrast,
      AetherPaletteEngine.shared.generate(
        seedColor: seedColor,
        brightness: brightness,
        variant: variant,
        contrastLevel: contrast,
      ),
      AetherMetrics(density),
      typography ?? _typography[defaultTargetPlatform]!,
      _elevation(brightness),
      _motion(reduceMotion, pauseAnimationsWhenHidden),
      (reduceMotion: reduceMotion, reduceTransparency: reduceTransparency),
      performance,
      modality,
      layout,
    );
  }

  /// Low-overhead preset tailored for thermally constrained HUD / real-time
  /// video clients: compact density, reduced motion and transparency, Canvas
  /// shader fallback, and no dynamic lift or decorative hover motion.
  factory AetherThemeData.hud({
    Color seedColor = const Color(0xff2563eb),
    Brightness brightness = Brightness.dark,
    DynamicSchemeVariant variant = DynamicSchemeVariant.tonalSpot,
    double contrastLevel = 0,
    AetherDensity density = AetherDensity.compact,
    bool reduceMotion = true,
    bool reduceTransparency = true,
    bool pauseAnimationsWhenHidden = true,
    AetherPerformanceProfile performance = AetherPerformanceProfile.lowOverhead,
    AetherInputModality modality = AetherInputModality.mouse,
    AetherLayoutMetrics layout = const AetherLayoutMetrics(width: 0),
    AetherTypography? typography,
  }) => AetherThemeData(
    seedColor: seedColor,
    brightness: brightness,
    variant: variant,
    contrastLevel: contrastLevel,
    density: density,
    reduceMotion: reduceMotion,
    reduceTransparency: reduceTransparency,
    pauseAnimationsWhenHidden: pauseAnimationsWhenHidden,
    performance: performance,
    modality: modality,
    layout: layout,
    typography: typography,
  );
  AetherThemeData._(
    this.seedColor,
    this.variant,
    this.contrastLevel,
    this.colors,
    this.metrics,
    this.typography,
    this.elevation,
    this.motion,
    this.accessibility,
    this.performance,
    this.modality,
    this.layout, {
    ThemeData? material,
  }) : _inheritedMaterial = material;
  static final _typography = {
    for (final p in TargetPlatform.values) p: AetherTypography(p),
  };
  static AetherElevationTokens _elevation(Brightness b) => b == Brightness.dark
      ? const AetherElevationTokens(Brightness.dark)
      : const AetherElevationTokens(Brightness.light);
  static AetherMotionTokens _motion(bool reduce, bool pause) =>
      switch ((reduce, pause)) {
        (false, true) => const AetherMotionTokens(),
        (true, true) => const AetherMotionTokens(reduceMotion: true),
        (false, false) => const AetherMotionTokens(
          pauseAnimationsWhenHidden: false,
        ),
        (true, false) => const AetherMotionTokens(
          reduceMotion: true,
          pauseAnimationsWhenHidden: false,
        ),
      };
  final Color seedColor;
  final DynamicSchemeVariant variant;
  final double contrastLevel;
  Brightness get brightness => colors.scheme.brightness;
  AetherDensity get density => metrics.density;
  final AetherShapeTokens shapes = const AetherShapeTokens();
  final AetherColorPalette colors;
  final AetherMetrics metrics;
  final AetherTypography typography;
  final AetherElevationTokens elevation;
  final AetherMotionTokens motion;
  final AetherAccessibility accessibility;
  final AetherPerformanceProfile performance;
  final AetherInputModality modality;
  final AetherLayoutMetrics layout;

  AetherThemeData copyWith({
    Color? seedColor,
    Brightness? brightness,
    AetherDensity? density,
    DynamicSchemeVariant? variant,
    double? contrastLevel,
    AetherLayoutMetrics? layout,
    AetherInputModality? modality,
    AetherPerformanceProfile? performance,
    bool? reduceMotion,
    bool? reduceTransparency,
    bool? pauseAnimationsWhenHidden,
    AetherTypography? typography,
  }) {
    final seed = seedColor ?? this.seedColor;
    final mode = brightness ?? this.brightness;
    final scheme = variant ?? this.variant;
    final contrast = contrastLevel?.clamp(0.0, 1.0) ?? this.contrastLevel;
    final size = density ?? this.density;
    final nextPerformance = performance ?? this.performance;
    final nextMotion = _motion(
      reduceMotion ?? motion.reduceMotion,
      pauseAnimationsWhenHidden ?? motion.pauseAnimationsWhenHidden,
    );
    final nextAccess = (
      reduceMotion: nextMotion.reduceMotion,
      reduceTransparency:
          reduceTransparency ?? accessibility.reduceTransparency,
    );
    final sameColors =
        seed == this.seedColor &&
        mode == this.brightness &&
        scheme == this.variant &&
        contrast == this.contrastLevel;
    if (sameColors &&
        size == this.density &&
        nextMotion == motion &&
        nextAccess == accessibility &&
        nextPerformance == this.performance &&
        (layout ?? this.layout) == this.layout &&
        (modality ?? this.modality) == this.modality &&
        (typography ?? this.typography) == this.typography) {
      return this;
    }
    return AetherThemeData._(
      seed,
      scheme,
      contrast,
      sameColors
          ? colors
          : AetherPaletteEngine.shared.generate(
              seedColor: seed,
              brightness: mode,
              variant: scheme,
              contrastLevel: contrast,
            ),
      size == this.density ? metrics : AetherMetrics(size),
      typography ?? this.typography,
      _elevation(mode),
      nextMotion,
      nextAccess,
      nextPerformance,
      modality ?? this.modality,
      layout ?? this.layout,
      material:
          sameColors &&
              size == this.density &&
              nextMotion == motion &&
              (typography ?? this.typography) == this.typography
          ? toThemeData()
          : null,
    );
  }

  // Resizes, keyboard insets and input changes preserve the Material bridge.
  final ThemeData? _inheritedMaterial;
  ThemeData toThemeData() => _material;
  late final ThemeData _material =
      _inheritedMaterial ??
      ThemeData(
        useMaterial3: true,
        useSystemColors: false,
        colorScheme: colors.scheme,
        scaffoldBackgroundColor: colors.surface,
        textTheme: typography.textTheme.apply(
          bodyColor: colors.onSurface,
          displayColor: colors.onSurface,
        ),
        visualDensity: switch (density) {
          AetherDensity.compact => VisualDensity.compact,
          AetherDensity.standard => VisualDensity.standard,
          AetherDensity.touch => const VisualDensity(
            horizontal: 1,
            vertical: 1,
          ),
        },
        extensions: [colors.semantic, metrics, shapes, elevation, motion],
      );

  Object _aspect(AetherThemeAspect aspect) => switch (aspect) {
    AetherThemeAspect.colors => colors,
    AetherThemeAspect.metrics => metrics,
    AetherThemeAspect.typography => typography,
    AetherThemeAspect.shapes => shapes,
    AetherThemeAspect.elevation => elevation,
    AetherThemeAspect.motion => motion,
    AetherThemeAspect.accessibility => accessibility,
    AetherThemeAspect.modality => modality,
    AetherThemeAspect.layout => layout,
    AetherThemeAspect.performance => performance,
  };
}

class AetherTheme extends StatefulWidget {
  const AetherTheme({
    super.key,
    required this.data,
    required this.child,
    this.inputController,
  });
  final AetherInputModalityController? inputController;
  final AetherThemeData data;
  final Widget child;
  static AetherThemeData? maybeOf(
    BuildContext context, [
    AetherThemeAspect? aspect,
  ]) => InheritedModel.inheritFrom<_Model>(context, aspect: aspect)?.data;

  static AetherThemeData _read(
    BuildContext context, [
    AetherThemeAspect? aspect,
  ]) {
    final data = maybeOf(context, aspect);
    if (data == null) throw FlutterError('AetherTheme ancestor required');
    return data;
  }

  static AetherThemeData of(BuildContext context) => _read(context);
  static AetherInputModalityController? maybeInputOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_InputScope>()?.input;
  static AetherInputModalityController inputOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_InputScope>()!.input;
  static AetherColorPalette colorsOf(BuildContext context) =>
      _read(context, AetherThemeAspect.colors).colors;
  static double contrastLevelOf(BuildContext context) =>
      _read(context, AetherThemeAspect.colors).contrastLevel;
  static AetherMetrics metricsOf(BuildContext context) =>
      _read(context, AetherThemeAspect.metrics).metrics;
  static AetherTypography typographyOf(BuildContext context) =>
      _read(context, AetherThemeAspect.typography).typography;
  static AetherShapeTokens shapesOf(BuildContext context) =>
      _read(context, AetherThemeAspect.shapes).shapes;
  static AetherElevationTokens elevationOf(BuildContext context) =>
      _read(context, AetherThemeAspect.elevation).elevation;
  static AetherMotionTokens motionOf(BuildContext context) =>
      _read(context, AetherThemeAspect.motion).motion;
  static AetherAccessibility accessibilityOf(BuildContext context) =>
      _read(context, AetherThemeAspect.accessibility).accessibility;
  static AetherInputModality modalityOf(BuildContext context) =>
      _read(context, AetherThemeAspect.modality).modality;
  static AetherLayoutMetrics layoutOf(BuildContext context) =>
      _read(context, AetherThemeAspect.layout).layout;
  static AetherPerformanceProfile performanceOf(BuildContext context) =>
      _read(context, AetherThemeAspect.performance).performance;

  @override
  State<AetherTheme> createState() => _AetherThemeState();
}

class _InputScope extends InheritedWidget {
  const _InputScope({required this.input, required super.child});
  final AetherInputModalityController input;
  @override
  bool updateShouldNotify(_InputScope oldWidget) => oldWidget.input != input;
}

class _AetherThemeState extends State<AetherTheme> {
  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_keyboard);
  }

  KeyEventResult _keyboard(KeyEvent event) {
    if (event is KeyDownEvent) _input.handleKeyboard();
    return KeyEventResult.ignored;
  }

  AetherInputModalityController? _owned;
  AetherInputModalityController get _input =>
      widget.inputController ??
      (_owned ??= AetherInputModalityController(initial: widget.data.modality));

  @override
  void didUpdateWidget(AetherTheme oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.inputController != null ||
        widget.data.modality != oldWidget.data.modality) {
      _owned?.dispose();
      _owned = null;
    }
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_keyboard);
    _owned?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final size = MediaQuery.maybeSizeOf(context);
    final resolved = size == null
        ? data
        : data.copyWith(
            layout: AetherLayoutMetrics(
              width: size.width,
              dpr: MediaQuery.devicePixelRatioOf(context),
              safeAreaBottom: MediaQuery.viewPaddingOf(context).bottom,
              keyboardHeight: MediaQuery.viewInsetsOf(context).bottom,
            ),
            reduceMotion:
                data.motion.reduceMotion ||
                MediaQuery.disableAnimationsOf(context),
          );
    final input = _input;
    return _InputScope(
      input: input,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: input.handlePointer,
        onPointerMove: input.handlePointer,
        onPointerUp: input.handlePointer,
        onPointerHover: input.handlePointer,
        onPointerSignal: input.handlePointer,
        onPointerPanZoomStart: input.handlePointer,
        child: ListenableBuilder(
          listenable: input,
          child: widget.child,
          builder: (context, child) => _Model(
            data: resolved.copyWith(
              modality: input.modality,
              density: input.autoDensityOnTouch && input.hoverSuppressed
                  ? AetherDensity.touch
                  : null,
            ),
            child: child!,
          ),
        ),
      ),
    );
  }
}

class AetherThemeScope extends StatelessWidget {
  const AetherThemeScope({
    super.key,
    this.colorMode,
    this.accentSeed,
    this.density,
    this.contrastLevel,
    this.performance,
    this.reduceMotion,
    this.reduceTransparency,
    required this.child,
  });

  /// Null resets an override to the closest inherited value.
  final AetherColorMode? colorMode;
  final Color? accentSeed;
  final AetherDensity? density;
  final double? contrastLevel;
  final AetherPerformanceProfile? performance;
  final bool? reduceMotion;
  final bool? reduceTransparency;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final parent = AetherTheme.of(context);
    final mode = switch (colorMode) {
      null => parent.brightness,
      AetherColorMode.system =>
        MediaQuery.maybePlatformBrightnessOf(context) ??
            View.of(context).platformDispatcher.platformBrightness,
      AetherColorMode.light => Brightness.light,
      AetherColorMode.dark => Brightness.dark,
    };
    final effective = parent.copyWith(
      brightness: mode,
      seedColor: accentSeed,
      density: density,
      contrastLevel: contrastLevel,
      performance: performance,
      reduceMotion: reduceMotion,
      reduceTransparency: reduceTransparency,
    );
    return _Model(data: effective, child: child);
  }
}

class _Model extends InheritedModel<AetherThemeAspect> {
  _Model({required this.data, required Widget child})
    : super(
        child: Theme(data: data.toThemeData(), child: child),
      );
  final AetherThemeData data;
  @override
  bool updateShouldNotify(_Model oldWidget) => data != oldWidget.data;
  @override
  bool updateShouldNotifyDependent(
    _Model oldWidget,
    Set<AetherThemeAspect> dependencies,
  ) => dependencies.any(
    (key) => data._aspect(key) != oldWidget.data._aspect(key),
  );
}
