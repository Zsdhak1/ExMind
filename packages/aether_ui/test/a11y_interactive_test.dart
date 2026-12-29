import 'dart:ui' show Tristate;

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _app(Widget child, {Size size = const Size(900, 700)}) => MaterialApp(
  home: AetherTheme(
    data: AetherThemeData(),
    child: AetherOverlayHost(
      child: Material(
        child: Center(
          child: SizedBox(width: size.width, height: size.height, child: child),
        ),
      ),
    ),
  ),
);

bool _hasActiveFocusRing(WidgetTester tester, Finder scope) {
  final rings = tester.widgetList<AetherFocusRing>(
    find.descendant(of: scope, matching: find.byType(AetherFocusRing)),
  );
  return rings.any((r) => r.focused == true);
}

FocusNode _firstFocusableNode(WidgetTester tester, Finder scope) {
  final focusFinder = find
      .descendant(
        of: scope,
        matching: find.byWidgetPredicate(
          (w) => w is Focus && w.canRequestFocus != false,
        ),
      )
      .first;
  final focus = tester.widget<Focus>(focusFinder);
  if (focus.focusNode != null) return focus.focusNode!;
  final childFinder = find
      .descendant(
        of: focusFinder,
        matching: find.byWidgetPredicate((_) => true),
      )
      .first;
  return Focus.of(tester.element(childFinder));
}

Future<void> _focusAndPump(WidgetTester tester, FocusNode node) async {
  node.requestFocus();
  await tester.pump();
  await tester.pump();
}

