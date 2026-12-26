import 'package:aether_ui/aether_ui.dart';
import 'package:aether_ui/src/interaction/magnetic.dart' show MotionTransform;
import 'package:aether_ui/surface_lab.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> mount(WidgetTester t, Widget child, {bool reduced = false}) async {
  final theme = AetherThemeData(reduceMotion: reduced);
  await t.pumpWidget(
    MaterialApp(
      theme: theme.toThemeData(),
      home: AetherTheme(
        data: theme,
        child: Scaffold(body: Center(child: child)),
      ),
    ),
  );
  await t.pump();
}

Future<void> advance(WidgetTester t, [int ms = 600]) async {
  await t.pump();
  await t.pump(Duration(milliseconds: ms));
}

Finder inside(Type parent, Type child) =>
    find.descendant(of: find.byType(parent), matching: find.byType(child));
Matrix4 matrix(WidgetTester t, Type parent, {bool last = false}) {
  final all = inside(parent, MotionTransform);
  final f = last ? all.last : all.first;
  return t.widget<MotionTransform>(f).matrix(t.getSize(f));
}

// Replay the current painters, retaining actual geometry even during overshoot.
List<(RRect, Paint)> boxes(WidgetTester t, Type parent) {
  final canvas = TestRecordingCanvas();
  for (final e in inside(parent, CustomPaint).evaluate()) {
    (e.widget as CustomPaint).painter?.paint(canvas, e.size!);
  }
  return [
    for (final call in canvas.invocations)
      if (call.invocation.memberName == #drawRRect)
        (
          call.invocation.positionalArguments[0] as RRect,
          call.invocation.positionalArguments[1] as Paint,
        ),
  ];
}

void main() {
  otherControls();
  testWidgets('Expressive surface stays solid until lighting is requested', (
    t,
  ) async {
    AetherExpressiveShape surface() => t.widget<AetherExpressiveShape>(
      inside(AetherExpressiveButton, AetherExpressiveShape),
    );
    await mount(
      t,
      AetherExpressiveButton(illuminated: false, onPressed: () {}),
    );
    expect(surface().highlight, 0);
    expect(surface().glowRadius, 0);
    final finger = await t.startGesture(
      t.getCenter(find.byType(AetherExpressiveButton)),
    );
    await advance(t, 80);
    expect(surface().highlight, 0);
    expect(surface().glowRadius, 0);
    expect(surface().amplitude, lessThan(1));
    await finger.up();
    await mount(t, AetherExpressiveButton(onPressed: () {}));
    expect(surface().highlight, greaterThan(0));
    expect(surface().glowRadius, greaterThan(0));
  });
  testWidgets(
    'magnet normalizes and clamps both axes, suppresses touch and reduced motion',
    (_) async {
      final c = AetherMagneticController(pressedRetention: .45);
      addTearDown(c.dispose);
      c.track(const Offset(120, -2), const Size(100, 40));
      expect(c.target, const Offset(4, -2.8));
      c.pressed = true;
      expect(c.target, const Offset(1.8, -1.26));
      c.configure(reduceMotion: false, hoverSuppressed: true);
      c.track(Offset.zero, const Size(100, 40));
      expect(c.target, Offset.zero);
      c.configure(reduceMotion: true, hoverSuppressed: false);
      c.track(Offset.zero, const Size(100, 40));
      expect(c.offset, Offset.zero);
      expect(c.target, Offset.zero);
    },
  );
  testWidgets('magnet paints beyond fixed hit bounds without rebuilding', (
    t,
  ) async {
    var buildCount = 0, hits = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (e, _) {
      if (e.widget is AetherMagneticRegion) buildCount++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);
    final c = AetherMagneticController(maxOffsetX: 12);
    addTearDown(c.dispose);
    await mount(
      t,
      AetherMagneticRegion(
        controller: c,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => hits++,
          child: const SizedBox(width: 100, height: 40),
        ),
      ),
    );
    final region = find.byType(AetherMagneticRegion), rect = t.getRect(region);
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    final point = rect.centerRight - const Offset(1, 0);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(point);
    for (var i = 0; i < 42; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(matrix(t, AetherMagneticRegion).storage[12], closeTo(11.76, .01));
    expect(t.getRect(region), rect);
    expect(buildCount, 1);
    await mouse.down(point);
    await t.pump();
    expect(c.target.dx, closeTo(5.88, .01));
    await mouse.up();
    await mouse.down(point + const Offset(4, 0));
    await mouse.up();
    expect(hits, 1);
    await mouse.removePointer();
    await advance(t, 1200);
    expect(c.offset, Offset.zero);
    expect(buildCount, 1);
  });
  testWidgets(
    'segments snap, fade in place, hide while dragging and rebound at the edge',
    (t) async {
      var value = 0;
      await mount(
        t,
        StatefulBuilder(
          builder: (_, set) => SizedBox(
            width: 306,
            child: AetherSegmentedControl<int>(
              segments: const [
                AetherSegment(value: 0, label: 'A'),
                AetherSegment(value: 1, label: 'B', enabled: false),
                AetherSegment(value: 2, label: 'C'),
              ],
              value: value,
              onChanged: (v) => set(() => value = v),
            ),
          ),
        ),
      );
      final hover = t
          .widget<AetherHoverIndicatorLayer>(
            find.byType(AetherHoverIndicatorLayer),
          )
          .controller;
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      final a = t.getCenter(find.text('A')), c = t.getCenter(find.text('C'));
      await mouse.moveTo(c);
      expect(hover.rect!.left, 203);
      await advance(t);
      expect(hover.opacity, 1);
      final rect = hover.rect;
      await mouse.moveTo(Offset.zero);
      await advance(t, 45);
      expect(hover.opacity, inExclusiveRange(0, 1));
      expect(hover.rect, rect);
      await advance(t);
      expect(hover.opacity, 0);
      expect(hover.rect, rect);
      await mouse.moveTo(a);
      await advance(t);
      expect(hover.opacity, 0);
      await mouse.moveTo(c);
      await advance(t);
      await mouse.down(c);
      await mouse.moveBy(const Offset(100, 0));
      await advance(t);
      expect(hover.dragging, isTrue);
      expect(hover.opacity, 0);
      RRect pill() => boxes(t, AetherSegmentedControl<int>).last.$1;
      expect(pill().center.dx, closeTo(253 + 22 / 1.45, .02));
      expect(pill().width, closeTo(108, .02));
      await mouse.up();
      await advance(t);
      expect(value, 2);
      expect(pill().center.dx, closeTo(253, .02));
      await mouse.moveTo(c);
      await mouse.down(c);
      await mouse.moveTo(a);
      await mouse.up();
      await advance(t);
      expect(value, 0);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await advance(t);
      expect(value, 2);
      await mouse.removePointer();
    },
  );
  for (final size in AetherControlSize.values) {
    testWidgets('bipolar slider $size draws from half with a 2px center tick', (
      t,
    ) async {
      for (final value in [.25, .75]) {
        await mount(
          t,
          SizedBox(
            width: 300,
            child: AetherSlider(
              value: value,
              size: size,
              bipolar: true,
              onChanged: (_) {},
            ),
          ),
        );
        await advance(t);
        final b = boxes(t, AetherSlider),
            track = b.first.$1,
            fill = b[1].$1,
            tick = b[2].$1;
        expect(track.height, 4 + size.index);
        expect(tick.width, 2);
        expect(tick.height, track.height + 4);
        expect(tick.center.dx, 150);
        expect(value < .5 ? fill.right : fill.left, 150);
        expect(fill.width, closeTo(track.width / 4, .01));
      }
    });
  }
  testWidgets(
    'slider snaps, paints a formatted bubble and resets on double tap',
    (t) async {
      double value = 0;
      await mount(
        t,
        StatefulBuilder(
          builder: (_, set) => SizedBox(
            width: 318,
            child: AetherSlider(
              value: value,
              max: 100,
              defaultValue: 25,
              divisions: 4,
              showTicks: true,
              prefix: 'Vol ',
              suffix: '%',
              onChanged: (v) => set(() => value = v),
            ),
          ),
        ),
      );
      final f = find.byType(AetherSlider),
          point = t.getCenter(f) + const Offset(80, 0);
      final before = AetherHaptics.shared.count;
      final finger = await t.startGesture(point);
      await advance(t);
      expect(value, 75);
      expect(AetherHaptics.shared.count, greaterThan(before));
      final b = boxes(t, AetherSlider);
      expect(b.first.$1.height, 6.5);
      expect(b.last.$1.height, greaterThanOrEqualTo(22));
      expect(t.getSemantics(f).value, 'Vol 75%');
      await finger.up();
      await t.pump(const Duration(milliseconds: 90));
      await t.tapAt(point);
      await t.pump();
      expect(value, 25);
      await advance(t);
      expect(boxes(t, AetherSlider).last.$1.height, lessThan(22));
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pump();
      expect(value, 50);
      await t.sendKeyEvent(LogicalKeyboardKey.end);
      await t.pump();
      expect(value, 100);
    },
  );
  testWidgets(
    'field expands outwards without moving editor and shakes on the paint layer',
    (t) async {
      final controller = AetherTextFieldController(text: 'abc');
      addTearDown(controller.dispose);
      await mount(
        t,
        SizedBox(
          width: 410,
          child: AetherTextField(
            controller: controller,
            invalid: true,
            password: true,
            clearable: true,
            leadingIcon: AetherIcons.lock,
            showCounter: true,
            maxLength: 12,
            pill: true,
          ),
        ),
      );
      final editor = find.byType(EditableText), before = t.getRect(editor);
      final normal = boxes(t, AetherTextField).first.$1.outerRect;
      await t.tap(editor);
      await advance(t, 1100);
      final b = boxes(t, AetherTextField);
      expect(b.first.$2.strokeWidth, 4);
      expect(b.first.$2.color.a, closeTo(.26, .005));
      expect(b[1].$1.outerRect, normal.inflate(2));
      expect(
        b[2].$2.color.toARGB32(),
        AetherTheme.colorsOf(t.element(editor)).danger.toARGB32(),
      );
      expect(t.getRect(editor), before);
      final old = controller.value;
      controller.shake();
      await t.pump();
      for (final (ms, x) in [(48, -7), (56, 6), (52, -4), (48, 2), (46, 0)]) {
        await t.pump(Duration(milliseconds: ms));
        expect(matrix(t, AetherTextField).storage[12], closeTo(x, .02));
        expect(controller.value, old);
      }
      expect(t.widget<EditableText>(editor).obscureText, isTrue);
      await t.tap(find.bySemanticsLabel('Show password'));
      await t.pump();
      expect(t.widget<EditableText>(editor).obscureText, isFalse);
      await t.tap(find.bySemanticsLabel('Clear'));
      await t.pump();
      expect(controller.text, isEmpty);
      await t.enterText(editor, 'abc');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      expect(controller.text, isEmpty);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      expect(t.widget<EditableText>(editor).focusNode.hasFocus, isFalse);
    },
  );
  testWidgets(
    'expressive hit contour, activation, pressure and viewport pause',
    (t) async {
      var running = false;
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await mount(
        t,
        StatefulBuilder(
          builder: (_, set) => SizedBox(
            height: 180,
            child: SingleChildScrollView(
              controller: scroll,
              child: Column(
                children: [
                  AetherExpressiveButton(
                    heroSize: 80,
                    running: running,
                    onPressed: () => set(() => running = !running),
                  ),
                  const SizedBox(height: 900),
                ],
              ),
            ),
          ),
        ),
      );
      final f = find.byType(AetherExpressiveShape),
          state = t.state<AetherExpressiveShapeState>(f);
      final corner = t.getTopLeft(f) + const Offset(3, 3);
      expect(state.containsPoint(const Offset(3, 3), t.getSize(f)), isFalse);
      await t.tapAt(corner);
      await t.pump();
      expect(running, isFalse);
      await t.tap(f);
      await advance(t, 30);
      expect(running, isTrue);
      expect(state.widget.shape, AetherShapeType.cookie9);
      expect(state.morphProgress, inExclusiveRange(0, 1));
      await advance(t);
      expect(state.isTicking, isTrue);
      final angle = state.geometry.rotation;
      await t.pump(const Duration(milliseconds: 40));
      expect(state.geometry.rotation - angle, closeTo(.96, .001));
      final g = await t.startGesture(t.getCenter(f));
      await advance(t);
      expect(state.geometry.amplitude, closeTo(.78, .002));
      expect(
        matrix(t, AetherExpressiveButton).storage.first,
        closeTo(.90, .002),
      );
      await g.cancel();
      await advance(t);
      scroll.jumpTo(420);
      await advance(t);
      expect(state.isTicking, isFalse);
      final paused = state.geometry.rotation;
      await advance(t);
      expect(state.geometry.rotation, paused);
      scroll.jumpTo(0);
      await advance(t);
      expect(state.isTicking, isTrue);
    },
  );
  testWidgets(
    'wide button limits compression to eight pixels and morphs corners',
    (t) async {
      await mount(
        t,
        SizedBox(
          width: 320,
          child: AetherButton(label: 'Wide', onPressed: () {}),
        ),
      );
      final initial = boxes(t, AetherButton).last.$1.tlRadiusX;
      final g = await t.startGesture(t.getCenter(find.byType(AetherButton)));
      await advance(t, 180);
      expect(matrix(t, AetherButton).storage.first, closeTo(.975, .0001));
      expect(
        boxes(t, AetherButton).last.$1.tlRadiusX,
        closeTo(initial * .62, .01),
      );
      await g.up();
      await advance(t);
      expect(boxes(t, AetherButton).last.$1.tlRadiusX, closeTo(initial, .01));
    },
  );
}

void otherControls() {
  test('size tokens follow density and keep distinct icon sizes', () {
    for (final density in AetherDensity.values) {
      final m = AetherMetrics(density);
      expect(AetherControlSize.values.map((s) => s.height(m)), [
        m.smallControlHeight,
        m.controlHeight,
        m.largeControlHeight,
      ]);
      expect(AetherControlSize.values.map((s) => s.icon(m)), [
        m.iconSizeButton - 2,
        m.iconSizeButton,
        m.iconSizeButton + 2,
      ]);
    }
  });
  test('badge visibility respects dot, zero and label overrides', () {
    expect(const AetherBadge().visible, isFalse);
    expect(const AetherBadge(showZero: true).visible, isTrue);
    expect(const AetherBadge(dot: true).visible, isTrue);
    expect(const AetherBadge(label: 'New').visible, isTrue);
  });
  testWidgets(
    'active cookie rejects valleys but accepts lobes at equal radius',
    (t) async {
      var taps = 0;
      await mount(
        t,
        AetherExpressiveButton(
          checked: true,
          spinWhenActive: false,
          heroSize: 80,
          onPressed: () => taps++,
        ),
      );
      final center = t.getCenter(find.byType(AetherExpressiveButton));
      await t.tapAt(center - const Offset(36, 0));
      await t.pump();
      expect(taps, 0);
      await t.tapAt(center + const Offset(36, 0));
      await t.pump();
      expect(taps, 1);
    },
  );
  testWidgets(
    'continuous slider drag preserves fractional values and stops at bounds',
    (t) async {
      double value = 0;
      await mount(
        t,
        StatefulBuilder(
          builder: (_, set) => SizedBox(
            width: 218,
            child: AetherSlider(
              value: value,
              onChanged: (v) => set(() => value = v),
            ),
          ),
        ),
      );
      final mid = t.getCenter(find.byType(AetherSlider));
      final drag = await t.startGesture(mid);
      await t.pump();
      expect(value, .5);
      await drag.moveBy(const Offset(37, 0));
      await t.pump();
      expect(value, closeTo(.685, .0001));
      await drag.moveBy(const Offset(150, 0));
      await t.pump();
      expect(value, 1);
      await drag.up();
    },
  );
  testWidgets(
    'reduced motion settles selection and suppresses spin and shake',
    (t) async {
      final editor = AetherTextFieldController();
      addTearDown(editor.dispose);
      var checked = false;
      await mount(
        t,
        StatefulBuilder(
          builder: (_, set) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AetherTag(
                label: 'Filter',
                checked: checked,
                onChanged: (v) => set(() => checked = v),
              ),
              AetherExpressiveButton(running: true, onPressed: () {}),
              AetherTextField(controller: editor),
            ],
          ),
        ),
        reduced: true,
      );
      await t.tap(find.text('Filter'));
      editor.shake();
      await advance(t, 48);
      expect(matrix(t, AetherTag, last: true).storage.first, 1);
      expect(matrix(t, AetherTextField).storage[12], 0);
      expect(
        t
            .state<AetherExpressiveShapeState>(
              find.byType(AetherExpressiveShape),
            )
            .isTicking,
        isFalse,
      );
    },
  );
  for (final size in AetherControlSize.values) {
    testWidgets(
      '$size buttons exercise all styles and tones with pointer and keyboard',
      (t) async {
        var taps = 0;
        for (final tone in AetherTone.values) {
          await mount(
            t,
            Wrap(
              children: [
                for (final v in AetherButtonVariant.values)
                  AetherButton(
                    label: v.name,
                    size: size,
                    variant: v,
                    tone: tone,
                    leadingIcon: AetherIcons.add,
                    trailingIcon: AetherIcons.check,
                    onPressed: () => taps++,
                  ),
                for (final v in AetherIconButtonVariant.values)
                  AetherIconButton(
                    icon: AetherIcons.star,
                    semanticLabel: v.name,
                    variant: v,
                    tone: tone,
                    size: size,
                    onPressed: () => taps++,
                  ),
              ],
            ),
          );
          expect(find.byType(AetherTouchHitArea), findsNWidgets(5));
          final start = taps;
          for (final type in [AetherButton, AetherIconButton]) {
            final f = find.byType(type);
            for (var i = 0; i < f.evaluate().length; i++) {
              await t.tap(f.at(i));
              await t.pump();
              await t.sendKeyEvent(LogicalKeyboardKey.enter);
              await t.pump();
            }
          }
          expect(taps - start, 20);
        }
      },
    );
    testWidgets('$size switch geometry, drag glide and keyboard toggle', (
      t,
    ) async {
      var on = false;
      await mount(
        t,
        StatefulBuilder(
          builder: (_, set) => AetherSwitch(
            value: on,
            size: size,
            checkedIcon: AetherIcons.check,
            uncheckedIcon: AetherIcons.close,
            onChanged: (v) => set(() => on = v),
          ),
        ),
      );
      final b = boxes(t, AetherSwitch);
      expect(
        b.first.$1.outerRect.size,
        Size(36.0 + size.index * 8, 20.0 + size.index * 4),
      );
      expect(b[b.length - 2].$1.width, 14 + size.index * 4);
      final gesture = await t.startGesture(
        t.getCenter(find.byType(AetherSwitch)),
      );
      await gesture.moveBy(const Offset(30, 0));
      await advance(t);
      expect(
        boxes(t, AetherSwitch).last.$1.width,
        greaterThan(b[b.length - 2].$1.width),
      );
      await gesture.up();
      await advance(t);
      expect(on, isTrue);
      expect(
        t.widget<AetherIcon>(find.byType(AetherIcon)).name,
        AetherIcons.check,
      );
      expect(
        t.getSemantics(find.byType(AetherSwitch)),
        isSemantics(isToggled: true),
      );
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await t.pump();
      expect(on, isFalse);
    });
    testWidgets(
      '$size checkbox cycles tri-state and invalid radio uses danger ink',
      (t) async {
        bool? check = false;
        var group = 0;
        await mount(
          t,
          StatefulBuilder(
            builder: (_, set) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AetherCheckBox(
                  label: 'Check',
                  description: 'Required',
                  invalid: true,
                  size: size,
                  value: check,
                  tristate: true,
                  onChanged: (v) => set(() => check = v),
                ),
                AetherRadioButton<int>(
                  value: 1,
                  groupValue: group,
                  onChanged: (v) => set(() => group = v),
                  label: 'Radio',
                  description: 'Option',
                  invalid: true,
                  size: size,
                ),
              ],
            ),
          ),
        );
        await t.tap(find.text('Check'));
        await advance(t);
        expect(check, isTrue);
        expect(
          t.getSemantics(find.byType(AetherCheckBox)),
          isSemantics(isChecked: true),
        );
        await t.sendKeyEvent(LogicalKeyboardKey.space);
        await advance(t);
        expect(check, isNull);
        await t.sendKeyEvent(LogicalKeyboardKey.space);
        await advance(t);
        expect(check, isFalse);
        await t.tap(find.text('Radio'));
        await advance(t);
        expect(group, 1);
        expect(
          t.getSemantics(find.byType(AetherRadioButton<int>)),
          isSemantics(isChecked: true, isInMutuallyExclusiveGroup: true),
        );
        final danger = AetherTheme.colorsOf(t.element(find.text('Radio')))
            .danger;
        expect(
          boxes(t, AetherRadioButton<int>).first.$2.color.toARGB32(),
          danger.toARGB32(),
        );
      },
    );
    testWidgets(
      '$size tags reveal checkmarks, expose semantics and close independently',
      (t) async {
        var checked = false, removed = 0;
        final initial = AetherHaptics.shared.count;
        await mount(
          t,
          StatefulBuilder(
            builder: (_, set) => AetherTag(
              label: 'Tag',
              size: size,
              checked: checked,
              onChanged: (v) => set(() => checked = v),
              onClose: () => removed++,
              pill: true,
            ),
          ),
        );
        double progress() {
          final icon = find.descendant(
            of: find.byType(AetherTag),
            matching: find.byType(AetherIcon),
          );
          if (icon.evaluate().isEmpty) return 0;
          final op = find.ancestor(of: icon, matching: find.byType(Opacity));
          if (op.evaluate().isEmpty) return 0;
          return t.widget<Opacity>(op.first).opacity;
        }

        expect(progress(), 0);
        await t.tap(find.text('Tag'));
        await advance(t, 35);
        expect(progress(), inExclusiveRange(0, 1));
        await advance(t);
        expect(checked, isTrue);
        expect(progress(), closeTo(1, .001));
        expect(
          t.getSemantics(find.text('Tag')),
          isSemantics(isChecked: true, hasTapAction: true),
        );
        for (final key in [
          LogicalKeyboardKey.enter,
          LogicalKeyboardKey.space,
        ]) {
          final previous = checked;
          await t.sendKeyEvent(key);
          await t.pump();
          expect(checked, !previous);
        }
        for (final key in [
          LogicalKeyboardKey.delete,
          LogicalKeyboardKey.backspace,
        ]) {
          await t.sendKeyEvent(key);
          await t.pump();
        }
        expect(removed, 2);
        await t.tap(find.bySemanticsLabel('Remove Tag'));
        await t.pump();
        expect(removed, 3);
        expect(checked, isTrue);
        expect(AetherHaptics.shared.count - initial, 6);
      },
    );
  }
  testWidgets(
    'cards activate with Enter and tap while static cards stay passive',
    (t) async {
      var hits = 0;
      for (final variant in AetherCardVariant.values) {
        await mount(
          t,
          AetherCard(
            variant: variant,
            selected: true,
            onPressed: () => hits++,
            child: const Text('Card'),
          ),
        );
        await t.tap(find.text('Card'));
        await t.pump();
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await t.pump();
        expect(
          t.getSemantics(find.byType(AetherCard)),
          isSemantics(isButton: true, isSelected: true),
        );
      }
      expect(hits, 6);
      await mount(t, const AetherCard(child: Text('Card')));
      expect(find.byType(AetherMagneticRegion), findsNothing);
    },
  );
  testWidgets(
    'selected icon swaps its filled glyph and carries a capped badge',
    (t) async {
      var selected = false;
      await mount(
        t,
        StatefulBuilder(
          builder: (_, set) => AetherIconButton(
            icon: AetherIcons.add,
            selectedIcon: AetherIcons.check,
            semanticLabel: 'Select',
            selected: selected,
            onChanged: (v) => set(() => selected = v),
            badge: const AetherBadge(count: 123),
          ),
        ),
      );
      await t.tap(find.byType(AetherIconButton));
      await advance(t);
      final icon = t.widget<AetherIcon>(find.byType(AetherIcon));
      expect(icon.name, AetherIcons.check);
      expect(icon.filled, isTrue);
      expect(find.text('99+'), findsOneWidget);
      expect(
        t.getSemantics(find.bySemanticsLabel(RegExp('Select'))),
        isSemantics(isSelected: true),
      );
    },
  );
  testWidgets('semantic palettes resolve on tags, badges and anchored dots', (
    t,
  ) async {
    for (final tone in AetherTone.values) {
      await mount(
        t,
        Wrap(
          children: [
            AetherTag(label: 'Dot', dot: true, tone: tone),
            AetherTag(
              label: 'Icon',
              leadingIcon: AetherIcons.tag,
              outlined: true,
              tone: tone,
            ),
            AetherBadge.anchor(
              child: const SizedBox.square(dimension: 36),
              badge: AetherBadge(dot: true, tone: tone),
            ),
            AetherBadge(label: 'New', tone: tone),
            const AetherBadge(count: 10, maxCount: 9),
            const AetherBadge(count: 0),
          ],
        ),
      );
      final ink = tone.resolve(
        AetherTheme.colorsOf(t.element(find.text('Dot'))),
      );
      expect(
        t.widget<AetherText>(find.widgetWithText(AetherText, 'Dot')).color,
        ink.onContainer,
      );
      expect(t.widget<Text>(find.text('New')).style!.color, ink.onBase);
      expect(t.getSize(find.byType(AetherBadge).first), const Size.square(6));
      expect(find.text('9+'), findsOneWidget);
      expect(find.text('0'), findsNothing);
      expect(
        t.widget<AetherIcon>(find.byType(AetherIcon)).name,
        AetherIcons.tag,
      );
    }
  });
  testWidgets(
    'divider honors logical and physical lines, insets and label alignment',
    (t) async {
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.resetDevicePixelRatio);
      for (final axis in Axis.values) {
        for (final align in AetherDividerAlignment.values) {
          for (final physical in [false, true]) {
            await mount(
              t,
              SizedBox.square(
                dimension: 200,
                child: Center(
                  child: AetherDivider(
                    axis: axis,
                    insetStart: 12,
                    insetEnd: 12,
                    physicalHairline: physical,
                    label: 'OR',
                    labelAlignment: align,
                  ),
                ),
              ),
            );
            final horizontal = axis == Axis.horizontal;
            final line = t.getSize(inside(AetherDivider, Container).first);
            expect(horizontal ? line.height : line.width, physical ? .5 : 1);
            final rect = t.getRect(find.byType(AetherDivider)),
                label = t.getRect(inside(AetherDivider, RotatedBox));
            switch (align) {
              case AetherDividerAlignment.start:
                expect(
                  horizontal ? label.left - rect.left : label.top - rect.top,
                  12,
                );
              case AetherDividerAlignment.end:
                expect(
                  horizontal
                      ? rect.right - label.right
                      : rect.bottom - label.bottom,
                  12,
                );
              case AetherDividerAlignment.center:
                expect(label.center, rect.center);
            }
          }
        }
      }
    },
  );
  testWidgets('disabled and loading controls block activation and editing', (
    t,
  ) async {
    void unexpected([Object? value]) => fail('unexpected activation');
    await mount(
      t,
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AetherButton(label: 'Loading', loading: true, onPressed: unexpected),
          const AetherButton(label: 'Disabled', onPressed: null),
          AetherExpressiveButton(loading: true, onPressed: unexpected),
          const AetherIconButton(icon: AetherIcons.add, semanticLabel: 'Add'),
          AetherSwitch(value: true, loading: true, onChanged: unexpected),
          const AetherCheckBox(value: false, onChanged: null),
          AetherRadioButton<int>(
            value: 1,
            onChanged: unexpected,
            enabled: false,
          ),
          AetherTag(
            label: 'Disabled tag',
            onChanged: unexpected,
            onClose: unexpected,
            enabled: false,
          ),
          const AetherSlider(value: .4, onChanged: null),
          const AetherSegmentedControl<int>(
            segments: [AetherSegment(value: 0, label: 'X')],
            value: 0,
            onChanged: null,
          ),
          const AetherTextField(
            enabled: false,
            clearable: true,
            initialValue: 'locked',
          ),
        ],
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsNWidgets(3));
    for (final type in [
      AetherButton,
      AetherExpressiveButton,
      AetherIconButton,
      AetherSwitch,
      AetherCheckBox,
      AetherRadioButton<int>,
      AetherTag,
      AetherSlider,
      AetherSegmentedControl<int>,
      AetherTextField,
    ]) {
      await t.tapAt(t.getCenter(find.byType(type).first));
      await t.pump();
    }
    expect(
      t.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isFalse,
    );
    expect(
      t.getSemantics(find.byType(AetherSwitch)),
      isSemantics(isEnabled: false, value: 'Loading'),
    );
  });
  testWidgets('checked expressive button morphs to explicit pressed shape', (
    t,
  ) async {
    await mount(
      t,
      AetherExpressiveButton(
        checked: true,
        pressedShape: AetherShapeType.clover,
        onPressed: () {},
      ),
    );
    final state = t.state<AetherExpressiveShapeState>(
      find.byType(AetherExpressiveShape),
    );
    expect(state.widget.shape, AetherShapeType.cookie9);
    final g = await t.startGesture(
      t.getCenter(find.byType(AetherExpressiveButton)),
    );
    await advance(t, 35);
    expect(state.widget.shape, AetherShapeType.clover);
    expect(state.morphProgress, inExclusiveRange(0, 1));
    await g.up();
    await advance(t);
    expect(state.widget.shape, AetherShapeType.cookie9);
  });

  testWidgets('AetherSegmentedControl expand: false sizes tightly to content', (
    t,
  ) async {
    int selected = 0;
    await mount(
      t,
      SizedBox(
        width: 500,
        child: Align(
          alignment: Alignment.centerLeft,
          child: StatefulBuilder(
            builder: (_, setState) => AetherSegmentedControl<int>(
              expand: false,
              size: AetherControlSize.small,
              value: selected,
              onChanged: (v) => setState(() => selected = v),
              segments: const [
                AetherSegment(
                  value: 0,
                  label: '',
                  icon: AetherIcons.formatAlignLeft,
                ),
                AetherSegment(
                  value: 1,
                  label: '',
                  icon: AetherIcons.formatAlignCenter,
                ),
                AetherSegment(
                  value: 2,
                  label: '',
                  icon: AetherIcons.formatAlignRight,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final width = t.getSize(find.byType(AetherSegmentedControl<int>)).width;
    expect(width, lessThan(180));
    await t.tap(
      find.descendant(
        of: find.byType(AetherSegmentedControl<int>),
        matching: find.byType(AetherIcon).last,
      ),
    );
    await advance(t);
    expect(selected, 2);
  });

  testWidgets('AetherCard compact mode and AetherTag showCheckmark: false', (
    t,
  ) async {
    await mount(
      t,
      Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          AetherCard(
            compact: true,
            selected: true,
            variant: AetherCardVariant.outlined,
            onPressed: () {},
            child: const Text('Node'),
          ),
          AetherTag(
            label: 'Bold',
            checked: true,
            showCheckmark: false,
            onChanged: (_) {},
          ),
        ],
      ),
    );
    final shadows = t.widgetList<AetherElevationShadow>(
      inside(AetherCard, AetherElevationShadow),
    );
    expect(shadows.every((s) => s.elevation == 0), isTrue);
    expect(
      find.descendant(
        of: find.byType(AetherTag),
        matching: find.byType(AetherIcon),
      ),
      findsNothing,
    );
  });

  testWidgets('AetherToggleGroup toggles independently and respects expand', (
    t,
  ) async {
    bool bold = false, italic = false;
    await mount(
      t,
      StatefulBuilder(
        builder: (_, setState) => AetherToggleGroup(
          items: [
            AetherToggleItem(
              icon: AetherIcons.formatBold,
              semanticLabel: 'Bold',
              selected: bold,
              onChanged: (v) => setState(() => bold = v),
            ),
            AetherToggleItem(
              icon: AetherIcons.formatItalic,
              semanticLabel: 'Italic',
              selected: italic,
              onChanged: (v) => setState(() => italic = v),
            ),
            const AetherToggleItem(
              icon: AetherIcons.formatUnderlined,
              semanticLabel: 'Underline',
              selected: false,
              enabled: false,
              onChanged: null,
            ),
          ],
        ),
      ),
    );
    final icons = find.descendant(
      of: find.byType(AetherToggleGroup),
      matching: find.byType(AetherIcon),
    );
    await t.tap(icons.at(0));
    await t.tap(icons.at(1));
    await t.tap(icons.at(2));
    await advance(t);
    expect(bold, isTrue);
    expect(italic, isTrue);
    expect(t.getSize(find.byType(AetherToggleGroup)).height, 28);
  });

  test('AetherSurfaceLab official presets expose distinct profiles', () {
    final subtle = AetherSurfaceLab.profileOf(AetherSurfacePreset.subtle);
    final standard = AetherSurfaceLab.profileOf(AetherSurfacePreset.standard);
    final expressive = AetherSurfaceLab.profileOf(
      AetherSurfacePreset.expressive,
    );
    expect(subtle.lighting.opacity, lessThan(standard.lighting.opacity));
    expect(standard.depth!.rise, lessThan(expressive.depth!.rise));
    expect(
      subtle.depth,
      AetherSurfaceLab.profileOf(AetherSurfacePreset.subtle).depth,
    );
  });

  testWidgets('AetherSlider showValueLabel displays value and resets on tap', (
    t,
  ) async {
    double value = 75;
    await mount(
      t,
      SizedBox(
        width: 300,
        child: StatefulBuilder(
          builder: (_, setState) => AetherSlider(
            value: value,
            min: 0,
            max: 100,
            defaultValue: 50,
            suffix: '%',
            showValueLabel: true,
            onChanged: (v) => setState(() => value = v),
          ),
        ),
      ),
    );
    expect(find.text('75%'), findsOneWidget);
    await t.tap(find.text('75%'));
    await advance(t);
    expect(value, 50);
    expect(find.text('50%'), findsOneWidget);

    // Dragging near the left edge maps cleanly using the track width.
    final trackLeft = t.getTopLeft(find.byType(AetherSlider)).dx + 10;
    final trackY = t.getCenter(find.byType(AetherSlider)).dy;
    await t.tapAt(Offset(trackLeft, trackY));
    await advance(t);
    expect(value, lessThan(5));
  });

  testWidgets(
    'AetherIconButton & AetherButton iconWidget inherits size, IconTheme color and disabled opacity',
    (t) async {
      IconThemeData? iconBtnEnabledTheme;
      IconThemeData? iconBtnDisabledTheme;
      IconThemeData? btnTheme;

      Widget probe(void Function(IconThemeData) capture, Key key) => Builder(
        key: key,
        builder: (ctx) {
          final theme = IconTheme.of(ctx);
          capture(theme);
          return const SizedBox.expand();
        },
      );

      await mount(
        t,
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            AetherIconButton(
              size: AetherControlSize.small,
              semanticLabel: 'Custom active',
              icon: AetherIcons.add,
              iconWidget: probe(
                (d) => iconBtnEnabledTheme = d,
                const ValueKey('ib-en'),
              ),
              flat: true,
              onPressed: () {},
            ),
            AetherIconButton(
              size: AetherControlSize.large,
              semanticLabel: 'Custom disabled',
              iconWidget: probe(
                (d) => iconBtnDisabledTheme = d,
                const ValueKey('ib-dis'),
              ),
              flat: true,
              onPressed: null,
            ),
            AetherButton(
              label: 'Insert',
              size: AetherControlSize.standard,
              leadingIcon: AetherIcons.add,
              iconWidget: probe((d) => btnTheme = d, const ValueKey('btn-en')),
              onPressed: () {},
            ),
          ],
        ),
      );

      // iconWidget takes priority over icon / leadingIcon.
      expect(find.byType(AetherIcon), findsNothing);
      final colors = AetherTheme.colorsOf(
        t.element(find.byKey(const ValueKey('ib-en'))),
      );
      expect(iconBtnEnabledTheme?.size, 16);
      expect(iconBtnEnabledTheme?.color, colors.onSurfaceVariant);
      expect(iconBtnDisabledTheme?.size, 20);
      expect(iconBtnDisabledTheme?.color, colors.onSurfaceVariant);
      expect(btnTheme?.size, 18);
      expect(btnTheme?.color, colors.onPrimary);

      // Disabled custom iconWidget is dimmed via Opacity(0.38) without double-dimming.
      final disabledOpacity = t.widget<Opacity>(
        find
            .ancestor(
              of: find.byKey(const ValueKey('ib-dis')),
              matching: find.byType(Opacity),
            )
            .first,
      );
      expect(disabledOpacity.opacity, closeTo(0.38, 0.01));
      expect(
        t.getSize(find.byKey(const ValueKey('ib-en'))),
        const Size(16, 16),
      );
      expect(
        t.getSize(find.byKey(const ValueKey('ib-dis'))),
        const Size(20, 20),
      );
    },
  );

  testWidgets(
    'AetherIconButton flat disabled foreground is visibly dimmer than enabled neutral flat',
    (t) async {
      await mount(
        t,
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AetherIconButton(
              key: const ValueKey('flat-enabled'),
              icon: AetherIcons.formatBold,
              semanticLabel: 'Enabled',
              flat: true,
              onPressed: () {},
            ),
            const AetherIconButton(
              key: ValueKey('flat-disabled'),
              icon: AetherIcons.formatBold,
              semanticLabel: 'Disabled',
              flat: true,
              onPressed: null,
            ),
          ],
        ),
      );
      final enabledIcon = t.widget<AetherIcon>(
        find.descendant(
          of: find.byKey(const ValueKey('flat-enabled')),
          matching: find.byType(AetherIcon),
        ),
      );
      final disabledIcon = t.widget<AetherIcon>(
        find.descendant(
          of: find.byKey(const ValueKey('flat-disabled')),
          matching: find.byType(AetherIcon),
        ),
      );
      expect(disabledIcon.color, isNot(enabledIcon.color));
      expect(disabledIcon.color!.a, lessThan(enabledIcon.color!.a));
      expect(disabledIcon.color!.a, closeTo(0.38, 0.01));
    },
  );

  testWidgets(
    'buttons respect canRequestFocus and external FocusNode.canRequestFocus without stealing text focus',
    (t) async {
      final textFocus = FocusNode();
      final noFocusBtnNode = FocusNode(canRequestFocus: false);
      final noFocusIconNode = FocusNode(canRequestFocus: false);
      final toggledBtnNode = FocusNode();
      addTearDown(textFocus.dispose);
      addTearDown(noFocusBtnNode.dispose);
      addTearDown(noFocusIconNode.dispose);
      addTearDown(toggledBtnNode.dispose);

      var btnClicks = 0;
      var iconClicks = 0;
      var extBtnClicks = 0;
      var extIconClicks = 0;
      var defaultBtnClicks = 0;
      var toggleEnabled = false;
      late StateSetter update;

      await mount(
        t,
        StatefulBuilder(
          builder: (_, setState) {
            update = setState;
            return Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                AetherTextField(focusNode: textFocus, initialValue: 'hello'),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 8,
                  children: [
                    AetherButton(
                      key: const ValueKey('btn-no-focus'),
                      label: 'Bold',
                      canRequestFocus: false,
                      onPressed: () => btnClicks++,
                    ),
                    AetherIconButton(
                      key: const ValueKey('icon-no-focus'),
                      icon: AetherIcons.formatBold,
                      semanticLabel: 'Bold icon',
                      canRequestFocus: false,
                      onPressed: () => iconClicks++,
                    ),
                    AetherButton(
                      key: const ValueKey('btn-ext-no-focus'),
                      label: 'Italic',
                      focusNode: noFocusBtnNode,
                      onPressed: () => extBtnClicks++,
                    ),
                    AetherIconButton(
                      key: const ValueKey('icon-ext-no-focus'),
                      icon: AetherIcons.formatItalic,
                      semanticLabel: 'Italic icon',
                      focusNode: noFocusIconNode,
                      onPressed: () => extIconClicks++,
                    ),
                    AetherButton(
                      key: const ValueKey('btn-toggle-enabled'),
                      label: 'Toggle',
                      focusNode: toggledBtnNode,
                      onPressed: toggleEnabled
                          ? () => defaultBtnClicks++
                          : null,
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      );

      textFocus.requestFocus();
      await t.pump();
      expect(textFocus.hasFocus, isTrue);

      for (final key in [
        'btn-no-focus',
        'icon-no-focus',
        'btn-ext-no-focus',
        'icon-ext-no-focus',
      ]) {
        await t.tap(find.byKey(ValueKey(key)));
        await t.pump();
        expect(textFocus.hasFocus, isTrue, reason: '$key stole focus');
      }
      expect(btnClicks, 1);
      expect(iconClicks, 1);
      expect(extBtnClicks, 1);
      expect(extIconClicks, 1);
      expect(noFocusBtnNode.canRequestFocus, isFalse);
      expect(noFocusIconNode.canRequestFocus, isFalse);

      // Enabling a button with an external FocusNode preserves default focusability.
      expect(toggledBtnNode.canRequestFocus, isFalse);
      update(() => toggleEnabled = true);
      await t.pump();
      expect(toggledBtnNode.canRequestFocus, isTrue);
      await t.tap(find.byKey(const ValueKey('btn-toggle-enabled')));
      await t.pump();
      expect(defaultBtnClicks, 1);
      expect(toggledBtnNode.hasFocus, isTrue);
      expect(textFocus.hasFocus, isFalse);
    },
  );

  testWidgets(
    'AetherCheckBox keeps square indicator bounds and >=8px label spacing across states',
    (t) async {
      await mount(
        t,
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AetherCheckBox(
              key: const ValueKey('cb-small-false'),
              value: false,
              label: '已完成',
              size: AetherControlSize.small,
              onChanged: (_) {},
            ),
            AetherCheckBox(
              key: const ValueKey('cb-small-true'),
              value: true,
              label: '已启用',
              size: AetherControlSize.small,
              onChanged: (_) {},
            ),
            AetherCheckBox(
              key: const ValueKey('cb-small-mixed'),
              value: null,
              tristate: true,
              label: '部分完成',
              size: AetherControlSize.small,
              onChanged: (_) {},
            ),
            AetherCheckBox(
              key: const ValueKey('cb-std-false'),
              value: false,
              label: '标准未选',
              onChanged: (_) {},
            ),
            AetherCheckBox(
              key: const ValueKey('cb-std-true'),
              value: true,
              label: '标准已选',
              onChanged: (_) {},
            ),
          ],
        ),
      );
      await t.pumpAndSettle();

      for (final (key, label, side) in [
        ('cb-small-false', '已完成', 16.0),
        ('cb-small-true', '已启用', 16.0),
        ('cb-small-mixed', '部分完成', 16.0),
        ('cb-std-false', '标准未选', 18.0),
        ('cb-std-true', '标准已选', 18.0),
      ]) {
        final box = find.byKey(ValueKey(key));
        final ring = find.descendant(
          of: box,
          matching: find.byType(AetherFocusRing),
        );
        final indicator = find.descendant(
          of: ring,
          matching: find.byType(CustomPaint),
        );
        final paintRect = t.getRect(indicator.first);
        expect(paintRect.size, Size.square(side), reason: key);
        final labelRect = t.getRect(find.text(label));
        expect(
          labelRect.left - paintRect.right,
          greaterThanOrEqualTo(8.0),
          reason: '$key indicator-to-label gap',
        );
      }
    },
  );
}
