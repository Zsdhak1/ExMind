import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/canvas/annotations_painter.dart';
import 'package:exmind/canvas/mind_map_canvas.dart';
import 'package:exmind/canvas/node_card.dart';
import 'package:exmind/canvas/tree_layout_engine.dart';
import 'package:exmind/main.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/node_chat.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/storage/storage_repository.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:flutter/services.dart';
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

MindNode _fixedNode(
  String id,
  String title, {
  String? parentId,
  List<String> childrenIds = const <String>[],
  double width = 140,
  Offset? freePosition,
  HarnessBinding? harness,
}) {
  return MindNode(
    id: id,
    parentId: parentId,
    title: title,
    childrenIds: childrenIds,
    freePosition: freePosition,
    harness: harness,
    style: NodeStyle(fixedWidth: width),
  );
}

void main() {
  const engine = TreeLayoutEngine();

  group('TreeLayoutEngine 注解与徽标边界预留', () {
    test('常规与紧凑布局下，相邻同级外框及 33px 上探标题胶囊与上方节点零重叠', () {
      for (final compact in <bool>[false, true]) {
        for (final structure in <MapStructure>[
          MapStructure.logicRight,
          MapStructure.logicLeft,
          MapStructure.mindMap,
          MapStructure.brace,
          MapStructure.orgChart,
        ]) {
          final base = MindMapProject.createStarter();
          final project = base.copyWith(
            canvasStyle: CanvasStyle(
              structure: structure,
              compactLayout: compact,
            ),
            boundaries: <MindBoundary>[
              MindBoundary(
                id: 'b_stage1',
                nodeIds: const <String>['stage_1'],
                title: '分组一',
              ),
              MindBoundary(
                id: 'b_stage2',
                nodeIds: const <String>['stage_2'],
                title: '分组二',
              ),
            ],
          );

          final layout = engine.compute(project);
          final boundaries = MindAnnotationsResolver.resolveBoundaries(
            project,
            layout,
            const Color(0xFF2563EB),
          );
          expect(boundaries.length, 2);

          for (final b in boundaries) {
            final pillRect = Rect.fromLTWH(
              b.rect.left + 10,
              b.rect.top - 11,
              120,
              20,
            );
            // 收集外框内所有可见节点 ID
            final insideIds = <String>{};
            void collect(String id) {
              if (!insideIds.add(id)) return;
              final n = project.nodes[id];
              if (n == null || n.isCollapsed) return;
              for (final cid in n.childrenIds) {
                collect(cid);
              }
            }

            for (final id in b.boundary.nodeIds) {
              collect(id);
            }

            for (final entry in layout.nodeRects.entries) {
              if (insideIds.contains(entry.key)) continue;
              expect(
                b.rect.overlaps(entry.value),
                isFalse,
                reason:
                    'compact=$compact structure=$structure 外框 ${b.boundary.id} (${b.rect}) 与外部节点 ${entry.key} (${entry.value}) 重叠',
              );
              expect(
                pillRect.overlaps(entry.value),
                isFalse,
                reason:
                    'compact=$compact structure=$structure 外框胶囊 ${b.boundary.id} ($pillRect) 与外部节点 ${entry.key} (${entry.value}) 重叠',
              );
            }
          }
        }
      }
    });

    test('组织结构图下概要卡片与相邻同级子树水平零重叠', () {
      final project = MindMapProject(
        id: 'org_summary',
        name: 'org_summary',
        rootNodeId: 'root',
        canvasStyle: const CanvasStyle(
          structure: MapStructure.orgChart,
          compactLayout: true,
        ),
        nodes: <String, MindNode>{
          'root': _fixedNode(
            'root',
            '根节点',
            childrenIds: const <String>['c1', 'c2', 'c3'],
          ),
          'c1': _fixedNode('c1', '左分支', parentId: 'root'),
          'c2': _fixedNode('c2', '中分支', parentId: 'root'),
          'c3': _fixedNode('c3', '右分支', parentId: 'root'),
        },
        summaries: <MindSummary>[
          MindSummary(
            id: 's_mid',
            parentId: 'root',
            childIds: const <String>['c2'],
            title: '中分支概要总结',
          ),
        ],
      );

      final layout = engine.compute(project);
      final summaries = MindAnnotationsResolver.resolveSummaries(
        project,
        layout,
        const Color(0xFF2563EB),
      );
      expect(summaries.length, 1);
      final s = summaries.first;
      final summaryCardRect = s.isLeftSide
          ? Rect.fromLTWH(s.tipPoint.dx - 8 - 168, s.tipPoint.dy - 17, 168, 36)
          : Rect.fromLTWH(s.tipPoint.dx + 8, s.tipPoint.dy - 17, 168, 36);

      for (final otherId in const <String>['c1', 'c3']) {
        expect(
          summaryCardRect.overlaps(layout.nodeRects[otherId]!),
          isFalse,
          reason:
              '概要卡片 ($summaryCardRect) 不应与相邻组织结构图节点 $otherId (${layout.nodeRects[otherId]}) 重叠',
        );
      }
    });

    test('紧凑模式 (vGap=10) 下带待审阅 AI 右上角徽标的节点预留 10px 顶部间距', () {
      final project = MindMapProject(
        id: 'compact_badge',
        name: 'compact_badge',
        rootNodeId: 'root',
        canvasStyle: const CanvasStyle(
          structure: MapStructure.logicRight,
          compactLayout: true,
        ),
        nodes: <String, MindNode>{
          'root': _fixedNode(
            'root',
            '根',
            childrenIds: const <String>['n1', 'n2'],
          ),
          'n1': _fixedNode('n1', '上方节点', parentId: 'root'),
          'n2': _fixedNode('n2', 'AI 待审阅节点', parentId: 'root'),
        },
      );

      final plainLayout = engine.compute(project);
      final pendingLayout = engine.compute(
        project,
        pendingAiNodeIds: const <String>{'n2'},
      );

      final plainGap = plainLayout.nodeRects['n2']!.top -
          plainLayout.nodeRects['n1']!.bottom;
      final pendingGap = pendingLayout.nodeRects['n2']!.top -
          pendingLayout.nodeRects['n1']!.bottom;

      expect(plainGap, closeTo(10.0, 0.01));
      expect(pendingGap, greaterThanOrEqualTo(20.0 - 0.01));
    });
  });

  group('画布注解锚定、徽标防重叠、折叠按钮对齐与行内编辑缩放钳位', () {
    testWidgets('外框胶囊限宽 <=220px 且增删外框实时失效布局缓存避免与上方节点重叠', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(ExMindApp(storage: _MemStorage()));
      await tester.pumpAndSettle();

      final canvas = tester.widget<MindMapCanvas>(find.byType(MindMapCanvas));
      final ctrl = canvas.controller;
      ctrl.updateCanvasStyle(
        (cs) => cs.copyWith(
          structure: MapStructure.logicRight,
          compactLayout: true,
        ),
      );
      canvas.viewportController.resetZoom();
      await tester.pumpAndSettle();

      final stage1Finder = find.byKey(const ValueKey('node_stage_1'));
      final stage2Finder = find.byKey(const ValueKey('node_stage_2'));
      final stage2TopBefore = tester.getRect(stage2Finder).top;

      final bndId = ctrl.addBoundaryForNodes(
        const <String>['stage_2'],
        title: '超长外框分组标题测试文本用于验证最大宽度限制与单行省略号截断效果不超出二百二十像素上限',
      )!;
      await tester.pumpAndSettle();

      final stage1Rect = tester.getRect(stage1Finder);
      final stage2RectAfter = tester.getRect(stage2Finder);
      final pillFinder = find.byKey(ValueKey('boundary_pill_$bndId'));
      expect(pillFinder, findsOneWidget);
      final pillRect = tester.getRect(pillFinder);

      // 布局缓存已因 project.boundaries 变更而失效，stage_2 位置更新
      expect(stage2RectAfter.top, greaterThan(stage2TopBefore));
      // 胶囊宽度在 1.0x 下严格受 220px 约束
      expect(pillRect.width, lessThanOrEqualTo(220.5));
      // 胶囊与上方分支节点零重叠
      expect(pillRect.overlaps(stage1Rect), isFalse);

      // 删除外框后缓存再次失效并还原位置
      ctrl.deleteBoundary(bndId);
      await tester.pumpAndSettle();
      expect(tester.getRect(stage2Finder).top, closeTo(stage2TopBefore, 0.5));
    });

    testWidgets('左侧概要卡片在短/长标题 (72px–168px) 下均以右缘紧贴 tipPoint - 8px 且零重叠', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(ExMindApp(storage: _MemStorage()));
      await tester.pumpAndSettle();

      final canvas = tester.widget<MindMapCanvas>(find.byType(MindMapCanvas));
      final ctrl = canvas.controller;
      ctrl.updateCanvasStyle(
        (cs) => cs.copyWith(structure: MapStructure.logicLeft),
      );
      canvas.viewportController.resetZoom();
      await tester.pumpAndSettle();

      final shortSumId = ctrl.addSummaryForNodes(
        const <String>['s1_t1', 's1_t2'],
        title: '短',
      )!;
      final longSumId = ctrl.addSummaryForNodes(
        const <String>['s2_t1', 's2_t2'],
        title: '这是一段较长的左侧分支概要说明文字测试自动右缘锚定',
      )!;
      await tester.pumpAndSettle();

      final shortCard = tester.getRect(find.byKey(ValueKey('summary_card_$shortSumId')));
      final longCard = tester.getRect(find.byKey(ValueKey('summary_card_$longSumId')));
      final s1t1Rect = tester.getRect(find.byKey(const ValueKey('node_s1_t1')));
      final s1t2Rect = tester.getRect(find.byKey(const ValueKey('node_s1_t2')));
      final s2t1Rect = tester.getRect(find.byKey(const ValueKey('node_s2_t1')));
      final s2t2Rect = tester.getRect(find.byKey(const ValueKey('node_s2_t2')));

      final s1Left = s1t1Rect.left < s1t2Rect.left ? s1t1Rect.left : s1t2Rect.left;
      final s2Left = s2t1Rect.left < s2t2Rect.left ? s2t1Rect.left : s2t2Rect.left;
      // 左侧花括号 tipPoint 在 combined.left - 34，卡片右缘应在 tipPoint - 8 = combined.left - 42
      expect(shortCard.width, inInclusiveRange(71.5, 168.5));
      expect(longCard.width, inInclusiveRange(71.5, 168.5));
      expect(longCard.width, greaterThan(shortCard.width + 20.0));
      expect(shortCard.right, closeTo(s1Left - 42.0, 1.5));
      expect(longCard.right, closeTo(s2Left - 42.0, 1.5));
      expect(shortCard.overlaps(s1t1Rect), isFalse);
      expect(shortCard.overlaps(s1t2Rect), isFalse);
      expect(longCard.overlaps(s2t1Rect), isFalse);
      expect(longCard.overlaps(s2t2Rect), isFalse);
    });

    testWidgets('同时具备 isPendingAi 与 isFreePositioned 的节点并排渲染双徽标且零重叠、可点击', (
      tester,
    ) async {
      var toggled = false;
      final node = _fixedNode(
        'ai_free',
        'AI 自由节点',
        parentId: 'root',
        freePosition: const Offset(200, 80),
      );

      final aether = AppTheme.aetherData(brightness: Brightness.light);
      final material = AppTheme.enhanceMaterialTheme(aether.toThemeData());

      await tester.pumpWidget(
        MaterialApp(
          theme: material,
          home: AetherTheme(
            data: aether,
            child: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 180,
                  height: 52,
                  child: NodeCard(
                    node: node,
                    depth: 1,
                    accentColor: const Color(0xFF2563EB),
                    canvasStyle: const CanvasStyle(),
                    progress: TaskProgress.empty,
                    hiddenDescendantCount: 0,
                    isSelected: false,
                    isEditing: false,
                    isDimmed: false,
                    isBeingDragged: false,
                    isPendingAi: true,
                    isPendingAiKept: true,
                    onTogglePendingAiKeep: () => toggled = true,
                    onTap: () {},
                    onDoubleTap: () {},
                    onToggleDone: () {},
                    onToggleCollapse: () {},
                    onCommitEdit: (_) {},
                    onCancelEdit: () {},
                    onContextAction: (_) {},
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
      await tester.pumpAndSettle();

      final pinFinder = find.byKey(const ValueKey('free_pin_badge_ai_free'));
      final aiFinder = find.byKey(const ValueKey('pending_ai_toggle_ai_free'));
      expect(pinFinder, findsOneWidget);
      expect(aiFinder, findsOneWidget);

      final pinRect = tester.getRect(pinFinder);
      final aiRect = tester.getRect(aiFinder);
      expect(pinRect.overlaps(aiRect), isFalse);
      expect(pinRect.right, lessThanOrEqualTo(aiRect.left));

      await tester.tap(aiFinder);
      await tester.pumpAndSettle();
      expect(toggled, isTrue);
    });

    testWidgets('带 Harness 胶囊的节点折叠按钮垂直对齐到 cardCenterY 而非整框中心', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(ExMindApp(storage: _MemStorage()));
      await tester.pumpAndSettle();

      final canvas = tester.widget<MindMapCanvas>(find.byType(MindMapCanvas));
      final ctrl = canvas.controller;
      ctrl.updateCanvasStyle(
        (cs) => cs.copyWith(structure: MapStructure.logicRight),
      );
      ctrl.bindHarnessSession(
        nodeId: 'stage_1',
        harnessName: 'codex',
        sessionId: 'sess_align_test',
        sessionTitle: '对齐测试',
        status: 'running',
      );
      canvas.viewportController.resetZoom();
      await tester.pumpAndSettle();

      final nodeRect = tester.getRect(find.byKey(const ValueKey('node_stage_1')));
      final collapseRect =
          tester.getRect(find.byKey(const ValueKey('collapse_btn_stage_1')));

      final expectedCardCenterY =
          (nodeRect.top + (nodeRect.bottom - TreeLayoutEngine.harnessCapsuleReserve)) *
              0.5;
      final fullRectCenterY = nodeRect.center.dy;

      expect(collapseRect.center.dy, closeTo(expectedCardCenterY, 1.0));
      expect((collapseRect.center.dy - fullRectCenterY).abs(), greaterThan(10.0));
    });

    testWidgets('0.25x 缩放行内编辑正文等效字号 >=11.4px，2.5x 缩放高度受 45% 视口限制且提示条不遮挡胶囊', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(ExMindApp(storage: _MemStorage()));
      await tester.pumpAndSettle();

      final canvas = tester.widget<MindMapCanvas>(find.byType(MindMapCanvas));
      final ctrl = canvas.controller;
      final vp = canvas.viewportController;

      // 1. 缩放到 0.25x 极小倍率并进入行内编辑
      for (var i = 0; i < 20 && vp.scale > 0.26; i++) {
        vp.zoomOut();
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(vp.scale, closeTo(0.25, 0.02));

      ctrl.startEditing('stage_1');
      await tester.pumpAndSettle();

      final overlayFinder =
          find.byKey(const ValueKey('inline_editor_overlay_layer'));
      expect(overlayFinder, findsOneWidget);
      final textFieldFinder = find.descendant(
        of: overlayFinder,
        matching: find.byType(TextField),
      );
      expect(textFieldFinder, findsOneWidget);

      final textFieldWidget = tester.widget<TextField>(textFieldFinder);
      final baseFontSize = textFieldWidget.style?.fontSize ?? 13.5;
      final renderBox = tester.renderObject<RenderBox>(textFieldFinder);
      final topLeft = renderBox.localToGlobal(Offset.zero);
      final bottomLeft = renderBox.localToGlobal(Offset(0, renderBox.size.height));
      final effectiveScale = (bottomLeft.dy - topLeft.dy) / renderBox.size.height;

      expect(effectiveScale, closeTo(0.85, 0.01));
      expect(baseFontSize * effectiveScale, greaterThanOrEqualTo(11.4));

      // 验证 Esc 快捷键在覆盖层中正常退出编辑
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(ctrl.isEditing, isFalse);

      // 2. 给 stage_1 绑定 Harness 胶囊并写入多行长文本，缩放到 2.5x 进入行内编辑
      final longMultiline = List<String>.generate(22, (i) => '第 ${i + 1} 行编辑测试内容').join('\n');
      ctrl.renameNode('stage_1', longMultiline);
      ctrl.bindHarnessSession(
        nodeId: 'stage_1',
        harnessName: 'codex',
        sessionId: 'sess_edit_test',
        sessionTitle: '编辑测试',
        status: 'running',
      );
      for (var i = 0; i < 30 && vp.scale < 2.49; i++) {
        vp.zoomIn();
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(vp.scale, closeTo(2.5, 0.05));

      ctrl.startEditing('stage_1');
      await tester.pumpAndSettle();

      final editingCardFinder = find.descendant(
        of: overlayFinder,
        matching: find.byType(NodeCard),
      );
      final hintFinder = find.byKey(const ValueKey('inline_edit_hint'));
      expect(editingCardFinder, findsOneWidget);
      expect(hintFinder, findsOneWidget);

      final editingCardRect = tester.getRect(editingCardFinder);
      final hintRect = tester.getRect(hintFinder);

      // 编辑器整体屏幕高度不超过视口高度的 45% (900 * 0.45 = 405)
      expect(editingCardRect.height, lessThanOrEqualTo(900.0 * 0.45));
      // 快捷键提示条严格位于编辑器（含下方 Harness 胶囊）底部之下，零重叠
      expect(hintRect.top, greaterThanOrEqualTo(editingCardRect.bottom));
      expect(hintRect.overlaps(editingCardRect), isFalse);
    });
  });
}
