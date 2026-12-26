import 'dart:async';
import 'dart:math' as math;

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget app(Widget child, {bool touch = false}) => MaterialApp(
  home: AetherTheme(
    data: AetherThemeData(
      modality: touch ? AetherInputModality.touch : AetherInputModality.mouse,
    ),
    child: AetherOverlayHost(
      child: Scaffold(body: Center(child: child)),
    ),
  ),
);
Widget trigger(BuildContext context, VoidCallback open) =>
    TextButton(onPressed: open, child: const Text('Open'));
Future<void> open(WidgetTester t, Widget sheet) async {
  await t.pumpWidget(app(sheet));
  await t.tap(find.text('Open'));
  await t.pumpAndSettle();
}

const actions = AetherActionSheet(
  trigger: trigger,
  items: [
    AetherActionSheetItem('Select'),
    AetherActionSheetItem('Locked', disabled: true),
    AetherActionSheetItem(
      'Delete',
      destructive: true,
      icon: AetherIcons.delete,
      subtitle: 'Remove track',
    ),
  ],
);
AetherBottomSheet bottom({
  AetherSheetDetent initial = AetherSheetDetent.peek,
  bool dismissible = true,
  Widget? list,
}) => AetherBottomSheet(
  trigger: trigger,
  initialDetent: initial,
  dismissible: dismissible,
  header: const Text('Header'),
  child: list ?? const SizedBox.expand(),
);
double top(WidgetTester t) => t.getTopLeft(find.text('Header')).dy - 28;
Future<TestGesture> drag(WidgetTester t, Offset at, double dy) async {
  final g = await t.startGesture(at);
  await g.moveBy(Offset(0, dy.sign * 20));
  await g.moveBy(Offset(0, dy - dy.sign * 20));
  await t.pump();
  return g;
}

