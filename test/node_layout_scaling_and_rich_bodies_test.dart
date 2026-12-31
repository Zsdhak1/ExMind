import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/canvas/functional_node_bodies.dart';
import 'package:exmind/canvas/markdown_node_content.dart';
import 'package:exmind/canvas/math_formula_widget.dart';
import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/canvas/node_card.dart';
import 'package:exmind/canvas/tree_layout_engine.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _MemStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> _projects = <String, MindMapProject>{};

  @override
  Future<String> getStorageDescription() async => '内存测试';

  @override
  Future<ProjectIndex> loadIndex() async => _index;

  @override
  Future<void> saveIndex(ProjectIndex index) async {
    _index = index;
  }

  @override
  Future<MindMapProject?> loadProject(String projectId) async =>
      _projects[projectId];

  @override
  Future<void> saveProject(MindMapProject project) async {
    _projects[project.id] = project;
  }

  @override
  Future<void> deleteProject(String projectId) async {
    _projects.remove(projectId);
  }

  @override
  Future<NodeChatHistory?> loadNodeChat(String nodeId) async => null;

  @override
  Future<void> saveNodeChat(NodeChatHistory history) async {}

  @override
  Future<void> deleteNodeChat(String chatKey) async {}

  @override
  Future<void> deleteProjectChats(
    String projectId,
    Iterable<String> nodeIds,
  ) async {}
}

Future<MindMapController> _createController(
  MindMapProject project,
  void Function(void Function()) addTearDown,
) async {
  final storage = _MemStorage();
  await storage.saveProject(project);
  await storage.saveIndex(
    ProjectIndex(
      lastActiveProjectId: project.id,
      projects: <ProjectSummary>[
        ProjectSummary(
          id: project.id,
          name: project.name,
          updatedAt: project.updatedAt,
          nodeCount: project.nodes.length,
        ),
      ],
    ),
  );
  final controller = MindMapController(
    storage: storage,
    persistAppearance: false,
    enableLocalBridge: false,
  );
  await controller.initialize();
  addTearDown(controller.dispose);
  return controller;
}

Widget _buildCanvasApp({
  required MindMapController controller,
  required CanvasViewportController viewportController,
  required TextScaler textScaler,
}) {
  final theme = AetherThemeData(
    brightness: Brightness.light,
    reduceMotion: true,
  );
  return MaterialApp(
    theme: theme.toThemeData(),
    builder: (context, home) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: textScaler),
      child: AetherTheme(
        data: theme,
        child: AetherOverlayHost(child: home!),
      ),
    ),
    home: Scaffold(
      body: SizedBox.expand(
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) => MindMapCanvas(
            controller: controller,
            viewportController: viewportController,
            onEditNote: (_) {},
            onEditStyle: (_) {},
          ),
        ),
      ),
    ),
  );
}

void _expectRectInside(Rect inner, Rect outer, {String? reason}) {
  expect(inner.left, greaterThanOrEqualTo(outer.left - 1.0), reason: reason);
  expect(inner.right, lessThanOrEqualTo(outer.right + 1.0), reason: reason);
  expect(inner.top, greaterThanOrEqualTo(outer.top - 1.0), reason: reason);
  expect(inner.bottom, lessThanOrEqualTo(outer.bottom + 1.0), reason: reason);
}

MindNode _makeFiveBadgeTopic({
  required String id,
  required String parentId,
  required String title,
  NodeWidthTier? widthTier,
  double? fixedWidth,
  List<String> childrenIds = const <String>[],
}) {
  return MindNode(
    id: id,
    parentId: parentId,
    title: title,
    note: 'Important note',
    dueDate: '2026-12-31',
    attachments: const <AttachmentRef>[
      AttachmentRef(id: 'a1', name: 'Spec.pdf'),
      AttachmentRef(id: 'a2', name: 'Deck.pdf'),
    ],
    customProps: const <String, String>{
      'owner': 'Alice',
      'priority': 'P0',
    },
    childrenIds: childrenIds,
    style: NodeStyle(
      widthTier: widthTier,
      fixedWidth: fixedWidth,
    ),
  );
}