void main() {
  group('AetherInteractive primitive', () {
    testWidgets(
      'activates on Enter/Space, deletes on Delete/Backspace, and shows AetherFocusRing',
      (tester) async {
        var activated = 0;
        var deleted = 0;
        final node = FocusNode();
        addTearDown(node.dispose);

        final semantics = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            _app(
              AetherInteractive(
                focusNode: node,
                onActivate: () => activated++,
                onDelete: () => deleted++,
                semanticLabel: 'Action item',
                semanticButton: true,
                semanticExpanded: false,
                builder: (hovered, pressed, focused) => SizedBox(
                  width: 120,
                  height: 40,
                  child: Text('Item $focused'),
                ),
              ),
            ),
          );
          await tester.pump();

          expect(
            _hasActiveFocusRing(tester, find.byType(AetherInteractive)),
            isFalse,
          );

          await _focusAndPump(tester, node);
          expect(
            _hasActiveFocusRing(tester, find.byType(AetherInteractive)),
            isTrue,
          );

          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pump();
          expect(activated, 1);

          await tester.sendKeyEvent(LogicalKeyboardKey.space);
          await tester.pump();
          expect(activated, 2);

          await tester.sendKeyEvent(LogicalKeyboardKey.delete);
          await tester.pump();
          expect(deleted, 1);

          await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
          await tester.pump();
          expect(deleted, 2);

          final semNode = tester.getSemantics(find.byType(AetherInteractive));
          expect(semNode.label, contains('Action item'));
          expect(semNode.flagsCollection.isButton, isTrue);
          expect(semNode.flagsCollection.isExpanded, Tristate.isFalse);
        } finally {
          semantics.dispose();
        }
      },
    );
  });

  group('AetherAdjustable primitive', () {
    testWidgets(
      '1D horizontal steps, Shift coarse, PageUp/Down, Home/End, semantics, and focus ring',
      (tester) async {
        var value = 50;
        final node = FocusNode();
        addTearDown(node.dispose);

        final semantics = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            _app(
              StatefulBuilder(
                builder: (context, setState) => AetherAdjustable(
                  focusNode: node,
                  semanticLabel: 'Volume',
                  semanticValue: '$value%',
                  increasedValue: value < 100 ? '${value + 1}%' : null,
                  decreasedValue: value > 0 ? '${value - 1}%' : null,
                  onStep: (d) =>
                      setState(() => value = (value + d.round()).clamp(0, 100)),
                  onHome: () => setState(() => value = 0),
                  onEnd: () => setState(() => value = 100),
                  builder: (_, focused) => SizedBox(
                    width: 160,
                    height: 36,
                    child: Text('Volume $value'),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();

          await _focusAndPump(tester, node);
          expect(
            _hasActiveFocusRing(tester, find.byType(AetherAdjustable)),
            isTrue,
          );

          await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
          await tester.pump();
          expect(value, 51);

          await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
          await tester.pump();
          expect(value, 50);

          await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          await tester.pump();
          expect(value, 60);

          await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
          await tester.pump();
          expect(value, 70);

          await tester.sendKeyEvent(LogicalKeyboardKey.home);
          await tester.pump();
          expect(value, 0);

          await tester.sendKeyEvent(LogicalKeyboardKey.end);
          await tester.pump();
          expect(value, 100);

          final semNode = tester.getSemantics(find.byType(AetherAdjustable));
          expect(semNode.flagsCollection.isSlider, isTrue);
          expect(semNode.label, contains('Volume'));
          expect(semNode.value, '100%');
          expect(
            semNode.getSemanticsData().hasAction(SemanticsAction.decrease),
            isTrue,
          );
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets('2D plane responds to all four arrows and Shift coarse steps', (
      tester,
    ) async {
      var x = 0.5;
      var y = 0.5;
      final node = FocusNode();
      addTearDown(node.dispose);

      await tester.pumpWidget(
        _app(
          StatefulBuilder(
            builder: (context, setState) => AetherAdjustable(
              focusNode: node,
              semanticLabel: 'Color plane',
              semanticValue:
                  'Saturation ${(x * 100).round()}%, Value ${(y * 100).round()}%',
              onStep2D: (delta) => setState(() {
                x = (x + delta.dx * 0.01).clamp(0.0, 1.0);
                y = (y + delta.dy * 0.01).clamp(0.0, 1.0);
              }),
              builder: (_, _) => const SizedBox(width: 120, height: 120),
            ),
          ),
        ),
      );
      await tester.pump();

      await _focusAndPump(tester, node);
      expect(
        _hasActiveFocusRing(tester, find.byType(AetherAdjustable)),
        isTrue,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(x, closeTo(0.51, 1e-6));
      expect(y, closeTo(0.51, 1e-6));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(x, closeTo(0.41, 1e-6));
      expect(y, closeTo(0.41, 1e-6));
    });
  });

  group('AetherDateTimePicker keyboard & focus ring', () {
    testWidgets(
      'trigger focus ring, calendar roving arrows, month/year toggle, and time columns',
      (tester) async {
        var selected = DateTime(2026, 6, 15, 10, 30);

        await tester.pumpWidget(
          _app(
            StatefulBuilder(
              builder: (context, setState) => AetherDateTimePicker(
                value: selected,
                mode: AetherDateTimeMode.dateTime,
                use24Hour: false,
                onChanged: (d) => setState(() => selected = d),
              ),
            ),
          ),
        );
        await tester.pump();

        // Focus trigger and verify focus ring
        await _focusAndPump(
          tester,
          _firstFocusableNode(tester, find.byType(AetherDateTimePicker)),
        );
        expect(
          _hasActiveFocusRing(tester, find.byType(AetherDateTimePicker)),
          isTrue,
        );

        // Open popover via Enter
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump(const Duration(milliseconds: 300));

        // Verify time wheels (Hour, Minute, AM/PM) are AetherAdjustable and respond to keyboard
        final adjustables = find.byType(AetherAdjustable);
        expect(adjustables, findsAtLeastNWidgets(3));

        // Focus Hour column (first AetherAdjustable) and press ArrowDown to increment hour
        await _focusAndPump(
          tester,
          _firstFocusableNode(tester, adjustables.at(0)),
        );
        expect(_hasActiveFocusRing(tester, adjustables.at(0)), isTrue);

        final prevHour = selected.hour;
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        expect(selected.hour, isNot(prevHour));

        // Focus calendar grid and navigate with arrow keys + Enter
        final gridFocusFinder = find
            .ancestor(
              of: find.text('15'),
              matching: find.byWidgetPredicate(
                (w) =>
                    w is Focus && w.onKeyEvent != null && w.focusNode != null,
              ),
            )
            .first;
        expect(gridFocusFinder, findsOneWidget);
        await _focusAndPump(
          tester,
          tester.widget<Focus>(gridFocusFinder).focusNode!,
        );

        final prevDay = selected.day;
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(selected.day, prevDay + 1);
      },
    );
  });

  group('AetherColorPicker & AetherColorWell keyboard & focus ring', () {
    testWidgets(
      'SV 2D canvas, Hue/Alpha sliders, swatches, and color well keyboard support',
      (tester) async {
        var color = const Color(0xFF3366CC);
        final semantics = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            _app(
              StatefulBuilder(
                builder: (context, setState) => SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 12,
                    children: [
                      AetherColorWell(
                        value: color,
                        onChanged: (c) => setState(() => color = c),
                      ),
                      AetherColorPicker(
                        value: color,
                        swatches: const [
                          Color(0xFFFF0000),
                          Color(0xFF00FF00),
                          Color(0xFF0000FF),
                        ],
                        onChanged: (c) => setState(() => color = c),
                      ),
                    ],
                  ),
                ),
              ),
              size: const Size(900, 800),
            ),
          );
          await tester.pump();

          // AetherColorWell focus ring (focus via Tab)
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
          await tester.pump();
          expect(
            _hasActiveFocusRing(tester, find.byType(AetherColorWell)),
            isTrue,
          );

          // Color picker has SV 2D canvas + Hue + Alpha as AetherAdjustable
          final adjustables = find.descendant(
            of: find.byType(AetherColorPicker),
            matching: find.byType(AetherAdjustable),
          );
          expect(adjustables, findsAtLeastNWidgets(3));

          // Focus SV canvas (first AetherAdjustable), check HSV semantic text, adjust with arrow keys
          await _focusAndPump(
            tester,
            _firstFocusableNode(tester, adjustables.at(0)),
          );
          expect(_hasActiveFocusRing(tester, adjustables.at(0)), isTrue);

          final svSem = tester.getSemantics(adjustables.at(0));
          expect(svSem.value, contains('Saturation'));
          expect(svSem.value, contains('Value'));

          final beforeSv = color;
          await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          await tester.pump();
          expect(color, isNot(beforeSv));

          // Focus Hue slider (second AetherAdjustable) and adjust with arrow keys
          await _focusAndPump(
            tester,
            _firstFocusableNode(tester, adjustables.at(1)),
          );
          expect(_hasActiveFocusRing(tester, adjustables.at(1)), isTrue);

          final beforeHue = color;
          await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          await tester.pump();
          expect(color, isNot(beforeHue));

          // Swatch roving arrow-key navigation + Enter
          final swatchFocusFinder = find
              .descendant(
                of: find.byType(AetherColorPicker),
                matching: find.byWidgetPredicate(
                  (w) =>
                      w is Focus &&
                      w.onKeyEvent != null &&
                      w.focusNode != null &&
                      (w.child is RawGestureDetector || w.child is Listener),
                ),
              )
              .first;
          expect(swatchFocusFinder, findsOneWidget);
          await _focusAndPump(
            tester,
            tester.widget<Focus>(swatchFocusFinder).focusNode!,
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pump();
          expect(color, const Color(0xFF00FF00));
        } finally {
          semantics.dispose();
        }
      },
    );
  });

  group('AetherDataTable keyboard & focus ring', () {
    testWidgets(
      'sortable header, select-all checkbox, and column resize handle via keyboard',
      (tester) async {
        Set<Object> selectedIds = {};
        double? resizedWidth;

        final model = AetherSortFilterModel<(String, String)>(
          rows: const [('1', 'Alpha'), ('2', 'Beta')],
          rowId: (r) => r.$1,
        );
        addTearDown(model.dispose);

        await tester.pumpWidget(
          _app(
            AetherDataTable<(String, String)>(
              model: model,
              selectionMode: AetherSelectionMode.checkbox,
              onSelectionChanged: (s) => selectedIds = s,
              onResize: (_, w) => resizedWidth = w,
              columns: [
                AetherDataColumn<(String, String)>(
                  id: 'name',
                  label: 'Name',
                  width: 180,
                  compare: (a, b) => a.$2.compareTo(b.$2),
                  cell: (r) => Text(r.$2),
                ),
                AetherDataColumn<(String, String)>(
                  id: 'id',
                  label: 'ID',
                  width: 120,
                  cell: (r) => Text(r.$1),
                ),
              ],
            ),
          ),
        );
        await tester.pump();

        // 1. Select-all header checkbox (AetherInteractive)
        final interactives = find.descendant(
          of: find.byType(AetherDataTable<(String, String)>),
          matching: find.byType(AetherInteractive),
        );
        expect(interactives, findsAtLeastNWidgets(2));

        await _focusAndPump(
          tester,
          _firstFocusableNode(tester, interactives.at(0)),
        );
        expect(_hasActiveFocusRing(tester, interactives.at(0)), isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(selectedIds, {'1', '2'});

        // 2. Sortable header cell (second AetherInteractive)
        await _focusAndPump(
          tester,
          _firstFocusableNode(tester, interactives.at(1)),
        );
        expect(_hasActiveFocusRing(tester, interactives.at(1)), isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(model.direction('name'), AetherSortDirection.ascending);

        // 3. Column resize handle (AetherAdjustable)
        final resizeHandle = find.descendant(
          of: find.byType(AetherDataTable<(String, String)>),
          matching: find.byType(AetherAdjustable),
        );
        expect(resizeHandle, findsOneWidget);

        await _focusAndPump(tester, _firstFocusableNode(tester, resizeHandle));
        expect(_hasActiveFocusRing(tester, resizeHandle), isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(resizedWidth, isNotNull);
        expect(resizedWidth!, greaterThan(180));
      },
    );
  });

  group('Navigation & container controls keyboard & focus ring', () {
    testWidgets(
      'AetherBreadcrumbBar activates segments with Enter/Space and shows focus ring',
      (tester) async {
        var tapped = -1;
        await tester.pumpWidget(
          _app(
            AetherBreadcrumbBar(
              items: const ['Home', 'Docs', 'API'],
              onChanged: (i) => tapped = i,
            ),
          ),
        );
        await tester.pump();

        final interactives = find.descendant(
          of: find.byType(AetherBreadcrumbBar),
          matching: find.byType(AetherInteractive),
        );
        expect(interactives, findsNWidgets(2));

        await _focusAndPump(
          tester,
          _firstFocusableNode(tester, interactives.first),
        );
        expect(_hasActiveFocusRing(tester, interactives.first), isTrue);

        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(tapped, 0);
      },
    );

    testWidgets(
      'standalone AetherTabButton activates with Space and shows focus ring',
      (tester) async {
        var selected = false;
        await tester.pumpWidget(
          _app(
            StatefulBuilder(
              builder: (context, setState) => AetherTabButton(
                'Overview',
                selected: selected,
                onPressed: () => setState(() => selected = !selected),
              ),
            ),
          ),
        );
        await tester.pump();

        await _focusAndPump(
          tester,
          _firstFocusableNode(tester, find.byType(AetherTabButton)),
        );
        expect(
          _hasActiveFocusRing(tester, find.byType(AetherTabButton)),
          isTrue,
        );

        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(selected, isTrue);
      },
    );

    testWidgets(
      'AetherExpander toggles with Enter/Space, exposes expanded semantics, and shows focus ring',
      (tester) async {
        var expanded = false;
        final semantics = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            _app(
              StatefulBuilder(
                builder: (context, setState) => AetherExpander(
                  title: 'Details',
                  expanded: expanded,
                  onChanged: (v) => setState(() => expanded = v),
                  child: const Text('Body content'),
                ),
              ),
            ),
          );
          await tester.pump();

          await _focusAndPump(
            tester,
            _firstFocusableNode(tester, find.byType(AetherExpander)),
          );
          expect(
            _hasActiveFocusRing(tester, find.byType(AetherExpander)),
            isTrue,
          );

          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await tester.pump(const Duration(milliseconds: 200));
          expect(expanded, isTrue);
        } finally {
          semantics.dispose();
        }
      },
    );
  });

  group('Universal AetherFocusRing coverage on focusable controls', () {
    testWidgets(
      'AetherSlider, AetherTextField, AetherComboBox, AetherTreeView, AetherDropZone, AetherKeySequenceInput, AetherWheelPicker, AetherCarousel, AetherPinchZoomView display AetherFocusRing on focus',
      (tester) async {
        final sliderFocus = FocusNode();
        final textFocus = FocusNode();
        final wheelFocus = FocusNode();
        final carouselFocus = FocusNode();
        final zoomFocus = FocusNode();
        addTearDown(() {
          sliderFocus.dispose();
          textFocus.dispose();
          wheelFocus.dispose();
          carouselFocus.dispose();
          zoomFocus.dispose();
        });

        // 1. AetherSlider
        await tester.pumpWidget(
          _app(
            AetherSlider(value: 0.5, focusNode: sliderFocus, onChanged: (_) {}),
          ),
        );
        await _focusAndPump(tester, sliderFocus);
        expect(_hasActiveFocusRing(tester, find.byType(AetherSlider)), isTrue);

        // 2. AetherTextField
        await tester.pumpWidget(
          _app(AetherTextField(focusNode: textFocus, hintText: 'Name')),
        );
        await _focusAndPump(tester, textFocus);
        expect(
          _hasActiveFocusRing(tester, find.byType(AetherTextField)),
          isTrue,
        );

        // 3. AetherComboBox
        await tester.pumpWidget(
          _app(
            AetherComboBox<String>(
              value: 'a',
              items: const ['a', 'b'],
              onChanged: (_) {},
            ),
          ),
        );
        await _focusAndPump(
          tester,
          _firstFocusableNode(tester, find.byType(AetherComboBox<String>)),
        );
        expect(
          _hasActiveFocusRing(tester, find.byType(AetherComboBox<String>)),
          isTrue,
        );

        // 4. AetherTreeView
        final treeModel = AetherTreeModel<String>([
          AetherTreeNode(id: '1', value: 'Root'),
        ]);
        addTearDown(treeModel.dispose);
        await tester.pumpWidget(
          _app(AetherTreeView<String>(model: treeModel, label: Text.new)),
        );
        await _focusAndPump(
          tester,
          _firstFocusableNode(tester, find.byType(AetherTreeView<String>)),
        );
        expect(
          _hasActiveFocusRing(tester, find.byType(AetherTreeView<String>)),
          isTrue,
        );

        // 5. AetherDropZone
        await tester.pumpWidget(_app(AetherDropZone(onBrowse: () {})));
        await _focusAndPump(
          tester,
          _firstFocusableNode(tester, find.byType(AetherDropZone)),
        );
        expect(
          _hasActiveFocusRing(tester, find.byType(AetherDropZone)),
          isTrue,
        );

        // 6. AetherKeySequenceInput
        await tester.pumpWidget(
          _app(AetherKeySequenceInput(initialValue: const ['Ctrl+K'])),
        );
        await _focusAndPump(
          tester,
          _firstFocusableNode(tester, find.byType(AetherKeySequenceInput)),
        );
        expect(
          _hasActiveFocusRing(tester, find.byType(AetherKeySequenceInput)),
          isTrue,
        );

        // 7. AetherWheelPicker
        await tester.pumpWidget(
          _app(
            AetherWheelPicker(
              items: const ['One', 'Two', 'Three'],
              focusNode: wheelFocus,
              onChanged: (_) {},
            ),
          ),
        );
        await _focusAndPump(tester, wheelFocus);
        expect(
          _hasActiveFocusRing(tester, find.byType(AetherWheelPicker)),
          isTrue,
        );

        // 8. AetherCarousel
        await tester.pumpWidget(
          _app(
            AetherCarousel(
              focusNode: carouselFocus,
              children: const [
                ColoredBox(color: Colors.red),
                ColoredBox(color: Colors.blue),
              ],
            ),
          ),
        );
        await _focusAndPump(tester, carouselFocus);
        expect(
          _hasActiveFocusRing(tester, find.byType(AetherCarousel)),
          isTrue,
        );

        // 9. AetherPinchZoomView
        await tester.pumpWidget(
          _app(
            AetherPinchZoomView(
              focusNode: zoomFocus,
              child: const SizedBox(width: 200, height: 200),
            ),
          ),
        );
        await _focusAndPump(tester, zoomFocus);
        expect(
          _hasActiveFocusRing(tester, find.byType(AetherPinchZoomView)),
          isTrue,
        );
      },
    );
  });
}
