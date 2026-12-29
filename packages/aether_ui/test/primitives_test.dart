import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget tree(
  Widget child, {
  bool reduce = false,
  AetherInputModalityController? input,
}) => MaterialApp(
  home: AetherTheme(
    data: AetherThemeData(reduceMotion: reduce),
    inputController: input,
    child: Material(child: Center(child: child)),
  ),
);

void main() {
  test('same-position compatibility click is ignored, real mouse movement restores hover', () {
    final input = AetherInputModalityController();
    addTearDown(input.dispose);
    input
      ..handlePointer(const PointerDownEvent(position: Offset(50, 80)))
      ..handlePointer(
        const PointerUpEvent(
          position: Offset(50, 80),
          timeStamp: Duration(milliseconds: 700),
        ),
      )
      ..handlePointer(
        const PointerDownEvent(
          kind: PointerDeviceKind.mouse,
          position: Offset(51, 80),
          timeStamp: Duration(milliseconds: 750),
        ),
      );
    expect(input.hoverSuppressed, isTrue);
    input.handlePointer(
      const PointerHoverEvent(
        kind: PointerDeviceKind.mouse,
        position: Offset(55, 80),
        timeStamp: Duration(milliseconds: 760),
      ),
    );
    expect(input.hoverSuppressed, isFalse);
  });
  testWidgets(
    'state spring and keyboard focus fade do not rebuild their widgets',
    (tester) async {
      final input = AetherInputModalityController();
      addTearDown(input.dispose);
      final previous = debugOnRebuildDirtyWidget;
      var states = 0, rings = 0;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        if (element.widget is AetherFocusRing) rings++;
        if (element.widget is AetherStateLayer) states++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = previous);
      await tester.pumpWidget(
        tree(
          const SizedBox.square(
            dimension: 48,
            child: AetherFocusRing(
              focused: true,
              child: AetherStateLayer(hovered: true),
            ),
          ),
          input: input,
        ),
      );
      input
        ..handlePointer(const PointerDownEvent())
        ..handleKeyboard();
      await tester.pump();
      final builds = (states, rings);
      expect(AetherMotionScheduler.shared.isTicking, isTrue);
      await tester.pumpAndSettle(const Duration(milliseconds: 16));
      expect((states, rings), builds);
      expect(AetherMotionScheduler.shared.isTicking, isFalse);
    },
  );

  testWidgets(
    'all type roles, emphasis, tnum, color roles and selectable text',
    (tester) async {
      for (final role in AetherTypeRole.values) {
        await tester.pumpWidget(
          tree(
            AetherText(
              '007',
              role: role,
              emphasized: true,
              tabularFigures: true,
              colorRole: (c) => c.danger,
            ),
          ),
        );
        final finder = find.text('007');
        final style = tester.widget<Text>(finder).style!;
        expect(style.fontSize, role.size);
        expect(style.fontWeight, role.weight(true));
        expect(
          style.color,
          AetherTheme.colorsOf(tester.element(finder)).danger,
        );
        expect(style.fontFeatures!.single.feature, 'tnum');
      }
      await tester.pumpWidget(
        tree(const AetherText('select', selectable: true, color: Colors.blue)),
      );
      expect(
        tester.widget<SelectableText>(find.byType(SelectableText)).style!.color,
        Colors.blue,
      );
    },
  );

  testWidgets(
    '193 symbol pairs preserve base 150 checksum and use exact subset metadata',
    (tester) async {
      expect(AetherIconName.values.length, 193);
      // Stable checksum over the original 150 reference symbol names and uint32 codepoints.
      var hash = 0x811c9dc5;
      for (final icon in AetherIconName.values.take(150)) {
        for (final n in [...icon.symbol.codeUnits, icon.outline.codePoint]) {
          hash = ((hash ^ n) * 0x01000193) & 0xffffffff;
        }
      }
      expect(hash, 0xe2ee7e88);
      for (final icon in AetherIconName.values) {
        expect(icon.filled.codePoint, icon.outline.codePoint);
        expect(icon.filled.fontFamily, 'AetherRoundedFilled');
        expect(icon.outline.fontFamily, 'AetherRounded');
        expect(icon.outline.fontPackage, 'aether_ui');
        expect(icon.filled.fontPackage, 'aether_ui');
      }
      for (final filled in [false, true]) {
        await tester.pumpWidget(
          tree(
            AetherIcon(
              AetherIconName.home,
              filled: filled,
              size: 26,
              color: Colors.green,
              semanticLabel: 'Go home',
            ),
          ),
        );
        final icon = tester.widget<Icon>(find.byType(Icon));
        expect(
          icon.icon,
          filled ? AetherIcons.home.filled : AetherIcons.home.outline,
        );
        expect(
          (icon.size, icon.color, icon.semanticLabel),
          (26, Colors.green, 'Go home'),
        );
      }
      await tester.pumpWidget(tree(const AetherIcon.glyph(Icons.star)));
      expect(tester.widget<Icon>(find.byType(Icon)).icon, Icons.star);
    },
  );

  testWidgets('modality aspect, scoped density and synthesized mouse gating', (
    tester,
  ) async {
    final input = AetherInputModalityController(autoDensityOnTouch: true);
    addTearDown(input.dispose);
    var colorBuilds = 0, modalBuilds = 0;
    late AetherDensity density;
    late AetherInputModality modality;
    await tester.pumpWidget(
      tree(
        AetherThemeScope(
          child: Column(
            children: [
              Builder(
                builder: (context) {
                  AetherTheme.colorsOf(context);
                  colorBuilds++;
                  return const SizedBox();
                },
              ),
              Builder(
                builder: (context) {
                  modality = AetherTheme.modalityOf(context);
                  modalBuilds++;
                  return const SizedBox();
                },
              ),
              Builder(
                builder: (context) {
                  density = AetherTheme.metricsOf(context).density;
                  return const SizedBox();
                },
              ),
            ],
          ),
        ),
        input: input,
      ),
    );
    expect(input.dragThreshold, 6);
    await tester.tapAt(const Offset(110, 100));
    await tester.pump();
    expect(
      (modality, density, input.dragThreshold),
      (AetherInputModality.touch, AetherDensity.touch, 12),
    );
    input.handlePointer(
      const PointerHoverEvent(kind: PointerDeviceKind.mouse, synthesized: true),
    );
    await tester.pump();
    expect(input.hoverSuppressed, isTrue);
    input.handlePointer(
      const PointerHoverEvent(kind: PointerDeviceKind.stylus),
    );
    await tester.pump();
    expect(
      (modality, density, input.dragThreshold),
      (AetherInputModality.pen, AetherDensity.standard, 6),
    );
    input.handlePointer(const PointerHoverEvent(kind: PointerDeviceKind.mouse));
    await tester.pump();
    expect(modality, AetherInputModality.mouse);
    expect((colorBuilds, modalBuilds), (1, 4));
  });

  testWidgets(
    'native haptic mapping, desktop silence, counter and disable switch',
    (tester) async {
      final calls = <Object?>[], requests = <AetherHapticStyle>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        expect(call.method, 'HapticFeedback.vibrate');
        calls.add(call.arguments);
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final h = AetherHaptics(
        platform: TargetPlatform.android,
        onTrigger: requests.add,
      );
      for (final style in AetherHapticStyle.values) {
        await h.trigger(style);
      }
      h.enabled = false;
      await h.trigger(AetherHapticStyle.light);
      final desktop = AetherHaptics(platform: TargetPlatform.windows);
      await desktop.trigger(AetherHapticStyle.error);
      expect(desktop.count, 1);
      expect(h.count, 6);
      expect(requests, AetherHapticStyle.values);
      expect(
        calls,
        [
          'lightImpact',
          'selectionClick',
          'mediumImpact',
          'successNotification',
          'warningNotification',
          'errorNotification',
        ].map((s) => 'HapticFeedbackType.$s'),
      );
    },
  );

  testWidgets(
    'state precedence, spring paint, touch suppression and custom clips',
    (tester) async {
      final input = AetherInputModalityController();
      addTearDown(input.dispose);
      final target = find.byType(AetherStateLayer);
      Future<void> show(AetherStateLayer layer) async {
        await tester.pumpWidget(
          tree(SizedBox.square(dimension: 32, child: layer), input: input),
        );
        await tester.pumpAndSettle();
      }

      Color tint(double a) => Colors.white.withValues(alpha: a);
      const hover = AetherStateLayer(color: Colors.white, hovered: true);
      await show(hover);
      expect(target, paints..rrect(color: tint(.08)));
      input.handlePointer(const PointerDownEvent());
      await tester.pumpAndSettle();
      expect(target, paintsNothing);
      await show(
        const AetherStateLayer(
          color: Colors.white,
          hovered: true,
          suppressHoverOnTouch: false,
          superellipse: true,
        ),
      );
      expect(target, paints..rsuperellipse(color: tint(.08)));
      await show(const AetherStateLayer(color: Colors.white, selected: true));
      expect(target, paints..rrect(color: tint(.08)));
      await show(
        const AetherStateLayer(
          color: Colors.white,
          pressed: true,
          selected: true,
        ),
      );
      expect(target, paints..rrect(color: tint(.12)));
      await show(
        AetherStateLayer(
          color: Colors.white,
          pressed: true,
          dragging: true,
          path: Path()..addOval(const Rect.fromLTWH(2, 2, 28, 28)),
        ),
      );
      expect(target, paints..path(color: tint(.16)));
    },
  );

  testWidgets(
    'focus ring only for keyboard, 120 ms fade, instant reduced motion',
    (tester) async {
      final target = find.byType(AetherFocusRing);
      Widget ring({
        bool reduce = false,
        bool invalid = false,
        bool superellipse = false,
      }) => tree(
        SizedBox.square(
          dimension: 40,
          child: AetherFocusRing(
            focused: true,
            invalid: invalid,
            superellipse: superellipse,
          ),
        ),
        reduce: reduce,
      );
      await tester.pumpWidget(ring());
      expect(target, paintsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(target, paints..rrect(strokeWidth: 2));
      await tester.pump(const Duration(milliseconds: 60));
      final colors = AetherTheme.colorsOf(tester.element(target));
      expect(
        target,
        paints..rrect(
          color: colors.primary,
          rrect: RRect.fromRectAndRadius(
            const Rect.fromLTWH(-3, -3, 46, 46),
            const Radius.circular(11),
          ),
        ),
      );
      await tester.pumpWidget(
        ring(reduce: true, invalid: true, superellipse: true),
      );
      expect(target, paints..rsuperellipse(color: colors.danger));
      await tester.tapAt(const Offset(400, 300), kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(target, paintsNothing);
    },
  );

  testWidgets(
    '48 dp hit region retains 16 dp layout and fires haptics only inside',
    (tester) async {
      var taps = 0;
      final h = AetherHaptics(platform: TargetPlatform.windows);
      await tester.pumpWidget(
        tree(
          AetherTouchHitArea(
            minHitSize: 48,
            onTap: () => taps++,
            showDebugBounds: true,
            haptics: h,
            hapticStyle: AetherHapticStyle.selection,
            child: const SizedBox.square(dimension: 16),
          ),
        ),
      );
      final area = find.byType(AetherTouchHitArea);
      final center = tester.getCenter(area);
      expect(tester.getSize(area), const Size.square(16));
      await tester.tapAt(center + const Offset(23, 21));
      await tester.pump();
      await tester.tapAt(center - const Offset(25, 0));
      await tester.pump();
      expect((taps, h.count), (1, 1));
      expect(tester.getSize(area), const Size.square(16));
    },
  );

  testWidgets(
    'AetherTouchHitArea exposes optional semantic role, state, and label',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        tree(
          AetherTouchHitArea(
            minHitSize: 44,
            semanticLabel: 'Toggle branch',
            semanticHint: 'Expands or collapses child nodes',
            semanticButton: true,
            semanticExpanded: true,
            onTap: () {},
            child: const Text('−'),
          ),
        ),
      );
      expect(
        tester.getSemantics(find.byType(AetherTouchHitArea)),
        matchesSemantics(
          label: 'Toggle branch',
          hint: 'Expands or collapses child nodes',
          isButton: true,
          hasEnabledState: true,
          isEnabled: true,
          hasExpandedState: true,
          isExpanded: true,
          hasTapAction: true,
        ),
      );
      semantics.dispose();
    },
  );
}
