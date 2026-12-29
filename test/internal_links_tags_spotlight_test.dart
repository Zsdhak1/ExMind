import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/canvas/markdown_node_content.dart';
import 'package:exmind/canvas/node_card.dart';
import 'package:exmind/canvas/tree_layout_engine.dart';
import 'package:exmind/models/internal_node_link.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/services/global_search_service.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/canvas_find_bar.dart';
import 'package:exmind/ui/inspector_details_tab.dart';
import 'package:exmind/ui/internal_link_navigator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _InMemoryRepo implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> projects = <String, MindMapProject>{};

  @override
  Future<void> deleteProject(String projectId) async =>
      projects.remove(projectId);

  @override
  Future<String> getStorageDescription() async => 'memory-test';

  @override
  Future<ProjectIndex> loadIndex() async => _index;

  @override
  Future<NodeChatHistory?> loadNodeChat(String nodeId) async => null;

  @override
  Future<MindMapProject?> loadProject(String projectId) async =>
      projects[projectId];

  @override
  Future<void> saveIndex(ProjectIndex index) async => _index = index;

  @override
  Future<void> saveNodeChat(NodeChatHistory history) async {}

  @override
  Future<void> deleteNodeChat(String chatKey) async {}

  @override
  Future<void> deleteProjectChats(
    String projectId,
    Iterable<String> nodeIds,
  ) async {}

  @override
  Future<void> saveProject(MindMapProject project) async =>
      projects[project.id] = project;
}

