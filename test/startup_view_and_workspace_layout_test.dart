import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/project_home_page.dart';
import 'package:exmind/ui/settings_page.dart';
import 'package:exmind/ui/workbench_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _InMemoryStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> _projects = <String, MindMapProject>{};
  final Map<String, NodeChatHistory> _chats = <String, NodeChatHistory>{};

  @override
  Future<ProjectIndex> loadIndex() async => _index;

  @override
  Future<void> saveIndex(ProjectIndex index) async {
    _index = ProjectIndex.fromJson(index.toJson());
  }

  @override
  Future<MindMapProject?> loadProject(String projectId) async {
    final p = _projects[projectId];
    return p == null ? null : MindMapProject.fromJson(p.toJson());
  }

  @override
  Future<void> saveProject(MindMapProject project) async {
    _projects[project.id] = MindMapProject.fromJson(project.toJson());
  }

  @override
  Future<void> deleteProject(String projectId) async {
    _projects.remove(projectId);
  }

  @override
  Future<NodeChatHistory?> loadNodeChat(String nodeId) async => _chats[nodeId];

  @override
  Future<void> saveNodeChat(NodeChatHistory history) async {
    _chats[history.nodeId] = history;
  }

  @override
  Future<void> deleteNodeChat(String chatKey) async {
    _chats.remove(chatKey);
  }

  @override
  Future<void> deleteProjectChats(
    String projectId,
    Iterable<String> nodeIds,
  ) async {
    _chats.removeWhere((k, _) => k.startsWith('${projectId}__'));
  }

  @override
  Future<String> getStorageDescription() async => '内存测试存档';
}

Widget _wrapWorkbench(
  MindMapController controller, {
  bool enableAutoOnboarding = false,
  bool persistOnboarding = false,
  String? initialShareId,
}) {
  final aether = AppTheme.aetherLight();
  return AetherTheme(
    data: aether,
    child: MaterialApp(
      theme: AppTheme.light(),
      home: AetherOverlayHost(
        toastAdaptToMobile: true,
        child: WorkbenchPage(
          controller: controller,
          enableAutoOnboarding: enableAutoOnboarding,
          persistOnboarding: persistOnboarding,
          initialShareId: initialShareId,
        ),
      ),
    ),
  );
}

