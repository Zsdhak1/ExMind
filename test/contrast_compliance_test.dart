import 'dart:io';

import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/canvas/node_card.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/theme/node_palette.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Color _parseHex(String hex) {
  final cleaned = hex.trim().replaceAll('#', '');
  return Color(int.parse('FF$cleaned', radix: 16));
}

void main() {
  group('WCAG 2.2 AA contrast compliance', () {
    test('all 6 ExMind light accent presets achieve >= 4.5:1 on #F4F5F7', () {
      const lightSurface = Color(0xFFF4F5F7);
      expect(AppTheme.accentPresets.length, 6);
      expect(AppTheme.defaultSeed, AppTheme.accentPresets.first.color);

      for (final preset in AppTheme.accentPresets) {
        final ratio = AetherColorMath.contrastRatio(preset.color, lightSurface);
        expect(
          ratio,
          greaterThanOrEqualTo(4.5),
          reason:
              'Preset ${preset.name} (${NodePalette.colorToHex(preset.color)}) '
              'has contrast ${ratio.toStringAsFixed(2)}:1 on #F4F5F7',
        );
      }
    });

    test(
      'AetherPaletteEngine enforces outline >= 4.5:1 and outlineVariant >= 3.0:1',
      () {
        final engine = AetherPaletteEngine();
        for (final preset in AppTheme.accentPresets) {
          for (final brightness in Brightness.values) {
            final palette = engine.generate(
              seedColor: preset.color,
              brightness: brightness,
              variant: DynamicSchemeVariant.neutral,
            );
            for (final (bgName, bg) in [
              ('surface', palette.surface),
              ('surfaceContainerHigh', palette.surfaceContainerHigh),
            ]) {
              expect(
                AetherColorMath.contrastRatio(palette.outline, bg),
                greaterThanOrEqualTo(4.5),
                reason: '${preset.name} ${brightness.name} outline/$bgName',
              );
              expect(
                AetherColorMath.contrastRatio(palette.outlineVariant, bg),
                greaterThanOrEqualTo(3.0),
                reason:
                    '${preset.name} ${brightness.name} outlineVariant/$bgName',
              );
            }
          }
        }
      },
    );

    test(
      'collapse badge dynamic ink meets >= 4.5:1 for all Dawn, Code, Pastel, and scheme fills',
      () {
        for (final scheme in NodePalette.colorSchemes) {
          for (final branchColor in scheme.branchColors) {
            final ink = AetherColorMath.ensureContrast(
              Colors.white,
              branchColor,
              4.5,
            );
            expect(
              AetherColorMath.contrastRatio(ink, branchColor),
              greaterThanOrEqualTo(4.5),
              reason:
                  'Scheme ${scheme.id} branch ${NodePalette.colorToHex(branchColor)}',
            );
          }
        }
        for (final rainbow in NodePalette.rainbowPalettes) {
          for (final branchColor in rainbow.colors) {
            final ink = AetherColorMath.ensureContrast(
              Colors.white,
              branchColor,
              4.5,
            );
            expect(
              AetherColorMath.contrastRatio(ink, branchColor),
              greaterThanOrEqualTo(4.5),
              reason:
                  'Rainbow ${rainbow.id} branch ${NodePalette.colorToHex(branchColor)}',
            );
          }
        }
      },
    );

    testWidgets(
      'completed task NodeCard keeps strikethrough and >= 4.5:1 contrast in light and dark modes',
      (tester) async {
        final node = MindNode(
          id: 'task_done_1',
          title: 'Completed task title',
          isTask: true,
          isDone: true,
        );
        const canvasStyle = CanvasStyle();

        for (final brightness in Brightness.values) {
          final isDark = brightness == Brightness.dark;
          final aetherData = AppTheme.aetherData(brightness: brightness);
          final surfaceBase = isDark ? const Color(0xFF1A2230) : Colors.white;
          final accent = AppTheme.defaultSeed;
          final expectedBg = Color.alphaBlend(
            accent.withValues(alpha: isDark ? 0.2 : 0.095),
            surfaceBase,
          );

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.enhanceMaterialTheme(aetherData.toThemeData()),
              builder: (context, child) => AetherTheme(
                data: aetherData,
                child: AetherOverlayHost(child: child!),
              ),
              home: Scaffold(
                body: Center(
                  child: NodeCard(
                    node: node,
                    depth: 1,
                    accentColor: accent,
                    canvasStyle: canvasStyle,
                    progress: const TaskProgress(done: 1, total: 1),
                    hiddenDescendantCount: 0,
                    isSelected: false,
                    isEditing: false,
                    isDimmed: false,
                    isBeingDragged: false,
                    onTap: () {},
                    onDoubleTap: () {},
                    onToggleDone: () {},
                    onToggleCollapse: () {},
                    onCommitEdit: (_) {},
                    onCancelEdit: () {},
                    onContextAction: (_) {},
                    onDragStart: (_) {},
                    onDragUpdate: (_) {},
                    onDragEnd: () {},
                    onDragCancel: () {},
                  ),
                ),
              ),
            ),
          );

          final textWidget = tester.widget<Text>(
            find.text('Completed task title'),
          );
          final style = textWidget.style!;
          expect(style.decoration, TextDecoration.lineThrough);
          expect(style.color, isNotNull);
          expect(
            AetherColorMath.contrastRatio(style.color!, expectedBg),
            greaterThanOrEqualTo(4.5),
            reason: 'Completed task contrast in ${brightness.name} mode',
          );
        }
      },
    );

    test('web/index.html splash CSS tokens meet WCAG 2.2 AA contrast', () {
      final html = File('web/index.html').readAsStringSync();
      final rootBlock = RegExp(
        r':root\s*\{([^}]*)\}',
        dotAll: true,
      ).firstMatch(html)!.group(1)!;
      final darkBlock = RegExp(
        r':root\[data-theme="dark"\]\s*\{([^}]*)\}',
        dotAll: true,
      ).firstMatch(html)!.group(1)!;

      String token(String block, String name) =>
          RegExp('$name:\\s*([^;]+);').firstMatch(block)!.group(1)!.trim();

      final lightSurface = _parseHex(token(rootBlock, '--tide-surface'));
      final lightPct = _parseHex(token(rootBlock, '--tide-pct'));
      final lightTrackHex = token(rootBlock, '--tide-track');
      expect(lightTrackHex.startsWith('#'), isTrue);
      final lightTrack = _parseHex(lightTrackHex);

      expect(
        AetherColorMath.contrastRatio(lightPct, lightSurface),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        AetherColorMath.contrastRatio(lightTrack, lightSurface),
        greaterThanOrEqualTo(3.0),
      );

      final darkSurface = _parseHex(token(darkBlock, '--tide-surface'));
      final darkPct = _parseHex(token(darkBlock, '--tide-pct'));
      final darkTrackHex = token(darkBlock, '--tide-track');
      expect(darkTrackHex.startsWith('#'), isTrue);
      final darkTrack = _parseHex(darkTrackHex);

      expect(
        AetherColorMath.contrastRatio(darkPct, darkSurface),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        AetherColorMath.contrastRatio(darkTrack, darkSurface),
        greaterThanOrEqualTo(3.0),
      );
    });
  });
}
