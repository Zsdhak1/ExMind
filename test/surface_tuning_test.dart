import 'package:aether_ui/aether_ui.dart';
import 'package:aether_ui/surface_lab.dart';
import 'package:exmind/main.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/theme/surface_tuning.dart';
import 'package:exmind/ui/surface_tuning_panel.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models_and_controller_test.dart' show InMemoryStorageRepository;
import 'test_finders.dart';

void main() {
  test('官方预设完整映射，异常存档安全回退', () {
    for (final p in AetherSurfacePreset.values) {
      final profile = AetherSurfaceLab.profileOf(p);
      final tuning = SurfaceTuning.defaults.select(p);
      expect(tuning.depth, profile.depth);
      expect(tuning.lighting, profile.lighting);
    }
    expect(SurfaceTuning.decode('{'), SurfaceTuning.defaults);
    final tuning = SurfaceTuning.decode(
      '{"preset":"custom","custom":{"pull":42,"gap":-3}}',
    );
    expect(tuning.depth.pull, 1);
    expect(tuning.depth.gap, 0);
    expect(tuning.depth.rebound, .35);
  });

  testWidgets('本机偏好保存预设和上次自定义数值', (tester) async {
    SharedPreferences.setMockInitialValues({});
    MindMapController create() => MindMapController(
      storage: InMemoryStorageRepository(),
      persistAppearance: true,
      enableLocalBridge: false,
    );
    final first = create();
    await first.initialize();
    first.setSurfaceTuning(
      SurfaceTuning.defaults
          .change(SurfaceSetting.pull, .61)
          .select(AetherSurfacePreset.standard),
    );
    await tester.pump(const Duration(milliseconds: 400));
    first.dispose();
    final next = create();
    addTearDown(next.dispose);
    await next.initialize();
    expect(next.surfaceTuning.value.preset, AetherSurfacePreset.standard);
    expect(next.surfaceTuning.value.select(null).depth.pull, .61);
  });

  testWidgets('高级设置需主动展开，手动调节实时应用并支持恢复', (tester) async {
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
    expect(find.text('随动幅度'), findsNothing);
    final header = find.text('高级手感与光影');
    await tap(header);
    AetherSurfaceLab lab() => AetherSurfaceLab.maybeOf(tester.element(header))!;
    expect(lab().depth!.pull, .25);
    await tap(find.text('灵动'));
    expect(lab().depth!.pull, .48);
    final slider = find.byKey(const ValueKey(SurfaceSetting.pull));
    await tester.ensureVisible(slider);
    await tester.pumpAndSettle();
    await tester.timedDragFrom(
      tester.getTopLeft(slider) + Offset(36, tester.getSize(slider).height / 2),
      const Offset(42, 0),
      const Duration(milliseconds: 250),
    );
    await tester.pumpAndSettle();
    expect(lab().depth!.pull, lessThan(.48));
    final readout = find.descendant(of: slider, matching: find.byType(Text));
    await tap(readout.last);
    // AUI 的数值同时支持单击和双击，等待单击手势确认。
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();
    expect(lab().depth!.pull, .25);
    expect(lab().depth!.detent, .68);
    await tap(find.text('轻柔'));
    await tap(find.text('自定义'));
    expect(lab().depth!.detent, .68);
    await tap(find.text('恢复高级设置默认值'));
    expect(lab().depth, SurfaceTuning.defaults.depth);
    await tap(header);
    expect(find.text('随动幅度'), findsNothing);
  });

  testWidgets('窄屏按材质和手感开关展示有效参数', (tester) async {
    final c = MindMapController(
      storage: InMemoryStorageRepository(),
      persistAppearance: false,
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: AetherTheme(
          data: AppTheme.aetherLight(),
          child: Scaffold(
            body: SizedBox(
              width: 268,
              child: SingleChildScrollView(
                child: ListenableBuilder(
                  listenable: c,
                  builder: (_, _) => SurfaceTuningPanel(controller: c),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('高级手感与光影'));
    await tester.pumpAndSettle();
    expect(find.text('随动幅度'), findsOneWidget);
    c.setTactileMotionEnabled(false);
    await tester.pumpAndSettle();
    expect(find.text('随动幅度'), findsNothing);
    await tester.tap(find.byType(AetherSwitch));
    await tester.pumpAndSettle();
    expect(find.text('动态投影增量'), findsOneWidget);
    expect(find.text('实体厚度'), findsNothing);
    c.setSurfaceFinish(AetherFinish.shadow);
    await tester.pumpAndSettle();
    expect(find.text('边缘高光'), findsNothing);
    expect(find.text('阴影浓度'), findsOneWidget);
  });

  test('resetAppearanceSettings 会一并重置 surfaceTuning', () {
    final c = MindMapController(
      storage: InMemoryStorageRepository(),
      persistAppearance: false,
    );
    addTearDown(c.dispose);
    c.setSurfaceTuning(
      SurfaceTuning.defaults
          .change(SurfaceSetting.pull, .77)
          .select(AetherSurfacePreset.standard),
    );
    expect(c.surfaceTuning.value, isNot(SurfaceTuning.defaults));
    c.resetAppearanceSettings();
    expect(c.surfaceTuning.value, SurfaceTuning.defaults);
  });
}
