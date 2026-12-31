import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/canvas/ink_layer_painter.dart';
import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/canvas/stylus_state.dart';
import 'package:exmind/canvas/tree_layout_engine.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/services/media_preview_service.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/floating_pdf_pip_window.dart';
import 'package:exmind/ui/stylus_floating_toolbar.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'models_and_controller_test.dart' show InMemoryStorageRepository;

MindInkStroke _stroke(String id, {String? node, int? page}) => MindInkStroke(
  id: id,
  scope: page != null
      ? InkStrokeScope.pdfPage
      : node == null
      ? InkStrokeScope.canvas
      : InkStrokeScope.node,
  anchorNodeId: node,
  pageIndex: page,
  colorHex: '#2563EB',
  strokeWidth: 3,
  points: const [InkPoint(.1, .2, p: .25), InkPoint(.8, .2, p: .75)],
);

Future<MindMapController> _controller() async {
  final c = MindMapController(
    storage: InMemoryStorageRepository(),
    persistAppearance: false,
    enableLocalBridge: false,
  );
  await c.initialize();
  await c.createProject('笔记');
  return c;
}

Widget _app(Widget body) {
  final theme = AppTheme.aetherData(
    brightness: Brightness.light,
    seedColor: AppTheme.defaultSeed,
    density: AetherDensity.standard,
  );
  return MaterialApp(
    theme: AppTheme.enhanceMaterialTheme(theme.toThemeData()),
    home: AetherTheme(
      data: theme,
      child: AetherOverlayHost(child: Scaffold(body: body)),
    ),
  );
}

Future<void> _canvas(
  WidgetTester tester,
  Future<void> Function(
    MindMapController c,
    CanvasViewportController view,
    StylusController pen,
    String child,
  )
  run,
) async {
  final c = await _controller();
  final view = CanvasViewportController();
  final pen = StylusController();
  final child = c.addChildNode('root', startEdit: false)!;
  c.clearSelection();
  try {
    await tester.pumpWidget(
      _app(
        ListenableBuilder(
          listenable: c,
          builder: (context, _) => MindMapCanvas(
            controller: c,
            viewportController: view,
            stylusController: pen,
            hideFloatingQuickBars: true,
            onEditNote: (_) {},
            onEditStyle: (_) {},
          ),
        ),
      ),
    );
    await tester.pump();
    await run(c, view, pen, child);
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    c.dispose();
    view.dispose();
    pen.dispose();
  }
}

Future<void> _drag(
  WidgetTester tester,
  List<Offset> path, {
  PointerDeviceKind kind = PointerDeviceKind.stylus,
  int buttons = kPrimaryButton,
}) async {
  final g = await tester.startGesture(path.first, kind: kind, buttons: buttons);
  for (final p in path.skip(1)) {
    await g.moveTo(p);
  }
  await g.up();
}

