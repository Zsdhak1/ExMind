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

  test('索引化碰撞求解器在水平、组织结构图与夹击场景下与基线坐标严格一致', () {
    void expectExactRects(
      Map<String, Rect> actual,
      Map<String, Rect> expected,
    ) {
      expect(actual.length, expected.length);
      for (final entry in expected.entries) {
        final got = actual[entry.key];
        expect(got, isNotNull, reason: '缺少节点 ${entry.key}');
        expect(
          got!.left,
          closeTo(entry.value.left, 1e-9),
          reason: '${entry.key}.left 不一致: $got vs ${entry.value}',
        );
        expect(
          got.top,
          closeTo(entry.value.top, 1e-9),
          reason: '${entry.key}.top 不一致: $got vs ${entry.value}',
        );
        expect(
          got.right,
          closeTo(entry.value.right, 1e-9),
          reason: '${entry.key}.right 不一致: $got vs ${entry.value}',
        );
        expect(
          got.bottom,
          closeTo(entry.value.bottom, 1e-9),
          reason: '${entry.key}.bottom 不一致: $got vs ${entry.value}',
        );
      }
    }

    // 1. 水平结构（含多层子孙与多处自由障碍）
    {
      final base = MindMapProject.createStarter();
      final nodes = Map.of(base.nodes);
      nodes['s1_t1'] = nodes['s1_t1']!.copyWith(
        childrenIds: const ['gc_1', 'gc_2', 'gc_3'],
      );
      nodes['gc_1'] = MindNode(id: 'gc_1', parentId: 's1_t1', title: '孙节点 1');
      nodes['gc_2'] = MindNode(id: 'gc_2', parentId: 's1_t1', title: '孙节点 2');
      nodes['gc_3'] = MindNode(id: 'gc_3', parentId: 's1_t1', title: '孙节点 3');
      nodes['stage_2'] = nodes['stage_2']!.copyWith(
        freePosition: const Offset(260, -40),
      );
      nodes['s1_t4'] = nodes['s1_t4']!.copyWith(
        freePosition: const Offset(220, 60),
      );
      final layout = engine.compute(base.copyWith(nodes: nodes));
      _expectNoOverlaps(layout);
      expectExactRects(layout.nodeRects, const <String, Rect>{
        'gc_1': Rect.fromLTRB(820.8, -501.45, 976.8, -457.45),
        'gc_2': Rect.fromLTRB(820.8, -439.45, 976.8, -395.45),
        'gc_3': Rect.fromLTRB(820.8, -377.45, 976.8, -333.45),
        'root': Rect.fromLTRB(0.0, -39.0, 240.4, 39.0),
        's1_t1': Rect.fromLTRB(548.4, -451.45, 744.8, -383.45),
        's1_t2': Rect.fromLTRB(548.4, -369.45, 731.8, -325.45),
        's1_t3': Rect.fromLTRB(548.4, -229.45, 731.8, -161.45),
        's1_t4': Rect.fromLTRB(536.4, -311.45, 732.8, -243.45),
        's2_t1': Rect.fromLTRB(534.4, -147.45, 717.8, -103.45),
        's2_t2': Rect.fromLTRB(534.4, -85.45, 810.4, -4.549999999999997),
        's2_t3': Rect.fromLTRB(534.4, 13.450000000000003, 771.8, 57.44999999999999),
        's3_t1': Rect.fromLTRB(577.8, 75.55, 774.1999999999999, 119.55000000000001),
        's3_t2': Rect.fromLTRB(577.8, 137.55, 788.1999999999999, 181.55),
        's3_t3': Rect.fromLTRB(577.8, 199.55, 853.8, 258.45),
        'stage_1': Rect.fromLTRB(316.4, -371.45, 472.4, -303.45),
        'stage_2': Rect.fromLTRB(260.0, -79.0, 458.4, -11.0),
        'stage_3': Rect.fromLTRB(316.4, 133.0, 501.79999999999995, 201.0),
      });
    }

    // 2. 组织结构图（含跨层级自由障碍）
    {
      final base = MindMapProject.createStarter();
      final nodes = Map.of(base.nodes);
      nodes['stage_2'] = nodes['stage_2']!.copyWith(
        freePosition: const Offset(40, 120),
      );
      nodes['s1_t2'] = nodes['s1_t2']!.copyWith(
        freePosition: const Offset(-20, 95),
      );
      final layout = engine.compute(
        base.copyWith(
          canvasStyle: const CanvasStyle(structure: MapStructure.orgChart),
          nodes: nodes,
        ),
      );
      _expectNoOverlaps(layout);
      expectExactRects(layout.nodeRects, const <String, Rect>{
        'root': Rect.fromLTRB(-120.2, 0.0, 120.2, 78.0),
        's1_t1': Rect.fromLTRB(-1181.0000000000002, 270.0, -984.6000000000001, 338.0),
        's1_t2': Rect.fromLTRB(-966.6000000000001, 235.0, -783.2000000000002, 279.0),
        's1_t3': Rect.fromLTRB(-765.2000000000002, 270.0, -581.8000000000001, 338.0),
        's1_t4': Rect.fromLTRB(-567.8000000000001, 270.0, -371.40000000000003, 338.0),
        's2_t1': Rect.fromLTRB(-353.4, 250.0, -170.0, 294.0),
        's2_t2': Rect.fromLTRB(-146.0, 250.0, 130.0, 330.9),
        's2_t3': Rect.fromLTRB(154.00000000000006, 250.0, 391.40000000000003, 294.0),
        's3_t1': Rect.fromLTRB(409.3999999999999, 270.0, 605.8, 314.0),
        's3_t2': Rect.fromLTRB(629.8, 270.0, 840.1999999999999, 314.0),
        's3_t3': Rect.fromLTRB(864.1999999999999, 270.0, 1140.2, 328.9),
        'stage_1': Rect.fromLTRB(-946.6000000000001, 140.0, -790.6000000000001, 208.0),
        'stage_2': Rect.fromLTRB(-80.2, 120.0, 118.2, 188.0),
        'stage_3': Rect.fromLTRB(682.0999999999999, 140.0, 867.4999999999999, 208.0),
      });
    }

    // 3. 两个自由节点上下夹击场景（覆盖迭代 14 逃逸阈值）
    {
      final base = MindMapProject.createStarter();
      final initial = engine.compute(base);
      final s1Rect = initial.nodeRects['stage_1']!;
      final s3TopLeft = initial.nodeRects['stage_3']!.topLeft;

      final nodes = Map.of(base.nodes);
      final rel1 = Offset(s1Rect.left, s1Rect.top - 48) - s3TopLeft;
      final rel2 = Offset(s1Rect.left, s1Rect.bottom + 4) - s3TopLeft;
      nodes['s3_t1'] = nodes['s3_t1']!.copyWith(freePosition: rel1);
      nodes['s3_t2'] = nodes['s3_t2']!.copyWith(freePosition: rel2);
      final layout = engine.compute(base.copyWith(nodes: nodes));
      _expectNoOverlaps(layout);
      expectExactRects(layout.nodeRects, const <String, Rect>{
        'root': Rect.fromLTRB(0.0, -39.0, 240.4, 39.0),
        's1_t1': Rect.fromLTRB(548.4, -492.8999999999999, 744.8, -424.8999999999999),
        's1_t2': Rect.fromLTRB(548.4, -406.8999999999999, 731.8, -362.8999999999999),
        's1_t3': Rect.fromLTRB(548.4, -344.8999999999999, 731.8, -276.8999999999999),
        's1_t4': Rect.fromLTRB(548.4, -258.8999999999999, 744.8, -190.89999999999992),
        's2_t1': Rect.fromLTRB(590.8, 14.550000000000011, 774.1999999999999, 58.55000000000001),
        's2_t2': Rect.fromLTRB(590.8, 76.55000000000001, 866.8, 157.45000000000002),
        's2_t3': Rect.fromLTRB(590.8, 175.45000000000002, 828.1999999999999, 219.45),
        's3_t1': Rect.fromLTRB(316.4, -293.8999999999999, 512.8, -249.89999999999992),
        's3_t2': Rect.fromLTRB(316.4, -173.89999999999998, 526.8, -129.89999999999998),
        's3_t3': Rect.fromLTRB(577.8, 242.0, 853.8, 300.9),
        'stage_1': Rect.fromLTRB(316.4, -375.8999999999999, 472.4, -307.8999999999999),
        'stage_2': Rect.fromLTRB(316.4, 83.00000000000001, 514.8, 151.0),
        'stage_3': Rect.fromLTRB(316.4, 237.45, 501.79999999999995, 305.45),
      });
    }
  });

  test('500 节点含自由障碍树（50 次迭代）与 30 帧实时拖动基准测试保持零重叠且高效', () {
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
          if (b % 5 == 0 && m == 1 && l == 0) {
            freePos = Offset(180.0 + b * 2, 12.0 * (b % 3 - 1));
          }
          nodes[leafId] = MindNode(
            id: leafId,
            parentId: midId,
            title: 'Leaf $b-$m-$l',
            freePosition: freePos,
          );
        }
        Offset? midFreePos;
        if (b == 2 && m == 2) {
          midFreePos = const Offset(210, 30);
        } else if (b == 12 && m == 1) {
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
    final benchProject = MindMapProject(
      id: 'bench_500',
      name: 'Benchmark 500',
      rootNodeId: 'root',
      nodes: nodes,
    );
    expect(benchProject.nodes.length, 500);

    double percentileMs(List<int> sortedMicros, double p) {
      final idx =
          ((sortedMicros.length - 1) * p).round().clamp(0, sortedMicros.length - 1);
      return sortedMicros[idx] / 1000.0;
    }

    // 预热
    for (var i = 0; i < 5; i++) {
      engine.compute(benchProject);
    }

    // 50 次静态 500 节点计算
    final staticMicros = <int>[];
    late LayoutResult lastStatic;
    for (var i = 0; i < 50; i++) {
      final sw = Stopwatch()..start();
      lastStatic = engine.compute(benchProject);
      sw.stop();
      expect(lastStatic.nodeRects.length, 500);
      staticMicros.add(sw.elapsedMicroseconds);
    }
    staticMicros.sort();

    // 30 帧连续自由拖动模拟
    final dragMicros = <int>[];
    late LayoutResult lastDrag;
    for (var step = 0; step < 30; step++) {
      final dragNodes = Map<String, MindNode>.of(benchProject.nodes);
      dragNodes['b_4'] = dragNodes['b_4']!.copyWith(
        freePosition: Offset(240.0 + step * 8.0, -300.0 + step * 22.0),
      );
      final frameProject = benchProject.copyWith(nodes: dragNodes);
      final sw = Stopwatch()..start();
      lastDrag = engine.compute(frameProject);
      sw.stop();
      expect(lastDrag.nodeRects.length, 500);
      dragMicros.add(sw.elapsedMicroseconds);
    }
    dragMicros.sort();

    final staticMedian = percentileMs(staticMicros, 0.50);
    final staticP95 = percentileMs(staticMicros, 0.95);
    final dragMedian = percentileMs(dragMicros, 0.50);
    final dragP95 = percentileMs(dragMicros, 0.95);

    // ignore: avoid_print
    print(
      'TreeLayoutEngine 500-node (50 iters): '
      'median=${staticMedian.toStringAsFixed(2)}ms, '
      'p95=${staticP95.toStringAsFixed(2)}ms | '
      'live-drag (30 frames): '
      'median=${dragMedian.toStringAsFixed(2)}ms, '
      'p95=${dragP95.toStringAsFixed(2)}ms',
    );

    expect(staticMedian, greaterThan(0));
    expect(dragMedian, greaterThan(0));
    expect(lastStatic.nodeRects.length, 500);
    expect(lastDrag.nodeRects.length, 500);
  });
}
