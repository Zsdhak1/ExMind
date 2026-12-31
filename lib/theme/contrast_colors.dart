import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../services/media_preview_service.dart';

/// Shared WCAG 2.2 AA contrast calibration helpers for ExMind pills, badges,
/// mind map node cards, canvas annotations, and secondary/dimmed text.
///
/// Backed by [AetherColorMath.composite] and [AetherColorMath.ensureContrast]
/// with lightweight bounded caches so hot paths such as `NodeCard.build` avoid
/// repeated HCT binary searches while guaranteeing readable foregrounds in both
/// light and dark themes.
abstract final class ExMindContrast {
  static const double wcagAaNormalText = 4.5;
  static const double wcagAaLargeText = 3.0;
  static const Color darkInk = Color(0xFF0F172A);
  static const Color lightInk = Color(0xFFFFFFFF);

  static const int _maxCacheEntries = 512;
  static final Map<(int, int, int), Color> _ensureContrastCache =
      <(int, int, int), Color>{};
  static final Map<(int, int), Color> _nodeFillInkCache = <(int, int), Color>{};

  @visibleForTesting
  static void clearCache() {
    _ensureContrastCache.clear();
    _nodeFillInkCache.clear();
  }

  @visibleForTesting
  static int get cacheSize =>
      _ensureContrastCache.length + _nodeFillInkCache.length;

  static Color _cachedEnsureContrast(
    Color foreground,
    Color background,
    double minContrast,
  ) {
    if (AetherColorMath.contrastRatio(foreground, background) >= minContrast) {
      return foreground;
    }
    final key = (
      foreground.toARGB32(),
      background.toARGB32(),
      (minContrast * 100).round(),
    );
    final cached = _ensureContrastCache[key];
    if (cached != null) return cached;
    final resolved =
        AetherColorMath.ensureContrast(foreground, background, minContrast);
    if (_ensureContrastCache.length >= _maxCacheEntries) {
      _ensureContrastCache.remove(_ensureContrastCache.keys.first);
    }
    _ensureContrastCache[key] = resolved;
    return resolved;
  }

  /// Selects an AA-compliant foreground color on an opaque solid [background].
  static Color onSolid(
    Color background, {
    Color preferred = Colors.white,
    double minContrast = wcagAaNormalText,
  }) {
    final opaqueBg = background.a == 1
        ? background
        : AetherColorMath.composite(background, Colors.white);
    return _cachedEnsureContrast(preferred, opaqueBg, minContrast);
  }

  /// Resolves the primary ink (`#FFFFFF` or `#0F172A`) for a solid-fill mind
  /// map node card or solid checkbox fill.
  ///
  /// Saturated mid-tone brand fills (e.g. `#3B6EF5`, `#0284C7`, `#0D9488`,
  /// `#EA580C`, `#8B5CF6`) where white already achieves `>= 3.0:1` (WCAG AA
  /// large/bold text & UI component threshold) intentionally keep crisp white
  /// text instead of flipping to black, while light/pastel/bright fills
  /// (`CR(white, bg) < 3.0`, such as `#FFFFFF`, `#FDE68A`, `#FBBF24`,
  /// `#4ADE80`, `#9CA3AF`) switch to [darkInk] (`>= 4.5:1`).
  static Color onNodeFill(
    Color background, {
    double minWhiteContrast = wcagAaLargeText,
  }) {
    final opaqueBg = background.a == 1
        ? background
        : AetherColorMath.composite(background, Colors.white);
    final key = (opaqueBg.toARGB32(), (minWhiteContrast * 100).round());
    final cached = _nodeFillInkCache[key];
    if (cached != null) return cached;

    final Color resolved;
    if (AetherColorMath.contrastRatio(lightInk, opaqueBg) >= minWhiteContrast) {
      resolved = lightInk;
    } else {
      resolved = _cachedEnsureContrast(darkInk, opaqueBg, wcagAaNormalText);
    }

    if (_nodeFillInkCache.length >= _maxCacheEntries) {
      _nodeFillInkCache.remove(_nodeFillInkCache.keys.first);
    }
    _nodeFillInkCache[key] = resolved;
    return resolved;
  }

  /// Selects an AA-compliant foreground color for [foreground] rendered over
  /// [backdrop], optionally compositing a translucent [fill] on top of
  /// [backdrop] first.
  static Color onBackdrop(
    Color foreground,
    Color backdrop, {
    Color? fill,
    double minContrast = wcagAaNormalText,
  }) {
    final effectiveBg =
        fill == null ? backdrop : AetherColorMath.composite(fill, backdrop);
    return _cachedEnsureContrast(foreground, effectiveBg, minContrast);
  }

  /// Ensures graphical UI elements (such as checkboxes and borders) meet
  /// [minContrast] (default 3.0:1) against opaque [background].
  static Color ensureGraphicalContrast(
    Color foreground,
    Color background, {
    double minContrast = wcagAaLargeText,
  }) {
    return _cachedEnsureContrast(foreground, background, minContrast);
  }

