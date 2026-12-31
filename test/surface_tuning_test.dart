import 'package:aether_ui/aether_ui.dart';
import 'package:aether_ui/surface_lab.dart';
import 'package:exmind/main.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/theme/surface_tuning.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models_and_controller_test.dart' show InMemoryStorageRepository;
import 'test_finders.dart';

void main() {
  test('官方预设完整映射，旧版偏好与异常存档安全迁移', () {
    expect(SurfaceTuning.flat.preset, isNull);
    expect(SurfaceTuning.flat.lightingEnabled, isFalse);
    expect(SurfaceTuning.flat.profile, isNull);

    for (final preset in AetherSurfacePreset.values) {
      final profile = AetherSurfaceLab.profileOf(preset);
      final tuning = SurfaceTuning.fromPreset(preset);
      expect(tuning.preset, preset);
      expect(tuning.lightingEnabled, isTrue);
      expect(tuning.profile!.depth, profile.depth);
      expect(tuning.profile!.lighting, profile.lighting);
    }

    // 异常或旧版 custom 存档安全回退到默认灵动档位
    expect(SurfaceTuning.key, 'exmind.appearance.surfaceStyle.v3');
    expect(SurfaceTuning.defaults, SurfaceTuning.expressive);
    expect(SurfaceTuning.decodeLegacy('{'), SurfaceTuning.defaults);
    expect(
      SurfaceTuning.decodeLegacy(
        '{"preset":"custom","custom":{"pull":42,"gap":-3},"shadowOnly":true}',
      ),
      SurfaceTuning.defaults,
    );

    // 旧版关闭立体光影 -> 纯平
    expect(
      SurfaceTuning.migrate(
        legacyLightingEnabled: false,
        legacyFinishIndex: AetherFinish.dynamic.index,
        legacyTuningRaw: '{"preset":"expressive"}',
      ),
      SurfaceTuning.flat,
    );

    // 旧版纯平材质 -> 纯平
    expect(
      SurfaceTuning.migrate(
        legacyLightingEnabled: true,
        legacyFinishIndex: AetherFinish.flat.index,
        legacyTuningRaw: '{"preset":"standard"}',
      ),
      SurfaceTuning.flat,
    );

    // 旧版预设 -> 对应风格
    expect(
      SurfaceTuning.migrate(
        legacyLightingEnabled: true,
        legacyFinishIndex: AetherFinish.dynamic.index,
        legacyTuningRaw: '{"preset":"standard","shadowOnly":true}',
      ),
      SurfaceTuning.standard,
    );
    expect(
      SurfaceTuning.migrate(
        legacyLightingEnabled: true,
        legacyFinishIndex: AetherFinish.relief.index,
        legacyTuningRaw: '{"preset":"expressive"}',
      ),
      SurfaceTuning.expressive,
    );

    // 新版风格键优先于旧版键
    expect(
      SurfaceTuning.migrate(
        savedStyle: SurfaceStyle.expressive.name,
        legacyLightingEnabled: false,
        legacyFinishIndex: AetherFinish.flat.index,
      ),
      SurfaceTuning.expressive,
    );
  });

  testWidgets('本机偏好保存统一光影风格并正确迁移旧版键', (tester) async {
    // 1. 模拟旧版关闭光影 -> 迁移为纯平
    SharedPreferences.setMockInitialValues({
      'exmind.appearance.surfaceLighting': false,
      'exmind.appearance.surfaceFinish': AetherFinish.dynamic.index,
      SurfaceTuning.legacyKey: '{"preset":"expressive"}',
    });
    MindMapController create() => MindMapController(
      storage: InMemoryStorageRepository(),
      persistAppearance: true,
      enableLocalBridge: false,
    );
    final migratedFlat = create();
    addTearDown(migratedFlat.dispose);
    await migratedFlat.initialize();
    expect(migratedFlat.surfaceStyle, SurfaceStyle.flat);

    // 2. 模拟旧版预设 -> 迁移为标准档
    SharedPreferences.setMockInitialValues({
      'exmind.appearance.surfaceLighting': true,
      'exmind.appearance.surfaceFinish': AetherFinish.dynamic.index,
      SurfaceTuning.legacyKey: '{"preset":"standard","shadowOnly":true}',
    });
    final migratedStandard = create();
    addTearDown(migratedStandard.dispose);
    await migratedStandard.initialize();
    expect(migratedStandard.surfaceStyle, SurfaceStyle.standard);

    // 3. 切换风格后持久化并在新实例恢复
    migratedStandard.setSurfaceStyle(SurfaceStyle.expressive);
    await tester.pump(const Duration(milliseconds: 500));
    final next = create();
    addTearDown(next.dispose);
    await next.initialize();
    expect(next.surfaceStyle, SurfaceStyle.expressive);
  });

  testWidgets('光影与手感页仅展示统一风格选择器、阻尼手感开关和 AI 画布动效开关', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ExMindApp(storage: InMemoryStorageRepository()));
    await tester.pumpAndSettle();

    Future<void> tap(Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap(findExMindTooltip('外观与光影设置'));
    await tap(find.byKey(const ValueKey('settings_nav_appearance')));

    final selector = find.byKey(const ValueKey('surface_style_selector'));
    expect(selector, findsOneWidget);
    expect(find.byKey(const ValueKey('tactile_motion_switch')), findsOneWidget);

    // 确认不再渲染高级滑块面板、试玩区和 shadowOnly（仅保留界面整体缩放 1 个滑块）
    expect(find.text('高级手感与光影'), findsNothing);
    expect(find.text('实时手感试玩区'), findsNothing);
    expect(find.text('仅使用动态投影'), findsNothing);
    expect(find.text('随动幅度'), findsNothing);
    expect(find.byType(AetherSlider), findsOneWidget);

    AetherSurfaceLab? lab() =>
        AetherSurfaceLab.maybeOf(tester.element(selector));

    // 默认灵动预设
    expect(lab(), isNotNull);
    expect(
      lab()!.depth,
      AetherSurfaceLab.profileOf(AetherSurfacePreset.expressive).depth,
    );
    expect(lab()!.tactile, isTrue);

    // 切换到轻柔与标准预设
    await tap(find.descendant(of: selector, matching: find.text('轻柔')));
    expect(
      lab()!.depth,
      AetherSurfaceLab.profileOf(AetherSurfacePreset.subtle).depth,
    );

    await tap(find.descendant(of: selector, matching: find.text('标准')));
    expect(
      lab()!.depth,
      AetherSurfaceLab.profileOf(AetherSurfacePreset.standard).depth,
    );

    await tap(find.descendant(of: selector, matching: find.text('灵动')));
    expect(
      lab()!.depth,
      AetherSurfaceLab.profileOf(AetherSurfacePreset.expressive).depth,
    );

    // 独立关闭阻尼与弹性手感：关闭触感但不出现 shadowOnly
    await tap(find.byKey(const ValueKey('tactile_motion_switch')));
    expect(lab(), isNotNull);
    expect(lab()!.tactile, isFalse);
    expect(lab()!.feel, isNull);
    expect(find.text('仅使用动态投影'), findsNothing);

    // 切换到纯平：直接关闭 AetherSurfaceLab 并隐藏阻尼手感开关
    await tap(find.descendant(of: selector, matching: find.text('纯平')));
    expect(lab(), isNull);
    expect(find.byKey(const ValueKey('tactile_motion_switch')), findsNothing);

    // AI 画布动效开关位于“AI 助手”分区，不受纯平光影影响
    await tap(find.byKey(const ValueKey('settings_nav_ai')));
    final aiEffectsSwitch =
        find.byKey(const ValueKey('ai_canvas_effects_switch'));
    await tester.scrollUntilVisible(
      aiEffectsSwitch,
      240,
      scrollable: find.byType(Scrollable).last,
    );
    expect(aiEffectsSwitch, findsOneWidget);
  });

  test('resetAppearanceSettings 会重置表面光影风格与阻尼手感为默认值', () {
    final c = MindMapController(
      storage: InMemoryStorageRepository(),
      persistAppearance: false,
    );
    addTearDown(c.dispose);
    c.setSurfaceStyle(SurfaceStyle.flat);
    c.setTactileMotionEnabled(false);
    expect(c.surfaceStyle, SurfaceStyle.flat);
    expect(c.tactileMotionEnabled, isFalse);
    c.resetAppearanceSettings();
    expect(c.surfaceStyle, SurfaceStyle.expressive);
    expect(c.tactileMotionEnabled, isTrue);
  });
}
