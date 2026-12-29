import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

/// ExMind 浅色与深色主题配置（由 AetherTheme 与 AetherSurfaceLab 驱动）。
class AppTheme {
  const AppTheme._();

  static const Color defaultSeed = Color(0xFF3B6EF5);

  /// 窄屏触控密度自动提升断点（小于该宽度时默认将标准密度映射为舒展触控密度）。
  static const double compactViewportDensityBreakpoint = 600.0;

  /// 判断视口宽度是否处于窄屏触控密度区间。
  static bool isCompactDensityViewport(double viewportWidth) =>
      viewportWidth < compactViewportDensityBreakpoint;

  /// 解析当前视口下实际生效的控件密度：
  /// 窄屏（< 600px）在默认标准密度下自动提升为触控密度，用户显式选择紧凑/舒展时尊重偏好。
  static AetherDensity resolveEffectiveDensity(
    AetherDensity configured, {
    required double viewportWidth,
  }) {
    if (isCompactDensityViewport(viewportWidth) &&
        configured == AetherDensity.standard) {
      return AetherDensity.touch;
    }
    return configured;
  }

  /// 设置页可选的强调色预设。
  static const List<({String name, Color color})> accentPresets = [
    (name: '钴蓝', color: Color(0xFF3B6EF5)),
    (name: '紫罗兰', color: Color(0xFF7C3AED)),
    (name: '玫红', color: Color(0xFFEC4899)),
    (name: '琥珀', color: Color(0xFFD97706)),
    (name: '翡翠', color: Color(0xFF059669)),
    (name: '黛青', color: Color(0xFF0F766E)),
  ];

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

  /// 应用内置主字体（小米官方 MiSans，含 400/500/600/700 四个静态字重）。
  static const String primaryFontFamily = 'MiSans';

  /// 现代无衬线中英文字体栈（内置 MiSans 优先，缺字平滑回退）。
  static const List<String> modernSansFallback = <String>[
    primaryFontFamily,
    'Plus Jakarta Sans',
    'Inter',
    'Segoe UI',
    'PingFang SC',
    'Microsoft YaHei UI',
    'HarmonyOS Sans SC',
    'Noto Sans SC',
    'sans-serif',
  ];

  /// 保留 Aether 配色、底色、字体与 ThemeExtension，同时统一 MiSans 字体与克制圆角阶梯。
  static ThemeData enhanceMaterialTheme(ThemeData base) {
    final isDark = base.brightness == Brightness.dark;
    final refinedTextTheme = base.textTheme.apply(
      fontFamily: primaryFontFamily,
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
        waitDuration: const Duration(milliseconds: 280),
        preferBelow: false,
        verticalOffset: 10,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: base.colorScheme.inverseSurface,
          borderRadius: BorderRadius.circular(8),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.36 : 0.16),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        textStyle: TextStyle(
          color: base.colorScheme.onInverseSurface,
          fontSize: 12,
          fontWeight: FontWeight.w500,
          height: 1.35,
          fontFamily: primaryFontFamily,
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
