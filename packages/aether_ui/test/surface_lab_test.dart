import 'package:aether_ui/aether_ui.dart';
import 'package:aether_ui/surface_lab.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

int _finishPainterCount(WidgetTester t) => t
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .where((p) => p.painter is AetherSurfaceFinishPainter)
    .length;

void main() {
  testWidgets(
    'all interactive and surface components adopt AetherSurfaceFinishPainter',
    (t) async {
      final pageKey = GlobalKey();
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final menuCtrl = AetherOverlayController();
      final comboCtrl = AetherOverlayController();
      final dialogCtrl = AetherOverlayController();
      final drawerCtrl = AetherOverlayController();
      final sheetCtrl = AetherOverlayController();

      Widget harness({required bool withLab}) {
        final menuC = withLab ? menuCtrl : AetherOverlayController();
        final comboC = withLab ? comboCtrl : AetherOverlayController();
        final dialogC = withLab ? dialogCtrl : AetherOverlayController();
        final drawerC = withLab ? drawerCtrl : AetherOverlayController();
        final sheetC = withLab ? sheetCtrl : AetherOverlayController();
        Widget body = SingleChildScrollView(
          controller: scroll,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              AetherCard(
                variant: AetherCardVariant.elevated,
                onPressed: () {},
                child: const Text('Card'),
              ),
              AetherSlider(value: 0.4, onChanged: (_) {}),
              AetherRangeSlider(
                values: const RangeValues(0.2, 0.7),
                onChanged: (_) {},
              ),
              AetherCheckBox(value: true, onChanged: (_) {}, label: 'Check'),
              AetherRadioButton<int>(
                value: 1,
                groupValue: 1,
                onChanged: (_) {},
                label: 'Radio',
              ),
              AetherToggleGroup(
                items: [
                  AetherToggleItem(
                    icon: AetherIcons.formatBold,
                    semanticLabel: 'Bold',
                    selected: true,
                    onChanged: (_) {},
                  ),
                  AetherToggleItem(
                    icon: AetherIcons.formatItalic,
                    semanticLabel: 'Italic',
                    selected: false,
                    onChanged: (_) {},
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  AetherFab(icon: AetherIcons.add, onPressed: () {}),
                  AetherSplitButton(
                    label: 'Run',
                    onPressed: () {},
                    items: const [AetherMenuItem('Fast')],
                  ),
                  const AetherTag(label: 'Tag', tone: AetherTone.primary),
                  const AetherBadge(count: 3),
                  const AetherKbd('Ctrl+K'),
                ],
              ),
              const AetherInlineAlert(message: 'Inline'),
              const AetherToastBanner(message: 'Toast'),
              AetherExpandingMenu(
                controller: menuC,
                label: 'Sort',
                icon: AetherIcons.sort,
                items: const [AetherMenuItem('Name')],
              ),
              SizedBox(
                width: 200,
                child: AetherComboBox<String>(
                  controller: comboC,
                  items: const ['A', 'B'],
                  value: 'A',
                  onChanged: (_) {},
                ),
              ),
              AetherColorWell(
                value: const Color(0xff2563eb),
                onChanged: (_) {},
              ),
              AetherDialog(
                controller: dialogC,
                trigger: (_, open) =>
                    AetherButton(label: 'Dialog', onPressed: open),
                body: const Text('Dialog body'),
              ),
              const AetherTooltip(
                message: 'Helpful tip',
                child: Text('Tip target'),
              ),
              SizedBox(
                width: 280,
                child: AetherTabBar(
                  tabs: const [AetherTabButton('One'), AetherTabButton('Two')],
                  selectedIndex: 0,
                  onChanged: (_) {},
                ),
              ),
              SizedBox(
                width: 300,
                child: AetherNavigationBar(
                  variant: AetherNavigationBarVariant.floating,
                  items: const [
                    AetherNavigationItem('Home', AetherIcons.home),
                    AetherNavigationItem('Tune', AetherIcons.tune),
                  ],
                  selectedIndex: 0,
                  onChanged: (_) {},
                ),
              ),
              const AetherKeySequenceInput(initialValue: ['Ctrl+S']),
              const AetherDropZone(acceptedExtensions: ['png']),
              AetherBottomSheet(
                controller: sheetC,
                trigger: (_, open) =>
                    AetherButton(label: 'Sheet', onPressed: open),
                child: const Text('Sheet body'),
              ),
              AetherFloatingBar(
                children: const [AetherIcon(AetherIcons.fitScreen, size: 18)],
              ),
              AetherSidePanel(
                open: true,
                floating: true,
                width: 180,
                child: const Text('Panel'),
              ),
            ],
          ),
        );
        if (withLab) {
          body = AetherSurfaceLab.preset(
            AetherSurfacePreset.subtle,
            pageLight: AetherPageLight(pageKey, scroll),
            child: body,
          );
        }
        return MaterialApp(
          home: AetherTheme(
            data: AetherThemeData(),
            child: AetherOverlayHost(
              child: Scaffold(
                key: pageKey,
                body: AetherDrawer(
                  controller: drawerC,
                  drawer: const Text('Drawer body'),
                  child: body,
                ),
              ),
            ),
          ),
        );
      }

      // Without AetherSurfaceLab, zero shared finish painters are inserted.
      await t.pumpWidget(harness(withLab: false));
      await t.pumpAndSettle();
      expect(_finishPainterCount(t), 0);

      // Inside AetherSurfaceLab.preset(subtle), all components switch cleanly.
      await t.pumpWidget(harness(withLab: true));
      await t.pumpAndSettle();
      final baseCount = _finishPainterCount(t);
      expect(baseCount, greaterThanOrEqualTo(18));

      // Verify overlays & hover tooltip also render cleanly inside SurfaceLab.
      menuCtrl.open();
      await t.pumpAndSettle();
      expect(_finishPainterCount(t), greaterThan(baseCount));
      menuCtrl.close();
      await t.pumpAndSettle();

      dialogCtrl.open();
      await t.pumpAndSettle();
      expect(find.text('Dialog body'), findsOneWidget);
      dialogCtrl.close();
      await t.pumpAndSettle();

      drawerCtrl.open();
      await t.pumpAndSettle();
      expect(find.text('Drawer body'), findsOneWidget);
      drawerCtrl.close();
      await t.pumpAndSettle();

      sheetCtrl.open();
      await t.pumpAndSettle();
      expect(find.text('Sheet body'), findsOneWidget);
      sheetCtrl.close();
      await t.pumpAndSettle();

      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await t.ensureVisible(find.text('Tip target'));
      await t.pumpAndSettle();
      await mouse.moveTo(t.getCenter(find.text('Tip target')));
      await t.pump(const Duration(milliseconds: 350));
      await t.pumpAndSettle();
      expect(find.text('Helpful tip'), findsOneWidget);
      await mouse.removePointer();
      await t.pumpAndSettle();

      // Verify scrolling with AetherPageLight repaints cleanly with no errors.
      scroll.jumpTo(120);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'toggling AetherSurfaceLab.enabled preserves State and menu controller',
    (t) async {
      bool labOn = false;
      int mounts = 0;
      final menuCtrl = AetherOverlayController();
      late StateSetter update;
      await t.pumpWidget(
        MaterialApp(
          home: AetherTheme(
            data: AetherThemeData(),
            child: AetherOverlayHost(
              child: StatefulBuilder(
                builder: (_, setState) {
                  update = setState;
                  return AetherSurfaceLab.preset(
                    AetherSurfacePreset.subtle,
                    enabled: labOn,
                    child: AetherSidePanel(
                      open: true,
                      floating: true,
                      child: AetherFloatingBar(
                        children: [
                          _MountCounter(
                            onMount: () => mounts++,
                            child: AetherMenu(
                              controller: menuCtrl,
                              items: const [AetherMenuItem('Action')],
                              trigger: (_, open) => AetherIconButton(
                                icon: AetherIcons.moreHoriz,
                                semanticLabel: 'More',
                                onPressed: open,
                              ),
                            ),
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
      );
      expect(mounts, 1);
      expect(_finishPainterCount(t), 0);

      update(() => labOn = true);
      await t.pumpAndSettle();
      expect(mounts, 1);
      expect(_finishPainterCount(t), greaterThanOrEqualTo(2));

      menuCtrl.open();
      await t.pumpAndSettle();
      expect(find.text('Action'), findsOneWidget);
      menuCtrl.close();
      await t.pumpAndSettle();

      update(() => labOn = false);
      await t.pumpAndSettle();
      expect(mounts, 1);
      expect(_finishPainterCount(t), 0);

      menuCtrl.open();
      await t.pumpAndSettle();
      expect(find.text('Action'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('AetherPageLight.at returns fallback when anchor is unmounted', (
    t,
  ) async {
    final pageKey = GlobalKey();
    final scroll = ValueNotifier(0);
    addTearDown(scroll.dispose);
    final light = AetherPageLight(pageKey, scroll);
    BuildContext? captured;
    await t.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          key: pageKey,
          width: 400,
          height: 300,
          child: Builder(
            builder: (ctx) {
              captured = ctx;
              return const SizedBox.square(dimension: 40);
            },
          ),
        ),
      ),
    );
    expect(light.at(captured!, Offset.zero).dx, inInclusiveRange(-1, 1));
    await t.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(key: pageKey, width: 400, height: 300),
      ),
    );
    expect(light.at(captured!, Offset.zero), const Offset(0, 1));
  });
}

class _MountCounter extends StatefulWidget {
  const _MountCounter({required this.onMount, required this.child});
  final VoidCallback onMount;
  final Widget child;
  @override
  State<_MountCounter> createState() => _MountCounterState();
}

class _MountCounterState extends State<_MountCounter> {
  @override
  void initState() {
    super.initState();
    widget.onMount();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
