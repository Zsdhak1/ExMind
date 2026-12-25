import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget frame(Widget child) {
  final data = AetherThemeData();
  return MaterialApp(
    theme: data.toThemeData(),
    home: AetherTheme(
      data: data,
      child: Material(child: child),
    ),
  );
}

void main() {
  testWidgets(
    'window reports geometry and routes captions, restore state and red hover',
    (tester) async {
      final backend = ValueNotifier(false);
      var min = 0, close = 0;
      late Rect max;
      late List<Rect> excluded;
      await tester.pumpWidget(
        frame(
          AetherWindow(
            backend: backend,
            titleBarBuilder: (_) => AetherTitleBar(
              leading: const SizedBox(width: 50, height: 20),
              maximized: backend.value,
              onMinimize: () => min++,
              onToggleMaximize: () => backend.value = !backend.value,
              onClose: () => close++,
              onHitRegionsChanged: (height, button, rects, dpr) {
                expect(height, 38);
                max = button;
                excluded = rects;
              },
            ),
            body: const Text('Body'),
          ),
        ),
      );
      expect(find.byType(AetherOverlayHost), findsOneWidget);
      expect(max, const Rect.fromLTWH(708, 0, 46, 38));
      expect(excluded.length, 4);
      await tester.tapAt(const Offset(683, 20));
      await tester.pump();
      await tester.tapAt(max.center);
      await tester.pump();
      expect(min, 1);
      expect(backend.value, isTrue);
      expect(find.bySemanticsLabel('Restore'), findsOneWidget);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(200, 100));
      await mouse.moveTo(const Offset(775, 19));
      await tester.pumpAndSettle();
      expect(
        find.byWidgetPredicate(
          (w) => w is ColoredBox && w.color == const Color(0xffc42b1c),
        ),
        findsOneWidget,
      );
      await mouse.down(const Offset(775, 19));
      await mouse.up();
      await tester.pumpAndSettle();
      expect(close, 1);
      await mouse.removePointer();
      await tester.pumpWidget(const SizedBox());
      backend.dispose();
    },
  );
  testWidgets('drag threshold and double click on empty title area', (
    tester,
  ) async {
    var drag = 0, toggle = 0;
    await tester.pumpWidget(
      frame(
        AetherWindow(
          titleBar: AetherTitleBar(
            onStartDrag: () => drag++,
            onToggleMaximize: () => toggle++,
          ),
          body: const SizedBox(),
        ),
      ),
    );
    const p = Offset(300, 20);
    await tester.tapAt(p);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(p);
    expect(toggle, 1);
    final g = await tester.startGesture(p);
    await g.moveBy(const Offset(3, 0));
    expect(drag, 0);
    await g.moveBy(const Offset(1, 0));
    await g.moveBy(const Offset(10, 0));
    await g.up();
    expect(drag, 1);
    await tester.pump(const Duration(milliseconds: 350));
  });
  for (var n = 1; n <= 4; n++) {
    testWidgets('record $n chords and render keycaps', (tester) async {
      List<String>? value;
      await tester.pumpWidget(
        frame(
          Center(
            child: AetherKeySequenceInput(
              maxChordLength: n,
              onChanged: (v) => value = v,
            ),
          ),
        ),
      );
      await tester.tap(find.byType(AetherKeySequenceInput));
      await tester.pump();
      final mods = [
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.shiftLeft,
        LogicalKeyboardKey.altLeft,
        LogicalKeyboardKey.metaLeft,
      ];
      for (final mod in mods.take(n)) {
        await tester.sendKeyDownEvent(mod);
        expect(value, isNull);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
        await tester.sendKeyUpEvent(mod);
      }
      await tester.pump();
      expect(value, ['Ctrl+K', 'Shift+K', 'Alt+K', 'Meta+K'].take(n).toList());
      expect(find.byType(AetherKbd), findsNWidgets(n));
    });
  }
  testWidgets(
    'cancel preserves value, timeout checks conflict and idle Backspace clears',
    (tester) async {
      await tester.pumpWidget(
        frame(
          Center(
            child: AetherKeySequenceInput(
              maxChordLength: 4,
              initialValue: const ['A'],
              conflictChecker: (v) => v.contains('K') ? 'Reserved' : null,
            ),
          ),
        ),
      );
      final input = find.byType(AetherKeySequenceInput);
      await tester.tap(input);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(find.text('A'), findsOneWidget);
      await tester.tap(input);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.pump(const Duration(milliseconds: 1300));
      await tester.pumpAndSettle();
      expect(find.text('Reserved'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pump();
      expect(find.byType(AetherKbd), findsNothing);
      expect(find.text('Reserved'), findsNothing);
    },
  );
  testWidgets('browse, allowlist, rejection, deduplication and removal', (
    tester,
  ) async {
    final zone = GlobalKey<AetherDropZoneState>();
    List<String>? rejected;
    await tester.pumpWidget(
      frame(
        Center(
          child: AetherDropZone(
            key: zone,
            acceptedExtensions: const ['.png', 'svg'],
            onBrowse: () => zone.currentState!.onFilesDropped([
              'a.PNG',
              'b.zip',
              'a.PNG',
              'c.svg',
            ]),
            onRejected: (v) => rejected = v,
          ),
        ),
      ),
    );
    await tester.tap(find.textContaining('browse'));
    await tester.pumpAndSettle();
    expect(rejected, ['b.zip']);
    expect(zone.currentState!.files, ['a.PNG', 'c.svg']);
    expect(find.textContaining('b.zip'), findsOneWidget);
    await tester.tap(find.byTooltip('Remove a.PNG'));
    await tester.pumpAndSettle();
    expect(zone.currentState!.files, ['c.svg']);
  });
  testWidgets('drag target activates bloom and delivers files', (tester) async {
    final zone = GlobalKey<AetherDropZoneState>();
    await tester.pumpWidget(
      frame(
        Column(
          children: [
            const Draggable<List<String>>(
              data: ['a.pdf'],
              feedback: Text('file'),
              child: Text('Drag'),
            ),
            const SizedBox(height: 50),
            AetherDropZone(key: zone),
          ],
        ),
      ),
    );
    final g = await tester.startGesture(tester.getCenter(find.text('Drag')));
    await g.moveBy(const Offset(0, 32));
    await tester.pump();
    await g.moveTo(tester.getCenter(find.byType(AetherDropZone)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(zone.currentState!.dragOver, isTrue);
    expect(find.text('Release to add files'), findsOneWidget);
    expect(
      tester
          .widgetList<Transform>(
            find.descendant(
              of: find.byType(AetherDropZone),
              matching: find.byType(Transform),
            ),
          )
          .any((w) => w.transform.entry(0, 0) > 1),
      isTrue,
    );
    await g.up();
    await tester.pumpAndSettle();
    expect(zone.currentState!.dragOver, isFalse);
    expect(zone.currentState!.files, ['a.pdf']);
  });

  testWidgets(
    'AetherTitleBar scales hit regions and uses View DPR despite MediaQuery override',
    (tester) async {
      tester.view.devicePixelRatio = 1.5;
      tester.view.physicalSize = const Size(1200, 900);
      addTearDown(tester.view.reset);

      double? reportedHeight, reportedDpr;
      Rect? reportedMax;
      await tester.pumpWidget(
        frame(
          MediaQuery(
            data: const MediaQueryData(devicePixelRatio: 3.0),
            child: Transform.scale(
              scale: 1.25,
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 600,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: AetherTitleBar(
                    onHitRegionsChanged: (h, max, rects, dpr) {
                      reportedHeight = h;
                      reportedMax = max;
                      reportedDpr = dpr;
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(reportedDpr, closeTo(1.5, .001));
      expect(reportedHeight, closeTo(38 * 1.25, .1));
      expect(reportedMax!.height, closeTo(38 * 1.25, .1));
      expect(reportedMax!.width, closeTo(46 * 1.25, .1));
    },
  );

  testWidgets(
    'AetherWindowHitScope collects scaled regions and clears on route push',
    (tester) async {
      double reportedHeight = -1;
      Rect reportedMax = Rect.zero;
      List<Rect> reportedRects = const [];
      int reports = 0;
      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navKey,
          home: AetherTheme(
            data: AetherThemeData(),
            child: AetherWindowHitScope(
              onHitRegionsChanged: (h, max, rects, _) {
                reportedHeight = h;
                reportedMax = max;
                reportedRects = rects;
                reports++;
              },
              child: Align(
                alignment: Alignment.topLeft,
                child: Transform.scale(
                  scale: 1.2,
                  alignment: Alignment.topLeft,
                  child: AetherWindowDragArea(
                    child: SizedBox(
                      height: 44,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AetherWindowInteractive(
                            child: const SizedBox(width: 80, height: 32),
                          ),
                          AetherWindowInteractive.maximizeButton(
                            child: const SizedBox(width: 40, height: 32),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(reports, greaterThan(0));
      expect(reportedHeight, closeTo(44 * 1.2, .1));
      expect(reportedRects, hasLength(2));
      expect(reportedMax.width, closeTo(40 * 1.2, .1));

      navKey.currentState!.push<void>(
        MaterialPageRoute<void>(builder: (_) => const SizedBox()),
      );
      await tester.pumpAndSettle();
      expect(reportedHeight, 0);
      expect(reportedRects, isEmpty);
      expect(reportedMax, Rect.zero);

      navKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(reportedHeight, closeTo(44 * 1.2, .1));
      expect(reportedRects, hasLength(2));
    },
  );

  testWidgets(
    'AetherTitleBar leadingInteractive=false, inactive dimming, and external maximize state',
    (tester) async {
      var drag = 0;
      late List<Rect> excluded;
      await tester.pumpWidget(
        frame(
          AetherWindow(
            titleBar: AetherTitleBar(
              leading: const SizedBox(
                width: 80,
                height: 24,
                child: Text('App'),
              ),
              leadingInteractive: false,
              active: false,
              maximizeHovered: true,
              maximizePressed: true,
              onStartDrag: () => drag++,
              onHitRegionsChanged: (_, _, rects, _) => excluded = rects,
            ),
            body: const SizedBox(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(excluded.length, 3);
      final opacity = tester.widget<Opacity>(
        find.descendant(
          of: find.byType(AetherTitleBar),
          matching: find.byType(Opacity),
        ),
      );
      expect(opacity.opacity, closeTo(0.65, .001));
      final g = await tester.startGesture(const Offset(24, 19));
      await g.moveBy(const Offset(10, 0));
      await g.up();
      expect(drag, 1);
      final c = AetherThemeData().colors.onSurface;
      expect(
        find.byWidgetPredicate(
          (w) => w is ColoredBox && w.color == c.withValues(alpha: 0.12),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'dual-route AetherWindowHitScope push/pop does not clobber top route regions',
    (tester) async {
      double reportedHeight = -1;
      List<Rect> reportedRects = const [];
      final navKey = GlobalKey<NavigatorState>();
      void onRegions(double h, Rect _, List<Rect> rects, double _) {
        reportedHeight = h;
        reportedRects = rects;
      }

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navKey,
          home: AetherTheme(
            data: AetherThemeData(),
            child: AetherWindowHitScope(
              titleBarHeight: 40,
              onHitRegionsChanged: onRegions,
              child: const Align(
                alignment: Alignment.topLeft,
                child: AetherWindowInteractive(
                  child: SizedBox(width: 60, height: 30),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(reportedHeight, closeTo(40, .1));
      expect(reportedRects, hasLength(1));

      navKey.currentState!.push<void>(
        MaterialPageRoute<void>(
          builder: (_) => AetherTheme(
            data: AetherThemeData(),
            child: AetherWindowHitScope(
              titleBarHeight: 52,
              onHitRegionsChanged: onRegions,
              child: const Align(
                alignment: Alignment.topLeft,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AetherWindowInteractive(
                      child: SizedBox(width: 40, height: 30),
                    ),
                    AetherWindowInteractive(
                      child: SizedBox(width: 40, height: 30),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(reportedHeight, closeTo(52, .1));
      expect(reportedRects, hasLength(2));

      navKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(reportedHeight, closeTo(40, .1));
      expect(reportedRects, hasLength(1));
    },
  );
}
