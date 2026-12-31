import 'dart:convert';

import 'package:aether_ui/aether_ui.dart';
import 'package:exmind/models/github_sync_config.dart';
import 'package:exmind/models/mind_map_project.dart';
import 'package:exmind/models/mind_node.dart';
import 'package:exmind/models/project_index.dart';
import 'package:exmind/models/selective_diff_merge.dart';
import 'package:exmind/models/sync_audit_entry.dart';
import 'package:exmind/services/github_sync_service.dart';
import 'package:exmind/state/mind_map_controller.dart';
import 'package:exmind/theme/app_theme.dart';
import 'package:exmind/ui/project_history_dialog.dart';
import 'package:exmind/ui/sync_conflict_audit_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models_and_controller_test.dart' show InMemoryStorageRepository;

http.Response _jsonResp(Object data, int status) {
  return http.Response.bytes(
    utf8.encode(jsonEncode(data)),
    status,
    headers: const <String, String>{
      'content-type': 'application/json; charset=utf-8',
    },
  );
}

Widget _wrapApp(Widget child) {
  final aether = AppTheme.aetherData(
    brightness: Brightness.light,
    seedColor: AppTheme.defaultSeed,
    density: AetherDensity.standard,
  );
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.enhanceMaterialTheme(aether.toThemeData()),
    builder: (context, navChild) => AetherTheme(
      data: aether,
      child: AetherOverlayHost(child: navChild ?? const SizedBox.shrink()),
    ),
    home: Scaffold(body: child),
  );
}

/// 校验整张画布的树图完整性：无孤立节点、无环路、parentId 与 childrenIds 双向一致。
void _expectValidSheetGraph(MindCanvasSheet sheet) {
  expect(sheet.nodes.containsKey(sheet.rootNodeId), isTrue);
  expect(sheet.nodes[sheet.rootNodeId]!.parentId, isNull);

  for (final entry in sheet.nodes.entries) {
    final node = entry.value;
    expect(node.id, entry.key);
    if (node.id != sheet.rootNodeId) {
      expect(node.parentId, isNotNull);
      expect(sheet.nodes.containsKey(node.parentId), isTrue);
      expect(
        sheet.nodes[node.parentId]!.childrenIds.contains(node.id),
        isTrue,
        reason: 'Parent ${node.parentId} missing child ${node.id}',
      );
    }
    // 沿 parentId 必须在有限步内到达 rootNodeId（无环）
    final visited = <String>{};
    String? cursor = node.id;
    while (cursor != null) {
      expect(
        visited.add(cursor),
        isTrue,
        reason: 'Cycle detected involving $cursor in sheet ${sheet.id}',
      );
      if (cursor == sheet.rootNodeId) break;
      cursor = sheet.nodes[cursor]?.parentId;
    }
    expect(visited.contains(sheet.rootNodeId), isTrue);

    // childrenIds 中无重复、无悬空引用，且所有子节点的 parentId 指向当前节点
    expect(node.childrenIds.toSet().length, node.childrenIds.length);
    for (final cid in node.childrenIds) {
      expect(sheet.nodes.containsKey(cid), isTrue);
      expect(sheet.nodes[cid]!.parentId, node.id);
    }
  }
}

void _expectResolvedSheetsInvariant(MindMapProject project) {
  final sheets = project.resolvedSheets;
  expect(sheets, isNotEmpty);
  final active = sheets.singleWhere((s) => s.id == project.activeSheetId);
  expect(project.rootNodeId, active.rootNodeId);
  expect(project.layoutMode, active.layoutMode);
  expect(project.nodes.keys.toSet(), active.nodes.keys.toSet());
  expect(project.relationships.length, active.relationships.length);
  expect(project.boundaries.length, active.boundaries.length);
  expect(project.summaries.length, active.summaries.length);
  expect(project.inkStrokes.length, active.inkStrokes.length);
  for (final sheet in sheets) {
    _expectValidSheetGraph(sheet);
  }
}

