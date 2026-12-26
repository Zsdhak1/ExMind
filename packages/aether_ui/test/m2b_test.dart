import 'package:aether_ui/aether_ui.dart';
import 'package:aether_ui/surface_lab.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget app(Widget child, {bool reduced = false}) => MaterialApp(
  home: AetherTheme(
    data: AetherThemeData(reduceMotion: reduced),
    child: AetherOverlayHost(
      child: Scaffold(body: Center(child: child)),
    ),
  ),
);
const tick = Duration(milliseconds: 50);
void main() {
  testWidgets('form validation, shake, auto growth and counter', (t) async {
    final key = GlobalKey<AetherFormFieldState<String>>();
    final area = GlobalKey<AetherTextAreaState>();
    await t.pumpWidget(
      app(
        AetherFormField<String>(
          key: key,
          label: 'Notes',
          requiredIndicator: true,
          horizontal: true,
          helper: 'Help',
          validator: (s) => s == null ? 'Required' : null,
          builder: (f) => AetherTextArea(
            key: area,
            invalid: f.hasError,
            minLines: 2,
            autoGrow: true,
            maxLength: 20,
            onChanged: f.didChange,
          ),
        ),
      ),
    );
    expect(key.currentState!.validate(), isFalse);
    await t.pumpAndSettle();
    expect(find.text('Required'), findsOneWidget);
    final initial = t.getSize(find.byType(AetherTextArea)).height;
    await t.enterText(find.byType(EditableText), 'a\nb\nc\nd');
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(t.getSize(find.byType(AetherTextArea)).height, greaterThan(initial));
    area.currentState!.shake();
    expect(key.currentState!.validate(), isTrue);
    await t.pumpAndSettle();
    expect(find.text('7/20'), findsOneWidget);
    expect(find.text('Help'), findsOneWidget);
  });
  testWidgets('vertical scrollbar expands and fades', (t) async {
    await t.pumpWidget(
      app(
        const SizedBox(
          width: 240,
          height: 140,
          child: AetherScrollView(child: SizedBox(height: 1000)),
        ),
      ),
    );
    final bar = find.byType(AetherScrollBar);
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    await mouse.moveTo(t.getCenter(bar) + const Offset(116, 0));
    await t.pumpAndSettle();
    expect(t.getSize(bar), const Size(240, 140));
    await mouse.moveTo(Offset.zero);
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    await mouse.removePointer();
  });
  testWidgets('FAB dimensions and label collapse', (t) async {
    bool expanded = true;
    await t.pumpWidget(
      app(
        Column(
          children: [
            for (final size in AetherControlSize.values)
              AetherFab(size: size, icon: AetherIcons.add, onPressed: () {}),
            StatefulBuilder(
              builder: (_, update) => AetherExtendedFab(
                icon: AetherIcons.add,
                label: 'Create',
                expanded: expanded,
                onPressed: () => update(() => expanded = false),
              ),
            ),
          ],
        ),
      ),
    );
    for (final (i, d) in [40.0, 56.0, 96.0].indexed) {
      expect(t.getSize(find.byType(AetherFab).at(i)), Size.square(d));
    }
    final fab = find.byType(AetherExtendedFab);
    expect(t.getSize(fab).width, greaterThan(56));
    await t.tap(fab);
    await t.pumpAndSettle();
    expect(t.getSize(fab).width, 56);
  });
  testWidgets('coincident thumbs split in either direction', (t) async {
    var v = const RangeValues(50, 50);
    await t.pumpWidget(
      app(
        StatefulBuilder(
          builder: (_, update) => SizedBox(
            width: 218,
            child: AetherRangeSlider(
              values: v,
              max: 100,
              onChanged: (n) => update(() => v = n),
            ),
          ),
        ),
      ),
    );
    await t.drag(find.byType(AetherRangeSlider), const Offset(-40, 0));
    await t.pumpAndSettle();
    expect(v, const RangeValues(30, 50));
    await t.drag(find.byType(AetherRangeSlider), const Offset(40, 0));
    await t.pumpAndSettle();
    expect(v, const RangeValues(30, 70));
  });

  for (final widget in const <Widget>[
    AetherProgressBar(),
    AetherProgressBar(value: .6, wavy: true),
    AetherBusyIndicator(),
    AetherBusyIndicator(morphing: false),
    AetherSkeleton(),
  ]) {
    testWidgets(
      'viewport stops and resumes $widget mode ${widget is AetherBusyIndicator
          ? widget.morphing
          : widget is AetherProgressBar
          ? widget.wavy
          : false}',
      (t) async {
        final scroll = ScrollController();
        addTearDown(scroll.dispose);
        await t.pumpWidget(
          app(
            SizedBox(
              height: 100,
              child: SingleChildScrollView(
                controller: scroll,
                child: Column(children: [widget, const SizedBox(height: 900)]),
              ),
            ),
          ),
        );
        await t.pump(tick);
        await t.pump(tick);
        expect(find.byType(AetherViewportActivity), findsOneWidget);
        expect(t.binding.transientCallbackCount, greaterThan(0));
        scroll.jumpTo(650);
        await t.pump();
        await t.pump(tick);
        expect(t.binding.transientCallbackCount, 0);
        scroll.jumpTo(0);
        await t.pump();
        await t.pump(tick);
        expect(t.binding.transientCallbackCount, greaterThan(0));
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets('reduced feedback is static', (t) async {
    await t.pumpWidget(
      app(
        const Column(
          children: [
            AetherSkeleton(),
            AetherProgressBar(),
            AetherBusyIndicator(),
          ],
        ),
        reduced: true,
      ),
    );
    await t.pumpAndSettle();
    expect(t.binding.transientCallbackCount, 0);
  });
  testWidgets('toast layer, FIFO, action, enter, reflow and timeout', (
    t,
  ) async {
    await t.pumpWidget(app(const Text('base')));
    final q = AetherToastManager.of(t.element(find.text('base')));
    var actions = 0;
    for (int i = 0; i < 5; i++) {
      q.show(
        'notice $i',
        duration: i == 4 ? const Duration(seconds: 1) : Duration.zero,
        actionLabel: i == 3 ? 'Undo' : null,
        onAction: () => actions++,
      );
    }
    await t.pump();
    await t.pump(tick);
    expect(
      t.widget<AetherOverlayAnchor>(find.byType(AetherOverlayAnchor)).layer.z,
      600,
    );
    expect(q.visibleCount, 4);
    expect(find.text('notice 4'), findsNothing);
    double opacity() => t
        .widget<Opacity>(
          find
              .ancestor(
                of: find.byType(AetherToastBanner).first,
                matching: find.byType(Opacity),
              )
              .first,
        )
        .opacity;
    expect(opacity(), inExclusiveRange(0, 1));
    await t.pumpAndSettle();
    final y = t.getCenter(find.text('notice 0')).dy;
    await t.tap(find.text('Undo'));
    await t.pump();
    await t.pump(tick);
    expect(actions, 1);
    expect(find.text('notice 3'), findsOneWidget);
    expect(t.getCenter(find.text('notice 0')).dy, greaterThan(y));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('notice 4'), findsOneWidget);
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.pumpAndSettle();
    expect(q.length, 3);
    q.dismissAll();
    await t.pumpAndSettle();
    expect(q.length, 0);
    expect(find.byType(AetherToastBanner), findsNothing);
  });
  test('bounded arithmetic parser', () {
    expect(AetherNumericParser.parse('12.5 * 2 + 1'), 26);
    expect(AetherNumericParser.parse('-(3 + 2) / .5'), -10);
    expect(AetherNumericParser.parse('1-2-3'), -4);
    for (final s in [
      '',
      '1/0',
      '(2',
      '2^3',
      'NaN',
      'alert(1)',
      '1 2',
      '4+',
      '-' * 100 + '1',
    ]) {
      expect(AetherNumericParser.tryParse(s), isNull);
    }
  });
  testWidgets('float precision clamp and modifier scrub', (t) async {
    double v = 0;
    await t.pumpWidget(
      app(
        StatefulBuilder(
          builder: (_, update) => AetherDoubleSpinBox(
            value: v,
            prefix: 'Gain',
            stepSize: 1,
            to: 200,
            onChanged: (n) => update(() => v = n),
          ),
        ),
      ),
    );
    Future<void> input(String text) async {
      await t.enterText(find.byType(EditableText), text);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
    }

    await input('12.5 * 2 + 1.2356');
    expect(v, 26.24);
    await input('999');
    expect(v, 200);
    await input('-5');
    expect(v, 0);
    for (final (key, expected) in [
      (LogicalKeyboardKey.shiftLeft, 100.0),
      (LogicalKeyboardKey.controlLeft, 101.0),
    ]) {
      await t.sendKeyDownEvent(key);
      await t.drag(find.text('Gain'), const Offset(40, 0));
      await t.sendKeyUpEvent(key);
      await t.pumpAndSettle();
      expect(v, expected);
    }
  });
  testWidgets('integer wheel and keyboard bounds', (t) async {
    int v = 8;
    await t.pumpWidget(
      app(
        StatefulBuilder(
          builder: (_, update) => AetherSpinBox(
            value: v,
            stepSize: 3,
            to: 10,
            onChanged: (n) => update(() => v = n),
          ),
        ),
      ),
    );
    final edit = find.byType(EditableText);
    await t.tap(edit);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pump();
    expect(v, 10);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    expect(v, 7);
    await t.sendEventToBinding(
      PointerScrollEvent(
        position: t.getCenter(edit),
        scrollDelta: const Offset(0, -20),
      ),
    );
    await t.pump();
    expect(v, 10);
  });
  testWidgets('range merges strictly below 44 and stops at minimum span', (
    t,
  ) async {
    var v = const RangeValues(20, 64);
    await t.pumpWidget(
      app(
        StatefulBuilder(
          builder: (_, update) => SizedBox(
            width: 118,
            child: AetherRangeSlider(
              values: v,
              max: 100,
              minSpan: 8,
              alwaysShowBubble: true,
              onChanged: (n) => update(() => v = n),
            ),
          ),
        ),
      ),
    );
    expect(find.text('20'), findsOneWidget);
    final g = await t.startGesture(
      t.getCenter(find.byType(AetherRangeSlider)) - const Offset(30, 0),
    );
    await g.moveBy(const Offset(1, 0));
    await t.pumpAndSettle();
    expect(find.text('21 – 64'), findsOneWidget);
    await g.moveBy(const Offset(90, 0));
    await g.up();
    await t.pumpAndSettle();
    expect(v, const RangeValues(56, 64));
  });
  testWidgets('settings exit freezes rect while fading', (t) async {
    await t.pumpWidget(
      app(
        const SizedBox(
          width: 300,
          child: AetherSettingGroup(
            children: [
              AetherSettingRow(title: 'One'),
              AetherSettingRow(title: 'Two'),
            ],
          ),
        ),
      ),
    );
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    await mouse.moveTo(t.getCenter(find.text('One')));
    await t.pumpAndSettle();
    final indicator = t
        .widget<AetherHoverIndicatorLayer>(
          find.byType(AetherHoverIndicatorLayer),
        )
        .controller;
    expect(indicator.opacity, 1);
    await mouse.moveTo(t.getCenter(find.text('Two')));
    await t.pump(tick);
    await mouse.moveTo(Offset.zero);
    await t.pump();
    final rect = indicator.rect;
    await t.pump(tick);
    expect(indicator.rect, rect);
    expect(indicator.opacity, inExclusiveRange(0, 1));
    await t.pumpAndSettle();
    expect(indicator.opacity, 0);
    await mouse.removePointer();
  });
  for (final multi in [false, true]) {
    testWidgets('accordion multiple $multi', (t) async {
      await t.pumpWidget(
        app(
          AetherAccordion(
            multiple: multi,
            children: const [
              AetherExpander(title: 'A', child: Text('alpha')),
              AetherExpander(title: 'B', child: Text('beta')),
            ],
          ),
        ),
      );
      for (final s in ['A', 'B']) {
        await t.tap(find.text(s));
        await t.pumpAndSettle();
      }
      expect(find.text('alpha'), multi ? findsOneWidget : findsNothing);
      expect(find.text('beta'), findsOneWidget);
    });
  }
  testWidgets('split opens menu and turns chevron', (t) async {
    await t.pumpWidget(
      app(
        AetherSplitButton(
          label: 'Save',
          onPressed: () {},
          items: const [AetherMenuItem('Copy')],
        ),
      ),
    );
    final icon = find.descendant(
      of: find.byType(AetherSplitButton),
      matching: find.byType(AetherIcon),
    );
    double rotation() => t
        .widget<Transform>(
          find.ancestor(of: icon, matching: find.byType(Transform)).first,
        )
        .transform
        .entry(0, 0);
    await t.tap(icon);
    await t.pumpAndSettle();
    expect(find.text('Copy'), findsOneWidget);
    expect(rotation(), closeTo(-1, .001));
    await t.tapAt(Offset.zero);
    await t.pumpAndSettle();
    expect(rotation(), 1);
  });
  testWidgets('dial staggers from primary and closes via scrim', (t) async {
    await t.pumpWidget(
      app(
        AetherFabMenu(
          items: [
            for (final s in ['Far', 'Middle', 'Near'])
              AetherFabMenuItem(s, icon: AetherIcons.add, onPressed: () {}),
          ],
        ),
      ),
    );
    await t.tap(find.byType(AetherFab));
    await t.pump();
    await t.pump(tick);
    double scale(String s) => t
        .widget<Transform>(
          find
              .ancestor(of: find.text(s), matching: find.byType(Transform))
              .first,
        )
        .transform
        .entry(0, 0);
    expect(scale('Near'), greaterThan(scale('Far')));
    expect(scale('Far'), greaterThanOrEqualTo(.78));
    await t.pumpAndSettle();
    expect(scale('Far'), 1);
    await t.tap(find.byType(AetherFab));
    await t.pumpAndSettle();
    expect(find.text('Near'), findsNothing);
  });

  testWidgets(
    'AetherTextField supports autofocus, monospace/custom style, label, helperText and errorText',
    (t) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await t.pumpWidget(
        app(
          Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              AetherTextField(
                focusNode: focus,
                autofocus: true,
                monospace: true,
                style: const TextStyle(letterSpacing: 1.5),
                label: 'Snippet',
                helperText: 'Enter code expression',
                hintText: 'x + 1',
              ),
              const AetherTextField(
                label: 'Title',
                helperText: 'Hidden when error is set',
                errorText: 'Title is required',
              ),
            ],
          ),
        ),
      );
      await t.pump();
      expect(focus.hasFocus, isTrue);
      expect(find.text('Snippet'), findsOneWidget);
      expect(find.text('Enter code expression'), findsOneWidget);
      expect(find.text('Title is required'), findsOneWidget);
      expect(find.text('Hidden when error is set'), findsNothing);

      final firstField = t.widget<TextField>(find.byType(TextField).first);
      expect(firstField.style?.letterSpacing, 1.5);
      expect(
        firstField.style?.fontFamily,
        AetherThemeData().typography.monoBody.fontFamily,
      );
    },
  );

  testWidgets(
    'AetherProgressBar supports semantic tone, custom colors and height',
    (t) async {
      await t.pumpWidget(
        app(
          const Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              AetherProgressBar(value: 0.6, tone: AetherTone.success),
              AetherProgressBar(
                value: 0.4,
                color: Color(0xffd97706),
                trackColor: Color(0xff332211),
                height: 8,
              ),
            ],
          ),
        ),
      );
      await t.pumpAndSettle();
      final painters = t
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((w) => w.painter)
          .whereType<AetherLinearProgressPainter>()
          .toList();
      expect(painters, hasLength(2));
      final colors = AetherThemeData().colors;
      expect(painters[0].ink, colors.semantic.success.base);
      expect(painters[0].trackColor, colors.semantic.success.container);
      expect(painters[0].strokeWidth, 4);

      expect(painters[1].ink, const Color(0xffd97706));
      expect(painters[1].trackColor, const Color(0xff332211));
      expect(painters[1].strokeWidth, 8);
      expect(
        t.getSize(find.byType(AetherProgressBar).last).height,
        closeTo(8, .01),
      );
    },
  );

  testWidgets(
    'AetherToastManager avoids keyboard viewInsets, honors extraMargin, and centers top on compact',
    (t) async {
      t.view.physicalSize = const Size(380, 720);
      t.view.devicePixelRatio = 1;
      t.view.viewInsets = const FakeViewPadding(bottom: 260);
      addTearDown(t.view.reset);
      late BuildContext ctx;
      await t.pumpWidget(
        MaterialApp(
          home: AetherTheme(
            data: AetherThemeData(),
            child: AetherOverlayHost(
              toastAdaptToMobile: true,
              toastExtraMargin: const EdgeInsets.only(top: 12),
              child: Scaffold(
                body: Builder(
                  builder: (c) {
                    ctx = c;
                    return const Text('Base');
                  },
                ),
              ),
            ),
          ),
        ),
      );
      AetherToastManager.of(ctx).show('Saved', duration: Duration.zero);
      await t.pump();
      await t.pump(const Duration(milliseconds: 350));
      final toastRect = t.getRect(
        find
            .ancestor(
              of: find.text('Saved'),
              matching: find.byType(AetherSurfaceBox),
            )
            .first,
      );
      // On compact adaptToMobile -> topCenter (margin 16 + extra top 12).
      expect(toastRect.center.dx, closeTo(190, 2));
      expect(toastRect.top, lessThan(100));

      // Verify bottom toast lifts above 260px soft keyboard + extraMargin.
      t.view.viewInsets = const FakeViewPadding(bottom: 260);
      await t.pumpWidget(
        MaterialApp(
          home: AetherTheme(
            data: AetherThemeData(),
            child: AetherOverlayHost(
              key: const ValueKey('bottom-host'),
              toastExtraMargin: const EdgeInsets.only(bottom: 40),
              child: Scaffold(
                body: Builder(
                  builder: (c) {
                    ctx = c;
                    return const Text('Base2');
                  },
                ),
              ),
            ),
          ),
        ),
      );
      AetherToastManager.of(ctx).show('AboveKeyboard', duration: Duration.zero);
      await t.pump();
      await t.pump(const Duration(milliseconds: 350));
      expect(t.getRect(find.text('AboveKeyboard')).bottom, lessThan(720 - 300));
    },
  );

  testWidgets('AetherTextField and AetherTextArea forward IME attributes', (
    t,
  ) async {
    await t.pumpWidget(
      app(
        const Column(
          children: [
            AetherTextField(
              textInputAction: TextInputAction.search,
              textCapitalization: TextCapitalization.words,
              autofillHints: [AutofillHints.email],
              scrollPadding: EdgeInsets.all(42),
            ),
            AetherTextArea(
              textInputAction: TextInputAction.send,
              textCapitalization: TextCapitalization.sentences,
              autofillHints: [AutofillHints.name],
              scrollPadding: EdgeInsets.all(30),
            ),
          ],
        ),
      ),
    );
    final fields = t.widgetList<TextField>(find.byType(TextField)).toList();
    expect(fields, hasLength(2));
    expect(fields[0].textInputAction, TextInputAction.search);
    expect(fields[0].textCapitalization, TextCapitalization.words);
    expect(fields[0].autofillHints, [AutofillHints.email]);
    expect(fields[0].scrollPadding, const EdgeInsets.all(42));
    expect(fields[1].textInputAction, TextInputAction.send);
    expect(fields[1].textCapitalization, TextCapitalization.sentences);
    expect(fields[1].autofillHints, [AutofillHints.name]);
    expect(fields[1].scrollPadding, const EdgeInsets.all(30));
  });
}
