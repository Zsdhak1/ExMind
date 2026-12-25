import 'package:aether_ui/aether_ui.dart';
import 'package:aether_ui/surface_lab.dart';
import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/theme_transition_shell.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'test_finders.dart';

class _MemoryStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> _projects = <String, MindMapProject>{};
  final Map<String, NodeChatHistory> _chats = <String, NodeChatHistory>{};

  @override
  Future<void> deleteProject(String projectId) async =>
      _projects.remove(projectId);

  @override
  Future<String> getStorageDescription() async => '测试内存';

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
  ) async {
    final prefix = '${projectId}__';
    _chats.removeWhere(
      (key, _) =>
          key.startsWith(prefix) || (key != 'root' && nodeIds.contains(key)),
    );
  }

  @override
  Future<void> saveProject(MindMapProject project) async =>
      _projects[project.id] = project;
}

class _ThemeProbeHost extends StatefulWidget {
  const _ThemeProbeHost({
    super.key,
    required this.initialBrightness,
    this.duration = ThemeTransitionShell.defaultDuration,
    this.reduceMotion,
    this.disableAnimationsMedia = false,
    this.enableSnapshotCrossFade = true,
  });

  final Brightness initialBrightness;
  final Duration duration;
  final bool? reduceMotion;
  final bool disableAnimationsMedia;
  final bool enableSnapshotCrossFade;

  @override
  State<_ThemeProbeHost> createState() => _ThemeProbeHostState();
}

class _ThemeProbeHostState extends State<_ThemeProbeHost> {
  late Brightness _brightness = widget.initialBrightness;
  Color _seed = AppTheme.defaultSeed;
  AetherDensity _density = AetherDensity.standard;

  void setBrightness(Brightness value) {
    setState(() => _brightness = value);
  }

  void setSeed(Color value) {
    setState(() => _seed = value);
  }

  void setDensity(AetherDensity value) {
    setState(() => _density = value);
  }

  @override
  Widget build(BuildContext context) {
    final aether = AppTheme.aetherData(
      brightness: _brightness,
      seedColor: _seed,
      density: _density,
    );
    final material = AppTheme.enhanceMaterialTheme(aether.toThemeData());

    return MediaQuery(
      data: MediaQueryData(
        size: const Size(800, 600),
        devicePixelRatio: 1.0,
        disableAnimations: widget.disableAnimationsMedia,
      ),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: ThemeTransitionShell(
          aetherData: aether,
          materialTheme: material,
          duration: widget.duration,
          reduceMotion: widget.reduceMotion,
          enableSnapshotCrossFade: widget.enableSnapshotCrossFade,
          child: const _ProbeLeaf(),
        ),
      ),
    );
  }
}

class _ProbeLeaf extends StatefulWidget {
  const _ProbeLeaf();

  @override
  State<_ProbeLeaf> createState() => _ProbeLeafState();
}

class _ProbeLeafState extends State<_ProbeLeaf> {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = ThemeTransitionShell.paletteOf(context);
    return ColoredBox(
      key: const ValueKey('probe_surface_box'),
      color: theme.colorScheme.surface,
      child: Center(
        child: ColoredBox(
          key: const ValueKey('probe_palette_box'),
          color: palette.surfaceContainerLow,
          child: const SizedBox(width: 120, height: 60),
        ),
      ),
    );
  }
}

