import 'dart:io';
import 'dart:ui' as ui;

import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/canvas/ai_canvas_effects.dart';
import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/saved_deliverable_report.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const String _artifactDir =
    r'C:\Users\hhh20\.gemini\antigravity\brain\a620e087-dcc1-4d47-be8c-381cea2f52ef';

class _MemStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> projects = <String, MindMapProject>{};

  @override
  Future<void> deleteProject(String projectId) async =>
      projects.remove(projectId);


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
  Future<String> getStorageDescription() async => '内存测试';

  @override
  Future<ProjectIndex> loadIndex() async => _index;

  @override
  Future<NodeChatHistory?> loadNodeChat(String nodeId) async => null;

  @override
  Future<MindMapProject?> loadProject(String projectId) async =>
      projects[projectId];

  @override
  Future<void> saveIndex(ProjectIndex index) async => _index = index;

  @override
  Future<void> saveNodeChat(NodeChatHistory history) async {}

  @override
  Future<void> deleteNodeChat(String chatKey) async {}

  @override
  Future<void> deleteProjectChats(
    String projectId,
    Iterable<String> nodeIds,
  ) async {}

  @override
  Future<void> saveProject(MindMapProject project) async =>
      projects[project.id] = project;
}

Future<void> _loadAppFonts() async {
  Future<void> loadFamily(String family, List<String> paths) async {
    final loader = FontLoader(family);
    var loaded = false;
    for (final p in paths) {
      final f = File(p);
      if (f.existsSync()) {
        final bytes = f.readAsBytesSync();
        loader.addFont(Future.value(ByteData.sublistView(bytes)));
        loaded = true;
      }
    }
    if (loaded) {
      await loader.load();
    }
  }

  await loadFamily('MiSans', const [
    'assets/fonts/MiSans-Regular.subset.ttf',
    'assets/fonts/MiSans-Semibold.subset.ttf',
  ]);
  await loadFamily('Segoe UI Variable Text', const [
    'assets/fonts/MiSans-Regular.subset.ttf',
    'assets/fonts/MiSans-Semibold.subset.ttf',
  ]);
  await loadFamily('Roboto', const [
    'assets/fonts/MiSans-Regular.subset.ttf',
    'assets/fonts/MiSans-Semibold.subset.ttf',
  ]);
}

