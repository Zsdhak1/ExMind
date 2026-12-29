import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/ui/canvas_find_bar.dart';
import 'package:exmind/ui/floating_pdf_pip_window.dart';
import 'package:exmind/ui/project_todo_floating_sidebar.dart';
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

Widget _wrapScaled(
  Widget child, {
  required TextScaler textScaler,
  AetherDensity density = AetherDensity.standard,
}) {
  final theme = AetherThemeData(
    brightness: Brightness.light,
    density: density,
    reduceMotion: true,
  );
  return MaterialApp(
    key: ValueKey((textScaler, density)),
    theme: theme.toThemeData(),
    builder: (context, home) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: textScaler),
      child: AetherTheme(
        data: theme,
        child: AetherOverlayHost(child: home!),
      ),
    ),
    home: Scaffold(body: child),
  );
}

void _expectRectInside(Rect inner, Rect outer, {String? reason}) {
  expect(inner.left, greaterThanOrEqualTo(outer.left - 0.5), reason: reason);
  expect(inner.right, lessThanOrEqualTo(outer.right + 0.5), reason: reason);
  expect(inner.top, greaterThanOrEqualTo(outer.top - 0.5), reason: reason);
  expect(inner.bottom, lessThanOrEqualTo(outer.bottom + 0.5), reason: reason);
}

