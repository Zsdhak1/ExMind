import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/canvas/stylus_state.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/ui/canvas_find_bar.dart';
import 'package:exmind/ui/floating_pdf_pip_window.dart';
import 'package:exmind/ui/project_todo_floating_sidebar.dart';
import 'package:exmind/ui/settings_page.dart';
import 'package:exmind/ui/stylus_floating_toolbar.dart';
import 'package:exmind/ui/workbench_chrome_metrics.dart';
import 'package:exmind/ui/workbench_page.dart';
import 'package:flutter/services.dart';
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
  TextScaler textScaler = TextScaler.noScaling,
  AetherDensity density = AetherDensity.standard,
  bool wrapInScaffold = false,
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
    home: wrapInScaffold ? Scaffold(body: child) : child,
  );
}

Future<MindMapController> _createController() async {
  final storage = _MemStorage();
  final ctrl = MindMapController(
    storage: storage,
    persistAppearance: false,
    enableLocalBridge: false,
  );
  await ctrl.initialize();
  return ctrl;
}

void main() {
  testWidgets(
    'shared_preview_banner and DrillDownBreadcrumbBar stack without vertical overlap at 1.0x and 2.0x text scale',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(960, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final ctrl = await _createController();
      addTearDown(ctrl.dispose);

      final shared = MindMapProject.createStarter().copyWith(
        id: 'shared_overlap_test',
        name: '非常长的在线分享导图项目名称用于测试多行折行与顶部居中叠加槽排布',
      );

      for (final scaler in const [
        TextScaler.noScaling,
        TextScaler.linear(2.0),
      ]) {
        await tester.pumpWidget(
          _wrapScaled(
            WorkbenchPage(
              controller: ctrl,
              enableAutoOnboarding: false,
              persistOnboarding: false,
            ),
            textScaler: scaler,
          ),
        );
        await tester.pumpAndSettle();

        ctrl.enterSharedPreviewMode(
          sharedProject: shared,
          shareId: 'share_slot_test',
          expiresAt: DateTime.now().toUtc().add(const Duration(hours: 24)),
        );
        final branchId = ctrl.activeProject!.rootNode!.childrenIds.first;
        ctrl.enterDrillDown(branchId);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final bannerFinder = find.byKey(const ValueKey('shared_preview_banner'));
        final breadcrumbFinder = find.byType(DrillDownBreadcrumbBar);
        expect(bannerFinder, findsOneWidget);
        expect(breadcrumbFinder, findsOneWidget);

        final bannerRect = tester.getRect(bannerFinder);
        final breadcrumbRect = tester.getRect(breadcrumbFinder);

        expect(
          bannerRect.bottom,
          lessThanOrEqualTo(breadcrumbRect.top + 0.5),
          reason:
              'shared_preview_banner ($bannerRect) must sit above DrillDownBreadcrumbBar ($breadcrumbRect) at $scaler',
        );
        expect(
          bannerRect.overlaps(breadcrumbRect),
          isFalse,
          reason: 'Top-center banners must not overlap at $scaler',
        );

        ctrl.exitDrillDown();
        ctrl.exitSharedPreviewMode();
        await tester.pumpAndSettle();
      }
    },
  );

  testWidgets(
    'CanvasFindBar and ProjectTodoFloatingSidebar auto-coordinate below 660px remaining canvas width but coexist on wide desktop',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final ctrl = await _createController();
      addTearDown(ctrl.dispose);

      // 1. Wide desktop (1440px): remaining canvas width >= 660px -> both coexist
      await tester.binding.setSurfaceSize(const Size(1440, 860));
      await tester.pumpWidget(
        _wrapScaled(
          WorkbenchPage(
            controller: ctrl,
            enableAutoOnboarding: false,
            persistOnboarding: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Expand ProjectTodoFloatingSidebar
      await tester.tap(find.byKey(const ValueKey('project_todo_floating_pill')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ProjectTodoFloatingSidebar>(
              find.byType(ProjectTodoFloatingSidebar),
            )
            .expanded,
        isTrue,
      );

      // Open CanvasFindBar with Ctrl+F
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();

      expect(find.byType(CanvasFindBar), findsOneWidget);
      expect(
        tester
            .widget<ProjectTodoFloatingSidebar>(
              find.byType(ProjectTodoFloatingSidebar),
            )
            .expanded,
        isTrue,
        reason: 'Both Todo sidebar and FindBar should stay open at wide 1440px',
      );
      final todoRectWide = tester.getRect(
        find.byType(ProjectTodoFloatingSidebar),
      );
      final findRectWide = tester.getRect(find.byType(CanvasFindBar));
      expect(todoRectWide.overlaps(findRectWide), isFalse);

      // 2. Narrow desktop (690px, > 680px mobile drawer cutoff, but remaining canvas width < 660px)
      await tester.binding.setSurfaceSize(const Size(690, 800));
      await tester.pumpAndSettle();

      // Post-frame reconciliation collapses Todo sidebar when FindBar is open and availW < 660px
      expect(find.byType(CanvasFindBar), findsOneWidget);
      expect(
        tester
            .widget<ProjectTodoFloatingSidebar>(
              find.byType(ProjectTodoFloatingSidebar),
            )
            .expanded,
        isFalse,
        reason:
            'Todo sidebar must auto-collapse when remaining canvas width drops below 660px while FindBar is open',
      );

      // Expanding Todo sidebar while remaining canvas width < 660px must auto-close FindBar
      await tester.tap(find.byKey(const ValueKey('project_todo_floating_pill')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ProjectTodoFloatingSidebar>(
              find.byType(ProjectTodoFloatingSidebar),
            )
            .expanded,
        isTrue,
      );
      expect(
        find.byType(CanvasFindBar),
        findsNothing,
        reason:
            'Expanding Todo sidebar must auto-close FindBar when remaining canvas width < 660px',
      );

      // Re-opening FindBar while Todo sidebar is expanded must auto-collapse Todo sidebar
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.byType(CanvasFindBar), findsOneWidget);
      expect(
        tester
            .widget<ProjectTodoFloatingSidebar>(
              find.byType(ProjectTodoFloatingSidebar),
            )
            .expanded,
        isFalse,
        reason:
            'Opening FindBar must auto-collapse Todo sidebar when remaining canvas width < 660px',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'FloatingPdfPipWindow spawns and snaps to all four corners strictly within leftSafeInset and rightSafeInset, and handles narrow availWidth safely',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final node = MindNode(
        id: 'pdf_bounds_test',
        kind: NodeKind.file,
        title: 'Sidebar_Aware_Bounds.pdf',
        payload: NodePayload(
          pageCount: 5,
          previewPage: 1,
          onlineViewable: true,
        ),
      );

      const viewport = Size(1280, 800);
      const leftInset = 240.0;
      const rightInset = 320.0;
      await tester.binding.setSurfaceSize(viewport);

      Widget buildPip({
        required Size size,
        required double left,
        required double right,
      }) => Stack(
        children: [
          FloatingPdfPipWindow(
            node: node,
            viewportSize: size,
            topSafeInset: 56,
            bottomSafeInset: 68,
            leftSafeInset: left,
            rightSafeInset: right,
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
        _wrapScaled(
          buildPip(size: viewport, left: leftInset, right: rightInset),
          wrapInScaffold: true,
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);

      final pipFinder = find.byKey(const ValueKey('floating_pdf_pip_window'));
      expect(pipFinder, findsOneWidget);

      void expectInsideHorizontalBounds(String label) {
        final rect = tester.getRect(pipFinder);
        expect(
          rect.left,
          greaterThanOrEqualTo(leftInset - 0.5),
          reason: '$label left (${rect.left}) must be >= leftSafeInset ($leftInset)',
        );
        expect(
          rect.right,
          lessThanOrEqualTo(viewport.width - rightInset + 0.5),
          reason:
              '$label right (${rect.right}) must be <= viewportWidth - rightSafeInset (${viewport.width - rightInset})',
        );
      }

      // Initial spawn must be clear of right inspector
      expectInsideHorizontalBounds('initial spawn');

      // Snap to all four corners via window controls menu
      for (final menuLabel in const ['移至左上角', '移至右上角', '移至左下角', '移至右下角']) {
        await tester.tap(find.byKey(const ValueKey('pip_window_controls_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.text(menuLabel));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expectInsideHorizontalBounds(menuLabel);
      }

      // Narrow unobstructed band (availWidth = 200 < 260 minWidth) must clamp without ArgumentError
      const narrowViewport = Size(700, 720);
      await tester.binding.setSurfaceSize(narrowViewport);
      await tester.pumpWidget(
        _wrapScaled(
          buildPip(size: narrowViewport, left: 240, right: 260),
          wrapInScaffold: true,
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      final narrowRect = tester.getRect(pipFinder);
      expect(narrowRect.left, greaterThanOrEqualTo(240 - 0.5));
      expect(narrowRect.right, lessThanOrEqualTo(700 - 260 + 0.5));
    },
  );

  testWidgets(
    'All five chrome bars scale cleanly at 1.5x and 2.0x text scale, clamp at 2.0x, and keep overlays unobstructed',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final ctrl = await _createController();
      addTearDown(ctrl.dispose);
      final stylusCtrl = StylusController();
      addTearDown(stylusCtrl.dispose);

      // 1. Verify chrome height scaling helper clamps at 2.0x
      double? h1, h15, h2, h3;
      for (final entry in [
        (TextScaler.noScaling, (double v) => h1 = v),
        (const TextScaler.linear(1.5), (double v) => h15 = v),
        (const TextScaler.linear(2.0), (double v) => h2 = v),
        (const TextScaler.linear(3.0), (double v) => h3 = v),
      ]) {
        await tester.pumpWidget(
          _wrapScaled(
            Builder(
              builder: (context) {
                entry.$2(desktopTopBarHeight(context, isTouch: false));
                return const SizedBox.shrink();
              },
            ),
            textScaler: entry.$1,
            wrapInScaffold: true,
          ),
        );
      }
      expect(h1, 44.0);
      expect(h15!, greaterThan(h1!));
      expect(h2!, greaterThan(h15!));
      expect(h3, equals(h2), reason: 'Chrome bar height growth must clamp at 2.0x');

      // 2. MobileWorkbenchTopBar & MobileWorkbenchBottomBar at 360px across 1.0x, 1.5x, 2.0x
      await tester.binding.setSurfaceSize(const Size(360, 740));
      double? mobileTopH1, mobileTopH2, mobileBottomH1, mobileBottomH2;
      for (final scaler in const [
        TextScaler.noScaling,
        TextScaler.linear(1.5),
        TextScaler.linear(2.0),
      ]) {
        await tester.pumpWidget(
          _wrapScaled(
            WorkbenchPage(
              controller: ctrl,
              enableAutoOnboarding: false,
              persistOnboarding: false,
            ),
            textScaler: scaler,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final topBarRect = tester.getRect(
          find.byKey(const ValueKey('mobile_workbench_top_bar')),
        );
        final nodeBottomBarRect = tester.getRect(
          find.byKey(const ValueKey('mobile_node_thumb_bar')),
        );
        ctrl.clearSelection();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final browseBottomBarRect = tester.getRect(
          find.byKey(const ValueKey('mobile_canvas_thumb_bar')),
        );
        expect(browseBottomBarRect.height, equals(nodeBottomBarRect.height));
        ctrl.selectNode(ctrl.activeProject!.rootNodeId);
        await tester.pumpAndSettle();
        if (scaler == TextScaler.noScaling) {
          mobileTopH1 = topBarRect.height;
          mobileBottomH1 = browseBottomBarRect.height;
        } else if (scaler == const TextScaler.linear(2.0)) {
          mobileTopH2 = topBarRect.height;
          mobileBottomH2 = browseBottomBarRect.height;
        }
      }
      expect(mobileTopH2!, greaterThan(mobileTopH1!));
      expect(mobileBottomH2!, greaterThan(mobileBottomH1!));

      // 3. StylusFloatingToolbar (collapsed & expanded with eraser label) at 1.5x & 2.0x
      stylusCtrl.setActiveTool(InkToolKind.eraser);
      for (final collapsed in const [true, false]) {
        if (stylusCtrl.toolbarCollapsed != collapsed) {
          stylusCtrl.toggleToolbarCollapsed();
        }
        for (final scaler in const [
          TextScaler.linear(1.5),
          TextScaler.linear(2.0),
        ]) {
          await tester.pumpWidget(
            _wrapScaled(
              Center(
                child: StylusFloatingToolbar(
                  controller: stylusCtrl,
                  canUndo: true,
                  canRedo: false,
                  onUndo: () {},
                  onRedo: () {},
                  onClearCanvasInk: () {},
                  onClose: () {},
                ),
              ),
              textScaler: scaler,
              wrapInScaffold: true,
            ),
          );
          await tester.pump();
          expect(tester.takeException(), isNull);
          final rect = tester.getRect(
            find.byKey(const ValueKey('stylus_floating_toolbar')),
          );
          expect(rect.height, greaterThan(48.0));
        }
      }

      // 4. Desktop top bar + immersive_exit_pill + topOverlaysY clearance at 2.0x
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      await tester.pumpWidget(
        _wrapScaled(
          WorkbenchPage(
            controller: ctrl,
            enableAutoOnboarding: false,
            persistOnboarding: false,
          ),
          textScaler: const TextScaler.linear(2.0),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final todoPillTopAt2x = tester
          .getRect(find.byKey(const ValueKey('project_todo_floating_pill')))
          .top;
      expect(
        todoPillTopAt2x,
        greaterThan(56.0),
        reason: 'topOverlaysY must shift down at 2.0x text scale',
      );

      // Enter immersive mode via F11 and verify immersive_exit_pill scales without overflow
      await tester.sendKeyEvent(LogicalKeyboardKey.f11);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final immersiveFinder = find.byKey(const ValueKey('immersive_exit_pill'));
      if (immersiveFinder.evaluate().isNotEmpty) {
        final immersiveRect = tester.getRect(immersiveFinder);
        expect(immersiveRect.height, greaterThan(32.0));
      }

      // 5. SettingsPage mobile nav pills & status badges at 360px with 1.5x and 2.0x scale
      await tester.binding.setSurfaceSize(const Size(360, 740));
      double? categoryBarH1, categoryBarH2;
      for (final scaler in const [
        TextScaler.noScaling,
        TextScaler.linear(1.5),
        TextScaler.linear(2.0),
      ]) {
        await tester.pumpWidget(
          _wrapScaled(
            SettingsPage(controller: ctrl),
            textScaler: scaler,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final barRect = tester.getRect(
          find.byKey(const ValueKey('settings_mobile_category_bar')),
        );
        if (scaler == TextScaler.noScaling) {
          categoryBarH1 = barRect.height;
        } else if (scaler == const TextScaler.linear(2.0)) {
          categoryBarH2 = barRect.height;
        }
        // Each mobile nav pill must have a finite bounded width so Flexible can truncate cleanly
        final firstPill = tester.getRect(
          find.byKey(const ValueKey('settings_nav_appearance')),
        );
        expect(firstPill.width, lessThanOrEqualTo(240.0 + 0.5));
        expect(
          firstPill.bottom,
          lessThanOrEqualTo(barRect.bottom + 0.5),
          reason: 'Mobile nav pill must not be clipped vertically by category bar at $scaler',
        );
      }
      expect(categoryBarH1, greaterThanOrEqualTo(48.0));
      expect(
        categoryBarH2!,
        greaterThan(categoryBarH1!),
        reason: 'settings_mobile_category_bar must expand vertically at 2.0x text scale',
      );
    },
  );

  testWidgets(
    'AetherWindowHitScope.titleBarHeight and inner desktop AetherFloatingBar pills scale in lockstep at 2.0x',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(1280, 800));

      final ctrl = await _createController();
      addTearDown(ctrl.dispose);

      double? titleBarH1, titleBarH2;
      double? sheetTabsH1, sheetTabsH2;

      for (final scaler in const [
        TextScaler.noScaling,
        TextScaler.linear(2.0),
      ]) {
        await tester.pumpWidget(
          _wrapScaled(
            WorkbenchPage(
              controller: ctrl,
              enableAutoOnboarding: false,
              persistOnboarding: false,
            ),
            textScaler: scaler,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final hitScope = tester.widget<AetherWindowHitScope>(
          find.byType(AetherWindowHitScope),
        );
        final sheetTabsRect = tester.getRect(
          find.byKey(const ValueKey('sheet_tabs_pill')),
        );
        if (scaler == TextScaler.noScaling) {
          titleBarH1 = hitScope.titleBarHeight;
          sheetTabsH1 = sheetTabsRect.height;
        } else {
          titleBarH2 = hitScope.titleBarHeight;
          sheetTabsH2 = sheetTabsRect.height;
        }
      }

      expect(titleBarH1, 48.0);
      expect(
        titleBarH2,
        68.0,
        reason: 'AetherWindowHitScope.titleBarHeight must scale by +20px at 2.0x',
      );
      expect(
        sheetTabsH2! - sheetTabsH1!,
        closeTo(20.0, 1.0),
        reason: 'Inner desktop AetherFloatingBar pills must grow by desktopBarScaleDelta at 2.0x',
      );
    },
  );

  testWidgets(
    'top_center_overlay_slot keeps narrow DrillDownBreadcrumbBar centered on medium viewports and stacks below CanvasFindBar on narrow screens without overlap',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final ctrl = await _createController();
      addTearDown(ctrl.dispose);

      // 1. Medium viewport (820px) with only DrillDownBreadcrumbBar + collapsed Todo pill:
      // Breadcrumb is narrow (~260px), so it must remain horizontally centered instead of shifting right for 640px.
      await tester.binding.setSurfaceSize(const Size(820, 760));
      await tester.pumpWidget(
        _wrapScaled(
          WorkbenchPage(
            controller: ctrl,
            enableAutoOnboarding: false,
            persistOnboarding: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final rootId = ctrl.activeProject!.rootNodeId;
      final branchId = ctrl.activeProject!.rootNode!.childrenIds.first;
      ctrl.renameNode(rootId, '主图');
      ctrl.renameNode(branchId, '分支');
      ctrl.enterDrillDown(branchId);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final breadcrumbRect = tester.getRect(
        find.byKey(const ValueKey('drill_down_banner')),
      );
      expect(
        (breadcrumbRect.center.dx - 410.0).abs(),
        lessThanOrEqualTo(2.0),
        reason: 'Narrow DrillDownBreadcrumbBar must stay centered on 820px viewport ($breadcrumbRect)',
      );

      // 2. Narrow phone viewport (360px) with CanvasFindBar + shared_preview_banner + DrillDownBreadcrumbBar:
      // top_center_overlay_slot must stack vertically below CanvasFindBar with zero overlap.
      await tester.binding.setSurfaceSize(const Size(360, 740));
      final shared = MindMapProject.createStarter().copyWith(
        id: 'shared_narrow_stack_test',
        name: '窄屏防重叠测试',
      );
      ctrl.enterSharedPreviewMode(
        sharedProject: shared,
        shareId: 'share_narrow_test',
        expiresAt: DateTime.now().toUtc().add(const Duration(hours: 24)),
      );
      ctrl.enterDrillDown(ctrl.activeProject!.rootNode!.childrenIds.first);
      await tester.pumpAndSettle();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final findBarRect = tester.getRect(find.byType(CanvasFindBar));
      final slotRect = tester.getRect(
        find.byKey(const ValueKey('top_center_overlay_slot')),
      );
      expect(
        findBarRect.overlaps(slotRect),
        isFalse,
        reason: 'CanvasFindBar ($findBarRect) must not overlap top_center_overlay_slot ($slotRect) at 360px',
      );
      expect(
        findBarRect.bottom,
        lessThanOrEqualTo(slotRect.top + 0.5),
        reason: 'top_center_overlay_slot must stack below CanvasFindBar on narrow screens',
      );

      ctrl.exitDrillDown();
      ctrl.exitSharedPreviewMode();
      await tester.pumpAndSettle();
    },
  );
}