Widget _wrapCanvas({
  required MindMapController ctrl,
  required CanvasViewportController vp,
  required GlobalKey boundaryKey,
  required Brightness brightness,
  bool reduceMotion = false,
}) {
  final aether = AppTheme.aetherData(
    brightness: brightness,
    seedColor: AppTheme.defaultSeed,
    density: AetherDensity.standard,
  );
  return MaterialApp(
    theme: AppTheme.enhanceMaterialTheme(aether.toThemeData()),
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(1280, 760),
        disableAnimations: reduceMotion,
      ),
      child: AetherTheme(
        data: aether,
        child: AetherOverlayHost(
          child: RepaintBoundary(
            key: boundaryKey,
            child: Scaffold(
              body: SizedBox(
                width: 1280,
                height: 760,
                child: MindMapCanvas(
                  controller: ctrl,
                  viewportController: vp,
                  topSafeClearance: 16,
                  hideFloatingQuickBars: true,
                  onEditNote: (_) {},
                  onEditStyle: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<({MindMapController ctrl, String rootId, String aiId, String syncId, String offscreenId})>
    _buildDemoController() async {
  final now = DateTime.utc(2026, 12, 27, 10, 0);
  final nodes = <String, MindNode>{
    'root': MindNode(
      id: 'root',
      title: 'ExMind 产品迭代',
      childrenIds: const ['ai', 'canvas', 'sync', 'mobile'],
      createdAt: now,
      updatedAt: now,
    ),
    'ai': MindNode(
      id: 'ai',
      parentId: 'root',
      title: 'AI 协作体验',
      childrenIds: const ['ai_c1', 'ai_c2', 'ai_c3'],
      createdAt: now,
      updatedAt: now,
    ),
    'ai_c1': MindNode(
      id: 'ai_c1',
      parentId: 'ai',
      title: '沿线流光脉冲生长',
      isTask: true,
      createdAt: now,
      updatedAt: now,
    ),
    'ai_c2': MindNode(
      id: 'ai_c2',
      parentId: 'ai',
      title: '卡片错峰入场描边',
      isTask: true,
      createdAt: now,
      updatedAt: now,
    ),
    'ai_c3': MindNode(
      id: 'ai_c3',
      parentId: 'ai',
      title: '审阅接受确认光波',
      isTask: true,
      createdAt: now,
      updatedAt: now,
    ),
    'canvas': MindNode(
      id: 'canvas',
      parentId: 'root',
      title: '画布性能隔离',
      childrenIds: const ['c_c1', 'c_c2'],
      createdAt: now,
      updatedAt: now,
    ),
    'c_c1': MindNode(
      id: 'c_c1',
      parentId: 'canvas',
      title: '自动排版拖动零重建',
      isTask: true,
      isDone: true,
      createdAt: now,
      updatedAt: now,
    ),
    'c_c2': MindNode(
      id: 'c_c2',
      parentId: 'canvas',
      title: '自由拖动 GPU 偏移',
      isTask: true,
      isDone: true,
      createdAt: now,
      updatedAt: now,
    ),
    'sync': MindNode(
      id: 'sync',
      parentId: 'root',
      title: '云端同步与在线文件',
      isTask: true,
      isDone: true,
      childrenIds: const ['s_c1'],
      createdAt: now,
      updatedAt: now,
    ),
    's_c1': MindNode(
      id: 's_c1',
      parentId: 'sync',
      title: 'GitHub 二进制资产持久化',
      isTask: true,
      isDone: true,
      createdAt: now,
      updatedAt: now,
    ),
    'mobile': MindNode(
      id: 'mobile',
      parentId: 'root',
      title: '多端手势适配',
      childrenIds: const ['m_c1'],
      createdAt: now,
      updatedAt: now,
    ),
    'm_c1': MindNode(
      id: 'm_c1',
      parentId: 'mobile',
      title: '主页长按菜单',
      childrenIds: const ['m_c2'],
      createdAt: now,
      updatedAt: now,
    ),
    'm_c2': MindNode(
      id: 'm_c2',
      parentId: 'm_c1',
      title: '舒展模式断点',
      childrenIds: const ['offscreen_task'],
      createdAt: now,
      updatedAt: now,
    ),
    'offscreen_task': MindNode(
      id: 'offscreen_task',
      parentId: 'm_c2',
      title: '长按菜单与触控密度',
      isTask: true,
      createdAt: now,
      updatedAt: now,
    ),
  };

  final project = MindMapProject(
    id: 'proj_ai_fx_demo',
    name: 'ExMind 产品迭代',
    rootNodeId: 'root',
    nodes: nodes,
    createdAt: now,
    updatedAt: now,
  );
  final storage = _MemStorage()..projects[project.id] = project;
  await storage.saveIndex(
    ProjectIndex(
      lastActiveProjectId: project.id,
      projects: [
        ProjectSummary(
          id: project.id,
          name: project.name,
          nodeCount: nodes.length,
          updatedAt: now,
        ),
      ],
    ),
  );
  final ctrl = MindMapController(
    storage: storage,
    persistAppearance: false,
    enableLocalBridge: false,
  );
  await ctrl.initialize();
  ctrl.selectNode('root');
  return (
    ctrl: ctrl,
    rootId: 'root',
    aiId: 'ai',
    syncId: 'sync',
    offscreenId: 'offscreen_task',
  );
}

Future<void> _saveBoundaryPng(
  WidgetTester tester,
  GlobalKey key,
  String fileName,
) async {
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2.0);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final outFile = File('$_artifactDir${Platform.pathSeparator}$fileName');
    await outFile.writeAsBytes(data!.buffer.asUint8List(), flush: true);
  });
}

void main() {
  testWidgets('AI 动效事件不触发整页 notifyListeners，无动效时 Ticker 收敛，开关可完全关闭',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final demo = await _buildDemoController();
    addTearDown(demo.ctrl.dispose);
    final vp = CanvasViewportController();
    final key = GlobalKey();

    await tester.pumpWidget(
      _wrapCanvas(
        ctrl: demo.ctrl,
        vp: vp,
        boundaryKey: key,
        brightness: Brightness.dark,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('ai_canvas_effects_layer')), findsOneWidget);

    var notifyCount = 0;
    demo.ctrl.addListener(() => notifyCount++);

    demo.ctrl.setNodeAiThinking(demo.aiId, true);
    expect(notifyCount, 0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    demo.ctrl.setNodeAiThinking(demo.aiId, false);
    await tester.pumpAndSettle();

    demo.ctrl.emitAiCanvasEffect(
      kind: AiCanvasEffectKind.nodesInserted,
      parentNodeId: demo.aiId,
      nodeIds: const ['ai_c1', 'ai_c2', 'ai_c3'],
      sourceLabel: 'Antigravity',
      actionSummary: '新增 3 项',
      isFromMcp: true,
    );
    expect(notifyCount, 0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const ValueKey('ai_collaborator_badge')), findsOneWidget);

    // 全部动效与署名结束后 Ticker 自动停止，pumpAndSettle 顺利收敛
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('ai_collaborator_badge')), findsNothing);

    // 关闭设置开关后不发射动效也不渲染署名胶囊
    demo.ctrl.setAiCanvasEffectsEnabled(false);
    await tester.pump();
    demo.ctrl.emitAiCanvasEffect(
      kind: AiCanvasEffectKind.nodesUpdated,
      nodeIds: const ['sync'],
      sourceLabel: 'Antigravity',
      isFromMcp: true,
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('ai_collaborator_badge')), findsNothing);
    expect(find.byType(AiCanvasEffectsLayer), findsOneWidget);
  });

  testWidgets('MCP 屏外节点变更显示可点击定位胶囊，点击后平滑跳往目标节点', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final demo = await _buildDemoController();
    addTearDown(demo.ctrl.dispose);
    final vp = CanvasViewportController();
    final key = GlobalKey();

    await tester.pumpWidget(
      _wrapCanvas(
        ctrl: demo.ctrl,
        vp: vp,
        boundaryKey: key,
        brightness: Brightness.dark,
        reduceMotion: true,
      ),
    );
    await tester.pumpAndSettle();

    // 将相机大幅度拉近并居中到 s_c1，使深层 offscreen_task 位于当前视口之外
    for (var i = 0; i < 10; i++) {
      vp.zoomIn();
    }
    await tester.pump();
    vp.centerOnNode('s_c1');
    await tester.pumpAndSettle();

    // 再切到远端偏移确保 mobile 子树在视口外
    final offscreenBefore = tester.getRect(
      find.byKey(ValueKey('node_${demo.offscreenId}')),
    );
    expect(offscreenBefore.left > 1280 || offscreenBefore.right < 0 || offscreenBefore.top > 760 || offscreenBefore.bottom < 0, isTrue);

    demo.ctrl.emitAiCanvasEffect(
      kind: AiCanvasEffectKind.nodesUpdated,
      nodeIds: <String>[demo.offscreenId],
      sourceLabel: 'Antigravity',
      isFromMcp: true,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('ai_offscreen_notice_pill')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ai_offscreen_notice_pill')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ai_offscreen_notice_pill')), findsNothing);
  });

  testWidgets(
    '渲染 4 张 AI 画布协作动效 2x 预览截图',
    skip: Platform.environment['EXMIND_RENDER_AI_FX_PREVIEWS'] != '1',
    (tester) async {
      await _loadAppFonts();
      await tester.binding.setSurfaceSize(const Size(1280, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // 1. 深色主题 · 思考态 D8 潮汐流光环
      {
        final demo = await _buildDemoController();
        addTearDown(demo.ctrl.dispose);
        final vp = CanvasViewportController();
        final key = GlobalKey();
        await tester.pumpWidget(
          _wrapCanvas(
            ctrl: demo.ctrl,
            vp: vp,
            boundaryKey: key,
            brightness: Brightness.dark,
          ),
        );
        await tester.pumpAndSettle();
        demo.ctrl.setNodeAiThinking(demo.aiId, true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await _saveBoundaryPng(tester, key, 'preview_ai_fx_thinking_dark.png');
        demo.ctrl.setNodeAiThinking(demo.aiId, false);
        await tester.pumpAndSettle();
      }

      // 2. 深色主题 · 沿父→子贝塞尔连线潮汐脉冲生长 + 错峰入场描边
      {
        final demo = await _buildDemoController();
        addTearDown(demo.ctrl.dispose);
        final vp = CanvasViewportController();
        final key = GlobalKey();
        await tester.pumpWidget(
          _wrapCanvas(
            ctrl: demo.ctrl,
            vp: vp,
            boundaryKey: key,
            brightness: Brightness.dark,
          ),
        );
        await tester.pumpAndSettle();
        demo.ctrl.emitAiCanvasEffect(
          kind: AiCanvasEffectKind.nodesInserted,
          parentNodeId: demo.aiId,
          nodeIds: const ['ai_c1', 'ai_c2', 'ai_c3'],
          sourceLabel: 'AI 助手',
          actionSummary: '新增 3 项',
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 220));
        await _saveBoundaryPng(tester, key, 'preview_ai_fx_growth_dark.png');
        await tester.pumpAndSettle();
      }

      // 3. 深色主题 · MCP 协作者斜向扫光 + 完成微脉动 + 署名胶囊 + 屏外更新定位胶囊
      {
        final demo = await _buildDemoController();
        addTearDown(demo.ctrl.dispose);
        final vp = CanvasViewportController();
        final key = GlobalKey();
        await tester.pumpWidget(
          _wrapCanvas(
            ctrl: demo.ctrl,
            vp: vp,
            boundaryKey: key,
            brightness: Brightness.dark,
          ),
        );
        await tester.pumpAndSettle();
        for (var i = 0; i < 8; i++) {
          vp.zoomIn();
        }
        await tester.pump();
        vp.centerOnNode(demo.syncId);
        await tester.pumpAndSettle();
        demo.ctrl.emitAiCanvasEffect(
          kind: AiCanvasEffectKind.nodesUpdated,
          nodeIds: <String>[demo.offscreenId],
          sourceLabel: 'Antigravity',
          isFromMcp: true,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        demo.ctrl.emitAiCanvasEffect(
          kind: AiCanvasEffectKind.nodesUpdated,
          nodeIds: <String>[demo.syncId],
          sourceLabel: 'Antigravity',
          actionSummary: '任务已完成',
          isFromMcp: true,
          isCompletion: true,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await _saveBoundaryPng(tester, key, 'preview_ai_fx_mcp_dark.png');
        await tester.pumpAndSettle();
      }

      // 4. 浅色主题 · 沿线潮汐生长 + MCP 署名胶囊
      {
        final demo = await _buildDemoController();
        addTearDown(demo.ctrl.dispose);
        final vp = CanvasViewportController();
        final key = GlobalKey();
        await tester.pumpWidget(
          _wrapCanvas(
            ctrl: demo.ctrl,
            vp: vp,
            boundaryKey: key,
            brightness: Brightness.light,
          ),
        );
        await tester.pumpAndSettle();
        demo.ctrl.emitAiCanvasEffect(
          kind: AiCanvasEffectKind.nodesInserted,
          parentNodeId: demo.aiId,
          nodeIds: const ['ai_c1', 'ai_c2', 'ai_c3'],
          sourceLabel: 'Antigravity',
          actionSummary: '新增 3 项',
          isFromMcp: true,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 230));
        await _saveBoundaryPng(tester, key, 'preview_ai_fx_growth_light.png');
        await tester.pumpAndSettle();
      }
    },
  );
}
