import 'dart:async';

import 'package:aether_ui/aether_ui.dart';
import 'package:aether_ui/surface_lab.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget app(Widget child, {Alignment alignment = Alignment.center}) =>
    MaterialApp(
      home: AetherTheme(
        data: AetherThemeData(),
        child: AetherOverlayHost(
          child: Align(alignment: alignment, child: child),
        ),
      ),
    );
Widget trigger(BuildContext context, VoidCallback open) =>
    AetherButton(label: 'Open', onPressed: open);
Future<void> press(WidgetTester t, String label) async {
  await t.tap(find.text(label).first);
  await t.pumpAndSettle();
}

AetherHoverIndicatorController indicator(WidgetTester t) => t
    .widget<AetherHoverIndicatorLayer>(find.byType(AetherHoverIndicatorLayer))
    .controller;
final popup = find.byType(AetherMorphingPopup);
void main() {
  testWidgets(
    'one click transfers a menu to a combo without a stale focus restore',
    (t) async {
      final menu = AetherOverlayController(), combo = AetherOverlayController();
      final changes = <bool>[];
      await t.pumpWidget(
        app(
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              AetherMenu(
                controller: menu,
                onChanged: changes.add,
                trigger: trigger,
                items: const [AetherMenuItem('Item')],
              ),
              SizedBox(
                width: 200,
                child: AetherComboBox<String>(
                  controller: combo,
                  items: const ['One', 'Two'],
                  value: 'One',
                  onChanged: (_) {},
                ),
              ),
            ],
          ),
        ),
      );
      await press(t, 'Open');
      await t.tap(find.text('One'));
      await t.pump(const Duration(milliseconds: 16));
      expect(menu.isOpen, isFalse);
      expect(combo.isOpen, isTrue);
      expect(changes, [true, false]);
      await t.pumpAndSettle();
      expect(popup, findsOneWidget);
      expect(find.text('Two'), findsOneWidget);
      expect(Focus.of(t.element(find.text('Two'))).hasFocus, isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(popup, findsNothing);
    },
  );
  testWidgets('popover keeps child builds stable during reveal and reverse', (
    t,
  ) async {
    final c = AetherOverlayController();
    var builds = 0;
    await t.pumpWidget(
      app(
        AetherPopover(
          controller: c,
          trigger: trigger,
          content: Builder(
            builder: (_) {
              builds++;
              return const Text('Content');
            },
          ),
        ),
      ),
    );
    c.open();
    await t.pump();
    await t.pump(const Duration(milliseconds: 20));
    final baseline = builds;
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(builds, baseline);
    final p = t.widget<AetherMorphingPopup>(popup);
    expect(p.widthProgress, greaterThan(p.heightProgress));
    c.close();
    await t.pump(const Duration(milliseconds: 20));
    expect(popup, findsOneWidget);
    await t.pumpAndSettle();
    expect(popup, findsNothing);
  });
  testWidgets(
    'reduced motion skips reveal and exit and inherits nested palette changes',
    (t) async {
      final c = AetherOverlayController();
      late StateSetter update;
      var mode = AetherColorMode.dark;
      await t.pumpWidget(
        MaterialApp(
          home: AetherTheme(
            data: AetherThemeData(reduceMotion: true),
            child: AetherOverlayHost(
              child: Center(
                child: StatefulBuilder(
                  builder: (_, set) {
                    update = set;
                    return AetherThemeScope(
                      colorMode: mode,
                      child: AetherPopover(
                        controller: c,
                        trigger: trigger,
                        title: 'Inherited',
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      c.open();
      await t.pump();
      expect(t.widget<AetherMorphingPopup>(popup).heightProgress, 1);
      update(() => mode = AetherColorMode.light);
      await t.pump();
      expect(
        AetherTheme.of(t.element(find.text('Inherited'))).brightness,
        Brightness.light,
      );
      c.close();
      await t.pump();
      await t.pump();
      expect(popup, findsNothing);
    },
  );
  testWidgets('tooltip follows keyboard focus and suppresses touch', (t) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await t.pumpWidget(
      app(
        AetherTooltip(
          message: 'Tip',
          child: AetherButton(
            focusNode: focus,
            label: 'Action',
            onPressed: () {},
          ),
        ),
      ),
    );
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    focus.requestFocus();
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await t.pumpAndSettle();
    expect(find.text('Tip'), findsOneWidget);
    await t.tap(find.text('Action'));
    await t.pumpAndSettle();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('Tip'), findsNothing);
  });
  testWidgets('combo invalid shake settles without changing selection', (
    t,
  ) async {
    final c = AetherOverlayController();
    await t.pumpWidget(
      app(
        SizedBox(
          width: 200,
          child: AetherComboBox<int>(
            controller: c,
            items: const [1, 2],
            value: 1,
            invalid: true,
          ),
        ),
      ),
    );
    final before = t.getCenter(find.text('1'));
    c.shake();
    await t.pump(const Duration(milliseconds: 36));
    expect(t.getCenter(find.text('1')).dx, isNot(before.dx));
    await t.pumpAndSettle();
    expect(t.getCenter(find.text('1')), before);
  });
  testWidgets('dialog dismiss on outside click and Escape', (t) async {
    final c = AetherOverlayController();
    await t.pumpWidget(
      app(
        AetherDialog(
          controller: c,
          trigger: trigger,
          body: const Text('Modal'),
          dismissOnOutsideClick: true,
        ),
      ),
    );
    await press(t, 'Open');
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
    expect(c.isOpen, isFalse);
    await press(t, 'Open');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(c.isOpen, isFalse);
  });

  testWidgets(
    'layer order wins over insertion order and nested scopes stay live',
    (t) async {
      final handles = [
        for (final _ in AetherOverlayLayer.values) AetherOverlayController(),
      ];
      final hits = <int>[];
      late StateSetter change;
      var seed = const Color(0xff884400);
      await t.pumpWidget(
        app(
          StatefulBuilder(
            builder: (_, set) {
              change = set;
              return AetherThemeScope(
                accentSeed: seed,
                child: AetherThemeScope(
                  density: AetherDensity.touch,
                  child: Row(
                    children: [
                      for (final layer in AetherOverlayLayer.values)
                        AetherOverlayAnchor(
                          controller: handles[layer.index],
                          layer: layer,
                          builder: (context, _, _, _) => Center(
                            child: GestureDetector(
                              onTap: () => hits.add(layer.z),
                              child: Text('layer ${layer.z}'),
                            ),
                          ),
                          child: const SizedBox.square(dimension: 10),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      );
      for (final h in handles.reversed) {
        h.open();
        await t.pumpAndSettle();
      }
      change(() => seed = const Color(0xff009966));
      await t.pumpAndSettle();
      for (final l in AetherOverlayLayer.values.reversed) {
        final theme = AetherTheme.of(t.element(find.text('layer ${l.z}')));
        expect(theme.seedColor, seed);
        expect(theme.density, AetherDensity.touch);
        await t.tapAt(const Offset(400, 300));
        expect(hits.last, l.z);
        handles[l.index].close();
        await t.pumpAndSettle();
      }
    },
  );
  for (final combo in [true, false]) {
    Widget subject({VoidCallback? action}) => combo
        ? SizedBox(
            width: 200,
            child: AetherComboBox<String>(
              items: const ['First', 'Second', 'Last'],
              value: 'First',
              onChanged: (v) => action?.call(),
            ),
          )
        : AetherMenu(
            trigger: trigger,
            items: [
              AetherMenuItem('First', onPressed: action),
              const AetherMenuItem('Second', enabled: false),
              AetherMenuItem('Last', destructive: true, onPressed: action),
            ],
          );
    final name = combo ? 'ComboBox' : 'Menu';
    testWidgets(
      '$name outside press reaches the next control during reveal and exit',
      (t) async {
        int taps = 0;
        final focus = FocusNode();
        addTearDown(focus.dispose);
        await t.pumpWidget(
          app(
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                subject(),
                AetherButton(label: 'Next', onPressed: () => taps++),
                SizedBox(
                  width: 140,
                  child: Material(
                    child: AetherTextField(focusNode: focus, hintText: 'Name'),
                  ),
                ),
              ],
            ),
          ),
        );
        final triggerText = find.text(combo ? 'First' : 'Open').first;
        await t.tap(triggerText);
        await t.pump();
        await t.pump(const Duration(milliseconds: 70));
        await t.tap(find.text('Next'), warnIfMissed: false);
        expect(taps, 1);
        await t.pump(const Duration(milliseconds: 16));
        expect(popup, findsOneWidget);
        await t.tap(find.byType(AetherTextField));
        await t.pumpAndSettle();
        expect(focus.hasFocus, isTrue);
        expect(popup, findsNothing);
      },
    );
    testWidgets('$name can reopen before its closing spring settles', (
      t,
    ) async {
      await t.pumpWidget(app(subject()));
      final triggerText = find.text(combo ? 'First' : 'Open').first;
      await t.tap(triggerText);
      await t.pumpAndSettle();
      await t.tap(triggerText, warnIfMissed: false);
      await t.pump(const Duration(milliseconds: 32));
      expect(t.widget<AetherMorphingPopup>(popup).heightProgress, lessThan(1));
      await t.tap(triggerText, warnIfMissed: false);
      await t.pumpAndSettle();
      expect(popup, findsOneWidget);
      await t.tap(find.text('Last'));
      await t.pumpAndSettle();
      expect(popup, findsNothing);
    });
    testWidgets(
      '$name independent springs, edge origin, content scale and exit lifetime',
      (t) async {
        await t.pumpWidget(app(subject(), alignment: Alignment.bottomRight));
        await t.tap(find.text(combo ? 'First' : 'Open'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 70));
        final p = t.widget<AetherMorphingPopup>(popup);
        expect(p.origin.y, 1);
        if (!combo) expect(p.origin.x, 1);
        expect(p.widthProgress, greaterThan(p.heightProgress));
        expect(p.widthProgress, closeTo(combo ? .653606 : .611739, .00001));
        expect(p.heightProgress, closeTo(combo ? .455259 : .418786, .00001));
        final item = find.text('Last');
        final box = t.renderObject<RenderBox>(item);
        final matrix = box.getTransformTo(null);
        expect(matrix.entry(0, 0), closeTo(matrix.entry(1, 1), .00001));
        expect(matrix.entry(0, 0), lessThan(1));
        final size = t.getSize(item);
        await t.pumpAndSettle();
        expect(t.getSize(item), size);
        expect(t.getRect(popup).right, lessThanOrEqualTo(792));
        expect(t.getRect(popup).bottom, lessThan(570));
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pump(const Duration(milliseconds: 75));
        expect(p.widthProgress, closeTo(combo ? .349283 : .364812, .00001));
        expect(p.heightProgress, closeTo(combo ? .240640 : .230245, .00001));
        expect(popup, findsOneWidget);
        expect(p.widthProgress, greaterThan(p.heightProgress));
        await t.pumpAndSettle();
        expect(popup, findsNothing);
      },
    );
    testWidgets(
      '$name v76 bottom hover fades in place then keyboard re-engages',
      (t) async {
        var calls = 0;
        await t.pumpWidget(app(subject(action: () => calls++)));
        await press(t, combo ? 'First' : 'Open');
        final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(t.getCenter(find.text('Last')));
        await t.pumpAndSettle();
        final h = indicator(t);
        expect(h.leaveDelay.inMilliseconds, combo ? 32 : 0);
        expect(h.hoveredIndex, 2);
        expect(h.opacity, 1);
        expect(h.lastValidTone.danger, !combo);
        final y = h.rect!.top;
        expect(y, greaterThan(50));
        await mouse.moveTo(const Offset(10, 10));
        await t.pump(const Duration(milliseconds: 40));
        await t.pump(const Duration(milliseconds: 40));
        expect(h.lastValidTone.danger, !combo);
        expect(h.rect!.top, closeTo(y, 1.99));
        await t.pumpAndSettle();
        expect(h.opacity, lessThan(.02));
        expect(h.rect!.top, closeTo(y, 1.99));
        for (final k in [
          LogicalKeyboardKey.arrowUp,
          LogicalKeyboardKey.arrowDown,
        ]) {
          await t.sendKeyEvent(k);
          await t.pumpAndSettle();
          expect(h.keyboardHighlightActive, isTrue);
          expect(h.opacity, 1);
        }
        expect(h.hoveredIndex, 0);
        await t.sendKeyEvent(
          combo ? LogicalKeyboardKey.enter : LogicalKeyboardKey.space,
        );
        await t.pumpAndSettle();
        expect(calls, 1);
        expect(popup, findsNothing);
        await mouse.removePointer();
      },
    );
  }
  testWidgets('combo chip budget across sizes, selection and clear', (t) async {
    for (final size in AetherControlSize.values) {
      var list = ['Red', 'Green', 'Blue', 'Long label that cannot fit'];
      await t.pumpWidget(
        app(
          StatefulBuilder(
            builder: (_, set) => SizedBox(
              width: 210,
              child: AetherComboBox<String>(
                items: const [
                  'Red',
                  'Green',
                  'Blue',
                  'Long label that cannot fit',
                ],
                selectedValues: list,
                onSelectionChanged: (v) => set(() => list = v),
                size: size,
                clearable: true,
                pill: true,
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final clear = find.byType(AetherIconButton);
      expect(find.textContaining('+'), findsOneWidget);
      for (final tag in find.byType(AetherTag).evaluate()) {
        expect(
          t.getRect(find.byElementPredicate((e) => e == tag)).right,
          lessThan(t.getRect(clear).left),
        );
      }
      await t.tap(clear);
      await t.pumpAndSettle();
      expect(list, isEmpty);
      await press(t, 'Select');
      await press(t, 'Green');
      expect(list, ['Green']);
      await t.tapAt(const Offset(10, 10));
      await t.pumpAndSettle();
    }
  });
  testWidgets('search filters and clears empty results, escape closes editor', (
    t,
  ) async {
    await t.pumpWidget(
      app(
        const SizedBox(
          width: 260,
          child: AetherComboBox<String>(
            items: ['Alpha', 'Beta'],
            searchable: true,
          ),
        ),
      ),
    );
    await press(t, 'Select');
    final edit = find.byType(EditableText);
    expect(t.widget<EditableText>(edit).focusNode.hasFocus, isTrue);
    await t.enterText(edit, 'ZZ');
    await t.pumpAndSettle();
    expect(find.text('No matches'), findsOneWidget);
    await t.enterText(edit, 'Be');
    await t.pumpAndSettle();
    expect(find.text('Alpha'), findsNothing);
    expect(find.text('Beta'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pumpAndSettle();
    expect(indicator(t).keyboardHighlightActive, isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(popup, findsNothing);
  });
  testWidgets('submenu opens from context coordinates and closes ancestors', (
    t,
  ) async {
    final c = AetherOverlayController();
    var chosen = false;
    await t.pumpWidget(
      app(
        AetherMenu(
          trigger: trigger,
          controller: c,
          items: [
            const AetherMenuSectionHeader('Title'),
            const AetherMenuSeparator(),
            AetherMenuItem(
              'More',
              submenu: [
                AetherMenuItem('Nested', onPressed: () => chosen = true),
              ],
            ),
          ],
        ),
      ),
    );
    c.openAt(const Offset(760, 200));
    await t.pumpAndSettle();
    expect(t.getRect(popup).right, 760);
    await press(t, 'More');
    expect(
      t.getCenter(find.text('Nested')).dx,
      lessThan(t.getCenter(find.text('More')).dx),
    );
    await press(t, 'Nested');
    expect(chosen, isTrue);
    expect(popup, findsNothing);
  });
  testWidgets(
    'dialog traps tab, shakes, blocks outside, updates loading and restores focus',
    (t) async {
      final c = AetherOverlayController(), focus = FocusNode();
      addTearDown(focus.dispose);
      var loading = true, calls = 0;
      late StateSetter update;
      await t.pumpWidget(
        app(
          StatefulBuilder(
            builder: (_, set) {
              update = set;
              return AetherDialog(
                controller: c,
                trigger: (_, open) => AetherButton(
                  label: 'Open',
                  focusNode: focus,
                  onPressed: open,
                ),
                body: const Text('Body'),
                header: const Text('Header'),
                destructive: true,
                acceptLoading: loading,
                onAccept: () => calls++,
              );
            },
          ),
        ),
      );
      focus.requestFocus();
      await t.pump();
      await t.tap(find.text('Open'));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(focus.hasFocus, isFalse);
      await t.tapAt(const Offset(20, 20));
      await t.pump();
      expect(c.isOpen, isTrue);
      final accept = find.byType(AetherButton).last;
      expect(t.widget<AetherButton>(accept).loading, isTrue);
      expect(t.widget<AetherButton>(accept).onPressed, isNull);
      final pos = t.getCenter(find.text('Body'));
      c.shake();
      await t.pump(const Duration(milliseconds: 40));
      expect(t.getCenter(find.text('Body')).dx, isNot(pos.dx));
      update(() => loading = false);
      await t.pumpAndSettle();
      for (var i = 0; i < 5; i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.pump();
        expect(focus.hasFocus, isFalse);
      }
      await press(t, 'OK');
      expect(calls, 1);
      expect(c.isOpen, isFalse);
      expect(focus.hasFocus, isTrue);
    },
  );
  testWidgets('popover outside dismissal and escape', (t) async {
    await t.pumpWidget(
      app(
        const AetherPopover(
          trigger: trigger,
          title: 'Title',
          content: Text('Body'),
        ),
      ),
    );
    await press(t, 'Open');
    expect(find.text('Body'), findsOneWidget);
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
    expect(popup, findsNothing);
    await press(t, 'Open');
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(popup, findsNothing);
  });
  testWidgets('popconfirm cancellation and asynchronous destructive confirm', (
    t,
  ) async {
    final done = Completer<void>();
    var cancelled = false;
    await t.pumpWidget(
      app(
        AetherPopconfirm(
          trigger: trigger,
          title: 'Remove?',
          destructive: true,
          onCancel: () => cancelled = true,
          onConfirm: () => done.future,
        ),
      ),
    );
    await press(t, 'Open');
    await press(t, 'Cancel');
    expect(cancelled, isTrue);
    await press(t, 'Open');
    await t.tap(find.text('Confirm'));
    await t.pump();
    final button = t.widget<AetherButton>(find.byType(AetherButton).last);
    expect(button.tone, AetherTone.danger);
    expect(button.loading, isTrue);
    done.complete();
    await t.pumpAndSettle();
    expect(popup, findsNothing);
  });
  testWidgets('tooltip delay, shortcut, flip and pointer exit', (t) async {
    await t.pumpWidget(
      app(
        const AetherTooltip(
          message: 'Hint',
          shortcut: 'F1',
          child: Text('Target'),
        ),
        alignment: Alignment.topCenter,
      ),
    );
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(t.getCenter(find.text('Target')));
    await t.pump(const Duration(milliseconds: 250));
    expect(find.text('Hint'), findsNothing);
    await t.pump(const Duration(milliseconds: 50));
    await t.pumpAndSettle();
    expect(find.text('F1'), findsOneWidget);
    expect(
      t.getCenter(find.text('Hint')).dy,
      greaterThan(t.getCenter(find.text('Target')).dy),
    );
    await mouse.removePointer();
    await t.pumpAndSettle();
    expect(find.text('Hint'), findsNothing);
  });

  group('AetherExpandingMenu', () {
    testWidgets(
      'opens with fixed origin, reports onChanged, and selects item',
      (t) async {
        final c = AetherOverlayController();
        final changes = <bool>[];
        var label = 'Last edited';
        var icon = AetherIcons.history;
        await t.pumpWidget(
          StatefulBuilder(
            builder: (_, setState) => app(
              Padding(
                padding: const EdgeInsets.all(24),
                child: AetherExpandingMenu(
                  controller: c,
                  label: label,
                  icon: icon,
                  onChanged: changes.add,
                  items: [
                    AetherMenuItem(
                      'Last edited',
                      icon: AetherIcons.history,
                      checked: label == 'Last edited',
                      onPressed: () => setState(() {
                        label = 'Last edited';
                        icon = AetherIcons.history;
                      }),
                    ),
                    AetherMenuItem(
                      'Name',
                      icon: AetherIcons.sort,
                      checked: label == 'Name',
                      onPressed: () => setState(() {
                        label = 'Name';
                        icon = AetherIcons.sort;
                      }),
                    ),
                  ],
                ),
              ),
              alignment: Alignment.topLeft,
            ),
          ),
        );
        final triggerText = find.descendant(
          of: find.byType(AetherExpandingMenu),
          matching: find.text('Last edited'),
        );
        final origin = t.getTopLeft(triggerText);
        final headingText = find.descendant(
          of: find.byKey(const ValueKey('expanded-heading')),
          matching: find.text('Last edited'),
        );

        await t.tap(find.byType(AetherExpandingMenu));
        await t.pump();
        expect(changes, [true]);
        await t.pump(const Duration(milliseconds: 50));
        expect(t.getTopLeft(headingText), origin);
        await t.pumpAndSettle();
        expect(t.getTopLeft(headingText), origin);

        await t.tap(find.text('Name'));
        await t.pumpAndSettle();
        expect(label, 'Name');
        expect(changes, [true, false]);
      },
    );

    testWidgets(
      'width leads height choreography and rows start faded out on frame 0',
      (t) async {
        final c = AetherOverlayController();
        await t.pumpWidget(
          app(
            AetherExpandingMenu(
              controller: c,
              label: 'Sort',
              icon: AetherIcons.sort,
              items: const [
                AetherMenuItem('Name', icon: AetherIcons.sort),
                AetherMenuItem('Size', icon: AetherIcons.storage),
                AetherMenuItem('Type', icon: AetherIcons.layers),
              ],
            ),
            alignment: Alignment.topLeft,
          ),
        );
        final triggerHeight = t
            .getSize(find.byType(AetherExpandingMenu))
            .height;
        await t.tap(find.byType(AetherExpandingMenu));
        await t.pump();

        final rowsOpacity0 = t.widget<Opacity>(
          find
              .ancestor(of: find.text('Name'), matching: find.byType(Opacity))
              .first,
        );
        expect(rowsOpacity0.opacity, 0);

        await t.pump(const Duration(milliseconds: 40));
        final surface = t
            .renderObject<RenderBox>(find.byType(AetherExpandingMenu))
            .size;
        expect(surface.height, triggerHeight);
        // Width progress should lead revealed height fraction early in enter.
        final wProgress = c.progress.value;
        final headingRect = t.getRect(
          find.byKey(const ValueKey('expanded-heading')),
        );
        final nameRect = t.getRect(find.text('Name'));
        expect(wProgress, greaterThan(0.3));
        // Expanded surface clipRect wraps the heading and revealed body.
        final clipSize = t.getSize(
          find
              .ancestor(
                of: find.byKey(const ValueKey('expanded-heading')),
                matching: find.byType(ClipRRect),
              )
              .first,
        );
        final fullItemsExtent =
            12.0 + 3 * (AetherThemeData().metrics.menuItemHeight + 2);
        final hProgress =
            (clipSize.height - headingRect.height) / fullItemsExtent;
        expect(wProgress, greaterThan(hProgress));
        expect(nameRect.width, greaterThan(0));
        await t.pumpAndSettle();
      },
    );

    testWidgets('supports mid-flight close and reopen interruption', (t) async {
      final c = AetherOverlayController();
      await t.pumpWidget(
        app(
          AetherExpandingMenu(
            controller: c,
            label: 'Sort',
            icon: AetherIcons.sort,
            items: const [AetherMenuItem('Name'), AetherMenuItem('Size')],
          ),
        ),
      );
      final center = t.getCenter(find.byType(AetherExpandingMenu));
      await t.tapAt(center);
      await t.pump();
      await t.pump(const Duration(milliseconds: 60));
      await t.tapAt(center);
      await t.pump(const Duration(milliseconds: 25));
      await t.tapAt(center);
      await t.pumpAndSettle();
      expect(c.isOpen, isTrue);
      expect(find.text('Size'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets(
      'clamps to viewport right edge and expands upward when needed',
      (t) async {
        final rightCtrl = AetherOverlayController();
        await t.pumpWidget(
          app(
            AetherExpandingMenu(
              controller: rightCtrl,
              label: 'Sort',
              icon: AetherIcons.sort,
              items: const [AetherMenuItem('Name'), AetherMenuItem('Size')],
            ),
            alignment: Alignment.topRight,
          ),
        );
        await t.tap(find.byType(AetherExpandingMenu));
        await t.pumpAndSettle();
        final rightClip = t.getRect(
          find
              .ancestor(
                of: find.byKey(const ValueKey('expanded-heading')),
                matching: find.byType(ClipRRect),
              )
              .first,
        );
        expect(rightClip.right, lessThanOrEqualTo(800 - 8 + 0.01));
        rightCtrl.close();
        await t.pumpAndSettle();

        final bottomCtrl = AetherOverlayController();
        await t.pumpWidget(
          app(
            Padding(
              padding: const EdgeInsets.all(24),
              child: AetherExpandingMenu(
                key: const ValueKey('bottom-expanding'),
                controller: bottomCtrl,
                label: 'Sort',
                icon: AetherIcons.sort,
                preferAbove: true,
                items: const [AetherMenuItem('Name'), AetherMenuItem('Size')],
              ),
            ),
            alignment: Alignment.bottomLeft,
          ),
        );
        await t.tap(find.byType(AetherExpandingMenu));
        await t.pumpAndSettle();
        expect(
          t.getCenter(find.text('Size')).dy,
          lessThan(t.getCenter(find.byType(AetherExpandingMenu)).dy),
        );
      },
    );

    testWidgets('supports keyboard open/select and restores focus', (t) async {
      var selected = 'Name';
      final c = AetherOverlayController();
      await t.pumpWidget(
        StatefulBuilder(
          builder: (_, setState) => app(
            AetherExpandingMenu(
              controller: c,
              label: selected,
              icon: AetherIcons.sort,
              items: [
                AetherMenuItem(
                  'Name',
                  onPressed: () => setState(() => selected = 'Name'),
                ),
                AetherMenuItem(
                  'Size',
                  onPressed: () => setState(() => selected = 'Size'),
                ),
              ],
            ),
          ),
        ),
      );
      final triggerLabel = find.descendant(
        of: find.byType(AetherExpandingMenu),
        matching: find.text('Name'),
      );
      Focus.of(t.element(triggerLabel)).requestFocus();
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await t.pumpAndSettle();
      expect(c.isOpen, isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(selected, 'Size');
      expect(c.isOpen, isFalse);
      final updatedTriggerLabel = find.descendant(
        of: find.byType(AetherExpandingMenu),
        matching: find.text('Size'),
      );
      expect(Focus.of(t.element(updatedTriggerLabel)).hasFocus, isTrue);
    });

    testWidgets('respects enabled: false, reduceMotion, and connected: false', (
      t,
    ) async {
      final disabledCtrl = AetherOverlayController();
      await t.pumpWidget(
        app(
          AetherExpandingMenu(
            controller: disabledCtrl,
            enabled: false,
            label: 'Sort',
            icon: AetherIcons.sort,
            items: const [AetherMenuItem('Name')],
          ),
        ),
      );
      await t.tap(find.byType(AetherExpandingMenu));
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle();
      expect(disabledCtrl.isOpen, isFalse);

      final reducedCtrl = AetherOverlayController();
      await t.pumpWidget(
        MaterialApp(
          home: AetherTheme(
            data: AetherThemeData(reduceMotion: true),
            child: AetherOverlayHost(
              child: Align(
                alignment: Alignment.topLeft,
                child: AetherExpandingMenu(
                  controller: reducedCtrl,
                  label: 'Sort',
                  icon: AetherIcons.sort,
                  items: const [AetherMenuItem('Name')],
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.byType(AetherExpandingMenu));
      await t.pump();
      expect(reducedCtrl.isOpen, isTrue);
      expect(reducedCtrl.progress.isAnimating, isFalse);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      await t.pump();
      expect(reducedCtrl.isOpen, isFalse);
      expect(find.byKey(const ValueKey('expanded-heading')), findsNothing);

      final classicCtrl = AetherOverlayController();
      await t.pumpWidget(
        app(
          AetherExpandingMenu(
            controller: classicCtrl,
            connected: false,
            label: 'Sort',
            icon: AetherIcons.sort,
            items: const [AetherMenuItem('Name')],
          ),
        ),
      );
      await t.tap(find.byType(AetherExpandingMenu));
      await t.pumpAndSettle();
      expect(popup, findsOneWidget);
    });
  });

  testWidgets(
    'uncontrolled overlays survive parent rebuilds while open and close cleanly',
    (t) async {
      var tick = 0;
      var loading = false;
      late StateSetter update;
      await t.pumpWidget(
        StatefulBuilder(
          builder: (_, setState) {
            update = setState;
            return app(
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 12,
                children: [
                  AetherMenu(
                    items: [AetherMenuItem('Item $tick')],
                    trigger: (_, open) =>
                        AetherButton(label: 'Menu', onPressed: open),
                  ),
                  AetherPopconfirm(
                    title: 'Confirm $tick',
                    confirmLoading: loading,
                    trigger: (_, open) =>
                        AetherButton(label: 'Popconfirm', onPressed: open),
                  ),
                  AetherDialog(
                    body: Text('Body $tick'),
                    trigger: (_, open) =>
                        AetherButton(label: 'Dialog', onPressed: open),
                  ),
                ],
              ),
            );
          },
        ),
      );
      await press(t, 'Menu');
      expect(find.text('Item 0'), findsOneWidget);
      update(() => tick = 1);
      await t.pumpAndSettle();
      expect(find.text('Item 1'), findsOneWidget);
      await press(t, 'Item 1');
      expect(find.text('Item 1'), findsNothing);

      await press(t, 'Popconfirm');
      expect(find.text('Confirm 1'), findsOneWidget);
      update(() {
        tick = 2;
        loading = true;
      });
      await t.pump();
      expect(find.text('Confirm 2'), findsOneWidget);
      update(() => loading = false);
      await t.pumpAndSettle();
      await press(t, 'Cancel');
      expect(find.text('Confirm 2'), findsNothing);

      await press(t, 'Dialog');
      expect(find.text('Body 2'), findsOneWidget);
      update(() => tick = 3);
      await t.pumpAndSettle();
      expect(find.text('Body 3'), findsOneWidget);
      await press(t, 'OK');
      expect(find.text('Body 3'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  group('AetherTooltip refinements', () {
    testWidgets(
      'edge button aligns to measured width and single-line tooltip stays above at 50dp top',
      (t) async {
        await t.pumpWidget(
          app(
            const Stack(
              fit: StackFit.expand,
              children: [
                Positioned(
                  top: 50,
                  right: 4,
                  child: AetherTooltip(
                    message: 'Hide',
                    child: SizedBox(width: 32, height: 32, child: Text('X')),
                  ),
                ),
              ],
            ),
          ),
        );
        final anchorRect = t.getRect(find.text('X'));
        final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(anchorRect.center);
        await t.pump(const Duration(milliseconds: 300));
        await t.pumpAndSettle();

        final tipRect = t.getRect(find.text('Hide'));
        // Measured height (~30dp) fits in 42dp top clearance, so it stays above.
        expect(tipRect.bottom, lessThan(anchorRect.top));
        // Short tooltip aligns closely to the right-edge button rather than 280dp box.
        expect((tipRect.center.dx - anchorRect.center.dx).abs(), lessThan(40));
        await mouse.removePointer();
        await t.pumpAndSettle();
      },
    );

    testWidgets(
      'mouse click dismisses tooltip and residual focus does not reopen it',
      (t) async {
        final focus = FocusNode();
        addTearDown(focus.dispose);
        await t.pumpWidget(
          app(
            AetherTooltip(
              message: 'Toggle bold',
              child: AetherButton(
                focusNode: focus,
                label: 'Bold',
                onPressed: () => focus.requestFocus(),
              ),
            ),
          ),
        );
        final center = t.getCenter(find.text('Bold'));
        final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(center);
        await t.pump(const Duration(milliseconds: 320));
        await t.pumpAndSettle();
        expect(find.text('Toggle bold'), findsOneWidget);

        // Mouse click dismisses tooltip immediately even though button gains focus.
        await mouse.down(center);
        await mouse.up();
        await t.pumpAndSettle();
        expect(focus.hasFocus, isTrue);
        expect(find.text('Toggle bold'), findsNothing);

        // Moving pointer away and pressing another key must not pop tooltip back up.
        await mouse.moveTo(const Offset(10, 10));
        await t.pump(const Duration(milliseconds: 400));
        expect(find.text('Toggle bold'), findsNothing);
        await t.sendKeyEvent(LogicalKeyboardKey.keyS);
        await t.pump(const Duration(milliseconds: 400));
        expect(find.text('Toggle bold'), findsNothing);

        await mouse.removePointer();
      },
    );

    testWidgets('Escape closes hovered tooltip without swallowing app Esc', (
      t,
    ) async {
      var appEscapes = 0;
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await t.pumpWidget(
        app(
          Focus(
            focusNode: focus,
            autofocus: true,
            onKeyEvent: (_, event) {
              if (event is KeyDownEvent &&
                  event.logicalKey == LogicalKeyboardKey.escape) {
                appEscapes++;
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: const AetherTooltip(
              message: 'Hover tip',
              child: SizedBox(width: 80, height: 32, child: Text('Btn')),
            ),
          ),
        ),
      );
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(t.getCenter(find.text('Btn')));
      await t.pump(const Duration(milliseconds: 320));
      await t.pumpAndSettle();
      expect(find.text('Hover tip'), findsOneWidget);

      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.text('Hover tip'), findsNothing);
      expect(appEscapes, 1);

      await mouse.removePointer();
    });

    testWidgets(
      'supports multi-line maxLines/maxWidth, richMessage, content, and side placement',
      (t) async {
        const longText =
            'Line one summary text that wraps across several lines inside the '
            'tooltip container so we can verify unlimited multi-line height.';
        await t.pumpWidget(
          app(
            const Stack(
              fit: StackFit.expand,
              children: [
                Positioned(
                  left: 16,
                  top: 260,
                  child: AetherTooltip(
                    message: longText,
                    maxLines: null,
                    maxWidth: 160,
                    placement: AetherTooltipPlacement.end,
                    child: SizedBox(width: 36, height: 36, child: Text('Side')),
                  ),
                ),
                Positioned(
                  right: 16,
                  top: 260,
                  child: AetherTooltip(
                    placement: AetherTooltipPlacement.start,
                    content: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [Text('Custom Title'), Text('Custom Detail')],
                    ),
                    child: SizedBox(width: 36, height: 36, child: Text('RBtn')),
                  ),
                ),
              ],
            ),
          ),
        );
        final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);

        final sideRect = t.getRect(find.text('Side'));
        await mouse.moveTo(sideRect.center);
        await t.pump(const Duration(milliseconds: 320));
        await t.pumpAndSettle();
        final multiRect = t.getRect(find.text(longText));
        expect(multiRect.left, greaterThan(sideRect.right));
        expect(multiRect.height, greaterThan(50));

        final rightRect = t.getRect(find.text('RBtn'));
        await mouse.moveTo(rightRect.center);
        await t.pump(const Duration(milliseconds: 320));
        await t.pumpAndSettle();
        final customRect = t.getRect(find.text('Custom Title'));
        expect(customRect.right, lessThan(rightRect.left));
        expect(find.text('Custom Detail'), findsOneWidget);

        await mouse.removePointer();
        await t.pumpAndSettle();
      },
    );

    testWidgets(
      'AetherTooltip works inside native showDialog without AetherOverlayHost',
      (t) async {
        final data = AetherThemeData();
        late BuildContext rootContext;
        await t.pumpWidget(
          MaterialApp(
            theme: data.toThemeData(),
            builder: (_, child) => AetherTheme(data: data, child: child!),
            home: Builder(
              builder: (ctx) {
                rootContext = ctx;
                return const Scaffold(body: SizedBox.shrink());
              },
            ),
          ),
        );
        unawaited(
          showDialog<void>(
            context: rootContext,
            builder: (_) => const Center(
              child: AetherTooltip(
                message: 'Inside native dialog',
                child: SizedBox(
                  width: 80,
                  height: 36,
                  child: Text('DialogBtn'),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();

        final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(t.getCenter(find.text('DialogBtn')));
        await t.pump(const Duration(milliseconds: 320));
        await t.pumpAndSettle();
        expect(find.text('Inside native dialog'), findsOneWidget);

        await mouse.moveTo(const Offset(5, 5));
        await t.pumpAndSettle();
        expect(find.text('Inside native dialog'), findsNothing);
        expect(t.takeException(), isNull);

        await mouse.removePointer();
      },
    );
  });

  group('imperative showAetherDialog & showAetherConfirmDialog', () {
    testWidgets(
      'showAetherDialog returns typed value, preserves theme/lab, and supports Esc',
      (t) async {
        late BuildContext hostCtx;
        await t.pumpWidget(
          app(
            AetherSurfaceLab.preset(
              AetherSurfacePreset.subtle,
              child: Builder(
                builder: (ctx) {
                  hostCtx = ctx;
                  return const Text('Root');
                },
              ),
            ),
          ),
        );

        final future = showAetherDialog<String>(
          context: hostCtx,
          header: const Text('Rename Node'),
          builder: (ctx) => Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              const AetherTextField(autofocus: true, hintText: 'Name'),
              AetherButton(
                label: 'Submit',
                onPressed: () => Navigator.of(ctx).pop('Renamed'),
              ),
            ],
          ),
        );
        await t.pumpAndSettle();
        expect(find.text('Rename Node'), findsOneWidget);
        expect(
          AetherSurfaceLab.maybeOf(t.element(find.text('Submit'))),
          isNotNull,
        );
        await t.tap(find.text('Submit'));
        await t.pumpAndSettle();
        expect(await future, 'Renamed');

        final dismissFuture = showAetherDialog<String>(
          context: hostCtx,
          body: const Text('Dismissible body'),
        );
        await t.pumpAndSettle();
        expect(find.text('Dismissible body'), findsOneWidget);
        await t.tapAt(const Offset(5, 5));
        await t.pumpAndSettle();
        expect(await dismissFuture, isNull);
      },
    );

    testWidgets(
      'showAetherConfirmDialog handles async onConfirm, cancel, and destructive barrier',
      (t) async {
        late BuildContext hostCtx;
        await t.pumpWidget(
          app(
            Builder(
              builder: (ctx) {
                hostCtx = ctx;
                return const SizedBox.shrink();
              },
            ),
          ),
        );

        final gate = Completer<void>();
        final confirmed = showAetherConfirmDialog(
          context: hostCtx,
          title: 'Delete file?',
          message: 'This action cannot be undone.',
          destructive: true,
          onConfirm: () => gate.future,
        );
        await t.pumpAndSettle();
        // Destructive dialogs default to barrierDismissible: false.
        await t.tapAt(const Offset(5, 5));
        await t.pumpAndSettle();
        expect(find.text('Delete file?'), findsOneWidget);

        await t.tap(find.text('Confirm'));
        await t.pump();
        gate.complete();
        await t.pumpAndSettle();
        expect(await confirmed, isTrue);

        final cancelled = showAetherConfirmDialog(
          context: hostCtx,
          title: 'Archive?',
          message: 'Move to archive.',
        );
        await t.pumpAndSettle();
        await t.tap(find.text('Cancel'));
        await t.pumpAndSettle();
        expect(await cancelled, isFalse);
      },
    );
  });

  testWidgets(
    'AetherMenuItem iconWidget overrides icon and inherits size, color and disabled opacity',
    (t) async {
      IconThemeData? normalTheme;
      IconThemeData? destructiveTheme;
      IconThemeData? disabledTheme;

      Widget probe(void Function(IconThemeData) capture, Key key) => Builder(
        key: key,
        builder: (ctx) {
          capture(IconTheme.of(ctx));
          return const SizedBox.expand();
        },
      );

      await t.pumpWidget(
        app(
          AetherMenu(
            items: [
              AetherMenuItem(
                'Custom',
                icon: AetherIcons.add,
                iconWidget: probe(
                  (d) => normalTheme = d,
                  const ValueKey('mi-normal'),
                ),
                onPressed: () {},
              ),
              AetherMenuItem(
                'Danger',
                destructive: true,
                iconWidget: probe(
                  (d) => destructiveTheme = d,
                  const ValueKey('mi-danger'),
                ),
                onPressed: () {},
              ),
              AetherMenuItem(
                'Disabled',
                enabled: false,
                iconWidget: probe(
                  (d) => disabledTheme = d,
                  const ValueKey('mi-disabled'),
                ),
                onPressed: () {},
              ),
            ],
            trigger: (_, open) => AetherButton(label: 'Open', onPressed: open),
          ),
        ),
      );

      await t.tap(find.text('Open'));
      await t.pumpAndSettle();

      final colors = AetherTheme.colorsOf(
        t.element(find.byKey(const ValueKey('mi-normal'))),
      );
      expect(find.byType(AetherIcon), findsNothing);
      expect(normalTheme?.size, 17);
      expect(normalTheme?.color, colors.onSurface);
      expect(destructiveTheme?.size, 17);
      expect(destructiveTheme?.color, colors.danger);
      expect(disabledTheme?.size, 17);
      expect(disabledTheme?.color, colors.outline);
      expect(
        t
            .widget<Opacity>(
              find
                  .ancestor(
                    of: find.byKey(const ValueKey('mi-disabled')),
                    matching: find.byType(Opacity),
                  )
                  .first,
            )
            .opacity,
        closeTo(0.38, 0.01),
      );
    },
  );

  testWidgets(
    'showAetherDialog and showAetherConfirmDialog adapt to bottom sheet on compact screens',
    (t) async {
      t.view.physicalSize = const Size(375, 760);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      late BuildContext ctx;
      await t.pumpWidget(
        app(
          Builder(
            builder: (c) {
              ctx = c;
              return const Text('Root');
            },
          ),
        ),
      );
      final sheetFuture = showAetherDialog<bool>(
        context: ctx,
        adaptToBottomSheet: true,
        header: const Text('Compact sheet'),
        body: const Text('Sheet body'),
      );
      await t.pumpAndSettle();
      final sheetBox = t.getRect(
        find
            .ancestor(
              of: find.text('Compact sheet'),
              matching: find.byType(AetherSurfaceBox),
            )
            .first,
      );
      expect(sheetBox.width, closeTo(375, 0.5));
      expect(sheetBox.bottom, closeTo(760, 0.5));
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      await sheetFuture;

      final centeredFuture = showAetherConfirmDialog(
        context: ctx,
        title: 'Centered compact',
        message: 'Check compact margins',
        width: 420,
      );
      await t.pumpAndSettle();
      final centeredBox = t.getRect(
        find
            .ancestor(
              of: find.text('Centered compact'),
              matching: find.byType(AetherSurfaceBox),
            )
            .first,
      );
      // 375 - 12 * 2 = 351
      expect(centeredBox.width, closeTo(351, 0.5));
      await t.tap(find.text('Confirm'));
      await t.pumpAndSettle();
      expect(await centeredFuture, isTrue);
    },
  );

  testWidgets(
    'AetherMenu mobileSheet drills into submenu in place and hides shortcuts on touch',
    (t) async {
      t.view.physicalSize = const Size(380, 720);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      var exported = 0;
      await t.pumpWidget(
        MaterialApp(
          home: AetherTheme(
            data: AetherThemeData(modality: AetherInputModality.touch),
            child: AetherOverlayHost(
              child: Scaffold(
                body: Center(
                  child: AetherMenu(
                    adaptToMobileSheet: true,
                    items: [
                      AetherMenuItem(
                        'Save',
                        shortcut: 'Ctrl+S',
                        onPressed: () {},
                      ),
                      AetherMenuItem(
                        'Export',
                        submenu: [
                          AetherMenuItem(
                            'Export SVG',
                            shortcut: 'Ctrl+E',
                            onPressed: () => exported++,
                          ),
                        ],
                      ),
                    ],
                    trigger: (_, open) =>
                        AetherButton(label: 'OpenMenu', onPressed: open),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('OpenMenu'));
      await t.pumpAndSettle();
      expect(find.text('Ctrl+S'), findsNothing);
      await t.tap(find.text('Export'));
      await t.pumpAndSettle();
      // Submenu drilled in-place instead of side overlay; back header shows parent label.
      expect(find.text('Save'), findsNothing);
      expect(find.text('Export'), findsOneWidget);
      expect(find.text('Export SVG'), findsOneWidget);
      expect(find.text('Ctrl+E'), findsNothing);
      // Tapping back returns to root menu items.
      await t.tap(find.text('Export'));
      await t.pumpAndSettle();
      expect(find.text('Save'), findsOneWidget);
      // Drill in again and activate leaf item.
      await t.tap(find.text('Export'));
      await t.pumpAndSettle();
      await t.tap(find.text('Export SVG'));
      await t.pumpAndSettle();
      expect(exported, 1);
    },
  );

  testWidgets(
    'AetherComboBox supports mobile sheet mode and localized searchHintText',
    (t) async {
      t.view.physicalSize = const Size(380, 720);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      String? picked = 'Alpha';
      await t.pumpWidget(
        app(
          StatefulBuilder(
            builder: (_, setState) => AetherComboBox<String>(
              items: const ['Alpha', 'Beta', 'Gamma'],
              value: picked,
              searchable: true,
              adaptToMobileSheet: true,
              searchHintText: '搜索选项…',
              onChanged: (v) => setState(() => picked = v),
            ),
          ),
        ),
      );
      await t.tap(find.text('Alpha'));
      await t.pumpAndSettle();
      expect(find.text('搜索选项…'), findsOneWidget);
      expect(
        t.widget<TextField>(find.byType(TextField)).textInputAction,
        TextInputAction.search,
      );
      await t.tap(find.text('Gamma'));
      await t.pumpAndSettle();
      expect(picked, 'Gamma');
    },
  );
}
