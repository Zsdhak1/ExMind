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
}
