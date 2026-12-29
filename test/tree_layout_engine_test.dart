import 'dart:ui';

import 'package:exmind/canvas/tree_layout_engine.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:flutter_test/flutter_test.dart';

void _expectNoOverlaps(LayoutResult layout) {
  final entries = layout.nodeRects.entries.toList();
  for (var i = 0; i < entries.length; i++) {
    for (var j = i + 1; j < entries.length; j++) {
      expect(
        entries[i].value.overlaps(entries[j].value),
        false,
        reason: '${entries[i].key} (${entries[i].value}) 与 '
            '${entries[j].key} (${entries[j].value}) 不应重叠',
      );
    }
  }
}

void main() {
  const engine = TreeLayoutEngine();

  test('自动树排生成的可见节点矩形两两不重叠', () {
    final project = MindMapProject.createStarter();
    final layout = engine.compute(project);

    expect(layout.nodeRects.length, project.nodes.length);
    _expectNoOverlaps(layout);
  });

  test('折叠节点会隐藏其子孙并减少连线数量', () {
    final base = MindMapProject.createStarter();
    final nodes = Map.of(base.nodes);
    nodes['stage_1'] = nodes['stage_1']!.copyWith(isCollapsed: true);
    final collapsed = base.copyWith(nodes: nodes);

    final layout = engine.compute(collapsed);
    expect(layout.nodeRects.containsKey('stage_1'), true);
    expect(layout.nodeRects.containsKey('s1_t1'), false);
    expect(
      layout.edges.any((edge) => edge.parentId == 'stage_1'),
      false,
    );
  });

  test('自由定位节点在自动排版与自由拖动工具模式下都严格保持相对于父节点的坐标', () {
    final base = MindMapProject.createStarter();
    final nodes = Map.of(base.nodes);
    const relativePos = Offset(480, -180);
    nodes['stage_2'] = nodes['stage_2']!.copyWith(freePosition: relativePos);

    final autoModeLayout = engine.compute(
      base.copyWith(layoutMode: LayoutMode.auto, nodes: nodes),
    );
    final freeModeLayout = engine.compute(
      base.copyWith(layoutMode: LayoutMode.free, nodes: nodes),
    );

    final expectedAutoWorld =
        autoModeLayout.nodeRects['root']!.topLeft + relativePos;
    final expectedFreeWorld =
        freeModeLayout.nodeRects['root']!.topLeft + relativePos;
    expect(autoModeLayout.nodeRects['stage_2']!.topLeft, expectedAutoWorld);
    expect(freeModeLayout.nodeRects['stage_2']!.topLeft, expectedFreeWorld);
    _expectNoOverlaps(autoModeLayout);
    _expectNoOverlaps(freeModeLayout);
  });

  test('自由节点压在自动节点上时，自动节点整棵子树主动避让且零重叠', () {
    final base = MindMapProject.createStarter();
    final initial = engine.compute(base);
    final rootTopLeft = initial.nodeRects['root']!.topLeft;
    final s2Relative = initial.nodeRects['stage_2']!.topLeft - rootTopLeft;

    // 将 stage_3 钉在 stage_2 原来相对于 root 的位置
    final nodes = Map.of(base.nodes);
    nodes['stage_3'] = nodes['stage_3']!.copyWith(freePosition: s2Relative);
    final result = engine.compute(
      base.copyWith(layoutMode: LayoutMode.auto, nodes: nodes),
    );

    expect(
      result.nodeRects['stage_3']!.topLeft,
      result.nodeRects['root']!.topLeft + s2Relative,
    );
    _expectNoOverlaps(result);
  });

  test('拖动包含多层子级和自由子节点的父节点时，所有后代严格跟随父节点不散架', () {
    final base = MindMapProject.createStarter();
    final nodes = Map.of(base.nodes);

    // 给 stage_1 下的 s1_t1 添加 3 个孙子节点，并把 s1_t4 设为自由定位子节点
    nodes['s1_t1'] = nodes['s1_t1']!.copyWith(
      childrenIds: const ['gc_1', 'gc_2', 'gc_3'],
    );
    nodes['gc_1'] = MindNode(id: 'gc_1', parentId: 's1_t1', title: '孙节点 1');
    nodes['gc_2'] = MindNode(id: 'gc_2', parentId: 's1_t1', title: '孙节点 2');
    nodes['gc_3'] = MindNode(id: 'gc_3', parentId: 's1_t1', title: '孙节点 3');
    nodes['s1_t4'] = nodes['s1_t4']!.copyWith(
      freePosition: const Offset(280, 140),
    );

    final projectBefore = base.copyWith(nodes: nodes);
    final before = engine.compute(projectBefore);

    // 记录拖动前每个后代相对于其直接父节点的偏移
    Offset rel(LayoutResult l, String childId, String parentId) =>
        l.nodeRects[childId]!.topLeft - l.nodeRects[parentId]!.topLeft;

    final beforeOffsets = <String, Offset>{
      's1_t1': rel(before, 's1_t1', 'stage_1'),
      's1_t2': rel(before, 's1_t2', 'stage_1'),
      's1_t3': rel(before, 's1_t3', 'stage_1'),
      's1_t4': rel(before, 's1_t4', 'stage_1'),
      'gc_1': rel(before, 'gc_1', 's1_t1'),
      'gc_2': rel(before, 'gc_2', 's1_t1'),
      'gc_3': rel(before, 'gc_3', 's1_t1'),
      's2_t1': rel(before, 's2_t1', 'stage_2'),
      's2_t2': rel(before, 's2_t2', 'stage_2'),
      's2_t3': rel(before, 's2_t3', 'stage_2'),
    };

    // 将整个 stage_1 直接拖到 stage_2 的位置（制造强烈碰撞）
    final rootTopLeft = before.nodeRects['root']!.topLeft;
    final dragTargetRel = before.nodeRects['stage_2']!.topLeft - rootTopLeft;
    nodes['stage_1'] = nodes['stage_1']!.copyWith(freePosition: dragTargetRel);

    final after = engine.compute(
      base.copyWith(layoutMode: LayoutMode.free, nodes: nodes),
    );

    // 确认父节点停在拖放目标位置
    expect(
      after.nodeRects['stage_1']!.topLeft,
      after.nodeRects['root']!.topLeft + dragTargetRel,
    );

    void expectOffsetClose(Offset actual, Offset expected) {
      expect(actual.dx, closeTo(expected.dx, 0.01));
      expect(actual.dy, closeTo(expected.dy, 0.01));
    }

    // 确认 stage_1 的所有子/孙节点以及被避让的 stage_2 子节点相对偏移丝毫不变
    expectOffsetClose(rel(after, 's1_t1', 'stage_1'), beforeOffsets['s1_t1']!);
    expectOffsetClose(rel(after, 's1_t2', 'stage_1'), beforeOffsets['s1_t2']!);
    expectOffsetClose(rel(after, 's1_t3', 'stage_1'), beforeOffsets['s1_t3']!);
    expectOffsetClose(rel(after, 's1_t4', 'stage_1'), beforeOffsets['s1_t4']!);
    expectOffsetClose(rel(after, 'gc_1', 's1_t1'), beforeOffsets['gc_1']!);
    expectOffsetClose(rel(after, 'gc_2', 's1_t1'), beforeOffsets['gc_2']!);
    expectOffsetClose(rel(after, 'gc_3', 's1_t1'), beforeOffsets['gc_3']!);
    expectOffsetClose(rel(after, 's2_t1', 'stage_2'), beforeOffsets['s2_t1']!);
    expectOffsetClose(rel(after, 's2_t2', 'stage_2'), beforeOffsets['s2_t2']!);
    expectOffsetClose(rel(after, 's2_t3', 'stage_2'), beforeOffsets['s2_t3']!);

    _expectNoOverlaps(after);
  });

  test('新生成的自动子节点落点撞上自由节点时会自动避让', () {
    final base = MindMapProject.createStarter();
    final nodesWithNew = Map.of(base.nodes);
    final root = nodesWithNew['root']!;
    nodesWithNew['new_auto'] = MindNode(
      id: 'new_auto',
      parentId: 'root',
      title: '新生成主题',
    );
    nodesWithNew['root'] = root.copyWith(
      childrenIds: [...root.childrenIds, 'new_auto'],
    );
    final preview = engine.compute(base.copyWith(nodes: nodesWithNew));
    final stage3TopLeft = preview.nodeRects['stage_3']!.topLeft;
    final spawnSpotRel =
        preview.nodeRects['new_auto']!.topLeft - stage3TopLeft;

    // 把 stage_3 下的自由节点摆在新节点的默认生成位置上
    nodesWithNew['s3_t3'] = nodesWithNew['s3_t3']!.copyWith(
      freePosition: spawnSpotRel,
    );
    final finalLayout = engine.compute(base.copyWith(nodes: nodesWithNew));

    expect(
      finalLayout.nodeRects['s3_t3']!.topLeft,
      finalLayout.nodeRects['stage_3']!.topLeft + spawnSpotRel,
    );
    _expectNoOverlaps(finalLayout);
  });

  test('自由拖动子节点撞到同级时，父节点位置保持纹丝不动', () {
    final base = MindMapProject.createStarter();
    final before = engine.compute(base);
    final parentBefore = before.nodeRects['stage_1']!.topLeft;
    final siblingRel =
        before.nodeRects['s1_t3']!.topLeft - parentBefore;

    final nodes = Map.of(base.nodes);
    nodes['s1_t2'] = nodes['s1_t2']!.copyWith(freePosition: siblingRel);
    final after = engine.compute(
      base.copyWith(layoutMode: LayoutMode.free, nodes: nodes),
    );

    expect(after.nodeRects['stage_1']!.topLeft, parentBefore);
    expect(after.nodeRects['s1_t2']!.topLeft, parentBefore + siblingRel);
    _expectNoOverlaps(after);
  });

  test('自动节点被两个自由节点上下夹死时仍能整体避让且零重叠', () {
    final base = MindMapProject.createStarter();
    final initial = engine.compute(base);
    final s1Rect = initial.nodeRects['stage_1']!;
    final s3TopLeft = initial.nodeRects['stage_3']!.topLeft;

    final nodes = Map.of(base.nodes);
    final rel1 = Offset(s1Rect.left, s1Rect.top - 48) - s3TopLeft;
    final rel2 = Offset(s1Rect.left, s1Rect.bottom + 4) - s3TopLeft;
    nodes['s3_t1'] = nodes['s3_t1']!.copyWith(freePosition: rel1);
    nodes['s3_t2'] = nodes['s3_t2']!.copyWith(freePosition: rel2);

    final result = engine.compute(base.copyWith(nodes: nodes));
    expect(
      result.nodeRects['s3_t1']!.topLeft,
      result.nodeRects['stage_3']!.topLeft + rel1,
    );
    expect(
      result.nodeRects['s3_t2']!.topLeft,
      result.nodeRects['stage_3']!.topLeft + rel2,
    );
    _expectNoOverlaps(result);
  });

  test('五种导图结构均零重叠，且各自展开方向与括号组符合预期', () {
    final base = MindMapProject.createStarter();

    for (final structure in MapStructure.values) {
      final layout = engine.compute(
        base.copyWith(canvasStyle: CanvasStyle(structure: structure)),
      );
      _expectNoOverlaps(layout);
      final rootRect = layout.nodeRects['root']!;

      switch (structure) {
        case MapStructure.mindMap:
          final hasRight = layout.nodeRects['stage_1']!.left > rootRect.right;
          final hasLeft = layout.nodeRects['stage_3']!.right < rootRect.left;
          expect(hasRight, true, reason: '双向导图右侧应有主分支');
          expect(hasLeft, true, reason: '双向导图左侧应有主分支');
        case MapStructure.logicRight:
          expect(layout.nodeRects['stage_1']!.left, greaterThan(rootRect.right));
        case MapStructure.logicLeft:
          expect(layout.nodeRects['stage_1']!.right, lessThan(rootRect.left));
        case MapStructure.brace:
          expect(layout.braceGroups, isNotEmpty);
        case MapStructure.orgChart:
          expect(layout.nodeRects['stage_1']!.top, greaterThan(rootRect.bottom));
      }
    }
  });

  test('紧凑布局包围盒更小，统一同级宽度使同级卡片等宽', () {
    final base = MindMapProject.createStarter();
    final normal = engine.compute(base);
    final compact = engine.compute(
      base.copyWith(canvasStyle: const CanvasStyle(compactLayout: true)),
    );
    expect(compact.bounds.width, lessThan(normal.bounds.width));
    expect(compact.bounds.height, lessThan(normal.bounds.height));

    final uniform = engine.compute(
      base.copyWith(canvasStyle: const CanvasStyle(uniformSiblingWidth: true)),
    );
    _expectNoOverlaps(uniform);
    expect(
      uniform.nodeRects['s1_t1']!.width,
      uniform.nodeRects['s1_t2']!.width,
    );
    expect(
      uniform.nodeRects['s1_t2']!.width,
      uniform.nodeRects['s1_t3']!.width,
    );
  });

  test('父节点拖动到主节点左侧或右侧时，子孙节点与连线自动镜像到对应外侧展开且零重叠', () {
    final base = MindMapProject.createStarter();
    final nodes = Map.of(base.nodes);
    // 给 stage_1 下的 s1_t1 增加孙子节点，验证多层子孙一并镜像
    nodes['s1_t1'] = nodes['s1_t1']!.copyWith(childrenIds: const ['gc_left']);
    nodes['gc_left'] = MindNode(
      id: 'gc_left',
      parentId: 's1_t1',
      title: '孙子节点',
    );

    // 1. 将原本在主节点右侧的 stage_1 拖到主节点左侧
    nodes['stage_1'] = nodes['stage_1']!.copyWith(
      freePosition: const Offset(-380, -140),
    );
    final movedLeft = engine.compute(
      base.copyWith(layoutMode: LayoutMode.free, nodes: nodes),
    );
    final stage1LeftRect = movedLeft.nodeRects['stage_1']!;
    final s1t1LeftRect = movedLeft.nodeRects['s1_t1']!;
    final gcLeftRect = movedLeft.nodeRects['gc_left']!;
    expect(movedLeft.branchSides['stage_1'], -1);
    expect(s1t1LeftRect.right, lessThan(stage1LeftRect.left));
    expect(gcLeftRect.right, lessThan(s1t1LeftRect.left));
    expect(
      movedLeft.edges.firstWhere((e) => e.childId == 's1_t1').isLeftward,
      true,
    );
    expect(
      movedLeft.edges.firstWhere((e) => e.childId == 'gc_left').isLeftward,
      true,
    );
    _expectNoOverlaps(movedLeft);

    // 2. 将原本在主节点左侧的 stage_3 拖到主节点右侧
    final nodesRight = Map.of(base.nodes);
    nodesRight['stage_3'] = nodesRight['stage_3']!.copyWith(
      freePosition: const Offset(420, 180),
    );
    final movedRight = engine.compute(
      base.copyWith(layoutMode: LayoutMode.free, nodes: nodesRight),
    );
    final stage3RightRect = movedRight.nodeRects['stage_3']!;
    final s3t1RightRect = movedRight.nodeRects['s3_t1']!;
    expect(movedRight.branchSides['stage_3'], 1);
    expect(s3t1RightRect.left, greaterThan(stage3RightRect.right));
    expect(
      movedRight.edges.firstWhere((e) => e.childId == 's3_t1').isLeftward,
      false,
    );
    _expectNoOverlaps(movedRight);

    // 3. 向右逻辑图结构下将父节点拖到主节点左侧，子节点同样自动适配向左展开
    final logicMovedLeft = engine.compute(
      base.copyWith(
        layoutMode: LayoutMode.free,
        canvasStyle: const CanvasStyle(structure: MapStructure.logicRight),
        nodes: nodes,
      ),
    );
    expect(
      logicMovedLeft.nodeRects['s1_t1']!.right,
      lessThan(logicMovedLeft.nodeRects['stage_1']!.left),
    );
    expect(
      logicMovedLeft.edges.firstWhere((e) => e.childId == 's1_t1').isLeftward,
      true,
    );
    _expectNoOverlaps(logicMovedLeft);
  });

  test('存在环引用 (A -> B -> A) 与重复 childrenIds 时布局稳定无死循环、无 NaN 且无重复连线', () {
    final cyclicProject = MindMapProject(
      id: 'proj_cyclic',
      name: '环引用测试',
      rootNodeId: 'A',
      nodes: <String, MindNode>{
        'A': MindNode(
          id: 'A',
          parentId: null,
          title: '节点 A',
          childrenIds: const <String>['B', 'B', 'missing'],
        ),
        'B': MindNode(
          id: 'B',
          parentId: 'A',
          title: '节点 B',
          childrenIds: const <String>['A', 'C', 'C'],
        ),
        'C': MindNode(
          id: 'C',
          parentId: 'B',
          title: '节点 C',
          childrenIds: const <String>['B', 'A'],
        ),
      },
    );

    final layout = engine.compute(cyclicProject);
    expect(layout.nodeRects.keys.toSet(), <String>{'A', 'B', 'C'});
    for (final rect in layout.nodeRects.values) {
      expect(rect.left.isFinite, isTrue);
      expect(rect.top.isFinite, isTrue);
      expect(rect.width.isFinite, isTrue);
      expect(rect.height.isFinite, isTrue);
    }
    expect(layout.edges.length, 2);
    expect(
      layout.edges.map((e) => '${e.parentId}->${e.childId}').toSet(),
      <String>{'A->B', 'B->C'},
    );
    _expectNoOverlaps(layout);
  });

  test('固定宽度合成用例在五种结构与复杂碰撞下与朴素参考求解器坐标严格一致', () {
    MindNode fixedNode(
      String id,
      String? parentId, {
      List<String> childrenIds = const <String>[],
      Offset? freePosition,
      int? branchSide,
      double width = 160.0,
    }) {
      return MindNode(
        id: id,
        parentId: parentId,
        title: id,
        childrenIds: childrenIds,
        freePosition: freePosition,
        branchSide: branchSide,
        style: NodeStyle(fixedWidth: width),
      );
    }

    // 朴素 O(S^2) 参考求解器（与优化前算法语义完全一致），用于无脆弱快照的等价性对拍。
    Map<String, Rect> computeReferenceRects(MindMapProject project) {
      const freePadX = 18.0;
      const freePadY = 14.0;
      const autoPadX = 14.0;
      const autoPadY = 14.0;
      const maxIters = 28;
      const escapeIter = 14;

      final cs = project.canvasStyle;
      final structure = cs.structure;
      final isOrgChart = structure == MapStructure.orgChart;
      final hGap = structure == MapStructure.brace
          ? (cs.compactLayout ? 44.0 : 62.0)
          : (cs.compactLayout ? 48.0 : engine.horizontalGap);
      final vGap = cs.compactLayout ? 10.0 : engine.verticalGap;
      final orgVGap = cs.compactLayout ? 44.0 : 62.0;
      final orgHGap = cs.compactLayout ? 14.0 : 24.0;
      final supportsMirrorSide = structure == MapStructure.mindMap ||
          structure == MapStructure.logicRight ||
          structure == MapStructure.logicLeft;

      final progressMap = project.computeAllTaskProgress();
      final sizes = <String, Size>{};
      final branchSide = <String, int>{};

      void measure(String id, int depth) {
        final node = project.nodes[id]!;
        sizes[id] = engine.computeNodeSize(
          node,
          progressMap[id] ?? TaskProgress.empty,
          isRoot: depth == 0,
          canvasStyle: cs,
        );
        for (final cid in node.childrenIds) {
          measure(cid, depth + 1);
        }
      }

      measure(project.rootNodeId, 0);

      void assignSides(String id, int depth, int side) {
        branchSide[id] = side;
        final children = project.nodes[id]!.childrenIds;
        if (children.isEmpty) return;
        final parentW = sizes[id]!.width;
        if (depth == 0) {
          final autoUnassigned = children.where((cid) {
            final n = project.nodes[cid]!;
            return !n.isFreePositioned && n.branchSide == null;
          }).toList();
          var explicitRight = 0;
          var explicitLeft = 0;
          for (final cid in children) {
            final n = project.nodes[cid]!;
            if (n.isFreePositioned || n.branchSide == null) continue;
            if (n.branchSide! < 0) {
              explicitLeft++;
            } else {
              explicitRight++;
            }
          }
          final totalAuto = autoUnassigned.length + explicitRight + explicitLeft;
          final desiredRight = (totalAuto + 1) ~/ 2;
          final remainingRight =
              desiredRight > explicitRight ? desiredRight - explicitRight : 0;
          final rightAutoSet = autoUnassigned.take(remainingRight).toSet();

          for (final cid in children) {
            final child = project.nodes[cid]!;
            final int nextSide;
            if (isOrgChart) {
              nextSide = 0;
            } else if (supportsMirrorSide &&
                child.isFreePositioned &&
                !child.isFloating) {
              final childCenterX =
                  child.freePosition!.dx + sizes[cid]!.width * 0.5;
              nextSide = childCenterX < parentW * 0.5 ? -1 : 1;
            } else if (child.isFloating) {
              nextSide = structure == MapStructure.logicLeft ? -1 : 1;
            } else if (supportsMirrorSide && child.branchSide != null) {
              nextSide = child.branchSide! < 0 ? -1 : 1;
            } else if (structure == MapStructure.mindMap) {
              nextSide = rightAutoSet.contains(cid) ? 1 : -1;
            } else if (structure == MapStructure.logicLeft) {
              nextSide = -1;
            } else {
              nextSide = 1;
            }
            assignSides(cid, depth + 1, nextSide);
          }
        } else {
          final inherited = switch (structure) {
            MapStructure.orgChart => 0,
            MapStructure.brace => 1,
            _ => side == 0 ? 1 : side,
          };
          for (final cid in children) {
            final child = project.nodes[cid]!;
            final int nextSide;
            if (supportsMirrorSide &&
                child.isFreePositioned &&
                !child.isFloating) {
              final childCenterX =
                  child.freePosition!.dx + sizes[cid]!.width * 0.5;
              nextSide = childCenterX < parentW * 0.5 ? -1 : 1;
            } else {
              nextSide = inherited;
            }
            assignSides(cid, depth + 1, nextSide);
          }
        }
      }

      assignSides(
        project.rootNodeId,
        0,
        isOrgChart ? 0 : (structure == MapStructure.logicLeft ? -1 : 1),
      );

      ({
        Map<String, Rect> allRects,
        Rect autoBounds,
        Rect allBounds,
        List<Rect> freeRects,
      }) layoutNaive(String id) {
        final node = project.nodes[id]!;
        final size = sizes[id]!;
        final ownRect = Rect.fromLTWH(0, 0, size.width, size.height);
        if (node.childrenIds.isEmpty) {
          return (
            allRects: <String, Rect>{id: ownRect},
            autoBounds: ownRect,
            allBounds: ownRect,
            freeRects: node.isFreePositioned ? <Rect>[ownRect] : const <Rect>[],
          );
        }

        final childLayouts = <String,
            ({
              Map<String, Rect> allRects,
              Rect autoBounds,
              Rect allBounds,
              List<Rect> freeRects,
            })>{};
        final freeChildren = <String>[];
        final autoChildren = <String>[];
        for (final cid in node.childrenIds) {
          childLayouts[cid] = layoutNaive(cid);
          if (project.nodes[cid]!.isFreePositioned) {
            freeChildren.add(cid);
          } else {
            autoChildren.add(cid);
          }
        }

        final directFreeObs = <Rect>[];
        for (final fid in freeChildren) {
          final fp = project.nodes[fid]!.freePosition!;
          for (final r in childLayouts[fid]!.allRects.values) {
            directFreeObs.add(r.shift(fp));
          }
        }

        final autoAnchor = <String, Offset>{};
        var baseAutoBounds = ownRect;

        void resolveNaive(
          List<String> group, {
          required bool verticalStack,
          required int side,
        }) {
          final basePrimary = <String, double>{
            for (final cid in group)
              cid: verticalStack ? autoAnchor[cid]!.dy : autoAnchor[cid]!.dx,
          };
          final dodgeDir = <String, int>{};

          List<Rect> rectsOf(String cid) => childLayouts[cid]!
              .allRects
              .values
              .map((r) => r.shift(autoAnchor[cid]!))
              .toList();
          Rect boundsOf(String cid) =>
              childLayouts[cid]!.allBounds.shift(autoAnchor[cid]!);
          List<Rect> freeObsOf(String cid) => childLayouts[cid]!
              .freeRects
              .map((r) => r.shift(autoAnchor[cid]!))
              .toList();

          for (var iter = 0; iter < maxIters; iter++) {
            var anyMoved = false;

            for (final autoId in group) {
              final obstacles = <Rect>[
                ...directFreeObs,
                for (final other in group)
                  if (other != autoId) ...freeObsOf(other),
              ];
              if (obstacles.isEmpty) continue;
              final rects = rectsOf(autoId);
              final bounds = boundsOf(autoId);

              for (final rawObs in obstacles) {
                final obs = Rect.fromLTRB(
                  rawObs.left - freePadX,
                  rawObs.top - freePadY,
                  rawObs.right + freePadX,
                  rawObs.bottom + freePadY,
                );
                if (!rects.any((r) => r.overlaps(obs))) continue;

                if (iter >= escapeIter) {
                  var maxEscape = 0.0;
                  for (final r in rects) {
                    if (!r.overlaps(obs)) continue;
                    final esc = verticalStack
                        ? (side < 0
                            ? (r.right - obs.left + 2.0)
                            : (obs.right - r.left + 2.0))
                        : (obs.bottom - r.top + 2.0);
                    if (esc > maxEscape) maxEscape = esc;
                  }
                  if (maxEscape > 0.1) {
                    autoAnchor[autoId] = autoAnchor[autoId]! +
                        (verticalStack
                            ? Offset(side < 0 ? -maxEscape : maxEscape, 0)
                            : Offset(0, maxEscape));
                    dodgeDir[autoId] = 0;
                    anyMoved = true;
                  }
                  break;
                }

                var dir = dodgeDir[autoId] ?? 0;
                if (dir == 0) {
                  dir = verticalStack
                      ? (bounds.center.dy < obs.center.dy ? -1 : 1)
                      : (bounds.center.dx < obs.center.dx ? -1 : 1);
                }
                var extremeShift = 0.0;
                for (final r in rects) {
                  if (!r.overlaps(obs)) continue;
                  final shift = verticalStack
                      ? (dir < 0 ? (obs.top - r.bottom) : (obs.bottom - r.top))
                      : (dir < 0 ? (obs.left - r.right) : (obs.right - r.left));
                  if (dir < 0 ? shift < extremeShift : shift > extremeShift) {
                    extremeShift = shift;
                  }
                }
                if (extremeShift.abs() > 0.1) {
                  autoAnchor[autoId] = autoAnchor[autoId]! +
                      (verticalStack
                          ? Offset(0, extremeShift)
                          : Offset(extremeShift, 0));
                  dodgeDir[autoId] = dir;
                  anyMoved = true;
                  break;
                }
              }
            }

            for (var i = 0; i < group.length; i++) {
              for (var j = i + 1; j < group.length; j++) {
                final idA = group[i];
                final idB = group[j];
                final ba = boundsOf(idA);
                final bb = boundsOf(idB);
                if (!(ba.left < bb.right + autoPadX &&
                    bb.left < ba.right + autoPadX &&
                    ba.top < bb.bottom + autoPadY &&
                    bb.top < ba.bottom + autoPadY)) {
                  continue;
                }

                String firstId;
                String secondId;
                final centerDiff = verticalStack
                    ? (ba.center.dy - bb.center.dy)
                    : (ba.center.dx - bb.center.dx);
                if (centerDiff.abs() > 0.1) {
                  firstId = centerDiff < 0 ? idA : idB;
                  secondId = centerDiff < 0 ? idB : idA;
                } else {
                  final baseDiff = basePrimary[idA]! - basePrimary[idB]!;
                  if (baseDiff.abs() > 0.1) {
                    firstId = baseDiff < 0 ? idA : idB;
                    secondId = baseDiff < 0 ? idB : idA;
                  } else {
                    firstId = idA;
                    secondId = idB;
                  }
                }

                var needed = 0.0;
                for (final rf in rectsOf(firstId)) {
                  for (final rs in rectsOf(secondId)) {
                    if (rf.left < rs.right + autoPadX &&
                        rs.left < rf.right + autoPadX &&
                        rf.top < rs.bottom + autoPadY &&
                        rs.top < rf.bottom + autoPadY) {
                      final sep = verticalStack
                          ? (rf.bottom + autoPadY) - rs.top
                          : (rf.right + autoPadX) - rs.left;
                      if (sep > needed) needed = sep;
                    }
                  }
                }
                if (needed <= 0.5) continue;

                Offset delta(double amount) =>
                    verticalStack ? Offset(0, amount) : Offset(amount, 0);
                final firstHasFree = childLayouts[firstId]!.freeRects.isNotEmpty;
                final secondHasFree =
                    childLayouts[secondId]!.freeRects.isNotEmpty;

                if (firstHasFree && !secondHasFree) {
                  autoAnchor[secondId] = autoAnchor[secondId]! + delta(needed);
                  dodgeDir[secondId] = 1;
                } else if (secondHasFree && !firstHasFree) {
                  autoAnchor[firstId] = autoAnchor[firstId]! + delta(-needed);
                  dodgeDir[firstId] = -1;
                } else if (dodgeDir[firstId] == 1 && dodgeDir[secondId] != -1) {
                  autoAnchor[secondId] = autoAnchor[secondId]! + delta(needed);
                  dodgeDir[secondId] = 1;
                } else if (dodgeDir[secondId] == -1 && dodgeDir[firstId] != 1) {
                  autoAnchor[firstId] = autoAnchor[firstId]! + delta(-needed);
                  dodgeDir[firstId] = -1;
                } else {
                  autoAnchor[firstId] =
                      autoAnchor[firstId]! + delta(-needed / 2);
                  autoAnchor[secondId] =
                      autoAnchor[secondId]! + delta(needed / 2);
                }
                anyMoved = true;
              }
            }

            if (!anyMoved) break;
          }
        }

        void stackHorizontal(List<String> group, {required int side}) {
          if (group.isEmpty) return;
          var totalH = 0.0;
          for (var i = 0; i < group.length; i++) {
            totalH += childLayouts[group[i]]!.autoBounds.height;
            if (i < group.length - 1) totalH += vGap;
          }
          var cursorY = size.height / 2 - totalH / 2;
          for (final cid in group) {
            final cab = childLayouts[cid]!.autoBounds;
            final x = side >= 0
                ? size.width + hGap - cab.left
                : -hGap - cab.right;
            final anchor = Offset(x, cursorY - cab.top);
            autoAnchor[cid] = anchor;
            baseAutoBounds = baseAutoBounds.expandToInclude(cab.shift(anchor));
            cursorY += cab.height + vGap;
          }
          if (directFreeObs.isNotEmpty ||
              group.any((cid) => childLayouts[cid]!.freeRects.isNotEmpty)) {
            resolveNaive(group, verticalStack: true, side: side);
          }
        }

        void stackOrg(List<String> group) {
          if (group.isEmpty) return;
          var totalW = 0.0;
          for (var i = 0; i < group.length; i++) {
            totalW += childLayouts[group[i]]!.autoBounds.width;
            if (i < group.length - 1) totalW += orgHGap;
          }
          var cursorX = size.width / 2 - totalW / 2;
          final childY = size.height + orgVGap;
          for (final cid in group) {
            final cab = childLayouts[cid]!.autoBounds;
            final anchor = Offset(cursorX - cab.left, childY - cab.top);
            autoAnchor[cid] = anchor;
            baseAutoBounds = baseAutoBounds.expandToInclude(cab.shift(anchor));
            cursorX += cab.width + orgHGap;
          }
          if (directFreeObs.isNotEmpty ||
              group.any((cid) => childLayouts[cid]!.freeRects.isNotEmpty)) {
            resolveNaive(group, verticalStack: false, side: 0);
          }
        }

        if (autoChildren.isNotEmpty) {
          if (isOrgChart) {
            stackOrg(autoChildren);
          } else if (id == project.rootNodeId && supportsMirrorSide) {
            stackHorizontal(
              autoChildren.where((cid) => (branchSide[cid] ?? 1) >= 0).toList(),
              side: 1,
            );
            stackHorizontal(
              autoChildren.where((cid) => (branchSide[cid] ?? 1) < 0).toList(),
              side: -1,
            );
          } else {
            stackHorizontal(
              autoChildren,
              side: (branchSide[id] ?? 1) < 0 ? -1 : 1,
            );
          }
        }

        final allRects = <String, Rect>{id: ownRect};
        var allBounds = ownRect;
        final freeRects = <Rect>[...directFreeObs];

        for (final fid in freeChildren) {
          final fp = project.nodes[fid]!.freePosition!;
          for (final entry in childLayouts[fid]!.allRects.entries) {
            final shifted = entry.value.shift(fp);
            allRects[entry.key] = shifted;
            allBounds = allBounds.expandToInclude(shifted);
          }
        }
        for (final aid in autoChildren) {
          final anchor = autoAnchor[aid]!;
          for (final entry in childLayouts[aid]!.allRects.entries) {
            final shifted = entry.value.shift(anchor);
            allRects[entry.key] = shifted;
            allBounds = allBounds.expandToInclude(shifted);
          }
          for (final fr in childLayouts[aid]!.freeRects) {
            freeRects.add(fr.shift(anchor));
          }
        }

        return (
          allRects: allRects,
          autoBounds: baseAutoBounds,
          allBounds: allBounds,
          freeRects: node.isFreePositioned ? allRects.values.toList() : freeRects,
        );
      }

      final rootLayout = layoutNaive(project.rootNodeId);
      final rootNode = project.nodes[project.rootNodeId]!;
      final rootSize = sizes[project.rootNodeId]!;
      final rootOffset = rootNode.isFreePositioned
          ? rootNode.freePosition!
          : (isOrgChart
              ? Offset(-rootSize.width / 2, 0)
              : Offset(0, -rootSize.height / 2));
      return <String, Rect>{
        for (final entry in rootLayout.allRects.entries)
          entry.key: entry.value.shift(rootOffset),
      };
    }

    void expectMatchesReference(MindMapProject project, String label) {
      final actual = engine.compute(project);
      final expected = computeReferenceRects(project);
      _expectNoOverlaps(actual);
      expect(actual.nodeRects.length, expected.length, reason: label);
      for (final entry in expected.entries) {
        final got = actual.nodeRects[entry.key];
        expect(got, isNotNull, reason: '$label 缺少节点 ${entry.key}');
        expect(got!.left, closeTo(entry.value.left, 1e-9),
            reason: '$label ${entry.key}.left');
        expect(got.top, closeTo(entry.value.top, 1e-9),
            reason: '$label ${entry.key}.top');
        expect(got.right, closeTo(entry.value.right, 1e-9),
            reason: '$label ${entry.key}.right');
        expect(got.bottom, closeTo(entry.value.bottom, 1e-9),
            reason: '$label ${entry.key}.bottom');
      }
    }

    // 1. logicRight 多层子孙 + 自由障碍
    expectMatchesReference(
      MindMapProject(
        id: 'syn_right',
        name: 'syn_right',
        rootNodeId: 'root',
        canvasStyle: const CanvasStyle(structure: MapStructure.logicRight),
        nodes: <String, MindNode>{
          'root': fixedNode(
            'root',
            null,
            width: 200,
            childrenIds: const ['b1', 'b2', 'b3', 'free_obs'],
          ),
          'b1': fixedNode('b1', 'root', childrenIds: const ['b1_1', 'b1_2']),
          'b1_1': fixedNode('b1_1', 'b1', childrenIds: const ['gc_1', 'gc_2']),
          'gc_1': fixedNode('gc_1', 'b1_1'),
          'gc_2': fixedNode('gc_2', 'b1_1'),
          'b1_2': fixedNode('b1_2', 'b1', freePosition: const Offset(210, 40)),
          'b2': fixedNode('b2', 'root', childrenIds: const ['b2_1', 'b2_2']),
          'b2_1': fixedNode('b2_1', 'b2'),
          'b2_2': fixedNode('b2_2', 'b2'),
          'b3': fixedNode('b3', 'root', childrenIds: const ['b3_1']),
          'b3_1': fixedNode('b3_1', 'b3'),
          'free_obs': fixedNode(
            'free_obs',
            'root',
            freePosition: const Offset(276, -20),
          ),
        },
      ),
      'logicRight',
    );

    // 2. logicLeft (side == -1) 障碍避让 + 迭代 14 逃逸
    expectMatchesReference(
      MindMapProject(
        id: 'syn_left_escape',
        name: 'syn_left_escape',
        rootNodeId: 'root',
        canvasStyle: const CanvasStyle(structure: MapStructure.logicLeft),
        nodes: <String, MindNode>{
          'root': fixedNode(
            'root',
            null,
            width: 200,
            childrenIds: const ['l1', 'l2', 'obs_top', 'obs_bot'],
          ),
          'l1': fixedNode('l1', 'root', childrenIds: const ['l1_1', 'l1_2']),
          'l1_1': fixedNode('l1_1', 'l1'),
          'l1_2': fixedNode('l1_2', 'l1'),
          'l2': fixedNode('l2', 'root', childrenIds: const ['l2_1']),
          'l2_1': fixedNode('l2_1', 'l2'),
          // 上下夹死 l1，触发迭代 14 向左逃逸
          'obs_top': fixedNode(
            'obs_top',
            'root',
            freePosition: const Offset(-236, -110),
          ),
          'obs_bot': fixedNode(
            'obs_bot',
            'root',
            freePosition: const Offset(-236, -24),
          ),
        },
      ),
      'logicLeft escape',
    );

    // 3. orgChart 跨层级自由障碍
    expectMatchesReference(
      MindMapProject(
        id: 'syn_org',
        name: 'syn_org',
        rootNodeId: 'root',
        canvasStyle: const CanvasStyle(structure: MapStructure.orgChart),
        nodes: <String, MindNode>{
          'root': fixedNode(
            'root',
            null,
            width: 200,
            childrenIds: const ['o1', 'o2', 'o3', 'o_free'],
          ),
          'o1': fixedNode('o1', 'root', childrenIds: const ['o1_1', 'o1_2']),
          'o1_1': fixedNode('o1_1', 'o1'),
          'o1_2': fixedNode('o1_2', 'o1', freePosition: const Offset(-20, 95)),
          'o2': fixedNode('o2', 'root', childrenIds: const ['o2_1', 'o2_2']),
          'o2_1': fixedNode('o2_1', 'o2'),
          'o2_2': fixedNode('o2_2', 'o2'),
          'o3': fixedNode('o3', 'root', childrenIds: const ['o3_1']),
          'o3_1': fixedNode('o3_1', 'o3'),
          'o_free': fixedNode(
            'o_free',
            'root',
            freePosition: const Offset(30, 114),
          ),
        },
      ),
      'orgChart',
    );

    // 4. brace 结构含直接与嵌套自由障碍
    expectMatchesReference(
      MindMapProject(
        id: 'syn_brace',
        name: 'syn_brace',
        rootNodeId: 'root',
        canvasStyle: const CanvasStyle(structure: MapStructure.brace),
        nodes: <String, MindNode>{
          'root': fixedNode(
            'root',
            null,
            width: 190,
            childrenIds: const ['br1', 'br2', 'br3', 'br_free'],
          ),
          'br1': fixedNode('br1', 'root', childrenIds: const ['br1_1', 'br1_2']),
          'br1_1': fixedNode('br1_1', 'br1'),
          'br1_2': fixedNode('br1_2', 'br1', freePosition: const Offset(200, 35)),
          'br2': fixedNode('br2', 'root', childrenIds: const ['br2_1']),
          'br2_1': fixedNode('br2_1', 'br2'),
          'br3': fixedNode('br3', 'root'),
          'br_free': fixedNode(
            'br_free',
            'root',
            freePosition: const Offset(252, -10),
          ),
        },
      ),
      'brace',
    );

    // 5. 单组 k = 8 自动子节点触发 Step B 级联避让
    {
      final nodes = <String, MindNode>{};
      final rootChildren = <String>[];
      for (var i = 0; i < 8; i++) {
        final bid = 'k_$i';
        rootChildren.add(bid);
        final c1 = '${bid}_c1';
        final c2 = '${bid}_c2';
        nodes[bid] = fixedNode(bid, 'root', childrenIds: [c1, c2]);
        nodes[c1] = fixedNode(c1, bid);
        // k_5 含自由子障碍，迫使上方兄弟在 Step B 中反向避让并级联
        nodes[c2] = fixedNode(
          c2,
          bid,
          freePosition: i == 5 ? const Offset(210, -90) : null,
        );
      }
      rootChildren.add('k_free');
      nodes['k_free'] = fixedNode(
        'k_free',
        'root',
        freePosition: const Offset(276, -60),
      );
      nodes['root'] = fixedNode(
        'root',
        null,
        width: 200,
        childrenIds: rootChildren,
      );
      expectMatchesReference(
        MindMapProject(
          id: 'syn_k8',
          name: 'syn_k8',
          rootNodeId: 'root',
          canvasStyle: const CanvasStyle(structure: MapStructure.logicRight),
          nodes: nodes,
        ),
        'k=8 cascade',
      );
    }
  });

  test('side == -1（logicLeft 与 mindMap 左侧分支）障碍避让与迭代 14 向左逃逸保持零重叠', () {
    MindNode box(
      String id,
      String? parentId, {
      List<String> childrenIds = const <String>[],
      Offset? freePosition,
      int? branchSide,
    }) {
      return MindNode(
        id: id,
        parentId: parentId,
        title: id,
        childrenIds: childrenIds,
        freePosition: freePosition,
        branchSide: branchSide,
        style: const NodeStyle(fixedWidth: 160),
      );
    }

    // 1. logicLeft：用上下含自由障碍的兄弟（l0、l2）夹住 l1，再在 l1 处放直接自由障碍，
    //    迫使垂直避让在 Step A/B 间拉锯并在迭代 14 触发 side == -1 向左逃逸。
    final baseNodes = <String, MindNode>{
      'root': box('root', null, childrenIds: const ['l0', 'l1', 'l2']),
      'l0': box('l0', 'root', childrenIds: const ['l0_free']),
      'l0_free': box('l0_free', 'l0', freePosition: const Offset(-260, -24)),
      'l1': box('l1', 'root', childrenIds: const ['l1_1']),
      'l1_1': box('l1_1', 'l1'),
      'l2': box('l2', 'root', childrenIds: const ['l2_free']),
      'l2_free': box('l2_free', 'l2', freePosition: const Offset(-260, 24)),
    };
    final baseProject = MindMapProject(
      id: 'left_escape',
      name: 'left_escape',
      rootNodeId: 'root',
      canvasStyle: const CanvasStyle(structure: MapStructure.logicLeft),
      nodes: baseNodes,
    );
    final initial = engine.compute(baseProject);
    final rootTL = initial.nodeRects['root']!.topLeft;
    final l1Rect = initial.nodeRects['l1']!;

    final midObsRel = l1Rect.topLeft - rootTL;
    final trappedNodes = Map<String, MindNode>.of(baseNodes);
    trappedNodes['obs_mid'] = box('obs_mid', 'root', freePosition: midObsRel);
    trappedNodes['root'] = trappedNodes['root']!.copyWith(
      childrenIds: const ['l0', 'l1', 'l2', 'obs_mid'],
    );

    final escaped = engine.compute(baseProject.copyWith(nodes: trappedNodes));
    _expectNoOverlaps(escaped);
    expect(escaped.nodeRects['obs_mid']!.topLeft,
        escaped.nodeRects['root']!.topLeft + midObsRel);
    // side == -1 时迭代 14 逃逸方向应继续向左推进
    expect(escaped.nodeRects['l1']!.left, lessThan(l1Rect.left));
    expect(escaped.nodeRects['l1_1']!.right,
        lessThan(escaped.nodeRects['l1']!.left));

    // 2. mindMap 左侧分支障碍避让与迭代 14 向左逃逸，不影响右侧分支方向
    final mmBase = MindMapProject(
      id: 'mm_left_escape',
      name: 'mm_left_escape',
      rootNodeId: 'root',
      canvasStyle: const CanvasStyle(structure: MapStructure.mindMap),
      nodes: <String, MindNode>{
        'root': box('root', null, childrenIds: const ['r1', 'l0', 'l1', 'l2']),
        'r1': box('r1', 'root', branchSide: 1),
        'l0': box('l0', 'root', branchSide: -1, childrenIds: const ['l0_free']),
        'l0_free': box('l0_free', 'l0', freePosition: const Offset(-260, -24)),
        'l1': box('l1', 'root', branchSide: -1, childrenIds: const ['l1_c']),
        'l1_c': box('l1_c', 'l1'),
        'l2': box('l2', 'root', branchSide: -1, childrenIds: const ['l2_free']),
        'l2_free': box('l2_free', 'l2', freePosition: const Offset(-260, 24)),
      },
    );
    final mmInit = engine.compute(mmBase);
    final mmRootTL = mmInit.nodeRects['root']!.topLeft;
    final mmL1 = mmInit.nodeRects['l1']!;
    final mmNodes = Map<String, MindNode>.of(mmBase.nodes);
    final mmObsRel = mmL1.topLeft - mmRootTL;
    mmNodes['obs_mid'] = box('obs_mid', 'root', freePosition: mmObsRel);
    mmNodes['root'] = mmNodes['root']!.copyWith(
      childrenIds: const ['r1', 'l0', 'l1', 'l2', 'obs_mid'],
    );
    final mmEscaped = engine.compute(mmBase.copyWith(nodes: mmNodes));
    _expectNoOverlaps(mmEscaped);
    expect(mmEscaped.branchSides['l1'], -1);
    expect(mmEscaped.nodeRects['l1']!.left, lessThan(mmL1.left));
    expect(mmEscaped.nodeRects['r1']!.left,
        greaterThan(mmEscaped.nodeRects['root']!.right));
  });

  test('brace 结构包含直接与嵌套自由障碍时括号组有效且零重叠', () {
    MindNode box(
      String id,
      String? parentId, {
      List<String> childrenIds = const <String>[],
      Offset? freePosition,
    }) {
      return MindNode(
        id: id,
        parentId: parentId,
        title: id,
        childrenIds: childrenIds,
        freePosition: freePosition,
        style: const NodeStyle(fixedWidth: 160),
      );
    }

    const directRel = Offset(222, -12);
    const nestedRel = Offset(210, 40);
    final project = MindMapProject(
      id: 'brace_free',
      name: 'brace_free',
      rootNodeId: 'root',
      canvasStyle: const CanvasStyle(structure: MapStructure.brace),
      nodes: <String, MindNode>{
        'root': box(
          'root',
          null,
          childrenIds: const ['b1', 'b2', 'b3', 'free_direct'],
        ),
        'b1': box('b1', 'root', childrenIds: const ['b1_1', 'b1_free']),
        'b1_1': box('b1_1', 'b1'),
        'b1_free': box('b1_free', 'b1', freePosition: nestedRel),
        'b2': box('b2', 'root', childrenIds: const ['b2_1']),
        'b2_1': box('b2_1', 'b2'),
        'b3': box('b3', 'root'),
        'free_direct': box('free_direct', 'root', freePosition: directRel),
      },
    );

    final layout = engine.compute(project);
    _expectNoOverlaps(layout);
    expect(layout.braceGroups, isNotEmpty);
    expect(layout.nodeRects['free_direct']!.topLeft,
        layout.nodeRects['root']!.topLeft + directRel);
    expect(layout.nodeRects['b1_free']!.topLeft,
        layout.nodeRects['b1']!.topLeft + nestedRel);
  });

  test('单组 k >= 6 自动子节点发生 Step B 级联避让时保持零重叠且自由障碍不动', () {
    MindNode box(
      String id,
      String? parentId, {
      List<String> childrenIds = const <String>[],
      Offset? freePosition,
    }) {
      return MindNode(
        id: id,
        parentId: parentId,
        title: id,
        childrenIds: childrenIds,
        freePosition: freePosition,
        style: const NodeStyle(fixedWidth: 160),
      );
    }

    final nodes = <String, MindNode>{};
    final rootChildren = <String>[];
    const nestedFreeRel = Offset(200, -110);
    const directFreeRel = Offset(236, -40);
    for (var i = 0; i < 8; i++) {
      final bid = 's_$i';
      rootChildren.add(bid);
      final c1 = '${bid}_c1';
      final c2 = '${bid}_c2';
      nodes[bid] = box(bid, 'root', childrenIds: [c1, c2]);
      nodes[c1] = box(c1, bid);
      nodes[c2] = box(
        c2,
        bid,
        freePosition: i == 5 ? nestedFreeRel : null,
      );
    }
    rootChildren.add('direct_obs');
    nodes['direct_obs'] = box('direct_obs', 'root', freePosition: directFreeRel);
    nodes['root'] = box('root', null, childrenIds: rootChildren);

    final project = MindMapProject(
      id: 'k8_step_b',
      name: 'k8_step_b',
      rootNodeId: 'root',
      canvasStyle: const CanvasStyle(structure: MapStructure.logicRight),
      nodes: nodes,
    );

    final layout = engine.compute(project);
    _expectNoOverlaps(layout);
    expect(layout.nodeRects['direct_obs']!.topLeft,
        layout.nodeRects['root']!.topLeft + directFreeRel);
    expect(layout.nodeRects['s_5_c2']!.topLeft,
        layout.nodeRects['s_5']!.topLeft + nestedFreeRel);
  });

  test('500 节点含自由障碍树静态排版与多帧自由拖动回归均保持零重叠', () {
    final nodes = <String, MindNode>{};
    final rootChildren = <String>[];
    for (var b = 0; b < 20; b++) {
      final branchId = 'b_$b';
      rootChildren.add(branchId);
      final branchChildren = <String>[];
      for (var m = 0; m < 4; m++) {
        final midId = 'b_${b}_m_$m';
        branchChildren.add(midId);
        final leafCount = (b == 19 && m == 3) ? 4 : 5;
        final midChildren = <String>[];
        for (var l = 0; l < leafCount; l++) {
          final leafId = 'b_${b}_m_${m}_l_$l';
          midChildren.add(leafId);
          Offset? freePos;
          if ((b == 4 || b == 14) && m == 1 && l == 0) {
            final sign = b < 10 ? 1.0 : -1.0;
            freePos = Offset(sign * (180.0 + b * 2), 12.0 * (b % 3 - 1));
          }
          nodes[leafId] = MindNode(
            id: leafId,
            parentId: midId,
            title: 'Leaf $b-$m-$l',
            freePosition: freePos,
          );
        }
        Offset? midFreePos;
        if (b == 4 && m == 2) {
          midFreePos = const Offset(210, 30);
        } else if (b == 14 && m == 1) {
          midFreePos = const Offset(-210, -25);
        }
        nodes[midId] = MindNode(
          id: midId,
          parentId: branchId,
          title: 'Group $b-$m',
          childrenIds: midChildren,
          freePosition: midFreePos,
        );
      }
      Offset? branchFreePos;
      if (b == 4) {
        branchFreePos = const Offset(260, -120);
      } else if (b == 14) {
        branchFreePos = const Offset(-260, 140);
      }
      nodes[branchId] = MindNode(
        id: branchId,
        parentId: 'root',
        title: 'Branch $b',
        childrenIds: branchChildren,
        freePosition: branchFreePos,
      );
    }
    nodes['root'] = MindNode(
      id: 'root',
      parentId: null,
      title: 'Benchmark Root',
      childrenIds: rootChildren,
    );
    final project500 = MindMapProject(
      id: 'regression_500',
      name: 'Regression 500',
      rootNodeId: 'root',
      canvasStyle: const CanvasStyle(structure: MapStructure.mindMap),
      nodes: nodes,
    );
    expect(project500.nodes.length, 500);

    // 静态 500 节点排版零重叠检查
    final staticLayout = engine.compute(project500);
    expect(staticLayout.nodeRects.length, 500);
    _expectNoOverlaps(staticLayout);

    // 少量代表性拖动回归帧，每帧验证节点完整性、自由定位精确性与零重叠
    for (final step in const <int>[0, 7, 14, 21, 29]) {
      final dragPos = Offset(240.0 + step * 8.0, -300.0 + step * 22.0);
      final dragNodes = Map<String, MindNode>.of(project500.nodes);
      dragNodes['b_4'] = dragNodes['b_4']!.copyWith(freePosition: dragPos);
      final dragLayout = engine.compute(project500.copyWith(nodes: dragNodes));

      expect(dragLayout.nodeRects.length, 500);
      expect(
        dragLayout.nodeRects['b_4']!.topLeft,
        dragLayout.nodeRects['root']!.topLeft + dragPos,
      );
      _expectNoOverlaps(dragLayout);
    }
  });
}
