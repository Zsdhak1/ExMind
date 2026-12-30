import 'dart:ui';

import 'package:aether_ui/aether_ui.dart';

/// Deterministic WCAG 2.2 AA contrast resolver for mind map nodes and rich bodies.
///
/// Backed by [AetherColorMath.contrastRatio], [AetherColorMath.composite], and
/// [AetherColorMath.ensureContrast] with O(1) fast paths to stay lightweight
/// inside `build` when rendering hundreds of nodes.
abstract final class NodeContrast {
  static const Color darkInk = Color(0xFF0F172A);
  static const Color lightInk = Color(0xFFFFFFFF);
  static const double minTextContrast = 4.5;
  static const double minGraphicalContrast = 3.0;

  /// Picks between [darkInk] (`#0F172A`) and [lightInk] (`#FFFFFF`) by higher
  /// contrast ratio against opaque [background], then passes the winner through
  /// [AetherColorMath.ensureContrast] so mid-tone fills also meet [minContrast].
  static Color resolveOnColor(
    Color background, {
    double minContrast = minTextContrast,
  }) {
    final darkRatio = AetherColorMath.contrastRatio(darkInk, background);
    final lightRatio = AetherColorMath.contrastRatio(lightInk, background);
    final winner = darkRatio >= lightRatio ? darkInk : lightInk;
    return AetherColorMath.ensureContrast(winner, background, minContrast);
  }

  /// Ensures [foreground] meets [minContrast] (default 4.5:1) against opaque
  /// [background], returning [foreground] unchanged when it already passes.
  static Color ensureTextContrast(
    Color foreground,
    Color background, {
    double minContrast = minTextContrast,
  }) {
    return AetherColorMath.ensureContrast(foreground, background, minContrast);
  }

  /// Ensures graphical UI elements (such as checkboxes and borders) meet
  /// [minContrast] (default 3.0:1) against opaque [background].
  static Color ensureGraphicalContrast(
    Color foreground,
    Color background, {
    double minContrast = minGraphicalContrast,
  }) {
    return AetherColorMath.ensureContrast(foreground, background, minContrast);
  }

  /// Resolves a muted/secondary ink derived from [ink] against opaque
  /// [background], keeping translucency [alpha] when it still meets
  /// [minContrast], otherwise falling back to opaque [ink] or
  /// [AetherColorMath.ensureContrast].
  static Color resolveMutedInk(
    Color ink,
    Color background, {
    double alpha = 0.85,
    double minContrast = minTextContrast,
  }) {
    final translucent = ink.withValues(alpha: alpha);
    if (AetherColorMath.contrastRatio(translucent, background) >= minContrast) {
      return translucent;
    }
    if (AetherColorMath.contrastRatio(ink, background) >= minContrast) {
      return ink;
    }
    return AetherColorMath.ensureContrast(ink, background, minContrast);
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
}