void main() {
  group('Layout measurement parity with text scaling and rich node bodies', () {
    testWidgets(
      'short-title compact node with all five metadata badges widens cleanly with zero RenderFlex overflow',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1440, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final project = MindMapProject(
          id: 'proj_compact_5badges',
          name: 'Compact 5 Badges',
          rootNodeId: 'root',
          nodes: <String, MindNode>{
            'root': MindNode(
              id: 'root',
              title: 'Root',
              childrenIds: const <String>['compact_node'],
            ),
            'compact_node': _makeFiveBadgeTopic(
              id: 'compact_node',
              parentId: 'root',
              title: 'Hi',
              widthTier: NodeWidthTier.compact,
              childrenIds: const <String>['task_1', 'task_2'],
            ),
            'task_1': MindNode(
              id: 'task_1',
              parentId: 'compact_node',
              title: 'Done task',
              isTask: true,
              isDone: true,
            ),
            'task_2': MindNode(
              id: 'task_2',
              parentId: 'compact_node',
              title: 'Open task',
              isTask: true,
            ),
          },
        );

        final controller = await _createController(project, addTearDown);
        final viewport = CanvasViewportController();
        await tester.pumpWidget(
          _buildCanvasApp(
            controller: controller,
            viewportController: viewport,
            textScaler: TextScaler.noScaling,
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);

        final nodeFinder = find.byKey(const ValueKey('node_compact_node'));
        expect(nodeFinder, findsOneWidget);
        final cardRect = tester.getRect(nodeFinder);
        // Auto-sized compact node must widen past 128px to fit all 5 badges on one row.
        expect(cardRect.width, greaterThan(180.0));
        expect(
          find.descendant(of: nodeFinder, matching: find.byType(Wrap)),
          findsNothing,
          reason: 'Auto-sized 1.0x node should render single-row Row without Wrap',
        );

        final progressFinder = find.descendant(
          of: nodeFinder,
          matching: find.text('1/2'),
        );
        final dueFinder = find.descendant(
          of: nodeFinder,
          matching: find.text('12-31'),
        );
        expect(progressFinder, findsOneWidget);
        expect(dueFinder, findsOneWidget);
        _expectRectInside(tester.getRect(progressFinder), cardRect);
        _expectRectInside(tester.getRect(dueFinder), cardRect);
        expect(
          (tester.getCenter(progressFinder).dy - tester.getCenter(dueFinder).dy)
              .abs(),
          lessThan(4.0),
          reason: 'All five metadata badges should remain on one row',
        );
      },
    );

    testWidgets(
      'fixedWidth 128 node with all five metadata badges wraps cleanly onto multiple lines without overflow or clipping',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1440, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final project = MindMapProject(
          id: 'proj_fixed_128_5badges',
          name: 'Fixed 128 Badges',
          rootNodeId: 'root',
          nodes: <String, MindNode>{
            'root': MindNode(
              id: 'root',
              title: 'Root',
              childrenIds: const <String>['fixed_node'],
            ),
            'fixed_node': _makeFiveBadgeTopic(
              id: 'fixed_node',
              parentId: 'root',
              title: 'Hi',
              fixedWidth: 128.0,
              childrenIds: const <String>['t1', 't2'],
            ),
            't1': MindNode(
              id: 't1',
              parentId: 'fixed_node',
              title: 'T1',
              isTask: true,
              isDone: true,
            ),
            't2': MindNode(
              id: 't2',
              parentId: 'fixed_node',
              title: 'T2',
              isTask: true,
            ),
          },
        );

        final controller = await _createController(project, addTearDown);
        final viewport = CanvasViewportController();
        await tester.pumpWidget(
          _buildCanvasApp(
            controller: controller,
            viewportController: viewport,
            textScaler: TextScaler.noScaling,
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);

        final nodeFinder = find.byKey(const ValueKey('node_fixed_node'));
        expect(nodeFinder, findsOneWidget);
        final positioned = tester.widget<Positioned>(nodeFinder);
        expect(positioned.width, closeTo(128.0, 0.5));
        final cardRect = tester.getRect(nodeFinder);
        expect(
          find.descendant(of: nodeFinder, matching: find.byType(Wrap)),
          findsOneWidget,
        );

        final progressRect = tester.getRect(
          find.descendant(of: nodeFinder, matching: find.text('1/2')),
        );
        final dueRect = tester.getRect(
          find.descendant(of: nodeFinder, matching: find.text('12-31')),
        );
        _expectRectInside(progressRect, cardRect, reason: 'progress inside card');
        _expectRectInside(dueRect, cardRect, reason: 'due date inside card');
        expect(
          dueRect.top,
          greaterThan(progressRect.top + 8.0),
          reason: 'due date badge should wrap onto a subsequent line',
        );
      },
    );

    testWidgets(
      'topic, checklist, metric, code, and callout nodes scale cleanly across 1.0x, 1.25x, 1.5x, and 2.0x without overflow or clipping',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1800, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final project = MindMapProject(
          id: 'proj_all_rich_scales',
          name: 'Rich Scales',
          rootNodeId: 'root',
          nodes: <String, MindNode>{
            'root': MindNode(
              id: 'root',
              title: 'Root Plan',
              childrenIds: const <String>[
                'topic_n',
                'chk_n',
                'metric_n',
                'code_n',
                'callout_n',
              ],
            ),
            'topic_n': MindNode(
              id: 'topic_n',
              parentId: 'root',
              title: 'Scaled Topic Title With Multiple Words',
              note: 'Inline note content for scaling check',
              isNoteExpanded: true,
              dueDate: '2026-12-31',
            ),
            'chk_n': MindNode(
              id: 'chk_n',
              parentId: 'root',
              title: 'Release Checklist',
              kind: NodeKind.checklist,
              payload: NodePayload(
                checklistItems: List<NodeChecklistItem>.generate(
                  8,
                  (i) => NodeChecklistItem(
                    id: 'item_${i + 1}',
                    text: 'Checklist step ${i + 1}',
                    isDone: i < 2,
                  ),
                ),
              ),
            ),
            'metric_n': MindNode(
              id: 'metric_n',
              parentId: 'root',
              title: 'Latency Budget',
              kind: NodeKind.metric,
              payload: NodePayload(
                metricValue: '98.5',
                metricUnit: 'milliseconds_per_request_p99_val',
                metricTarget: 'target_under_100ms_global_slo_ok',
                metricProgress: 0.78,
              ),
            ),
            'code_n': MindNode(
              id: 'code_n',
              parentId: 'root',
              title: 'Layout Snippet',
              kind: NodeKind.code,
              payload: NodePayload(
                codeLanguage: 'dart',
                codeContent: List<String>.generate(
                  8,
                  (i) =>
                      'final line$i = computeVeryLongExpressionForHorizontalScrollVerification($i);',
                ).join('\n'),
              ),
            ),
            'callout_n': MindNode(
              id: 'callout_n',
              parentId: 'root',
              title: 'Architecture Decision',
              kind: NodeKind.callout,
              note:
                  'Line one of the callout decision note.\n\nLine two explains why single-source measurement prevents clipping.',
              isNoteExpanded: true,
              payload: NodePayload(calloutTone: 'decision'),
            ),
          },
        );

        final controller = await _createController(project, addTearDown);
        final viewport = CanvasViewportController();
        final heightsByScale = <double, Map<String, double>>{};

        for (final scale in const <double>[1.0, 1.25, 1.5, 2.0]) {
          await tester.pumpWidget(
            _buildCanvasApp(
              controller: controller,
              viewportController: viewport,
              textScaler: TextScaler.linear(scale),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            tester.takeException(),
            isNull,
            reason: 'Expected zero errors at text scale $scale',
          );

          final scaleHeights = <String, double>{};
          for (final id in const <String>[
            'topic_n',
            'chk_n',
            'metric_n',
            'code_n',
            'callout_n',
          ]) {
            final rect = tester.getRect(find.byKey(ValueKey('node_$id')));
            scaleHeights[id] = rect.height;
          }
          heightsByScale[scale] = scaleHeights;

          // Verify checklist shows all 6 items + overflow footer inside card bounds.
          final chkFinder = find.byKey(const ValueKey('node_chk_n'));
          final chkRect = tester.getRect(chkFinder);
          for (var i = 1; i <= 6; i++) {
            final itemFinder = find.byKey(ValueKey('chk_chk_n_item_$i'));
            expect(itemFinder, findsOneWidget);
            _expectRectInside(
              tester.getRect(itemFinder),
              chkRect,
              reason: 'Checklist item $i clipped at scale $scale',
            );
          }
          final overflowFooter = find.descendant(
            of: chkFinder,
            matching: find.text('还有 2 项（点击编辑查看全部）'),
          );
          expect(overflowFooter, findsOneWidget);
          _expectRectInside(
            tester.getRect(overflowFooter),
            chkRect,
            reason: 'Checklist overflow footer clipped at scale $scale',
          );

          // Verify metric unit & target truncate cleanly inside card bounds.
          final metricFinder = find.byKey(const ValueKey('node_metric_n'));
          final metricRect = tester.getRect(metricFinder);
          final unitFinder = find.descendant(
            of: metricFinder,
            matching: find.text('milliseconds_per_request_p99_val'),
          );
          final targetFinder = find.descendant(
            of: metricFinder,
            matching: find.text('/ 目标 target_under_100ms_global_slo_ok'),
          );
          expect(unitFinder, findsOneWidget);
          expect(targetFinder, findsOneWidget);
          expect(tester.widget<Text>(unitFinder).overflow, TextOverflow.ellipsis);
          expect(tester.widget<Text>(unitFinder).maxLines, 1);
          expect(
            tester.widget<Text>(targetFinder).overflow,
            TextOverflow.ellipsis,
          );
          expect(tester.widget<Text>(targetFinder).maxLines, 1);
          _expectRectInside(tester.getRect(unitFinder), metricRect);
          _expectRectInside(tester.getRect(targetFinder), metricRect);

          // Verify CodeNodeBody uses horizontal SingleChildScrollView.
          final codeFinder = find.byKey(const ValueKey('node_code_n'));
          final codeScroll = find.descendant(
            of: codeFinder,
            matching: find.byWidgetPredicate(
              (w) =>
                  w is SingleChildScrollView &&
                  w.scrollDirection == Axis.horizontal,
            ),
          );
          expect(codeScroll, findsOneWidget);

          // Verify CalloutNodeBody displays note once and does not mount inline note container.
          final calloutFinder = find.byKey(const ValueKey('node_callout_n'));
          expect(
            find.byKey(const ValueKey('node_inline_note_callout_n')),
            findsNothing,
          );
          expect(
            find.descendant(
              of: calloutFinder,
              matching: find.byType(MarkdownNodeContent),
            ),
            findsOneWidget,
          );
        }

        // Verify layout heights strictly grow with TextScaler (cache invalidation works).
        for (final id in const <String>[
          'topic_n',
          'chk_n',
          'metric_n',
          'code_n',
          'callout_n',
        ]) {
          expect(
            heightsByScale[2.0]![id]!,
            greaterThan(heightsByScale[1.0]![id]!),
            reason: 'Node $id should expand vertically at 2.0x text scale',
          );
          expect(
            heightsByScale[1.5]![id]!,
            greaterThan(heightsByScale[1.0]![id]!),
            reason: 'Node $id should expand vertically at 1.5x text scale',
          );
        }
      },
    );

    testWidgets(
      'expanded callout with canvasStyle.showAllNotes renders note exactly once and sizes dynamically',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1440, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        const engine = TreeLayoutEngine();
        final shortCallout = MindNode(
          id: 'c1',
          parentId: 'root',
          title: 'Callout',
          kind: NodeKind.callout,
          note: 'Short note',
          isNoteExpanded: true,
        );
        final mediumCallout = shortCallout.copyWith(
          note:
              'Paragraph one with enough details to wrap across multiple lines.\n\nParagraph two adds more rationale for this decision.',
        );
        final hugeCallout = shortCallout.copyWith(
          note: List<String>.generate(
            40,
            (i) => 'Line $i of a very long callout explanation.',
          ).join('\n'),
        );

        final shortSize = engine.computeNodeSize(
          shortCallout,
          TaskProgress.empty,
          isRoot: false,
          canvasStyle: const CanvasStyle(showAllNotes: true),
        );
        final mediumSize = engine.computeNodeSize(
          mediumCallout,
          TaskProgress.empty,
          isRoot: false,
          canvasStyle: const CanvasStyle(showAllNotes: true),
        );
        final hugeSize = engine.computeNodeSize(
          hugeCallout,
          TaskProgress.empty,
          isRoot: false,
          canvasStyle: const CanvasStyle(showAllNotes: true),
        );

        expect(mediumSize.height, greaterThan(shortSize.height));
        expect(hugeSize.height, greaterThan(mediumSize.height));
        // Capped at scrollable ceiling (kNodeInlineNoteMaxHeight + chrome).
        expect(hugeSize.height, lessThan(400.0));

        final project = MindMapProject(
          id: 'proj_callout_show_all',
          name: 'Callout ShowAllNotes',
          rootNodeId: 'root',
          canvasStyle: const CanvasStyle(showAllNotes: true),
          nodes: <String, MindNode>{
            'root': MindNode(
              id: 'root',
              title: 'Root',
              childrenIds: const <String>['c1'],
            ),
            'c1': mediumCallout,
          },
        );
        final controller = await _createController(project, addTearDown);
        final viewport = CanvasViewportController();
        await tester.pumpWidget(
          _buildCanvasApp(
            controller: controller,
            viewportController: viewport,
            textScaler: TextScaler.noScaling,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('node_inline_note_c1')),
          findsNothing,
          reason: 'Expanded callout must not mount duplicate inline note box',
        );
        final calloutFinder = find.byKey(const ValueKey('node_c1'));
        expect(
          find.descendant(
            of: calloutFinder,
            matching: find.byType(CalloutNodeBody),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: calloutFinder,
            matching: find.byType(MarkdownNodeContent),
          ),
          findsOneWidget,
        );
        // Verify exact measurement parity between computeNodeSize and rendered NodeCard.
        final renderedCard = tester.getSize(
          find.descendant(of: calloutFinder, matching: find.byType(NodeCard)),
        );
        expect(renderedCard.width, closeTo(mediumSize.width, 0.5));
        expect(renderedCard.height, closeTo(mediumSize.height, 0.5));
      },
    );

    test(
      'measureNodeMarkdown aligns codeBlock with horizontal scroll without soft-wrap height inflation',
      () {
        const shortCode = '```dart\nfinal x = 1;\n```';
        const longCode =
            '```dart\nfinal veryLongIdentifierNameThatExceedsTheMaxTextWidthByALot = someFunctionCall(1, 2, 3, 4, 5, 6);\n```';

        final shortMeasured = measureNodeMarkdown(
          shortCode,
          maxTextWidth: 160.0,
          baseFontSize: 13.5,
          baseWeight: FontWeight.w500,
        );
        final longMeasured = measureNodeMarkdown(
          longCode,
          maxTextWidth: 160.0,
          baseFontSize: 13.5,
          baseWeight: FontWeight.w500,
        );

        expect(longMeasured.width, lessThanOrEqualTo(160.0));
        expect(
          longMeasured.height,
          closeTo(shortMeasured.height, 0.5),
          reason:
              'Single-line code block scrolls horizontally and must not inflate height via soft-wrapping',
        );

        final scaledMeasured = measureNodeMarkdown(
          shortCode,
          maxTextWidth: 160.0,
          baseFontSize: 13.5,
          baseWeight: FontWeight.w500,
          textScaler: const TextScaler.linear(2.0),
        );
        expect(scaledMeasured.height, greaterThan(shortMeasured.height));
      },
    );

    testWidgets(
      'LaTeX inline and block math formulas scale measurement and render without overflow at 2.0x text scale',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1600, 1000));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        const baseStyle = TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500);
        const formula = r'\frac{a^2 + b^2}{\sqrt{c}}';
        final sz1x = measureMathFormula(
          formula,
          baseStyle: baseStyle,
          displayMode: false,
          textScaler: TextScaler.noScaling,
        );
        final sz2x = measureMathFormula(
          formula,
          baseStyle: baseStyle,
          displayMode: false,
          textScaler: const TextScaler.linear(2.0),
        );
        expect(sz2x.width, greaterThan(sz1x.width * 1.4));
        expect(sz2x.height, greaterThan(sz1x.height * 1.4));

        const mdInline = r'Energy $E = \frac{mc^2}{\sqrt{1 - v^2/c^2}}$ ok';
        const mdBlock =
            r'$$' '\n' r'\sum_{i=1}^{n} \frac{x_i^2}{n}' '\n' r'$$';
        final inline1x = measureNodeMarkdown(
          mdInline,
          maxTextWidth: 280.0,
          baseFontSize: 13.5,
          baseWeight: FontWeight.w500,
        );
        final inline2x = measureNodeMarkdown(
          mdInline,
          maxTextWidth: 280.0,
          baseFontSize: 13.5,
          baseWeight: FontWeight.w500,
          textScaler: const TextScaler.linear(2.0),
        );
        expect(inline2x.height, greaterThan(inline1x.height));

        final block1x = measureNodeMarkdown(
          mdBlock,
          maxTextWidth: 280.0,
          baseFontSize: 13.5,
          baseWeight: FontWeight.w500,
        );
        final block2x = measureNodeMarkdown(
          mdBlock,
          maxTextWidth: 280.0,
          baseFontSize: 13.5,
          baseWeight: FontWeight.w500,
          textScaler: const TextScaler.linear(2.0),
        );
        expect(block2x.height, greaterThan(block1x.height));

        final project = MindMapProject(
          id: 'proj_math_scale',
          name: 'Math Scale',
          rootNodeId: 'root',
          nodes: <String, MindNode>{
            'root': MindNode(
              id: 'root',
              title: 'Root',
              childrenIds: const <String>['math_inline', 'math_block'],
            ),
            'math_inline': MindNode(
              id: 'math_inline',
              parentId: 'root',
              title: mdInline,
            ),
            'math_block': MindNode(
              id: 'math_block',
              parentId: 'root',
              title: mdBlock,
            ),
          },
        );

        final controller = await _createController(project, addTearDown);
        final viewport = CanvasViewportController();
        await tester.pumpWidget(
          _buildCanvasApp(
            controller: controller,
            viewportController: viewport,
            textScaler: const TextScaler.linear(2.0),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        for (final id in const <String>['math_inline', 'math_block']) {
          final nodeFinder = find.byKey(ValueKey('node_$id'));
          final nodeRect = tester.getRect(nodeFinder);
          final mathFinder = find.descendant(
            of: nodeFinder,
            matching: find.byType(MathFormulaWidget),
          );
          expect(mathFinder, findsOneWidget);
          _expectRectInside(
            tester.getRect(mathFinder),
            nodeRect,
            reason: 'MathFormulaWidget in $id should stay inside card bounds at 2.0x',
          );
        }
      },
    );

    testWidgets(
      'ellipse banded cards auto-widen for footer badges and wrap without 32px clipping on narrow fixedWidth',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1800, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final project = MindMapProject(
          id: 'proj_ellipse_footer',
          name: 'Ellipse Footer',
          rootNodeId: 'root',
          nodes: <String, MindNode>{
            'root': MindNode(
              id: 'root',
              title: 'Root',
              childrenIds: const <String>[
                'ellipse_plain',
                'ellipse_auto',
                'ellipse_fixed',
              ],
            ),
            'ellipse_plain': MindNode(
              id: 'ellipse_plain',
              parentId: 'root',
              title: 'Hi',
              note: 'Short ellipse note.',
              isNoteExpanded: true,
              style: const NodeStyle(shape: NodeShape.ellipse),
            ),
            'ellipse_auto': MindNode(
              id: 'ellipse_auto',
              parentId: 'root',
              title: 'Hi',
              note: 'Short ellipse note.',
              isNoteExpanded: true,
              dueDate: '2026-12-31',
              attachments: const <AttachmentRef>[
                AttachmentRef(id: 'a1', name: 'spec.pdf'),
              ],
              customProps: const <String, String>{'owner': 'alice'},
              style: const NodeStyle(shape: NodeShape.ellipse),
              childrenIds: const <String>['ea_t1', 'ea_t2'],
            ),
            'ea_t1': MindNode(
              id: 'ea_t1',
              parentId: 'ellipse_auto',
              title: 'T1',
              isTask: true,
              isDone: true,
            ),
            'ea_t2': MindNode(
              id: 'ea_t2',
              parentId: 'ellipse_auto',
              title: 'T2',
              isTask: true,
            ),
            'ellipse_fixed': MindNode(
              id: 'ellipse_fixed',
              parentId: 'root',
              title: 'Narrow Ellipse',
              note: 'Note inside narrow fixed-width ellipse.',
              isNoteExpanded: true,
              dueDate: '2026-12-31',
              attachments: const <AttachmentRef>[
                AttachmentRef(id: 'a2', name: 'spec2.pdf'),
              ],
              customProps: const <String, String>{'owner': 'bob'},
              style: const NodeStyle(
                shape: NodeShape.ellipse,
                fixedWidth: 220.0,
              ),
              childrenIds: const <String>['ef_t1', 'ef_t2'],
            ),
            'ef_t1': MindNode(
              id: 'ef_t1',
              parentId: 'ellipse_fixed',
              title: 'T1',
              isTask: true,
              isDone: true,
            ),
            'ef_t2': MindNode(
              id: 'ef_t2',
              parentId: 'ellipse_fixed',
              title: 'T2',
              isTask: true,
            ),
          },
        );

        const engine = TreeLayoutEngine();
        final layout15x = engine.compute(
          project,
          textScaler: const TextScaler.linear(1.5),
        );
        expect(
          layout15x.nodeRects['ellipse_auto']!.width,
          greaterThan(layout15x.nodeRects['ellipse_plain']!.width),
          reason: 'Auto-sized ellipse should widen to fit all 5 footer badges',
        );
        expect(
          layout15x.wrappedFooterNodeIds.contains('ellipse_auto'),
          isFalse,
        );
        expect(
          layout15x.wrappedFooterNodeIds.contains('ellipse_fixed'),
          isTrue,
          reason: 'Narrow fixedWidth ellipse should precompute wrapped footer',
        );

        final controller = await _createController(project, addTearDown);
        final viewport = CanvasViewportController();
        for (final scale in const <double>[1.0, 1.5]) {
          await tester.pumpWidget(
            _buildCanvasApp(
              controller: controller,
              viewportController: viewport,
              textScaler: TextScaler.linear(scale),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            tester.takeException(),
            isNull,
            reason: 'Expected zero overflow/clipping in ellipse cards at $scale',
          );

          final fixedFinder = find.byKey(const ValueKey('node_ellipse_fixed'));
          final fixedRect = tester.getRect(fixedFinder);
          final wrapFinder = find.descendant(
            of: fixedFinder,
            matching: find.byType(Wrap),
          );
          expect(
            wrapFinder,
            findsOneWidget,
            reason: 'ellipseFooterChild must receive useWrap: true on narrow ellipse',
          );
          final wrapRect = tester.getRect(wrapFinder);
          expect(
            wrapRect.height,
            greaterThan(32.0),
            reason: 'Wrapped/scaled ellipse footer must not be clipped to 32.0px',
          );
          _expectRectInside(
            wrapRect,
            fixedRect,
            reason: 'Wrapped ellipse footer must fit inside card bounds at $scale',
          );

          final autoFinder = find.byKey(const ValueKey('node_ellipse_auto'));
          final autoRect = tester.getRect(autoFinder);
          final autoDue = find.descendant(
            of: autoFinder,
            matching: find.text('12-31'),
          );
          expect(autoDue, findsOneWidget);
          _expectRectInside(
            tester.getRect(autoDue),
            autoRect,
            reason: 'Auto-widened ellipse footer badge must stay inside card at $scale',
          );
        }
      },
    );

    test(
      'TreeLayoutEngine caches measureFooterMeta at non-1.0x text scales',
      () {
        const progress = TaskProgress(total: 4, done: 2);
        final first = TreeLayoutEngine.measureFooterMeta(
          progress: progress,
          hasNote: true,
          attachmentCount: 2,
          customPropCount: 1,
          dueDate: '2026-12-31',
          textScaler: const TextScaler.linear(1.5),
        );
        final second = TreeLayoutEngine.measureFooterMeta(
          progress: progress,
          hasNote: true,
          attachmentCount: 2,
          customPropCount: 1,
          dueDate: '2026-12-31',
          textScaler: const TextScaler.linear(1.5),
        );
        expect(identical(first, second), isTrue);
      },
    );
  });
}
