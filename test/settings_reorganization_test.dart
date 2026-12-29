import 'package:aether_ui/aether_ui.dart';
import 'package:aether_ui/surface_lab.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/theme/surface_tuning.dart';
import 'package:exmind/ui/settings_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'models_and_controller_test.dart' show InMemoryStorageRepository;

typedef _InMemoryStorage = InMemoryStorageRepository;

Widget _wrapSettingsPage(
  Widget child, {
  AetherDensity density = AetherDensity.standard,
}) {
  final aether = AppTheme.aetherData(
    brightness: Brightness.light,
    density: density,
  );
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
  group('MindMapController scoped reset methods', () {
    test('resetThemeAndLayoutSettings only resets theme, scale, density, accent',
        () {
      final ctrl = MindMapController(
        storage: _InMemoryStorage(),
        persistAppearance: false,
        enableLocalBridge: false,
      );
      addTearDown(ctrl.dispose);

      ctrl.setThemeMode(ThemeMode.dark);
      ctrl.setUiScale(1.25);
      ctrl.setDensity(AetherDensity.compact);
      ctrl.setAccentSeed(AppTheme.accentPresets.last.color);
      ctrl.setSurfaceLightingEnabled(false);
      ctrl.setSurfaceFinish(AetherFinish.flat);
      ctrl.setTactileMotionEnabled(false);
      ctrl.setSingleCharTypeToEditEnabled(false);
      ctrl.setAiCanvasEffectsEnabled(false);

      ctrl.resetThemeAndLayoutSettings();

      expect(ctrl.themeMode, ThemeMode.light);
      expect(ctrl.uiScale, 1.0);
      expect(ctrl.density, AetherDensity.standard);
      expect(ctrl.accentSeed, AppTheme.accentPresets.first.color);
      // Unrelated domains remain untouched
      expect(ctrl.surfaceLightingEnabled, isFalse);
      expect(ctrl.surfaceFinish, AetherFinish.flat);
      expect(ctrl.tactileMotionEnabled, isFalse);
      expect(ctrl.singleCharTypeToEditEnabled, isFalse);
      expect(ctrl.aiCanvasEffectsEnabled, isFalse);
    });

    test('resetSurfaceSettings only resets surface lighting, finish, motion, tuning',
        () {
      final ctrl = MindMapController(
        storage: _InMemoryStorage(),
        persistAppearance: false,
        enableLocalBridge: false,
      );
      addTearDown(ctrl.dispose);

      ctrl.setThemeMode(ThemeMode.dark);
      ctrl.setSurfaceLightingEnabled(false);
      ctrl.setSurfaceFinish(AetherFinish.relief);
      ctrl.setTactileMotionEnabled(false);
      ctrl.setSurfaceTuning(
        SurfaceTuning.defaults.change(SurfaceSetting.pull, 0.8),
      );
      ctrl.setSingleCharTypeToEditEnabled(false);
      ctrl.setAiCanvasEffectsEnabled(false);

      ctrl.resetSurfaceSettings();

      expect(ctrl.surfaceLightingEnabled, isTrue);
      expect(ctrl.surfaceFinish, AetherFinish.dynamic);
      expect(ctrl.tactileMotionEnabled, isTrue);
      expect(ctrl.surfaceTuning.value, SurfaceTuning.defaults);
      // Unrelated domains remain untouched
      expect(ctrl.themeMode, ThemeMode.dark);
      expect(ctrl.singleCharTypeToEditEnabled, isFalse);
      expect(ctrl.aiCanvasEffectsEnabled, isFalse);
    });

    test(
        'resetAppearanceAndSurfaceSettings preserves editing and AI canvas effects',
        () {
      final ctrl = MindMapController(
        storage: _InMemoryStorage(),
        persistAppearance: false,
        enableLocalBridge: false,
      );
      addTearDown(ctrl.dispose);

      ctrl.setThemeMode(ThemeMode.dark);
      ctrl.setUiScale(1.2);
      ctrl.setDensity(AetherDensity.compact);
      ctrl.setAccentSeed(AppTheme.accentPresets.last.color);
      ctrl.setSurfaceLightingEnabled(false);
      ctrl.setSurfaceFinish(AetherFinish.shadow);
      ctrl.setTactileMotionEnabled(false);
      ctrl.setSurfaceTuning(
        SurfaceTuning.defaults.change(SurfaceSetting.pull, 0.72),
      );
      ctrl.setSingleCharTypeToEditEnabled(false);
      ctrl.setAiCanvasEffectsEnabled(false);

      ctrl.resetAppearanceAndSurfaceSettings();

      expect(ctrl.themeMode, ThemeMode.light);
      expect(ctrl.uiScale, 1.0);
      expect(ctrl.density, AetherDensity.standard);
      expect(ctrl.surfaceLightingEnabled, isTrue);
      expect(ctrl.surfaceFinish, AetherFinish.dynamic);
      expect(ctrl.tactileMotionEnabled, isTrue);
      expect(ctrl.surfaceTuning.value, SurfaceTuning.defaults);
      expect(ctrl.singleCharTypeToEditEnabled, isFalse);
      expect(ctrl.aiCanvasEffectsEnabled, isFalse);
    });

    test('resetEditingSettings only resets singleCharTypeToEditEnabled', () {
      final ctrl = MindMapController(
        storage: _InMemoryStorage(),
        persistAppearance: false,
        enableLocalBridge: false,
      );
      addTearDown(ctrl.dispose);

      ctrl.setThemeMode(ThemeMode.dark);
      ctrl.setSurfaceLightingEnabled(false);
      ctrl.setSingleCharTypeToEditEnabled(false);
      ctrl.setAiCanvasEffectsEnabled(false);

      ctrl.resetEditingSettings();

      expect(ctrl.singleCharTypeToEditEnabled, isTrue);
      expect(ctrl.themeMode, ThemeMode.dark);
      expect(ctrl.surfaceLightingEnabled, isFalse);
      expect(ctrl.aiCanvasEffectsEnabled, isFalse);
    });

    test('resetAiCanvasEffectsSettings only resets aiCanvasEffectsEnabled', () {
      final ctrl = MindMapController(
        storage: _InMemoryStorage(),
        persistAppearance: false,
        enableLocalBridge: false,
      );
      addTearDown(ctrl.dispose);

      ctrl.setThemeMode(ThemeMode.dark);
      ctrl.setSingleCharTypeToEditEnabled(false);
      ctrl.setAiCanvasEffectsEnabled(false);

      ctrl.resetAiCanvasEffectsSettings();

      expect(ctrl.aiCanvasEffectsEnabled, isTrue);
      expect(ctrl.themeMode, ThemeMode.dark);
      expect(ctrl.singleCharTypeToEditEnabled, isFalse);
    });
  });

  group('SettingsPage 6-section layout and scoped resets', () {
    testWidgets('shows 6 sections with no global reset button in top header',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final ctrl = MindMapController(
        storage: _InMemoryStorage(),
        persistAppearance: false,
        enableLocalBridge: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(_wrapSettingsPage(SettingsPage(controller: ctrl)));
      await tester.pumpAndSettle();

      // Top header has title and close button, no global reset button
      expect(find.text('偏好设置'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('close_settings_overlay_btn')),
        findsOneWidget,
      );
      // On Local MCP (non-resettable), there should be zero 恢复默认 buttons
      await tester.tap(find.byKey(const ValueKey('settings_nav_mcp')));
      await tester.pumpAndSettle();
      expect(find.text('恢复默认'), findsNothing);

      // All 6 categories exist in sidebar
      for (final keyName in const <String>[
        'settings_nav_general',
        'settings_nav_appearance',
        'settings_nav_ai',
        'settings_nav_mcp',
        'settings_nav_cloud_sync',
        'settings_nav_privacy_about',
      ]) {
        expect(find.byKey(ValueKey(keyName)), findsOneWidget);
      }

      // Sync & Backup shows distinct GitHub Cloud Sync and Local Backup subsections
      await tester.tap(find.byKey(const ValueKey('settings_nav_cloud_sync')));
      await tester.pumpAndSettle();
      expect(find.text('GitHub 云端同步'), findsOneWidget);
      expect(find.text('本地备份与历史快照'), findsOneWidget);
      expect(find.text('项目历史快照'), findsOneWidget);
      expect(find.text('导出整库备份 (.zip)'), findsOneWidget);

      // Privacy & About hosts version, beta channel, and privacy info
      await tester.tap(
        find.byKey(const ValueKey('settings_nav_privacy_about')),
      );
      await tester.pumpAndSettle();
      expect(find.text('凭证与隐私安全'), findsOneWidget);
      expect(find.text('应用版本与更新'), findsWidgets);
      expect(
        find.byKey(const ValueKey('settings_beta_channel_switch')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'Appearance & Surface scoped reset requires confirmation and preserves editing & AI effects',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final ctrl = MindMapController(
        storage: _InMemoryStorage(),
        persistAppearance: false,
        enableLocalBridge: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);

      ctrl.setThemeMode(ThemeMode.dark);
      ctrl.setUiScale(1.25);
      ctrl.setDensity(AetherDensity.compact);
      ctrl.setSurfaceLightingEnabled(false);
      ctrl.setSingleCharTypeToEditEnabled(false);
      ctrl.setAiCanvasEffectsEnabled(false);

      await tester.pumpWidget(_wrapSettingsPage(SettingsPage(controller: ctrl)));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('settings_nav_appearance')));
      await tester.pumpAndSettle();

      final resetBtn = find.byKey(
        const ValueKey('settings_reset_appearance_btn'),
      );
      await tester.scrollUntilVisible(
        resetBtn,
        240,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();

      // Open confirmation dialog and cancel -> nothing changes
      await tester.tap(resetBtn);
      await tester.pumpAndSettle();
      expect(find.text('恢复外观与光影默认设置？'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(ctrl.themeMode, ThemeMode.dark);
      expect(ctrl.surfaceLightingEnabled, isFalse);

      // Open confirmation dialog and confirm -> only appearance/surface resets
      await tester.tap(resetBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认恢复'));
      await tester.pumpAndSettle();

      expect(ctrl.themeMode, ThemeMode.light);
      expect(ctrl.uiScale, 1.0);
      expect(ctrl.density, AetherDensity.standard);
      expect(ctrl.surfaceLightingEnabled, isTrue);
      expect(ctrl.singleCharTypeToEditEnabled, isFalse);
      expect(ctrl.aiCanvasEffectsEnabled, isFalse);

      await tester.pump(const Duration(seconds: 5));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'General & Editing scoped reset requires confirmation and preserves appearance',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final ctrl = MindMapController(
        storage: _InMemoryStorage(),
        persistAppearance: false,
        enableLocalBridge: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);

      ctrl.setThemeMode(ThemeMode.dark);
      ctrl.setSingleCharTypeToEditEnabled(false);
      ctrl.setAiCanvasEffectsEnabled(false);

      await tester.pumpWidget(_wrapSettingsPage(SettingsPage(controller: ctrl)));
      await tester.pumpAndSettle();

      final resetBtn = find.byKey(const ValueKey('settings_reset_general_btn'));
      expect(resetBtn, findsOneWidget);
      await tester.tap(resetBtn);
      await tester.pumpAndSettle();
      expect(find.text('恢复通用与编辑默认设置？'), findsOneWidget);
      await tester.tap(find.text('确认恢复'));
      await tester.pumpAndSettle();

      expect(ctrl.singleCharTypeToEditEnabled, isTrue);
      expect(ctrl.themeMode, ThemeMode.dark);
      expect(ctrl.aiCanvasEffectsEnabled, isFalse);

      await tester.pump(const Duration(seconds: 5));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'AI Assistant hosts ai_canvas_effects_switch and scoped reset preserves appearance and editing',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final ctrl = MindMapController(
        storage: _InMemoryStorage(),
        persistAppearance: false,
        enableLocalBridge: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);

      ctrl.setThemeMode(ThemeMode.dark);
      ctrl.setSingleCharTypeToEditEnabled(false);
      ctrl.setAiCanvasEffectsEnabled(false);

      await tester.pumpWidget(
        _wrapSettingsPage(
          SettingsPage(controller: ctrl, focusAiSection: true),
        ),
      );
      await tester.pumpAndSettle();

      final aiEffectsSwitch = find.byKey(
        const ValueKey('ai_canvas_effects_switch'),
      );
      await tester.scrollUntilVisible(
        aiEffectsSwitch,
        240,
        scrollable: find.byType(Scrollable).last,
      );
      expect(aiEffectsSwitch, findsOneWidget);

      final resetBtn = find.byKey(const ValueKey('settings_reset_ai_btn'));
      await tester.scrollUntilVisible(
        resetBtn,
        240,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();

      await tester.tap(resetBtn);
      await tester.pumpAndSettle();
      expect(find.text('恢复 AI 助手默认设置？'), findsOneWidget);
      await tester.tap(find.text('确认恢复'));
      await tester.pumpAndSettle();

      expect(ctrl.aiCanvasEffectsEnabled, isTrue);
      expect(ctrl.themeMode, ThemeMode.dark);
      expect(ctrl.singleCharTypeToEditEnabled, isFalse);

      await tester.pump(const Duration(seconds: 5));
      expect(tester.takeException(), isNull);
    });

    testWidgets('deep-link flags open matching reorganized categories',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 820));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final ctrl = MindMapController(
        storage: _InMemoryStorage(),
        persistAppearance: false,
        enableLocalBridge: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);

      final breadcrumb = find.byKey(
        const ValueKey('settings_category_breadcrumb'),
      );

      await tester.pumpWidget(
        _wrapSettingsPage(
          SettingsPage(controller: ctrl, focusAiSection: true),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: breadcrumb, matching: find.text('AI 助手')),
        findsOneWidget,
      );

      await tester.pumpWidget(
        _wrapSettingsPage(
          SettingsPage(controller: ctrl, focusMcpSection: true),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: breadcrumb, matching: find.text('本地 MCP')),
        findsOneWidget,
      );

      await tester.pumpWidget(
        _wrapSettingsPage(
          SettingsPage(controller: ctrl, focusCloudSyncSection: true),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: breadcrumb, matching: find.text('同步与备份')),
        findsOneWidget,
      );
    });
  });
}
