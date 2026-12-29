import 'package:aether_ui/aether_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _harness({required Widget child, AetherThemeData? theme}) {
  final data = theme ?? AetherThemeData(brightness: Brightness.light);
  return MaterialApp(
    theme: data.toThemeData(),
    home: AetherTheme(
      data: data,
      child: AetherOverlayHost(
        child: Scaffold(body: Center(child: child)),
      ),
    ),
  );
}

List<CustomPainter> _collectPainters(WidgetTester tester, Finder root) {
  final painters = <CustomPainter>[];
  final customPaints = find.descendant(
    of: root,
    matching: find.byType(CustomPaint),
  );
  for (final element in customPaints.evaluate()) {
    final widget = element.widget as CustomPaint;
    if (widget.painter != null) painters.add(widget.painter!);
    if (widget.foregroundPainter != null) {
      painters.add(widget.foregroundPainter!);
    }
  }
  return painters;
}

void _expectNoRepaintOnRebuild(
  List<CustomPainter> before,
  List<CustomPainter> after,
  String label,
) {
  expect(
    after.length,
    before.length,
    reason: '$label: CustomPaint count changed across static rebuild',
  );
  expect(
    after,
    isNotEmpty,
    reason: '$label: expected at least one CustomPainter',
  );
  for (var i = 0; i < before.length; i++) {
    final oldP = before[i];
    final newP = after[i];
    if (identical(oldP, newP)) continue;
    expect(
      newP.runtimeType,
      oldP.runtimeType,
      reason: '$label[$i]: painter type changed across static rebuild',
    );
    expect(
      newP.shouldRepaint(oldP),
      isFalse,
      reason:
          '$label[$i] (${newP.runtimeType}) returned shouldRepaint == true on static rebuild',
    );
  }
}

void _expectSomeRepaint(
  List<CustomPainter> before,
  List<CustomPainter> after,
  String label,
) {
  expect(after.length, before.length, reason: '$label: painter count mismatch');
  final repainted = <bool>[
    for (var i = 0; i < before.length; i++)
      !identical(before[i], after[i]) && after[i].shouldRepaint(before[i]),
  ];
  expect(
    repainted.any((v) => v),
    isTrue,
    reason: '$label: expected at least one CustomPainter to repaint',
  );
}

