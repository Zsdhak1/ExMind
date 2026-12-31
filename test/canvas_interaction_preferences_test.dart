import 'package:exmind/canvas/edge_painter.dart';
import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/ui/settings_page.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> _projects = <String, MindMapProject>{};
  final Map<String, NodeChatHistory> _chats = <String, NodeChatHistory>{};

  @override
  Future<void> deleteProject(String projectId) async =>
      _projects.remove(projectId);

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
  Future<void> deleteNodeChat(String chatKey) async => _chats.remove(chatKey);

  @override
  Future<void> deleteProjectChats(
    String projectId,
    Iterable<String> nodeIds,
  ) async {}

  @override
  Future<void> saveProject(MindMapProject project) async =>
      _projects[project.id] = project;
}

Future<MindMapController> _pumpWorkbench(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(1440, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  await tester.pumpWidget(ExMindApp(storage: _MemStorage()));
  await tester.pumpAndSettle();

  return tester.widget<MindMapCanvas>(find.byType(MindMapCanvas)).controller;
}

CanvasCameraNotifier _cameraOf(WidgetTester tester) {
  return tester
      .widget<CanvasDotGridLayer>(find.byType(CanvasDotGridLayer))
      .camera;
}

Future<void> _doubleTapBlank(WidgetTester tester, Offset pos) async {
  await tester.tapAt(pos);
  await tester.pump(const Duration(milliseconds: 80));
  await tester.tapAt(pos);
  await tester.pumpAndSettle();
}

void main() {
  group('Canvas interaction preferences persistence', () {
    test('defaults, setters, SharedPreferences persistence, and reset', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final ctrl = MindMapController(
        storage: _MemStorage(),
        persistAppearance: true,
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();

      expect(ctrl.canvasWheelMode, CanvasWheelMode.zoom);
      expect(
        ctrl.canvasBlankDoubleClickAction,
        CanvasBlankDoubleClickAction.createFloatingNode,
      );

      var notifications = 0;
      ctrl.addListener(() => notifications++);
      final initialAppearanceRev = ctrl.appearanceRevision.value;

      // No-op when setting identical value.
      ctrl.setCanvasWheelMode(CanvasWheelMode.zoom);
      ctrl.setCanvasBlankDoubleClickAction(
        CanvasBlankDoubleClickAction.createFloatingNode,
      );
      expect(notifications, 0);
      expect(ctrl.appearanceRevision.value, initialAppearanceRev);

      // Updating both preferences bumps revision, notifies, and persists.
      ctrl.setCanvasWheelMode(CanvasWheelMode.pan);
      expect(ctrl.canvasWheelMode, CanvasWheelMode.pan);
      expect(ctrl.appearanceRevision.value, initialAppearanceRev + 1);
      expect(notifications, 1);

      ctrl.setCanvasBlankDoubleClickAction(
        CanvasBlankDoubleClickAction.fitToScreen,
      );
      expect(
        ctrl.canvasBlankDoubleClickAction,
        CanvasBlankDoubleClickAction.fitToScreen,
      );
      expect(ctrl.appearanceRevision.value, initialAppearanceRev + 2);
      expect(notifications, 2);

      // Wait for debounced appearance save (250ms).
      await Future<void>.delayed(const Duration(milliseconds: 400));

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getInt('exmind.appearance.canvasWheelMode'),
        CanvasWheelMode.pan.index,
      );
      expect(
        prefs.getInt('exmind.appearance.canvasBlankDoubleClickAction'),
        CanvasBlankDoubleClickAction.fitToScreen.index,
      );

      // Reload into a fresh controller.
      final reloaded = MindMapController(
        storage: _MemStorage(),
        persistAppearance: true,
      );
      addTearDown(reloaded.dispose);
      await reloaded.initialize();
      expect(reloaded.canvasWheelMode, CanvasWheelMode.pan);
      expect(
        reloaded.canvasBlankDoubleClickAction,
        CanvasBlankDoubleClickAction.fitToScreen,
      );

      // Reset restores defaults.
      reloaded.resetAppearanceSettings();
      expect(reloaded.canvasWheelMode, CanvasWheelMode.zoom);
      expect(
        reloaded.canvasBlankDoubleClickAction,
        CanvasBlankDoubleClickAction.createFloatingNode,
      );
    });

    test('falls back to defaults when stored indices are out of range', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'exmind.appearance.canvasWheelMode': 99,
        'exmind.appearance.canvasBlankDoubleClickAction': -1,
      });
      final ctrl = MindMapController(
        storage: _MemStorage(),
        persistAppearance: true,
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();

      expect(ctrl.canvasWheelMode, CanvasWheelMode.zoom);
      expect(
        ctrl.canvasBlankDoubleClickAction,
        CanvasBlankDoubleClickAction.createFloatingNode,
      );
    });
  });

  group('SettingsPage canvas interaction controls', () {
    testWidgets(
      'shows both segmented controls under 键盘与交互 and updates controller immediately',
      (WidgetTester tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final ctrl = await _pumpWorkbench(tester);

        // Open Settings via Ctrl+,
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.comma);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.comma);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();

        expect(find.byType(SettingsPage), findsOneWidget);
        expect(find.text('键盘与交互'), findsOneWidget);

        final wheelRow = find.byKey(
          const ValueKey('settings_canvas_wheel_mode_row'),
        );
        final blankRow = find.byKey(
          const ValueKey('settings_canvas_blank_double_click_row'),
        );
        await tester.ensureVisible(blankRow);
        await tester.pumpAndSettle();

        expect(wheelRow, findsOneWidget);
        expect(blankRow, findsOneWidget);

        // Switch wheel mode to pan.
        await tester.tap(find.text('平移画布'));
        await tester.pumpAndSettle();
        expect(ctrl.canvasWheelMode, CanvasWheelMode.pan);

        // Switch wheel mode back to zoom.
        await tester.tap(find.text('缩放画布'));
        await tester.pumpAndSettle();
        expect(ctrl.canvasWheelMode, CanvasWheelMode.zoom);

        // Switch blank double-click action through all three enum values.
        await tester.tap(find.text('适应屏幕'));
        await tester.pumpAndSettle();
        expect(
          ctrl.canvasBlankDoubleClickAction,
          CanvasBlankDoubleClickAction.fitToScreen,
        );

        await tester.tap(find.text('无动作'));
        await tester.pumpAndSettle();
        expect(
          ctrl.canvasBlankDoubleClickAction,
          CanvasBlankDoubleClickAction.none,
        );

        await tester.tap(find.text('自由主题'));
        await tester.pumpAndSettle();
        expect(
          ctrl.canvasBlankDoubleClickAction,
          CanvasBlankDoubleClickAction.createFloatingNode,
        );
      },
    );
  });

  group('MindMapCanvas pointer scroll behavior', () {
    testWidgets('zoom mode zooms by 10% and pan mode pans / Shift pans horizontally / Ctrl & Meta zoom', (
      WidgetTester tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final ctrl = await _pumpWorkbench(tester);
      final camera = _cameraOf(tester);
      final canvasRect = tester.getRect(find.byType(MindMapCanvas));
      final focal = canvasRect.center;

      // 1. Default zoom mode zooms in by 10% on upward scroll.
      final initialScale = camera.scale;
      tester.binding.handlePointerEvent(
        PointerScrollEvent(
          position: focal,
          scrollDelta: const Offset(0, -120),
        ),
      );
      await tester.pump();
      expect(camera.scale, closeTo(initialScale * 1.1, 0.001));

      // Downward scroll zooms back out by 1 / 1.1.
      final zoomedInScale = camera.scale;
      tester.binding.handlePointerEvent(
        PointerScrollEvent(
          position: focal,
          scrollDelta: const Offset(0, 120),
        ),
      );
      await tester.pump();
      expect(camera.scale, closeTo(zoomedInScale / 1.1, 0.001));

      // 2. Switch to pan mode: normal scroll pans without changing scale.
      ctrl.setCanvasWheelMode(CanvasWheelMode.pan);
      await tester.pump();

      final scaleBeforePan = camera.scale;
      final panBeforeScroll = camera.pan;
      tester.binding.handlePointerEvent(
        PointerScrollEvent(
          position: focal,
          scrollDelta: const Offset(20, 60),
        ),
      );
      await tester.pump();
      expect(camera.scale, closeTo(scaleBeforePan, 0.0001));
      expect(camera.pan, panBeforeScroll + const Offset(-20, -60));

      // 3. Shift + vertical scroll (dx == 0) maps to horizontal pan.
      final panBeforeShift = camera.pan;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      tester.binding.handlePointerEvent(
        PointerScrollEvent(
          position: focal,
          scrollDelta: const Offset(0, 80),
        ),
      );
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(camera.scale, closeTo(scaleBeforePan, 0.0001));
      expect(camera.pan, panBeforeShift + const Offset(-80, 0));

      // 4. Ctrl + scroll zooms around pointer in pan mode.
      final scaleBeforeCtrl = camera.scale;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      tester.binding.handlePointerEvent(
        PointerScrollEvent(
          position: focal,
          scrollDelta: const Offset(0, -120),
        ),
      );
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(camera.scale, closeTo(scaleBeforeCtrl * 1.1, 0.001));

      // 5. Meta + scroll also zooms around pointer in pan mode.
      final scaleBeforeMeta = camera.scale;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      tester.binding.handlePointerEvent(
        PointerScrollEvent(
          position: focal,
          scrollDelta: const Offset(0, 120),
        ),
      );
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pump();
      expect(camera.scale, closeTo(scaleBeforeMeta / 1.1, 0.001));
    });
  });

  group('MindMapCanvas blank double-click behavior', () {
    testWidgets('dispatches createFloatingNode, fitToScreen, and none', (
      WidgetTester tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final ctrl = await _pumpWorkbench(tester);
      final camera = _cameraOf(tester);
      final canvasRect = tester.getRect(find.byType(MindMapCanvas));
      // Pick a clear empty spot away from top/bottom floating HUD overlays.
      final blankPos = canvasRect.bottomLeft + const Offset(180, -180);

      // 1. Default createFloatingNode adds a floating node.
      final initialNodeCount = ctrl.activeProject!.nodes.length;
      await _doubleTapBlank(tester, blankPos);
      expect(ctrl.activeProject!.nodes.length, initialNodeCount + 1);
      ctrl.stopEditing();
      await tester.pumpAndSettle();

      // Wait beyond double-tap threshold so the next test starts fresh.
      await tester.pump(const Duration(milliseconds: 500));

      // 2. none: creates no node and leaves camera transform unchanged.
      ctrl.setCanvasBlankDoubleClickAction(CanvasBlankDoubleClickAction.none);
      await tester.pump();
      camera.setTransform(const Offset(123, 45), 0.55);
      await tester.pump();

      final countBeforeNone = ctrl.activeProject!.nodes.length;
      final panBeforeNone = camera.pan;
      final scaleBeforeNone = camera.scale;
      await _doubleTapBlank(tester, blankPos);
      expect(ctrl.activeProject!.nodes.length, countBeforeNone);
      expect(camera.pan, panBeforeNone);
      expect(camera.scale, closeTo(scaleBeforeNone, 0.0001));

      await tester.pump(const Duration(milliseconds: 500));

      // 3. fitToScreen: creates no node and updates camera transform to fit.
      ctrl.setCanvasBlankDoubleClickAction(
        CanvasBlankDoubleClickAction.fitToScreen,
      );
      await tester.pump();
      camera.setTransform(const Offset(-900, -600), 0.4);
      await tester.pump();

      final countBeforeFit = ctrl.activeProject!.nodes.length;
      final panBeforeFit = camera.pan;
      final scaleBeforeFit = camera.scale;
      await _doubleTapBlank(tester, blankPos);
      expect(ctrl.activeProject!.nodes.length, countBeforeFit);
      expect(
        camera.pan != panBeforeFit || (camera.scale - scaleBeforeFit).abs() > 0.01,
        isTrue,
      );
    });
  });
}