void main() {
  testWidgets(
    'ProjectTodoFloatingSidebar pill expands at 200% text scale and clamps within availW without FittedBox or SingleChildScrollView',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final storage = _MemStorage();
      final proj = MindMapProject(
        id: 'proj_todo_scale',
        name: '缩放测试项目',
        rootNodeId: 'root',
        nodes: <String, MindNode>{
          'root': MindNode(
            id: 'root',
            title: '缩放测试项目',
            childrenIds: const ['t1'],
          ),
          't1': MindNode(
            id: 't1',
            parentId: 'root',
            title: '任务项',
            isTask: true,
          ),
        },
      );
      await storage.saveProject(proj);
      await storage.saveIndex(
        ProjectIndex(
          lastActiveProjectId: proj.id,
          projects: <ProjectSummary>[
            ProjectSummary(
              id: proj.id,
              name: proj.name,
              updatedAt: proj.updatedAt,
              nodeCount: proj.nodes.length,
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

      var toggled = false;
      Widget buildSidebar({double? maxExpandedWidth}) => Stack(
        children: [
          Positioned(
            left: 16,
            top: 56,
            child: ProjectTodoFloatingSidebar(
              controller: controller,
              expanded: false,
              maxExpandedWidth: maxExpandedWidth,
              maxExpandedHeight: 420.0,
              onToggleExpanded: () => toggled = true,
              onFocusNode: (_) {},
            ),
          ),
        ],
      );

      await tester.pumpWidget(
        _wrapScaled(buildSidebar(), textScaler: TextScaler.noScaling),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      final baseSize = tester.getSize(
        find.byKey(const ValueKey('project_todo_floating_surface')),
      );

      await tester.pumpWidget(
        _wrapScaled(buildSidebar(), textScaler: const TextScaler.linear(2.0)),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);

      final pillFinder = find.byKey(
        const ValueKey('project_todo_floating_pill'),
      );
      expect(
        find.descendant(of: pillFinder, matching: find.byType(FittedBox)),
        findsNothing,
      );
      expect(
        find.descendant(
          of: pillFinder,
          matching: find.byType(SingleChildScrollView),
        ),
        findsNothing,
      );
      final scaledSize = tester.getSize(
        find.byKey(const ValueKey('project_todo_floating_surface')),
      );
      expect(scaledSize.height, greaterThan(baseSize.height));
      expect(scaledSize.width, greaterThan(baseSize.width));

      // Narrow 360dp viewport + tight maxExpandedWidth + touch density + 2x scale
      await tester.binding.setSurfaceSize(const Size(360, 640));
      await tester.pumpWidget(
        _wrapScaled(
          buildSidebar(maxExpandedWidth: 120.0),
          textScaler: const TextScaler.linear(2.0),
          density: AetherDensity.touch,
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);

      final clampedSize = tester.getSize(
        find.byKey(const ValueKey('project_todo_floating_surface')),
      );
      expect(clampedSize.width, lessThanOrEqualTo(120.0));

      await tester.tap(pillFinder);
      await tester.pump();
      expect(toggled, isTrue);
    },
  );

  testWidgets(
    'FloatingPdfPipWindow keeps header/footer actions visible, clickable, right-aligned, and draggable across minWidth, 360dp, 480dp, 2x scale, and touch density',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final node = MindNode(
        id: 'pdf_scale',
        kind: NodeKind.file,
        title: 'Accessibility_Report_Very_Long_File_Name.pdf',
        payload: NodePayload(
          pageCount: 12,
          previewPage: 3,
          onlineViewable: true,
        ),
      );

      var createdPage = -1;
      var expanded = false;
      var closed = false;

      Widget buildPip(Size viewport) => Stack(
        children: [
          FloatingPdfPipWindow(
            node: node,
            viewportSize: viewport,
            pdfStrokes: const [],
            onChangePage: (_, {pageCount, aspectRatio}) {},
            onAddStroke: (_) {},
            onEraseStrokes: (_) {},
            onCreateNodeFromPage: (p) => createdPage = p,
            onExpandLightbox: () => expanded = true,
            onClose: () => closed = true,
            onResolveOnlineFileBytes: (_) async => null,
          ),
        ],
      );

      // 1. Desktop 1024x768 at 100% scale: verify primary button is right-aligned next to resize handle
      await tester.binding.setSurfaceSize(const Size(1024, 768));
      await tester.pumpWidget(
        _wrapScaled(
          buildPip(const Size(1024, 768)),
          textScaler: TextScaler.noScaling,
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);

      final pipFinder = find.byKey(const ValueKey('floating_pdf_pip_window'));
      final expandBtn = find.byKey(const ValueKey('pip_expand_btn'));
      final closeBtn = find.byKey(const ValueKey('pip_close_btn'));
      final createBtn = find.byKey(const ValueKey('pip_create_node_btn'));
      final resizeHandle = find.byKey(const ValueKey('pip_resize_handle'));

      expect(
        find.descendant(of: pipFinder, matching: find.byType(FittedBox)),
        findsNothing,
      );
      expect(
        find.descendant(
          of: pipFinder,
          matching: find.byType(SingleChildScrollView),
        ),
        findsNothing,
      );

      final pipRect100 = tester.getRect(pipFinder);
      final createRect100 = tester.getRect(createBtn);
      final gripRect100 = tester.getRect(resizeHandle);
      _expectRectInside(createRect100, pipRect100);
      expect((gripRect100.left - createRect100.right).abs(), lessThanOrEqualTo(2.0));

      // Verify horizontal drag on header moves the PiP window (not stolen by scroll)
      final headerDragStart = Offset(
        pipRect100.left + 48,
        pipRect100.top + 16,
      );
      await tester.dragFrom(headerDragStart, const Offset(-80, 0));
      await tester.pump();
      expect(tester.takeException(), isNull);
      final pipRectAfterDrag = tester.getRect(pipFinder);
      expect(pipRectAfterDrag.left, lessThan(pipRect100.left - 20));

      // 2. Test matrix: 360dp (minWidth ~259.2dp), 480dp, 1024dp x 1.0x/1.5x/2.0x x standard/touch
      final cases = <(Size, TextScaler, AetherDensity)>[
        (const Size(360, 640), TextScaler.noScaling, AetherDensity.standard),
        (
          const Size(360, 640),
          const TextScaler.linear(1.5),
          AetherDensity.standard,
        ),
        (
          const Size(360, 640),
          const TextScaler.linear(2.0),
          AetherDensity.standard,
        ),
        (
          const Size(360, 640),
          const TextScaler.linear(2.0),
          AetherDensity.touch,
        ),
        (
          const Size(480, 800),
          const TextScaler.linear(2.0),
          AetherDensity.touch,
        ),
        (
          const Size(1024, 768),
          const TextScaler.linear(2.0),
          AetherDensity.standard,
        ),
      ];

      for (final (viewport, scaler, density) in cases) {
        createdPage = -1;
        expanded = false;
        closed = false;

        await tester.binding.setSurfaceSize(viewport);
        await tester.pumpWidget(
          _wrapScaled(
            buildPip(viewport),
            textScaler: scaler,
            density: density,
          ),
        );
        await tester.pump();
        expect(
          tester.takeException(),
          isNull,
          reason: 'No overflow at $viewport $scaler $density',
        );

        final pipRect = tester.getRect(pipFinder);
        final expandRect = tester.getRect(expandBtn);
        final closeRect = tester.getRect(closeBtn);
        final createRect = tester.getRect(createBtn);

        _expectRectInside(
          expandRect,
          pipRect,
          reason: 'expand btn visible at $viewport $scaler $density',
        );
        _expectRectInside(
          closeRect,
          pipRect,
          reason: 'close btn visible at $viewport $scaler $density',
        );
        _expectRectInside(
          createRect,
          pipRect,
          reason: 'create btn visible at $viewport $scaler $density',
        );

        await tester.tap(createBtn);
        await tester.pump();
        expect(createdPage, 3);

        await tester.tap(expandBtn);
        await tester.pump();
        expect(expanded, isTrue);

        await tester.tap(closeBtn);
        await tester.pump();
        expect(closed, isTrue);
      }
    },
  );

  testWidgets(
    'DrillDownBreadcrumbBar scales measured breadcrumb width and avoids overflow at 360dp/480dp with 2x scale and touch density',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final nodes = <MindNode>[
        MindNode(id: 'n1', title: 'Root'),
        MindNode(id: 'n2', title: 'Child'),
      ];

      Widget buildBar({
        required List<MindNode> breadcrumb,
        required VoidCallback onExit,
      }) => Stack(
        children: [
          Positioned(
            top: 16,
            left: 16,
            right: 16,
            child: Center(
              child: DrillDownBreadcrumbBar(
                breadcrumb: breadcrumb,
                onSelectAncestor: (_) {},
                onExit: onExit,
              ),
            ),
          ),
        ],
      );

      await tester.pumpWidget(
        _wrapScaled(
          buildBar(breadcrumb: nodes, onExit: () {}),
          textScaler: TextScaler.noScaling,
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      final baseWidth = tester.getSize(find.byType(AetherBreadcrumbBar)).width;

      await tester.pumpWidget(
        _wrapScaled(
          buildBar(breadcrumb: nodes, onExit: () {}),
          textScaler: const TextScaler.linear(2.0),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      final scaledWidth = tester
          .getSize(find.byType(AetherBreadcrumbBar))
          .width;

      expect(scaledWidth, greaterThan(baseWidth));

      // Narrow 360dp and 480dp viewports with long breadcrumb, 2x scale, and standard/touch density
      final longNodes = <MindNode>[
        MindNode(id: 'n1', title: '根节点项目架构总览'),
        MindNode(id: 'n2', title: '交互体验与无障碍适配'),
        MindNode(id: 'n3', title: '窄屏缩放布局验证分支'),
      ];

      for (final viewport in const [Size(360, 640), Size(480, 800)]) {
        for (final density in const [
          AetherDensity.standard,
          AetherDensity.touch,
        ]) {
          var exited = false;
          await tester.binding.setSurfaceSize(viewport);
          await tester.pumpWidget(
            _wrapScaled(
              buildBar(breadcrumb: longNodes, onExit: () => exited = true),
              textScaler: const TextScaler.linear(2.0),
              density: density,
            ),
          );
          await tester.pump();
          expect(
            tester.takeException(),
            isNull,
            reason: 'No overflow at $viewport $density',
          );

          final exitBtn = find.byKey(const ValueKey('exit_drill_down_btn'));
          final exitRect = tester.getRect(exitBtn);
          _expectRectInside(
            exitRect,
            Offset.zero & viewport,
            reason: 'exit btn inside viewport at $viewport $density',
          );

          await tester.tap(exitBtn);
          await tester.pump();
          expect(exited, isTrue);
        }
      }
    },
  );
}
