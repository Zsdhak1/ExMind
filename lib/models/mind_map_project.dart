import 'mind_annotations.dart';
import 'mind_ink_stroke.dart';
import 'mind_node.dart';

export 'mind_annotations.dart';
export 'mind_ink_stroke.dart';

List<MindInkStroke> _readInkStrokes(dynamic raw) {
  if (raw is! List) return const [];
  return raw
      .whereType<Map<String, dynamic>>()
      .map(MindInkStroke.fromJson)
      .where((stroke) => stroke.id.isNotEmpty && stroke.points.isNotEmpty)
      .toList();
}

const Object _canvasUnset = Object();

/// 节点拖动排布模式。
enum LayoutMode {
  /// 自动树排（默认）：拖动到目标上下边缘排序，拖到中间变更父节点。
  auto,

  /// 自由拖动：直接微调节点自由坐标，连线实时跟随，可一键归位。
  free,
}

/// 导图整体结构（支持双向思维导图、向右/向左逻辑图、括号图与组织结构图）。
enum MapStructure {
  /// 双向平衡思维导图（左右自动均衡展开）。
  mindMap,

  /// 逻辑图（向右展开，默认）。
  logicRight,

  /// 逻辑图（向左展开）。
  logicLeft,

  /// 括号图（花括号收束展开）。
  brace,

  /// 组织结构图（自上而下展开）。
  orgChart,
}

/// 画布全局样式与布局设置（对应右侧「画布」标签页）。
class CanvasStyle {
  const CanvasStyle({
    this.structure = MapStructure.logicRight,
    this.colorSchemeId = 'colorful',
    this.backgroundColorHex,
    this.showGrid = true,
    this.rainbowBranch = true,
    this.rainbowPaletteId = 'classic',
    this.globalBranchWeight = NodeLineWeight.medium,
    this.globalBranchTapered = true,
    this.compactLayout = false,
    this.uniformSiblingWidth = false,
    this.showAllNotes = false,
    this.globalFontFamily = 'default',
  });

  final MapStructure structure;
  final String colorSchemeId;
  final String? backgroundColorHex;
  final bool showGrid;
  final bool rainbowBranch;
  final String rainbowPaletteId;
  final NodeLineWeight globalBranchWeight;
  final bool globalBranchTapered;
  final bool compactLayout;
  final bool uniformSiblingWidth;
  final bool showAllNotes;
  final String globalFontFamily; // default / serif / mono

  CanvasStyle copyWith({
    MapStructure? structure,
    String? colorSchemeId,
    Object? backgroundColorHex = _canvasUnset,
    bool? showGrid,
    bool? rainbowBranch,
    String? rainbowPaletteId,
    NodeLineWeight? globalBranchWeight,
    bool? globalBranchTapered,
    bool? compactLayout,
    bool? uniformSiblingWidth,
    bool? showAllNotes,
    String? globalFontFamily,
  }) {
    return CanvasStyle(
      structure: structure ?? this.structure,
      colorSchemeId: colorSchemeId ?? this.colorSchemeId,
      backgroundColorHex: identical(backgroundColorHex, _canvasUnset)
          ? this.backgroundColorHex
          : backgroundColorHex as String?,
      showGrid: showGrid ?? this.showGrid,
      rainbowBranch: rainbowBranch ?? this.rainbowBranch,
      rainbowPaletteId: rainbowPaletteId ?? this.rainbowPaletteId,
      globalBranchWeight: globalBranchWeight ?? this.globalBranchWeight,
      globalBranchTapered: globalBranchTapered ?? this.globalBranchTapered,
      compactLayout: compactLayout ?? this.compactLayout,
      uniformSiblingWidth: uniformSiblingWidth ?? this.uniformSiblingWidth,
      showAllNotes: showAllNotes ?? this.showAllNotes,
      globalFontFamily: globalFontFamily ?? this.globalFontFamily,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'structure': structure.name,
      'colorSchemeId': colorSchemeId,
      if (backgroundColorHex != null) 'backgroundColorHex': backgroundColorHex,
      'showGrid': showGrid,
      'rainbowBranch': rainbowBranch,
      'rainbowPaletteId': rainbowPaletteId,
      'globalBranchWeight': globalBranchWeight.name,
      'globalBranchTapered': globalBranchTapered,
      'compactLayout': compactLayout,
      'uniformSiblingWidth': uniformSiblingWidth,
      'showAllNotes': showAllNotes,
      'globalFontFamily': globalFontFamily,
    };
  }

