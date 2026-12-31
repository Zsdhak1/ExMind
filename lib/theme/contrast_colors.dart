import 'package:aether_ui/aether_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../services/media_preview_service.dart';

/// Shared WCAG 2.2 AA contrast calibration helpers for ExMind pills, badges,
/// canvas annotations, and secondary/dimmed text.
///
/// Backed by [AetherColorMath.composite] and [AetherColorMath.ensureContrast]
/// so semantic hues are preserved via HCT tone adjustment while guaranteeing
/// readable foregrounds in both light and dark themes.
abstract final class ExMindContrast {
  static const double wcagAaNormalText = 4.5;

  /// Selects an AA-compliant foreground color on an opaque solid [background].
  static Color onSolid(
    Color background, {
    Color preferred = Colors.white,
    double minContrast = wcagAaNormalText,
  }) {
    final opaqueBg =
        background.a == 1 ? background : AetherColorMath.composite(background, Colors.white);
    return AetherColorMath.ensureContrast(preferred, opaqueBg, minContrast);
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
    return AetherColorMath.ensureContrast(foreground, effectiveBg, minContrast);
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
    final fg = AetherColorMath.ensureContrast(
      preferredFg ?? accent,
      effectiveBg,
      minContrast,
    );
    return (fg: fg, bg: bg, effectiveBg: effectiveBg);
  }

  /// Computes a visually secondary/muted ink by blending [base] at [alpha]
  /// onto [surface] and guarding the resulting opaque color with
  /// [AetherColorMath.ensureContrast] so it never drops below [minContrast].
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
    return AetherColorMath.ensureContrast(blended, surface, minContrast);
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