Widget _wrapWithAether(Widget child) {
  final aether = AppTheme.aetherData(brightness: Brightness.light);
  final material = AppTheme.enhanceMaterialTheme(aether.toThemeData());
  return MaterialApp(
    theme: material,
    home: AetherTheme(
      data: aether,
      child: AetherOverlayHost(
        child: Scaffold(body: child),
      ),
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('MindNode tags & priority serialization and undo/redo', () {
    test(
        'JSON round-trip preserves tags, priority, and customProps; legacy JSON stays compatible',
        () {
      final node = MindNode(
        id: 'n1',
        title: 'Sprint Plan',
        tags: const ['  Design ', 'Q3', 'Design', ''],
        priority: NodePriority.urgent,
        customProps: const {'owner': 'alex'},
      );
      expect(node.tags, ['Design', 'Q3']);
      expect(node.priority, NodePriority.urgent);
      expect(node.hasTags, isTrue);
      expect(node.hasTagsOrPriority, isTrue);

      final encoded = node.toJson();
      expect(encoded['tags'], ['Design', 'Q3']);
      expect(encoded['priority'], 'urgent');
      expect(encoded['customProps'], {'owner': 'alex'});

      final decoded = MindNode.fromJson(encoded);
      expect(decoded.tags, ['Design', 'Q3']);
      expect(decoded.priority, NodePriority.urgent);
      expect(decoded.customProps, {'owner': 'alex'});

      // Legacy JSON without tags/priority keys
      final legacy = MindNode.fromJson({
        'id': 'legacy-1',
        'title': 'Old Node',
        'customProps': {'phase': 'alpha'},
      });
      expect(legacy.tags, isEmpty);
      expect(legacy.priority, isNull);
      expect(legacy.hasTagsOrPriority, isFalse);
      expect(legacy.customProps, {'phase': 'alpha'});
    });

    test('MindMapController tag and priority mutations are undoable', () async {
      final ctrl = MindMapController(storage: _InMemoryRepo());
      await ctrl.initialize();
      final rootId = ctrl.activeProject!.rootNodeId;

      ctrl.addNodeTag(rootId, 'Roadmap');
      ctrl.addNodeTag(rootId, 'Q4');
      ctrl.setNodePriority(rootId, NodePriority.high);

      expect(ctrl.activeProject!.nodes[rootId]!.tags, ['Roadmap', 'Q4']);
      expect(ctrl.activeProject!.nodes[rootId]!.priority, NodePriority.high);
      expect(ctrl.collectActiveSheetTags(), ['Q4', 'Roadmap']);

      ctrl.undo();
      expect(ctrl.activeProject!.nodes[rootId]!.priority, isNull);
      ctrl.undo();
      expect(ctrl.activeProject!.nodes[rootId]!.tags, ['Roadmap']);
      ctrl.redo();
      expect(ctrl.activeProject!.nodes[rootId]!.tags, ['Roadmap', 'Q4']);

      ctrl.removeNodeTag(rootId, 'Roadmap');
      expect(ctrl.activeProject!.nodes[rootId]!.tags, ['Q4']);
    });
  });

  group('Internal node link parsing & exmind://auth isolation', () {
    test(
        'parses wikilinks and exmind://node URIs while ignoring code and exmind://auth',
        () {
      const text = '''
See [[Architecture Spec]] and [[Design Doc|UI Spec]].
Direct: exmind://node/proj-1/sheet-2/node-3
Markdown: [API](exmind://node/proj-1/sheet-1/node-9)
Auth callback must be ignored: exmind://auth/callback?code=abc
Inline code ignored: `[[Ignored Inline]]` and `exmind://node/a/b/c`
```
[[Ignored Fence]]
exmind://node/x/y/z
```
''';

      final links = extractInternalNodeLinks(text);
      expect(links.length, 4);

      expect(links[0].isWikilink, isTrue);
      expect(links[0].targetQuery, 'Architecture Spec');
      expect(links[0].displayText, 'Architecture Spec');

      expect(links[1].isWikilink, isTrue);
      expect(links[1].targetQuery, 'Design Doc');
      expect(links[1].displayText, 'UI Spec');

      expect(links[2].hasExplicitTarget, isTrue);
      expect(links[2].projectId, 'proj-1');
      expect(links[2].sheetId, 'sheet-2');
      expect(links[2].nodeId, 'node-3');

      expect(links[3].hasExplicitTarget, isTrue);
      expect(links[3].projectId, 'proj-1');
      expect(links[3].sheetId, 'sheet-1');
      expect(links[3].nodeId, 'node-9');

      // Explicit isolation from OAuth callback routes
      expect(isInternalNodeLinkUrl('exmind://auth/callback?code=123'), isFalse);
      expect(
        parseInternalNodeLinkUrl('exmind://auth/callback?code=123'),
        isNull,
      );
      expect(isInternalNodeLinkUrl('exmind://node/p/s/n'), isTrue);
      expect(isInternalNodeLinkUrl(buildWikilinkHref('Spec')), isTrue);
    });

    test('Markdown inline parser marks internal links with isInternalLink=true',
        () {
      final blocks = parseNodeMarkdown(
        'Check [[Alpha|A]] and [Beta](exmind://node/p1/s1/n2) and [Web](https://example.com)',
      );
      expect(blocks.length, 1);
      final linkSegs =
          blocks.first.segments.where((s) => s.linkUrl != null).toList();
      expect(linkSegs.length, 3);

      expect(linkSegs[0].text, 'A');
      expect(linkSegs[0].isInternalLink, isTrue);
      expect(linkSegs[0].linkUrl, buildWikilinkHref('Alpha'));

      expect(linkSegs[1].text, 'Beta');
      expect(linkSegs[1].isInternalLink, isTrue);
      expect(linkSegs[1].linkUrl, 'exmind://node/p1/s1/n2');

      expect(linkSegs[2].text, 'Web');
      expect(linkSegs[2].isInternalLink, isFalse);
      expect(linkSegs[2].linkUrl, 'https://example.com');
    });

    testWidgets(
        'handleMarkdownLinkTap never calls external opener for broken internal links',
        (tester) async {
      final ctrl = MindMapController(storage: _InMemoryRepo());
      await ctrl.initialize();

      var externalCalled = false;
      var navigated = false;
      late BuildContext capturedCtx;

      await tester.pumpWidget(
        _wrapWithAether(
          Builder(
            builder: (context) {
              capturedCtx = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      final handledBroken = await handleMarkdownLinkTap(
        capturedCtx,
        url: buildWikilinkHref('NonExistentNodeTitle'),
        controller: ctrl,
        onNavigateToNodeTarget: (_) async => navigated = true,
        externalLinkOpener: (_, _) async => externalCalled = true,
      );

      expect(handledBroken, isFalse);
      expect(navigated, isFalse);
      expect(externalCalled, isFalse);

      // External URL still calls externalLinkOpener
      final handledExternal = await handleMarkdownLinkTap(
        capturedCtx,
        url: 'https://example.com',
        controller: ctrl,
        onNavigateToNodeTarget: (_) async => navigated = true,
        externalLinkOpener: (_, _) async => externalCalled = true,
      );
      expect(handledExternal, isTrue);
      expect(externalCalled, isTrue);
    });
  });

  group('Cross-sheet & cross-project link resolution and live backlinks', () {
    test(
        'resolves wikilinks and explicit URIs across sheets and projects and computes live backlinks',
        () async {
      final repo = _InMemoryRepo();
      final ctrl = MindMapController(storage: repo);
      await ctrl.initialize();

      final projectA = ctrl.activeProject!;
      final sheetA1Id = projectA.activeSheetId;
      final targetNodeId = ctrl.addChildNode(projectA.rootNodeId)!;
      ctrl.renameNode(targetNodeId, 'Core Architecture');

      // Add second sheet in Project A and link via [[wikilink]]
      final sheetA2Id = ctrl.addSheet(title: 'Sheet 2')!;
      final sheetA2Root = ctrl.activeProject!.rootNodeId;
      ctrl.renameNode(sheetA2Root, 'Cross-Sheet Referrer');
      ctrl.updateNodeDetails(
        nodeId: sheetA2Root,
        note: 'Depends on [[Core Architecture]] for layout.',
        dueDate: null,
      );

      // Create Project B and link via explicit exmind://node/... URI
      await ctrl.createProject('Project B');
      final projectB = ctrl.activeProject!;
      final projectBRoot = projectB.rootNodeId;
      ctrl.renameNode(projectBRoot, 'Cross-Project Referrer');
      final explicitUri = buildInternalNodeUri(
        projectId: projectA.id,
        sheetId: sheetA1Id,
        nodeId: targetNodeId,
      );
      ctrl.updateNodeDetails(
        nodeId: projectBRoot,
        note: 'See [Arch]($explicitUri) for details.',
        dueDate: null,
      );

      // Resolve explicit URI from Project B -> Project A / Sheet 1
      final resolvedExplicit = await GlobalSearchService.resolveInternalLink(
        controller: ctrl,
        url: explicitUri,
      );
      expect(resolvedExplicit, isNotNull);
      expect(resolvedExplicit!.projectId, projectA.id);
      expect(resolvedExplicit.sheetId, sheetA1Id);
      expect(resolvedExplicit.nodeId, targetNodeId);

      // Resolve wikilink from Project B -> Project A / Sheet 1
      final resolvedWiki = await GlobalSearchService.resolveInternalLink(
        controller: ctrl,
        url: buildWikilinkHref('Core Architecture'),
      );
      expect(resolvedWiki, isNotNull);
      expect(resolvedWiki!.projectId, projectA.id);
      expect(resolvedWiki.sheetId, sheetA1Id);
      expect(resolvedWiki.nodeId, targetNodeId);

      // Live backlinks to Core Architecture should find BOTH Sheet 2 and Project B
      final backlinks = await GlobalSearchService.findBacklinks(
        controller: ctrl,
        projectId: projectA.id,
        sheetId: sheetA1Id,
        nodeId: targetNodeId,
      );
      expect(backlinks.length, 2);
      final sourceIds = backlinks.map((b) => b.sourceNodeId).toSet();
      expect(sourceIds, containsAll([sheetA2Root, projectBRoot]));

      // Removing the note link in Project B immediately updates backlinks
      ctrl.updateNodeDetails(
        nodeId: projectBRoot,
        note: 'Link removed.',
        dueDate: null,
      );
      final updatedBacklinks = await GlobalSearchService.findBacklinks(
        controller: ctrl,
        projectId: projectA.id,
        sheetId: sheetA1Id,
        nodeId: targetNodeId,
      );
      expect(updatedBacklinks.length, 1);
      expect(updatedBacklinks.first.sourceNodeId, sheetA2Root);
      expect(updatedBacklinks.first.sourceSheetId, sheetA2Id);
    });
  });

  group('NodeCard tag/priority pills & layout sizing', () {
    test('TreeLayoutEngine reserves height when tags or priority exist', () {
      final engine = TreeLayoutEngine();
      final plain = MindNode(id: 'a', title: 'Topic');
      final tagged = MindNode(
        id: 'b',
        title: 'Topic',
        tags: const ['Design', 'Backend'],
        priority: NodePriority.urgent,
      );
      const emptyProgress = TaskProgress(done: 0, total: 0);
      final plainSize = engine.computeNodeSize(
        plain,
        emptyProgress,
        isRoot: false,
      );
      final taggedSize = engine.computeNodeSize(
        tagged,
        emptyProgress,
        isRoot: false,
      );
      expect(
        taggedSize.height - plainSize.height,
        closeTo(kNodeTagPillsRowHeight, 0.01),
      );
    });

    testWidgets(
        'NodeCard renders priority & tag pills with overflow badge cleanly',
        (tester) async {
      final node = MindNode(
        id: 'card-1',
        title: 'Release Checklist',
        priority: NodePriority.high,
        tags: const ['Frontend', 'QA', 'Docs', 'Security', 'Perf'],
      );
      const emptyProgress = TaskProgress(done: 0, total: 0);
      final size = TreeLayoutEngine().computeNodeSize(
        node,
        emptyProgress,
        isRoot: false,
      );

      await tester.pumpWidget(
        _wrapWithAether(
          Center(
            child: SizedBox(
              width: size.width,
              height: size.height,
              child: NodeCard(
                node: node,
                depth: 1,
                accentColor: const Color(0xFF0A84FF),
                canvasStyle: const CanvasStyle(),
                progress: emptyProgress,
                hiddenDescendantCount: 0,
                isSelected: false,
                isEditing: false,
                isDimmed: false,
                isBeingDragged: false,
                onTap: () {},
                onDoubleTap: () {},
                onToggleDone: () {},
                onToggleCollapse: () {},
                onCommitEdit: (_) {},
                onCancelEdit: () {},
                onContextAction: (_) {},
                onDragStart: (_) {},
                onDragUpdate: (_) {},
                onDragEnd: () {},
                onDragCancel: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(
        find.text('${NodePriority.high.shortLabel} ${NodePriority.high.label}'),
        findsOneWidget,
      );
      expect(find.text('#Frontend'), findsOneWidget);
      expect(find.text('#QA'), findsOneWidget);
      expect(find.text('#Docs'), findsOneWidget);
      expect(find.text('+2'), findsOneWidget);
    });
  });

  group('InspectorDetailsTab tags, priority, copy link, and backlinks UI', () {
    testWidgets('edits tags/priority and navigates via backlinks row',
        (tester) async {
      final ctrl = MindMapController(storage: _InMemoryRepo());
      await ctrl.initialize();

      final project = ctrl.activeProject!;
      final targetId = ctrl.addChildNode(project.rootNodeId)!;
      ctrl.renameNode(targetId, 'Target Node');

      final sourceId = ctrl.addChildNode(project.rootNodeId)!;
      ctrl.renameNode(sourceId, 'Source Node');
      ctrl.updateNodeDetails(
        nodeId: sourceId,
        note: 'References [[Target Node]]',
        dueDate: null,
      );

      ctrl.selectNode(targetId);

      ResolvedNodeLinkTarget? navigatedTarget;

      await tester.pumpWidget(
        _wrapWithAether(
          ListenableBuilder(
            listenable: ctrl,
            builder: (context, _) {
              final currentNode = ctrl.activeProject!.nodes[targetId]!;
              return SizedBox(
                width: 360,
                height: 820,
                child: InspectorDetailsTab(
                  controller: ctrl,
                  node: currentNode,
                  onOpenMcpSettings: () {},
                  focusNoteRequestToken: 0,
                  onNavigateToNodeTarget: (target) async {
                    navigatedTarget = target;
                  },
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Priority & tags section exists (scroll lazily built ListView if needed)
      final scrollable = find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('inspector_tags_priority_section')),
        200,
        scrollable: scrollable,
      );
      expect(
        find.byKey(const ValueKey('inspector_tags_priority_section')),
        findsOneWidget,
      );

      // Set priority via chip
      await tester.tap(find.byKey(const ValueKey('inspector_priority_urgent')));
      await tester.pumpAndSettle();
      expect(
        ctrl.activeProject!.nodes[targetId]!.priority,
        NodePriority.urgent,
      );

      // Add a tag via input
      await tester.enterText(
        find.byKey(const ValueKey('inspector_tag_input')),
        'Critical',
      );
      await tester.tap(find.byKey(const ValueKey('inspector_tag_add_btn')));
      await tester.pumpAndSettle();
      expect(ctrl.activeProject!.nodes[targetId]!.tags, contains('Critical'));

      // Copy link button exists in the details tab
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('inspector_copy_node_link_btn')),
        200,
        scrollable: scrollable,
      );
      expect(
        find.byKey(const ValueKey('inspector_copy_node_link_btn')),
        findsOneWidget,
      );

      // Backlinks section shows Source Node and navigates on tap
      final backlinkFinder =
          find.byKey(ValueKey('inspector_backlink_item_$sourceId'));
      await tester.scrollUntilVisible(
        backlinkFinder,
        200,
        scrollable: scrollable,
      );
      await tester.pumpAndSettle();
      expect(backlinkFinder, findsOneWidget);

      await tester.tap(backlinkFinder);
      await tester.pumpAndSettle();
      expect(navigatedTarget, isNotNull);
      expect(navigatedTarget!.nodeId, sourceId);
    });
  });

  group('Persistent spotlight filters (dim & isolate) without undo pollution',
      () {
    test(
        'spotlight filtering computes matches and isolated ancestors without touching undo stack',
        () async {
      final ctrl = MindMapController(storage: _InMemoryRepo());
      await ctrl.initialize();

      final rootId = ctrl.activeProject!.rootNodeId;
      final branchA = ctrl.addChildNode(rootId)!;
      final leafA = ctrl.addChildNode(branchA)!;
      final branchB = ctrl.addChildNode(rootId)!;

      ctrl.addNodeTag(leafA, 'Backend');
      ctrl.setNodePriority(leafA, NodePriority.urgent);
      ctrl.addNodeTag(branchB, 'Frontend');

      // Snapshot undo availability before spotlight operations
      final undoBefore = ctrl.canUndo;
      ctrl.setSpotlightFilter(CanvasNodeFilter.all);
      ctrl.toggleSpotlightTag('Backend');
      ctrl.toggleSpotlightPriority(NodePriority.urgent);
      ctrl.setSpotlightDisplayMode(SpotlightDisplayMode.isolate);

      expect(ctrl.hasActiveSpotlightFilter, isTrue);
      expect(ctrl.spotlightDisplayMode, SpotlightDisplayMode.isolate);
      expect(ctrl.computeSpotlightMatchedNodeIds(), {leafA});
      expect(ctrl.computeSpotlightVisibleNodeIds(), {leafA, branchA, rootId});
      expect(ctrl.canUndo, undoBefore);

      // Undo should revert the last model edit (branchB tag), NOT spotlight state
      ctrl.undo();
      expect(ctrl.activeProject!.nodes[branchB]!.tags, isEmpty);
      expect(ctrl.hasActiveSpotlightFilter, isTrue);
      expect(ctrl.spotlightTags, {'Backend'});
      expect(ctrl.spotlightPriorities, {NodePriority.urgent});

      ctrl.clearSpotlightFilters();
      expect(ctrl.hasActiveSpotlightFilter, isFalse);
      expect(ctrl.computeSpotlightMatchedNodeIds(), isEmpty);
      expect(ctrl.computeSpotlightVisibleNodeIds(), isEmpty);
    });

    testWidgets(
        'CanvasFindBar persists spotlight after close and CanvasSpotlightBanner clears it',
        (tester) async {
      final ctrl = MindMapController(storage: _InMemoryRepo());
      await ctrl.initialize();

      final rootId = ctrl.activeProject!.rootNodeId;
      final childId = ctrl.addChildNode(rootId)!;
      ctrl.addNodeTag(childId, 'Release');
      ctrl.setNodePriority(childId, NodePriority.urgent);

      var showFindBar = true;

      await tester.pumpWidget(
        _wrapWithAether(
          ListenableBuilder(
            listenable: ctrl,
            builder: (context, _) {
              return StatefulBuilder(
                builder: (context, setState) {
                  return Stack(
                    children: [
                      if (showFindBar)
                        CanvasFindBar(
                          controller: ctrl,
                          maxWidth: 460,
                          onJumpToNode: (_) {},
                          onClose: () => setState(() => showFindBar = false),
                          onReplacedToast: (_) {},
                        )
                      else if (ctrl.hasActiveSpotlightFilter)
                        CanvasSpotlightBanner(
                          controller: ctrl,
                          onOpenFindBar: () =>
                              setState(() => showFindBar = true),
                        ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Enable P0 priority spotlight filter and switch to Isolate mode
      await tester.tap(find.byKey(const ValueKey('canvas_priority_urgent')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('隔离'));
      await tester.pumpAndSettle();

      expect(ctrl.hasActiveSpotlightFilter, isTrue);
      expect(ctrl.spotlightPriorities, {NodePriority.urgent});
      expect(ctrl.spotlightDisplayMode, SpotlightDisplayMode.isolate);

      // Close find bar -> spotlight filter must persist and banner must appear
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is AetherIconButton && w.semanticLabel == '关闭查找条',
        ),
      );
      await tester.pumpAndSettle();

      expect(showFindBar, isFalse);
      expect(ctrl.hasActiveSpotlightFilter, isTrue);
      expect(
        find.byKey(const ValueKey('canvas_spotlight_banner')),
        findsOneWidget,
      );

      // Clear spotlight via banner button
      await tester.tap(
        find.byKey(const ValueKey('canvas_spotlight_banner_clear_btn')),
      );
      await tester.pumpAndSettle();

      expect(ctrl.hasActiveSpotlightFilter, isFalse);
      expect(
        find.byKey(const ValueKey('canvas_spotlight_banner')),
        findsNothing,
      );
    });
  });
}
