import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget app(Widget child, {Alignment align = Alignment.topLeft}) => MaterialApp(
  home: AetherTheme(
    data: AetherThemeData(),
    child: AetherOverlayHost(
      child: Material(
        child: Align(alignment: align, child: child),
      ),
    ),
  ),
);
Widget box(Widget child) =>
    app(SizedBox(width: 400, height: 260, child: child));
Finder key(String s) => find.byKey(ValueKey(s));
Future<void> tap(WidgetTester t, Finder f) async {
  await t.tap(f);
  await t.pumpAndSettle();
}

AetherHoverIndicatorController indicator(WidgetTester t, Finder f) =>
    t.widget<AetherHoverIndicatorLayer>(f).controller;
Future<void> fade(WidgetTester t, Offset p, {Finder? layer}) async {
  final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: p);
  await mouse.moveTo(p + const Offset(1, 1));
  await t.pumpAndSettle();
  final h = indicator(t, layer ?? find.byType(AetherHoverIndicatorLayer));
  expect(h.opacity, closeTo(1, .01));
  final rect = h.rect!;
  await mouse.moveTo(const Offset(790, 590));
  await t.pump();
  await t.pump(const Duration(milliseconds: 35));
  expect(h.opacity, inExclusiveRange(0, 1));
  expect(h.rect, rect);
  await t.pumpAndSettle();
  expect(h.opacity, closeTo(0, .01));
  expect(h.rect, rect);
  await mouse.removePointer();
}