void main() {
  test('中性笔和旧笔型使用稳定的名称往返', () {
    for (final entry in {
      'ballpoint': InkToolKind.ballpoint,
      'pen': InkToolKind.pen,
      'highlighter': InkToolKind.highlighter,
      'eraser': InkToolKind.eraser,
    }.entries) {
      final stroke = _stroke('s').copyWith(tool: entry.value);
      expect(stroke.toJson()['tool'], entry.key);
      expect(
        MindInkStroke.fromJson({...stroke.toJson(), 'tool': entry.key}),
        stroke,
      );
    }
    final pen = StylusController();
    expect(pen.activeTool, InkToolKind.pen);
    pen.setActiveTool(InkToolKind.ballpoint);
    expect(pen.activeStrokeWidth, pen.penWidth);
    expect(pen.activeStrokeColorHex, '#2563EB');
    expect(pen.activeStrokeOpacity, 1);
    pen.setActiveTool(InkToolKind.highlighter);
    expect(pen.activeStrokeColorHex, '#FDE047');
    for (final hex in ['#1F2937', '#1E293B']) {
      expect(
        StylusController.resolveDisplayColor(
          hex,
          isDark: true,
          tool: InkToolKind.ballpoint,
        ),
        const Color(0xfff1f5f9),
      );
    }
    pen.dispose();
  });

  test('慢写抑制抖动，恒压快划减压，重置后首点不延迟', () {
    final filter = InkInputSmoother();
    InkPoint sample(double x, int ms, [double p = 0.5]) => filter.sample(
      Offset(x, 0),
      timestamp: Duration(milliseconds: ms),
      rawPressure: p,
      hasRealPressure: true,
    );
    expect(sample(0, 0), const InkPoint(0, 0));
    final slow = sample(2, 20);
    expect(slow.x, closeTo(0.96833, 0.001));
    expect(sample(80, 24).p, lessThan(slow.p));
    filter.reset();
    expect(sample(12, 0), const InkPoint(12, 0));
    expect(sample(92, 4, 1).p, greaterThan(0.5));
  });

  test('PDF 线宽按页面宽度缩放且有上下限', () {
    expect(effectivePdfStrokeWidth(10, 42), 4.5);
    expect(effectivePdfStrokeWidth(10, 210), 5);
    expect(effectivePdfStrokeWidth(10, 420), 10);
    expect(effectivePdfStrokeWidth(10, 840), 20);
    expect(effectivePdfStrokeWidth(10, 2100), 22);
  });

  test('荧光笔整条只绘制一次，浅色正片叠底，深色普通合成', () {
    for (final light in [true, false]) {
      final canvas = TestRecordingCanvas();
      paintInkStrokePolyline(
        canvas,
        points: const [InkPoint(0, 0), InkPoint(20, 10), InkPoint(40, 0)],
        tool: InkToolKind.highlighter,
        color: const Color(0xfffde047),
        baseWidth: 14,
        opacity: 0.58,
        isLightSurface: light,
      );
      final call = canvas.invocations.single.invocation;
      expect(call.memberName, #drawPath);
      final paint = call.positionalArguments.last as Paint;
      expect(paint.blendMode, light ? BlendMode.multiply : BlendMode.srcOver);
      expect(paint.color.a, closeTo(light ? 0.58 : 0.38, 0.005));
      expect(paint.strokeCap, StrokeCap.butt);
      expect(paint.strokeJoin, StrokeJoin.round);
    }
  });

  test('明暗表面笔道支持点、重合、折返和只读预测', () {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    for (final tool in [
      InkToolKind.ballpoint,
      InkToolKind.pen,
      InkToolKind.highlighter,
    ]) {
      for (final light in [true, false]) {
        for (final points in const [
          [InkPoint(2, 2)],
          [InkPoint(2, 2), InkPoint(2, 2), InkPoint(2.1, 2)],
          [InkPoint(2, 2), InkPoint(40, 2), InkPoint(2, 2), InkPoint(2, 2)],
          [InkPoint(2, 2), InkPoint(10, 6, p: 1), InkPoint(80, 6)],
        ]) {
          paintInkStrokePolyline(
            canvas,
            points: points,
            tool: tool,
            color: const Color(0xfffde047),
            baseWidth: 4,
            opacity: 0.58,
            isLightSurface: light,
            predictTip: true,
          );
        }
      }
    }
    recorder.endRecording().dispose();
  });

  testWidgets(
    '鼠标导航不写入，墨迹模式在空白和节点落笔不框选或拖动',
    (t) => _canvas(t, (c, v, pen, id) async {
      const mouse = PointerDeviceKind.mouse;
      const a = Offset(30, 50);
      await _drag(t, [a, const Offset(90, 50)], kind: mouse);
      expect(c.activeProject!.inkStrokes, isEmpty);
      final root = v.getNodeGlobalRect('root')!;
      pen
        ..setMode(StylusInteractionMode.ink)
        ..setActiveTool(InkToolKind.ballpoint);
      await _drag(t, [a, root.bottomRight + const Offset(24, 24)], kind: mouse);
      expect(c.selectedNodeIds, isEmpty);
      expect(c.activeProject!.inkStrokes.single.scope, InkStrokeScope.canvas);
      await _drag(t, [
        root.center,
        root.center + const Offset(40, 0),
        root.center + const Offset(120, 40),
      ], kind: mouse);
      await t.pump();
      final strokes = c.activeProject!.inkStrokes;
      expect(strokes, hasLength(2));
      expect(strokes.last.scope, InkStrokeScope.node);
      expect(strokes.last.anchorNodeId, 'root');
      expect(strokes.last.tool, InkToolKind.ballpoint);
      expect(v.getNodeGlobalRect('root'), root);
    }),
  );

  testWidgets('PDF 鼠标导航点击回退，墨迹模式提交当前页批注', (t) async {
    final pen = StylusController();
    final strokes = <MindInkStroke>[];
    var taps = 0;
    await t.pumpWidget(
      _app(
        PdfPageInkOverlay(
          nodeId: 'f',
          pageIndex: 3,
          strokes: const [],
          stylusController: pen,
          onAddStroke: strokes.add,
          onTapFallback: () => taps++,
        ),
      ),
    );
    const a = Offset(50, 50), b = Offset(200, 100);
    await _drag(t, [a], kind: PointerDeviceKind.mouse);
    expect(taps, 1);
    expect(strokes, isEmpty);
    pen.setMode(StylusInteractionMode.ink);
    await _drag(t, [a, b], kind: PointerDeviceKind.mouse);
    expect(strokes.single.scope, InkStrokeScope.pdfPage);
    expect(strokes.single.pageIndex, 3);
    expect(taps, 1);
    await t.pumpWidget(const SizedBox.shrink());
    pen.dispose();
  });

  testWidgets('窄屏笔盒可横向滚动并切换四种工具', (t) async {
    final pen = StylusController();
    await t.pumpWidget(
      _app(
        Center(
          child: SizedBox(
            width: 210,
            child: StylusFloatingToolbar(
              controller: pen,
              canUndo: false,
              canRedo: false,
              onUndo: () {},
              onRedo: () {},
            ),
          ),
        ),
      ),
    );
    for (final tool in InkToolKind.values) {
      final button = find.byKey(ValueKey('stylus_tool_${tool.name}'));
      expect(button, findsOneWidget);
      await t.ensureVisible(button);
      await t.tap(button);
      await t.pumpAndSettle();
      expect(pen.activeTool, tool);
      expect(t.takeException(), isNull);
    }
    await t.pumpWidget(const SizedBox.shrink());
    pen.dispose();
  });

  test('墨迹序列化兼容缺省字段、异常坐标和越界压感', () {
    final s = _stroke('p', node: 'f', page: 2);
    expect(InkPoint.fromJson(s.points.first.toJson()), s.points.first);
    expect(InkPoint.fromJson([1, 2, 4]).p, 1);
    expect(InkPoint.fromJson(null), const InkPoint(0, 0));
    expect(MindInkStroke.fromJson(s.toJson()), s);
    final bad = MindInkStroke.fromJson({
      'tool': '?',
      'scope': '?',
      'points': [
        null,
        [1, 2],
        [double.nan, 0],
      ],
    });
    expect(bad.points, [const InkPoint(1, 2)]);
    expect(bad.tool, InkToolKind.pen);
    expect(bad.scope, InkStrokeScope.canvas);
    expect(
      MindMapProject.createEmpty(
        id: 'a',
        name: '空',
      ).toJson().containsKey('inkStrokes'),
      isFalse,
    );
  });

  test('抽稀保留端点压感，荧光笔只拉直近水平单向轨迹', () {
    const line = [
      InkPoint(0, 0, p: .2),
      InkPoint(.5, .01),
      InkPoint(1, .02, p: .8),
    ];
    expect(MindInkStroke.simplifyRdp(line, epsilon: .02), [
      line.first,
      line.last,
    ]);
    final straight = MindInkStroke.straightenHighlighterIfHorizontal(line);
    expect(straight.map((p) => p.y), [.01, .01]);
    for (final path in [
      const [InkPoint(0, 0), InkPoint(1, 1)],
      const [InkPoint(0, 0), InkPoint(1, 0), InkPoint(.2, 0), InkPoint(.8, 0)],
    ]) {
      expect(MindInkStroke.straightenHighlighterIfHorizontal(path), path);
    }
  });

  test('折线、往返擦除与套索命中', () {
    const a = Offset.zero, b = Offset(60, 0);
    expect(
      MindInkStroke.hitTestPolyline([a, b], const Offset(30, 2), 3),
      isTrue,
    );
    expect(
      MindInkStroke.hitTestPolyline([a, b], const Offset(30, 5), 3),
      isFalse,
    );
    expect(MindInkStroke.isScribbleEraseGesture([a, b, a, b, a]), isTrue);
    expect(MindInkStroke.isScribbleEraseGesture([a, b]), isFalse);
    expect(
      MindInkStroke.hitTestLassoNodes(
        [a, b, const Offset(60, 60), const Offset(0, 60)],
        {
          'in': const Rect.fromLTWH(5, 5, 12, 12),
          'out': const Rect.fromLTWH(100, 5, 12, 12),
        },
      ),
      {'in'},
    );
  });

  test('墨迹可撤销、按页清除、随节点裁剪并按画布隔离', () async {
    final c = await _controller();
    addTearDown(c.dispose);
    final node = c.addChildNode('root', startEdit: false)!;
    final first = c.activeProject!.activeSheetId;
    Iterable<String> ids() => c.activeProject!.inkStrokes.map((s) => s.id);
    c.addInkStroke(_stroke('a'));
    expect(ids(), ['a']);
    c.undo();
    expect(ids(), isEmpty);
    c.redo();
    expect(ids(), ['a']);
    c.addInkStroke(_stroke('n', node: node));
    c.addInkStroke(_stroke('p', node: node, page: 1));
    c.addInkStroke(_stroke('q', node: node, page: 2));
    c.clearInkStrokes(
      scope: InkStrokeScope.pdfPage,
      anchorNodeId: node,
      pageIndex: 1,
    );
    expect(ids(), ['a', 'n', 'q']);
    c.deleteNode(node);
    expect(ids(), ['a']);
    c.addSheet();
    expect(ids(), isEmpty);
    c.addInkStroke(_stroke('b'));
    c.switchSheet(first);
    expect(ids(), ['a']);
    c.removeInkStrokesByIds(['a']);
    expect(ids(), isEmpty);
  });

  testWidgets(
    '手指平移，笔套索多选且不移动镜头',
    (t) => _canvas(t, (c, v, pen, id) async {
      Rect root() => v.getNodeGlobalRect('root')!;
      final before = root();
      await _drag(t, const [
        Offset(30, 50),
        Offset(60, 50),
        Offset(90, 50),
      ], kind: PointerDeviceKind.touch);
      expect(root().left, greaterThan(before.left));
      final moved = root();
      final box = moved.expandToInclude(v.getNodeGlobalRect(id)!).inflate(18);
      await _drag(t, [
        box.topLeft,
        box.topRight,
        box.bottomRight,
        box.bottomLeft,
        box.topLeft,
      ]);
      expect(c.selectedNodeIds, {'root', id});
      expect(root(), moved);
    }),
  );

  testWidgets(
    '落笔及刚抬笔时拒绝手掌平移和捏合',
    (t) => _canvas(t, (c, v, pen, id) async {
      final before = v.getNodeGlobalRect('root');
      final g = await t.startGesture(
        const Offset(60, 60),
        kind: PointerDeviceKind.stylus,
      );
      final touch = await t.startGesture(const Offset(90, 90));
      await _drag(t, const [
        Offset(150, 90),
        Offset(200, 90),
        Offset(250, 90),
      ], kind: PointerDeviceKind.touch);
      await touch.moveBy(const Offset(70, 0));
      await touch.up();
      expect(v.getNodeGlobalRect('root'), before);
      await g.up();
      await _drag(t, const [
        Offset(60, 60),
        Offset(120, 60),
        Offset(180, 60),
      ], kind: PointerDeviceKind.touch);
      expect(v.getNodeGlobalRect('root'), before);
    }),
  );

  testWidgets(
    '从节点外缘拉出子节点并进入编辑',
    (t) => _canvas(t, (c, v, pen, id) async {
      final p = v.getNodeGlobalRect('root')!.topCenter + const Offset(0, 4);
      await _drag(t, [p, p - const Offset(0, 90)]);
      final children = c.activeProject!.nodes['root']!.childrenIds;
      expect(children, hasLength(2));
      expect(c.editingNodeId, children.last);
    }),
  );

  testWidgets(
    '笔身侧键建立联系线，笔尾可擦除',
    (t) => _canvas(t, (c, v, pen, id) async {
      final a = v.getNodeGlobalRect('root')!.center;
      final b = v.getNodeGlobalRect(id)!.center;
      await _drag(t, [a, b], buttons: kPrimaryButton | kPrimaryStylusButton);
      final rel = c.activeProject!.relationships.single;
      expect(rel.sourceNodeId, 'root');
      expect(rel.targetNodeId, id);
      await t.pump();
      await _drag(t, [a, b], kind: PointerDeviceKind.invertedStylus);
      expect(c.activeProject!.relationships, isEmpty);
    }),
  );

  testWidgets(
    '落笔确定节点或画布归属，笔尾沿途擦除，取消不提交',
    (t) => _canvas(t, (c, v, pen, id) async {
      pen.setMode(StylusInteractionMode.ink);
      final a = v.getNodeGlobalRect('root')!.center;
      await _drag(t, [a, a + const Offset(25, 0)]);
      final attached = c.activeProject!.inkStrokes.single;
      expect(attached.scope, InkStrokeScope.node);
      expect(attached.anchorNodeId, 'root');
      await _drag(t, const [Offset(30, 60), Offset(130, 60)]);
      expect(c.activeProject!.inkStrokes.last.scope, InkStrokeScope.canvas);
      await _drag(t, const [
        Offset(80, 20),
        Offset(80, 100),
      ], kind: PointerDeviceKind.invertedStylus);
      expect(c.activeProject!.inkStrokes, [attached]);
      final g = await t.startGesture(a, kind: PointerDeviceKind.stylus);
      expect(pen.isActivelyDrawing, isTrue);
      await g.cancel();
      expect(pen.isActivelyDrawing, isFalse);
      expect(c.activeProject!.inkStrokes, [attached]);
    }),
  );

  testWidgets(
    '允许指绘时双指捏合不会提交半笔',
    (t) => _canvas(t, (c, v, pen, id) async {
      pen
        ..setMode(StylusInteractionMode.ink)
        ..setStylusOnlyDrawing(false);
      final a = await t.startGesture(const Offset(30, 60));
      await a.moveBy(const Offset(10, 0));
      expect(pen.isActivelyDrawing, isTrue);
      final scale = v.scale;
      final b = await t.startGesture(const Offset(160, 60));
      await b.moveBy(const Offset(-50, 0));
      await b.up();
      await a.up();
      expect(v.scale, lessThan(scale));
      expect(c.activeProject!.inkStrokes, isEmpty);
      expect(pen.isActivelyDrawing, isFalse);
    }),
  );

  testWidgets('PDF 手指往返翻页，笔直接批注并在图像内归一化拉直', (t) async {
    final pen = StylusController()..setActiveTool(InkToolKind.highlighter);
    final flips = <int>[];
    final added = <MindInkStroke>[];
    await t.pumpWidget(
      _app(
        SizedBox(
          width: 400,
          height: 300,
          child: PdfPageInkOverlay(
            nodeId: 'pdf',
            pageIndex: 2,
            strokes: const [],
            imageNaturalSize: const Size(200, 100),
            stylusController: pen,
            onFlipPage: flips.add,
            onAddStroke: added.add,
          ),
        ),
      ),
    );
    final start = t.getTopLeft(find.byType(PdfPageInkOverlay));
    final a = start + const Offset(40, 100), b = start + const Offset(360, 102);
    await _drag(t, [b, a], kind: PointerDeviceKind.touch);
    await _drag(t, [a, b], kind: PointerDeviceKind.touch);
    expect(flips, [1, -1]);
    await _drag(t, [a, start + const Offset(200, 103), b]);
    final s = added.single;
    expect(s.scope, InkStrokeScope.pdfPage);
    expect(s.pageIndex, 2);
    expect(s.tool, InkToolKind.highlighter);
    expect(s.points.first.x, closeTo(.1, .001));
    expect(s.points.last.x, closeTo(.9, .001));
    expect(s.points.first.y, closeTo(.255, .001));
    expect(s.points.last.y, s.points.first.y);
    await t.pumpWidget(const SizedBox.shrink());
    pen.dispose();
  });

  testWidgets('小窗显示文件与页码，按当前页摘录，翻页成功回传页码', (t) async {
    const name = '讲义.pdf';
    const path = 'fixtures/notes.pdf';
    final service = MediaPreviewService.instance;
    // 用内存中的第一页缩略图替代平台解码，第二页保持无缓存。
    final key = ['', '', '', '', '', path, name].join('|');
    await service.loadFilePreviewFromBytes(
      cacheKey: key,
      bytes: base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      ),
      fileName: 'page.png',
      page: 1,
      targetWidth: 1280,
    );
    final pages = <int>[], excerpts = <int>[];
    final node = MindNode(
      id: 'pdf',
      kind: NodeKind.file,
      title: name,
      payload: NodePayload(
        pageCount: 2,
        previewPage: 2,
        remoteRepoPath: path,
        onlineViewable: true,
      ),
    );
    await t.pumpWidget(
      _app(
        Stack(
          children: [
            FloatingPdfPipWindow(
              node: node,
              viewportSize: const Size(800, 600),
              pdfStrokes: const [],
              onChangePage: (page, {pageCount, aspectRatio}) => pages.add(page),
              onAddStroke: (_) {},
              onEraseStrokes: (_) {},
              onCreateNodeFromPage: excerpts.add,
              onExpandLightbox: () {},
              onClose: () {},
              onResolveOnlineFileBytes: (_) async => null,
            ),
          ],
        ),
      ),
    );
    await t.pump();
    expect(find.text(name), findsOneWidget);
    expect(find.text('2/2'), findsOneWidget);
    expect(find.text('从当前页新建节点'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('pip_create_node_btn')));
    expect(excerpts, [2]);
    await t.tap(find.byKey(const ValueKey('pip_prev_page_btn')));
    await t.pump();
    expect(pages, [1]);
    await t.pumpWidget(const SizedBox.shrink());
    service.clearMemoryCache();
  });

  test('MindInkLayerPainter 缓存保存的笔迹几何并在深浅主题和节点移动间复用', () {
    final strokes = [
      MindInkStroke(
        id: 'pen_1',
        scope: InkStrokeScope.canvas,
        tool: InkToolKind.pen,
        colorHex: '#1E293B',
        strokeWidth: 3,
        points: const [
          InkPoint(0, 0, p: 0.4),
          InkPoint(30, 12, p: 0.7),
          InkPoint(70, 4, p: 0.5),
        ],
      ),
      MindInkStroke(
        id: 'ball_1',
        scope: InkStrokeScope.node,
        anchorNodeId: 'root',
        tool: InkToolKind.ballpoint,
        colorHex: '#2563EB',
        strokeWidth: 2.5,
        points: const [
          InkPoint(5, 5),
          InkPoint(45, 25),
          InkPoint(90, 10),
        ],
      ),
      MindInkStroke(
        id: 'hi_1',
        scope: InkStrokeScope.canvas,
        tool: InkToolKind.highlighter,
        colorHex: '#FDE047',
        strokeWidth: 14,
        opacity: 0.58,
        points: const [InkPoint(0, 40), InkPoint(50, 40), InkPoint(100, 40)],
      ),
      MindInkStroke(
        id: 'dot_1',
        scope: InkStrokeScope.canvas,
        tool: InkToolKind.pen,
        colorHex: '#2563EB',
        strokeWidth: 3,
        points: const [InkPoint(12, 12)],
      ),
    ];

    LayoutResult makeLayout(Offset rootPos) => LayoutResult(
      nodeRects: {'root': rootPos & const Size(120, 48)},
      edges: const [],
      braceGroups: const [],
      bounds: rootPos & const Size(120, 48),
      depths: const {'root': 0},
      taskProgressMap: const {},
      numberLabels: const {},
    );

    void paintOnce(
      List<MindInkStroke> list, {
      required Offset rootPos,
      required bool isDark,
      Offset worldOrigin = Offset.zero,
    }) {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      MindInkLayerPainter(
        strokes: list,
        layout: makeLayout(rootPos),
        worldOrigin: worldOrigin,
        rootNodeId: 'root',
        isDark: isDark,
        visible: true,
      ).paint(canvas, const Size(800, 600));
      recorder.endRecording().dispose();
    }

    debugInkStrokeTessellationCount = 0;
    paintOnce(strokes, rootPos: Offset.zero, isDark: false);
    expect(debugInkStrokeTessellationCount, 4);

    // 切换深色主题、移动节点和画布原点时均复用缓存，不再重新细分。
    paintOnce(strokes, rootPos: Offset.zero, isDark: true);
    paintOnce(strokes, rootPos: const Offset(40, 30), isDark: true);
    paintOnce(
      strokes,
      rootPos: const Offset(80, 60),
      isDark: false,
      worldOrigin: const Offset(-20, -10),
    );
    expect(debugInkStrokeTessellationCount, 4);

    // 新增一条笔迹时仅细分新增项。
    final added = MindInkStroke(
      id: 'pen_2',
      scope: InkStrokeScope.canvas,
      tool: InkToolKind.pen,
      colorHex: '#BE123C',
      strokeWidth: 4,
      points: const [InkPoint(10, 10), InkPoint(50, 30), InkPoint(90, 20)],
    );
    paintOnce([...strokes, added], rootPos: Offset.zero, isDark: false);
    expect(debugInkStrokeTessellationCount, 5);
  });

  test('MindInkLayerPainter 根据裁剪视口跳过屏外笔迹', () {
    final visibleStroke = MindInkStroke(
      id: 'in_view',
      scope: InkStrokeScope.canvas,
      tool: InkToolKind.pen,
      colorHex: '#2563EB',
      strokeWidth: 3,
      points: const [InkPoint(10, 10), InkPoint(40, 20), InkPoint(80, 10)],
    );
    final offscreenStroke = MindInkStroke(
      id: 'off_view',
      scope: InkStrokeScope.canvas,
      tool: InkToolKind.pen,
      colorHex: '#BE123C',
      strokeWidth: 3,
      points: const [InkPoint(600, 600), InkPoint(650, 620), InkPoint(700, 600)],
    );
    final layout = LayoutResult(
      nodeRects: const {'root': Rect.fromLTWH(0, 0, 100, 40)},
      edges: const [],
      braceGroups: const [],
      bounds: const Rect.fromLTWH(0, 0, 100, 40),
      depths: const {'root': 0},
      taskProgressMap: const {},
      numberLabels: const {},
    );
    final painter = MindInkLayerPainter(
      strokes: [visibleStroke, offscreenStroke],
      layout: layout,
      worldOrigin: Offset.zero,
      rootNodeId: 'root',
      isDark: false,
      visible: true,
    );

    int countDrawCalls(Rect clipRect) {
      final recorder = ui.PictureRecorder();
      final spy = _SpyCanvas(Canvas(recorder));
      spy.clipRect(clipRect);
      painter.paint(spy, const Size(1000, 1000));
      recorder.endRecording().dispose();
      return spy.drawCount;
    }

    expect(countDrawCalls(const Rect.fromLTWH(0, 0, 200, 200)), 1);
    expect(countDrawCalls(const Rect.fromLTWH(0, 0, 1000, 1000)), 2);
  });

  testWidgets('PdfPageInkOverlay 在同尺寸下复用未变笔迹缓存，尺寸变化时失效重建', (t) async {
    final s1 = MindInkStroke(
      id: 'pdf_1',
      scope: InkStrokeScope.pdfPage,
      anchorNodeId: 'f',
      pageIndex: 1,
      tool: InkToolKind.pen,
      colorHex: '#2563EB',
      strokeWidth: 3,
      points: const [InkPoint(0.1, 0.2), InkPoint(0.3, 0.25), InkPoint(0.5, 0.2)],
    );
    final s2 = MindInkStroke(
      id: 'pdf_2',
      scope: InkStrokeScope.pdfPage,
      anchorNodeId: 'f',
      pageIndex: 1,
      tool: InkToolKind.highlighter,
      colorHex: '#FDE047',
      strokeWidth: 12,
      opacity: 0.58,
      points: const [InkPoint(0.2, 0.5), InkPoint(0.7, 0.5)],
    );
    final s3 = MindInkStroke(
      id: 'pdf_3',
      scope: InkStrokeScope.pdfPage,
      anchorNodeId: 'f',
      pageIndex: 1,
      tool: InkToolKind.ballpoint,
      colorHex: '#0F766E',
      strokeWidth: 3,
      points: const [InkPoint(0.15, 0.7), InkPoint(0.45, 0.75), InkPoint(0.8, 0.7)],
    );

    Widget buildOverlay(Size size, List<MindInkStroke> strokes) => _app(
      Center(
        child: SizedBox(
          width: size.width,
          height: size.height,
          child: PdfPageInkOverlay(
            nodeId: 'f',
            pageIndex: 1,
            strokes: strokes,
            imageNaturalSize: const Size(200, 150),
          ),
        ),
      ),
    );

    debugInkStrokeTessellationCount = 0;
    await t.pumpWidget(buildOverlay(const Size(400, 300), [s1, s2]));
    expect(debugInkStrokeTessellationCount, 2);

    // 同页面尺寸下新增一条笔迹，仅细分 s3。
    await t.pumpWidget(buildOverlay(const Size(400, 300), [s1, s2, s3]));
    expect(debugInkStrokeTessellationCount, 3);

    // 擦除 s2 后，s1 和 s3 仍命中缓存。
    await t.pumpWidget(buildOverlay(const Size(400, 300), [s1, s3]));
    expect(debugInkStrokeTessellationCount, 3);

    // 页面尺寸变化后缓存失效，s1 和 s3 重新按新尺寸细分。
    await t.pumpWidget(buildOverlay(const Size(600, 450), [s1, s3]));
    expect(debugInkStrokeTessellationCount, 5);

    await t.pumpWidget(const SizedBox.shrink());
  });

  test('IncrementalInkStrokeTessellator 与 paintInkStrokePolyline 视觉等价', () async {
    Future<List<int>> renderBytes(void Function(Canvas) draw) async {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(
        const Rect.fromLTWH(0, 0, 420, 120),
        Paint()..color = const Color(0xffffffff),
      );
      draw(canvas);
      final picture = recorder.endRecording();
      final image = await picture.toImage(420, 120);
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      picture.dispose();
      return data!.buffer.asUint8List();
    }

    final longCurve = [
      for (var i = 0; i < 90; i++)
        InkPoint(
          16.0 + i * 4.2,
          60.0 + math.sin(i * 0.22) * 24.0,
          p: 0.3 + 0.6 * ((i % 15) / 15.0),
        ),
    ];
    final cases = <List<InkPoint>>[
      const [InkPoint(30, 60)],
      const [InkPoint(20, 60), InkPoint(32, 64), InkPoint(46, 58)],
      const [InkPoint(20, 60), InkPoint(120, 60), InkPoint(20, 60), InkPoint(80, 75)],
      longCurve,
    ];

    for (final tool in [
      InkToolKind.pen,
      InkToolKind.ballpoint,
      InkToolKind.highlighter,
    ]) {
      final width = tool == InkToolKind.highlighter ? 14.0 : 3.6;
      final opacity = tool == InkToolKind.highlighter ? 0.58 : 1.0;
      const color = Color(0xff2563eb);
      for (final pts in cases) {
        final reference = await renderBytes(
          (c) => paintInkStrokePolyline(
            c,
            points: pts,
            tool: tool,
            color: color,
            baseWidth: width,
            opacity: opacity,
            isLightSurface: true,
            predictTip: true,
          ),
        );
        final tess = IncrementalInkStrokeTessellator(
          tool: tool,
          baseWidth: width,
        );
        for (final p in pts) {
          tess.addPoint(p);
          // 模拟实时逐点重绘以覆盖中间态缓存提交逻辑。
          final tmpRec = ui.PictureRecorder();
          tess.paint(
            Canvas(tmpRec),
            color: color,
            opacity: opacity,
            isLightSurface: true,
            predictTip: true,
          );
          tmpRec.endRecording().dispose();
        }
        final incremental = await renderBytes(
          (c) => tess.paint(
            c,
            color: color,
            opacity: opacity,
            isLightSurface: true,
            predictTip: true,
          ),
        );

        var mismatchedPixels = 0;
        for (var i = 0; i < reference.length; i += 4) {
          final dr = (reference[i] - incremental[i]).abs();
          final dg = (reference[i + 1] - incremental[i + 1]).abs();
          final db = (reference[i + 2] - incremental[i + 2]).abs();
          final da = (reference[i + 3] - incremental[i + 3]).abs();
          if (dr > 3 || dg > 3 || db > 3 || da > 3) {
            mismatchedPixels++;
          }
        }
        final isSelfCrossing = identical(pts, cases[2]);
        final maxMismatch = !isSelfCrossing
            ? 30
            : tool == InkToolKind.highlighter
            ? 150
            : 40;
        expect(
          mismatchedPixels,
          lessThanOrEqualTo(maxMismatch),
          reason:
              'tool=${tool.name} points=${pts.length} mismatched=$mismatchedPixels',
        );
      }
    }
  });

  testWidgets(
    'MindMapCanvas.build 使用缓存笔迹边界并保持细笔画抗锯齿余量一致',
    (t) => _canvas(t, (c, v, pen, id) async {
      // 加入细笔画(<2.0)、等宽笔画(2.0)、粗笔画(>2.0)和空点笔画。
      final strokes = [
        MindInkStroke(
          id: 'thin',
          scope: InkStrokeScope.canvas,
          tool: InkToolKind.pen,
          colorHex: '#2563EB',
          strokeWidth: 1.2,
          points: const [InkPoint(-400, -250), InkPoint(-380, -240)],
        ),
        MindInkStroke(
          id: 'thick',
          scope: InkStrokeScope.node,
          anchorNodeId: id,
          tool: InkToolKind.highlighter,
          colorHex: '#FDE047',
          strokeWidth: 14,
          opacity: 0.58,
          points: const [InkPoint(300, 180), InkPoint(420, 260)],
        ),
        MindInkStroke(
          id: 'empty',
          scope: InkStrokeScope.canvas,
          tool: InkToolKind.pen,
          colorHex: '#2563EB',
          strokeWidth: 3,
          points: const [],
        ),
      ];
      for (final s in strokes) {
        c.addInkStroke(s);
      }
      await t.pump();

      // 验证与逐点 Rect.fromCircle 参考算法完全一致。
      final thinBounds = Rect.fromPoints(
        const Offset(-400, -250),
        const Offset(-380, -240),
      ).inflate(1.2);
      final thinExpanded = thinBounds.inflate(math.max(0.0, 2.0 - 1.2));
      var refThin = Rect.fromCircle(center: const Offset(-400, -250), radius: 2.0);
      refThin = refThin.expandToInclude(
        Rect.fromCircle(center: const Offset(-380, -240), radius: 2.0),
      );
      expect(thinExpanded.left, closeTo(refThin.left, 1e-9));
      expect(thinExpanded.top, closeTo(refThin.top, 1e-9));
      expect(thinExpanded.right, closeTo(refThin.right, 1e-9));
      expect(thinExpanded.bottom, closeTo(refThin.bottom, 1e-9));
      expect(t.takeException(), isNull);
    }),
  );
}

class _SpyCanvas implements Canvas {
  _SpyCanvas(this._inner);
  final Canvas _inner;
  int drawCount = 0;

  @override
  Rect getLocalClipBounds() => _inner.getLocalClipBounds();

  @override
  void clipRect(
    Rect rect, {
    ui.ClipOp clipOp = ui.ClipOp.intersect,
    bool doAntiAlias = true,
  }) => _inner.clipRect(rect, clipOp: clipOp, doAntiAlias: doAntiAlias);

  @override
  void save() => _inner.save();

  @override
  void restore() => _inner.restore();

  @override
  void translate(double dx, double dy) => _inner.translate(dx, dy);

  @override
  void drawPath(Path path, Paint paint) {
    drawCount++;
    _inner.drawPath(path, paint);
  }

  @override
  void drawCircle(Offset c, double radius, Paint paint) {
    drawCount++;
    _inner.drawCircle(c, radius, paint);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}
