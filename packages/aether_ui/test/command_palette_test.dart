import 'dart:math' as math;

import 'package:aether_ui/aether_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _wrapApp(Widget child, {bool reduceMotion = false}) => MaterialApp(
  home: AetherTheme(
    data: AetherThemeData(reduceMotion: reduceMotion),
    child: AetherOverlayHost(
      child: Scaffold(body: Center(child: child)),
    ),
  ),
);

/// Exact baseline search implementation for parity verification.
final _baselineBoundary = RegExp(r'[\s/\\_.:\-]');

double _baselineScore(String q, String text) {
  final lower = text.toLowerCase();
  int first = -1, last = -2;
  double score = 0;
  for (var i = 0; i < q.length; i++) {
    final pos = lower.indexOf(q[i], last < 0 ? 0 : last + 1);
    if (pos < 0) return 0;
    if (i == 0) first = pos;
    if (pos == last + 1) score += 15;
    if (pos == 0 ||
        _baselineBoundary.hasMatch(text[pos - 1]) ||
        (text[pos - 1].toUpperCase() != text[pos - 1] &&
            text[pos].toLowerCase() != text[pos])) {
      score += 20;
    }
    score += 5;
    last = pos;
  }
  score += lower == q
      ? 200
      : lower.startsWith(q)
      ? 120
      : lower.contains(q)
      ? 60
      : 0;
  return math.max(
    1,
    score + math.max(0, 20 - first) - .5 * (last - first + 1 - q.length),
  );
}

Map<String, List<AetherCommandItem>> _baselineSearch(
  List<AetherCommandItem> items,
  Map<AetherCommandItem, ({int count, int sequence})> usageMap, [
  String query = '',
]) {
  final q = query.trim().toLowerCase();
  final groups = <String, List<(int, double)>>{};
  for (final (i, item) in items.indexed) {
    final entries = groups.putIfAbsent(item.group, () => []);
    final score = q.isEmpty
        ? 0.0
        : [
            _baselineScore(q, item.title),
            .75 * _baselineScore(q, item.keywords),
            .5 * _baselineScore(q, item.subtitle),
            .35 * _baselineScore(q, item.group),
          ].reduce(math.max);
    if (q.isNotEmpty && score == 0) continue;
    final usage = usageMap[item];
    entries.add((
      i,
      score +
          (usage == null
              ? 0
              : usage.count * 25 + math.min(50, usage.sequence * 2)),
    ));
  }
  final results = <String, List<AetherCommandItem>>{};
  for (final group in groups.entries) {
    if (group.value.isEmpty) continue;
    group.value.sort(
      (a, b) => a.$2 == b.$2 ? a.$1.compareTo(b.$1) : b.$2.compareTo(a.$2),
    );
    results[group.key] = [for (final entry in group.value) items[entry.$1]];
  }
  return results;
}

class _CountingCommandModel extends AetherCommandModel {
  _CountingCommandModel(super.commands);

  int searchCalls = 0;

  @override
  Map<String, List<AetherCommandItem>> search([String query = '']) {
    searchCalls++;
    return super.search(query);
  }
}

Finder _commandRowFinder() =>
    find.byWidgetPredicate((w) => w.runtimeType.toString() == '_CommandRow');

