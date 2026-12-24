import 'package:aether_ui/aether_ui.dart';
import 'package:aether_ui/surface_lab.dart';
import 'package:material_ui/material_ui.dart';

/// ExMind 浅色与深色主题配置（由 AetherTheme 与 AetherSurfaceLab 驱动）。
class AppTheme {
  const AppTheme._();

  static const Color defaultSeed = Color(0xFF3B6EF5);

  /// 设置页可选的强调色预设。
  static const List<({String name, Color color})> accentPresets = [
    (name: '钴蓝', color: Color(0xFF3B6EF5)),
    (name: '紫罗兰', color: Color(0xFF7C3AED)),
    (name: '玫红', color: Color(0xFFEC4899)),
    (name: '琥珀', color: Color(0xFFD97706)),
    (name: '翡翠', color: Color(0xFF059669)),
    (name: '黛青', color: Color(0xFF0F766E)),
  ];

  /// AetherSurfaceLab 官方克制浅光影预设（兼顾边缘高光、柔和投影与画布主次平衡）。
  static final AetherSurfaceProfile defaultSurfaceProfile =
      AetherSurfaceLab.profileOf(AetherSurfacePreset.subtle);

  static AetherLighting get defaultLighting => defaultSurfaceProfile.lighting;

  static AetherDepth createDefaultDepth() =>
      defaultSurfaceProfile.depth ??
      AetherDepth(
        thickness: 0.75,
        gap: 0.0,
        rise: 10.0,
        pull: 0.25,
        detent: 0.45,
        rebound: 0.35,
      );

  static AetherThemeData aetherData({
    required Brightness brightness,
    Color seedColor = defaultSeed,
    AetherDensity density = AetherDensity.standard,
  }) =>
      AetherThemeData(
        seedColor: seedColor,
        brightness: brightness,
        variant: DynamicSchemeVariant.neutral,
        density: density,
      );

  static AetherThemeData aetherLight({
    Color seedColor = defaultSeed,
    AetherDensity density = AetherDensity.standard,
  }) =>
      aetherData(
        brightness: Brightness.light,
        seedColor: seedColor,
        density: density,
      );

  static AetherThemeData aetherDark({
    Color seedColor = defaultSeed,
    AetherDensity density = AetherDensity.standard,
  }) =>
      aetherData(
        brightness: Brightness.dark,
        seedColor: seedColor,
        density: density,
      );

  /// 现代无衬线中英文字体栈（优先清晰几何/新无衬线，杜绝系统默认粗糙字体）。
  static const List<String> modernSansFallback = <String>[
    'Plus Jakarta Sans',
    'Inter',
    'Segoe UI',
    'MiSans',
    'PingFang SC',
    'Microsoft YaHei UI',
    'HarmonyOS Sans SC',
    'Noto Sans SC',
    'sans-serif',
  ];

  /// 保留 Aether 配色、底色、字体与 ThemeExtension，同时统一现代字体栈与克制圆角阶梯。
  static ThemeData enhanceMaterialTheme(ThemeData base) {
    final isDark = base.brightness == Brightness.dark;
    final refinedTextTheme = base.textTheme.apply(
      fontFamilyFallback: modernSansFallback,
    );
    return base.copyWith(
      textTheme: refinedTextTheme,
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      popupMenuTheme: PopupMenuThemeData(
        elevation: isDark ? 8 : 6,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 420),
        decoration: BoxDecoration(
          color: (isDark ? const Color(0xFF262629) : const Color(0xFF18181B))
              .withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: const TextStyle(
          color: Color(0xFFFAFAFA),
          fontSize: 12,
          fontFamilyFallback: modernSansFallback,
        ),
      ),
    );
  }

  static final ThemeData _cachedLight =
      enhanceMaterialTheme(aetherLight().toThemeData());

  static final ThemeData _cachedDark =
      enhanceMaterialTheme(aetherDark().toThemeData());

  static ThemeData light() => _cachedLight;

  static ThemeData dark() => _cachedDark;
}