void main() {
  testWidgets('v76 destructive hover fades in place', (t) async {
    await open(t, actions);
    final hover = t
        .widget<AetherHoverIndicatorLayer>(
          find.byType(AetherHoverIndicatorLayer),
        )
        .controller;
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(t.getCenter(find.text('Delete')));
    await t.pumpAndSettle();
    expect(hover.hoveredIndex, 2);
    expect(hover.opacity, greaterThan(.98));
    final r = hover.rect!;
    expect(r.top, greaterThan(100));
    await mouse.moveTo(const Offset(8, 8));
    for (final ms in [32, 60, 600]) {
      await t.pump(Duration(milliseconds: ms));
      expect((hover.rect!.top - r.top).abs(), lessThan(2));
      expect(hover.rect!.height, r.height);
      expect(hover.lastValidTone, AetherHoverTone.destructive);
    }
    expect(hover.opacity, lessThan(.02));
    await mouse.removePointer();
  });
  testWidgets(
    'action exponential resistance, spring return and pull dismissal',
    (t) async {
      await open(t, actions);
      final cancel = find.text('Cancel');
      final y = t.getCenter(cancel);
      final g = await drag(t, y, -140);
      expect(
        t.getCenter(cancel).dy - y.dy,
        closeTo(-32 * (1 - math.exp(-1)), .1),
      );
      await g.up();
      await t.pumpAndSettle();
      expect(t.getCenter(cancel), y);
      await (await drag(t, y, 66)).up();
      await t.pumpAndSettle();
      expect(cancel, findsNothing);
    },
  );
  testWidgets('three detents, nearest spring and upper resistance', (t) async {
    await open(t, bottom());
    expect(top(t), 408);
    Future<void> snap(double dy, double y) async {
      final g = await drag(t, t.getCenter(find.text('Header')), dy);
      await t.pump(const Duration(milliseconds: 350));
      await g.up();
      await t.pumpAndSettle();
      expect(top(t), closeTo(y, .1));
    }

    await snap(-94, 264);
    await snap(-140, 60);
    final g = await drag(t, t.getCenter(find.text('Header')), -260);
    expect(60 - top(t), closeTo(28 * (1 - math.exp(-260 / 140)), .1));
    await g.up();
    await t.pumpAndSettle();
    await snap(130, 264);
    await snap(100, 408);
  });
  testWidgets('locked peek retains quarter travel capped at 40', (t) async {
    await open(t, bottom(dismissible: false));
    final g = await drag(t, t.getCenter(find.text('Header')), 100);
    expect(top(t), 433);
    await g.moveBy(const Offset(0, 100));
    await t.pump();
    expect(top(t), 448);
    await g.up();
    await t.pumpAndSettle();
    expect(top(t), 408);
  });
  testWidgets('peek slow pull rebounds, 72 dismisses', (t) async {
    await open(t, bottom());
    for (final dy in [50.0, 72.0]) {
      final g = await drag(t, t.getCenter(find.text('Header')), dy);
      await t.pump(const Duration(milliseconds: 400));
      await g.up();
      await t.pumpAndSettle();
      expect(find.text('Header'), dy == 50 ? findsOneWidget : findsNothing);
    }
  });
  testWidgets('nested scroll hands only overscroll to sheet', (t) async {
    final c = ScrollController();
    addTearDown(c.dispose);
    await open(
      t,
      bottom(
        initial: AetherSheetDetent.full,
        list: ListView(
          controller: c,
          physics: const ClampingScrollPhysics(),
          children: const [SizedBox(height: 1600)],
        ),
      ),
    );
    await t.drag(find.byType(ListView), const Offset(0, -120));
    await t.pumpAndSettle();
    expect(c.offset, greaterThan(50));
    expect(top(t), 60);
    c.jumpTo(90);
    await t.pump();
    final g = await drag(t, const Offset(400, 200), 60);
    expect(c.offset, greaterThan(0));
    expect(top(t), 60);
    await g.moveBy(const Offset(0, 200));
    await t.pump();
    expect(c.offset, 0);
    expect(top(t), greaterThan(180));
    await g.up();
    await t.pumpAndSettle();
    expect(top(t), closeTo(264, .001));
  });
  testWidgets('push spring and system back pop inner page', (t) async {
    final c = AetherPageStackController(const Center(child: Text('First')));
    addTearDown(c.dispose);
    await t.pumpWidget(app(AetherPageStack(controller: c)));
    c.push(const Center(child: Text('Second')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 80));
    expect(t.getCenter(find.text('Second')).dx, greaterThan(400));
    await t.pumpAndSettle();
    expect(find.text('First'), findsNothing);
    expect(await t.binding.handlePopRoute(), isTrue);
    await t.pumpAndSettle();
    expect(c.depth, 1);
    expect(find.text('First'), findsOneWidget);
  });
  testWidgets('master detail changes at 600, back affordance', (t) async {
    bool shown = true;
    Widget pane(double w) => app(
      SizedBox(
        width: w,
        child: StatefulBuilder(
          builder: (_, set) => AetherListDetailPane(
            list: const Text('List'),
            detail: const Text('Detail'),
            showDetail: shown,
            onBack: () => set(() => shown = false),
          ),
        ),
      ),
    );
    await t.pumpWidget(pane(600));
    expect(find.text('List'), findsOneWidget);
    expect(find.text('Detail'), findsOneWidget);
    await t.pumpWidget(pane(599));
    expect(find.text('List'), findsNothing);
    await t.tap(find.byType(AetherIconButton));
    await t.pumpAndSettle();
    expect(find.text('Detail'), findsNothing);
    expect(find.text('List'), findsOneWidget);
  });
  testWidgets('swipe tray threshold and vertical arena', (t) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    int full = 0;
    await t.pumpWidget(
      app(
        ListView(
          controller: scroll,
          children: [
            AetherSwipeListItem(
              leadingActions: const [Text('Read')],
              trailingActions: const [Text('Save')],
              onFullTrailing: () => full++,
              child: const SizedBox(height: 90, child: Text('Row')),
            ),
            const SizedBox(height: 1200),
          ],
        ),
      ),
    );
    final row = find.text('Row');
    await t.drag(row, const Offset(4, -100));
    await t.pumpAndSettle();
    expect(scroll.offset, greaterThan(0));
    expect(find.text('Read'), findsNothing);
    scroll.jumpTo(0);
    await t.pump();
    final count = AetherHaptics.shared.count;
    await t.drag(row, const Offset(60, 0));
    await t.pumpAndSettle();
    expect(t.getTopLeft(row).dx, 74);
    expect(AetherHaptics.shared.count, count + 1);
    await t.dragFrom(const Offset(730, 44), const Offset(-690, 0));
    await t.pumpAndSettle();
    expect(full, 1);
    expect(t.getTopLeft(row).dx, 0);
  });
  testWidgets('refresh arms once and settles on completion', (t) async {
    final done = Completer<void>();
    int calls = 0;
    await t.pumpWidget(
      app(
        AetherPullToRefresh(
          onRefresh: () {
            calls++;
            return done.future;
          },
          child: ListView(children: const [Text('Start')]),
        ),
      ),
    );
    await t.drag(find.byType(ListView), const Offset(0, 42));
    await t.pumpAndSettle();
    expect(calls, 0);
    await t.drag(find.byType(ListView), const Offset(0, 150));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(calls, 1);
    expect(
      t.widget<AetherBusyIndicator>(find.byType(AetherBusyIndicator)).running,
      isTrue,
    );
    done.complete();
    await t.pumpAndSettle();
    expect(t.getTopLeft(find.text('Start')).dy, 0);
  });
  testWidgets('wheel geometry fade, snap, one tick per selection', (t) async {
    final changed = <int>[];
    await t.pumpWidget(
      app(
        AetherWheelPicker(
          items: List.generate(12, (i) => '$i'),
          initialIndex: 5,
          onChanged: changed.add,
        ),
      ),
    );
    final wheel = find.byType(ListWheelScrollView);
    expect(t.getSize(wheel).height, 190);
    expect(t.widget<ListWheelScrollView>(wheel).itemExtent, 38);
    final far = find.text('3');
    expect(
      t
          .widgetList<Opacity>(
            find.ancestor(of: far, matching: find.byType(Opacity)),
          )
          .first
          .opacity,
      closeTo(.32, .001),
    );
    expect(
      t
          .widgetList<Transform>(
            find.ancestor(of: far, matching: find.byType(Transform)),
          )
          .first
          .transform
          .entry(0, 0),
      closeTo(.84, .001),
    );
    final count = AetherHaptics.shared.count;
    await t.drag(wheel, const Offset(0, -100));
    await t.pumpAndSettle();
    expect(changed, isNotEmpty);
    expect(AetherHaptics.shared.count, count + changed.length);
    expect(
      t.widget<ListWheelScrollView>(wheel).controller!.offset,
      closeTo(changed.last * 38, 1 / t.view.devicePixelRatio),
    );
  });

  testWidgets('wheel distant opacity floor and tabular figures', (t) async {
    await t.pumpWidget(
      app(
        AetherWheelPicker(
          items: List.generate(11, (i) => '$i'),
          initialIndex: 5,
          visibleRows: 7,
        ),
      ),
    );
    expect(
      t
          .widgetList<Opacity>(
            find.ancestor(of: find.text('2'), matching: find.byType(Opacity)),
          )
          .first
          .opacity,
      .28,
    );
    expect(
      t.widget<Text>(find.text('5')).style!.fontFeatures,
      contains(const FontFeature.tabularFigures()),
    );
  });
  testWidgets('quick flick closes peek and action sheet', (t) async {
    await open(t, bottom());
    await (await drag(t, t.getCenter(find.text('Header')), 28)).up();
    await t.pumpAndSettle();
    expect(find.text('Header'), findsNothing);
    await open(t, actions);
    await (await drag(t, t.getCenter(find.text('Cancel')), 24)).up();
    await t.pumpAndSettle();
    expect(find.text('Cancel'), findsNothing);
  });
  testWidgets('sheet follows live scoped colors and safe area', (t) async {
    final seed = ValueNotifier(Colors.blue);
    addTearDown(seed.dispose);
    Color? read;
    await t.pumpWidget(
      app(
        ValueListenableBuilder(
          valueListenable: seed,
          builder: (_, value, _) => AetherThemeScope(
            accentSeed: value,
            child: AetherBottomSheet(
              trigger: trigger,
              footer: const Text('Footer'),
              child: Builder(
                builder: (context) {
                  read = AetherTheme.colorsOf(context).primary;
                  return const Text('Scoped');
                },
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    final before = read;
    expect(before, isNotNull);
    seed.value = Colors.red;
    await t.pumpAndSettle();
    expect(read, isNot(before));
    expect(find.text('Footer'), findsOneWidget);
    t.view.padding = const FakeViewPadding(bottom: 30);
    addTearDown(t.view.resetPadding);
    await t.pumpAndSettle();
    expect(t.getBottomLeft(find.text('Footer')).dy, closeTo(590, .01));
  });
  testWidgets('action duration, disabled item and cancel', (t) async {
    final c = AetherOverlayController();
    var cancelled = false;
    await t.pumpWidget(
      app(
        AetherActionSheet(
          trigger: trigger,
          controller: c,
          items: actions.items,
          onCancel: () => cancelled = true,
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 120));
    expect(c.progress.value, inExclusiveRange(0, 1));
    await t.pump(const Duration(milliseconds: 120));
    expect(c.progress.value, 1);
    await t.tap(find.text('Locked'));
    await t.pumpAndSettle();
    expect(c.isOpen, isTrue);
    await t.tap(find.text('Cancel'));
    await t.pump();
    expect(cancelled, isTrue);
    await t.pump(const Duration(milliseconds: 164));
    expect(c.progress.value, greaterThan(0));
    await t.pump(const Duration(milliseconds: 1));
    expect(c.isOpen, isFalse);
  });
  testWidgets('offscreen refresh suspends spinner without losing the future', (
    t,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final done = Completer<void>();
    await t.pumpWidget(
      app(
        SingleChildScrollView(
          controller: scroll,
          child: Column(
            children: [
              SizedBox(
                height: 220,
                child: AetherPullToRefresh(
                  onRefresh: () => done.future,
                  child: ListView(children: const [Text('Refresh')]),
                ),
              ),
              const SizedBox(height: 1200),
            ],
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.drag(find.byType(ListView), const Offset(0, 150));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    bool spins() =>
        t.widget<AetherBusyIndicator>(find.byType(AetherBusyIndicator)).running;
    expect(spins(), isTrue);
    scroll.jumpTo(700);
    await t.pump();
    await t.pump();
    expect(spins(), isFalse);
    scroll.jumpTo(0);
    await t.pump();
    await t.pump();
    expect(spins(), isTrue);
    done.complete();
    await t.pumpAndSettle();
    expect(find.byType(AetherExpressiveShape), findsNothing);
  });
  const slides = [Text('One'), Text('Two'), Text('Three')];
  testWidgets('horizontal carousel yields vertical drag to list', (t) async {
    final scroll = ScrollController(), pages = PageController();
    addTearDown(scroll.dispose);
    addTearDown(pages.dispose);
    await t.pumpWidget(
      app(
        ListView(
          controller: scroll,
          children: [
            SizedBox(
              height: 300,
              child: AetherCarousel(controller: pages, children: slides),
            ),
            const SizedBox(height: 1200),
          ],
        ),
      ),
    );
    await t.drag(find.byType(PageView), const Offset(6, -110));
    await t.pumpAndSettle();
    expect(scroll.offset, greaterThan(70));
    expect(pages.page, 0);
    scroll.jumpTo(0);
    await t.pump();
    await t.drag(find.byType(PageView), const Offset(-550, 6));
    await t.pumpAndSettle();
    expect(pages.page, 1);
    expect(scroll.offset, 0);
  });
  testWidgets('page and capsule morph, touch hides arrows', (t) async {
    final c = PageController();
    addTearDown(c.dispose);
    await t.pumpWidget(
      app(
        Column(
          children: [
            Expanded(
              child: AetherCarousel(controller: c, children: slides),
            ),
            AetherPageIndicator(count: 3, controller: c),
          ],
        ),
      ),
    );
    expect(find.byType(AetherIconButton), findsNWidgets(2));
    final dots = find.descendant(
      of: find.byType(AetherPageIndicator),
      matching: find.byType(Container),
    );
    expect(t.getSize(dots.first).width, 22);
    await t.tapAt(t.getCenter(dots.at(1)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 150));
    await t.pump(const Duration(milliseconds: 45));
    expect(t.getSize(dots.at(1)).width, inExclusiveRange(7, 22));
    await t.pumpAndSettle();
    expect(c.page, 1);
    expect(t.getSize(dots.at(1)).width, 22);
    expect(find.byType(AetherIconButton), findsNothing);
    await t.drag(find.byType(PageView), const Offset(-520, 0));
    await t.pumpAndSettle();
    expect(c.page, 2);
  });
  testWidgets(
    'vertical autoplay pauses during interaction and outside viewport',
    (t) async {
      final c = PageController();
      final scroll = ScrollController();
      addTearDown(c.dispose);
      addTearDown(scroll.dispose);
      await t.pumpWidget(
        app(
          SingleChildScrollView(
            controller: scroll,
            child: Column(
              children: [
                SizedBox(
                  height: 200,
                  child: AetherCarousel(
                    axis: Axis.vertical,
                    controller: c,
                    autoPlay: true,
                    interval: const Duration(seconds: 1),
                    children: slides,
                  ),
                ),
                const SizedBox(height: 1200),
              ],
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final finger = await t.startGesture(const Offset(400, 100));
      await t.pump(const Duration(seconds: 2));
      expect(c.page, 0);
      await finger.up();
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(c.page, 1);
      scroll.jumpTo(800);
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 3));
      await t.pumpAndSettle();
      expect(c.page, 1);
      scroll.jumpTo(0);
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(c.page, 2);
      await t.pumpWidget(const SizedBox());
    },
  );
  Widget zoom() => app(
    const SizedBox(
      width: 300,
      height: 200,
      child: AetherPinchZoomView(child: ColoredBox(color: Colors.blue)),
    ),
  );
  Rect bounds(WidgetTester t) {
    final box = t.renderObject<RenderBox>(
      find.descendant(
        of: find.byType(AetherPinchZoomView),
        matching: find.byType(ColoredBox),
      ),
    );
    return Rect.fromPoints(
      box.localToGlobal(Offset.zero),
      box.localToGlobal(box.size.bottomRight(Offset.zero)),
    );
  }

  testWidgets('double tap toggle and focus keyboard shortcuts', (t) async {
    await t.pumpWidget(zoom());
    Future<void> twice() async {
      await t.tapAt(const Offset(400, 300));
      await t.pump(const Duration(milliseconds: 80));
      await t.tapAt(const Offset(400, 300));
      await t.pumpAndSettle();
    }

    await twice();
    expect(bounds(t).width, 600);
    await twice();
    expect(bounds(t).width, 300);
    await t.sendKeyEvent(LogicalKeyboardKey.equal);
    await t.pumpAndSettle();
    expect(bounds(t).width, 375);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pumpAndSettle();
    expect(bounds(t).center.dx, 432);
    await t.sendKeyEvent(LogicalKeyboardKey.digit0);
    await t.pumpAndSettle();
    expect(bounds(t).center.dx, 400);
  });
  testWidgets('pinch beyond max and elastic pan clamp', (t) async {
    await t.pumpWidget(zoom());
    final a = await t.startGesture(const Offset(380, 300)),
        b = await t.startGesture(const Offset(420, 300));
    for (final v in [40.0, 80.0, 170.0, 360.0]) {
      await a.moveTo(Offset(400 - v, 300));
      await b.moveTo(Offset(400 + v, 300));
      await t.pump();
    }
    expect(bounds(t).width, greaterThan(1200));
    await a.up();
    await b.up();
    await t.pumpAndSettle();
    expect(bounds(t).width, 1200);
    await t.dragFrom(const Offset(400, 300), const Offset(700, 0));
    await t.pumpAndSettle();
    expect(bounds(t).left, closeTo(250, .1));
  });

  testWidgets('imperative showAetherBottomSheet and system back', (t) async {
    late BuildContext ctx;
    await t.pumpWidget(
      app(
        Builder(
          builder: (c) {
            ctx = c;
            return const Text('Host');
          },
        ),
      ),
    );
    final future = showAetherBottomSheet<String>(
      context: ctx,
      header: const Text('Node style'),
      initialDetent: AetherSheetDetent.peek,
      detentRatios: (peek: 0.25, half: 0.5, full: 0.85),
      builder: (c) => Center(
        child: AetherButton(
          label: 'Done',
          onPressed: () => Navigator.of(c).pop('applied'),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Node style'), findsOneWidget);
    // 600 * 0.25 = 150 -> sheet top at 450.
    expect(t.getTopLeft(find.text('Node style')).dy - 28, closeTo(450, 0.5));
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    expect(await future, 'applied');

    final backFuture = showAetherBottomSheet<String>(
      context: ctx,
      header: const Text('Back test'),
      builder: (_) => const SizedBox.shrink(),
    );
    await t.pumpAndSettle();
    expect(await t.binding.handlePopRoute(), isTrue);
    await t.pumpAndSettle();
    expect(await backFuture, isNull);
    expect(find.text('Back test'), findsNothing);
  });

  testWidgets('imperative showAetherActionSheet header and typed value', (
    t,
  ) async {
    late BuildContext ctx;
    await t.pumpWidget(
      app(
        Builder(
          builder: (c) {
            ctx = c;
            return const Text('Host');
          },
        ),
      ),
    );
    final future = showAetherActionSheet<String>(
      context: ctx,
      title: 'Export options',
      message: 'Select output format',
      items: const [
        AetherActionSheetItem('PNG', value: 'png'),
        AetherActionSheetItem('PDF', value: 'pdf'),
      ],
    );
    await t.pumpAndSettle();
    expect(find.text('Export options'), findsOneWidget);
    expect(find.text('Select output format'), findsOneWidget);
    await t.tap(find.text('PDF'));
    await t.pumpAndSettle();
    expect(await future, 'pdf');

    final cancelFuture = showAetherActionSheet<String>(
      context: ctx,
      title: 'Cancel test',
      items: const [AetherActionSheetItem('Only', value: 'only')],
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(await cancelFuture, isNull);
  });

  testWidgets(
    'non-modal bottom sheet passes background taps through and controller drives detents',
    (t) async {
      var bgTaps = 0;
      final sheetCtrl = AetherSheetController(
        initialDetent: AetherSheetDetent.peek,
      );
      addTearDown(sheetCtrl.dispose);
      final observed = <AetherSheetDetent>[];
      await t.pumpWidget(
        app(
          SizedBox.expand(
            child: Stack(
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    key: const ValueKey('canvas'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => bgTaps++,
                  ),
                ),
                AetherBottomSheet(
                  modal: false,
                  sheetController: sheetCtrl,
                  onDetentChanged: observed.add,
                  trigger: trigger,
                  header: const Text('Inspector'),
                  child: const SizedBox.expand(),
                ),
              ],
            ),
          ),
        ),
      );
      await t.tap(find.text('Open'));
      await t.pumpAndSettle();
      double inspectorTop() => t.getTopLeft(find.text('Inspector')).dy - 28;
      expect(inspectorTop(), 408);
      // Tap upper canvas area outside non-modal sheet -> must pass through.
      await t.tapAt(const Offset(400, 120));
      await t.pump();
      expect(bgTaps, 1);

      sheetCtrl.animateTo(AetherSheetDetent.half);
      await t.pumpAndSettle();
      expect(sheetCtrl.currentDetent, AetherSheetDetent.half);
      expect(inspectorTop(), closeTo(264, 0.1));
      sheetCtrl.jumpTo(AetherSheetDetent.full);
      await t.pump();
      expect(inspectorTop(), closeTo(60, 0.1));
      expect(observed, [AetherSheetDetent.half, AetherSheetDetent.full]);
      sheetCtrl.close();
      await t.pumpAndSettle();
      expect(find.text('Inspector'), findsNothing);
    },
  );

  testWidgets('AetherPersistentBottomSheet works inline without OverlayHost', (
    t,
  ) async {
    var bgTaps = 0;
    var visible = true;
    final ctrl = AetherSheetController(initialDetent: AetherSheetDetent.peek);
    addTearDown(ctrl.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: AetherTheme(
          data: AetherThemeData(),
          child: Scaffold(
            body: StatefulBuilder(
              builder: (_, setState) => Stack(
                children: [
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => bgTaps++,
                    ),
                  ),
                  AetherPersistentBottomSheet(
                    visible: visible,
                    controller: ctrl,
                    onDismissed: () => setState(() => visible = false),
                    header: const Text('Palette'),
                    child: const SizedBox.expand(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Palette'), findsOneWidget);
    await t.tapAt(const Offset(400, 100));
    await t.pump();
    expect(bgTaps, 1);
    ctrl.animateTo(AetherSheetDetent.half);
    await t.pumpAndSettle();
    expect(t.getTopLeft(find.text('Palette')).dy - 28, closeTo(264, 0.5));
    ctrl.close();
    await t.pumpAndSettle();
    expect(visible, isFalse);
    expect(find.text('Palette'), findsNothing);
  });

  testWidgets(
    'bottom sheets with custom detentRatios survive extreme short heights (48 and 0) and resize to 800',
    (t) async {
      t.view.physicalSize = const Size(390, 840);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      const ratios = (peek: 0.28, half: 0.52, full: 0.88);
      double hostHeight = 48;
      late StateSetter update;
      await t.pumpWidget(
        MaterialApp(
          home: AetherTheme(
            data: AetherThemeData(),
            child: AetherOverlayHost(
              child: Scaffold(
                body: StatefulBuilder(
                  builder: (_, setState) {
                    update = setState;
                    return Align(
                      alignment: Alignment.topLeft,
                      child: SizedBox(
                        width: 390,
                        height: hostHeight,
                        child: Stack(
                          children: [
                            AetherPersistentBottomSheet(
                              visible: true,
                              initialDetent: AetherSheetDetent.half,
                              detentRatios: ratios,
                              header: const Text('Persistent'),
                              child: const SizedBox.expand(),
                            ),
                            AetherBottomSheet(
                              modal: false,
                              initialDetent: AetherSheetDetent.peek,
                              detentRatios: ratios,
                              trigger: trigger,
                              header: const Text('Overlay'),
                              child: const SizedBox.expand(),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);

      // Resize down to height: 0.
      update(() => hostHeight = 0);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);

      // Resize up to height: 800 and verify both persistent and overlay sheets.
      update(() => hostHeight = 800);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(
        t.getTopLeft(find.text('Persistent')).dy - 28,
        closeTo(800 * (1 - ratios.half), 0.5),
      );

      await t.tap(find.text('Open'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      // OverlayPortal renders in viewport coordinates (840 tall), not the 800 host SizedBox.
      expect(
        t.getTopLeft(find.text('Overlay')).dy - 28,
        closeTo(840 * (1 - ratios.peek), 0.5),
      );
    },
  );
}
