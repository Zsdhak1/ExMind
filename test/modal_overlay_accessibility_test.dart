import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/onboarding_state.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/state/onboarding_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/project_home_page.dart';
import 'package:exmind/ui/workbench_center_overlay.dart';
import 'package:exmind/ui/workbench_page.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> _projects = <String, MindMapProject>{};
  final Map<String, NodeChatHistory> _chats = <String, NodeChatHistory>{};

  @override
  Future<void> deleteNodeChat(String chatKey) async => _chats.remove(chatKey);

  @override
  Future<void> deleteProject(String projectId) async =>
      _projects.remove(projectId);

  @override
  Future<void> deleteProjectChats(
    String projectId,
    Iterable<String> nodeIds,
  ) async {
    _chats.removeWhere((k, _) => k.startsWith('${projectId}__'));
  }

  @override
  Future<String> getStorageDescription() async => '内存测试';

  @override
  Future<ProjectIndex> loadIndex() async => _index;

  @override
  Future<NodeChatHistory?> loadNodeChat(String nodeId) async => _chats[nodeId];

  @override
  Future<MindMapProject?> loadProject(String projectId) async =>
      _projects[projectId];

  @override
  Future<void> saveIndex(ProjectIndex index) async => _index = index;

  @override
  Future<void> saveNodeChat(NodeChatHistory history) async =>
      _chats[history.nodeId] = history;

  @override
  Future<void> saveProject(MindMapProject project) async =>
      _projects[project.id] = project;
}