  factory CanvasStyle.fromJson(Map<String, dynamic>? json) {
    if (json == null || json.isEmpty) return const CanvasStyle();
    final rawStructure = json['structure'] as String?;
    final rawWeight = json['globalBranchWeight'] as String?;
    return CanvasStyle(
      structure: MapStructure.values.firstWhere(
        (e) => e.name == rawStructure,
        orElse: () => MapStructure.logicRight,
      ),
      colorSchemeId: json['colorSchemeId'] as String? ?? 'colorful',
      backgroundColorHex: json['backgroundColorHex'] as String?,
      showGrid: json['showGrid'] as bool? ?? true,
      rainbowBranch: json['rainbowBranch'] as bool? ?? true,
      rainbowPaletteId: json['rainbowPaletteId'] as String? ?? 'classic',
      globalBranchWeight: NodeLineWeight.values.firstWhere(
        (e) => e.name == rawWeight,
        orElse: () => NodeLineWeight.medium,
      ),
      globalBranchTapered: json['globalBranchTapered'] as bool? ?? true,
      compactLayout: json['compactLayout'] as bool? ?? false,
      uniformSiblingWidth: json['uniformSiblingWidth'] as bool? ?? false,
      showAllNotes: json['showAllNotes'] as bool? ?? false,
      globalFontFamily: json['globalFontFamily'] as String? ?? 'default',
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CanvasStyle &&
          structure == other.structure &&
          colorSchemeId == other.colorSchemeId &&
          backgroundColorHex == other.backgroundColorHex &&
          showGrid == other.showGrid &&
          rainbowBranch == other.rainbowBranch &&
          rainbowPaletteId == other.rainbowPaletteId &&
          globalBranchWeight == other.globalBranchWeight &&
          globalBranchTapered == other.globalBranchTapered &&
          compactLayout == other.compactLayout &&
          uniformSiblingWidth == other.uniformSiblingWidth &&
          showAllNotes == other.showAllNotes &&
          globalFontFamily == other.globalFontFamily;

  @override
  int get hashCode => Object.hash(
        structure,
        colorSchemeId,
        backgroundColorHex,
        showGrid,
        rainbowBranch,
        rainbowPaletteId,
        globalBranchWeight,
        globalBranchTapered,
        compactLayout,
        uniformSiblingWidth,
        showAllNotes,
        globalFontFamily,
      );
}

/// 项目内的单张画布快照（同项目可包含多张独立思维导图画布，对应底部画布标签页）。
class MindCanvasSheet {
  MindCanvasSheet({
    required this.id,
    required this.title,
    required this.rootNodeId,
    this.layoutMode = LayoutMode.auto,
    this.canvasStyle = const CanvasStyle(),
    required Map<String, MindNode> nodes,
    List<MindRelationship> relationships = const <MindRelationship>[],
    List<MindBoundary> boundaries = const <MindBoundary>[],
    List<MindSummary> summaries = const <MindSummary>[],
    List<MindInkStroke> inkStrokes = const <MindInkStroke>[],
  })  : nodes = Map<String, MindNode>.unmodifiable(nodes),
        relationships = List<MindRelationship>.unmodifiable(relationships),
        boundaries = List<MindBoundary>.unmodifiable(boundaries),
        summaries = List<MindSummary>.unmodifiable(summaries),
        inkStrokes = List<MindInkStroke>.unmodifiable(inkStrokes);

  final String id;
  final String title;
  final String rootNodeId;
  final LayoutMode layoutMode;
  final CanvasStyle canvasStyle;
  final Map<String, MindNode> nodes;
  final List<MindRelationship> relationships;
  final List<MindBoundary> boundaries;
  final List<MindSummary> summaries;
  final List<MindInkStroke> inkStrokes;

  MindCanvasSheet copyWith({
    String? id,
    String? title,
    String? rootNodeId,
    LayoutMode? layoutMode,
    CanvasStyle? canvasStyle,
    Map<String, MindNode>? nodes,
    List<MindRelationship>? relationships,
    List<MindBoundary>? boundaries,
    List<MindSummary>? summaries,
    List<MindInkStroke>? inkStrokes,
  }) {
    return MindCanvasSheet(
      id: id ?? this.id,
      title: title ?? this.title,
      rootNodeId: rootNodeId ?? this.rootNodeId,
      layoutMode: layoutMode ?? this.layoutMode,
      canvasStyle: canvasStyle ?? this.canvasStyle,
      nodes: nodes ?? this.nodes,
      relationships: relationships ?? this.relationships,
      boundaries: boundaries ?? this.boundaries,
      summaries: summaries ?? this.summaries,
      inkStrokes: inkStrokes ?? this.inkStrokes,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'title': title,
      'rootNodeId': rootNodeId,
      'layoutMode': layoutMode.name,
      'canvasStyle': canvasStyle.toJson(),
      if (relationships.isNotEmpty)
        'relationships': relationships.map((e) => e.toJson()).toList(),
      if (boundaries.isNotEmpty)
        'boundaries': boundaries.map((e) => e.toJson()).toList(),
      if (summaries.isNotEmpty)
        'summaries': summaries.map((e) => e.toJson()).toList(),
      if (inkStrokes.isNotEmpty)
        'inkStrokes': inkStrokes.map((e) => e.toJson()).toList(),
      'nodes': nodes.map((k, v) => MapEntry(k, v.toJson())),
    };
  }

  factory MindCanvasSheet.fromJson(Map<String, dynamic> json) {
    final rawNodes =
        json['nodes'] as Map<String, dynamic>? ?? const <String, dynamic>{};
    final nodes = <String, MindNode>{};
    for (final entry in rawNodes.entries) {
      if (entry.value is Map<String, dynamic>) {
        nodes[entry.key] = MindNode.fromJson(entry.value as Map<String, dynamic>);
      }
    }
    final rawMode = json['layoutMode'] as String?;
    final layoutMode = LayoutMode.values.firstWhere(
      (mode) => mode.name == rawMode,
      orElse: () => LayoutMode.auto,
    );
    final rawRels = json['relationships'] as List<dynamic>? ?? const <dynamic>[];
    final rawBounds = json['boundaries'] as List<dynamic>? ?? const <dynamic>[];
    final rawSums = json['summaries'] as List<dynamic>? ?? const <dynamic>[];
    return MindCanvasSheet(
      id: json['id'] as String? ?? 'sheet_1',
      title: json['title'] as String? ?? '画布 1',
      rootNodeId: json['rootNodeId'] as String? ?? 'root',
      layoutMode: layoutMode,
      canvasStyle: CanvasStyle.fromJson(
        json['canvasStyle'] as Map<String, dynamic>?,
      ),
      nodes: nodes,
      relationships: rawRels
          .whereType<Map<String, dynamic>>()
          .map(MindRelationship.fromJson)
          .where((r) => r.id.isNotEmpty)
          .toList(),
      boundaries: rawBounds
          .whereType<Map<String, dynamic>>()
          .map(MindBoundary.fromJson)
          .where((b) => b.id.isNotEmpty && b.nodeIds.isNotEmpty)
          .toList(),
      inkStrokes: _readInkStrokes(json['inkStrokes']),
      summaries: rawSums
          .whereType<Map<String, dynamic>>()
          .map(MindSummary.fromJson)
          .where((s) => s.id.isNotEmpty && s.childIds.isNotEmpty)
          .toList(),
    );
  }
}

/// 单个思维导图项目的完整数据文件（对应 `projects/<id>.json`）。
class MindMapProject {
  MindMapProject({
    this.schemaVersion = currentSchemaVersion,
    required this.id,
    required this.name,
    required this.rootNodeId,
    this.layoutMode = LayoutMode.auto,
    this.canvasStyle = const CanvasStyle(),
    required Map<String, MindNode> nodes,
    Map<String, String> customProps = const <String, String>{},
    List<MindRelationship> relationships = const <MindRelationship>[],
    List<MindBoundary> boundaries = const <MindBoundary>[],
    List<MindSummary> summaries = const <MindSummary>[],
    List<MindInkStroke> inkStrokes = const <MindInkStroke>[],
    this.activeSheetId = defaultSheetId,
    List<MindCanvasSheet> sheets = const <MindCanvasSheet>[],
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : nodes = Map<String, MindNode>.unmodifiable(nodes),
        customProps = Map<String, String>.unmodifiable(customProps),
        relationships = List<MindRelationship>.unmodifiable(relationships),
        boundaries = List<MindBoundary>.unmodifiable(boundaries),
        summaries = List<MindSummary>.unmodifiable(summaries),
        inkStrokes = List<MindInkStroke>.unmodifiable(inkStrokes),
        sheets = List<MindCanvasSheet>.unmodifiable(sheets),
        createdAt = (createdAt ?? DateTime.now()).toUtc(),
        updatedAt = (updatedAt ?? createdAt ?? DateTime.now()).toUtc();

  static const int currentSchemaVersion = 1;
  static const String defaultSheetId = 'sheet_1';

  final int schemaVersion;
  final String id;
  final String name;
  final String rootNodeId;
  final LayoutMode layoutMode;
  final CanvasStyle canvasStyle;
  final Map<String, MindNode> nodes;
  final Map<String, String> customProps;
  final List<MindRelationship> relationships;
  final List<MindBoundary> boundaries;
  final List<MindSummary> summaries;
  final List<MindInkStroke> inkStrokes;
  final String activeSheetId;
  final List<MindCanvasSheet> sheets;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// 将当前实时编辑中的活动画布数据同步到有序画布列表中（旧单画布项目自动归一化为 1 张「画布 1」）。
  List<MindCanvasSheet> get resolvedSheets {
    if (sheets.isEmpty) {
      return <MindCanvasSheet>[
        MindCanvasSheet(
          id: activeSheetId,
          title: '画布 1',
          rootNodeId: rootNodeId,
          layoutMode: layoutMode,
          canvasStyle: canvasStyle,
          nodes: nodes,
          relationships: relationships,
          boundaries: boundaries,
          summaries: summaries,
          inkStrokes: inkStrokes,
        ),
      ];
    }
    var matched = false;
    final out = <MindCanvasSheet>[];
    for (final s in sheets) {
      if (s.id == activeSheetId) {
        matched = true;
        out.add(
          s.copyWith(
            rootNodeId: rootNodeId,
            layoutMode: layoutMode,
            canvasStyle: canvasStyle,
            nodes: nodes,
            relationships: relationships,
            boundaries: boundaries,
            summaries: summaries,
            inkStrokes: inkStrokes,
          ),
        );
      } else {
        out.add(s);
      }
    }
    if (!matched) {
      out.insert(
        0,
        MindCanvasSheet(
          id: activeSheetId,
          title: '画布 1',
          rootNodeId: rootNodeId,
          layoutMode: layoutMode,
          canvasStyle: canvasStyle,
          nodes: nodes,
          relationships: relationships,
          boundaries: boundaries,
          summaries: summaries,
          inkStrokes: inkStrokes,
        ),
      );
    }
    return out;
  }

  MindNode? get rootNode => nodes[rootNodeId];

  TaskProgress _visitTaskProgress(
    String nodeId,
    Map<String, TaskProgress> out,
    Set<String> visiting,
  ) {
    final cached = out[nodeId];
    if (cached != null) return cached;
    if (!visiting.add(nodeId)) return TaskProgress.empty;

    final node = nodes[nodeId];
    if (node == null) {
      visiting.remove(nodeId);
      return TaskProgress.empty;
    }

    var done = 0;
    var total = 0;
    if (node.kind == NodeKind.checklist) {
      final items = node.payload?.checklistItems ?? const <NodeChecklistItem>[];
      total += items.length;
      done += items.where((e) => e.isDone).length;
    }
    for (final childId in node.childrenIds) {
      final child = nodes[childId];
      if (child == null) continue;
      if (child.isTask) {
        total += 1;
        if (child.isDone) done += 1;
      }
      final sub = _visitTaskProgress(childId, out, visiting);
      done += sub.done;
      total += sub.total;
    }

    visiting.remove(nodeId);
    final progress = TaskProgress(done: done, total: total);
    out[nodeId] = progress;
    return progress;
  }

  /// 递归汇总全项目每个节点的子孙任务完成进度（供控制器与排版引擎共用）。
  Map<String, TaskProgress> computeAllTaskProgress() {
    final out = <String, TaskProgress>{};
    final visiting = <String>{};
    for (final nodeId in nodes.keys) {
      _visitTaskProgress(nodeId, out, visiting);
    }
    return out;
  }

  /// 计算单个节点的子孙任务完成进度。
  TaskProgress computeTaskProgress(String nodeId) {
    if (!nodes.containsKey(nodeId)) return TaskProgress.empty;
    return _visitTaskProgress(nodeId, <String, TaskProgress>{}, <String>{});
  }

  MindMapProject copyWith({
    int? schemaVersion,
    String? id,
    String? name,
    String? rootNodeId,
    LayoutMode? layoutMode,
    CanvasStyle? canvasStyle,
    Map<String, MindNode>? nodes,
    Map<String, String>? customProps,
    List<MindRelationship>? relationships,
    List<MindBoundary>? boundaries,
    List<MindSummary>? summaries,
    List<MindInkStroke>? inkStrokes,
    String? activeSheetId,
    List<MindCanvasSheet>? sheets,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return MindMapProject(
      schemaVersion: schemaVersion ?? this.schemaVersion,
      id: id ?? this.id,
      name: name ?? this.name,
      rootNodeId: rootNodeId ?? this.rootNodeId,
      layoutMode: layoutMode ?? this.layoutMode,
      canvasStyle: canvasStyle ?? this.canvasStyle,
      nodes: nodes ?? this.nodes,
      customProps: customProps ?? this.customProps,
      relationships: relationships ?? this.relationships,
      boundaries: boundaries ?? this.boundaries,
      summaries: summaries ?? this.summaries,
      inkStrokes: inkStrokes ?? this.inkStrokes,
      activeSheetId: activeSheetId ?? this.activeSheetId,
      sheets: sheets ?? this.sheets,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() {
    final syncedSheets = resolvedSheets;
    return <String, dynamic>{
      'schemaVersion': schemaVersion,
      'id': id,
      'name': name,
      'rootNodeId': rootNodeId,
      'layoutMode': layoutMode.name,
      'canvasStyle': canvasStyle.toJson(),
      'customProps': customProps,
      if (relationships.isNotEmpty)
        'relationships': relationships.map((e) => e.toJson()).toList(),
      if (boundaries.isNotEmpty)
        'boundaries': boundaries.map((e) => e.toJson()).toList(),
      if (summaries.isNotEmpty)
        'summaries': summaries.map((e) => e.toJson()).toList(),
      if (inkStrokes.isNotEmpty)
        'inkStrokes': inkStrokes.map((e) => e.toJson()).toList(),
      if (syncedSheets.length > 1 ||
          syncedSheets.first.title != '画布 1' ||
          activeSheetId != defaultSheetId) ...{
        'activeSheetId': activeSheetId,
        'sheets': syncedSheets.map((e) => e.toJson()).toList(),
      },
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
      'nodes': nodes.map((key, value) => MapEntry(key, value.toJson())),
    };
  }

  factory MindMapProject.fromJson(Map<String, dynamic> json) {
    final rawNodes =
        json['nodes'] as Map<String, dynamic>? ?? const <String, dynamic>{};
    final nodes = <String, MindNode>{};
    for (final entry in rawNodes.entries) {
      if (entry.value is Map<String, dynamic>) {
        nodes[entry.key] = MindNode.fromJson(entry.value as Map<String, dynamic>);
      }
    }
    final rawMode = json['layoutMode'] as String?;
    final layoutMode = LayoutMode.values.firstWhere(
      (mode) => mode.name == rawMode,
      orElse: () => LayoutMode.auto,
    );
    final rawProps =
        json['customProps'] as Map<String, dynamic>? ?? const <String, dynamic>{};
    final rawRels = json['relationships'] as List<dynamic>? ?? const <dynamic>[];
    final rawBounds = json['boundaries'] as List<dynamic>? ?? const <dynamic>[];
    final rawSums = json['summaries'] as List<dynamic>? ?? const <dynamic>[];
    final rawSheets = json['sheets'] as List<dynamic>? ?? const <dynamic>[];
    final activeSheetId =
        json['activeSheetId'] as String? ?? defaultSheetId;
    final createdAt = DateTime.tryParse(json['createdAt'] as String? ?? '');
    final updatedAt = DateTime.tryParse(json['updatedAt'] as String? ?? '');

    return MindMapProject(
      schemaVersion: (json['schemaVersion'] as num?)?.toInt() ?? 1,
      id: json['id'] as String? ?? 'proj_default',
      name: json['name'] as String? ?? '未命名项目',
      rootNodeId: json['rootNodeId'] as String? ?? 'root',
      layoutMode: layoutMode,
      canvasStyle: CanvasStyle.fromJson(
        json['canvasStyle'] as Map<String, dynamic>?,
      ),
      nodes: nodes,
      customProps: rawProps.map(
        (key, value) => MapEntry(key, value?.toString() ?? ''),
      ),
      relationships: rawRels
          .whereType<Map<String, dynamic>>()
          .map(MindRelationship.fromJson)
          .where((r) => r.id.isNotEmpty)
          .toList(),
      boundaries: rawBounds
          .whereType<Map<String, dynamic>>()
          .map(MindBoundary.fromJson)
          .where((b) => b.id.isNotEmpty && b.nodeIds.isNotEmpty)
          .toList(),
      inkStrokes: _readInkStrokes(json['inkStrokes']),
      summaries: rawSums
          .whereType<Map<String, dynamic>>()
          .map(MindSummary.fromJson)
          .where((s) => s.id.isNotEmpty && s.childIds.isNotEmpty)
          .toList(),
      activeSheetId: activeSheetId,
      sheets: rawSheets
          .whereType<Map<String, dynamic>>()
          .map(MindCanvasSheet.fromJson)
          .where((s) => s.id.isNotEmpty && s.nodes.isNotEmpty)
          .toList(),
      createdAt: createdAt?.toUtc(),
      updatedAt: updatedAt?.toUtc(),
    );
  }

  /// 创建一份空白新项目（仅含根节点）。
  factory MindMapProject.createEmpty({
    required String id,
    required String name,
  }) {
    final now = DateTime.now().toUtc();
    const rootId = 'root';
    final nodes = <String, MindNode>{
      rootId: MindNode(
        id: rootId,
        title: name,
        createdAt: now,
        updatedAt: now,
      ),
    };
    return MindMapProject(
      id: id,
      name: name,
      rootNodeId: rootId,
      nodes: nodes,
      createdAt: now,
      updatedAt: now,
    );
  }

  /// 创建一份用于初次上手体验的中文示例项目，展示阶段一核心玩法。
  factory MindMapProject.createStarter({
    String id = 'proj_exmind_roadmap',
  }) {
    final now = DateTime.now().toUtc();
    final nodes = <String, MindNode>{
      'root': MindNode(
        id: 'root',
        title: 'ExMind 开发路线图',
        childrenIds: const ['stage_1', 'stage_2', 'stage_3'],
        note: '双击任意节点可直接改名；按 Tab 新建子节点，按 Enter 新建同级节点，按 Ctrl+K 快捷搜索。',
        createdAt: now,
        updatedAt: now,
      ),
      'stage_1': MindNode(
        id: 'stage_1',
        parentId: 'root',
        title: '阶段一：核心骨架',
        childrenIds: const ['s1_t1', 's1_t2', 's1_t3', 's1_t4'],
        note: '先打磨好画布手感、双模式拖拽和本地自动存盘，尽早用它管理自己。',
        createdAt: now,
        updatedAt: now,
      ),
      's1_t1': MindNode(
        id: 's1_t1',
        parentId: 'stage_1',
        title: '搭建工程与卡片式存档',
        isTask: true,
        isDone: true,
        note: '已完成 4 层目录划分与兼容后续阶段的 JSON 结构。',
        createdAt: now,
        updatedAt: now,
      ),
      's1_t2': MindNode(
        id: 's1_t2',
        parentId: 'stage_1',
        title: '无限画布与滚轮缩放',
        isTask: true,
        isDone: true,
        createdAt: now,
        updatedAt: now,
      ),
      's1_t3': MindNode(
        id: 's1_t3',
        parentId: 'stage_1',
        title: '体验双模式节点拖动',
        isTask: true,
        isDone: false,
        note: '切换到顶部“自由拖动”可任意微调位置，点击“一键归位”恢复整齐树排。',
        createdAt: now,
        updatedAt: now,
      ),
      's1_t4': MindNode(
        id: 's1_t4',
        parentId: 'stage_1',
        title: '试用快捷键与撤销重做',
        isTask: true,
        isDone: false,
        dueDate: '2026-12-30',
        note: '选中节点后试试 Tab / Enter / Space / Delete，以及 Ctrl+Z 撤销。',
        createdAt: now,
        updatedAt: now,
      ),
      'stage_2': MindNode(
        id: 'stage_2',
        parentId: 'root',
        title: '阶段二：AI 差异化闭环',
        childrenIds: const ['s2_t1', 's2_t2', 's2_t3'],
        createdAt: now,
        updatedAt: now,
      ),
      's2_t1': MindNode(
        id: 's2_t1',
        parentId: 'stage_2',
        title: '本地文件挂载与预览',
        isTask: true,
        isDone: false,
        createdAt: now,
        updatedAt: now,
      ),
      's2_t2': MindNode(
        id: 's2_t2',
        parentId: 'stage_2',
        title: '内置本地 MCP 与 Hook 服务',
        isTask: true,
        isDone: false,
        note: '让 Antigravity / Codex / DeepSeek 实时回传 TodoList 并支持跳回现场。',
        createdAt: now,
        updatedAt: now,
      ),
      's2_t3': MindNode(
        id: 's2_t3',
        parentId: 'stage_2',
        title: '内置 AI 拆解与节点对话',
        isTask: true,
        isDone: false,
        createdAt: now,
        updatedAt: now,
      ),
      'stage_3': MindNode(
        id: 'stage_3',
        parentId: 'root',
        title: '阶段三：跨端与成果归档',
        childrenIds: const ['s3_t1', 's3_t2', 's3_t3'],
        createdAt: now,
        updatedAt: now,
      ),
      's3_t1': MindNode(
        id: 's3_t1',
        parentId: 'stage_3',
        title: '左右双边栏与样式编辑',
        isTask: true,
        isDone: false,
        createdAt: now,
        updatedAt: now,
      ),
      's3_t2': MindNode(
        id: 's3_t2',
        parentId: 'stage_3',
        title: '核心交付物与跨项目汇总',
        isTask: true,
        isDone: false,
        createdAt: now,
        updatedAt: now,
      ),
      's3_t3': MindNode(
        id: 's3_t3',
        parentId: 'stage_3',
        title: 'GitHub 私有库同步与网页降级',
        isTask: true,
        isDone: false,
        createdAt: now,
        updatedAt: now,
      ),
    };

    return MindMapProject(
      id: id,
      name: 'ExMind 开发路线图',
      rootNodeId: 'root',
      nodes: nodes,
      createdAt: now,
      updatedAt: now,
    );
  }
}

/// 跨项目核心交付物 / 成果汇总条目（用于成果归档页、周期复盘与 AI STAR 总结输入）。
class DeliverableSummaryItem {
  const DeliverableSummaryItem({
    required this.projectId,
    required this.projectName,
    required this.projectProps,
    this.sheetId = '',
    this.sheetTitle = '',
    required this.nodeId,
    required this.nodeTitle,
    required this.pathTitles,
    required this.note,
    required this.isTask,
    required this.isDone,
    required this.dueDate,
    required this.customProps,
    required this.attachments,
    required this.updatedAt,
    this.isDeliverable = true,
    this.harnessStatus,
    this.harnessName,
    this.harnessSummary,
    this.harnessUpdatedAt,
  });

  final String projectId;
  final String projectName;
  final Map<String, String> projectProps;
  final String sheetId;
  final String sheetTitle;
  final String nodeId;
  final String nodeTitle;
  final List<String> pathTitles;
  final String note;
  final bool isTask;
  final bool isDone;
  final String? dueDate;
  final Map<String, String> customProps;
  final List<AttachmentRef> attachments;
  final DateTime updatedAt;
  final bool isDeliverable;
  final String? harnessStatus;
  final String? harnessName;
  final String? harnessSummary;
  final DateTime? harnessUpdatedAt;

  bool get isCompletedTask => isTask && isDone;

  bool get isAgentOutcome =>
      harnessStatus == 'done' ||
      (harnessSummary != null && harnessSummary!.trim().isNotEmpty);

  String get selectionKey => sheetId.isEmpty
      ? '${projectId}__$nodeId'
      : '${projectId}__${sheetId}__$nodeId';
}

/// 跨项目待办条目类型。
enum CrossProjectTodoKind {
  taskNode,
  checklistItem,
  harnessTodo,
  agentWaiting,
}

/// 跨项目日程 / 待办缓存条目（按项目 `updatedAt` 缓存，支持多画布与 Agent 等待状态）。
class CrossProjectTodoItem {
  const CrossProjectTodoItem({
    required this.key,
    required this.kind,
    required this.projectId,
    required this.projectName,
    required this.sheetId,
    required this.sheetTitle,
    required this.projectHasMultipleSheets,
    required this.nodeId,
    this.itemId,
    required this.title,
    required this.contextLabel,
    required this.isDone,
    this.dueDate,
    this.badge,
    this.harnessStatus,
    required this.updatedAt,
  });

  final String key;
  final CrossProjectTodoKind kind;
  final String projectId;
  final String projectName;
  final String sheetId;
  final String sheetTitle;
  final bool projectHasMultipleSheets;
  final String nodeId;
  final String? itemId;
  final String title;
  final String contextLabel;
  final bool isDone;
  final String? dueDate;
  final String? badge;
  final String? harnessStatus;
  final DateTime updatedAt;

  bool get isWaitingOnAgent =>
      kind == CrossProjectTodoKind.agentWaiting ||
      harnessStatus == 'waiting' ||
      harnessStatus == 'running';
}
