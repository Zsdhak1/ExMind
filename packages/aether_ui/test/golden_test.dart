import 'package:aether_ui/aether_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('default surface and semantic tokens at both brightnesses', (
    tester,
  ) async {
    const key = ValueKey('palette');
    await tester.pumpWidget(
      Center(
        child: RepaintBoundary(
          key: key,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final brightness in Brightness.values)
                AetherTheme(
                  data: AetherThemeData(brightness: brightness),
                  child: Builder(
                    builder: (context) {
                      final c = AetherTheme.colorsOf(context);
                      return Row(
                        textDirection: TextDirection.ltr,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final color in [
                            c.surfaceContainerLowest,
                            c.surfaceContainerLow,
                            c.surfaceContainer,
                            c.surfaceContainerHigh,
                            c.surfaceContainerHighest,
                            c.primary,
                            c.info,
                            c.success,
                            c.warning,
                            c.error,
                          ])
                            SizedBox.square(
                              dimension: 36,
                              child: ColoredBox(color: color),
                            ),
                        ],
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    await expectLater(find.byKey(key), matchesGoldenFile('golden/palette.png'));
  });
}