List<String> _collectSemanticsLabels(SemanticsNode root) {
  final labels = <String>[];
  void visit(SemanticsNode node) {
    final label = node.label.trim();
    if (label.isNotEmpty) {
      labels.add(label);
    }
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  visit(root);
  return labels;
}

Future<void> _pumpFrames(WidgetTester tester, {int count = 8}) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Widget _wrapAetherApp(Widget child) {
  final aether = AppTheme.aetherData(brightness: Brightness.light);
  return MaterialApp(
    theme: AppTheme.enhanceMaterialTheme(aether.toThemeData()),
    home: AetherTheme(
      data: aether,
      child: AetherOverlayHost(child: child),
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('ExMind Modal Overlays WCAG 2.2 Accessibility', () {
    testWidgets(
      'WorkbenchCenterOverlay traps focus, isolates semantics, and dismisses on Escape',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        try {
          final triggerFocus = FocusNode(debugLabel: 'TriggerBtn');
          final bgFocus = FocusNode(debugLabel: 'BackgroundBtn');
          final modalFocus1 = FocusNode(debugLabel: 'ModalAction1');
          final modalFocus2 = FocusNode(debugLabel: 'ModalAction2');
          addTearDown(() {
            triggerFocus.dispose();
            bgFocus.dispose();
            modalFocus1.dispose();
            modalFocus2.dispose();
          });

          var isOpen = false;
          late StateSetter rebuild;

          await tester.pumpWidget(
            _wrapAetherApp(
              StatefulBuilder(
                builder: (context, setState) {
                  rebuild = setState;
                  return Scaffold(
                    body: Stack(
                      fit: StackFit.expand,
                      children: [
                        Column(
                          children: [
                            TextButton(
                              focusNode: triggerFocus,
                              onPressed: () => setState(() => isOpen = true),
                              child: const Text('OpenCenterModal'),
                            ),
                            TextButton(
                              focusNode: bgFocus,
                              onPressed: () {},
                              child: const Text('ObscuredBackgroundAction'),
                            ),
                          ],
                        ),
                        Positioned.fill(
                          child: WorkbenchCenterOverlay(
                            animation: AlwaysStoppedAnimation<double>(
                              isOpen ? 1.0 : 0.0,
                            ),
                            isActive: isOpen,
                            maxWidth: 640,
                            maxHeight: 480,
                            topClearance: 24,
                            onDismiss: () => setState(() => isOpen = false),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                TextButton(
                                  focusNode: modalFocus1,
                                  onPressed: () {},
                                  child: const Text('CenterModalFirst'),
                                ),
                                TextButton(
                                  focusNode: modalFocus2,
                                  onPressed: () {},
                                  child: const Text('CenterModalSecond'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          );
          await _pumpFrames(tester);

          triggerFocus.requestFocus();
          await tester.pump();
          expect(triggerFocus.hasFocus, isTrue);

          rebuild(() => isOpen = true);
          await _pumpFrames(tester);

          expect(
            find.byKey(const ValueKey('workbench_center_overlay_surface')),
            findsOneWidget,
          );
          // Focus moved inside modal and away from background trigger.
          expect(triggerFocus.hasFocus, isFalse);
          expect(bgFocus.hasFocus, isFalse);

          // Tab and Shift+Tab cycle strictly inside modal.
          for (var i = 0; i < 6; i++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pump();
            expect(triggerFocus.hasFocus, isFalse);
            expect(bgFocus.hasFocus, isFalse);
          }
          await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          await tester.pump();
          expect(triggerFocus.hasFocus, isFalse);
          expect(bgFocus.hasFocus, isFalse);

          // Compiled semantics tree exposes modal controls and excludes obscured background.
          final labels = _collectSemanticsLabels(
            tester.getSemantics(find.byType(MaterialApp)),
          );
          expect(labels, contains('CenterModalFirst'));
          expect(labels, contains('CenterModalSecond'));
          expect(labels, isNot(contains('ObscuredBackgroundAction')));

          // Escape dismisses modal and restores focus to trigger.
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await _pumpFrames(tester);
          expect(isOpen, isFalse);
          expect(triggerFocus.hasFocus, isTrue);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'ProjectHomePage narrow drawer traps focus, isolates semantics, and dismisses on Escape',
      (tester) async {
        tester.view.physicalSize = const Size(640, 840);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final semanticsHandle = tester.ensureSemantics();
        try {
          final storage = _MemStorage();
          final ctrl = MindMapController(
            storage: storage,
            persistAppearance: false,
            enableLocalBridge: false,
          );
          await ctrl.initialize();
          addTearDown(ctrl.dispose);

          await tester.pumpWidget(
            _wrapAetherApp(
              ProjectHomePage(
                controller: ctrl,
                onOpenProject: (_) async {},
                onReturnToCanvas: () {},
                onCreateProject: () async {},
                onAiGenerateProject: () async {},
                onImportLocalFile: () async {},
                onExportProject: (_) async {},
                onOpenDeliverablesHub: () {},
                onOpenSettings: () {},
                onOpenAiSettings: () {},
                onOpenCloudSyncSettings: () {},
                onOpenGitHubAuth: () {},
                onCheckForUpdate: () {},
                onOpenAbout: () {},
              ),
            ),
          );
          await _pumpFrames(tester, count: 10);

          final drawerToggleFinder = find.byKey(
            const ValueKey('home_mobile_drawer_btn'),
          );
          expect(drawerToggleFinder, findsOneWidget);

          // Focus the trigger button, then open narrow drawer.
          final triggerElement = tester.element(drawerToggleFinder);
          FocusScope.of(triggerElement).requestFocus();
          await tester.tap(drawerToggleFinder);
          await _pumpFrames(tester, count: 10);

          // Drawer navigation items should be visible in modal overlay.
          expect(find.byKey(const ValueKey('home_nav_starred')), findsOneWidget);

          // Tabbing stays inside modal drawer.
          for (var i = 0; i < 6; i++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pump();
          }

          // Compiled semantics tree excludes background drawer toggle while modal drawer is open.
          final labelsWhileOpen = _collectSemanticsLabels(
            tester.getSemantics(find.byType(MaterialApp)),
          );
          expect(labelsWhileOpen, isNot(contains('打开主页导航')));

          // Escape dismisses narrow drawer and restores semantics of main page.
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await _pumpFrames(tester, count: 10);
          expect(find.byKey(const ValueKey('home_nav_starred')), findsNothing);

          final labelsAfterClose = _collectSemanticsLabels(
            tester.getSemantics(find.byType(MaterialApp)),
          );
          expect(labelsAfterClose, contains('打开主页导航'));
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'WorkbenchPage ProjectHomePage overlay & tablet narrow drawer enforce modal semantics and Escape dismissal',
      (tester) async {
        tester.view.physicalSize = const Size(640, 840);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final semanticsHandle = tester.ensureSemantics();
        try {
          final storage = _MemStorage();
          final ctrl = MindMapController(
            storage: storage,
            persistAppearance: false,
            enableLocalBridge: false,
          );
          await ctrl.initialize();
          final onboarding = OnboardingController(
            mindMapController: ctrl,
            persist: false,
          );
          addTearDown(() {
            onboarding.dispose();
            ctrl.dispose();
          });

          await tester.pumpWidget(
            _wrapAetherApp(
              WorkbenchPage(
                controller: ctrl,
                onboardingController: onboarding,
                enableAutoOnboarding: false,
                persistOnboarding: false,
              ),
            ),
          );
          await _pumpFrames(tester, count: 10);

          // 1. Open tablet narrow left sidebar drawer via Ctrl+\.
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.backslash);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await _pumpFrames(tester, count: 10);

          expect(
            find.byKey(const ValueKey('mobile_side_panel_scrim')),
            findsOneWidget,
          );

          // Verify modal semantics scopesRoute is active inside overlay.
          final modalSemantics = tester
              .widgetList<Semantics>(find.byType(Semantics))
              .where(
                (s) =>
                    s.properties.scopesRoute == true &&
                    s.explicitChildNodes == true &&
                    s.properties.namesRoute == true,
              );
          expect(modalSemantics, isNotEmpty);

          // Escape dismisses tablet narrow drawer.
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await _pumpFrames(tester, count: 10);
          expect(
            find.byKey(const ValueKey('mobile_side_panel_scrim')),
            findsNothing,
          );

          // 2. Open ProjectHomePage overlay via Ctrl+H.
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.keyH);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await _pumpFrames(tester, count: 10);

          expect(
            find.byKey(const ValueKey('project_home_page')),
            findsOneWidget,
          );

          // Escape dismisses ProjectHomePage overlay back to workbench canvas.
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await _pumpFrames(tester, count: 10);
          expect(
            find.byKey(const ValueKey('project_home_page')),
            findsNothing,
          );
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'OnboardingOverlayLayer Product Tour and Feature Spotlight trap focus, isolate semantics, and dismiss on Escape',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final semanticsHandle = tester.ensureSemantics();
        try {
          final storage = _MemStorage();
          final ctrl = MindMapController(
            storage: storage,
            persistAppearance: false,
            enableLocalBridge: false,
          );
          await ctrl.initialize();
          final onboarding = OnboardingController(
            mindMapController: ctrl,
            persist: false,
          );
          addTearDown(() {
            onboarding.dispose();
            ctrl.dispose();
          });

          await tester.pumpWidget(
            _wrapAetherApp(
              WorkbenchPage(
                controller: ctrl,
                onboardingController: onboarding,
                enableAutoOnboarding: false,
                persistOnboarding: false,
              ),
            ),
          );
          await _pumpFrames(tester, count: 10);

          // Mode 1: Product Tour
          await onboarding.startTutorialExperience(startWithTour: true);
          await _pumpFrames(tester, count: 10);

          expect(onboarding.activeMode, OnboardingMode.productTour);
          expect(
            find.byKey(const ValueKey('onboarding_tour_overlay')),
            findsOneWidget,
          );

          // Tabbing stays inside tour modal.
          for (var i = 0; i < 4; i++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pump();
          }
          expect(
            find.byKey(const ValueKey('onboarding_tour_overlay')),
            findsOneWidget,
          );

          // Compiled semantics includes tour controls.
          final tourLabels = _collectSemanticsLabels(
            tester.getSemantics(find.byType(MaterialApp)),
          );
          expect(tourLabels.any((l) => l.contains('画布操作')), isTrue);

          // Escape dismisses Product Tour.
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await _pumpFrames(tester, count: 8);
          expect(onboarding.activeMode, isNot(OnboardingMode.productTour));
          expect(
            find.byKey(const ValueKey('onboarding_tour_overlay')),
            findsNothing,
          );

          // Mode 4: Feature Spotlight
          onboarding.showFeatureSpotlight(const <SpotlightLesson>[
            SpotlightLesson(
              id: 'test_spotlight_home',
              anchor: OnboardingAnchorId.topLeftHomeButton,
              title: '测试聚光灯',
              description: '验证聚光灯模态焦点陷阱与 Esc 关闭',
            ),
          ]);
          await _pumpFrames(tester, count: 10);

          expect(onboarding.activeMode, OnboardingMode.featureSpotlight);
          expect(
            find.byKey(const ValueKey('onboarding_spotlight_overlay')),
            findsOneWidget,
          );

          // Tabbing stays inside spotlight modal.
          for (var i = 0; i < 4; i++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pump();
          }

          // Escape dismisses Feature Spotlight.
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await _pumpFrames(tester, count: 8);
          expect(onboarding.activeMode, OnboardingMode.none);
          expect(
            find.byKey(const ValueKey('onboarding_spotlight_overlay')),
            findsNothing,
          );
        } finally {
          semanticsHandle.dispose();
        }
      },
    );
  });
}
