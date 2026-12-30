import 'dart:math' as math;

import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/canvas/markdown_node_content.dart';
import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/canvas/node_card.dart';
import 'package:exmind/canvas/tree_layout_engine.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/theme/node_palette.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _MemStorage implements ProjectStorageRepository {
  ProjectIndex _index = ProjectIndex();
  final Map<String, MindMapProject> projects = <String, MindMapProject>{};

  @override
  Future<void> deleteProject(String projectId) async =>
      projects.remove(projectId);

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

void main() {
  testWidgets(
    '在节点展开的备注内容上滚动（含滚到底部边缘）不触发画布缩放，空白处滚轮正常缩放',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final ctrl = MindMapController(
        storage: _MemStorage(),
        persistAppearance: false,
        enableLocalBridge: false,
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();

      final rootId = ctrl.activeProject!.rootNodeId;
      final noteLines = List<String>.generate(
        24,
        (i) => '- 备注行 ${i + 1}：用于验证滚轮不穿透到画布缩放',
      ).join('\n');
      ctrl.updateNodeDetails(nodeId: rootId, note: noteLines, dueDate: null);
      ctrl.toggleNodeNoteExpanded(rootId, expanded: true);

      final viewport = CanvasViewportController();
      addTearDown(viewport.dispose);
      final aether = AppTheme.aetherData(
        brightness: Brightness.dark,
        seedColor: AppTheme.defaultSeed,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.enhanceMaterialTheme(aether.toThemeData()),
          home: AetherTheme(
            data: aether,
            child: AetherOverlayHost(
              child: Scaffold(
                body: ListenableBuilder(
                  listenable: ctrl,
                  builder: (_, _) => MindMapCanvas(
                    controller: ctrl,
                    viewportController: viewport,
                    onEditNote: (_) {},
                    onEditStyle: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final noteFinder = find.byKey(ValueKey('node_inline_note_$rootId'));
      expect(noteFinder, findsOneWidget);
      final noteCenter = tester.getCenter(noteFinder);
      final scrollableFinder = find.descendant(
        of: noteFinder,
        matching: find.byType(Scrollable),
      );
      expect(scrollableFinder, findsOneWidget);
      final scrollableState = tester.state<ScrollableState>(scrollableFinder);
      expect(scrollableState.position.maxScrollExtent, greaterThan(0));

      final initialScale = viewport.scale;

      // 1. 备注内部向下滚轮：备注滚动，画布缩放比例保持不变
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: noteCenter,
          scrollDelta: const Offset(0, 120),
        ),
      );
      await tester.pumpAndSettle();

      expect(scrollableState.position.pixels, greaterThan(0));
      expect(viewport.scale, closeTo(initialScale, 0.0001));

      // 2. 继续大幅向下滚动越过底部边界：仍不触发画布缩放
      for (var i = 0; i < 4; i++) {
        await tester.sendEventToBinding(
          PointerScrollEvent(
            position: noteCenter,
            scrollDelta: const Offset(0, 600),
          ),
        );
        await tester.pump();
      }
      expect(
        scrollableState.position.pixels,
        closeTo(scrollableState.position.maxScrollExtent, 0.5),
      );
      expect(viewport.scale, closeTo(initialScale, 0.0001));

      // 3. 空白画布处向上滚轮：画布正常放大
      await tester.sendEventToBinding(
        const PointerScrollEvent(
          position: Offset(40, 40),
          scrollDelta: Offset(0, -120),
        ),
      );
      await tester.pumpAndSettle();
      expect(viewport.scale, greaterThan(initialScale));
    },
  );

  testWidgets(
    '胶囊根节点展开长备注时圆角封顶，收起备注按钮严格位于节点深色底色内',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final ctrl = MindMapController(
        storage: _MemStorage(),
        persistAppearance: false,
        enableLocalBridge: false,
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();

      final rootId = ctrl.activeProject!.rootNodeId;
      final noteLines = List<String>.generate(
        20,
        (i) => '- 长备注条目 ${i + 1}：验证高卡片下胶囊节点不会畸变成正圆导致右下角按钮落入浅色画布背景。',
      ).join('\n');
      ctrl.updateNodeDetails(nodeId: rootId, note: noteLines, dueDate: null);
      ctrl.toggleNodeNoteExpanded(rootId, expanded: true);

      final viewport = CanvasViewportController();
      addTearDown(viewport.dispose);
      final aether = AppTheme.aetherData(
        brightness: Brightness.light,
        seedColor: AppTheme.defaultSeed,
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.enhanceMaterialTheme(aether.toThemeData()),
          home: AetherTheme(
            data: aether,
            child: AetherOverlayHost(
              child: Scaffold(
                body: ListenableBuilder(
                  listenable: ctrl,
                  builder: (_, _) => MindMapCanvas(
                    controller: ctrl,
                    viewportController: viewport,
                    onEditNote: (_) {},
                    onEditStyle: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final cardFinder = find.byWidgetPredicate(
        (w) => w is NodeCard && w.node.id == rootId,
      );
      final toggleFinder = find.byKey(ValueKey('node_note_toggle_$rootId'));
      expect(cardFinder, findsOneWidget);
      expect(toggleFinder, findsOneWidget);

      final cardRect = tester.getRect(cardFinder);
      final toggleRect = tester.getRect(toggleFinder);
      expect(cardRect.height, greaterThan(220.0));

      final capRadius = math.min(
        cardRect.height / 2,
        kNodeCapsuleMaxCornerRadius * viewport.scale,
      );
      final capsuleRRect = RRect.fromRectAndRadius(
        cardRect,
        Radius.circular(capRadius),
      );
      expect(
        capsuleRRect.contains(toggleRect.bottomRight),
        isTrue,
        reason:
            '收起备注按钮右下角 ${toggleRect.bottomRight} 必须严格落在胶囊底色 $capsuleRRect 内',
      );
    },
  );

  testWidgets(
    '实心椭圆节点展开长备注时，收起备注按钮带高对比度不透明底托',
    (tester) async {
      final aether = AppTheme.aetherData(
        brightness: Brightness.light,
        seedColor: AppTheme.defaultSeed,
      );
      final node = MindNode(
        id: 'n_ellipse',
        title: '椭圆主题',
        note: '第一行备注\n第二行备注\n第三行备注',
        isNoteExpanded: true,
        style: const NodeStyle(
          shape: NodeShape.ellipse,
          fillMode: NodeFillMode.solid,
          fillColorHex: '#334155',
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.enhanceMaterialTheme(aether.toThemeData()),
          home: AetherTheme(
            data: aether,
            child: AetherOverlayHost(
              child: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 280,
                    height: 220,
                    child: NodeCard(
                      node: node,
                      depth: 0,
                      accentColor: const Color(0xFF334155),
                      canvasStyle: const CanvasStyle(),
                      progress: TaskProgress.empty,
                      hiddenDescendantCount: 0,
                      isSelected: false,
                      isEditing: false,
                      isDimmed: false,
                      isBeingDragged: false,
                      onTap: () {},
                      onDoubleTap: () {},
                      onToggleDone: () {},
                      onToggleCollapse: () {},
                      onToggleNoteExpanded: () {},
                      onCommitEdit: (_) {},
                      onCancelEdit: () {},
                      onContextAction: (_) {},
                      onOpenContextMenu: (_) {},
                      onDragStart: (_) {},
                      onDragUpdate: (_) {},
                      onDragEnd: () {},
                      onDragCancel: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final toggleFinder = find.byKey(const ValueKey('node_note_toggle_n_ellipse'));
      expect(toggleFinder, findsOneWidget);
      final containerFinder = find.descendant(
        of: toggleFinder,
        matching: find.byType(AnimatedContainer),
      );
      expect(containerFinder, findsOneWidget);
      final box = tester.widget<AnimatedContainer>(containerFinder);
      final deco = box.decoration! as BoxDecoration;
      final bg = deco.color!;
      expect(bg.a, greaterThanOrEqualTo(0.85));
      final blendedBg = Color.alphaBlend(bg, Colors.white);
      final icon = tester.widget<AetherIcon>(
        find.descendant(
          of: toggleFinder,
          matching: find.byType(AetherIcon),
        ).first,
      );
      final contrast = AetherColorMath.contrastRatio(icon.color!, blendedBg);
      expect(contrast, greaterThanOrEqualTo(4.5));
    },
  );

  void expectRectInsideEllipse(Rect outer, Rect inner, String label) {
    final rx = outer.width / 2;
    final ry = outer.height / 2;
    final cx = outer.center.dx;
    final cy = outer.center.dy;
    final corners = <Offset>[
      inner.topLeft,
      inner.topRight,
      inner.bottomLeft,
      inner.bottomRight,
    ];
    for (final p in corners) {
      final nx = (p.dx - cx) / rx;
      final ny = (p.dy - cy) / ry;
      final v = nx * nx + ny * ny;
      expect(
        v,
        lessThanOrEqualTo(1.0),
        reason: '$label 角点 $p 超出椭圆边界 $outer（归一化值=$v）',
      );
    }
  }

  void expectRectInsideDiamond(Rect outer, Rect inner, String label) {
    final rx = outer.width / 2;
    final ry = outer.height / 2;
    final cx = outer.center.dx;
    final cy = outer.center.dy;
    final corners = <Offset>[
      inner.topLeft,
      inner.topRight,
      inner.bottomLeft,
      inner.bottomRight,
    ];
    for (final p in corners) {
      final nx = ((p.dx - cx) / rx).abs();
      final ny = ((p.dy - cy) / ry).abs();
      final v = nx + ny;
      expect(
        v,
        lessThanOrEqualTo(1.0),
        reason: '$label 角点 $p 超出菱形边界 $outer（归一化值=$v）',
      );
    }
  }

  Widget wrapCardForMeasure(
    AetherThemeData aether,
    MindNode node,
    Size size,
    TaskProgress progress,
  ) {
    return MaterialApp(
      theme: AppTheme.enhanceMaterialTheme(aether.toThemeData()),
      home: AetherTheme(
        data: aether,
        child: AetherOverlayHost(
          child: Scaffold(
            body: Center(
              child: SizedBox(
                width: size.width,
                height: size.height,
                child: NodeCard(
                  node: node,
                  depth: 0,
                  accentColor: const Color(0xFF334155),
                  canvasStyle: const CanvasStyle(),
                  progress: progress,
                  hiddenDescendantCount: 0,
                  isSelected: false,
                  isEditing: false,
                  isDimmed: false,
                  isBeingDragged: false,
                  onTap: () {},
                  onDoubleTap: () {},
                  onToggleDone: () {},
                  onToggleCollapse: () {},
                  onToggleNoteExpanded: () {},
                  onCommitEdit: (_) {},
                  onCancelEdit: () {},
                  onContextAction: (_) {},
                  onOpenContextMenu: (_) {},
                  onDragStart: (_) {},
                  onDragUpdate: (_) {},
                  onDragEnd: () {},
                  onDragCancel: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Size layoutNodeCardSize(MindNode node) {
    final project = MindMapProject(
      id: 'proj_shape_test',
      name: '形状包含测试',
      rootNodeId: node.id,
      nodes: <String, MindNode>{node.id: node},
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    final result = const TreeLayoutEngine().compute(project);
    return result.nodeRects[node.id]!.size;
  }

  test('NodeShapeGeometry 往返换算与内接边界一致', () {
    for (final shape in <NodeShape>[
      NodeShape.ellipse,
      NodeShape.diamond,
      NodeShape.hexagon,
      NodeShape.parallelogram,
      NodeShape.capsule,
      NodeShape.roundedRect,
    ]) {
      const innerW = 240.0;
      const innerH = 160.0;
      final outer = NodeShapeGeometry.expandSize(
        shape,
        innerWidth: innerW,
        innerHeight: innerH,
      );
      final backInnerW =
          NodeShapeGeometry.availableInnerWidth(shape, outer.width);
      expect(
        backInnerW,
        greaterThanOrEqualTo(innerW - 0.001),
        reason: '$shape availableInnerWidth 应能容纳 expandSize 前的内宽',
      );
      final insets = NodeShapeGeometry.perSideInsets(
        shape,
        width: outer.width,
        height: outer.height,
      );
      final contentRect = Rect.fromLTRB(
        insets.horizontal,
        insets.vertical,
        outer.width - insets.horizontal,
        outer.height - insets.vertical,
      );
      final outerRect = Offset.zero & outer;
      if (shape == NodeShape.ellipse) {
        expectRectInsideEllipse(outerRect, contentRect, '$shape 内接框');
      } else if (shape == NodeShape.diamond) {
        expectRectInsideDiamond(outerRect, contentRect, '$shape 内接框');
      } else if (shape == NodeShape.hexagon) {
        final bevel = math.min(14.0, outer.width * 0.16);
        expect(contentRect.left, greaterThanOrEqualTo(bevel));
        expect(contentRect.right, lessThanOrEqualTo(outer.width - bevel));
      } else if (shape == NodeShape.parallelogram) {
        final skew = math.min(13.0, outer.width * 0.14);
        expect(contentRect.left, greaterThanOrEqualTo(skew));
        expect(contentRect.right, lessThanOrEqualTo(outer.width - skew));
      }
    }
  });

  testWidgets('椭圆节点自适应宽度展开长备注后，标题/备注/收起按钮严格位于椭圆内', (tester) async {
    final aether = AppTheme.aetherData(
      brightness: Brightness.light,
      seedColor: AppTheme.defaultSeed,
    );
    final noteLines = List<String>.generate(
      14,
      (i) => '- [DeepSeek Harness] 椭圆内备注行 ${i + 1}：确保四角不越界且可读清晰。',
    ).join('\n');
    final node = MindNode(
      id: 'n_ellipse_auto',
      title: '几何画布思维导图',
      note: noteLines,
      isTask: true,
      isDone: true,
      isNoteExpanded: true,
      style: const NodeStyle(
        shape: NodeShape.ellipse,
        fillMode: NodeFillMode.solid,
        fillColorHex: '#475569',
      ),
    );
    final size = layoutNodeCardSize(node);

    await tester.pumpWidget(
      wrapCardForMeasure(
        aether,
        node,
        size,
        const TaskProgress(done: 1, total: 1),
      ),
    );
    await tester.pumpAndSettle();

    final cardRect = tester.getRect(find.byType(NodeCard));
    final titleFinder = find.byType(MarkdownNodeContent).first;
    final noteFinder = find.byKey(const ValueKey('node_inline_note_n_ellipse_auto'));
    final toggleFinder = find.byKey(const ValueKey('node_note_toggle_n_ellipse_auto'));

    expectRectInsideEllipse(cardRect, tester.getRect(titleFinder), '椭圆标题');
    expectRectInsideEllipse(cardRect, tester.getRect(noteFinder), '椭圆备注框');
    expectRectInsideEllipse(cardRect, tester.getRect(toggleFinder), '椭圆收起按钮');
  });

  testWidgets('椭圆节点固定宽度展开长备注后，保持外宽且内容严格位于椭圆内', (tester) async {
    final aether = AppTheme.aetherData(
      brightness: Brightness.light,
      seedColor: AppTheme.defaultSeed,
    );
    final node = MindNode(
      id: 'n_ellipse_fixed',
      title: '固定宽度椭圆',
      note: '第一行说明文字用于换行\n第二行说明文字用于换行\n第三行说明文字用于验证底部边界',
      isTask: true,
      isDone: true,
      isNoteExpanded: true,
      style: const NodeStyle(
        shape: NodeShape.ellipse,
        fillMode: NodeFillMode.solid,
        fillColorHex: '#334155',
        fixedWidth: 280.0,
      ),
    );
    final size = layoutNodeCardSize(node);
    expect(size.width, closeTo(280.0, 0.01));

    await tester.pumpWidget(
      wrapCardForMeasure(
        aether,
        node,
        size,
        const TaskProgress(done: 1, total: 1),
      ),
    );
    await tester.pumpAndSettle();

    final cardRect = tester.getRect(find.byType(NodeCard));
    final titleFinder = find.byType(MarkdownNodeContent).first;
    final noteFinder = find.byKey(const ValueKey('node_inline_note_n_ellipse_fixed'));
    final toggleFinder = find.byKey(const ValueKey('node_note_toggle_n_ellipse_fixed'));

    expectRectInsideEllipse(cardRect, tester.getRect(titleFinder), '固定宽椭圆标题');
    expectRectInsideEllipse(cardRect, tester.getRect(noteFinder), '固定宽椭圆备注框');
    expectRectInsideEllipse(cardRect, tester.getRect(toggleFinder), '固定宽椭圆收起按钮');
  });

  testWidgets('菱形节点展开长备注后，标题/备注/收起按钮严格位于菱形内', (tester) async {
    final aether = AppTheme.aetherData(
      brightness: Brightness.light,
      seedColor: AppTheme.defaultSeed,
    );
    final node = MindNode(
      id: 'n_diamond_auto',
      title: '决策条件节点',
      note: '分支判断 1：验证菱形斜边内接安全框\n分支判断 2：验证页脚按钮不越界',
      isTask: true,
      isDone: false,
      isNoteExpanded: true,
      style: const NodeStyle(
        shape: NodeShape.diamond,
        fillMode: NodeFillMode.solid,
        fillColorHex: '#0F766E',
      ),
    );
    final size = layoutNodeCardSize(node);

    await tester.pumpWidget(
      wrapCardForMeasure(
        aether,
        node,
        size,
        const TaskProgress(done: 0, total: 1),
      ),
    );
    await tester.pumpAndSettle();

    final cardRect = tester.getRect(find.byType(NodeCard));
    final titleFinder = find.byType(MarkdownNodeContent).first;
    final noteFinder = find.byKey(const ValueKey('node_inline_note_n_diamond_auto'));
    final toggleFinder = find.byKey(const ValueKey('node_note_toggle_n_diamond_auto'));

    expectRectInsideDiamond(cardRect, tester.getRect(titleFinder), '菱形标题');
    expectRectInsideDiamond(cardRect, tester.getRect(noteFinder), '菱形备注框');
    expectRectInsideDiamond(cardRect, tester.getRect(toggleFinder), '菱形收起按钮');
  });

  testWidgets('椭圆异形备注框在弧形侧翼滚动滚轮仍滚动备注且不缩放画布，且尺寸更紧凑', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final ctrl = MindMapController(
      storage: _MemStorage(),
      persistAppearance: false,
      enableLocalBridge: false,
    );
    addTearDown(ctrl.dispose);
    await ctrl.initialize();

    final rootId = ctrl.activeProject!.rootNodeId;
    final noteLines = List<String>.generate(
      18,
      (i) => '- 异形椭圆备注条目 ${i + 1}：验证左右弧形侧翼滚轮吸收与紧凑尺寸。',
    ).join('\n');
    ctrl.updateNodeDetails(nodeId: rootId, note: noteLines, dueDate: null);
    ctrl.toggleNodeNoteExpanded(rootId, expanded: true);
    ctrl.updateNodeStyle(
      rootId,
      (s) => s.copyWith(
        shape: NodeShape.ellipse,
        fillMode: NodeFillMode.solid,
        fillColorHex: '#475569',
      ),
    );

    final viewport = CanvasViewportController();
    addTearDown(viewport.dispose);
    final aether = AppTheme.aetherData(
      brightness: Brightness.light,
      seedColor: AppTheme.defaultSeed,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.enhanceMaterialTheme(aether.toThemeData()),
        home: AetherTheme(
          data: aether,
          child: AetherOverlayHost(
            child: Scaffold(
              body: ListenableBuilder(
                listenable: ctrl,
                builder: (_, _) => MindMapCanvas(
                  controller: ctrl,
                  viewportController: viewport,
                  onEditNote: (_) {},
                  onEditStyle: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final cardFinder = find.byWidgetPredicate(
      (w) => w is NodeCard && w.node.id == rootId,
    );
    final noteFinder = find.byKey(ValueKey('node_inline_note_$rootId'));
    final toggleFinder = find.byKey(ValueKey('node_note_toggle_$rootId'));
    final titleFinder = find.descendant(
      of: cardFinder,
      matching: find.byType(MarkdownNodeContent),
    ).first;

    final cardRect = tester.getRect(cardFinder);
    final noteRect = tester.getRect(noteFinder);
    expectRectInsideEllipse(cardRect, tester.getRect(titleFinder), '异形椭圆标题');
    expectRectInsideEllipse(cardRect, noteRect, '异形椭圆备注框');
    expectRectInsideEllipse(cardRect, tester.getRect(toggleFinder), '异形椭圆收起按钮');

    // 三段式紧凑外框应明显小于旧版等比 0.70 放大方案（旧版长备注高达 ~460px）
    final oldOuterMinH = noteRect.height / NodeShapeGeometry.ellipseInnerHeightRatio;
    expect(cardRect.height / viewport.scale, lessThan(oldOuterMinH + 10.0));

    // 在备注矩形左侧弧形侧翼（椭圆内部、备注矩形外部）滚动滚轮：滚动备注且不缩放画布
    final scrollableFinder = find.descendant(
      of: noteFinder,
      matching: find.byType(Scrollable),
    );
    final scrollableState = tester.state<ScrollableState>(scrollableFinder);
    expect(scrollableState.position.maxScrollExtent, greaterThan(0));

    final initialScale = viewport.scale;
    final wingPos = Offset(
      math.max(cardRect.left + 12.0 * viewport.scale, noteRect.left - 8.0 * viewport.scale),
      cardRect.center.dy,
    );
    expect(wingPos.dx, lessThan(noteRect.left));
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: wingPos,
        scrollDelta: const Offset(0, 140),
      ),
    );
    await tester.pumpAndSettle();

    expect(scrollableState.position.pixels, greaterThan(0));
    expect(viewport.scale, closeTo(initialScale, 0.0001));
  });
}