AetherSortFilterModel<int> rows(int n) => AetherSortFilterModel<int>(
  rows: List.generate(n, (i) => i),
  rowId: (i) => i,
);
AetherDataColumn<int> column(String label) => AetherDataColumn<int>(
  id: label,
  label: label,
  cell: (i) => Text('$label$i'),
  compare: (a, b) => a.compareTo(b),
);
void main() {
  testWidgets(
    'pinned headings share horizontal offset, single and multi selection',
    (t) async {
      final model = rows(100);
      Set<Object>? ids;
      Widget table(AetherSelectionMode mode) => box(
        AetherDataTable<int>(
          model: model,
          columns: [column('A'), column('B'), column('C'), column('D')],
          selectionMode: mode,
          onSelectionChanged: (s) => ids = s,
        ),
      );
      await t.pumpWidget(table(AetherSelectionMode.single));
      await tap(t, find.text('A0'));
      await tap(t, find.text('A1'));
      expect(ids, {1});
      await t.pumpWidget(table(AetherSelectionMode.multi));
      await tap(t, find.text('A0'));
      await tap(t, find.text('A1'));
      expect(ids, {0, 1});
      final header = t.getTopLeft(find.text('B')),
          cell = t.getTopLeft(find.text('B0'));
      await t.dragFrom(const Offset(298, 130), const Offset(-115, 0));
      await t.pumpAndSettle();
      final delta = t.getTopLeft(find.text('B')) - header;
      expect(delta.dx, lessThan(-50));
      expect(t.getTopLeft(find.text('B0')) - cell, delta);
      await t.dragFrom(const Offset(260, 200), const Offset(0, -150));
      await t.pumpAndSettle();
      expect(t.getTopLeft(find.text('B')).dy, header.dy);
    },
  );

  testWidgets('compact dateTime, 24h late hours and year normalization', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 820);
    addTearDown(t.view.reset);
    var d = DateTime.utc(2024, 2, 29, 23, 59);
    await t.pumpWidget(
      app(
        AetherDateTimePicker(
          value: d,
          maxYear: 2025,
          minYear: 2025,
          minuteStep: 15,
          onChanged: (v) => d = v,
        ),
      ),
    );
    expect(find.text('2025-02-28  23:45'), findsOneWidget);
    await tap(t, find.byType(AetherDateTimePicker));
    expect(
      t.getTopLeft(key('Hour')).dy,
      greaterThan(t.getBottomLeft(key('dayGrid')).dy),
    );
    await tap(t, find.descendant(of: key('Hour'), matching: find.text('22')));
    expect(d, DateTime.utc(2025, 2, 28, 22, 45));
  });

  testWidgets('multi-select tree and duplicate ID rejection', (t) async {
    final m = AetherTreeModel<String>([
      for (final s in ['a', 'b', 'c']) AetherTreeNode(id: s, value: s),
    ]);
    Set<Object>? ids;
    await t.pumpWidget(
      box(
        AetherTreeView<String>(
          model: m,
          label: Text.new,
          multiSelect: true,
          onSelectionChanged: (s) => ids = s,
        ),
      ),
    );
    await tap(t, find.text('a'));
    await tap(t, find.text('b'));
    expect(ids, {'a', 'b'});
    await tap(t, find.text('a'));
    expect(ids, {'b'});
    expect(
      () => m.add(AetherTreeNode(id: 'c', value: 'duplicate')),
      throwsArgumentError,
    );
    expect(m.visible.length, 3);
  });

  testWidgets('disabled alpha, hue scrub, presets and badge thresholds', (
    t,
  ) async {
    var color = const Color(0x80ff0000);
    await t.pumpWidget(
      app(
        AetherColorPicker(
          value: color,
          alphaEnabled: false,
          referenceBackground: Colors.white,
          onChanged: (v) => color = v,
        ),
      ),
    );
    expect(key('Alpha'), findsNothing);
    expect(find.text('4.00:1  AA Large'), findsOneWidget);
    await t.tapAt(t.getCenter(key('Hue')));
    await t.pumpAndSettle();
    expect(color.toARGB32(), 0xff00ffff);
    await tap(t, find.bySemanticsLabel('#FFFFFF'));
    expect(color.toARGB32(), 0xffffffff);
    expect(find.text('1.00:1  Fail'), findsOneWidget);
    await tap(t, find.bySemanticsLabel('#2563EB'));
    expect(find.textContaining(':1  AA'), findsOneWidget);
  });
  test('stable multi-sort, none, composed filters and source mapping', () {
    final m = rows(20);
    m.sort(
      'group',
      (a, b) => (a % 2).compareTo(b % 2),
      AetherSortDirection.ascending,
    );
    expect(m[2], 4);
    m.sort(
      'rank',
      (a, b) => a.compareTo(b),
      AetherSortDirection.descending,
      additive: true,
    );
    expect(m.idAt(0), 18);
    expect(m.sourceIndex(10), 19);
    m.query = '1';
    m.predicate = (n) => n < 14;
    expect(m.length, 5);
    expect(m[0], 12);
    m.sort('group', (a, b) => 0, AetherSortDirection.none);
    expect(m[0], 1);
    m.dispose();
  });
  testWidgets('100000 rows bound first pump, jumps and scroll builds', (
    t,
  ) async {
    final model = rows(100000);
    var built = 0;
    final watch = Stopwatch()..start();
    await t.pumpWidget(
      box(
        AetherDataTable<int>(
          model: model,
          columns: [
            AetherDataColumn(
              id: 'id',
              label: 'ID',
              numeric: true,
              cell: (i) {
                built++;
                return Text('ID$i');
              },
            ),
          ],
        ),
      ),
    );
    final initial = built;
    expect(initial, inInclusiveRange(5, 24));
    final list = t.widget<ListView>(find.byType(ListView));
    for (final i in [50000, 99990, 120]) {
      list.controller!.jumpTo(i * 40);
      await t.pump();
      expect(find.text('ID$i'), findsOneWidget);
    }
    expect(built, lessThan(90));
    expect(watch.elapsedMilliseconds, lessThan(3000));
    debugPrint(
      '100k: initial=$initial, cumulative=$built, pump + 3 jumps=${watch.elapsedMilliseconds}ms',
    );
    await t.drag(find.byType(ListView), const Offset(0, -180));
    await t.pumpAndSettle();
    expect(find.text('ID'), findsOneWidget);
  });
  testWidgets('checkbox selection survives sort/filter, resize and reorder', (
    t,
  ) async {
    final model = rows(40);
    Set<Object>? selected;
    List<String>? order;
    double? width;
    await t.pumpWidget(
      box(
        AetherDataTable<int>(
          model: model,
          columns: [column('A'), column('B')],
          selectionMode: AetherSelectionMode.checkbox,
          onSelectionChanged: (s) => selected = s,
          onReorder: (o) => order = o,
          onResize: (_, w) => width = w,
        ),
      ),
    );
    await tap(t, find.byType(AetherCheckBox).first);
    await tap(t, find.text('A1'));
    expect(selected, {0, 1});
    await tap(t, find.text('A'));
    await tap(t, find.text('A'));
    expect(model[0], 39);
    model.query = '0';
    await t.pumpAndSettle();
    expect(
      t.widget<AetherCheckBox>(find.byType(AetherCheckBox).last).value,
      isTrue,
    );
    await t.drag(find.byType(VerticalDivider).first, const Offset(36, 0));
    await t.pumpAndSettle();
    expect(width, greaterThan(160));
    await t.dragFrom(t.getCenter(find.text('A')), const Offset(175, 0));
    await t.pumpAndSettle();
    expect(order, ['B', 'A']);
  });
  testWidgets('test_datatable_hover_animates_both_down_and_up', (t) async {
    await t.pumpWidget(
      box(AetherDataTable<int>(model: rows(100), columns: [column('A')])),
    );
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(100, 61));
    await t.pumpAndSettle();
    final h = indicator(t, find.byType(AetherHoverIndicatorLayer));
    for (final y in [181.0, 61.0]) {
      await mouse.moveTo(Offset(100, y));
      await t.pump();
      await t.pump(const Duration(milliseconds: 40));
      expect(h.rect!.center.dy, inExclusiveRange(20, 140));
      await t.pumpAndSettle();
      expect(h.rect!.center.dy, closeTo(y - 41, .1));
    }
    await mouse.removePointer();
    await t.pumpAndSettle();
    await fade(t, const Offset(80, 185));
  });
  testWidgets('tree lazy 5000, keyboard, guide, mutation and hover', (t) async {
    var loaded = 0, built = 0;
    final m = AetherTreeModel<int>([
      AetherTreeNode<int>(
        id: -1,
        value: -1,
        loadChildren: () {
          loaded++;
          return List.generate(5000, (i) => AetherTreeNode(id: i, value: i));
        },
      ),
    ]);
    Set<Object>? selection;
    await t.pumpWidget(
      box(
        AetherTreeView<int>(
          model: m,
          label: (i) {
            built++;
            return Text('node$i');
          },
          onSelectionChanged: (v) => selection = v,
        ),
      ),
    );
    expect(loaded, 0);
    expect(built, 1);
    await tap(t, find.text('node-1'));
    Future<void> press(LogicalKeyboardKey k) async {
      await t.sendKeyEvent(k);
      await t.pumpAndSettle();
    }

    await press(LogicalKeyboardKey.arrowRight);
    expect(m.visible.length, 5001);
    expect(built, lessThan(30));
    expect(m.visible[1].depth, 1);
    await press(LogicalKeyboardKey.arrowDown);
    expect(selection, {0});
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.arrowUp);
    expect(selection, {0});
    await fade(t, const Offset(100, 100));
    await press(LogicalKeyboardKey.arrowLeft);
    await press(LogicalKeyboardKey.arrowLeft);
    expect(m.visible.length, 1);
    m.add(AetherTreeNode(id: 6000, value: 6000), parent: -1);
    expect(m.find(6000), isNotNull);
    m.expand(-1);
    expect(loaded, 1);
    m.remove(-1);
    expect(m.find(6000), isNull);
    await t.pump();
  });
  testWidgets(
    'lazy dateTime, month kick and clamp, year grid, edge flip and disposal',
    (t) async {
      var d = DateTime(2024, 1, 31, 23, 58);
      await t.pumpWidget(
        app(
          AetherDateTimePicker(
            value: d,
            minYear: 2024,
            maxYear: 2025,
            minuteStep: 5,
            onChanged: (v) => d = v,
          ),
          align: Alignment.bottomRight,
        ),
      );
      expect(key('dayGrid'), findsNothing);
      expect(key('monthGrid'), findsNothing);
      expect(key('Hour'), findsNothing);
      await tap(t, find.byType(AetherDateTimePicker));
      expect(key('Hour'), findsOneWidget);
      expect(key('Period'), findsNothing);
      expect(
        t.widget<AetherMorphingPopup>(find.byType(AetherMorphingPopup)).origin,
        Alignment.bottomRight,
      );
      await t.tap(
        find.byWidgetPredicate(
          (w) => w is AetherIconButton && w.semanticLabel == 'Next',
        ),
      );
      await t.pump();
      final transform = t.widget<Transform>(key('calendarKick'));
      expect(transform.transform.getTranslation().x, closeTo(22, .01));
      expect((transform.child! as Opacity).opacity, closeTo(.35, .01));
      await t.pumpAndSettle();
      expect(d, DateTime(2024, 2, 29, 23, 55));
      await tap(t, find.text('February 2024'));
      expect(t.getSize(key('monthGrid')), const Size(240, 200));
      await tap(
        t,
        find.byWidgetPredicate(
          (w) => w is AetherIconButton && w.semanticLabel == 'Next',
        ),
      );
      expect(d.day, 28);
      await tap(t, find.text('Mar'));
      expect(d.month, 3);
      expect(t.getSize(key('dayGrid')), const Size(238, 204));
      await t.tapAt(const Offset(5, 5));
      await t.pumpAndSettle();
      expect(key('dayGrid'), findsNothing);
      expect(key('Minute'), findsNothing);
    },
  );
  testWidgets('date only Sunday first, leap selection and fade', (t) async {
    var d = DateTime(2024, 2, 2);
    await t.pumpWidget(
      app(
        AetherDateTimePicker(
          value: d,
          mode: AetherDateTimeMode.date,
          firstDayOfWeek: 7,
          onChanged: (v) => d = v,
        ),
      ),
    );
    await tap(t, find.byType(AetherDateTimePicker));
    expect(key('Hour'), findsNothing);
    expect(
      t.getCenter(find.text('1')).dx - t.getTopLeft(key('dayGrid')).dx,
      closeTo(153, .1),
    );
    await tap(t, find.text('29'));
    expect(d.day, 29);
    await fade(t, t.getCenter(find.text('16')));
  });
  testWidgets('test_datetimepicker_drag_scrub_and_hover_pills', (t) async {
    var d = DateTime(2024, 3, 1, 1);
    await t.pumpWidget(
      app(
        AetherDateTimePicker(
          value: d,
          mode: AetherDateTimeMode.time,
          showSeconds: true,
          use24Hour: false,
          minuteStep: 5,
          onChanged: (v) => d = v,
        ),
      ),
    );
    await tap(t, find.byType(AetherDateTimePicker));
    expect(key('dayGrid'), findsNothing);
    expect(key('Second'), findsOneWidget);
    await tap(t, find.text('PM'));
    expect(d.hour, 13);
    expect(
      t.getCenter(find.text('PM')).dy - t.getCenter(find.text('AM')).dy,
      31,
    );
    final top = t.getTopLeft(key('Minute'));
    final drag = await t.startGesture(top + const Offset(20, 40));
    await t.pump();
    expect(d.minute, 5);
    await drag.moveTo(top + const Offset(20, 110));
    await t.pump();
    expect(d.minute, 15);
    await drag.moveTo(top + const Offset(20, 190));
    await t.pump(const Duration(milliseconds: 560));
    expect(d.minute, greaterThan(30));
    await drag.moveTo(top + const Offset(20, 8));
    await t.pump(const Duration(milliseconds: 600));
    expect(d.minute, 0);
    await drag.up();
    await t.pumpAndSettle();
    await fade(
      t,
      top + const Offset(20, 90),
      layer: find.descendant(
        of: key('Minute'),
        matching: find.byType(AetherHoverIndicatorLayer),
      ),
    );
  });
  testWidgets('HSV HCT RGB Hex alpha round trips and live WCAG', (t) async {
    var color = Colors.black;
    await t.pumpWidget(
      app(
        AetherColorPicker(
          value: color,
          referenceBackground: Colors.white,
          onChanged: (v) => color = v,
        ),
      ),
    );
    expect(find.text('21.00:1  AAA'), findsOneWidget);
    Future<void> edit(String name, String s) async {
      await t.enterText(
        find.descendant(of: key(name), matching: find.byType(EditableText)),
        s,
      );
      await t.pumpAndSettle();
    }

    await edit('Hex', '#80FF0000');
    expect(color.toARGB32(), 0x80ff0000);
    expect(
      find.textContaining(
        '${AetherColorMath.contrastRatio(color, Colors.white).toStringAsFixed(2)}:1',
      ),
      findsOneWidget,
    );
    await tap(t, find.text('RGB'));
    await edit('G', '255');
    expect(color.toARGB32(), 0x80ffff00);
    await tap(t, find.text('HSV'));
    await edit('H', '120');
    expect(color.toARGB32(), 0x8000ff00);
    await tap(t, find.text('HCT'));
    await edit('T', '0');
    expect(color.toARGB32(), 0x80000000);
    await edit('T', '100');
    expect(color.toARGB32(), 0x80ffffff);
    await t.tapAt(t.getCenter(key('Alpha')));
    await t.pumpAndSettle();
    expect(color.a, closeTo(.5, .01));
    await t.dragFrom(t.getCenter(key('Plane')), const Offset(-60, 36));
    await t.pumpAndSettle();
    expect(color.toARGB32() & 0xffffff, isNot(0xffffff));
    await tap(t, find.text('RGB'));
    expect(
      find.text('#${color.toARGB32().toRadixString(16).toUpperCase()}'),
      findsOneWidget,
    );
  });
  testWidgets('well lazily mounts picker with live nested scope and disposes', (
    t,
  ) async {
    var seed = Colors.red;
    late StateSetter update;
    await t.pumpWidget(
      app(
        StatefulBuilder(
          builder: (context, set) {
            update = set;
            return AetherThemeScope(
              accentSeed: seed,
              child: AetherColorWell(
                value: const Color(0x80336699),
                onChanged: (_) {},
              ),
            );
          },
        ),
      ),
    );
    final picker = find.byType(AetherColorPicker);
    expect(picker, findsNothing);
    await tap(t, find.byType(AetherColorWell));
    expect(picker, findsOneWidget);
    Color primary() => AetherTheme.colorsOf(t.element(picker)).primary;
    final before = primary();
    update(() => seed = Colors.blue);
    await t.pumpAndSettle();
    expect(primary(), isNot(before));
    await fade(
      t,
      t.getBottomLeft(picker) + const Offset(100, -18),
      layer: find
          .descendant(
            of: picker,
            matching: find.byType(AetherHoverIndicatorLayer),
          )
          .last,
    );
    await t.tapAt(const Offset(780, 580));
    await t.pumpAndSettle();
    expect(picker, findsNothing);
  });

  testWidgets('compact colorWell hides hex, forwards swatches and clears', (
    t,
  ) async {
    var cleared = false;
    Color current = const Color(0xff112233);
    const customSwatches = [Color(0xffaa0000), Color(0xff00aa00)];
    await t.pumpWidget(
      app(
        StatefulBuilder(
          builder: (_, setState) => AetherColorWell(
            value: current,
            showHex: false,
            size: AetherControlSize.small,
            swatches: customSwatches,
            clearLabel: 'Use default',
            onClear: () => setState(() => cleared = true),
            onChanged: (v) => setState(() => current = v),
          ),
        ),
      ),
    );
    final wellSize = t.getSize(find.byType(AetherColorWell));
    expect(wellSize, const Size(28, 28));
    expect(find.textContaining('#'), findsNothing);

    await tap(t, find.byType(AetherColorWell));
    final picker = t.widget<AetherColorPicker>(find.byType(AetherColorPicker));
    expect(picker.swatches, customSwatches);
    await tap(t, find.text('Use default'));
    expect(cleared, isTrue);
    expect(find.byType(AetherColorPicker), findsNothing);
  });

  testWidgets(
    'AetherDataTable and AetherTreeView prune deleted IDs and notify onSelectionChanged',
    (t) async {
      final tableModel = AetherSortFilterModel<String>(
        rows: const ['a', 'b', 'c'],
        rowId: (r) => r,
      );
      addTearDown(tableModel.dispose);
      final tableSelections = <Set<Object>>[];
      await t.pumpWidget(
        app(
          SizedBox(
            width: 400,
            height: 240,
            child: AetherDataTable<String>(
              model: tableModel,
              selectionMode: AetherSelectionMode.multi,
              onSelectionChanged: tableSelections.add,
              columns: [
                AetherDataColumn<String>(
                  id: 'name',
                  label: 'Name',
                  cell: Text.new,
                ),
              ],
            ),
          ),
        ),
      );
      await tap(t, find.text('a'));
      await tap(t, find.text('b'));
      expect(tableSelections.last, {'a', 'b'});
      tableModel.rows = const ['b', 'c'];
      await t.pumpAndSettle();
      expect(tableSelections.last, {'b'});

      final treeModel = AetherTreeModel<String>([
        AetherTreeNode(id: 'n1', value: 'One'),
        AetherTreeNode(id: 'n2', value: 'Two'),
      ]);
      addTearDown(treeModel.dispose);
      final treeSelections = <Set<Object>>[];
      await t.pumpWidget(
        app(
          SizedBox(
            width: 300,
            height: 200,
            child: AetherTreeView<String>(
              model: treeModel,
              multiSelect: true,
              onSelectionChanged: treeSelections.add,
              label: Text.new,
            ),
          ),
        ),
      );
      await tap(t, find.text('One'));
      expect(treeSelections.last, {'n1'});
      treeModel.remove('n1');
      await t.pumpAndSettle();
      expect(treeSelections.last, isEmpty);
    },
  );

  testWidgets(
    'AetherDateTimePicker supports nullable value, placeholder, small size, clear and showAetherDatePicker',
    (t) async {
      DateTime? dueDate;
      late StateSetter update;
      late BuildContext hostCtx;
      await t.pumpWidget(
        app(
          StatefulBuilder(
            builder: (ctx, setState) {
              hostCtx = ctx;
              update = setState;
              return AetherDateTimePicker(
                value: dueDate,
                mode: AetherDateTimeMode.date,
                placeholder: 'Set due date',
                size: AetherControlSize.small,
                initialDate: DateTime(2026, 5, 10),
                clearable: true,
                onChanged: (d) => setState(() => dueDate = d),
                onClear: () => setState(() => dueDate = null),
              );
            },
          ),
        ),
      );
      expect(find.text('Set due date'), findsOneWidget);
      await tap(t, find.text('Set due date'));
      await tap(t, find.text('15'));
      expect(dueDate, DateTime(2026, 5, 15));
      expect(find.text('2026-05-15'), findsOneWidget);

      await tap(t, find.bySemanticsLabel('Clear'));
      expect(dueDate, isNull);
      expect(find.text('Set due date'), findsOneWidget);

      // Test imperative showAetherDatePicker
      final picked = showAetherDatePicker(
        context: hostCtx,
        title: 'Choose deadline',
        initialValue: DateTime(2026, 6, 1),
      );
      await t.pumpAndSettle();
      expect(find.text('Choose deadline'), findsOneWidget);
      await tap(t, find.text('20'));
      await tap(t, find.text('OK'));
      expect(await picked, DateTime(2026, 6, 20));
      update(() => dueDate = DateTime(2026, 6, 20));
      await t.pumpAndSettle();
      expect(find.text('2026-06-20'), findsOneWidget);
    },
  );

  testWidgets(
    'showAetherDatePicker dateTime mode uses compact Date/Time tabs on narrow screens',
    (t) async {
      t.view.physicalSize = const Size(360, 740);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      late BuildContext hostCtx;
      await t.pumpWidget(
        MaterialApp(
          home: AetherTheme(
            data: AetherThemeData(),
            child: AetherOverlayHost(
              child: Scaffold(
                body: Builder(
                  builder: (ctx) {
                    hostCtx = ctx;
                    return const Text('Host');
                  },
                ),
              ),
            ),
          ),
        ),
      );
      final picked = showAetherDatePicker(
        context: hostCtx,
        mode: AetherDateTimeMode.dateTime,
        initialValue: DateTime(2026, 6, 10, 9, 15),
        dateTabLabel: '日期',
        timeTabLabel: '时间',
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.text('日期'), findsOneWidget);
      expect(find.text('时间'), findsOneWidget);
      await tap(t, find.text('15'));
      await tap(t, find.text('时间'));
      await tap(t, find.text('OK'));
      expect(await picked, DateTime(2026, 6, 15, 9, 15));
    },
  );
}
