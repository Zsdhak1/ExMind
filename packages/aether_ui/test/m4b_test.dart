import 'dart:ui' as ui;

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('compact pages clip every push and pop frame', (t) async {
    const boundary = ValueKey('row');
    var show = false;
    await t.pumpWidget(
      MaterialApp(
        home: AetherTheme(
          data: AetherThemeData(),
          child: Center(
            child: RepaintBoundary(
              key: boundary,
              child: SizedBox(
                width: 760,
                height: 260,
                child: Row(
                  // Paint the sibling first so it cannot mask overflow from the pane.
                  textDirection: TextDirection.rtl,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Expanded(child: ColoredBox(color: Color(0xff330000))),
                    Expanded(
                      child: StatefulBuilder(
                        builder: (_, set) => AetherListDetailPane(
                          showDetail: show,
                          onBack: () => set(() => show = false),
                          list: GestureDetector(
                            onTap: () => set(() => show = true),
                            child: const ColoredBox(
                              color: Color(0xff00ff00),
                              child: Center(child: Text('List')),
                            ),
                          ),
                          detail: const ColoredBox(
                            color: Color(0xff0000ff),
                            child: Center(child: Text('Detail')),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final row = t.renderObject<RenderRepaintBoundary>(find.byKey(boundary));
    final back = find.byType(AetherIconButton);
    Future<void> check(String frame, {int? fill}) async {
      final pixels = (await t.runAsync(() async {
        final image = await row.toImage();
        try {
          return await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        } finally {
          image.dispose();
        }
      }))!;
      var leaks = 0;
      for (var y = 0; y < 260; y++) {
        for (var x = 380; x < 760; x++) {
          if (pixels.getUint32(4 * (760 * y + x)) != 0x330000ff) leaks++;
        }
      }
      expect(leaks, 0, reason: frame);
      if (fill != null) {
        for (final x in [0, 379]) {
          expect(pixels.getUint32(4 * (760 * 250 + x)), fill, reason: frame);
        }
      }
    }

    Future<void> transition(Finder trigger, List<int> times) async {
      await t.tap(trigger);
      await t.pump();
      var elapsed = 0;
      for (final ms in times) {
        await t.pump(Duration(milliseconds: ms - elapsed));
        elapsed = ms;
        final x = t.getTopLeft(find.byType(AetherPageStack)).dx;
        expect(t.getTopLeft(back).dx - x, inExclusiveRange(0, 380));
        await check('show=$show at ${ms}ms');
      }
      await t.pumpAndSettle();
      await check('settled show=$show', fill: show ? 0x0000ffff : 0x00ff00ff);
    }

    await transition(find.text('List'), [16, 60, 150]);
    expect(back, findsOneWidget);
    expect(find.text('Detail'), findsOneWidget);
    expect(find.text('List'), findsNothing);
    await transition(back, [16, 120, 300]);
    expect(find.text('List'), findsOneWidget);
    expect(find.text('Detail', skipOffstage: false), findsNothing);
    expect(back, findsNothing);
    // Reverse before the spring settles, while the back button is in motion.
    await t.tap(find.text('List'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    await t.tap(back);
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    await check('interrupted push');
    await t.pumpAndSettle();
    await check('reversed to list', fill: 0x00ff00ff);
    expect(find.text('Detail', skipOffstage: false), findsNothing);
  });
}
