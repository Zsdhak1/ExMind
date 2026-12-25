import 'package:material_ui/material_ui.dart';

@immutable
final class AetherColorGroup {
  const AetherColorGroup(
    this.base,
    this.onBase,
    this.container,
    this.onContainer,
  );
  final Color base, onBase, container, onContainer;
  AetherColorGroup lerp(AetherColorGroup other, double t) => AetherColorGroup(
    Color.lerp(base, other.base, t)!,
    Color.lerp(onBase, other.onBase, t)!,
    Color.lerp(container, other.container, t)!,
    Color.lerp(onContainer, other.onContainer, t)!,
  );
}

final class AetherSemanticColors extends ThemeExtension<AetherSemanticColors> {
  const AetherSemanticColors({
    required this.info,
    required this.success,
    required this.warning,
    required this.danger,
  });
  final AetherColorGroup info, success, warning, danger;
  @override
  AetherSemanticColors copyWith({
    AetherColorGroup? info,
    AetherColorGroup? success,
    AetherColorGroup? warning,
    AetherColorGroup? danger,
  }) => AetherSemanticColors(
    info: info ?? this.info,
    success: success ?? this.success,
    warning: warning ?? this.warning,
    danger: danger ?? this.danger,
  );
  @override
  AetherSemanticColors lerp(AetherSemanticColors? other, double t) =>
      other == null
      ? this
      : AetherSemanticColors(
          info: info.lerp(other.info, t),
          success: success.lerp(other.success, t),
          warning: warning.lerp(other.warning, t),
          danger: danger.lerp(other.danger, t),
        );
}

/// The fixed background could not support the target. A joint correction
/// moves that background before repeating the foreground search.
typedef AetherContrastDiagnostic = ({
  String pair,
  double maximum,
  double target,
  double achieved,
});

@immutable
final class AetherColorPalette {
  AetherColorPalette({
    required this.scheme,
    required this.semantic,
    required List<AetherContrastDiagnostic> diagnostics,
  }) : diagnostics = List.unmodifiable(diagnostics);
  final ColorScheme scheme;
  final AetherSemanticColors semantic;
  final List<AetherContrastDiagnostic> diagnostics;
  Color get surface => scheme.surface;
  Color get surfaceDim => scheme.surfaceDim;
  Color get surfaceBright => scheme.surfaceBright;
  Color get surfaceContainerLowest => scheme.surfaceContainerLowest;
  Color get surfaceContainerLow => scheme.surfaceContainerLow;
  Color get surfaceContainer => scheme.surfaceContainer;
  Color get surfaceContainerHigh => scheme.surfaceContainerHigh;
  Color get surfaceContainerHighest => scheme.surfaceContainerHighest;
  Color get onSurface => scheme.onSurface;
  Color get onSurfaceVariant => scheme.onSurfaceVariant;
  Color get outline => scheme.outline;
  Color get outlineVariant => scheme.outlineVariant;
  Color get scrim => scheme.scrim;
  Color get shadow => scheme.shadow;
  Color get inverseSurface => scheme.inverseSurface;
  Color get inverseOnSurface => scheme.onInverseSurface;
  Color get inversePrimary => scheme.inversePrimary;
  Color get primary => scheme.primary;
  Color get onPrimary => scheme.onPrimary;
  Color get primaryContainer => scheme.primaryContainer;
  Color get onPrimaryContainer => scheme.onPrimaryContainer;
  Color get secondary => scheme.secondary;
  Color get onSecondary => scheme.onSecondary;
  Color get secondaryContainer => scheme.secondaryContainer;
  Color get onSecondaryContainer => scheme.onSecondaryContainer;
  Color get tertiary => scheme.tertiary;
  Color get onTertiary => scheme.onTertiary;
  Color get tertiaryContainer => scheme.tertiaryContainer;
  Color get onTertiaryContainer => scheme.onTertiaryContainer;
  Color get error => scheme.error;
  Color get onError => scheme.onError;
  Color get errorContainer => scheme.errorContainer;
  Color get onErrorContainer => scheme.onErrorContainer;
  Color get info => semantic.info.base;
  Color get onInfo => semantic.info.onBase;
  Color get infoContainer => semantic.info.container;
  Color get onInfoContainer => semantic.info.onContainer;
  Color get success => semantic.success.base;
  Color get onSuccess => semantic.success.onBase;
  Color get successContainer => semantic.success.container;
  Color get onSuccessContainer => semantic.success.onContainer;
  Color get warning => semantic.warning.base;
  Color get onWarning => semantic.warning.onBase;
  Color get warningContainer => semantic.warning.container;
  Color get onWarningContainer => semantic.warning.onContainer;
  Color get danger => semantic.danger.base;
  Color get onDanger => semantic.danger.onBase;
  Color get dangerContainer => semantic.danger.container;
  Color get onDangerContainer => semantic.danger.onContainer;
  Map<String, Color> get roles => {
    'surface': surface,
    'surfaceDim': surfaceDim,
    'surfaceBright': surfaceBright,
    'surfaceContainerLowest': surfaceContainerLowest,
    'surfaceContainerLow': surfaceContainerLow,
    'surfaceContainer': surfaceContainer,
    'surfaceContainerHigh': surfaceContainerHigh,
    'surfaceContainerHighest': surfaceContainerHighest,
    'onSurface': onSurface,
    'onSurfaceVariant': onSurfaceVariant,
    'outline': outline,
    'outlineVariant': outlineVariant,
    'scrim': scrim,
    'shadow': shadow,
    'inverseSurface': inverseSurface,
    'inverseOnSurface': inverseOnSurface,
    'inversePrimary': inversePrimary,
    'primary': primary,
    'onPrimary': onPrimary,
    'primaryContainer': primaryContainer,
    'onPrimaryContainer': onPrimaryContainer,
    'secondary': secondary,
    'onSecondary': onSecondary,
    'secondaryContainer': secondaryContainer,
    'onSecondaryContainer': onSecondaryContainer,
    'tertiary': tertiary,
    'onTertiary': onTertiary,
    'tertiaryContainer': tertiaryContainer,
    'onTertiaryContainer': onTertiaryContainer,
    'error': error,
    'onError': onError,
    'errorContainer': errorContainer,
    'onErrorContainer': onErrorContainer,
    'info': info,
    'onInfo': onInfo,
    'infoContainer': infoContainer,
    'onInfoContainer': onInfoContainer,
    'success': success,
    'onSuccess': onSuccess,
    'successContainer': successContainer,
    'onSuccessContainer': onSuccessContainer,
    'warning': warning,
    'onWarning': onWarning,
    'warningContainer': warningContainer,
    'onWarningContainer': onWarningContainer,
    'danger': danger,
    'onDanger': onDanger,
    'dangerContainer': dangerContainer,
    'onDangerContainer': onDangerContainer,
  };
}
