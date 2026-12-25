import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const first = Rect.fromLTWH(14, 40, 142, 28);
const last = Rect.fromLTWH(30, 274, 232, 44);
const danger = AetherHoverTone.destructive;
const round = BorderRadius.all(Radius.circular(12));
const settled = Duration(seconds: 1);

void main() {
  testWidgets(
    'first snap, glide, destructive exit in place and stale move rejection',
    (tester) async {
      final c = AetherHoverIndicatorController();
      addTearDown(c.dispose);
      expect(c.hoveredIndex, -1);
      c.hover(0, first);
      expect(c.rect, isNull);
      c
        ..pointerEnter()
        ..hover(2, first);
      expect(c.primed, isTrue);
      expect(c.rect, first);
      expect(c.opacity, 0);
      await tester.pump(const Duration(milliseconds: 40));
      expect(c.opacity, inExclusiveRange(0, 1));
      await tester.pump(settled);
      c.hover(9, last, radius: round, tone: danger);
      await tester.pump(const Duration(milliseconds: 54));
      expect(c.rect!.top, inExclusiveRange(first.top, last.top));
      expect(c.rect!.width, inExclusiveRange(first.width, last.width));
      expect(c.rect!.left, inExclusiveRange(first.left, last.left));
      expect(c.rect!.height, inExclusiveRange(first.height, last.height));
      expect(c.opacity, 1);
      await tester.pump(settled);
      final top = c.rect!.top;
      expect(top, last.top);
      c
        ..pointerExit()
        ..hover(0, first)
        ..hover(0, Rect.zero);
      expect(c.hoveredIndex, -1);
      expect(c.pointerInside, isFalse);
      expect(c.primed, isFalse);
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect((c.rect!.top - top).abs(), lessThan(2));
        expect(c.lastValidTone, danger);
        expect(c.lastValidRadius, round);
        expect(c.lastValidRect, last);
      }
      expect(c.opacity, lessThan(.02));
      c
        ..pointerEnter()
        ..hover(2, first);
      expect(c.rect, first);
    },
  );

  testWidgets(
    '32ms gap is cancellable, does not restart on repeated empty moves',
    (tester) async {
      final c = AetherHoverIndicatorController(
        leaveDelay: const Duration(milliseconds: 32),
      );
      addTearDown(c.dispose);
      c
        ..pointerEnter()
        ..hover(2, first);
      await tester.pump(settled);
      c.pointerExit();
      await tester.pump(const Duration(milliseconds: 31));
      expect(c.opacity, 1);
      c
        ..pointerEnter()
        ..hover(6, last);
      expect(c.rect, first);
      await tester.pump(const Duration(milliseconds: 32));
      expect(c.rect!.top, inExclusiveRange(first.top, last.top));
      expect(c.hoveredIndex, 6);
      c.emptySpace();
      await tester.pump(const Duration(milliseconds: 20));
      c.emptySpace();
      await tester.pump(const Duration(milliseconds: 12));
      expect(c.hoveredIndex, -1);
      await tester.pump(settled);
      expect(c.opacity, 0);
    },
  );

  for (final reason in ['drag', 'selected', 'empty', 'exit', 'touch']) {
    testWidgets(
      '$reason interrupts a glide without changing tone or position',
      (tester) async {
        final c = AetherHoverIndicatorController(hideOnSelected: true);
        addTearDown(c.dispose);
        c
          ..pointerEnter()
          ..hover(0, first);
        await tester.pump(settled);
        c.hover(7, last, tone: danger);
        await tester.pump(const Duration(milliseconds: 56));
        final current = c.rect;
        switch (reason) {
          case 'drag':
            c
              ..setDragging(true)
              ..hover(0, first);
          case 'selected':
            c.hover(0, first, selected: true);
          case 'empty':
            c.emptySpace();
          case 'exit':
            c.pointerExit();
          case 'touch':
            c
              ..hoverSuppressed = true
              ..pointerEnter()
              ..hover(0, first);
        }
        await tester.pump(const Duration(milliseconds: 62));
        expect(c.opacity, inExclusiveRange(0, 1));
        expect(c.rect, current);
        expect(c.lastValidRect, last);
        expect(c.lastValidTone, danger);
        await tester.pump(settled);
        expect(c.opacity, 0);
        expect(c.rect, current);
      },
    );
  }

  testWidgets(
    'keyboard re-engages outside, survives exit and touch, real pointer takes over',
    (tester) async {
      final c = AetherHoverIndicatorController(
        leaveDelay: const Duration(milliseconds: 32),
      );
      addTearDown(c.dispose);
      const custom = AetherHoverTone.custom(Color(0xffeebb77));
      c
        ..pointerEnter()
        ..hover(5, last)
        ..pointerExit()
        ..setKeyboardHighlight(2, first, tone: custom);
      await tester.pump(settled);
      expect(c.keyboardHighlightActive, isTrue);
      expect(c.rect, first);
      expect(c.lastValidTone, custom);
      c
        ..pointerEnter()
        ..pointerExit()
        ..hoverSuppressed = true
        ..hover(0, last);
      await tester.pump(settled);
      expect(c.opacity, 1);
      c.clearKeyboardHighlight();
      await tester.pump(settled);
      expect(c.opacity, 0);
      c.setKeyboardHighlight(5, last);
      expect(c.rect, last);
      c
        ..hoverSuppressed = false
        ..pointerEnter()
        ..hover(2, first)
        ..clearKeyboardHighlight();
      expect(c.keyboardHighlightActive, isFalse);
      expect(c.hoveredIndex, 2);
    },
  );

  testWidgets(
    'layer builds once across first entry, glide and fade; theme touch gates moves',
    (tester) async {
      final c = AetherHoverIndicatorController();
      addTearDown(c.dispose);
      final input = AetherInputModalityController();
      addTearDown(input.dispose);
      var buildCount = 0;
      final previous = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        if (element.widget is AetherHoverIndicatorLayer) buildCount++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = previous);
      await tester.pumpWidget(
        AetherTheme(
          data: AetherThemeData(),
          inputController: input,
          child: AetherHoverIndicatorLayer(controller: c),
        ),
      );
      c
        ..pointerEnter()
        ..hover(2, first);
      await tester.pumpAndSettle();
      c.hover(7, last, tone: danger);
      await tester.pumpAndSettle(const Duration(milliseconds: 16));
      expect(c.rect, last);
      c.pointerExit();
      await tester.pumpAndSettle(const Duration(milliseconds: 16));
      expect(c.opacity, 0);
      expect(buildCount, 1);
      input.handlePointer(const PointerDownEvent());
      await tester.pump();
      c
        ..pointerEnter()
        ..hover(0, first);
      expect(c.hoverSuppressed, isTrue);
      expect(c.rect, last);
      expect(AetherMotionScheduler.shared.activeCount, 0);
    },
  );

  testWidgets(
    'parent ListenableBuilder observing hover controller survives modality and reduceMotion changes',
    (tester) async {
      final c = AetherHoverIndicatorController();
      addTearDown(c.dispose);
      final input = AetherInputModalityController();
      addTearDown(input.dispose);
      var reduced = false;
      late StateSetter update;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (_, setState) {
            update = setState;
            return AetherTheme(
              data: AetherThemeData(reduceMotion: reduced),
              inputController: input,
              child: ListenableBuilder(
                listenable: c,
                builder: (_, _) => AetherHoverIndicatorLayer(controller: c),
              ),
            );
          },
        ),
      );
      input.handlePointer(const PointerDownEvent());
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(c.hoverSuppressed, isTrue);

      update(() => reduced = true);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