void main() {
  group('lerpAetherColorPalette & lerpAetherThemeData', () {
    test('平滑插值浅色与深色色板及语义色，并在端点复用原实例', () {
      final light = AppTheme.aetherLight();
      final dark = AppTheme.aetherDark();

      expect(
        identical(lerpAetherColorPalette(light.colors, dark.colors, 0.0), light.colors),
        isTrue,
      );
      expect(
        identical(lerpAetherColorPalette(light.colors, dark.colors, 1.0), dark.colors),
        isTrue,
      );

      final mid = lerpAetherColorPalette(light.colors, dark.colors, 0.5);
      expect(mid.surface, isNot(equals(light.colors.surface)));
      expect(mid.surface, isNot(equals(dark.colors.surface)));
      expect(mid.onSurface, isNot(equals(light.colors.onSurface)));
      expect(mid.onSurface, isNot(equals(dark.colors.onSurface)));
      expect(mid.surfaceContainerLow, isNot(equals(light.colors.surfaceContainerLow)));
      expect(mid.surfaceContainerLow, isNot(equals(dark.colors.surfaceContainerLow)));
      expect(mid.info, isNot(equals(light.colors.info)));
      expect(mid.info, isNot(equals(dark.colors.info)));

      // 仅切换明暗极性时 lerpAetherThemeData 直接复用端点实例避免重复分配色板
      expect(identical(lerpAetherThemeData(light, dark, 0.25), light), isTrue);
      expect(identical(lerpAetherThemeData(light, dark, 0.75), dark), isTrue);

      // 切换强调色种子时平滑插值 seedColor
      final violet = AppTheme.aetherLight(seedColor: const Color(0xFF7C3AED));
      final midAccent = lerpAetherThemeData(light, violet, 0.5);
      expect(midAccent.seedColor, isNot(equals(light.seedColor)));
      expect(midAccent.seedColor, isNot(equals(violet.seedColor)));
    });
  });

  group('ThemeTransitionShell 独立组件行为', () {
    testWidgets('浅色切深色在 t≈0.5 平滑插值中间色并在结束后精准落位且不卸载子树', (tester) async {
      final hostKey = GlobalKey<_ThemeProbeHostState>();
      await tester.pumpWidget(
        _ThemeProbeHost(
          key: hostKey,
          initialBrightness: Brightness.light,
          duration: const Duration(milliseconds: 280),
        ),
      );
      await tester.pumpAndSettle();

      final leafStateBefore = tester.state(find.byType(_ProbeLeaf));
      final lightTheme = AppTheme.light();
      final darkTheme = AppTheme.dark();
      final lightPalette = AppTheme.aetherLight().colors;
      final darkPalette = AppTheme.aetherDark().colors;

      final probeCtx = tester.element(find.byType(_ProbeLeaf));
      expect(Theme.of(probeCtx).colorScheme.surface, lightTheme.colorScheme.surface);
      expect(
        ThemeTransitionShell.paletteOf(probeCtx).surface,
        lightPalette.surface,
      );
      expect(ThemeTransitionShell.isTransitioningOf(probeCtx), isFalse);

      // 触发浅色 -> 深色
      hostKey.currentState!.setBrightness(Brightness.dark);
      await tester.pump();
      // 推进至中点（140ms / 280ms = 0.5）
      await tester.pump(const Duration(milliseconds: 140));

      final midMaterialSurface = Theme.of(probeCtx).colorScheme.surface;
      final midScaffoldBg = Theme.of(probeCtx).scaffoldBackgroundColor;
      final midPaletteSurface =
          ThemeTransitionShell.paletteOf(probeCtx).surface;

      expect(ThemeTransitionShell.isTransitioningOf(probeCtx), isTrue);
      expect(ThemeTransitionShell.progressOf(probeCtx), closeTo(0.5, 0.08));

      // 中间帧表面色与底色必须严格处于浅色与深色之间（既非纯浅也非纯深）
      expect(midMaterialSurface, isNot(equals(lightTheme.colorScheme.surface)));
      expect(midMaterialSurface, isNot(equals(darkTheme.colorScheme.surface)));
      expect(midScaffoldBg, isNot(equals(lightTheme.scaffoldBackgroundColor)));
      expect(midScaffoldBg, isNot(equals(darkTheme.scaffoldBackgroundColor)));
      expect(midPaletteSurface, isNot(equals(lightPalette.surface)));
      expect(midPaletteSurface, isNot(equals(darkPalette.surface)));

      final lightLum = lightTheme.colorScheme.surface.computeLuminance();
      final darkLum = darkTheme.colorScheme.surface.computeLuminance();
      final midLum = midMaterialSurface.computeLuminance();
      expect(midLum, lessThan(lightLum));
      expect(midLum, greaterThan(darkLum));

      // 过渡期间 GPU 跨层溶变快照正常挂载，且不会卸载业务子树
      expect(find.byType(RawImage), findsOneWidget);
      expect(
        identical(tester.state(find.byType(_ProbeLeaf)), leafStateBefore),
        isTrue,
      );

      // 完成过渡后应落位目标深色并卸载快照层
      await tester.pumpAndSettle();
      expect(Theme.of(probeCtx).colorScheme.surface, darkTheme.colorScheme.surface);
      expect(Theme.of(probeCtx).brightness, Brightness.dark);
      expect(AetherTheme.colorsOf(probeCtx).surface, darkPalette.surface);
      expect(
        ThemeTransitionShell.paletteOf(probeCtx).surface,
        darkPalette.surface,
      );
      expect(ThemeTransitionShell.isTransitioningOf(probeCtx), isFalse);
      expect(ThemeTransitionShell.progressOf(probeCtx), 1.0);
      expect(find.byType(RawImage), findsNothing);
      expect(
        identical(tester.state(find.byType(_ProbeLeaf)), leafStateBefore),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('中途快速反复反转（浅→深→浅→深→浅）无缝接续、零跳变且零异常', (tester) async {
      final hostKey = GlobalKey<_ThemeProbeHostState>();
      await tester.pumpWidget(
        _ThemeProbeHost(
          key: hostKey,
          initialBrightness: Brightness.light,
          duration: const Duration(milliseconds: 280),
        ),
      );
      await tester.pumpAndSettle();

      final probeCtx = tester.element(find.byType(_ProbeLeaf));
      final lightSurface = AppTheme.light().colorScheme.surface;
      final darkSurface = AppTheme.dark().colorScheme.surface;

      // 浅色 -> 深色，行进 120ms 到中途
      hostKey.currentState!.setBrightness(Brightness.dark);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      final surfaceBeforeReverse = Theme.of(probeCtx).colorScheme.surface;
      expect(surfaceBeforeReverse, isNot(equals(lightSurface)));
      expect(surfaceBeforeReverse, isNot(equals(darkSurface)));

      // 立刻反转回浅色：首帧起点颜色必须无缝衔接反转前颜色（无瞬间跳回纯色），且快照层保持平滑接续
      hostKey.currentState!.setBrightness(Brightness.light);
      await tester.pump();
      final surfaceAtReverseStart = Theme.of(probeCtx).colorScheme.surface;
      expect(surfaceAtReverseStart, equals(surfaceBeforeReverse));
      expect(find.byType(RawImage), findsOneWidget);

      // 继续高频连点切换多次
      await tester.pump(const Duration(milliseconds: 40));
      hostKey.currentState!.setBrightness(Brightness.dark);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 36));
      hostKey.currentState!.setBrightness(Brightness.light);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // 最终平稳落位浅色，零异常且无快照残留
      await tester.pumpAndSettle();
      expect(Theme.of(probeCtx).colorScheme.surface, lightSurface);
      expect(Theme.of(probeCtx).brightness, Brightness.light);
      expect(AetherTheme.colorsOf(probeCtx).surface, AppTheme.aetherLight().colors.surface);
      expect(ThemeTransitionShell.isTransitioningOf(probeCtx), isFalse);
      expect(find.byType(RawImage), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('reduceMotion（MediaQuery.disableAnimations 与显式参数）下 0ms 立即生效且无残留动画',
        (tester) async {
      final hostKey = GlobalKey<_ThemeProbeHostState>();
      await tester.pumpWidget(
        _ThemeProbeHost(
          key: hostKey,
          initialBrightness: Brightness.light,
          disableAnimationsMedia: true,
        ),
      );
      await tester.pump();

      final probeCtx = tester.element(find.byType(_ProbeLeaf));
      final darkTheme = AppTheme.dark();
      final lightTheme = AppTheme.light();

      // 切换至深色后仅推进 1 帧即已完全落位，且无任何待执行动画帧或快照
      hostKey.currentState!.setBrightness(Brightness.dark);
      await tester.pump();

      expect(Theme.of(probeCtx).colorScheme.surface, darkTheme.colorScheme.surface);
      expect(Theme.of(probeCtx).brightness, Brightness.dark);
      expect(ThemeTransitionShell.isTransitioningOf(probeCtx), isFalse);
      expect(ThemeTransitionShell.progressOf(probeCtx), 1.0);
      expect(find.byType(RawImage), findsNothing);
      expect(tester.binding.hasScheduledFrame, isFalse);

      // 显式 reduceMotion: true 同样 0ms 立即完成
      final explicitKey = GlobalKey<_ThemeProbeHostState>();
      await tester.pumpWidget(
        _ThemeProbeHost(
          key: explicitKey,
          initialBrightness: Brightness.dark,
          reduceMotion: true,
        ),
      );
      await tester.pump();

      final explicitCtx = tester.element(find.byType(_ProbeLeaf));
      explicitKey.currentState!.setBrightness(Brightness.light);
      await tester.pump();

      expect(
        Theme.of(explicitCtx).colorScheme.surface,
        lightTheme.colorScheme.surface,
      );
      expect(ThemeTransitionShell.isTransitioningOf(explicitCtx), isFalse);
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('关闭快照回退模式时仍可平滑插值并在中点相位同步切换 AetherTheme', (tester) async {
      final hostKey = GlobalKey<_ThemeProbeHostState>();
      await tester.pumpWidget(
        _ThemeProbeHost(
          key: hostKey,
          initialBrightness: Brightness.light,
          enableSnapshotCrossFade: false,
        ),
      );
      await tester.pumpAndSettle();

      final probeCtx = tester.element(find.byType(_ProbeLeaf));
      final lightTheme = AppTheme.light();
      final darkTheme = AppTheme.dark();

      hostKey.currentState!.setBrightness(Brightness.dark);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 140));

      expect(find.byType(RawImage), findsNothing);
      expect(
        Theme.of(probeCtx).colorScheme.surface,
        isNot(equals(lightTheme.colorScheme.surface)),
      );
      expect(
        Theme.of(probeCtx).colorScheme.surface,
        isNot(equals(darkTheme.colorScheme.surface)),
      );

      await tester.pumpAndSettle();
      expect(Theme.of(probeCtx).colorScheme.surface, darkTheme.colorScheme.surface);
      expect(AetherTheme.colorsOf(probeCtx).surface, AppTheme.aetherDark().colors.surface);
      expect(tester.takeException(), isNull);
    });

    testWidgets('强调色切换平滑插值主色，且中途变更密度或视口尺寸零异常', (tester) async {
      final hostKey = GlobalKey<_ThemeProbeHostState>();
      await tester.pumpWidget(
        _ThemeProbeHost(
          key: hostKey,
          initialBrightness: Brightness.light,
          duration: const Duration(milliseconds: 280),
        ),
      );
      await tester.pumpAndSettle();

      final probeCtx = tester.element(find.byType(_ProbeLeaf));
      final cobaltPrimary = AppTheme.aetherLight(
        seedColor: const Color(0xFF3B6EF5),
      ).colors.primary;
      final emeraldPrimary = AppTheme.aetherLight(
        seedColor: const Color(0xFF059669),
      ).colors.primary;

      hostKey.currentState!.setSeed(const Color(0xFF059669));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 140));

      final midPrimary = Theme.of(probeCtx).colorScheme.primary;
      final midPalettePrimary =
          ThemeTransitionShell.paletteOf(probeCtx).primary;
      expect(midPrimary, isNot(equals(cobaltPrimary)));
      expect(midPrimary, isNot(equals(emeraldPrimary)));
      expect(midPalettePrimary, isNot(equals(cobaltPrimary)));
      expect(midPalettePrimary, isNot(equals(emeraldPrimary)));

      // 过渡中途切换密度应安全撤除可能产生双影的快照并平稳落位
      hostKey.currentState!.setDensity(AetherDensity.compact);
      await tester.pump();
      expect(find.byType(RawImage), findsNothing);
      await tester.pumpAndSettle();

      expect(Theme.of(probeCtx).colorScheme.primary, emeraldPrimary);
      expect(AetherTheme.metricsOf(probeCtx).density, AetherDensity.compact);
      expect(tester.takeException(), isNull);
    });
  });

  group('ExMindApp 端到端深浅主题平滑切换', () {
    testWidgets('点击顶栏主题按钮平滑过渡、不卸载画布、支持中途反转并保持 AetherSurfaceLab 正常',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(ExMindApp(storage: _MemoryStorage()));
      await tester.pumpAndSettle();

      final canvasFinder = find.byType(MindMapCanvas);
      final initialCanvasState = tester.state(canvasFinder);
      final canvasCtx = tester.element(canvasFinder);
      final lightSurface = AppTheme.light().colorScheme.surface;
      final darkSurface = AppTheme.dark().colorScheme.surface;

      expect(Theme.of(canvasCtx).colorScheme.surface, lightSurface);
      expect(AetherSurfaceLab.maybeOf(canvasCtx), isNotNull);

      // 1. 点击顶栏「切换为深色主题」按钮
      await tester.tap(findExMindTooltip('切换为深色主题'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 140));

      final midSurface = Theme.of(canvasCtx).colorScheme.surface;
      expect(midSurface, isNot(equals(lightSurface)));
      expect(midSurface, isNot(equals(darkSurface)));
      expect(ThemeTransitionShell.isTransitioningOf(canvasCtx), isTrue);
      expect(
        identical(tester.state(canvasFinder), initialCanvasState),
        isTrue,
      );

      // 2. 过渡中途立刻反向切回浅色主题
      await tester.tap(findExMindTooltip('切换为浅色主题'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pumpAndSettle();

      expect(Theme.of(canvasCtx).colorScheme.surface, lightSurface);
      expect(Theme.of(canvasCtx).brightness, Brightness.light);
      expect(ThemeTransitionShell.isTransitioningOf(canvasCtx), isFalse);
      expect(
        identical(tester.state(canvasFinder), initialCanvasState),
        isTrue,
      );

      // 3. 再次切至深色并完整落位
      await tester.tap(findExMindTooltip('切换为深色主题'));
      await tester.pumpAndSettle();

      expect(Theme.of(canvasCtx).colorScheme.surface, darkSurface);
      expect(Theme.of(canvasCtx).brightness, Brightness.dark);
      expect(
        AetherTheme.colorsOf(canvasCtx).surface,
        AppTheme.aetherDark().colors.surface,
      );
      expect(AetherSurfaceLab.maybeOf(canvasCtx), isNotNull);
      expect(
        identical(tester.state(canvasFinder), initialCanvasState),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('ExMindApp 在系统开启减少动态效果时点击切换主题立即完成且无残留计时器', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(() {
        tester.binding.setSurfaceSize(null);
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
      });

      await tester.pumpWidget(ExMindApp(storage: _MemoryStorage()));
      await tester.pumpAndSettle();

      final canvasCtx = tester.element(find.byType(MindMapCanvas));
      final darkSurface = AppTheme.dark().colorScheme.surface;

      await tester.tap(findExMindTooltip('切换为深色主题'));
      await tester.pump();

      expect(Theme.of(canvasCtx).colorScheme.surface, darkSurface);
      expect(Theme.of(canvasCtx).brightness, Brightness.dark);
      expect(ThemeTransitionShell.isTransitioningOf(canvasCtx), isFalse);
      expect(find.byType(RawImage), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