AetherSidePanel _sidePanelForEdge(WidgetTester tester, AetherSidePanelEdge edge) {
  return tester
      .widgetList<AetherSidePanel>(find.byType(AetherSidePanel))
      .firstWhere((panel) => panel.edge == edge);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MindMapController startup view and workspace layout preferences', () {
    test('defaults safely when preference keys are missing or invalid', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'exmind.workspace.startupView': 'invalid_view_mode',
        'exmind.workspace.projectHomeSortOrder': 999,
        'exmind.workspace.minimapVisible': 'not_a_bool',
        'exmind.workspace.leftSidebarVisible': 42,
        'exmind.workspace.inspectorVisible': 'yes',
      });

      final storage = _InMemoryStorage();
      final ctrl = MindMapController(
        storage: storage,
        persistAppearance: true,
        enableLocalBridge: false,
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();

      expect(ctrl.startupView, StartupViewMode.lastProject);
      expect(ctrl.projectHomeSortOrder, ProjectSortOrder.updatedDesc);
      expect(ctrl.workspaceMinimapVisible, isFalse);
      expect(ctrl.workspaceLeftSidebarVisible, isFalse);
      expect(ctrl.workspaceInspectorVisible, isFalse);
    });

    test('respects persistAppearance=false and stays isolated from SharedPreferences',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'exmind.workspace.startupView': StartupViewMode.projectHome.name,
        'exmind.workspace.projectHomeSortOrder': ProjectSortOrder.nameAsc.name,
        'exmind.workspace.minimapVisible': true,
        'exmind.workspace.leftSidebarVisible': true,
        'exmind.workspace.inspectorVisible': true,
      });

      final storage = _InMemoryStorage();
      final ctrl = MindMapController(
        storage: storage,
        persistAppearance: false,
        enableLocalBridge: false,
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();

      expect(ctrl.startupView, StartupViewMode.lastProject);
      expect(ctrl.projectHomeSortOrder, ProjectSortOrder.updatedDesc);
      expect(ctrl.workspaceMinimapVisible, isFalse);
      expect(ctrl.workspaceLeftSidebarVisible, isFalse);
      expect(ctrl.workspaceInspectorVisible, isFalse);

      ctrl.setStartupView(StartupViewMode.projectHome);
      ctrl.setProjectHomeSortOrder(ProjectSortOrder.nodeCountDesc);
      ctrl.setWorkspaceMinimapVisible(true);
      await ctrl.flushSave();

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString('exmind.workspace.projectHomeSortOrder'),
        ProjectSortOrder.nameAsc.name,
      );
    });

    test('persists and reloads startup view and workspace layout across restarts',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final storage = _InMemoryStorage();

      final ctrl1 = MindMapController(
        storage: storage,
        persistAppearance: true,
        enableLocalBridge: false,
      );
      await ctrl1.initialize();
      ctrl1.setStartupView(StartupViewMode.projectHome);
      ctrl1.setProjectHomeSortOrder(ProjectSortOrder.nodeCountDesc);
      ctrl1.setWorkspaceMinimapVisible(true);
      ctrl1.setWorkspaceLeftSidebarVisible(true);
      ctrl1.setWorkspaceInspectorVisible(true);
      await ctrl1.flushSave();
      ctrl1.dispose();

      final ctrl2 = MindMapController(
        storage: storage,
        persistAppearance: true,
        enableLocalBridge: false,
      );
      addTearDown(ctrl2.dispose);
      await ctrl2.initialize();

      expect(ctrl2.startupView, StartupViewMode.projectHome);
      expect(ctrl2.projectHomeSortOrder, ProjectSortOrder.nodeCountDesc);
      expect(ctrl2.workspaceMinimapVisible, isTrue);
      expect(ctrl2.workspaceLeftSidebarVisible, isTrue);
      expect(ctrl2.workspaceInspectorVisible, isTrue);
      expect(ctrl2.activeProject, isNotNull);
    });
  });

  group('WorkbenchPage and SettingsPage startup view & layout persistence', () {
    testWidgets(
      'desktop minimap, left sidebar, and right inspector persist and restore on relaunch',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'exmind.onboarding.completed': true,
        });
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final storage = _InMemoryStorage();
        final ctrl1 = MindMapController(
          storage: storage,
          persistAppearance: true,
          enableLocalBridge: false,
        );
        await ctrl1.initialize();

        await tester.pumpWidget(_wrapWorkbench(ctrl1));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('canvas_minimap_card')), findsNothing);
        expect(
          _sidePanelForEdge(tester, AetherSidePanelEdge.left).open,
          isFalse,
        );
        expect(
          _sidePanelForEdge(tester, AetherSidePanelEdge.right).open,
          isFalse,
        );

        // Toggle minimap, left sidebar, and right inspector on desktop.
        await tester.tap(find.byKey(const ValueKey('toggle_minimap_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('toggle_left_sidebar_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel('展开右侧样式与详情面板'));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('canvas_minimap_card')), findsOneWidget);
        expect(
          _sidePanelForEdge(tester, AetherSidePanelEdge.left).open,
          isTrue,
        );
        expect(
          _sidePanelForEdge(tester, AetherSidePanelEdge.right).open,
          isTrue,
        );

        await ctrl1.flushSave();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        ctrl1.dispose();

        // Relaunch with a fresh controller and WorkbenchPage.
        final ctrl2 = MindMapController(
          storage: storage,
          persistAppearance: true,
          enableLocalBridge: false,
        );
        addTearDown(ctrl2.dispose);
        await ctrl2.initialize();

        await tester.pumpWidget(_wrapWorkbench(ctrl2));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('canvas_minimap_card')), findsOneWidget);
        expect(
          _sidePanelForEdge(tester, AetherSidePanelEdge.left).open,
          isTrue,
        );
        expect(
          _sidePanelForEdge(tester, AetherSidePanelEdge.right).open,
          isTrue,
        );
      },
    );

    testWidgets(
      'ProjectHomePage sort order survives closing/reopening overlay and app restart',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'exmind.onboarding.completed': true,
        });
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final storage = _InMemoryStorage();
        final ctrl1 = MindMapController(
          storage: storage,
          persistAppearance: true,
          enableLocalBridge: false,
        );
        await ctrl1.initialize();
        await ctrl1.createProject('Beta 导图');
        await ctrl1.createProject('Alpha 导图');

        await tester.pumpWidget(_wrapWorkbench(ctrl1));
        await tester.pumpAndSettle();

        // Open Project Home and select sort by name.
        await tester.tap(find.byKey(const ValueKey('open_home_page_btn')));
        await tester.pumpAndSettle();
        expect(find.byType(ProjectHomePage), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('home_sort_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('按名称排序').last);
        await tester.pumpAndSettle();

        expect(ctrl1.projectHomeSortOrder, ProjectSortOrder.nameAsc);

        // Close Project Home (unmounts ProjectHomePage), then reopen it.
        await tester.tap(find.text('返回画布').first);
        await tester.pumpAndSettle();
        expect(find.byType(ProjectHomePage), findsNothing);

        await tester.tap(find.byKey(const ValueKey('open_home_page_btn')));
        await tester.pumpAndSettle();
        expect(find.byType(ProjectHomePage), findsOneWidget);
        expect(ctrl1.projectHomeSortOrder, ProjectSortOrder.nameAsc);

        await ctrl1.flushSave();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        ctrl1.dispose();

        // Restart app and verify sort order persisted.
        final ctrl2 = MindMapController(
          storage: storage,
          persistAppearance: true,
          enableLocalBridge: false,
        );
        addTearDown(ctrl2.dispose);
        await ctrl2.initialize();

        expect(ctrl2.projectHomeSortOrder, ProjectSortOrder.nameAsc);
      },
    );

    testWidgets(
      'SettingsPage exposes only Startup view setting and opens Project Home on next launch with active project loaded',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'exmind.onboarding.completed': true,
        });
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final storage = _InMemoryStorage();
        final ctrl1 = MindMapController(
          storage: storage,
          persistAppearance: true,
          enableLocalBridge: false,
        );
        await ctrl1.initialize();
        final expectedProjectId = ctrl1.activeProject!.id;

        final aether = AppTheme.aetherLight();
        await tester.pumpWidget(
          AetherTheme(
            data: aether,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: AetherOverlayHost(
                child: SettingsPage(
                  controller: ctrl1,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('settings_startup_view_row')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('settings_startup_view_segmented')),
          findsOneWidget,
        );
        // Guardrail: no Settings UI toggles for minimap, sidebars, or sort order.
        expect(find.text('小地图'), findsNothing);
        expect(find.text('排序方式'), findsNothing);

        await tester.tap(find.text('项目主页'));
        await tester.pumpAndSettle();
        expect(ctrl1.startupView, StartupViewMode.projectHome);

        await ctrl1.flushSave();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        ctrl1.dispose();

        // Relaunch with StartupViewMode.projectHome.
        final ctrl2 = MindMapController(
          storage: storage,
          persistAppearance: true,
          enableLocalBridge: false,
        );
        addTearDown(ctrl2.dispose);
        await ctrl2.initialize();

        expect(ctrl2.activeProject?.id, expectedProjectId);

        await tester.pumpWidget(_wrapWorkbench(ctrl2));
        await tester.pumpAndSettle();

        expect(find.byType(ProjectHomePage), findsOneWidget);

        // Clicking Return to canvas reveals the already-loaded active project.
        await tester.tap(find.text('返回画布').first);
        await tester.pumpAndSettle();
        expect(find.byType(ProjectHomePage), findsNothing);
        expect(ctrl2.activeProject?.id, expectedProjectId);
      },
    );

    testWidgets(
      'mobile viewport starts with both side panels closed and does not overwrite saved desktop panel states',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'exmind.onboarding.completed': true,
          'exmind.workspace.leftSidebarVisible': true,
          'exmind.workspace.inspectorVisible': true,
          'exmind.workspace.minimapVisible': true,
        });
        tester.view.physicalSize = const Size(640, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final storage = _InMemoryStorage();
        final ctrl = MindMapController(
          storage: storage,
          persistAppearance: true,
          enableLocalBridge: false,
        );
        addTearDown(ctrl.dispose);
        await ctrl.initialize();

        await tester.pumpWidget(_wrapWorkbench(ctrl));
        await tester.pumpAndSettle();

        // Both side panels must remain closed on narrow mobile viewport (< 680dp).
        expect(
          _sidePanelForEdge(tester, AetherSidePanelEdge.left).open,
          isFalse,
        );
        expect(
          _sidePanelForEdge(tester, AetherSidePanelEdge.right).open,
          isFalse,
        );

        // Open left drawer on mobile, then dismiss via scrim.
        await tester.tap(find.byKey(const ValueKey('toggle_left_sidebar_btn')));
        await tester.pumpAndSettle();
        expect(
          _sidePanelForEdge(tester, AetherSidePanelEdge.left).open,
          isTrue,
        );

        await tester.tap(find.byKey(const ValueKey('mobile_side_panel_scrim')));
        await tester.pumpAndSettle();
        expect(
          _sidePanelForEdge(tester, AetherSidePanelEdge.left).open,
          isFalse,
        );

        await ctrl.flushSave();

        // Saved desktop panel preferences must remain true!
        expect(ctrl.workspaceLeftSidebarVisible, isTrue);
        expect(ctrl.workspaceInspectorVisible, isTrue);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool('exmind.workspace.leftSidebarVisible'), isTrue);
        expect(prefs.getBool('exmind.workspace.inspectorVisible'), isTrue);
      },
    );

    testWidgets(
      'skips Project Home at startup when initial share link is detected',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'exmind.onboarding.completed': true,
          'exmind.workspace.startupView': StartupViewMode.projectHome.name,
        });
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final storage = _InMemoryStorage();
        final ctrl = MindMapController(
          storage: storage,
          persistAppearance: true,
          enableLocalBridge: false,
        );
        addTearDown(ctrl.dispose);
        await ctrl.initialize();

        await tester.pumpWidget(
          _wrapWorkbench(ctrl, initialShareId: 'demo_share_link_id'),
        );
        await tester.pumpAndSettle();

        expect(find.byType(ProjectHomePage), findsNothing);
      },
    );

    testWidgets(
      'skips Project Home at startup when first-run onboarding is active',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'exmind.onboarding.completed': false,
          'exmind.workspace.startupView': StartupViewMode.projectHome.name,
        });
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final storage = _InMemoryStorage();
        final ctrl = MindMapController(
          storage: storage,
          persistAppearance: true,
          enableLocalBridge: false,
        );
        addTearDown(ctrl.dispose);
        await ctrl.initialize();

        await tester.pumpWidget(
          _wrapWorkbench(
            ctrl,
            enableAutoOnboarding: true,
            persistOnboarding: true,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byType(ProjectHomePage), findsNothing);
      },
    );

    testWidgets(
      'immersive mode and drill-down mode reset to inactive on restart',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          'exmind.onboarding.completed': true,
        });
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final storage = _InMemoryStorage();
        final ctrl1 = MindMapController(
          storage: storage,
          persistAppearance: true,
          enableLocalBridge: false,
        );
        await ctrl1.initialize();
        final childId =
            ctrl1.addChildNode(ctrl1.activeProject!.rootNodeId, startEdit: false)!;
        ctrl1.enterDrillDown(childId);
        expect(ctrl1.isDrilledDown, isTrue);

        await tester.pumpWidget(_wrapWorkbench(ctrl1));
        await tester.pumpAndSettle();

        // Enter immersive mode via F11 shortcut.
        await tester.sendKeyEvent(LogicalKeyboardKey.f11);
        await tester.pumpAndSettle();
        await ctrl1.flushSave();

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        ctrl1.dispose();

        // Restart and verify both modes are inactive.
        final ctrl2 = MindMapController(
          storage: storage,
          persistAppearance: true,
          enableLocalBridge: false,
        );
        addTearDown(ctrl2.dispose);
        await ctrl2.initialize();

        await tester.pumpWidget(_wrapWorkbench(ctrl2));
        await tester.pumpAndSettle();

        expect(ctrl2.isDrilledDown, isFalse);
        expect(find.byKey(const ValueKey('open_home_page_btn')), findsOneWidget);
      },
    );
  });
}