MindMapProject _buildMultiSheetProject({
  required String n1Title,
  required String s2n1Title,
  bool includeLocalOnlyNode = false,
  bool includeRemoteOnlyNode = false,
  bool includeRemoteOnlySheet = false,
}) {
  final t = DateTime.utc(2026, 12, 28, 10, 0);
  final sheet1Nodes = <String, MindNode>{
    'root': MindNode(
      id: 'root',
      title: '主画布',
      childrenIds: <String>[
        'n1',
        'n2',
        if (includeLocalOnlyNode) 'n_local',
        if (includeRemoteOnlyNode) 'n_remote',
      ],
      createdAt: t,
      updatedAt: t,
    ),
    'n1': MindNode(
      id: 'n1',
      parentId: 'root',
      title: n1Title,
      createdAt: t,
      updatedAt: t,
    ),
    'n2': MindNode(
      id: 'n2',
      parentId: 'root',
      title: '共享节点 2',
      createdAt: t,
      updatedAt: t,
    ),
    if (includeLocalOnlyNode)
      'n_local': MindNode(
        id: 'n_local',
        parentId: 'root',
        title: '本地新增分支',
        createdAt: t,
        updatedAt: t,
      ),
    if (includeRemoteOnlyNode)
      'n_remote': MindNode(
        id: 'n_remote',
        parentId: 'root',
        title: '云端新增分支',
        createdAt: t,
        updatedAt: t,
      ),
  };

  final sheet2Nodes = <String, MindNode>{
    's2_root': MindNode(
      id: 's2_root',
      title: '副画布',
      childrenIds: const ['s2_n1'],
      createdAt: t,
      updatedAt: t,
    ),
    's2_n1': MindNode(
      id: 's2_n1',
      parentId: 's2_root',
      title: s2n1Title,
      createdAt: t,
      updatedAt: t,
    ),
  };

  final sheets = <MindCanvasSheet>[
    MindCanvasSheet(
      id: 'sheet_1',
      title: '画布 1',
      rootNodeId: 'root',
      nodes: sheet1Nodes,
    ),
    MindCanvasSheet(
      id: 'sheet_2',
      title: '画布 2',
      rootNodeId: 's2_root',
      nodes: sheet2Nodes,
    ),
    if (includeRemoteOnlySheet)
      MindCanvasSheet(
        id: 'sheet_3',
        title: '云端画布 3',
        rootNodeId: 's3_root',
        nodes: <String, MindNode>{
          's3_root': MindNode(
            id: 's3_root',
            title: '云端画布 3 根',
            childrenIds: const ['s3_n1'],
            createdAt: t,
            updatedAt: t,
          ),
          's3_n1': MindNode(
            id: 's3_n1',
            parentId: 's3_root',
            title: '云端画布 3 子节点',
            createdAt: t,
            updatedAt: t,
          ),
        },
      ),
  ];

  return MindMapProject(
    id: 'proj_selective_test',
    name: '选择性合并测试项目',
    rootNodeId: 'root',
    nodes: sheet1Nodes,
    activeSheetId: 'sheet_1',
    sheets: sheets,
    createdAt: t,
    updatedAt: t,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('SelectiveDiffMergeEngine 单元测试', () {
    test('跨多画布混合选择本地与云端节点，保持图完整性与 resolvedSheets 不变量', () {
      final local = _buildMultiSheetProject(
        n1Title: '本地修改 n1',
        s2n1Title: '本地修改 s2_n1',
        includeLocalOnlyNode: true,
      );
      final remote = _buildMultiSheetProject(
        n1Title: '云端修改 n1',
        s2n1Title: '云端修改 s2_n1',
        includeRemoteOnlyNode: true,
        includeRemoteOnlySheet: true,
      );

      final result = SelectiveDiffMergeEngine.merge(
        base: local,
        incoming: remote,
        selection: SelectiveMergeSelection(
          defaultSource: SelectiveMergeSource.base,
          sheetChoices: const <String, SelectiveMergeSource>{
            'sheet_3': SelectiveMergeSource.incoming,
          },
          nodeChoices: <SelectiveNodeRef, SelectiveMergeSource>{
            const SelectiveNodeRef(sheetId: 'sheet_1', nodeId: 'n1'):
                SelectiveMergeSource.base,
            const SelectiveNodeRef(sheetId: 'sheet_1', nodeId: 'n_remote'):
                SelectiveMergeSource.incoming,
            const SelectiveNodeRef(sheetId: 'sheet_2', nodeId: 's2_n1'):
                SelectiveMergeSource.incoming,
          },
        ),
      );

      final merged = result.project;
      _expectResolvedSheetsInvariant(merged);
      expect(merged.resolvedSheets, hasLength(3));

      // sheet_1: 保留本地 n1 + 本地 n_local，同时并入云端 n_remote
      expect(merged.nodes['n1']!.title, '本地修改 n1');
      expect(merged.nodes.containsKey('n_local'), isTrue);
      expect(merged.nodes.containsKey('n_remote'), isTrue);
      expect(
        merged.nodes['root']!.childrenIds,
        containsAll(<String>['n1', 'n2', 'n_local', 'n_remote']),
      );

      // sheet_2: 采用云端 s2_n1
      final sheet2 = merged.resolvedSheets.singleWhere((s) => s.id == 'sheet_2');
      expect(sheet2.nodes['s2_n1']!.title, '云端修改 s2_n1');

      // sheet_3: 完整引入云端独有画布
      final sheet3 = merged.resolvedSheets.singleWhere((s) => s.id == 'sheet_3');
      expect(sheet3.nodes.containsKey('s3_n1'), isTrue);
      expect(result.adoptedIncomingSheetCount, 1);
    });

    test('恢复父节点已删的嵌套子节点时自动补全缺失祖先链并生成修复摘要', () {
      final t = DateTime.utc(2026, 12, 28, 10, 0);
      final current = MindMapProject(
        id: 'proj_repair',
        name: '父链修复测试',
        rootNodeId: 'root',
        nodes: <String, MindNode>{
          'root': MindNode(
            id: 'root',
            title: '根',
            childrenIds: const ['keep_me'],
            createdAt: t,
            updatedAt: t,
          ),
          'keep_me': MindNode(
            id: 'keep_me',
            parentId: 'root',
            title: '当前新加节点',
            createdAt: t,
            updatedAt: t,
          ),
        },
        createdAt: t,
        updatedAt: t,
      );

      final snapshot = MindMapProject(
        id: 'proj_repair',
        name: '父链修复测试',
        rootNodeId: 'root',
        nodes: <String, MindNode>{
          'root': MindNode(
            id: 'root',
            title: '根',
            childrenIds: const ['deleted_parent'],
            createdAt: t,
            updatedAt: t,
          ),
          'deleted_parent': MindNode(
            id: 'deleted_parent',
            parentId: 'root',
            title: '已删除的父分支',
            childrenIds: const ['nested_child'],
            createdAt: t,
            updatedAt: t,
          ),
          'nested_child': MindNode(
            id: 'nested_child',
            parentId: 'deleted_parent',
            title: '深层子节点',
            createdAt: t,
            updatedAt: t,
          ),
        },
        createdAt: t,
        updatedAt: t,
      );

      // 仅选中 nested_child，默认策略 restoreAncestors 应补全 deleted_parent
      final restored = SelectiveDiffMergeEngine.merge(
        base: current,
        incoming: snapshot,
        selection: SelectiveMergeSelection(
          nodeChoices: <SelectiveNodeRef, SelectiveMergeSource>{
            const SelectiveNodeRef(
              sheetId: MindMapProject.defaultSheetId,
              nodeId: 'nested_child',
            ): SelectiveMergeSource.incoming,
          },
        ),
      );

      _expectResolvedSheetsInvariant(restored.project);
      expect(restored.project.nodes.containsKey('keep_me'), isTrue);
      expect(restored.project.nodes.containsKey('deleted_parent'), isTrue);
      expect(restored.project.nodes.containsKey('nested_child'), isTrue);
      expect(restored.project.nodes['nested_child']!.parentId, 'deleted_parent');
      expect(restored.hasRepairs, isTrue);
      expect(
        restored.repairs.any(
          (r) =>
              r.kind == SelectiveMergeRepairKind.restoredAncestor &&
              r.nodeId == 'nested_child' &&
              r.repairedParentId == 'deleted_parent',
        ),
        isTrue,
      );
      expect(restored.repairSummary, contains('补全'));

      // 使用 attachToRoot 策略时应直接挂载到根节点
      final attached = SelectiveDiffMergeEngine.merge(
        base: current,
        incoming: snapshot,
        selection: SelectiveMergeSelection(
          parentRepairStrategy: ParentRepairStrategy.attachToRoot,
          nodeChoices: <SelectiveNodeRef, SelectiveMergeSource>{
            const SelectiveNodeRef(
              sheetId: MindMapProject.defaultSheetId,
              nodeId: 'nested_child',
            ): SelectiveMergeSource.incoming,
          },
        ),
      );
      _expectResolvedSheetsInvariant(attached.project);
      expect(attached.project.nodes.containsKey('deleted_parent'), isFalse);
      expect(attached.project.nodes['nested_child']!.parentId, 'root');
      expect(
        attached.repairs.any(
          (r) => r.kind == SelectiveMergeRepairKind.reattachedToRoot,
        ),
        isTrue,
      );
    });

    test('双方选择组合产生父子环路时自动断环并保持无孤立节点', () {
      final t = DateTime.utc(2026, 12, 28, 10, 0);
      // base 中 A -> B；incoming 中 B -> A
      final base = MindMapProject(
        id: 'proj_cycle',
        name: '环路测试',
        rootNodeId: 'root',
        nodes: <String, MindNode>{
          'root': MindNode(
            id: 'root',
            title: '根',
            childrenIds: const ['a'],
            createdAt: t,
            updatedAt: t,
          ),
          'a': MindNode(
            id: 'a',
            parentId: 'root',
            title: '节点 A',
            childrenIds: const ['b'],
            createdAt: t,
            updatedAt: t,
          ),
          'b': MindNode(
            id: 'b',
            parentId: 'a',
            title: '节点 B',
            createdAt: t,
            updatedAt: t,
          ),
        },
        createdAt: t,
        updatedAt: t,
      );
      final incoming = MindMapProject(
        id: 'proj_cycle',
        name: '环路测试',
        rootNodeId: 'root',
        nodes: <String, MindNode>{
          'root': MindNode(
            id: 'root',
            title: '根',
            childrenIds: const ['b'],
            createdAt: t,
            updatedAt: t,
          ),
          'b': MindNode(
            id: 'b',
            parentId: 'root',
            title: '节点 B',
            childrenIds: const ['a'],
            createdAt: t,
            updatedAt: t,
          ),
          'a': MindNode(
            id: 'a',
            parentId: 'b',
            title: '节点 A',
            createdAt: t,
            updatedAt: t,
          ),
        },
        createdAt: t,
        updatedAt: t,
      );

      // 选 base 的 B (parent=a) + incoming 的 A (parent=b) -> 形成 a <-> b 环路
      final res = SelectiveDiffMergeEngine.merge(
        base: base,
        incoming: incoming,
        selection: SelectiveMergeSelection(
          nodeChoices: <SelectiveNodeRef, SelectiveMergeSource>{
            const SelectiveNodeRef(
              sheetId: MindMapProject.defaultSheetId,
              nodeId: 'a',
            ): SelectiveMergeSource.incoming,
            const SelectiveNodeRef(
              sheetId: MindMapProject.defaultSheetId,
              nodeId: 'b',
            ): SelectiveMergeSource.base,
          },
        ),
      );

      _expectResolvedSheetsInvariant(res.project);
      expect(
        res.repairs.any((r) => r.kind == SelectiveMergeRepairKind.brokeCycle),
        isTrue,
      );
    });

    test('合并后 relationships、boundaries、summaries 与 inkStrokes 自动剔除无效引用并保留有效引用', () {
      final t = DateTime.utc(2026, 12, 28, 10, 0);
      final local = MindMapProject(
        id: 'proj_ann',
        name: '标注清理测试',
        rootNodeId: 'root',
        nodes: <String, MindNode>{
          'root': MindNode(
            id: 'root',
            title: '根',
            childrenIds: const ['keep_a', 'drop_b'],
            createdAt: t,
            updatedAt: t,
          ),
          'keep_a': MindNode(
            id: 'keep_a',
            parentId: 'root',
            title: '保留节点 A',
            createdAt: t,
            updatedAt: t,
          ),
          'drop_b': MindNode(
            id: 'drop_b',
            parentId: 'root',
            title: '将被移除的节点 B',
            createdAt: t,
            updatedAt: t,
          ),
        },
        relationships: const <MindRelationship>[
          MindRelationship(
            id: 'rel_invalid',
            sourceNodeId: 'keep_a',
            targetNodeId: 'drop_b',
            label: '将失效',
          ),
        ],
        boundaries: <MindBoundary>[
          MindBoundary(
            id: 'bnd_partial',
            nodeIds: const ['keep_a', 'drop_b'],
            title: '部分保留外框',
          ),
          MindBoundary(
            id: 'bnd_dropped',
            nodeIds: const ['drop_b'],
            title: '完全失效外框',
          ),
        ],
        summaries: <MindSummary>[
          MindSummary(
            id: 'sum_partial',
            parentId: 'root',
            childIds: const ['keep_a', 'drop_b'],
            title: '部分保留概要',
          ),
          MindSummary(
            id: 'sum_dropped',
            parentId: 'root',
            childIds: const ['drop_b'],
            title: '完全失效概要',
          ),
        ],
        inkStrokes: <MindInkStroke>[
          MindInkStroke(
            id: 'ink_canvas',
            scope: InkStrokeScope.canvas,
            colorHex: '#2563EB',
            strokeWidth: 2,
            points: const [InkPoint(0, 0), InkPoint(10, 10)],
          ),
          MindInkStroke(
            id: 'ink_keep_a',
            scope: InkStrokeScope.node,
            anchorNodeId: 'keep_a',
            colorHex: '#10B981',
            strokeWidth: 2,
            points: const [InkPoint(1, 1), InkPoint(5, 5)],
          ),
          MindInkStroke(
            id: 'ink_drop_b',
            scope: InkStrokeScope.node,
            anchorNodeId: 'drop_b',
            colorHex: '#EF4444',
            strokeWidth: 2,
            points: const [InkPoint(2, 2), InkPoint(6, 6)],
          ),
        ],
        createdAt: t,
        updatedAt: t,
      );

      final remote = MindMapProject(
        id: 'proj_ann',
        name: '标注清理测试',
        rootNodeId: 'root',
        nodes: <String, MindNode>{
          'root': MindNode(
            id: 'root',
            title: '根',
            childrenIds: const ['keep_a', 'add_c'],
            createdAt: t,
            updatedAt: t,
          ),
          'keep_a': MindNode(
            id: 'keep_a',
            parentId: 'root',
            title: '保留节点 A',
            createdAt: t,
            updatedAt: t,
          ),
          'add_c': MindNode(
            id: 'add_c',
            parentId: 'root',
            title: '并入节点 C',
            createdAt: t,
            updatedAt: t,
          ),
        },
        relationships: const <MindRelationship>[
          MindRelationship(
            id: 'rel_valid',
            sourceNodeId: 'keep_a',
            targetNodeId: 'add_c',
            label: '有效联系',
          ),
        ],
        inkStrokes: <MindInkStroke>[
          MindInkStroke(
            id: 'ink_add_c',
            scope: InkStrokeScope.node,
            anchorNodeId: 'add_c',
            colorHex: '#8B5CF6',
            strokeWidth: 2,
            points: const [InkPoint(3, 3), InkPoint(9, 9)],
          ),
        ],
        createdAt: t,
        updatedAt: t,
      );

      // 移除 drop_b（选云端）并并入 add_c（选云端）
      final res = SelectiveDiffMergeEngine.merge(
        base: local,
        incoming: remote,
        selection: SelectiveMergeSelection(
          nodeChoices: <SelectiveNodeRef, SelectiveMergeSource>{
            const SelectiveNodeRef(
              sheetId: MindMapProject.defaultSheetId,
              nodeId: 'drop_b',
            ): SelectiveMergeSource.incoming,
            const SelectiveNodeRef(
              sheetId: MindMapProject.defaultSheetId,
              nodeId: 'add_c',
            ): SelectiveMergeSource.incoming,
          },
        ),
      );

      final merged = res.project;
      _expectResolvedSheetsInvariant(merged);
      expect(merged.nodes.containsKey('drop_b'), isFalse);
      expect(merged.nodes.containsKey('add_c'), isTrue);

      // relationships: rel_invalid 丢弃，rel_valid 保留
      expect(merged.relationships.map((r) => r.id), equals(['rel_valid']));

      // boundaries: bnd_dropped 丢弃，bnd_partial 仅保留 keep_a
      expect(merged.boundaries.map((b) => b.id), equals(['bnd_partial']));
      expect(merged.boundaries.single.nodeIds, equals(['keep_a']));

      // summaries: sum_dropped 丢弃，sum_partial 仅保留 keep_a
      expect(merged.summaries.map((s) => s.id), equals(['sum_partial']));
      expect(merged.summaries.single.childIds, equals(['keep_a']));

      // inkStrokes: ink_drop_b 丢弃，保留 ink_canvas、ink_keep_a 与 ink_add_c
      expect(
        merged.inkStrokes.map((s) => s.id).toSet(),
        equals({'ink_canvas', 'ink_keep_a', 'ink_add_c'}),
      );
      expect(res.droppedInvalidAnnotationsCount, 3);
      expect(res.droppedInvalidInkCount, 1);
    });

    test('标注与墨迹合并传播删除（含整画布切换与按节点切换）', () {
      final t = DateTime.utc(2026, 12, 28, 10, 0);
      final base = MindMapProject(
        id: 'proj_ann_del',
        name: '标注删除传播测试',
        rootNodeId: 'root',
        nodes: <String, MindNode>{
          'root': MindNode(
            id: 'root',
            title: '根',
            childrenIds: const ['a', 'b'],
            createdAt: t,
            updatedAt: t,
          ),
          'a': MindNode(
            id: 'a',
            parentId: 'root',
            title: '节点 A',
            createdAt: t,
            updatedAt: t,
          ),
          'b': MindNode(
            id: 'b',
            parentId: 'root',
            title: '节点 B',
            createdAt: t,
            updatedAt: t,
          ),
        },
        relationships: const <MindRelationship>[
          MindRelationship(
            id: 'rel_deleted_in_remote',
            sourceNodeId: 'a',
            targetNodeId: 'b',
            label: '待删除关系',
          ),
        ],
        boundaries: <MindBoundary>[
          MindBoundary(
            id: 'bnd_deleted_in_remote',
            nodeIds: const ['a', 'b'],
            title: '待删除外框',
          ),
        ],
        summaries: <MindSummary>[
          MindSummary(
            id: 'sum_deleted_in_remote',
            parentId: 'root',
            childIds: const ['a', 'b'],
            title: '待删除概要',
          ),
        ],
        inkStrokes: <MindInkStroke>[
          MindInkStroke(
            id: 'ink_canvas_old',
            scope: InkStrokeScope.canvas,
            colorHex: '#2563EB',
            strokeWidth: 2,
            points: const [InkPoint(0, 0), InkPoint(10, 10)],
          ),
          MindInkStroke(
            id: 'ink_a_deleted',
            scope: InkStrokeScope.node,
            anchorNodeId: 'a',
            colorHex: '#10B981',
            strokeWidth: 2,
            points: const [InkPoint(1, 1), InkPoint(5, 5)],
          ),
        ],
        createdAt: t,
        updatedAt: t,
      );

      // remote 删除了上述所有标注与墨迹
      final remote = base.copyWith(
        relationships: const <MindRelationship>[],
        boundaries: const <MindBoundary>[],
        summaries: const <MindSummary>[],
        inkStrokes: const <MindInkStroke>[],
      );

      // 1) 整张画布采用 incoming -> 必须传播所有标注与墨迹删除，不得从 base 复活
      final sheetMerged = SelectiveDiffMergeEngine.merge(
        base: base,
        incoming: remote,
        selection: SelectiveMergeSelection(
          sheetChoices: const <String, SelectiveMergeSource>{
            MindMapProject.defaultSheetId: SelectiveMergeSource.incoming,
          },
        ),
      );
      expect(sheetMerged.project.relationships, isEmpty);
      expect(sheetMerged.project.boundaries, isEmpty);
      expect(sheetMerged.project.summaries, isEmpty);
      expect(sheetMerged.project.inkStrokes, isEmpty);

      // 2) 按节点将 root/a/b 切为 incoming -> 关联的 relationship/boundary/summary/node-ink 删除同样传播
      final nodeMerged = SelectiveDiffMergeEngine.merge(
        base: base,
        incoming: remote,
        selection: SelectiveMergeSelection(
          nodeChoices: <SelectiveNodeRef, SelectiveMergeSource>{
            const SelectiveNodeRef(
              sheetId: MindMapProject.defaultSheetId,
              nodeId: 'root',
            ): SelectiveMergeSource.incoming,
            const SelectiveNodeRef(
              sheetId: MindMapProject.defaultSheetId,
              nodeId: 'a',
            ): SelectiveMergeSource.incoming,
            const SelectiveNodeRef(
              sheetId: MindMapProject.defaultSheetId,
              nodeId: 'b',
            ): SelectiveMergeSource.incoming,
          },
        ),
      );
      expect(nodeMerged.project.relationships, isEmpty);
      expect(nodeMerged.project.boundaries, isEmpty);
      expect(nodeMerged.project.summaries, isEmpty);
      expect(
        nodeMerged.project.inkStrokes.where((s) => s.anchorNodeId == 'a'),
        isEmpty,
      );
    });

    test('根节点变更时采用新根不会复活旧根或降级新根', () {
      final t = DateTime.utc(2026, 12, 28, 10, 0);
      final base = MindMapProject(
        id: 'proj_root_change',
        name: '根节点变更测试',
        rootNodeId: 'old_root',
        nodes: <String, MindNode>{
          'old_root': MindNode(
            id: 'old_root',
            title: '旧根节点',
            childrenIds: const ['c1'],
            createdAt: t,
            updatedAt: t,
          ),
          'c1': MindNode(
            id: 'c1',
            parentId: 'old_root',
            title: '旧子节点',
            createdAt: t,
            updatedAt: t,
          ),
        },
        createdAt: t,
        updatedAt: t,
      );
      final incoming = MindMapProject(
        id: 'proj_root_change',
        name: '根节点变更测试',
        rootNodeId: 'new_root',
        nodes: <String, MindNode>{
          'new_root': MindNode(
            id: 'new_root',
            title: '新根节点',
            childrenIds: const ['c2'],
            createdAt: t,
            updatedAt: t,
          ),
          'c2': MindNode(
            id: 'c2',
            parentId: 'new_root',
            title: '新子节点',
            createdAt: t,
            updatedAt: t,
          ),
        },
        createdAt: t,
        updatedAt: t,
      );

      final res = SelectiveDiffMergeEngine.merge(
        base: base,
        incoming: incoming,
        selection: SelectiveMergeSelection(
          sheetChoices: const <String, SelectiveMergeSource>{
            MindMapProject.defaultSheetId: SelectiveMergeSource.incoming,
          },
        ),
      );
      _expectResolvedSheetsInvariant(res.project);
      expect(res.project.rootNodeId, 'new_root');
      expect(res.project.nodes.containsKey('old_root'), isFalse);
      expect(res.project.nodes['new_root']!.parentId, isNull);
      expect(res.project.nodes['c2']!.parentId, 'new_root');
      expect(res.hasRepairs, isFalse);
    });
  });

  group('UI 与控制器集成测试', () {
    testWidgets('SyncConflictAuditDialog 支持逐卡片切换本地/云端并应用合并，保留撤销栈与审计记录',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1024, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final t1 = DateTime.utc(2026, 12, 28, 10, 0);
      final t2 = DateTime.utc(2026, 12, 28, 11, 0);
      final local = MindMapProject(
        id: 'proj_conflict_ui',
        name: '冲突合并演示',
        rootNodeId: 'root',
        createdAt: t1,
        updatedAt: t1,
        nodes: <String, MindNode>{
          'root': MindNode(
            id: 'root',
            title: '冲突合并演示',
            childrenIds: const ['n1', 'n2', 'n_local'],
            createdAt: t1,
            updatedAt: t1,
          ),
          'n1': MindNode(
            id: 'n1',
            parentId: 'root',
            title: '本地标题 n1',
            createdAt: t1,
            updatedAt: t1,
          ),
          'n2': MindNode(
            id: 'n2',
            parentId: 'root',
            title: '本地标题 n2',
            createdAt: t1,
            updatedAt: t1,
          ),
          'n_local': MindNode(
            id: 'n_local',
            parentId: 'root',
            title: '本地独有节点',
            createdAt: t1,
            updatedAt: t1,
          ),
        },
      );
      final remote = MindMapProject(
        id: 'proj_conflict_ui',
        name: '冲突合并演示',
        rootNodeId: 'root',
        createdAt: t1,
        updatedAt: t2,
        nodes: <String, MindNode>{
          'root': MindNode(
            id: 'root',
            title: '冲突合并演示',
            childrenIds: const ['n1', 'n2', 'n_remote'],
            createdAt: t1,
            updatedAt: t2,
          ),
          'n1': MindNode(
            id: 'n1',
            parentId: 'root',
            title: '云端标题 n1',
            createdAt: t1,
            updatedAt: t2,
          ),
          'n2': MindNode(
            id: 'n2',
            parentId: 'root',
            title: '云端标题 n2',
            createdAt: t1,
            updatedAt: t2,
          ),
          'n_remote': MindNode(
            id: 'n_remote',
            parentId: 'root',
            title: '云端独有节点',
            createdAt: t2,
            updatedAt: t2,
          ),
        },
      );

      final storage = InMemoryStorageRepository();
      await storage.saveProject(local);
      await storage.saveIndex(
        ProjectIndex(
          lastActiveProjectId: local.id,
          projects: <ProjectSummary>[
            ProjectSummary(
              id: local.id,
              name: local.name,
              updatedAt: local.updatedAt,
              nodeCount: local.nodes.length,
            ),
          ],
        ),
      );

      var putCount = 0;
      final mock = MockClient((req) async {
        if (req.method == 'GET') {
          return _jsonResp({
            'sha': 'sha_remote_v2',
            'content': base64Encode(utf8.encode(jsonEncode(remote.toJson()))),
          }, 200);
        }
        if (req.method == 'PUT') {
          putCount++;
          return _jsonResp({
            'content': {'sha': 'sha_merged_v3'},
          }, 200);
        }
        return _jsonResp({'message': 'unexpected'}, 500);
      });

      final ctrl = MindMapController(
        storage: storage,
        githubSyncService: GitHubSyncService(client: mock),
        persistAppearance: false,
        enableLocalBridge: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);

      ctrl.updateGitHubSyncConfig(
        GitHubSyncConfig(
          enabled: true,
          owner: 'alice',
          repo: 'exmind-vault',
          token: 'ghp_tok',
          remoteShas: <String, String>{local.id: 'sha_v1'},
        ),
      );

      final pushRes = await ctrl.pushActiveProjectToGitHub();
      expect(pushRes.outcome, GitHubPushOutcome.conflict);
      expect(ctrl.hasPendingSyncConflict, isTrue);

      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (ctx) => Center(
              child: AetherButton(
                key: const ValueKey('open_sync_dialog_btn'),
                label: '打开冲突弹窗',
                onPressed: () => showSyncConflictAuditDialog(
                  ctx,
                  controller: ctrl,
                  initialTab: 0,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('open_sync_dialog_btn')));
      await tester.pumpAndSettle();

      // 将 n1 切换为云端，n2 保持本地，并切换到「仅云端」筛选将 n_remote 设为云端
      final n1Choice = find.byKey(const ValueKey('sync_diff_choice_sheet_1_n1'));
      final diffListScrollable = find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        n1Choice,
        120,
        scrollable: diffListScrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: n1Choice, matching: find.text('云端')),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('仅云端 (1)'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('sync_diff_bulk_remote_btn')));
      await tester.pumpAndSettle();

      // 点击应用合并
      await tester.tap(
        find.byKey(const ValueKey('sync_conflict_selective_merge_btn')),
      );
      await tester.pumpAndSettle();

      expect(ctrl.hasPendingSyncConflict, isFalse);
      expect(putCount, 1);
      expect(ctrl.activeProject!.nodes['n1']!.title, '云端标题 n1');
      expect(ctrl.activeProject!.nodes['n2']!.title, '本地标题 n2');
      expect(ctrl.activeProject!.nodes.containsKey('n_local'), isTrue);
      expect(ctrl.activeProject!.nodes.containsKey('n_remote'), isTrue);
      expect(ctrl.canUndo, isTrue);
      expect(
        ctrl.syncAuditLog.any(
          (e) => e.action == SyncAuditAction.conflictResolvedSelectiveMerge,
        ),
        isTrue,
      );
      final snapshots = await ctrl.listProjectSnapshots(local.id);
      expect(snapshots.any((s) => s.reason == '冲突合并前兜底'), isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('ProjectHistoryDialog 展开快照差异、选择性恢复已删分支并支持一步撤销',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1024, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final storage = InMemoryStorageRepository();
      final ctrl = MindMapController(
        storage: storage,
        persistAppearance: false,
        enableLocalBridge: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);

      // 构造待删除的分支及其子节点，保存快照
      final branchId = ctrl.addChildNode('root', startEdit: false)!;
      ctrl.renameNode(branchId, '重要研发分支');
      final subId = ctrl.addChildNode(branchId, startEdit: false)!;
      ctrl.renameNode(subId, '核心子任务');
      await ctrl.flushSave();

      final snapMeta = await ctrl.createProjectSnapshot(reason: '删除前手动快照');
      expect(snapMeta, isNotNull);

      // 删除该分支，同时新建一个无关节点（恢复分支时必须保留该无关节点）
      ctrl.deleteNode(branchId);
      final laterId = ctrl.addChildNode('root', startEdit: false)!;
      ctrl.renameNode(laterId, '后续新增笔记');
      await ctrl.flushSave();
      expect(ctrl.activeProject!.nodes.containsKey(branchId), isFalse);
      expect(ctrl.activeProject!.nodes.containsKey(subId), isFalse);

      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (ctx) => Center(
              child: AetherButton(
                key: const ValueKey('open_history_btn'),
                label: '打开历史快照',
                onPressed: () => showProjectHistoryDialog(
                  ctx,
                  controller: ctrl,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('open_history_btn')));
      await tester.pumpAndSettle();

      // 展开快照卡片
      final expandBtn = find.byKey(ValueKey('expand_snapshot_${snapMeta!.id}'));
      expect(expandBtn, findsOneWidget);
      await tester.tap(expandBtn);
      await tester.pumpAndSettle();

      // 勾选已删除的分支根节点（自动整支选中其子节点）
      final branchCheckbox = find.byKey(
        ValueKey('history_select_node_${snapMeta.id}_sheet_1_$branchId'),
      );
      expect(branchCheckbox, findsOneWidget);
      await tester.ensureVisible(branchCheckbox);
      await tester.tap(branchCheckbox);
      await tester.pumpAndSettle();

      // 点击恢复所选项
      final restoreSelectedBtn =
          find.byKey(ValueKey('selective_restore_btn_${snapMeta.id}'));
      await tester.ensureVisible(restoreSelectedBtn);
      await tester.tap(restoreSelectedBtn);
      await tester.pumpAndSettle();

      // 验证分支和子节点已恢复，同时保留后续新增的无关节点
      expect(ctrl.activeProject!.nodes.containsKey(branchId), isTrue);
      expect(ctrl.activeProject!.nodes[branchId]!.title, '重要研发分支');
      expect(ctrl.activeProject!.nodes.containsKey(subId), isTrue);
      expect(ctrl.activeProject!.nodes[subId]!.title, '核心子任务');
      expect(ctrl.activeProject!.nodes.containsKey(laterId), isTrue);
      expect(ctrl.activeProject!.nodes[laterId]!.title, '后续新增笔记');
      _expectResolvedSheetsInvariant(ctrl.activeProject!);

      // 验证恢复前自动创建了兜底快照，且支持一步撤销回到恢复前状态
      final snapshots = await ctrl.listProjectSnapshots(ctrl.activeProject!.id);
      expect(snapshots.any((s) => s.reason == '部分恢复前兜底'), isTrue);
      expect(ctrl.canUndo, isTrue);

      ctrl.undo();
      expect(ctrl.activeProject!.nodes.containsKey(branchId), isFalse);
      expect(ctrl.activeProject!.nodes.containsKey(subId), isFalse);
      expect(ctrl.activeProject!.nodes.containsKey(laterId), isTrue);

      // 移动端窄屏零溢出检查
      await tester.binding.setSurfaceSize(const Size(360, 720));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('ProjectHistoryDialog 父分支勾选后可拆解取消子节点勾选，且 addedLocal 勾选触发删除确认',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1024, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final storage = InMemoryStorageRepository();
      final ctrl = MindMapController(
        storage: storage,
        persistAppearance: false,
        enableLocalBridge: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);

      // 构造父分支 + 两个子节点并保存快照
      final branchId = ctrl.addChildNode('root', startEdit: false)!;
      ctrl.renameNode(branchId, '研发父分支');
      final subA = ctrl.addChildNode(branchId, startEdit: false)!;
      ctrl.renameNode(subA, '保留子项 A');
      final subB = ctrl.addChildNode(branchId, startEdit: false)!;
      ctrl.renameNode(subB, '取消勾选子项 B');
      await ctrl.flushSave();

      final snapMeta = await ctrl.createProjectSnapshot(reason: '拆解测试快照');
      expect(snapMeta, isNotNull);

      // 删除整个父分支，并新增一个当前独有节点（addedLocal）
      ctrl.deleteNode(branchId);
      final localNewId = ctrl.addChildNode('root', startEdit: false)!;
      ctrl.renameNode(localNewId, '当前新增节点');
      await ctrl.flushSave();

      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (ctx) => Center(
              child: AetherButton(
                key: const ValueKey('open_history_btn_2'),
                label: '打开历史快照',
                onPressed: () => showProjectHistoryDialog(
                  ctx,
                  controller: ctrl,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('open_history_btn_2')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(ValueKey('expand_snapshot_${snapMeta!.id}')));
      await tester.pumpAndSettle();

      // 1) 勾选父分支，再点击取消子项 B 的勾选（验证不会卡死）
      final branchCb = find.byKey(
        ValueKey('history_select_node_${snapMeta.id}_sheet_1_$branchId'),
      );
      final subACb = find.byKey(
        ValueKey('history_select_node_${snapMeta.id}_sheet_1_$subA'),
      );
      final subBCb = find.byKey(
        ValueKey('history_select_node_${snapMeta.id}_sheet_1_$subB'),
      );
      await tester.ensureVisible(branchCb);
      await tester.tap(branchCb);
      await tester.pumpAndSettle();
      expect(tester.widget<AetherCheckBox>(subBCb).value, isTrue);

      await tester.ensureVisible(subBCb);
      await tester.tap(subBCb);
      await tester.pumpAndSettle();

      expect(tester.widget<AetherCheckBox>(branchCb).value, isTrue);
      expect(tester.widget<AetherCheckBox>(subACb).value, isTrue);
      expect(tester.widget<AetherCheckBox>(subBCb).value, isFalse);

      // 恢复所选项：应仅恢复 branchId 与 subA，不恢复 subB
      final applyBtn =
          find.byKey(ValueKey('selective_restore_btn_${snapMeta.id}'));
      await tester.ensureVisible(applyBtn);
      await tester.tap(applyBtn);
      await tester.pumpAndSettle();

      expect(ctrl.activeProject!.nodes.containsKey(branchId), isTrue);
      expect(ctrl.activeProject!.nodes.containsKey(subA), isTrue);
      expect(ctrl.activeProject!.nodes.containsKey(subB), isFalse);
      expect(ctrl.activeProject!.nodes.containsKey(localNewId), isTrue);

      // 2) 勾选 addedLocal 节点：按钮应提示删除，并弹出破坏性二次确认弹窗
      final localNewCb = find.byKey(
        ValueKey('history_select_node_${snapMeta.id}_sheet_1_$localNewId'),
      );
      await tester.ensureVisible(localNewCb);
      await tester.tap(localNewCb);
      await tester.pumpAndSettle();

      expect(find.textContaining('删除所选新增'), findsOneWidget);
      await tester.ensureVisible(applyBtn);
      await tester.tap(applyBtn);
      await tester.pumpAndSettle();

      // 二次确认弹窗出现，确认前节点尚未删除
      expect(find.text('确认删除当前新增节点？'), findsOneWidget);
      expect(ctrl.activeProject!.nodes.containsKey(localNewId), isTrue);

      await tester.tap(find.text('确认应用'));
      await tester.pumpAndSettle();

      expect(ctrl.activeProject!.nodes.containsKey(localNewId), isFalse);
      expect(ctrl.canUndo, isTrue);
      ctrl.undo();
      expect(ctrl.activeProject!.nodes.containsKey(localNewId), isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
        'SyncConflictAuditDialog 多画布同 nodeId 无 Key 冲突，且支持项目名/画布标题/样式/纯标注选择性合并',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1024, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final t1 = DateTime.utc(2026, 12, 28, 10, 0);
      final t2 = DateTime.utc(2026, 12, 28, 11, 0);

      MindCanvasSheet makeSheet(
        String id,
        String title,
        String rootTitle, {
        CanvasStyle style = const CanvasStyle(),
        List<MindRelationship> rels = const <MindRelationship>[],
      }) {
        return MindCanvasSheet(
          id: id,
          title: title,
          rootNodeId: 'root',
          canvasStyle: style,
          relationships: rels,
          nodes: <String, MindNode>{
            'root': MindNode(
              id: 'root',
              title: rootTitle,
              childrenIds: const ['c1'],
              createdAt: t1,
              updatedAt: t1,
            ),
            'c1': MindNode(
              id: 'c1',
              parentId: 'root',
              title: '子节点',
              createdAt: t1,
              updatedAt: t1,
            ),
          },
        );
      }

      // 两张画布都用 nodeId = 'root'，同时修改项目名、画布标题、样式与标注
      final localSheet1 = makeSheet('sheet_1', '本地画布1', '本地根1');
      final localSheet2 = makeSheet('sheet_2', '画布2', '本地根2');
      final local = MindMapProject(
        id: 'proj_meta_conflict',
        name: '本地项目名',
        rootNodeId: 'root',
        nodes: localSheet1.nodes,
        activeSheetId: 'sheet_1',
        sheets: <MindCanvasSheet>[localSheet1, localSheet2],
        createdAt: t1,
        updatedAt: t1,
      );

      final remoteSheet1 = makeSheet(
        'sheet_1',
        '云端画布1',
        '云端根1',
        style: const CanvasStyle(structure: MapStructure.mindMap),
        rels: const <MindRelationship>[
          MindRelationship(
            id: 'rel_remote_only',
            sourceNodeId: 'root',
            targetNodeId: 'c1',
            label: '云端联系',
          ),
        ],
      );
      final remoteSheet2 = makeSheet('sheet_2', '画布2', '云端根2');
      final remote = MindMapProject(
        id: 'proj_meta_conflict',
        name: '云端项目名',
        rootNodeId: 'root',
        canvasStyle: remoteSheet1.canvasStyle,
        nodes: remoteSheet1.nodes,
        relationships: remoteSheet1.relationships,
        activeSheetId: 'sheet_1',
        sheets: <MindCanvasSheet>[remoteSheet1, remoteSheet2],
        createdAt: t1,
        updatedAt: t2,
      );

      final storage = InMemoryStorageRepository();
      await storage.saveProject(local);
      await storage.saveIndex(
        ProjectIndex(
          lastActiveProjectId: local.id,
          projects: <ProjectSummary>[
            ProjectSummary(
              id: local.id,
              name: local.name,
              updatedAt: local.updatedAt,
              nodeCount: local.nodes.length,
            ),
          ],
        ),
      );

      final mock = MockClient((req) async {
        if (req.method == 'GET') {
          return _jsonResp({
            'sha': 'sha_remote_meta',
            'content': base64Encode(utf8.encode(jsonEncode(remote.toJson()))),
          }, 200);
        }
        if (req.method == 'PUT') {
          return _jsonResp({
            'content': {'sha': 'sha_merged_meta'},
          }, 200);
        }
        return _jsonResp({'message': 'unexpected'}, 500);
      });

      final ctrl = MindMapController(
        storage: storage,
        githubSyncService: GitHubSyncService(client: mock),
        persistAppearance: false,
        enableLocalBridge: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);

      ctrl.updateGitHubSyncConfig(
        GitHubSyncConfig(
          enabled: true,
          owner: 'alice',
          repo: 'exmind-vault',
          token: 'ghp_tok',
          remoteShas: <String, String>{local.id: 'sha_v1'},
        ),
      );
      await ctrl.pushActiveProjectToGitHub();

      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (ctx) => Center(
              child: AetherButton(
                key: const ValueKey('open_meta_sync_btn'),
                label: '打开多画布冲突弹窗',
                onPressed: () => showSyncConflictAuditDialog(
                  ctx,
                  controller: ctrl,
                  initialTab: 0,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('open_meta_sync_btn')));
      await tester.pumpAndSettle();

      // 验证两张画布的 root 卡片各自具备带 sheetId 的唯一 ValueKey 且无异常
      expect(
        find.byKey(const ValueKey('sync_diff_item_sheet_1_root')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('sync_diff_item_sheet_2_root')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      // 将项目名、画布1标题、画布1样式、画布1标注全部选为云端
      for (final key in const <Key>[
        ValueKey('sync_diff_meta_project_name'),
        ValueKey('sync_diff_meta_title_sheet_1'),
        ValueKey('sync_diff_meta_style_sheet_1'),
        ValueKey('sync_diff_meta_annotations_sheet_1'),
      ]) {
        final ctrlFinder = find.byKey(key);
        expect(ctrlFinder, findsOneWidget);
        await tester.tap(find.descendant(of: ctrlFinder, matching: find.text('云端')));
        await tester.pumpAndSettle();
      }

      await tester.tap(
        find.byKey(const ValueKey('sync_conflict_selective_merge_btn')),
      );
      await tester.pumpAndSettle();

      final merged = ctrl.activeProject!;
      expect(merged.name, '云端项目名');
      expect(merged.resolvedSheets.first.title, '云端画布1');
      expect(merged.canvasStyle.structure, MapStructure.mindMap);
      expect(merged.relationships.map((r) => r.id), equals(['rel_remote_only']));
      expect(merged.nodes['root']!.title, '本地根1');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('SyncConflictAuditDialog 纯标注变更（无节点变更）仍展示应用合并并可传播标注删除',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1024, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final t1 = DateTime.utc(2026, 12, 28, 10, 0);
      final t2 = DateTime.utc(2026, 12, 28, 11, 0);
      final local = MindMapProject(
        id: 'proj_pure_ann',
        name: '纯标注冲突',
        rootNodeId: 'root',
        nodes: <String, MindNode>{
          'root': MindNode(
            id: 'root',
            title: '根',
            childrenIds: const ['a'],
            createdAt: t1,
            updatedAt: t1,
          ),
          'a': MindNode(
            id: 'a',
            parentId: 'root',
            title: '节点 A',
            createdAt: t1,
            updatedAt: t1,
          ),
        },
        relationships: const <MindRelationship>[
          MindRelationship(
            id: 'rel_local_only',
            sourceNodeId: 'root',
            targetNodeId: 'a',
            label: '本地联系',
          ),
        ],
        createdAt: t1,
        updatedAt: t1,
      );
      // 远端删除了 rel_local_only，节点完全相同
      final remote = local.copyWith(
        relationships: const <MindRelationship>[],
        updatedAt: t2,
      );

      final storage = InMemoryStorageRepository();
      await storage.saveProject(local);
      await storage.saveIndex(
        ProjectIndex(
          lastActiveProjectId: local.id,
          projects: <ProjectSummary>[
            ProjectSummary(
              id: local.id,
              name: local.name,
              updatedAt: local.updatedAt,
              nodeCount: local.nodes.length,
            ),
          ],
        ),
      );
      final mock = MockClient((req) async {
        if (req.method == 'GET') {
          return _jsonResp({
            'sha': 'sha_remote_ann',
            'content': base64Encode(utf8.encode(jsonEncode(remote.toJson()))),
          }, 200);
        }
        if (req.method == 'PUT') {
          return _jsonResp({
            'content': {'sha': 'sha_merged_ann'},
          }, 200);
        }
        return _jsonResp({'message': 'unexpected'}, 500);
      });

      final ctrl = MindMapController(
        storage: storage,
        githubSyncService: GitHubSyncService(client: mock),
        persistAppearance: false,
        enableLocalBridge: false,
      );
      await ctrl.initialize();
      addTearDown(ctrl.dispose);

      ctrl.updateGitHubSyncConfig(
        GitHubSyncConfig(
          enabled: true,
          owner: 'alice',
          repo: 'exmind-vault',
          token: 'ghp_tok',
          remoteShas: <String, String>{local.id: 'sha_v1'},
        ),
      );
      await ctrl.pushActiveProjectToGitHub();

      await tester.pumpWidget(
        _wrapApp(
          Builder(
            builder: (ctx) => Center(
              child: AetherButton(
                key: const ValueKey('open_pure_ann_sync_btn'),
                label: '打开纯标注冲突弹窗',
                onPressed: () => showSyncConflictAuditDialog(
                  ctx,
                  controller: ctrl,
                  initialTab: 0,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('open_pure_ann_sync_btn')));
      await tester.pumpAndSettle();

      final annChoice =
          find.byKey(const ValueKey('sync_diff_meta_annotations_sheet_1'));
      expect(annChoice, findsOneWidget);
      await tester.tap(find.descendant(of: annChoice, matching: find.text('云端')));
      await tester.pumpAndSettle();

      final mergeBtn =
          find.byKey(const ValueKey('sync_conflict_selective_merge_btn'));
      expect(mergeBtn, findsOneWidget);
      await tester.tap(mergeBtn);
      await tester.pumpAndSettle();

      expect(ctrl.activeProject!.relationships, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
