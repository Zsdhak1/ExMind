import 'package:aether_ui/aether_ui.dart';
import 'package:aether_ui/surface_lab.dart';
import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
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


  final Map<String, SavedDeliverableReport> _reports =
      <String, SavedDeliverableReport>{};

  @override
  Future<List<SavedDeliverableReport>> loadReportHistory() async {
    final list = _reports.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  @override
  Future<void> saveReportHistory(SavedDeliverableReport report) async {
    _reports[report.id] = report;
  }

  @override
  Future<void> deleteReportHistory(String reportId) async {
    _reports.remove(reportId);
  }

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
  int buildCount = 0;

  @override
  Widget build(BuildContext context) {
    buildCount++;
    final theme = Theme.of(context);
    final palette = AetherTheme.colorsOf(context);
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
  group('ThemeTransitionShell 独立组件行为', () {
    testWidgets('快照模式浅色切深色直接切换底层主题并以 GPU 快照淡出，零逐帧 rebuild 且不卸载子树',
        (tester) async {
      final hostKey = GlobalKey<_ThemeProbeHostState>();
      await tester.pumpWidget(
        _ThemeProbeHost(
          key: hostKey,
          initialBrightness: Brightness.light,
          duration: const Duration(milliseconds: 280),
        ),
      );
      await tester.pumpAndSettle();

      final leafStateBefore = tester.state<_ProbeLeafState>(
        find.byType(_ProbeLeaf),
      );
      final lightTheme = AppTheme.light();
      final darkTheme = AppTheme.dark();
      final darkPalette = AppTheme.aetherDark().colors;

      final probeCtx = tester.element(find.byType(_ProbeLeaf));
      expect(
        Theme.of(probeCtx).colorScheme.surface,
        lightTheme.colorScheme.surface,
      );

      final buildsBefore = leafStateBefore.buildCount;

      // 触发浅色 -> 深色
      hostKey.currentState!.setBrightness(Brightness.dark);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 140));

      // 快照模式下底层直接切至目标主题（无需逐帧 ThemeData.lerp），顶层挂载 RawImage 淡出
      expect(find.byType(RawImage), findsOneWidget);
      expect(
        Theme.of(probeCtx).colorScheme.surface,
        darkTheme.colorScheme.surface,
      );
      expect(Theme.of(probeCtx).brightness, Brightness.dark);
      expect(AetherTheme.colorsOf(probeCtx).surface, darkPalette.surface);
      expect(
        identical(tester.state(find.byType(_ProbeLeaf)), leafStateBefore),
        isTrue,
      );
      // 子树仅在切换目标主题时重建，不随动画帧逐帧重建
      expect(leafStateBefore.buildCount - buildsBefore, lessThanOrEqualTo(2));

      // 完成过渡后卸载快照层且不卸载业务子树
      await tester.pumpAndSettle();
      expect(Theme.of(probeCtx).colorScheme.surface, darkTheme.colorScheme.surface);
      expect(Theme.of(probeCtx).brightness, Brightness.dark);
      expect(find.byType(RawImage), findsNothing);
      expect(
        identical(tester.state(find.byType(_ProbeLeaf)), leafStateBefore),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('中途快速反复反转（浅→深→浅→深→浅）无缝接续且零异常', (tester) async {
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

      hostKey.currentState!.setBrightness(Brightness.dark);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byType(RawImage), findsOneWidget);

      // 高频连点反转切换
      hostKey.currentState!.setBrightness(Brightness.light);
      await tester.pump();
      expect(find.byType(RawImage), findsOneWidget);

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
      expect(
        AetherTheme.colorsOf(probeCtx).surface,
        AppTheme.aetherLight().colors.surface,
      );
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

      hostKey.currentState!.setBrightness(Brightness.dark);
      await tester.pump();

      expect(
        Theme.of(probeCtx).colorScheme.surface,
        darkTheme.colorScheme.surface,
      );
      expect(Theme.of(probeCtx).brightness, Brightness.dark);
      expect(find.byType(RawImage), findsNothing);
      expect(tester.binding.hasScheduledFrame, isFalse);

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
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('关闭快照回退模式时使用 AnimatedBuilder + ThemeData.lerp 平滑插值',
        (tester) async {
      final hostKey = GlobalKey<_ThemeProbeHostState>();
      await tester.pumpWidget(
        _ThemeProbeHost(
          key: hostKey,
          initialBrightness: Brightness.light,
          enableSnapshotCrossFade: false,
        ),
      );
      await tester.pumpAndSettle();

      final leafStateBefore = tester.state(find.byType(_ProbeLeaf));
      final probeCtx = tester.element(find.byType(_ProbeLeaf));
      final lightTheme = AppTheme.light();
      final darkTheme = AppTheme.dark();

      hostKey.currentState!.setBrightness(Brightness.dark);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 140));

      expect(find.byType(RawImage), findsNothing);
      final midSurface = Theme.of(probeCtx).colorScheme.surface;
      expect(midSurface, isNot(equals(lightTheme.colorScheme.surface)));
      expect(midSurface, isNot(equals(darkTheme.colorScheme.surface)));
      final lightLum = lightTheme.colorScheme.surface.computeLuminance();
      final darkLum = darkTheme.colorScheme.surface.computeLuminance();
      final midLum = midSurface.computeLuminance();
      expect(midLum, lessThan(lightLum));
      expect(midLum, greaterThan(darkLum));
      expect(
        identical(tester.state(find.byType(_ProbeLeaf)), leafStateBefore),
        isTrue,
      );

      await tester.pumpAndSettle();
      expect(
        Theme.of(probeCtx).colorScheme.surface,
        darkTheme.colorScheme.surface,
      );
      expect(
        AetherTheme.colorsOf(probeCtx).surface,
        AppTheme.aetherDark().colors.surface,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('强调色切换平滑落位目标主色，且中途变更密度安全撤除快照', (tester) async {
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
      final emeraldPrimary = AppTheme.aetherLight(
        seedColor: const Color(0xFF059669),
      ).colors.primary;

      hostKey.currentState!.setSeed(const Color(0xFF059669));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 140));
      expect(find.byType(RawImage), findsOneWidget);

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

      expect(find.byType(RawImage), findsOneWidget);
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
      expect(find.byType(RawImage), findsNothing);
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
      expect(find.byType(RawImage), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