void main() {
  test('AetherCommandModel.search matches baseline ordering, groups, and usage tie-breaks across ASCII, camelCase, boundary, and non-ASCII inputs', () {
    final items = <AetherCommandItem>[
      AetherCommandItem(
        'UnmatchedFirstInAlpha',
        group: 'Alpha',
        onPressed: () {},
      ),
      AetherCommandItem(
        'openRecentFile',
        group: 'Beta',
        subtitle: 'Reopen previous workspace document',
        keywords: 'history file',
        onPressed: () {},
      ),
      AetherCommandItem(
        'file/open_project:now-please.txt',
        group: 'Alpha',
        subtitle: r'path\to\project_root',
        keywords: 'open file',
        onPressed: () {},
      ),
      AetherCommandItem(
        'FindLineNumber',
        group: 'Go',
        subtitle: 'Jump to line in editor',
        keywords: 'line goto',
        onPressed: () {},
      ),
      AetherCommandItem(
        'find_line_number',
        group: 'Go',
        subtitle: 'Snake case variant',
        keywords: 'line',
        onPressed: () {},
      ),
      AetherCommandItem(
        '跨项目全局搜索',
        group: '检索',
        subtitle: '在所有项目和画布中查找节点内容',
        keywords: 'search 节点',
        onPressed: () {},
      ),
      AetherCommandItem(
        '导出整库备份 (.zip)',
        group: '整库备份与历史',
        subtitle: '包含回收站项目和节点对话',
        keywords: 'backup zip 导出',
        onPressed: () {},
      ),
      AetherCommandItem(
        'Café\u3000Éclair',
        group: 'NonAscii',
        subtitle: 'caféLatte überArchiv',
        keywords: 'éÉclair dessert',
        onPressed: () {},
      ),
      AetherCommandItem(
        'caféLatte',
        group: 'NonAscii',
        subtitle: 'Coffee drink',
        keywords: 'latte',
        onPressed: () {},
      ),
      AetherCommandItem(
        'TieBreak A',
        group: '',
        keywords: 'same',
        onPressed: () {},
      ),
      AetherCommandItem(
        'TieBreak B',
        group: '',
        keywords: 'same',
        onPressed: () {},
      ),
      AetherCommandItem(
        'axab',
        group: 'Edge',
        subtitle: 'contiguous substring after greedy gap',
        onPressed: () {},
      ),
    ];

    final model = AetherCommandModel(items);
    final usage = <AetherCommandItem, ({int count, int sequence})>{};
    var seq = 0;

    void exec(AetherCommandItem item) {
      model.execute(item);
      usage[item] = (count: (usage[item]?.count ?? 0) + 1, sequence: ++seq);
    }

    const queries = [
      '',
      '   ',
      'file',
      'orf',
      'fln',
      'open',
      'fop',
      '节点',
      '备份',
      'zip',
      'café',
      'cl',
      'é',
      'same',
      'ab',
      'alpha',
      'nonexistent_query_xyz',
    ];

    void verifyAllQueries() {
      for (final q in queries) {
        final actual = model.search(q);
        final expected = _baselineSearch(items, usage, q);
        expect(
          actual.keys.toList(),
          expected.keys.toList(),
          reason: 'Group key order mismatch for query "$q"',
        );
        for (final key in expected.keys) {
          expect(
            actual[key],
            expected[key],
            reason: 'Item order mismatch in group "$key" for query "$q"',
          );
        }
      }
    }

    verifyAllQueries();

    // Apply usage boosts and verify tie-breaks and recency still match.
    exec(items[10]); // TieBreak B
    exec(items[4]); // find_line_number
    exec(items[4]); // find_line_number again
    exec(items[7]); // Café Éclair
    verifyAllQueries();
  });

  testWidgets(
    'command palette virtualizes 1,200 items to fewer than 30 mounted _CommandRow widgets and updates while scrolling',
    (t) async {
      final controller = AetherOverlayController();
      final model = AetherCommandModel([
        for (var i = 0; i < 1200; i++)
          AetherCommandItem(
            'Command Node $i',
            group: i < 10 ? 'Pinned' : 'Project Nodes',
            subtitle: 'Subtitle for node $i',
            onPressed: () {},
          ),
      ]);

      await t.pumpWidget(
        _wrapApp(
          AetherCommandPalette(
            model: model,
            controller: controller,
            child: const Text('Workbench'),
          ),
        ),
      );
      controller.open();
      await t.pumpAndSettle();

      final initialRows = t.widgetList(_commandRowFinder()).length;
      expect(initialRows, greaterThan(0));
      expect(initialRows, lessThan(30));
      expect(find.text('Command Node 0'), findsOneWidget);
      expect(find.text('Command Node 600'), findsNothing);

      final scrollView = t.widget<SingleChildScrollView>(
        find.byType(SingleChildScrollView),
      );
      final scrollCtrl = scrollView.controller!;

      // Scroll to middle (~item 600).
      scrollCtrl.jumpTo(600 * 52.0);
      await t.pump();

      final midRows = t.widgetList(_commandRowFinder()).length;
      expect(midRows, greaterThan(0));
      expect(midRows, lessThan(30));
      expect(find.text('Command Node 0'), findsNothing);
      expect(find.text('Command Node 600'), findsOneWidget);

      // Scroll to bottom.
      scrollCtrl.jumpTo(scrollCtrl.position.maxScrollExtent);
      await t.pump();

      final bottomRows = t.widgetList(_commandRowFinder()).length;
      expect(bottomRows, greaterThan(0));
      expect(bottomRows, lessThan(30));
      expect(find.text('Command Node 1199'), findsOneWidget);
    },
  );

  testWidgets(
    'keyboard navigation (arrows, PageUp, PageDown, Home, End) updates selection and scroll without calling search',
    (t) async {
      final controller = AetherOverlayController();
      var executed = -1;
      final model = _CountingCommandModel([
        for (var i = 0; i < 100; i++)
          AetherCommandItem(
            'Cmd $i',
            group: 'Commands',
            onPressed: () => executed = i,
          ),
      ]);

      await t.pumpWidget(
        _wrapApp(
          AetherCommandPalette(
            model: model,
            controller: controller,
            child: const Text('Workbench'),
          ),
        ),
      );
      controller.open();
      await t.pumpAndSettle();

      final callsAfterOpen = model.searchCalls;
      expect(callsAfterOpen, 1);

      final scrollCtrl = t
          .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
          .controller!;
      expect(scrollCtrl.offset, 0);

      // ArrowDown -> index 1
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pump();
      expect(model.searchCalls, callsAfterOpen);

      // ArrowUp -> index 0, then ArrowUp -> wraps to index 99 and scrolls down
      await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await t.pump();
      expect(scrollCtrl.offset, greaterThan(0));
      expect(find.text('Cmd 99'), findsOneWidget);
      expect(model.searchCalls, callsAfterOpen);

      // Home -> index 0, scrolls back to first row (below 28px group header)
      await t.sendKeyEvent(LogicalKeyboardKey.home);
      await t.pump();
      expect(scrollCtrl.offset, 28.0);
      expect(find.text('Cmd 0'), findsOneWidget);
      expect(model.searchCalls, callsAfterOpen);

      // PageDown twice -> index 10 (scrolls down)
      await t.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await t.pump();
      expect(scrollCtrl.offset, greaterThan(0));
      expect(model.searchCalls, callsAfterOpen);

      // PageUp -> index 5
      await t.sendKeyEvent(LogicalKeyboardKey.pageUp);
      await t.pump();
      expect(model.searchCalls, callsAfterOpen);

      // End -> index 99
      await t.sendKeyEvent(LogicalKeyboardKey.end);
      await t.pump();
      expect(scrollCtrl.offset, greaterThan(0));
      expect(model.searchCalls, callsAfterOpen);

      // Enter executes index 99
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(executed, 99);
    },
  );

  testWidgets(
    'mouse hover highlights correct row after scrolling, hides on selected row, and clears on empty space or exit',
    (t) async {
      final controller = AetherOverlayController();
      final model = AetherCommandModel([
        for (var i = 0; i < 5; i++)
          AetherCommandItem('Alpha $i', group: 'Group A', onPressed: () {}),
        for (var i = 0; i < 150; i++)
          AetherCommandItem('Beta $i', group: 'Group B', onPressed: () {}),
      ]);

      await t.pumpWidget(
        _wrapApp(
          AetherCommandPalette(
            model: model,
            controller: controller,
            child: const Text('Workbench'),
          ),
        ),
      );
      controller.open();
      await t.pumpAndSettle();

      final hoverCtrl = t
          .widget<AetherHoverIndicatorLayer>(
            find.byType(AetherHoverIndicatorLayer),
          )
          .controller;
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(1, 1));

      // Hovering selected row 0 hides hover indicator.
      await mouse.moveTo(t.getCenter(find.text('Alpha 0')));
      await t.pumpAndSettle();
      expect(hoverCtrl.opacity, lessThan(0.05));

      // Hovering non-selected row 1 shows hover indicator on index 1.
      await mouse.moveTo(t.getCenter(find.text('Alpha 1')));
      await t.pumpAndSettle();
      expect(hoverCtrl.hoveredIndex, 1);
      expect(hoverCtrl.opacity, greaterThan(0.95));

      // Hovering group header empty space clears hover indicator.
      await mouse.moveTo(t.getCenter(find.text('Group A')));
      await t.pumpAndSettle();
      expect(hoverCtrl.opacity, lessThan(0.05));

      // Scroll down to Beta 50 (overall row index 55) and hover it.
      final scrollCtrl = t
          .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
          .controller!;
      scrollCtrl.jumpTo(55 * 52.0);
      await t.pump();

      expect(find.text('Beta 50'), findsOneWidget);
      await mouse.moveTo(t.getCenter(find.text('Beta 50')));
      await t.pumpAndSettle();
      expect(hoverCtrl.hoveredIndex, 55);
      expect(hoverCtrl.opacity, greaterThan(0.95));

      // Pointer exit clears hover.
      await mouse.moveTo(const Offset(5, 5));
      await t.pumpAndSettle();
      expect(hoverCtrl.opacity, lessThan(0.05));

      await mouse.removePointer();
    },
  );

  testWidgets(
    '_CommandRow press animation runs on pointer down/up and respects reduceMotion',
    (t) async {
      double pressValue() {
        final rowFinder = _commandRowFinder().first;
        final paintFinder = find.descendant(
          of: rowFinder,
          matching: find.byWidgetPredicate(
            (w) =>
                w is CustomPaint &&
                w.foregroundPainter?.runtimeType.toString() ==
                    '_CommandPressPainter',
          ),
        );
        final painter = t.widget<CustomPaint>(paintFinder).foregroundPainter!;
        return ((painter as dynamic).progress as Animation<double>).value;
      }

      // 1. Standard motion: animates smoothly on down and up.
      final ctrl1 = AetherOverlayController();
      final model1 = AetherCommandModel([
        AetherCommandItem('Press Target', onPressed: () {}),
      ]);
      await t.pumpWidget(
        _wrapApp(
          AetherCommandPalette(
            model: model1,
            controller: ctrl1,
            child: const Text('Workbench'),
          ),
          reduceMotion: false,
        ),
      );
      ctrl1.open();
      await t.pumpAndSettle();

      final targetCenter = t.getCenter(find.text('Press Target'));
      final g1 = await t.startGesture(targetCenter);
      await t.pump();
      await t.pump(const Duration(milliseconds: 25));
      expect(pressValue(), inExclusiveRange(0.0, 1.0));
      await t.pump(const Duration(milliseconds: 60));
      expect(pressValue(), closeTo(1.0, 0.01));

      await g1.cancel();
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(pressValue(), inExclusiveRange(0.0, 1.0));
      await t.pump(const Duration(milliseconds: 120));
      expect(pressValue(), closeTo(0.0, 0.01));

      // 2. reduceMotion: snaps immediately to 1.0 on down and 0.0 on up/cancel.
      final ctrl2 = AetherOverlayController();
      final model2 = AetherCommandModel([
        AetherCommandItem('Press Target', onPressed: () {}),
      ]);
      await t.pumpWidget(
        _wrapApp(
          AetherCommandPalette(
            model: model2,
            controller: ctrl2,
            child: const Text('Workbench'),
          ),
          reduceMotion: true,
        ),
      );
      ctrl2.open();
      await t.pumpAndSettle();

      final targetCenter2 = t.getCenter(find.text('Press Target'));
      final g2 = await t.startGesture(targetCenter2);
      await t.pump();
      expect(pressValue(), 1.0);

      await g2.cancel();
      await t.pump();
      expect(pressValue(), 0.0);
    },
  );

  test('AetherCommandModel lazily defers search index construction until first non-empty search', () {
    final items = <AetherCommandItem>[
      for (var i = 0; i < 200; i++)
        AetherCommandItem(
          '节点命令 $i',
          group: i < 50 ? '核心节点' : '普通节点',
          subtitle: '副标题内容 $i',
          keywords: 'node 节点 keyword$i',
          onPressed: () {},
        ),
    ];

    final model = AetherCommandModel(items);
    expect(model.debugHasSearchIndex, isFalse);

    // Empty and whitespace-only queries do not build the pre-normalized index.
    final emptyResult = model.search('');
    expect(model.debugHasSearchIndex, isFalse);
    expect(emptyResult.keys.toList(), ['核心节点', '普通节点']);
    expect(emptyResult['核心节点']!.length, 50);
    expect(emptyResult['普通节点']!.length, 150);

    final blankResult = model.search('   ');
    expect(model.debugHasSearchIndex, isFalse);
    expect(blankResult['核心节点']!.first, items.first);

    // Executing an item before indexing updates usage ordering for empty search
    // without eagerly building the search index.
    model.execute(items[10]);
    final boostedEmpty = model.search('');
    expect(model.debugHasSearchIndex, isFalse);
    expect(boostedEmpty['核心节点']!.first, items[10]);

    // First non-empty search lazily initializes the index and returns matches.
    final filtered = model.search('节点命令 199');
    expect(model.debugHasSearchIndex, isTrue);
    expect(filtered['普通节点'], [items[199]]);

    // Subsequent empty and non-empty searches reuse the built index.
    expect(model.search('')['核心节点']!.first, items[10]);
    expect(model.search('keyword42')['核心节点'], [items[42]]);
    expect(model.debugHasSearchIndex, isTrue);
  });

  testWidgets(
    'dynamically shrinking widget.model while scrolled down clamps scrollOffset and renders rows instead of blank',
    (t) async {
      final controller = AetherOverlayController();
      final largeModel = _CountingCommandModel([
        for (var i = 0; i < 120; i++)
          AetherCommandItem('Large $i', group: 'All', onPressed: () {}),
      ]);

      await t.pumpWidget(
        _wrapApp(
          AetherCommandPalette(
            model: largeModel,
            controller: controller,
            child: const Text('Workbench'),
          ),
        ),
      );
      controller.open();
      await t.pumpAndSettle();
      expect(largeModel.searchCalls, 1);

      // Scroll all the way to the bottom (~6000px).
      final scrollCtrl = t
          .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
          .controller!;
      scrollCtrl.jumpTo(scrollCtrl.position.maxScrollExtent);
      await t.pump();
      expect(scrollCtrl.offset, greaterThan(3000));
      expect(find.text('Large 119'), findsOneWidget);

      // Case 1: Shrink to a model shorter than the viewport (_totalHeight < viewportHeight).
      final tinyModel = _CountingCommandModel([
        for (var i = 0; i < 3; i++)
          AetherCommandItem('Tiny $i', group: 'Small', onPressed: () {}),
      ]);
      await t.pumpWidget(
        _wrapApp(
          AetherCommandPalette(
            model: tinyModel,
            controller: controller,
            child: const Text('Workbench'),
          ),
        ),
      );
      await t.pump();

      expect(tinyModel.searchCalls, 1);
      expect(t.widgetList(_commandRowFinder()).length, 3);
      expect(find.text('Tiny 0'), findsOneWidget);
      expect(find.text('Tiny 1'), findsOneWidget);
      expect(find.text('Tiny 2'), findsOneWidget);

      // Case 2: Grow back, scroll to bottom, then shrink to a medium model
      // whose _totalHeight > viewportHeight but < previous scroll.offset.
      await t.pumpWidget(
        _wrapApp(
          AetherCommandPalette(
            model: largeModel,
            controller: controller,
            child: const Text('Workbench'),
          ),
        ),
      );
      await t.pump();
      scrollCtrl.jumpTo(scrollCtrl.position.maxScrollExtent);
      await t.pump();
      expect(scrollCtrl.offset, greaterThan(3000));

      final mediumModel = _CountingCommandModel([
        for (var i = 0; i < 15; i++)
          AetherCommandItem('Medium $i', group: 'Mid', onPressed: () {}),
      ]);
      await t.pumpWidget(
        _wrapApp(
          AetherCommandPalette(
            model: mediumModel,
            controller: controller,
            child: const Text('Workbench'),
          ),
        ),
      );
      await t.pump();

      expect(mediumModel.searchCalls, 1);
      expect(t.widgetList(_commandRowFinder()).length, greaterThan(0));
      expect(find.text('Medium 14'), findsOneWidget);
    },
  );

  testWidgets(
    'dynamic cache invalidates when model.execute() increments usage sequence',
    (t) async {
      final controller = AetherOverlayController();
      final items = [
        AetherCommandItem('First', group: 'Actions', onPressed: () {}),
        AetherCommandItem('Second', group: 'Actions', onPressed: () {}),
      ];
      final model = _CountingCommandModel(items);

      await t.pumpWidget(
        _wrapApp(
          AetherCommandPalette(
            model: model,
            controller: controller,
            child: const Text('Workbench'),
          ),
        ),
      );
      controller.open();
      await t.pumpAndSettle();
      expect(model.searchCalls, 1);

      // Execute Second -> increments _sequence and closes palette.
      model.execute(items[1]);
      // Re-pump while still open: cache must invalidate and re-sort Second first.
      await t.pumpWidget(
        _wrapApp(
          AetherCommandPalette(
            model: model,
            controller: controller,
            child: const Text('Workbench'),
          ),
        ),
      );
      await t.pump();

      expect(model.searchCalls, 2);
      final firstPos = t.getTopLeft(find.text('First')).dy;
      final secondPos = t.getTopLeft(find.text('Second')).dy;
      expect(secondPos, lessThan(firstPos));
    },
  );
}
