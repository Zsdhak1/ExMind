import 'package:aether_ui/aether_ui.dart';
import 'package:aether_ui/surface_lab.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget app(Widget child, {double bottom = 0}) => MaterialApp(
  home: AetherTheme(
    data: AetherThemeData(),
    child: AetherOverlayHost(
      child: Scaffold(
        body: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(padding: EdgeInsets.only(bottom: bottom)),
            child: Center(child: child),
          ),
        ),
      ),
    ),
  ),
);
const items = [
  AetherNavigationItem('First', AetherIcons.home),
  AetherNavigationItem('Second', AetherIcons.search),
  AetherNavigationItem('Third', AetherIcons.settings),
];
final pill = find.byKey(const ValueKey('aether.activePill'));
AetherHoverIndicatorController hover(WidgetTester t) => t
    .widget<AetherHoverIndicatorLayer>(find.byType(AetherHoverIndicatorLayer))
    .controller;
Future<void> fade(WidgetTester t, Finder target) async {
  final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: const Offset(1, 1));
  await mouse.moveTo(t.getCenter(target));
  await t.pumpAndSettle();
  final h = hover(t);
  expect(h.opacity, greaterThan(.98));
  final before = h.rect!;
  await mouse.moveTo(const Offset(795, 590));
  await t.pump();
  await t.pump(const Duration(milliseconds: 36));
  expect(h.opacity, inExclusiveRange(.02, .98));
  expect((before.center - h.rect!.center).distance, lessThan(2));
  await t.pumpAndSettle();
  expect((before.left - h.rect!.left).abs(), lessThan(2));
  expect((before.top - h.rect!.top).abs(), lessThan(2));
  expect(h.opacity, lessThan(.02));
  await mouse.removePointer();
}

Widget strip(String kind, {ValueChanged<int>? onChanged, VoidCallback? close}) {
  int selected = 0;
  return StatefulBuilder(
    builder: (context, update) {
      void select(int i) {
        update(() => selected = i);
        onChanged?.call(i);
      }

      return switch (kind) {
        'rail' => AetherNavigationRail(
          items: items,
          expanded: true,
          selectedIndex: selected,
          onChanged: select,
        ),
        'tabs' => AetherTabBar(
          tabs: [
            for (final item in items)
              AetherTabButton(item.label, onClose: close),
          ],
          selectedIndex: selected,
          onChanged: select,
        ),
        _ => AetherNavigationBar(
          items: items,
          selectedIndex: selected,
          onChanged: select,
          variant: kind == 'floating'
              ? AetherNavigationBarVariant.floating
              : AetherNavigationBarVariant.docked,
        ),
      };
    },
  );
}