void main() {
  testWidgets(
    'parent rebuild triggers zero repaints on unchanged core controls, shapes, and focus rings',
    (tester) async {
      var tick = 0;
      late StateSetter rebuildParent;
      final buttonKey = GlobalKey();
      final cardKey = GlobalKey();
      final textFieldKey = GlobalKey();
      final sliderKey = GlobalKey();
      final checkboxKey = GlobalKey();
      final switchKey = GlobalKey();
      final segmentedKey = GlobalKey();
      final splitKey = GlobalKey();
      final fabKey = GlobalKey();
      final badgeKey = GlobalKey();
      final skeletonKey = GlobalKey();
      final shapeKey = GlobalKey();
      final linearKey = GlobalKey();
      final circularKey = GlobalKey();
      final toastKey = GlobalKey();
      final keySeqKey = GlobalKey();

      await tester.pumpWidget(
        _harness(
          child: StatefulBuilder(
            builder: (context, setState) {
              rebuildParent = setState;
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('tick:$tick'),
                    AetherButton(
                      key: buttonKey,
                      label: 'Primary',
                      variant: AetherButtonVariant.elevated,
                      onPressed: () {},
                    ),
                    AetherCard(
                      key: cardKey,
                      onPressed: () {},
                      child: const Text('Card'),
                    ),
                    SizedBox(
                      width: 240,
                      child: AetherTextField(
                        key: textFieldKey,
                        hintText: 'Type here',
                      ),
                    ),
                    SizedBox(
                      width: 240,
                      child: AetherSlider(
                        key: sliderKey,
                        value: 0.4,
                        onChanged: (_) {},
                      ),
                    ),
                    AetherCheckBox(
                      key: checkboxKey,
                      value: true,
                      onChanged: (_) {},
                      label: 'Check',
                    ),
                    AetherSwitch(
                      key: switchKey,
                      value: true,
                      onChanged: (_) {},
                      label: 'Toggle',
                    ),
                    AetherSegmentedControl<int>(
                      key: segmentedKey,
                      value: 0,
                      onChanged: (_) {},
                      segments: const [
                        AetherSegment(value: 0, label: 'One'),
                        AetherSegment(value: 1, label: 'Two'),
                      ],
                    ),
                    AetherSplitButton(
                      key: splitKey,
                      label: 'Split',
                      onPressed: () {},
                      items: [AetherMenuItem('Item', onPressed: () {})],
                    ),
                    AetherFab(
                      key: fabKey,
                      icon: AetherIcons.add,
                      onPressed: () {},
                    ),
                    AetherBadge(key: badgeKey, dot: true, pulse: true),
                    AetherSkeleton(key: skeletonKey, active: false),
                    AetherExpressiveShape(
                      key: shapeKey,
                      shape: AetherShapeType.cookie9,
                      forceFallback: true,
                    ),
                    SizedBox(
                      width: 200,
                      child: AetherProgressBar(
                        key: linearKey,
                        value: 0.5,
                        forceFallback: true,
                      ),
                    ),
                    AetherBusyIndicator(
                      key: circularKey,
                      value: 0.6,
                      running: true,
                      forceFallback: true,
                    ),
                    AetherToastBanner(
                      key: toastKey,
                      message: 'Saved',
                      duration: Duration.zero,
                    ),
                    SizedBox(
                      width: 260,
                      child: AetherKeySequenceInput(
                        key: keySeqKey,
                        initialValue: const ['Ctrl+K'],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 400));

      final targets = <(String, GlobalKey)>[
        ('AetherButton', buttonKey),
        ('AetherCard', cardKey),
        ('AetherTextField', textFieldKey),
        ('AetherSlider', sliderKey),
        ('AetherCheckBox', checkboxKey),
        ('AetherSwitch', switchKey),
        ('AetherSegmentedControl', segmentedKey),
        ('AetherSplitButton', splitKey),
        ('AetherFab', fabKey),
        ('AetherBadge', badgeKey),
        ('AetherSkeleton', skeletonKey),
        ('AetherExpressiveShape', shapeKey),
        ('AetherProgressBar', linearKey),
        ('AetherBusyIndicator', circularKey),
        ('AetherToastBanner', toastKey),
        ('AetherKeySequenceInput', keySeqKey),
      ];

      final before = <String, List<CustomPainter>>{
        for (final (name, key) in targets)
          name: _collectPainters(tester, find.byKey(key)),
      };

      rebuildParent(() => tick++);
      await tester.pump();

      for (final (name, key) in targets) {
        final after = _collectPainters(tester, find.byKey(key));
        _expectNoRepaintOnRebuild(before[name]!, after, name);
      }
    },
  );

  testWidgets(
    'visual input changes trigger shouldRepaint == true across controls and shapes',
    (tester) async {
      var dark = false;
      var enabled = true;
      var pill = false;
      var shape = AetherShapeType.cookie9;
      var buttonSize = AetherControlSize.standard;
      late StateSetter rebuild;

      final buttonKey = GlobalKey();
      final shapeKey = GlobalKey();
      final progressKey = GlobalKey();

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            final theme = AetherThemeData(
              brightness: dark ? Brightness.dark : Brightness.light,
            );
            return _harness(
              theme: theme,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AetherButton(
                    key: buttonKey,
                    label: 'Action',
                    pill: pill,
                    size: buttonSize,
                    onPressed: enabled ? () {} : null,
                  ),
                  AetherExpressiveShape(
                    key: shapeKey,
                    shape: shape,
                    morphEnabled: false,
                    forceFallback: true,
                  ),
                  SizedBox(
                    width: 180,
                    child: AetherProgressBar(
                      key: progressKey,
                      value: 0.5,
                      forceFallback: true,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      var btnBefore = _collectPainters(tester, find.byKey(buttonKey));
      var shpBefore = _collectPainters(tester, find.byKey(shapeKey));
      var prgBefore = _collectPainters(tester, find.byKey(progressKey));
      rebuild(() => dark = true);
      await tester.pump();
      _expectSomeRepaint(
        btnBefore,
        _collectPainters(tester, find.byKey(buttonKey)),
        'button brightness',
      );
      _expectSomeRepaint(
        shpBefore,
        _collectPainters(tester, find.byKey(shapeKey)),
        'shape brightness',
      );
      _expectSomeRepaint(
        prgBefore,
        _collectPainters(tester, find.byKey(progressKey)),
        'progress brightness',
      );

      btnBefore = _collectPainters(tester, find.byKey(buttonKey));
      rebuild(() => pill = true);
      await tester.pump();
      _expectSomeRepaint(
        btnBefore,
        _collectPainters(tester, find.byKey(buttonKey)),
        'button pill radius',
      );

      btnBefore = _collectPainters(tester, find.byKey(buttonKey));
      rebuild(() => buttonSize = AetherControlSize.large);
      await tester.pump();
      _expectSomeRepaint(
        btnBefore,
        _collectPainters(tester, find.byKey(buttonKey)),
        'button size',
      );

      btnBefore = _collectPainters(tester, find.byKey(buttonKey));
      rebuild(() => enabled = false);
      await tester.pump();
      _expectSomeRepaint(
        btnBefore,
        _collectPainters(tester, find.byKey(buttonKey)),
        'button disabled',
      );

      shpBefore = _collectPainters(tester, find.byKey(shapeKey));
      rebuild(() => shape = AetherShapeType.clover);
      await tester.pump();
      _expectSomeRepaint(
        shpBefore,
        _collectPainters(tester, find.byKey(shapeKey)),
        'shape contour',
      );
    },
  );

  testWidgets(
    'AetherExpressiveShape hoists polar _Samples cache and skips radii recomputation across rebuilds',
    (tester) async {
      var tick = 0;
      var fill = const Color(0xFF3B82F6);
      var shape = AetherShapeType.cookie9;
      late StateSetter rebuild;

      await tester.pumpWidget(
        _harness(
          child: StatefulBuilder(
            builder: (context, setState) {
              rebuild = setState;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('tick:$tick'),
                  AetherExpressiveShape(
                    shape: shape,
                    color: fill,
                    morphEnabled: false,
                    forceFallback: true,
                  ),
                ],
              );
            },
          ),
        ),
      );
      await tester.pump();

      final state = tester.state<AetherExpressiveShapeState>(
        find.byType(AetherExpressiveShape),
      );
      expect(state.debugSamples.debugRadiiComputations, 1);

      for (var i = 0; i < 3; i++) {
        rebuild(() => tick++);
        await tester.pump();
      }
      expect(state.debugSamples.debugRadiiComputations, 1);

      rebuild(() => fill = const Color(0xFFEF4444));
      await tester.pump();
      expect(state.debugSamples.debugRadiiComputations, 1);

      rebuild(() => shape = AetherShapeType.softBurst);
      await tester.pump();
      expect(state.debugSamples.debugRadiiComputations, 2);
    },
  );
}
