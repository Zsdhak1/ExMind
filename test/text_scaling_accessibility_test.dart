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

Widget _wrapScaled(Widget child, {required TextScaler textScaler}) {
  final theme = AetherThemeData(
    brightness: Brightness.light,
    reduceMotion: true,
  );
  return MaterialApp(
    key: ValueKey(textScaler),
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

void main() {
  testWidgets(
    'ProjectTodoFloatingSidebar pill expands at 200% text scale without FittedBox downscaling',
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

      Widget buildSidebar() => Stack(
        children: [
          Positioned(
            left: 16,
            top: 56,
            child: ProjectTodoFloatingSidebar(
              controller: controller,
              expanded: false,
              maxExpandedHeight: 420.0,
              onToggleExpanded: () {},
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
      final scaledSize = tester.getSize(
        find.byKey(const ValueKey('project_todo_floating_surface')),
      );
      expect(scaledSize.height, greaterThan(baseSize.height));
      expect(scaledSize.width, greaterThan(baseSize.width));
    },
  );

  testWidgets(
    'FloatingPdfPipWindow renders header and footer at 200% text scale without FittedBox',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1024, 768));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final node = MindNode(
        id: 'pdf_scale',
        kind: NodeKind.file,
        title: 'Accessibility_Report.pdf',
        payload: NodePayload(
          pageCount: 12,
          previewPage: 3,
          onlineViewable: true,
        ),
      );

      Widget buildPip() => Stack(
        children: [
          FloatingPdfPipWindow(
            node: node,
            viewportSize: const Size(1024, 768),
            pdfStrokes: const [],
            onChangePage: (_, {pageCount, aspectRatio}) {},
            onAddStroke: (_) {},
            onEraseStrokes: (_) {},
            onCreateNodeFromPage: (_) {},
            onExpandLightbox: () {},
            onClose: () {},
            onResolveOnlineFileBytes: (_) async => null,
          ),
        ],
      );

      await tester.pumpWidget(
        _wrapScaled(buildPip(), textScaler: const TextScaler.linear(2.0)),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);

      final pipFinder = find.byKey(const ValueKey('floating_pdf_pip_window'));
      expect(
        find.descendant(of: pipFinder, matching: find.byType(FittedBox)),
        findsNothing,
      );
      expect(find.text('Accessibility_Report.pdf'), findsOneWidget);
      expect(find.text('3/12'), findsOneWidget);
      expect(find.text('从当前页新建节点'), findsOneWidget);
    },
  );

  testWidgets(
    'DrillDownBreadcrumbBar scales measured breadcrumb width with active textScaler',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final nodes = <MindNode>[
        MindNode(id: 'n1', title: 'Root'),
        MindNode(id: 'n2', title: 'Child'),
      ];

      Widget buildBar() => Center(
        child: DrillDownBreadcrumbBar(
          breadcrumb: nodes,
          onSelectAncestor: (_) {},
          onExit: () {},
        ),
      );

      await tester.pumpWidget(
        _wrapScaled(buildBar(), textScaler: TextScaler.noScaling),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      final baseWidth = tester.getSize(find.byType(AetherBreadcrumbBar)).width;

      await tester.pumpWidget(
        _wrapScaled(buildBar(), textScaler: const TextScaler.linear(2.0)),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      final scaledWidth = tester
          .getSize(find.byType(AetherBreadcrumbBar))
          .width;

      expect(scaledWidth, greaterThan(baseWidth));
    },
  );
}