void main() {
  testWidgets('overflow tabs reveal initial selection and follow arrows', (
    t,
  ) async {
    var selected = 7;
    await t.pumpWidget(
      app(
        SizedBox(
          width: 240,
          child: StatefulBuilder(
            builder: (_, set) => AetherTabBar(
              tabs: [for (var i = 0; i < 9; i++) AetherTabButton('Tab $i')],
              selectedIndex: selected,
              onChanged: (i) => set(() => selected = i),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Tab 7').hitTestable(), findsOneWidget);
    await t.tap(find.text('Tab 7'));
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pumpAndSettle();
    expect(selected, 8);
    expect(find.text('Tab 8').hitTestable(), findsOneWidget);
  });
  testWidgets('rail elastic edge and cancel restore selection', (t) async {
    await t.pumpWidget(app(strip('rail')));
    final r = t.getRect(pill);
    final step =
        t.getCenter(find.text('Second')).dy -
        t.getCenter(find.text('First')).dy;
    final drag = await t.startGesture(r.center);
    await drag.moveBy(Offset(0, -step));
    await t.pumpAndSettle();
    expect(
      r.center.dy - t.getCenter(pill).dy,
      closeTo(64 * (step / 64 * .22) / (1 + step / 64 * .45), .1),
    );
    await drag.cancel();
    await t.pumpAndSettle();
    expect(t.getRect(pill), r);
  });
  testWidgets('rail magnetic offset retains 45 percent on press', (t) async {
    await t.pumpWidget(app(strip('rail')));
    final center = t.getCenter(pill);
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    final point = center + const Offset(60, 12);
    await mouse.moveTo(point);
    await t.pumpAndSettle();
    expect((t.getCenter(pill) - center).dx, closeTo(.9, .02));
    expect((t.getCenter(pill) - center).dy, closeTo(.6, .02));
    await mouse.down(point);
    await t.pumpAndSettle();
    expect((t.getCenter(pill) - center).dx, closeTo(.9 * .45, .02));
    await mouse.up();
    await mouse.removePointer();
  });
  testWidgets('drawer opens from edge and dismisses on scrim', (t) async {
    final c = AetherOverlayController();
    await t.pumpWidget(
      app(
        AetherDrawer(
          controller: c,
          drawer: const Text('Drawer'),
          child: const SizedBox.expand(),
        ),
      ),
    );
    await t.dragFrom(const Offset(4, 280), const Offset(140, 0));
    await t.pumpAndSettle();
    expect(c.isOpen, isTrue);
    await t.tapAt(const Offset(750, 300));
    await t.pumpAndSettle();
    expect(c.isOpen, isFalse);
  });
  for (final kind in ['tabs', 'rail', 'docked', 'floating']) {
    testWidgets('$kind fades in place after exit', (t) async {
      await t.pumpWidget(app(strip(kind)));
      await fade(t, find.text('Second'));
    });
    testWidgets('$kind grabs, follows and commits on release', (t) async {
      int index = 0;
      await t.pumpWidget(app(strip(kind, onChanged: (i) => index = i)));
      final r = t.getRect(pill);
      final first = t.getCenter(find.text('First')),
          last = t.getCenter(find.text('Third'));
      final pointer = await t.startGesture(first);
      await t.pumpAndSettle();
      final size = t.getSize(pill);
      expect(
        size.width - r.width,
        closeTo(switch (kind) {
          'tabs' => 10.0,
          'rail' => 8.0,
          _ => r.width * .045,
        }, .15),
      );
      await pointer.moveTo(Offset.lerp(first, last, .68)!);
      await t.pumpAndSettle();
      expect(index, 0);
      expect(
        (t.getCenter(pill) - r.center).distance,
        inExclusiveRange(
          (last - first).distance * .4,
          (last - first).distance * .9,
        ),
      );
      await pointer.moveTo(last);
      await t.pumpAndSettle();
      await pointer.up();
      await t.pumpAndSettle();
      expect(index, 2);
      expect(hover(t).opacity, lessThan(.02));
    });
  }
  testWidgets('test_wave_v72_tabbar_empty_space_does_not_hover_last_tab', (
    t,
  ) async {
    await t.pumpWidget(app(strip('tabs')));
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    final third = t.getCenter(find.text('Third'));
    await mouse.moveTo(Offset(780, third.dy));
    await t.pumpAndSettle();
    expect(hover(t).lastValidRect, isNull);
    await mouse.moveTo(third);
    await t.pumpAndSettle();
    expect(hover(t).hoveredIndex, 2);
    await mouse.moveTo(Offset(760, third.dy));
    await t.pumpAndSettle();
    expect(hover(t).opacity, lessThan(.02));
    await mouse.removePointer();
  });
  testWidgets('middle click, close button and keyboard tab selection', (
    t,
  ) async {
    int closes = 0, index = 0;
    await t.pumpWidget(
      app(strip('tabs', onChanged: (i) => index = i, close: () => closes++)),
    );
    await t.tap(
      find.text('Second'),
      buttons: kMiddleMouseButton,
      kind: PointerDeviceKind.mouse,
    );
    await t.pumpAndSettle();
    expect(closes, 1);
    expect(index, 0);
    await t.tap(find.byType(AetherIconButton).last);
    await t.pumpAndSettle();
    expect(closes, 2);
    expect(index, 0);
    await t.tap(find.text('First'));
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pumpAndSettle();
    expect(index, 1);
  });
  testWidgets('rail expansion respects density and animates', (t) async {
    bool expanded = false;
    late StateSetter change;
    await t.pumpWidget(
      app(
        StatefulBuilder(
          builder: (_, set) {
            change = set;
            return AetherNavigationRail(
              items: items,
              selectedIndex: 0,
              onChanged: (_) {},
              expanded: expanded,
            );
          },
        ),
      ),
    );
    double width() => t.getSize(find.byType(AetherNavigationRail)).width;
    expect(width(), 60);
    change(() => expanded = true);
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(width(), inExclusiveRange(60, 240));
    await t.pumpAndSettle();
    expect(width(), 240);
  });
  for (final kind in ['docked', 'floating']) {
    testWidgets('$kind preserves system padding', (t) async {
      await t.pumpWidget(app(strip(kind), bottom: 34));
      expect(
        t.getSize(find.byType(AetherNavigationBar)).height,
        kind == 'floating' ? 118 : 106,
      );
    });
  }
  testWidgets('breadcrumb hover and constrained menu selection', (t) async {
    int selected = -1;
    Widget trail(double w) => app(
      SizedBox(
        width: w,
        child: AetherBreadcrumbBar(
          items: const ['Workspace', 'Folder', 'File'],
          onChanged: (i) => selected = i,
        ),
      ),
    );
    await t.pumpWidget(trail(700));
    await fade(t, find.text('Folder'));
    await t.pumpWidget(trail(160));
    expect(find.text('Workspace'), findsNothing);
    await t.tap(find.byType(AetherIconButton));
    await t.pumpAndSettle();
    await t.tap(find.text('Workspace'));
    await t.pumpAndSettle();
    expect(selected, 0);
  });
  test(
    'command score weights, stable groups, recency and fuzzy subsequences',
    () {
      final a = AetherCommandItem(
        'New',
        keywords: 'File',
        group: 'Edit',
        onPressed: () {},
      );
      final b = AetherCommandItem('File', group: 'Edit', onPressed: () {});
      final c = AetherCommandItem('FindLine', group: 'Go', onPressed: () {});
      final m = AetherCommandModel([a, b, c]);
      expect(m.search('  fiLE ')['Edit'], [b, a]);
      expect(m.search('fl').keys, ['Edit', 'Go']);
      expect(m.search('fld'), isEmpty);
      m.execute(b);
      expect(m.search()['Edit'], [b, a]);
    },
  );
  for (final modifier in [
    LogicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.metaLeft,
  ]) {
    testWidgets(
      'palette ${modifier.keyLabel}+K search, fade, arrows, execute and escape',
      (t) async {
        int index = -1;
        final model = AetherCommandModel([
          for (final (i, item) in items.indexed)
            AetherCommandItem(
              item.label,
              group: i == 0 ? 'Start' : 'More',
              shortcut: 'Ctrl+K',
              onPressed: () => index = i,
            ),
        ]);
        await t.pumpWidget(
          app(AetherCommandPalette(model: model, child: const Text('Page'))),
        );
        Future<void> open() async {
          await t.sendKeyDownEvent(modifier);
          await t.sendKeyEvent(LogicalKeyboardKey.keyK);
          await t.sendKeyUpEvent(modifier);
          await t.pump();
          await t.pump(const Duration(milliseconds: 24));
          final popup = t.widget<AetherMorphingPopup>(
            find.byType(AetherMorphingPopup),
          );
          expect(popup.widthProgress, greaterThan(popup.heightProgress));
          await t.pumpAndSettle();
        }

        await open();
        expect(find.byType(AetherKbd), findsNWidgets(3));
        await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await t.pump();
        await fade(t, find.text('Third'));
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.pumpAndSettle();
        expect(index, 1);
        expect(find.byType(AetherMorphingPopup), findsNothing);
        await open();
        await t.enterText(find.byType(EditableText), 'thd');
        await t.pumpAndSettle();
        expect(find.text('Third'), findsOneWidget);
        expect(find.text('Second'), findsNothing);
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(find.byType(AetherMorphingPopup), findsNothing);
        expect(index, 1);
      },
    );
  }
  testWidgets('shell switches at exactly 600 local dp', (t) async {
    for (final w in [599.0, 600.0, 390.0]) {
      await t.pumpWidget(
        app(
          SizedBox(
            width: w,
            child: AetherAppShell(
              items: items,
              selectedIndex: 0,
              onChanged: (_) {},
              body: const Text('Body'),
            ),
          ),
        ),
      );
      expect(
        find.byType(AetherNavigationRail),
        w >= 600 ? findsOneWidget : findsNothing,
      );
      expect(
        find.byType(AetherNavigationBar),
        w < 600 ? findsOneWidget : findsNothing,
      );
    }
  });
  for (final right in [false, true]) {
    testWidgets('drawer right=$right: slide, rebound, drag close', (t) async {
      final c = AetherOverlayController();
      await t.pumpWidget(
        app(
          AetherDrawer(
            controller: c,
            right: right,
            drawer: const Center(child: Text('Drawer')),
            child: const SizedBox.expand(),
          ),
        ),
      );
      c.open();
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(c.progress.value, inExclusiveRange(0, 1));
      await t.pumpAndSettle();
      final sign = right ? 1.0 : -1.0;
      final drag = await t.startGesture(t.getCenter(find.text('Drawer')));
      await drag.moveBy(Offset(60 * sign, 0));
      await t.pump();
      expect(c.progress.value, inExclusiveRange(.65, 1));
      await drag.up();
      await t.pumpAndSettle();
      expect(c.progress.value, 1);
      await t.drag(find.text('Drawer'), Offset(180 * sign, 0));
      await t.pumpAndSettle();
      expect(c.isOpen, isFalse);
    });
  }
  for (final axis in Axis.values) {
    testWidgets('split $axis clamps adjacent panes and resets ratio', (
      t,
    ) async {
      await t.pumpWidget(
        app(
          SizedBox(
            width: 412,
            height: 412,
            child: AetherSplitView(
              axis: axis,
              panes: const [
                AetherSplitPane(
                  minExtent: 100,
                  maxExtent: 240,
                  child: SizedBox(key: ValueKey('a')),
                ),
                AetherSplitPane(minExtent: 130, child: SizedBox()),
              ],
            ),
          ),
        ),
      );
      final a = find.byKey(const ValueKey('a'));
      double size() =>
          axis == Axis.horizontal ? t.getSize(a).width : t.getSize(a).height;
      expect(size(), 200);
      final delta = axis == Axis.horizontal
          ? const Offset(1, 0)
          : const Offset(0, 1);
      await t.dragFrom(const Offset(400, 300), delta * 120);
      await t.pumpAndSettle();
      expect(size(), 240);
      final handle = const Offset(400, 300) + delta * 40;
      await t.tapAt(handle);
      await t.pump(const Duration(milliseconds: 80));
      await t.tapAt(handle);
      await t.pumpAndSettle();
      expect(size(), 200);
    });
  }
  testWidgets('toolbar dynamically overflows and executes hidden command', (
    t,
  ) async {
    int value = 0;
    Widget bar(double width) => app(
      SizedBox(
        width: width,
        child: AetherToolBar(
          actions: [
            for (var i = 0; i < 4; i++)
              AetherMenuItem('Action $i', onPressed: () => value = i),
          ],
        ),
      ),
    );
    await t.pumpWidget(bar(160));
    expect(find.text('Action 3'), findsNothing);
    await t.tap(find.byType(AetherIconButton));
    await t.pumpAndSettle();
    await t.tap(find.text('Action 3'));
    await t.pumpAndSettle();
    expect(value, 3);
    await t.pumpWidget(bar(780));
    expect(find.byType(AetherMenu), findsNothing);
  });
  testWidgets('grid uses all five breakpoints and caps content', (t) async {
    t.view.physicalSize = const Size(2000, 600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    for (final (w, n) in [(599, 1), (600, 2), (840, 2), (1200, 3), (1600, 4)]) {
      await t.pumpWidget(
        app(
          SizedBox(
            width: w.toDouble(),
            child: AetherResponsiveGrid(
              children: [
                for (var i = 0; i < 5; i++)
                  SizedBox(key: ValueKey(i), height: 42),
              ],
            ),
          ),
        ),
      );
      final rects = [
        for (var i = 0; i < 5; i++) t.getRect(find.byKey(ValueKey(i))),
      ];
      expect(rects.where((r) => r.top == rects.first.top).length, n);
      if (w == 1600) expect(rects[3].right - rects.first.left, 1160);
    }
  });
  testWidgets('large app bar collapses to small height', (t) async {
    for (final progress in [0.0, .5, 1.0]) {
      await t.pumpWidget(
        app(
          AetherTopAppBar(
            title: 'Dashboard',
            subtitle: 'Workspace',
            variant: AetherTopAppBarVariant.large,
            collapseProgress: progress,
          ),
        ),
      );
      expect(
        t.getSize(find.byType(AetherTopAppBar)).height,
        52 + 74 * (1 - progress),
      );
      expect(find.text('Dashboard'), findsOneWidget);
    }
  });

  testWidgets('split pane visible animates smoothly and preserves ratio', (
    t,
  ) async {
    bool showInspector = false;
    var canvasTaps = 0;
    late StateSetter update;
    await t.pumpWidget(
      app(
        SizedBox(
          width: 600,
          height: 300,
          child: StatefulBuilder(
            builder: (_, setState) {
              update = setState;
              return AetherSplitView(
                panes: [
                  AetherSplitPane(
                    ratio: 2,
                    minExtent: 200,
                    child: GestureDetector(
                      key: const ValueKey('canvas'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => canvasTaps++,
                      child: const SizedBox.expand(),
                    ),
                  ),
                  AetherSplitPane(
                    ratio: 1,
                    minExtent: 120,
                    visible: showInspector,
                    child: const SizedBox(
                      key: ValueKey('inspector'),
                      child: Text('Inspector'),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('inspector')), findsNothing);
    expect(t.getSize(find.byKey(const ValueKey('canvas'))).width, 600);
    await t.tap(find.byKey(const ValueKey('canvas')));
    expect(canvasTaps, 1);

    update(() => showInspector = true);
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    final midWidth = t.getSize(find.byKey(const ValueKey('canvas'))).width;
    expect(midWidth, inExclusiveRange(400, 599));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('inspector')), findsOneWidget);
    final openInspectorWidth = t
        .getSize(find.byKey(const ValueKey('inspector')))
        .width;
    expect(openInspectorWidth, closeTo(196, 2));

    // Canvas remains interactive while split pane is open.
    await t.tap(find.byKey(const ValueKey('canvas')));
    expect(canvasTaps, 2);

    // Drag divider to resize, then collapse and reopen — ratio should persist.
    final handleX = t.getRect(find.byKey(const ValueKey('canvas'))).right + 6;
    await t.dragFrom(Offset(handleX, 300), const Offset(-60, 0));
    await t.pumpAndSettle();
    final resizedWidth = t
        .getSize(find.byKey(const ValueKey('inspector')))
        .width;
    expect(resizedWidth, greaterThan(openInspectorWidth + 20));

    update(() => showInspector = false);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('inspector')), findsNothing);
    expect(t.getSize(find.byKey(const ValueKey('canvas'))).width, 600);

    update(() => showInspector = true);
    await t.pumpAndSettle();
    expect(
      t.getSize(find.byKey(const ValueKey('inspector'))).width,
      closeTo(resizedWidth, 1.5),
    );
  });

  testWidgets('non-modal AetherSidePanel never blocks canvas in both modes', (
    t,
  ) async {
    for (final floating in [false, true]) {
      var open = false;
      var canvasTaps = 0;
      late StateSetter update;
      await t.pumpWidget(
        app(
          SizedBox(
            width: 800,
            height: 400,
            child: StatefulBuilder(
              builder: (_, setState) {
                update = setState;
                final canvas = GestureDetector(
                  key: const ValueKey('bg-canvas'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => canvasTaps++,
                  child: const SizedBox.expand(),
                );
                final panel = AetherSidePanel(
                  open: open,
                  floating: floating,
                  width: 240,
                  child: const Center(child: Text('Props')),
                );
                return floating
                    ? Stack(
                        children: [
                          Positioned.fill(child: canvas),
                          Align(alignment: Alignment.centerRight, child: panel),
                        ],
                      )
                    : Row(
                        children: [
                          Expanded(child: canvas),
                          panel,
                        ],
                      );
              },
            ),
          ),
        ),
      );
      expect(find.text('Props'), findsNothing);
      update(() => open = true);
      await t.pump();
      await t.pump(const Duration(milliseconds: 60));
      expect(find.text('Props'), findsOneWidget);
      await t.pumpAndSettle();
      // No modal barrier installed; clicking canvas succeeds while open.
      expect(
        find.byType(ModalBarrier),
        findsOneWidget,
      ); // MaterialApp route only
      await t.tapAt(const Offset(120, 200));
      expect(canvasTaps, 1);

      update(() => open = false);
      await t.pumpAndSettle();
      expect(find.text('Props'), findsNothing);
      await t.tapAt(const Offset(700, 200));
      expect(canvasTaps, 2);
    }
  });

  testWidgets('AetherFloatingBar and floating AetherToolBar share height', (
    t,
  ) async {
    var ran = '';
    await t.pumpWidget(
      app(
        AetherSurfaceLab.preset(
          AetherSurfacePreset.subtle,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              const AetherFloatingBar(
                key: ValueKey('island'),
                children: [
                  AetherIcon(AetherIcons.fitScreen, size: 18),
                  AetherIcon(AetherIcons.centerFocusStrong, size: 18),
                ],
              ),
              SizedBox(
                width: 220,
                child: AetherToolBar(
                  key: const ValueKey('floating-tb'),
                  floating: true,
                  actions: [
                    AetherMenuItem('Tree', onPressed: () => ran = 'tree'),
                    AetherMenuItem('Note', onPressed: () => ran = 'note'),
                    AetherMenuItem('Export', onPressed: () => ran = 'export'),
                    AetherMenuItem('Share', onPressed: () => ran = 'share'),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    expect(t.getSize(find.byKey(const ValueKey('island'))).height, 38);
    expect(t.getSize(find.byKey(const ValueKey('floating-tb'))).height, 38);
    // Overflow item triggers cleanly from the floating toolbar.
    await t.tap(find.byType(AetherIconButton));
    await t.pumpAndSettle();
    await t.tap(find.text('Share'));
    await t.pumpAndSettle();
    expect(ran, 'share');
  });

  testWidgets(
    'AetherWorkspaceSplit keeps canvas layout stable, resizes and guards tiny height',
    (t) async {
      bool open = false;
      int canvasLayouts = 0;
      double? lastWidth;
      final ctrl = AetherSidePanelController();
      addTearDown(ctrl.dispose);
      late StateSetter update;
      final canvasWidget = LayoutBuilder(
        builder: (_, _) {
          canvasLayouts++;
          return const ColoredBox(color: Colors.transparent);
        },
      );
      await t.pumpWidget(
        app(
          SizedBox(
            width: 800,
            height: 400,
            child: StatefulBuilder(
              builder: (_, setState) {
                update = setState;
                return AetherWorkspaceSplit(
                  controller: ctrl,
                  panelOpen: open,
                  panelWidth: 280,
                  resizable: true,
                  minPanelWidth: 200,
                  maxPanelWidth: 360,
                  onPanelWidthChanged: (w) => lastWidth = w,
                  canvas: canvasWidget,
                  panel: const Center(child: Text('Inspector')),
                );
              },
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final baselineLayouts = canvasLayouts;

      update(() => open = true);
      await t.pump();
      await t.pump(const Duration(milliseconds: 80));
      expect(ctrl.value, inExclusiveRange(0.0, 1.0));
      await t.pumpAndSettle();
      expect(ctrl.value, closeTo(1.0, .01));
      expect(canvasLayouts, baselineLayouts);

      // Drag left edge of right panel to widen it, then double-tap to reset.
      final edgeX = t.getTopLeft(find.text('Inspector')).dx - 100;
      await t.dragFrom(Offset(800 - 280 + 2, 200), const Offset(-50, 0));
      await t.pumpAndSettle();
      expect(lastWidth, greaterThan(300));
      expect(lastWidth, lessThanOrEqualTo(360));
      expect(edgeX, greaterThan(0));

      final handleAt = Offset(800 - lastWidth! + 2, 200);
      await t.tapAt(handleAt);
      await t.pump(const Duration(milliseconds: 80));
      await t.tapAt(handleAt);
      await t.pumpAndSettle();
      expect(lastWidth, 280);

      // Tiny height (e.g. minimized window) guards inner content cleanly.
      await t.pumpWidget(
        app(
          const SizedBox(
            width: 800,
            height: 20,
            child: AetherSidePanel(
              open: true,
              child: Column(
                children: [SizedBox(height: 100), SizedBox(height: 100)],
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'AetherIconButton inside AetherFloatingBar uses flat concentric selected style',
    (t) async {
      await t.pumpWidget(
        app(
          AetherSurfaceLab.preset(
            AetherSurfacePreset.subtle,
            child: const AetherFloatingBar(
              children: [
                AetherIconButton(
                  icon: AetherIcons.formatBold,
                  semanticLabel: 'Bold',
                  tooltip: 'Bold',
                  shortcut: 'Ctrl+B',
                  selected: true,
                ),
              ],
            ),
          ),
        ),
      );
      // Only the bar itself uses AetherSurfaceFinishPainter, not the button.
      final painters = t
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .where((p) => p.painter is AetherSurfaceFinishPainter)
          .length;
      expect(painters, 1);
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(t.getCenter(find.byType(AetherIconButton)));
      await t.pump(const Duration(milliseconds: 350));
      await t.pumpAndSettle();
      expect(find.text('Bold'), findsOneWidget);
      expect(find.text('Ctrl+B'), findsOneWidget);
      await mouse.removePointer();
    },
  );

  testWidgets(
    'AetherWorkspaceSplit initially open and dynamic panelWidth update do not crash during build',
    (t) async {
      double width = 280;
      late StateSetter update;
      await t.pumpWidget(
        app(
          StatefulBuilder(
            builder: (_, setState) {
              update = setState;
              return AetherWorkspaceSplit(
                panelOpen: true,
                panelWidth: width,
                canvasShiftFactor: 0.5,
                canvas: const ColoredBox(color: Color(0xff112233)),
                panel: const Text('Inspector'),
              );
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.text('Inspector'), findsOneWidget);

      update(() => width = 360);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'AetherTabBar supports compact size inside 36dp floating bar, maxWidth clamping, and onDoubleTap without breaking single tap or drag',
    (t) async {
      var selected = 0;
      final renamed = <int>[];
      const longTitle =
          'A very long mindmap canvas title that should ellipsize';
      await t.pumpWidget(
        app(
          StatefulBuilder(
            builder: (_, setState) => Center(
              child: AetherFloatingBar(
                height: 36,
                children: [
                  AetherTabBar(
                    size: AetherControlSize.small,
                    maxTabWidth: 120,
                    selectedIndex: selected,
                    onChanged: (i) => setState(() => selected = i),
                    tabs: [
                      AetherTabButton(
                        longTitle,
                        icon: AetherIcons.accountTree,
                        onDoubleTap: () => renamed.add(0),
                      ),
                      AetherTabButton(
                        'Canvas 2',
                        maxWidth: 96,
                        onClose: () {},
                        onDoubleTap: () => renamed.add(1),
                      ),
                      AetherTabButton(
                        'Canvas 3',
                        onDoubleTap: () => renamed.add(2),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);

      // Compact height fits inside 36dp floating bar without clipping.
      expect(t.getSize(find.byType(AetherFloatingBar)).height, 36);
      expect(t.getSize(find.byType(AetherTabBar)).height, 32);

      // maxTabWidth / per-tab maxWidth clamp tab widths and use labelMedium.
      final firstButton = find.byType(AetherTabButton).first;
      expect(t.getSize(firstButton).width, closeTo(120, .1));
      final secondButton = find.byType(AetherTabButton).at(1);
      expect(t.getSize(secondButton).width, lessThanOrEqualTo(96));
      final labelWidget = t.widget<Text>(find.text(longTitle));
      expect(labelWidget.overflow, TextOverflow.ellipsis);
      expect(
        labelWidget.style?.fontSize,
        Theme.of(t.element(firstButton)).textTheme.labelMedium?.fontSize,
      );

      // Single tap switches immediately (0ms delay), slow second tap does not double-tap.
      await t.tap(find.text('Canvas 2'));
      await t.pump();
      expect(selected, 1);
      expect(renamed, isEmpty);
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.text('Canvas 2'));
      await t.pump();
      expect(renamed, isEmpty);

      // Rapid double-tap triggers onDoubleTap on the tapped tab.
      await t.pump(const Duration(milliseconds: 80));
      await t.tap(find.text('Canvas 2'));
      await t.pump();
      expect(renamed, [1]);

      // Horizontal drag still switches tabs and never triggers onDoubleTap.
      final dragStart = t.getCenter(find.text('Canvas 2'));
      final dragTarget = t.getCenter(find.text('Canvas 3'));
      final gesture = await t.startGesture(dragStart);
      await gesture.moveTo(dragTarget);
      await t.pump();
      await gesture.up();
      await t.pumpAndSettle();
      expect(selected, 2);
      expect(renamed, [1]);
    },
  );

  testWidgets(
    'AetherTopAppBar includeTopSafeArea absorbs status bar height and background',
    (t) async {
      await t.pumpWidget(
        app(
          const MediaQuery(
            data: MediaQueryData(
              size: Size(400, 800),
              padding: EdgeInsets.only(top: 32),
            ),
            child: AetherTopAppBar(
              title: 'EdgeToEdge',
              scrolledUnder: true,
              includeTopSafeArea: true,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.getSize(find.byType(AetherTopAppBar)).height, 52 + 32);
      expect(
        t.getTopLeft(find.text('EdgeToEdge')).dy,
        greaterThanOrEqualTo(32),
      );
    },
  );
}