  /// Resolves a muted/secondary ink derived from [ink] against opaque
  /// [background], keeping translucency [alpha] when it still meets
  /// [minContrast], otherwise falling back to opaque [ink] (preserving white
  /// polarity on mid-tone brand fills where white meets `>= 3.0:1`) or
  /// [_cachedEnsureContrast].
  static Color resolveMutedInk(
    Color ink,
    Color background, {
    double alpha = 0.85,
    double minContrast = wcagAaNormalText,
  }) {
    final translucent = ink.withValues(alpha: alpha);
    if (AetherColorMath.contrastRatio(translucent, background) >= minContrast) {
      return translucent;
    }
    final opaqueRatio = AetherColorMath.contrastRatio(ink, background);
    if (opaqueRatio >= minContrast) {
      return ink;
    }
    if (ink == lightInk && opaqueRatio >= wcagAaLargeText) {
      return lightInk;
    }
    return _cachedEnsureContrast(ink, background, minContrast);
  }

  /// Returns `true` when the fill polarity is dark (i.e. light ink on dark fill).
  static bool isDarkFill({
    required Color resolvedInk,
    Color? background,
  }) {
    if (background != null) {
      return resolvedInk.computeLuminance() > background.computeLuminance();
    }
    return resolvedInk.computeLuminance() > 0.5;
  }

  /// Computes a tinted pill background and an AA-compliant foreground ink
  /// against the composited effective backdrop on [surface].
  static ({Color fg, Color bg, Color effectiveBg}) tintedPill({
    required Color accent,
    required Color surface,
    double fillAlpha = 0.14,
    Color? preferredFg,
    Color? fillColor,
    double minContrast = wcagAaNormalText,
  }) {
    final bg = (fillColor ?? accent).withValues(alpha: fillAlpha);
    final effectiveBg = AetherColorMath.composite(bg, surface);
    final fg = _cachedEnsureContrast(
      preferredFg ?? accent,
      effectiveBg,
      minContrast,
    );
    return (fg: fg, bg: bg, effectiveBg: effectiveBg);
  }

  /// Computes a visually secondary/muted ink by blending [base] at [alpha]
  /// onto [surface] and guarding the resulting opaque color with
  /// [_cachedEnsureContrast] so it never drops below [minContrast].
  static Color mutedText({
    required Color base,
    required Color surface,
    double alpha = 0.65,
    double minContrast = wcagAaNormalText,
  }) {
    final blended = AetherColorMath.composite(
      base.withValues(alpha: alpha),
      surface,
    );
    return _cachedEnsureContrast(blended, surface, minContrast);
  }

  /// Brightness-aware, WCAG AA-calibrated status pill colors for external AI
  /// Harness bindings (`running`, `waiting`, `error`, `done`, `idle`).
  static ({Color fg, Color bg, Color effectiveBg}) harnessStatusBadge(
    String status, {
    required AetherColorPalette colors,
    required Brightness brightness,
    required Color surface,
    double? fillAlpha,
    double minContrast = wcagAaNormalText,
  }) {
    final isDark = brightness == Brightness.dark;
    final normalized = status.toLowerCase();
    final (preferredFg, baseFill, defaultAlpha) = switch (normalized) {
      'running' => (
          isDark ? const Color(0xFF34D399) : const Color(0xFF047857),
          isDark ? const Color(0xFF10B981) : const Color(0xFF059669),
          isDark ? 0.14 : 0.14,
        ),
      'waiting' => (
          isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
          isDark ? const Color(0xFFF59E0B) : const Color(0xFFD97706),
          isDark ? 0.14 : 0.14,
        ),
      'error' => (
          isDark ? const Color(0xFFFB7185) : const Color(0xFFBE123C),
          isDark ? const Color(0xFFF43F5E) : const Color(0xFFE11D48),
          isDark ? 0.14 : 0.14,
        ),
      'done' => (
          isDark ? const Color(0xFF60A5FA) : const Color(0xFF1D4ED8),
          isDark ? const Color(0xFF3B82F6) : const Color(0xFF2563EB),
          isDark ? 0.14 : 0.14,
        ),
      _ => (
          colors.onSurfaceVariant,
          colors.onSurface,
          0.08,
        ),
    };
    return tintedPill(
      accent: preferredFg,
      preferredFg: preferredFg,
      fillColor: baseFill,
      surface: surface,
      fillAlpha: fillAlpha ?? defaultAlpha,
      minContrast: minContrast,
    );
  }

  /// Theme-aware resolver for all 8 pure-Dart [FileTypeBadgeInfo] categories
  /// (`pdf`, `ppt`, `doc`, `sheet`, `image`, `text`, `archive`, `other`).
  ///
  /// Preserves each category's distinct semantic hue by adjusting HCT tone via
  /// [AetherColorMath.ensureContrast] against the composited tinted fill.
  static ({Color fg, Color bg, Color effectiveBg}) fileTypeBadge(
    FileTypeBadgeInfo badge, {
    required Color surface,
    double fillAlpha = 0.14,
    double minContrast = wcagAaNormalText,
  }) {
    final accent = Color(badge.colorValue);
    return tintedPill(
      accent: accent,
      surface: surface,
      fillAlpha: fillAlpha,
      minContrast: minContrast,
    );
  }
}
