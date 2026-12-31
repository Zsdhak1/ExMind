import 'dart:convert';

import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/tutorial_project_factory.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/inspector_canvas_tab.dart';
import 'package:exmind/ui/settings_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models_and_controller_test.dart' show InMemoryStorageRepository;

const String _prefDefaultCanvasStyleKey = 'exmind.appearance.defaultCanvasStyle';

void main() {
  group('MindMapProject.createEmpty canvasStyle support', () {
    test('defaults to const CanvasStyle() when canvasStyle is omitted', () {
      final project = MindMapProject.createEmpty(id: 'p1', name: 'Test');
      expect(project.canvasStyle, const CanvasStyle());
    });

    test('applies provided canvasStyle when specified', () {
      const custom = CanvasStyle(
        structure: MapStructure.mindMap,
        colorSchemeId: 'mint',
        globalFontFamily: 'serif',
        showGrid: false,
        compactLayout: true,
      );
      final project = MindMapProject.createEmpty(
        id: 'p2',
        name: 'Custom',
        canvasStyle: custom,
      );
      expect(project.canvasStyle, custom);
    });
  });

  group('MindMapController defaultCanvasStyle behavior & persistence', () {
    test('createProject and fallback empty-project paths inherit defaults',
        () async {
      final storage = InMemoryStorageRepository();
      final ctrl = MindMapController(
        storage: storage,
        persistAppearance: false,
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();

      final existingProjectId = ctrl.activeProject!.id;
      final existingOriginalStyle = ctrl.activeProject!.canvasStyle;

      const preferred = CanvasStyle(
        structure: MapStructure.mindMap,
        colorSchemeId: 'dawn',
        globalFontFamily: 'serif',
        showGrid: false,
        compactLayout: true,
        // Non-core fields that must be stripped to factory defaults:
        backgroundColorHex: '#123456',
        rainbowBranch: false,
        rainbowPaletteId: 'ocean',
        globalBranchWeight: NodeLineWeight.thick,
        globalBranchTapered: false,
        uniformSiblingWidth: true,
        showAllNotes: true,
      );
      ctrl.setDefaultCanvasStyle(preferred);

      // Only the five core fields are retained; others stay at factory defaults.
      expect(
        ctrl.defaultCanvasStyle,
        const CanvasStyle(
          structure: MapStructure.mindMap,
          colorSchemeId: 'dawn',
          globalFontFamily: 'serif',
          showGrid: false,
          compactLayout: true,
        ),
      );

      // Existing active project is NOT mutated.
      expect(ctrl.activeProject!.canvasStyle, existingOriginalStyle);

      // createProject inherits the saved defaults.
      await ctrl.createProject('New Map');
      expect(ctrl.activeProject!.canvasStyle, ctrl.defaultCanvasStyle);
      expect(ctrl.activeProject!.canvasStyle.backgroundColorHex, isNull);
      expect(ctrl.activeProject!.canvasStyle.rainbowBranch, isTrue);

      // Existing project retains its own CanvasStyle when reopened.
      await ctrl.switchProject(existingProjectId);
      expect(ctrl.activeProject!.canvasStyle, existingOriginalStyle);

      // addSheet inherits current project style, not defaultCanvasStyle.
      ctrl.addSheet(title: 'Sheet 2');
      expect(ctrl.activeProject!.canvasStyle, existingOriginalStyle);

      // importProject, duplicateProject, and tutorial keep their own CanvasStyle.
      final imported = MindMapProject.createEmpty(
        id: 'imported_1',
        name: 'Imported',
        canvasStyle: const CanvasStyle(
          structure: MapStructure.orgChart,
          colorSchemeId: 'rose',
        ),
      );
      await ctrl.importProject(imported);
      expect(ctrl.activeProject!.canvasStyle.structure, MapStructure.orgChart);
      expect(ctrl.activeProject!.canvasStyle.colorSchemeId, 'rose');

      await ctrl.duplicateProject(imported.id);
      expect(ctrl.activeProject!.canvasStyle.structure, MapStructure.orgChart);
      expect(ctrl.activeProject!.canvasStyle.colorSchemeId, 'rose');

      final tutorial = TutorialProjectFactory.create();
      expect(tutorial.canvasStyle, isNot(ctrl.defaultCanvasStyle));

      // Fallback path: move all active projects to trash -> fresh fallback project inherits defaults.
      final activeIds =
          ctrl.projectIndex.projects.where((p) => p.isActive).map((p) => p.id).toList();
      for (final id in activeIds) {
        await ctrl.moveProjectToTrash(id);
      }
      expect(ctrl.activeProject!.canvasStyle, ctrl.defaultCanvasStyle);

      // Fallback path: delete last active project -> fresh fallback project inherits defaults.
      final lastId = ctrl.activeProject!.id;
      await ctrl.deleteProject(lastId);
      expect(ctrl.activeProject!.canvasStyle, ctrl.defaultCanvasStyle);
    });

    test('persistAppearance == false does not read or write SharedPreferences',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        _prefDefaultCanvasStyleKey: jsonEncode(<String, dynamic>{
          'structure': 'orgChart',
          'colorSchemeId': 'rose',
          'globalFontFamily': 'mono',
          'showGrid': false,
          'compactLayout': true,
        }),
      });
      final ctrl = MindMapController(
        storage: InMemoryStorageRepository(),
        persistAppearance: false,
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();

      // Did not read from SharedPreferences.
      expect(ctrl.defaultCanvasStyle, const CanvasStyle());

      // Updating does not overwrite SharedPreferences.
      ctrl.setDefaultCanvasStyle(
        const CanvasStyle(structure: MapStructure.brace),
      );
      await Future<void>.delayed(const Duration(milliseconds: 350));
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(_prefDefaultCanvasStyleKey);
      expect(stored, contains('orgChart'));
    });

    testWidgets('persists five core defaults across full controller reload',
        (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      MindMapController makeController() => MindMapController(
            storage: InMemoryStorageRepository(),
            persistAppearance: true,
            enableLocalBridge: false,
          );

      final first = makeController();
      await first.initialize();
      first.updateCanvasStyle(
        (c) => c.copyWith(
          structure: MapStructure.mindMap,
          colorSchemeId: 'matcha',
          globalFontFamily: 'serif',
          showGrid: false,
          compactLayout: true,
          backgroundColorHex: '#FAFAFA',
          uniformSiblingWidth: true,
        ),
      );
      expect(first.saveActiveCanvasStyleAsDefault(), isTrue);
      await tester.pump(const Duration(milliseconds: 400));
      first.dispose();

      final second = makeController();
      addTearDown(second.dispose);
      await second.initialize();
      expect(
        second.defaultCanvasStyle,
        const CanvasStyle(
          structure: MapStructure.mindMap,
          colorSchemeId: 'matcha',
          globalFontFamily: 'serif',
          showGrid: false,
          compactLayout: true,
        ),
      );

      await second.createProject('Reloaded Map');
      expect(second.activeProject!.canvasStyle, second.defaultCanvasStyle);

      // resetAppearanceSettings also resets defaultCanvasStyle.
      second.resetAppearanceSettings();
      expect(second.defaultCanvasStyle, const CanvasStyle());
      await tester.pump(const Duration(milliseconds: 400));
    });

    test('corrupted, unknown, or partial JSON degrades safely without throwing',
        () async {
      final invalidCases = <String>[
        '{not valid json',
        '[]',
        jsonEncode(<String, dynamic>{'structure': 'nonexistent'}),
        jsonEncode(<String, dynamic>{'colorSchemeId': 'unknown_palette'}),
        jsonEncode(<String, dynamic>{'structure': 123}),
        jsonEncode(<String, dynamic>{'colorSchemeId': true}),
      ];

      for (final raw in invalidCases) {
        SharedPreferences.setMockInitialValues(<String, Object>{
          _prefDefaultCanvasStyleKey: raw,
        });
        final ctrl = MindMapController(
          storage: InMemoryStorageRepository(),
          persistAppearance: true,
          enableLocalBridge: false,
        );
        await ctrl.initialize();
        expect(
          ctrl.defaultCanvasStyle,
          const CanvasStyle(),
          reason: 'Expected fallback to const CanvasStyle() for: $raw',
        );
        ctrl.dispose();
      }

      // Per-field fallback: an unknown/invalid structure or colorSchemeId only
      // falls back that field while preserving other valid fields.
      SharedPreferences.setMockInitialValues(<String, Object>{
        _prefDefaultCanvasStyleKey: jsonEncode(<String, dynamic>{
          'structure': 'nonexistent',
          'colorSchemeId': 'mint',
          'globalFontFamily': 'serif',
          'showGrid': false,
          'compactLayout': true,
        }),
      });
      final badStructureCtrl = MindMapController(
        storage: InMemoryStorageRepository(),
        persistAppearance: true,
        enableLocalBridge: false,
      );
      addTearDown(badStructureCtrl.dispose);
      await badStructureCtrl.initialize();
      expect(
        badStructureCtrl.defaultCanvasStyle,
        const CanvasStyle(
          structure: MapStructure.logicRight,
          colorSchemeId: 'mint',
          globalFontFamily: 'serif',
          showGrid: false,
          compactLayout: true,
        ),
      );

      SharedPreferences.setMockInitialValues(<String, Object>{
        _prefDefaultCanvasStyleKey: jsonEncode(<String, dynamic>{
          'structure': 'orgChart',
          'colorSchemeId': 'unknown_palette',
          'globalFontFamily': 'mono',
          'showGrid': false,
          'compactLayout': true,
        }),
      });
      final badSchemeCtrl = MindMapController(
        storage: InMemoryStorageRepository(),
        persistAppearance: true,
        enableLocalBridge: false,
      );
      addTearDown(badSchemeCtrl.dispose);
      await badSchemeCtrl.initialize();
      expect(
        badSchemeCtrl.defaultCanvasStyle,
        const CanvasStyle(
          structure: MapStructure.orgChart,
          colorSchemeId: 'colorful',
          globalFontFamily: 'mono',
          showGrid: false,
          compactLayout: true,
        ),
      );

      // Partial JSON with wrong types on non-enum fields degrades cleanly.
      SharedPreferences.setMockInitialValues(<String, Object>{
        _prefDefaultCanvasStyleKey: jsonEncode(<String, dynamic>{
          'showGrid': 'not-a-bool',
          'compactLayout': 42,
          'globalFontFamily': 'unknown_font',
        }),
      });
      final partialCtrl = MindMapController(
        storage: InMemoryStorageRepository(),
        persistAppearance: true,
        enableLocalBridge: false,
      );
      addTearDown(partialCtrl.dispose);
      await partialCtrl.initialize();
      expect(partialCtrl.defaultCanvasStyle, const CanvasStyle());
    });

    test(
        'dirty non-String defaultCanvasStyle pref does not abort subsequent tray/AI/MCP prefs',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        _prefDefaultCanvasStyleKey: 12345,
        'exmind.tray.keepAlive': false,
        'exmind.ai.fetchWebLinks': true,
        'exmind.mcp.port': 9123,
      });
      final ctrl = MindMapController(
        storage: InMemoryStorageRepository(),
        persistAppearance: true,
        enableLocalBridge: false,
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();

      expect(ctrl.defaultCanvasStyle, const CanvasStyle());
      expect(ctrl.trayKeepAliveEnabled, isFalse);
      expect(ctrl.aiFetchWebLinks, isTrue);
      expect(ctrl.mcpConfiguredPort, 9123);
    });
  });

  group('InspectorCanvasTab & SettingsPage UI', () {
    testWidgets('InspectorCanvasTab saves and resets defaults with toast',
        (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final storage = InMemoryStorageRepository();
      final ctrl = MindMapController(
        storage: storage,
        persistAppearance: true,
        enableLocalBridge: false,
      );
      await ctrl.initialize();
      ctrl.updateCanvasStyle(
        (c) => c.copyWith(
          structure: MapStructure.mindMap,
          colorSchemeId: 'japanese',
          globalFontFamily: 'mono',
          showGrid: false,
          compactLayout: true,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: AetherTheme(
            data: AppTheme.aetherLight(),
            child: AetherToastManager(
              child: Scaffold(
                body: SizedBox(
                  width: 300,
                  height: 800,
                  child: ListenableBuilder(
                    listenable: ctrl,
                    builder: (_, _) => InspectorCanvasTab(controller: ctrl),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final saveBtn = find.byKey(
        const ValueKey('inspector_save_default_canvas_style_btn'),
      );
      await tester.scrollUntilVisible(
        saveBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(saveBtn);
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('已保存为新建项目默认样式'), findsOneWidget);
      expect(ctrl.defaultCanvasStyle.structure, MapStructure.mindMap);
      expect(ctrl.defaultCanvasStyle.colorSchemeId, 'japanese');
      expect(ctrl.defaultCanvasStyle.globalFontFamily, 'mono');
      expect(ctrl.defaultCanvasStyle.showGrid, isFalse);
      expect(ctrl.defaultCanvasStyle.compactLayout, isTrue);

      // Verify persistence across full controller reload.
      final reloaded = MindMapController(
        storage: InMemoryStorageRepository(),
        persistAppearance: true,
        enableLocalBridge: false,
      );
      addTearDown(reloaded.dispose);
      await reloaded.initialize();
      expect(reloaded.defaultCanvasStyle, ctrl.defaultCanvasStyle);

      // Reset via InspectorCanvasTab.
      final resetBtn = find.byKey(
        const ValueKey('inspector_reset_default_canvas_style_btn'),
      );
      await tester.ensureVisible(resetBtn);
      await tester.pumpAndSettle();
      await tester.tap(resetBtn);
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('已恢复新建项目默认样式'), findsOneWidget);
      expect(ctrl.defaultCanvasStyle, const CanvasStyle());
      ctrl.dispose();
    });

    testWidgets(
        'SettingsPage edits and resets defaultCanvasStyle on desktop and narrow widths',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final ctrl = MindMapController(
        storage: InMemoryStorageRepository(),
        persistAppearance: false,
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: AetherTheme(
            data: AppTheme.aetherLight(),
            child: AetherToastManager(
              child: Scaffold(
                body: SettingsPage(
                  controller: ctrl,
                  onClose: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Default canvas section is collapsed inside AetherExpander by default.
      final expander = find.byKey(
        const ValueKey('settings_default_canvas_expander'),
      );
      await tester.ensureVisible(expander);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('settings_default_canvas_structure_combo')),
        findsNothing,
      );
      expect(find.text('逻辑向右 · 多彩 · 默认无衬线'), findsOneWidget);

      // Expand to access the 5 controls.
      await tester.tap(find.text('新建项目默认画布'));
      await tester.pumpAndSettle();

      // Change structure, color scheme, and font via combo boxes.
      Future<void> pickComboOption(ValueKey<String> key, String optionLabel) async {
        final combo = find.byKey(key);
        await tester.ensureVisible(combo);
        await tester.pumpAndSettle();
        await tester.tap(combo);
        await tester.pumpAndSettle();
        final option = find.text(optionLabel).last;
        await tester.ensureVisible(option);
        await tester.tap(option);
        await tester.pumpAndSettle();
      }

      await pickComboOption(
        const ValueKey('settings_default_canvas_structure_combo'),
        '思维导图',
      );
      expect(ctrl.defaultCanvasStyle.structure, MapStructure.mindMap);

      await pickComboOption(
        const ValueKey('settings_default_canvas_scheme_combo'),
        '薄荷',
      );
      expect(ctrl.defaultCanvasStyle.colorSchemeId, 'mint');

      await pickComboOption(
        const ValueKey('settings_default_canvas_font_combo'),
        '雅致衬线',
      );
      expect(ctrl.defaultCanvasStyle.globalFontFamily, 'serif');

      // Toggle dot grid switch and compact layout switch.
      final gridSwitch = find.byKey(
        const ValueKey('settings_default_canvas_grid_switch'),
      );
      await tester.ensureVisible(gridSwitch);
      await tester.pumpAndSettle();
      await tester.tap(gridSwitch);
      await tester.pumpAndSettle();
      expect(ctrl.defaultCanvasStyle.showGrid, isFalse);

      final compactSwitch = find.byKey(
        const ValueKey('settings_default_canvas_compact_switch'),
      );
      await tester.ensureVisible(compactSwitch);
      await tester.pumpAndSettle();
      await tester.tap(compactSwitch);
      await tester.pumpAndSettle();
      expect(ctrl.defaultCanvasStyle.compactLayout, isTrue);

      // New project reflects all 5 updated defaults immediately.
      await ctrl.createProject('From Settings');
      expect(ctrl.activeProject!.canvasStyle.structure, MapStructure.mindMap);
      expect(ctrl.activeProject!.canvasStyle.colorSchemeId, 'mint');
      expect(ctrl.activeProject!.canvasStyle.globalFontFamily, 'serif');
      expect(ctrl.activeProject!.canvasStyle.showGrid, isFalse);
      expect(ctrl.activeProject!.canvasStyle.compactLayout, isTrue);

      // Reset via SettingsPage button.
      final resetBtn = find.byKey(
        const ValueKey('settings_reset_default_canvas_style_btn'),
      );
      await tester.ensureVisible(resetBtn);
      await tester.pumpAndSettle();
      await tester.tap(resetBtn);
      await tester.pump(const Duration(milliseconds: 200));

      expect(ctrl.defaultCanvasStyle, const CanvasStyle());
      expect(find.text('已恢复新建项目默认画布'), findsOneWidget);

      // Verify narrow mobile width renders without layout overflow.
      await tester.binding.setSurfaceSize(const Size(360, 800));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'InspectorCanvasTab and SettingsPage do not throw without AetherToastManager',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1200, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final ctrl = MindMapController(
        storage: InMemoryStorageRepository(),
        persistAppearance: false,
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();
      ctrl.updateCanvasStyle(
        (c) => c.copyWith(structure: MapStructure.mindMap),
      );

      // InspectorCanvasTab without AetherToastManager ancestor.
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: AetherTheme(
            data: AppTheme.aetherLight(),
            child: Scaffold(
              body: SizedBox(
                width: 300,
                height: 800,
                child: InspectorCanvasTab(controller: ctrl),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final saveBtn = find.byKey(
        const ValueKey('inspector_save_default_canvas_style_btn'),
      );
      await tester.scrollUntilVisible(
        saveBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(ctrl.defaultCanvasStyle.structure, MapStructure.mindMap);

      final inspectorResetBtn = find.byKey(
        const ValueKey('inspector_reset_default_canvas_style_btn'),
      );
      await tester.ensureVisible(inspectorResetBtn);
      await tester.pumpAndSettle();
      await tester.tap(inspectorResetBtn);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(ctrl.defaultCanvasStyle, const CanvasStyle());

      // SettingsPage without AetherToastManager ancestor.
      ctrl.setDefaultCanvasStyle(
        const CanvasStyle(structure: MapStructure.orgChart),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: AetherTheme(
            data: AppTheme.aetherLight(),
            child: Scaffold(
              body: SettingsPage(
                controller: ctrl,
                onClose: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final expander = find.byKey(
        const ValueKey('settings_default_canvas_expander'),
      );
      await tester.ensureVisible(expander);
      await tester.pumpAndSettle();
      await tester.tap(find.text('新建项目默认画布'));
      await tester.pumpAndSettle();

      final settingsResetBtn = find.byKey(
        const ValueKey('settings_reset_default_canvas_style_btn'),
      );
      await tester.ensureVisible(settingsResetBtn);
      await tester.pumpAndSettle();
      await tester.tap(settingsResetBtn);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(ctrl.defaultCanvasStyle, const CanvasStyle());
    });
  });
}
